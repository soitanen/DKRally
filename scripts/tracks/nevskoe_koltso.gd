extends Node3D
## "Невское кольцо" (Neva Ring), Saint Petersburg — reconstructed from aerial photo
## of the 1993 configuration (2670 m, 13 turns), around Kirov Stadium on Krestovsky Island.
## Road centerline was digitized from Невское-кольцо.jpg and scaled to 2670 m lap length.
## Reference: https://ru.wikipedia.org/wiki/Невское_кольцо
##            http://www.ussr-autosport.ru/tracks/nevskoe_koltso.html

const ROAD_WIDTH := 12.0
const ROAD_THICKNESS := 0.2
const KERB_WIDTH := 0.6
const KERB_HEIGHT := 0.1
const SUBDIVISIONS := 3

# Centerline control points in meters (X east, Z south), traced clockwise from start/finish.
const CONTROL_POINTS := [
	Vector2(14.8, 192.5), Vector2(88.8, 192.5), Vector2(162.8, 192.5),
	Vector2(177.7, 207.3), Vector2(192.5, 222.1), Vector2(207.3, 236.9),
	Vector2(222.1, 251.7), Vector2(236.9, 266.5), Vector2(251.7, 281.3),
	Vector2(266.5, 310.9), Vector2(266.5, 325.7), Vector2(251.7, 340.5),
	Vector2(236.9, 355.3), Vector2(207.3, 340.5), Vector2(192.5, 325.7),
	Vector2(162.8, 310.9), Vector2(148.0, 296.1), Vector2(103.6, 281.3),
	Vector2(44.4, 281.3), Vector2(-14.8, 281.3), Vector2(-74.0, 281.3),
	Vector2(-103.6, 266.5), Vector2(-133.2, 251.7), Vector2(-162.8, 236.9),
	Vector2(-192.5, 222.1), Vector2(-222.1, 192.5), Vector2(-236.9, 162.8),
	Vector2(-236.9, 133.2), Vector2(-251.7, 103.6), Vector2(-266.5, 74.0),
	Vector2(-266.5, 14.8), Vector2(-266.5, -44.4), Vector2(-266.5, -88.8),
	Vector2(-251.7, -133.2), Vector2(-251.7, -162.8), Vector2(-222.1, -177.7),
	Vector2(-192.5, -192.5), Vector2(-177.7, -207.3), Vector2(-177.7, -236.9),
	Vector2(-177.7, -266.5), Vector2(-162.8, -281.3), Vector2(-133.2, -296.1),
	Vector2(-103.6, -310.9), Vector2(-74.0, -325.7), Vector2(-29.6, -340.5),
	Vector2(29.6, -355.3), Vector2(88.8, -340.5), Vector2(133.2, -325.7),
	Vector2(133.2, -296.1), Vector2(133.2, -266.5), Vector2(118.4, -251.7),
	Vector2(88.8, -251.7), Vector2(59.2, -281.3), Vector2(44.4, -310.9),
	Vector2(29.6, -296.1), Vector2(0.0, -281.3), Vector2(-14.8, -266.5),
	Vector2(-44.4, -251.7), Vector2(-74.0, -236.9), Vector2(-88.8, -222.1),
	Vector2(-103.6, -207.3), Vector2(-118.4, -192.5), Vector2(-133.2, -177.7),
	Vector2(-148.0, -162.8), Vector2(-162.8, -118.4), Vector2(-177.7, -44.4),
	Vector2(-177.7, 29.6), Vector2(-177.7, 103.6), Vector2(-162.8, 148.0),
	Vector2(-133.2, 192.5), Vector2(-59.2, 192.5), Vector2(14.8, 192.5),
]

var _centerline: PackedVector2Array = PackedVector2Array()
var _road_mat: StandardMaterial3D
var _kerb_red: StandardMaterial3D
var _kerb_white: StandardMaterial3D
var _line_mat: StandardMaterial3D


func _ready() -> void:
	_build_centerline()
	_build_environment()
	_build_stadium()
	_build_road()
	_build_start_finish()
	_build_trees()
	_build_markers()
	print("[NevaRing] lap length = %.1f m, segments = %d" % [_lap_length(), _centerline.size() - 1])


func _catmull_rom(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _build_centerline() -> void:
	var n := CONTROL_POINTS.size() - 1 # last point duplicates first
	for i in range(n):
		var p0: Vector2 = CONTROL_POINTS[maxi(i - 1, 0)]
		var p1: Vector2 = CONTROL_POINTS[i]
		var p2: Vector2 = CONTROL_POINTS[i + 1]
		var p3: Vector2 = CONTROL_POINTS[mini(i + 2, n)]
		for s in range(SUBDIVISIONS):
			_centerline.append(_catmull_rom(p0, p1, p2, p3, float(s) / float(SUBDIVISIONS)))
	_centerline.append(CONTROL_POINTS[0])


func _lap_length() -> float:
	var total := 0.0
	for i in range(1, _centerline.size()):
		total += _centerline[i].distance_to(_centerline[i - 1])
	return total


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
	sun.position = Vector3(0.0, 120.0, 0.0)
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	sun.light_energy = 1.35
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	add_child(sun)

	# Gulf of Finland / Malaya Neva water
	_add_box(Vector3(0, -0.65, 0), Vector3(2600, 0.4, 2600), _make_mat(Color(0.10, 0.22, 0.30, 1), 0.25, 0.1), null)

	# Krestovsky Island ground (park)
	_add_box(Vector3(0, -0.35, 0), Vector3(720, 0.4, 860), _make_mat(Color(0.22, 0.34, 0.20, 1)), null)

	# Northern water channel (Malaya Neva)
	_add_box(Vector3(0, -0.30, -470), Vector3(2600, 0.4, 190), _make_mat(Color(0.10, 0.22, 0.30, 1), 0.25, 0.1), null)

	# Small pond / embankment near the southern tip
	_add_box(Vector3(320, -0.30, 380), Vector3(240, 0.4, 300), _make_mat(Color(0.10, 0.22, 0.30, 1), 0.25, 0.1), null)


func _add_box(pos: Vector3, size: Vector3, mat: Material, parent: Node) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	if parent:
		parent.add_child(mi)
	else:
		add_child(mi)
	return mi


func _build_stadium() -> void:
	# Kirov Stadium hill & bowl (stylized), centered inside the ring
	var bowl_mat := _make_mat(Color(0.58, 0.57, 0.54, 1), 0.95)
	var bowl := CylinderMesh.new()
	bowl.top_radius = 110.0
	bowl.bottom_radius = 140.0
	bowl.height = 12.0
	bowl.radial_segments = 48
	var bowl_mi := MeshInstance3D.new()
	bowl_mi.mesh = bowl
	bowl_mi.material_override = bowl_mat
	bowl_mi.position = Vector3(0, 5.5, 0)
	bowl_mi.scale = Vector3(1.05, 1.0, 0.85)
	add_child(bowl_mi)

	# Running track oval
	var track := CylinderMesh.new()
	track.top_radius = 88.0
	track.bottom_radius = 88.0
	track.height = 0.4
	track.radial_segments = 48
	var track_mi := MeshInstance3D.new()
	track_mi.mesh = track
	track_mi.material_override = _make_mat(Color(0.55, 0.24, 0.18, 1), 0.95)
	track_mi.position = Vector3(0, 11.8, 0)
	track_mi.scale = Vector3(1.05, 1.0, 0.85)
	add_child(track_mi)

	# Football field
	_add_box(Vector3(0, 12.2, 0), Vector3(115, 0.5, 65), _make_mat(Color(0.16, 0.42, 0.16, 1)), self)


func _make_asphalt_texture() -> ImageTexture:
	var size := 256
	var img := Image.create(size, size, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1958
	for y in range(size):
		for x in range(size):
			var v := 0.155 + rng.randf_range(-0.035, 0.035)
			if rng.randf() < 0.03:
				v += rng.randf_range(0.03, 0.07)
			img.set_pixel(x, y, Color(v, v, v * 1.03, 1.0))
	return ImageTexture.create_from_image(img)


func _build_road() -> void:
	_road_mat = _make_mat(Color(0.95, 0.95, 0.95, 1), 0.88)
	_road_mat.albedo_texture = _make_asphalt_texture()
	_kerb_red = _make_mat(Color(0.78, 0.16, 0.13, 1), 0.75)
	_kerb_white = _make_mat(Color(0.90, 0.90, 0.88, 1), 0.75)
	_line_mat = _make_mat(Color(0.92, 0.92, 0.88, 1), 0.85)

	var road_body := StaticBody3D.new()
	road_body.name = "RoadCollision"
	road_body.collision_layer = 1
	road_body.collision_mask = 1
	add_child(road_body)

	var road_st := SurfaceTool.new()
	road_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var line_st := SurfaceTool.new()
	line_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var n := _centerline.size() - 1
	var along := 0.0
	for i in range(n):
		var a: Vector2 = _centerline[i]
		var b: Vector2 = _centerline[i + 1]
		var d: Vector2 = (b - a).normalized()
		var side := Vector2(-d.y, d.x)
		var length: float = a.distance_to(b)
		var angle: float = atan2(d.x, d.y)
		var mid: Vector2 = (a + b) * 0.5

		# Collision box (slightly overlapping to avoid seams)
		var shape := BoxShape3D.new()
		shape.size = Vector3(ROAD_WIDTH, ROAD_THICKNESS, length + 0.8)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = Transform3D(Basis(Vector3.UP, angle), Vector3(mid.x, -ROAD_THICKNESS * 0.5, mid.y))
		road_body.add_child(cs)

		# Road surface quad (normals must face +Y: reverse winding for SurfaceTool)
		var a_l := a + side * (ROAD_WIDTH * 0.5)
		var a_r := a - side * (ROAD_WIDTH * 0.5)
		var b_l := b + side * (ROAD_WIDTH * 0.5)
		var b_r := b - side * (ROAD_WIDTH * 0.5)
		_add_quad_uv(road_st,
			Vector3(a_l.x, 0.0, a_l.y), Vector3(b_l.x, 0.0, b_l.y),
			Vector3(b_r.x, 0.0, b_r.y), Vector3(a_r.x, 0.0, a_r.y),
			Vector2(0.0, along / 4.0), Vector2(0.0, (along + length) / 4.0),
			Vector2(ROAD_WIDTH / 4.0, (along + length) / 4.0), Vector2(ROAD_WIDTH / 4.0, along / 4.0))

		# Solid white edge lines (0.25 m wide, 0.5 m from kerb)
		for sgn: float in [-1.0, 1.0]:
			var edge_off := sgn * (ROAD_WIDTH * 0.5 - 0.65)
			var ea_l := a + side * (edge_off + 0.125)
			var ea_r := a + side * (edge_off - 0.125)
			var eb_l := b + side * (edge_off + 0.125)
			var eb_r := b + side * (edge_off - 0.125)
			_add_quad_uv(line_st,
				Vector3(ea_l.x, 0.015, ea_l.y), Vector3(eb_l.x, 0.015, eb_l.y),
				Vector3(eb_r.x, 0.015, eb_r.y), Vector3(ea_r.x, 0.015, ea_r.y),
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)

		# Dashed center line
		if i % 2 == 0:
			var lpos := Vector3(mid.x, 0.018, mid.y)
			var line := BoxMesh.new()
			line.size = Vector3(0.22, 0.02, length * 0.85)
			var li := MeshInstance3D.new()
			li.mesh = line
			li.material_override = _line_mat
			li.transform = Transform3D(Basis(Vector3.UP, angle), lpos)
			add_child(li)

		# Kerbs (alternating red/white every ~4.5 m)
		var kerb_mat: Material = _kerb_red if (i / 2) % 2 == 0 else _kerb_white
		for sgn: float in [-1.0, 1.0]:
			var kpos: Vector2 = mid + side * (sgn * (ROAD_WIDTH * 0.5 + KERB_WIDTH * 0.5))
			_add_box(Vector3(kpos.x, KERB_HEIGHT * 0.5, kpos.y), Vector3(KERB_WIDTH, KERB_HEIGHT, length + 0.1), kerb_mat, self)

		along += length

	road_st.generate_normals()
	var road_mesh := road_st.commit()
	var road_mi := MeshInstance3D.new()
	road_mi.mesh = road_mesh
	road_mi.material_override = _road_mat
	add_child(road_mi)

	line_st.generate_normals()
	var line_mesh := line_st.commit()
	var line_mi := MeshInstance3D.new()
	line_mi.mesh = line_mesh
	line_mi.material_override = _line_mat
	add_child(line_mi)


func _add_quad_uv(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	# Reverse winding so SurfaceTool.generate_normals() yields +Y (upward) faces.
	st.set_uv(ua); st.add_vertex(a)
	st.set_uv(uc); st.add_vertex(c)
	st.set_uv(ub); st.add_vertex(b)
	st.set_uv(ua); st.add_vertex(a)
	st.set_uv(ud); st.add_vertex(d)
	st.set_uv(uc); st.add_vertex(c)


func _build_start_finish() -> void:
	var a: Vector2 = _centerline[0]
	var b: Vector2 = _centerline[1]
	var d: Vector2 = (b - a).normalized()
	var side := Vector2(-d.y, d.x)
	var angle := atan2(d.x, d.y)

	# Checkered start/finish line
	var cells := 12
	var cell_w := ROAD_WIDTH / float(cells)
	for i in range(cells):
		var off := -ROAD_WIDTH * 0.5 + (float(i) + 0.5) * cell_w
		var p := a + side * off
		var mat := _kerb_white if i % 2 == 0 else _road_mat
		var box := BoxMesh.new()
		box.size = Vector3(cell_w, 0.025, 1.2)
		var mi := MeshInstance3D.new()
		mi.mesh = box
		mi.material_override = mat
		mi.transform = Transform3D(Basis(Vector3.UP, angle), Vector3(p.x, 0.03, p.y))
		add_child(mi)

	# Simple start gantry (12 m ahead of start line so it doesn't hang over the camera)
	var gantry := Node3D.new()
	var gpos: Vector2 = a + d * 12.0
	gantry.transform = Transform3D(Basis(Vector3.UP, angle), Vector3(gpos.x, 0.0, gpos.y))
	add_child(gantry)
	for sgn in [-1.0, 1.0]:
		_add_box(Vector3(sgn * (ROAD_WIDTH * 0.5 + 1.0), 2.5, 0), Vector3(0.35, 5.0, 0.35), _kerb_white, gantry)
	_add_box(Vector3(0, 5.2, 0), Vector3(ROAD_WIDTH + 2.5, 0.9, 0.4), _kerb_red, gantry)


func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1958
	var trunk_mat := _make_mat(Color(0.26, 0.18, 0.11, 1))
	var foliage_mats := [
		_make_mat(Color(0.11, 0.25, 0.10, 1)),
		_make_mat(Color(0.15, 0.30, 0.12, 1)),
		_make_mat(Color(0.18, 0.28, 0.11, 1)),
	]
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.18
	trunk_mesh.bottom_radius = 0.25
	trunk_mesh.height = 2.4
	var crown_mesh := CylinderMesh.new()
	crown_mesh.top_radius = 0.1
	crown_mesh.bottom_radius = 1.8
	crown_mesh.height = 5.0
	crown_mesh.radial_segments = 7

	var placed := 0
	var attempts := 0
	while placed < 160 and attempts < 1800:
		attempts += 1
		var x := rng.randf_range(-330.0, 330.0)
		var z := rng.randf_range(-400.0, 400.0)
		# Skip stadium area
		if Vector2(x / 1.05, z / 0.85).length() < 140.0:
			continue
		# Skip road corridor
		var near_road := false
		for i in range(0, _centerline.size() - 1, 2):
			if _dist_to_segment(Vector2(x, z), _centerline[i], _centerline[i + 1]) < ROAD_WIDTH * 0.5 + 4.0:
				near_road = true
				break
		if near_road:
			continue
		var scale := rng.randf_range(0.75, 1.45)
		var tree := Node3D.new()
		tree.position = Vector3(x, 0.0, z)
		tree.scale = Vector3.ONE * scale
		var t := MeshInstance3D.new()
		t.mesh = trunk_mesh
		t.material_override = trunk_mat
		t.position.y = 1.2
		tree.add_child(t)
		var c := MeshInstance3D.new()
		c.mesh = crown_mesh
		c.material_override = foliage_mats[placed % foliage_mats.size()]
		c.position.y = 4.6
		tree.add_child(c)
		add_child(tree)
		placed += 1


func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _build_markers() -> void:
	var a: Vector2 = _centerline[0]
	var b: Vector2 = _centerline[1]
	var d: Vector2 = (b - a).normalized()
	var yaw := atan2(-d.x, -d.y) # car forward is -Z

	var spawn := Marker3D.new()
	spawn.name = "SpawnPoint"
	spawn.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(a.x, 1.5, a.y))
	add_child(spawn)

	var preview := Marker3D.new()
	preview.name = "PreviewPoint"
	var p: Vector2 = a + d * 20.0 + Vector2(-d.y, d.x) * 2.0
	preview.transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, 1.5, p.y))
	add_child(preview)
