extends Node3D
class_name NR2003Track
## Базовый загрузчик трасс, сконвертированных из пакетов NASCAR Racing 2003 Season.
## Читает track.json / objects.json, созданные tools/nr2003/convert.js, и строит
## настоящую геометрию PTF (квады X/F/W-сечений), коллизии по центрлайну,
## старт/финиш, маркеры спавна и расстановки 3DO-объектов (TSO).
##
## Дочерние скрипты задают data_dir, road_width и окружение (небо/грунт/воду).

var data_dir: String = ""
var road_width: float = 12.0
var track_label: String = "NR2003"

const ROAD_THICKNESS := 0.2

var _centerline: PackedVector2Array = PackedVector2Array()
var _heights: Array = []
var _materials: Dictionary = {}
var _templates: Dictionary = {}


func _ready() -> void:
	if data_dir == "":
		push_error("[%s] data_dir is not set" % track_label)
		return
	var track: Dictionary = _load_json(data_dir + "/track.json")
	if track.is_empty():
		push_error("[%s] track.json not found" % track_label)
		return
	var objects: Dictionary = _load_json(data_dir + "/objects.json")
	_build_centerline(track)
	_build_environment()
	_build_materials(track)
	_build_quads(track.get("quads", []))
	_build_collision()
	_build_start_finish()
	_build_objects(objects, track.get("objects", []))
	_build_markers()
	print("[%s] lap = %.1f m, segments = %d, quads = %d, objects = %d" % [
		track_label, _lap_length(), _centerline.size() - 1,
		track.get("quads", []).size(), track.get("objects", []).size()])


func _load_json(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(file_path))
	if parsed is Dictionary:
		return parsed
	return {}


func _build_centerline(track: Dictionary) -> void:
	_centerline.clear()
	for p in track.get("centerline", []):
		_centerline.append(Vector2(float(p[0]), float(p[2])))
	if not _centerline.is_empty():
		_centerline.append(_centerline[0])
	_heights = track.get("heights", [])


func _segment_height(i: int) -> float:
	if i >= 0 and i < _heights.size():
		var h: Array = _heights[i]
		return (float(h[0]) + float(h[1])) * 0.5
	return 0.0


func _start_height() -> float:
	if not _heights.is_empty():
		return float(_heights[0][0])
	return 0.0


func _lap_length() -> float:
	var total := 0.0
	for i in range(1, _centerline.size()):
		total += _centerline[i].distance_to(_centerline[i - 1])
	return total


# ---------------------------------------------------------------------------
# Environment (shared sky + sun; ground is track-specific)
# ---------------------------------------------------------------------------
func _make_mat(color: Color, roughness: float = 0.9, metallic: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	return mat


func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.34, 0.55, 0.82, 1)
	sky_mat.sky_horizon_color = Color(0.72, 0.80, 0.86, 1)
	sky_mat.ground_bottom_color = Color(0.16, 0.24, 0.28, 1)
	sky_mat.ground_horizon_color = Color(0.55, 0.64, 0.68, 1)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_energy = 0.45
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = environment
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.position = Vector3(0.0, 160.0, 0.0)
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 400.0
	add_child(sun)
	_build_environment_ground()


func _build_environment_ground() -> void:
	_add_box(Vector3.ZERO, Vector3(8000, 0.4, 8000), _make_mat(Color(0.22, 0.34, 0.20, 1)))


func _add_box(pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


# ---------------------------------------------------------------------------
# Converted textures
# ---------------------------------------------------------------------------
func _build_materials(track: Dictionary) -> void:
	var flags: Dictionary = track.get("texture_flags", {})
	for tex_name in flags.keys():
		var file_path: String = data_dir + "/textures/" + str(tex_name)
		if not ResourceLoader.exists(file_path):
			continue
		var tex := load(file_path) as Texture2D
		if tex == null:
			continue
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = tex
		# NR2003 textures were authored for the game's own lighting; tone them down
		# slightly under the brighter DKRally sun.
		mat.albedo_color = Color(0.75, 0.75, 0.75, 1.0)
		mat.roughness = 0.9
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.texture_repeat = true
		var f: Dictionary = flags[tex_name]
		if bool(f.get("alpha", false)):
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			mat.alpha_scissor_threshold = 0.5
		_materials[str(tex_name)] = mat
	_fallback_material()


func _fallback_material() -> void:
	if _materials.has(""):
		return
	_materials[""] = _make_mat(Color(0.55, 0.55, 0.55, 1))


func _mat_for(tex_name: String) -> Material:
	if tex_name != "" and _materials.has(tex_name):
		return _materials[tex_name]
	return _materials[""]


# ---------------------------------------------------------------------------
# Real PTF geometry: textured road / kerb / wall quads
# ---------------------------------------------------------------------------
func _build_quads(quads: Array) -> void:
	var groups: Dictionary = {}
	for q in quads:
		var tex: String = str(q.get("tex", ""))
		if not groups.has(tex):
			groups[tex] = []
		groups[tex].append(q)
	for tex in groups.keys():
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for q in groups[tex]:
			var p: Array = q["p"]
			var uv: Array = q["uv"]
			_add_quad_uv(st,
				Vector3(p[0], p[1], p[2]), Vector3(p[3], p[4], p[5]),
				Vector3(p[6], p[7], p[8]), Vector3(p[9], p[10], p[11]),
				Vector2(uv[0], uv[1]), Vector2(uv[2], uv[3]),
				Vector2(uv[4], uv[5]), Vector2(uv[6], uv[7]))
		st.generate_normals()
		var mesh := st.commit()
		var mi := MeshInstance3D.new()
		mi.name = "Surface_" + str(tex).get_basename()
		mi.mesh = mesh
		mi.material_override = _mat_for(str(tex))
		if groups[tex].size() > 0 and bool(groups[tex][0].get("wall", false)):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _add_quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	# Reverse winding so generate_normals() yields +Y for flat surfaces.
	st.set_uv(ua); st.add_vertex(a)
	st.set_uv(uc); st.add_vertex(c)
	st.set_uv(ub); st.add_vertex(b)
	st.set_uv(ua); st.add_vertex(a)
	st.set_uv(ud); st.add_vertex(d)
	st.set_uv(uc); st.add_vertex(c)


# ---------------------------------------------------------------------------
# Collision, start line and spawn markers
# ---------------------------------------------------------------------------
func _build_collision() -> void:
	var road_body := StaticBody3D.new()
	road_body.name = "RoadCollision"
	road_body.collision_layer = 1
	road_body.collision_mask = 1
	add_child(road_body)
	var n := _centerline.size() - 1
	for i in range(n):
		var a: Vector2 = _centerline[i]
		var b: Vector2 = _centerline[i + 1]
		var d: Vector2 = (b - a).normalized()
		var length: float = a.distance_to(b)
		var angle := atan2(d.x, d.y)
		var mid: Vector2 = (a + b) * 0.5
		var shape := BoxShape3D.new()
		shape.size = Vector3(road_width, ROAD_THICKNESS, length + 0.8)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = Transform3D(Basis(Vector3.UP, angle), Vector3(mid.x, _segment_height(i) - ROAD_THICKNESS * 0.5, mid.y))
		road_body.add_child(cs)


func _build_start_finish() -> void:
	var a: Vector2 = _centerline[0]
	var b: Vector2 = _centerline[1]
	var d: Vector2 = (b - a).normalized()
	var side := Vector2(-d.y, d.x)
	var angle := atan2(d.x, d.y)
	var white := _make_mat(Color(0.92, 0.92, 0.88, 1), 0.85)
	var dark := _make_mat(Color(0.12, 0.12, 0.12, 1), 0.9)
	var cells := 12
	var cell_w := road_width / float(cells)
	for i in range(cells):
		var off := -road_width * 0.5 + (float(i) + 0.5) * cell_w
		var p := a + side * off
		var box := BoxMesh.new()
		box.size = Vector3(cell_w, 0.025, 1.2)
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = white if i % 2 == 0 else dark
		mi.transform = Transform3D(Basis(Vector3.UP, angle), Vector3(p.x, _start_height() + 0.03, p.y))
		add_child(mi)

	var gantry := Node3D.new()
	var gpos: Vector2 = a + d * 12.0
	gantry.transform = Transform3D(Basis(Vector3.UP, angle), Vector3(gpos.x, _start_height(), gpos.y))
	add_child(gantry)
	var post := _make_mat(Color(0.85, 0.85, 0.83, 1))
	var beam := _make_mat(Color(0.78, 0.16, 0.13, 1))
	for sgn in [-1.0, 1.0]:
		_add_child_box(gantry, Vector3(sgn * (road_width * 0.5 + 1.0), 2.5, 0), Vector3(0.35, 5.0, 0.35), post)
	_add_child_box(gantry, Vector3(0, 5.2, 0), Vector3(road_width + 2.5, 0.9, 0.4), beam)


func _add_child_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


func _build_markers() -> void:
	var a: Vector2 = _centerline[0]
	var b: Vector2 = _centerline[1]
	var d: Vector2 = (b - a).normalized()
	var yaw := atan2(-d.x, -d.y) # car forward is -Z

	var spawn := Marker3D.new()
	spawn.name = "SpawnPoint"
	spawn.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(a.x, _start_height() + 1.5, a.y))
	add_child(spawn)

	var preview := Marker3D.new()
	preview.name = "PreviewPoint"
	var p: Vector2 = a + d * 20.0 + Vector2(-d.y, d.x) * 2.0
	preview.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, _start_height() + 1.5, p.y))
	add_child(preview)


# ---------------------------------------------------------------------------
# Real 3DO models at their NR2003 TSO placements
# ---------------------------------------------------------------------------
func _build_objects(objects: Dictionary, placements: Array) -> void:
	for file_name in objects.keys():
		var template := Node3D.new()
		template.name = str(file_name)
		for m in objects[file_name]:
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var pos: Array = m["positions"]
			var uv: Array = m["uvs"]
			var idx: Array = m["indices"]
			for t in range(0, idx.size(), 3):
				for k in range(3):
					var vi: int = int(idx[t + k])
					st.set_uv(Vector2(uv[vi * 2], uv[vi * 2 + 1]))
					st.add_vertex(Vector3(pos[vi * 3], pos[vi * 3 + 1], pos[vi * 3 + 2]))
			st.generate_normals()
			var mi := MeshInstance3D.new()
			mi.mesh = st.commit()
			mi.material_override = _mat_for(str(m.get("tex", "")))
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			template.add_child(mi)
		_templates[str(file_name)] = template

	var root := Node3D.new()
	root.name = "TSO_Objects"
	add_child(root)
	var placed := 0
	for p in placements:
		var file_name: String = str(p.get("file", ""))
		if not _templates.has(file_name):
			continue
		var inst: Node3D = (_templates[file_name] as Node3D).duplicate()
		var pos: Array = p["pos"]
		inst.position = Vector3(pos[0], pos[1], pos[2])
		inst.rotation.y = float(p.get("yaw", 0.0))
		root.add_child(inst)
		placed += 1
	print("[%s] placed %d TSO instances" % [track_label, placed])
