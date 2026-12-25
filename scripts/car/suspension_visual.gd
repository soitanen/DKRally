extends Node3D
## Процедурная визуализация подвески ВАЗ-21083-37 (чисто визуально, физика не меняется).
##
## Схема соответствует реальному автомобилю:
##   спереди — независимая MacPherson (нижний A-образный рычаг, стойка с
##             пружиной и амортизатором, поворотный кулак, рулевая тяга);
##   сзади  — полузависимая торсионная балка с продольными рычагами,
##             пружины и амортизаторы.
##
## Физика в car_controller.gd остаётся лучевой (4 независимых raycast-пружины),
## здесь лишь читается сжатие WheelPivot и отрисовываются рычаги/балка/
## пружины/амортизаторы. CollisionShape3D, масса и момент инерции не трогаются.

const TRACK_X := 0.78       # половина колеи (позиция рейкастов)
const RAY_Y := 0.35         # высота рейкастов над началом координат кузова
const AXLE_FRONT := -1.25
const AXLE_REAR := 1.25

var _car: Node3D
var _pivots: Array[Node3D] = []
var _parts: Array = []      # { node, a, b, radius, spring }
var _mats: Dictionary = {}
var _trailing_arm_length: float = 0.55  # синхронизируется с car.json → suspension.rear


func _ready() -> void:
	# This node lives inside the per-car model.tscn, so walk up to the RigidBody3D.
	var car := get_parent()
	while car != null and car.get_node_or_null("Wheels") == null:
		car = car.get_parent()
	if car == null:
		return
	_car = car as Node3D
	var wheels := car.get_node("Wheels")
	for wheel_name in ["FL", "FR", "RL", "RR"]:
		var pivot := wheels.get_node_or_null(wheel_name + "/WheelPivot") as Node3D
		if pivot == null:
			return
		_pivots.append(pivot)
	_load_geometry(car)
	_build_materials()
	_build_frame()
	_build_front(0)
	_build_front(1)
	_build_rear(2)
	_build_rear(3)
	_build_beam()
	_update_parts()


func _process(_delta: float) -> void:
	if _pivots.size() == 4:
		_update_parts()


func _load_geometry(car: Node) -> void:
	var dir := str(car.get("car_dir"))
	if dir == "":
		return
	var cfg_path := dir.rstrip("/") + "/car.json"
	if not FileAccess.file_exists(cfg_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(cfg_path))
	if not (parsed is Dictionary):
		return
	var susp: Dictionary = parsed.get("suspension", {})
	var rear: Dictionary = susp.get("rear", {})
	_trailing_arm_length = float(rear.get("trailing_arm_length", _trailing_arm_length))


func _build_materials() -> void:
	_mats["arm"] = _mat(Color(0.34, 0.37, 0.42, 1), 0.55, 0.5)
	_mats["beam"] = _mat(Color(0.22, 0.24, 0.27, 1), 0.6, 0.45)
	_mats["frame"] = _mat(Color(0.16, 0.17, 0.20, 1), 0.75, 0.35)
	_mats["knuckle"] = _mat(Color(0.48, 0.50, 0.54, 1), 0.5, 0.6)
	_mats["spring"] = _mat(Color(0.90, 0.32, 0.10, 1), 0.45, 0.55)
	_mats["damper"] = _mat(Color(0.14, 0.16, 0.19, 1), 0.55, 0.4)
	_mats["rod"] = _mat(Color(0.72, 0.75, 0.78, 1), 0.3, 0.8)
	_mats["tie"] = _mat(Color(0.60, 0.55, 0.30, 1), 0.5, 0.6)


func _mat(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = roughness
	m.metallic = metallic
	return m


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
func _side(index: int) -> float:
	return -1.0 if index % 2 == 0 else 1.0


func _hub(index: int) -> Vector3:
	# Берём реальное положение ступицы: у балки рейкаст компенсирует крен кузова,
	# поэтому простая формула «позиция рейкаста + локальный y» уже неточна.
	return _car.to_local(_pivots[index].global_position)


func _hub_at(index: int, up: float, back: float, inward: float) -> Vector3:
	var s := _side(index)
	# Передние точки крепления поворачиваются вместе с рулевым рейкастом.
	var steer := 0.0
	if index < 2:
		var ray := _pivots[index].get_parent() as Node3D
		if ray:
			steer = ray.rotation.y
	var off := Vector3(-s * inward, 0.0, back).rotated(Vector3.UP, steer)
	return _hub(index) + Vector3(0.0, up, 0.0) + off


func _link(name: String, a, b, radius: float, mat: Material, spring: bool = false) -> void:
	var mi := MeshInstance3D.new()
	mi.name = name if name != "" else "Link"
	var suffix := 2
	while get_node_or_null(NodePath(mi.name)) != null:
		mi.name = name + "_" + str(suffix)
		suffix += 1
	if spring:
		mi.mesh = _spring_mesh()
	else:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 1.0
		cyl.bottom_radius = 1.0
		cyl.height = 1.0
		cyl.radial_segments = 8
		mi.mesh = cyl
	mi.material_override = mat
	add_child(mi)
	if a is Vector3 and b is Vector3:
		_set_link(mi, a, b, radius, spring)
	else:
		_parts.append({"node": mi, "a": a, "b": b, "radius": radius, "spring": spring})


func _set_link(mi: MeshInstance3D, a: Vector3, b: Vector3, radius: float, spring: bool) -> void:
	var d := b - a
	var len := d.length()
	if len < 0.0001:
		return
	var q := Quaternion(Vector3.UP, d / len)
	mi.transform = Transform3D(Basis(q), (a + b) * 0.5)
	var xz := 1.0 if spring else radius
	mi.scale = Vector3(xz, len, xz)


func _update_parts() -> void:
	for part in _parts:
		var a = part["a"].call() if part["a"] is Callable else part["a"]
		var b = part["b"].call() if part["b"] is Callable else part["b"]
		_set_link(part["node"], a, b, float(part["radius"]), bool(part["spring"]))


func _spring_mesh() -> ArrayMesh:
	# Один общий витой меш высотой 1 (от -0.5 до +0.5), радиус витка 0.055 м.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var turns := 9.0
	var segs := 108
	var sides := 6
	var coil_r := 0.062
	var wire := 0.013
	var rings: Array[Vector3] = []
	for i in range(segs + 1):
		var t := float(i) / float(segs)
		var ang := turns * TAU * t
		var c := Vector3(cos(ang) * coil_r, t - 0.5, sin(ang) * coil_r)
		for j in range(sides):
			var a := TAU * float(j) / float(sides)
			rings.append(c + Vector3(cos(a) * wire, 0.0, sin(a) * wire))
	for i in range(segs):
		for j in range(sides):
			var v0 := rings[i * sides + j]
			var v1 := rings[i * sides + (j + 1) % sides]
			var v2 := rings[(i + 1) * sides + j]
			var v3 := rings[(i + 1) * sides + (j + 1) % sides]
			st.add_vertex(v0); st.add_vertex(v2); st.add_vertex(v1)
			st.add_vertex(v1); st.add_vertex(v2); st.add_vertex(v3)
	st.generate_normals()
	return st.commit()


# ---------------------------------------------------------------------------
# Тонкий подрамник вместо кузова (чтобы было видно точки крепления)
# ---------------------------------------------------------------------------
func _build_frame() -> void:
	var m: Material = _mats["frame"]
	var pivot_z := AXLE_REAR - _trailing_arm_length
	for s in [-1.0, 1.0]:
		_link("Rail", Vector3(s * 0.42, 0.30, -1.20), Vector3(s * 0.42, 0.30, pivot_z), 0.030, m)
	_link("FrontCrossmember", Vector3(-0.55, 0.18, -1.25), Vector3(0.55, 0.18, -1.25), 0.035, m)
	_link("RearCrossmember", Vector3(-0.55, 0.26, pivot_z), Vector3(0.55, 0.26, pivot_z), 0.035, m)
	_link("FloorFront", Vector3(-0.42, 0.30, -1.20), Vector3(0.42, 0.30, -1.20), 0.022, m)
	_link("FloorRear", Vector3(-0.42, 0.30, pivot_z), Vector3(0.42, 0.30, pivot_z), 0.022, m)


# ---------------------------------------------------------------------------
# Передняя подвеска: MacPherson
# ---------------------------------------------------------------------------
func _build_front(i: int) -> void:
	var s := _side(i)
	var hub := Callable(self, "_hub_at").bind(i, 0.0, 0.0, 0.0)
	var ball := Callable(self, "_hub_at").bind(i, -0.11, 0.0, 0.07)
	var knuckle_top := Callable(self, "_hub_at").bind(i, 0.18, 0.0, 0.02)
	var knuckle_bot := Callable(self, "_hub_at").bind(i, -0.10, 0.0, 0.02)
	var steering := Callable(self, "_hub_at").bind(i, 0.02, -0.13, 0.02)

	# Нижний A-образный рычаг: два звена от подрамника к шаровой опоре.
	_link("LowerArmFront", Vector3(s * 0.33, 0.12, -1.52), ball, 0.034, _mats["arm"])
	_link("LowerArmRear", Vector3(s * 0.33, 0.12, -0.98), ball, 0.034, _mats["arm"])
	# Поворотный кулак / ступица.
	_link("Upright", knuckle_top, knuckle_bot, 0.040, _mats["knuckle"])
	_link("Hub", hub, Callable(self, "_hub_at").bind(i, 0.0, 0.0, 0.10), 0.055, _mats["knuckle"])
	# Стойка MacPherson: пружина вокруг амортизатора + шток.
	var upper := Vector3(s * 0.60, 0.66, -1.25)
	_link("StrutSpring", upper, knuckle_top, 0.0, _mats["spring"], true)
	_link("DamperBody", upper, Callable(self, "_strut_mid").bind(i, upper), 0.030, _mats["damper"])
	_link("DamperRod", Callable(self, "_strut_mid").bind(i, upper), knuckle_top, 0.016, _mats["rod"])
	# Рулевая тяга от рейки к кулаку.
	_link("TieRod", Vector3(s * 0.28, 0.20, -1.05), steering, 0.014, _mats["tie"])


func _strut_mid(i: int, upper: Vector3) -> Vector3:
	# Середина хода амортизатора (корпус сверху, шток снизу).
	var knuckle: Vector3 = _hub_at(i, 0.18, 0.0, 0.02)
	return upper.lerp(knuckle, 0.62)


# ---------------------------------------------------------------------------
# Задняя подвеска: торсионная балка
# ---------------------------------------------------------------------------
func _build_rear(i: int) -> void:
	var s := _side(i)
	var hub := Callable(self, "_hub_at").bind(i, 0.0, 0.0, 0.0)
	var arm_end := Callable(self, "_hub_at").bind(i, -0.02, 0.0, 0.05)
	var spring_seat := Callable(self, "_hub_at").bind(i, 0.06, 0.0, 0.06)
	var damper_seat := Callable(self, "_hub_at").bind(i, 0.0, 0.08, 0.04)

	# Продольный рычаг от кузова к ступице.
	_link("TrailingArm", Vector3(s * 0.55, 0.26, AXLE_REAR - _trailing_arm_length), arm_end, 0.045, _mats["arm"])
	# Пружина и амортизатор.
	_link("RearSpring", Vector3(s * 0.56, 0.56, 1.25), spring_seat, 0.0, _mats["spring"], true)
	_link("RearDamperBody", Vector3(s * 0.68, 0.52, 1.14), Callable(self, "_rear_damper_mid").bind(i), 0.028, _mats["damper"])
	_link("RearDamperRod", Callable(self, "_rear_damper_mid").bind(i), damper_seat, 0.015, _mats["rod"])
	_link("Hub", hub, Callable(self, "_hub_at").bind(i, 0.0, 0.0, 0.10), 0.055, _mats["knuckle"])


func _rear_damper_mid(i: int) -> Vector3:
	var a := Vector3(_side(i) * 0.68, 0.52, 1.14)
	var b: Vector3 = _hub_at(i, 0.0, 0.08, 0.04)
	return a.lerp(b, 0.60)


func _build_beam() -> void:
	# Поперечная V-образная торсионная балка между задними ступицами.
	var left := Callable(self, "_hub_at").bind(2, -0.02, 0.0, 0.05)
	var right := Callable(self, "_hub_at").bind(3, -0.02, 0.0, 0.05)
	var middle := Callable(self, "_beam_middle")
	_link("TorsionBeamL", left, middle, 0.058, _mats["beam"])
	_link("TorsionBeamR", middle, right, 0.058, _mats["beam"])


func _beam_middle() -> Vector3:
	var l: Vector3 = _hub_at(2, -0.02, 0.0, 0.05)
	var r: Vector3 = _hub_at(3, -0.02, 0.0, 0.05)
	return (l + r) * 0.5 + Vector3(0, -0.05, 0.0)
