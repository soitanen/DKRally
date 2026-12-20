extends Node3D
class_name WheelGenerator
## Procedurally builds a 3D wheel (tire + rim) from real-world size specs.
##
## Tire format example:  175/60R13  (width_mm / aspect% R rim_diameter_inch)
## Rim format example:   5.5x13 ET35 4x98 (width_in x diameter_in ET offset_mm bolts x PCD_mm)

@export_group("Tire")
@export var tire_width_mm: float = 175.0
@export var tire_aspect_percent: float = 60.0
@export var tire_rim_diameter_inch: float = 13.0

@export_group("Rim")
@export var rim_width_inch: float = 5.5
@export var rim_diameter_inch: float = 13.0
@export var rim_offset_mm: float = 35.0
@export var rim_bolts_count: int = 4
@export var rim_pcd_mm: float = 98.0
@export var rim_center_bore_mm: float = 58.6

@export_group("Visual")
@export var segments_radial: int = 32
@export var segments_profile: int = 10
@export var tire_color: Color = Color(0.08, 0.08, 0.08, 1.0)
@export var rim_color: Color = Color(0.75, 0.76, 0.78, 1.0)
@export var bolt_color: Color = Color(0.55, 0.55, 0.58, 1.0)

var _tire_mesh_instance: MeshInstance3D
var _rim_mesh_instance: MeshInstance3D
var _bolts_mesh_instance: MeshInstance3D


func _ready() -> void:
	rebuild()


func rebuild() -> void:
	# Clear previous generated meshes.
	for c: Node in get_children():
		remove_child(c)
		c.free()

	var spec := get_specs()
	_tire_mesh_instance = MeshInstance3D.new()
	_tire_mesh_instance.name = "Tire"
	_tire_mesh_instance.mesh = _build_tire_mesh(spec)
	_tire_mesh_instance.material_override = _make_material(tire_color, 0.9, 0.05)
	add_child(_tire_mesh_instance)

	_rim_mesh_instance = MeshInstance3D.new()
	_rim_mesh_instance.name = "Rim"
	_rim_mesh_instance.mesh = _build_rim_mesh(spec)
	_rim_mesh_instance.material_override = _make_material(rim_color, 0.35, 0.6)
	add_child(_rim_mesh_instance)

	_bolts_mesh_instance = MeshInstance3D.new()
	_bolts_mesh_instance.name = "Bolts"
	_bolts_mesh_instance.mesh = _build_bolts_mesh(spec)
	_bolts_mesh_instance.material_override = _make_material(bolt_color, 0.4, 0.7)
	add_child(_bolts_mesh_instance)


func get_specs() -> Dictionary:
	var tire_width_m := tire_width_mm / 1000.0
	var sidewall_m := tire_width_mm * (tire_aspect_percent / 100.0) / 1000.0
	var rim_diameter_m := tire_rim_diameter_inch * 0.0254
	var rim_radius_m := rim_diameter_m * 0.5
	var outer_radius_m := rim_radius_m + sidewall_m
	var rim_width_m := rim_width_inch * 0.0254
	var offset_m := rim_offset_mm / 1000.0
	return {
		"tire_width_m": tire_width_m,
		"sidewall_m": sidewall_m,
		"rim_radius_m": rim_radius_m,
		"outer_radius_m": outer_radius_m,
		"rim_width_m": rim_width_m,
		"offset_m": offset_m,
		"pcd_m": rim_pcd_mm / 1000.0,
		"bolts": rim_bolts_count,
		"center_bore_m": rim_center_bore_mm / 1000.0,
	}


func get_outer_radius_m() -> float:
	return float(get_specs()["outer_radius_m"])


func get_tire_width_m() -> float:
	return float(get_specs()["tire_width_m"])


func set_from_tire_string(s: String) -> bool:
	# Accepts "175/60R13", "175/60/R13", "175/60 R13"
	var cleaned := s.strip_edges().to_upper().replace(" ", "")
	var re := RegEx.new()
	var err := re.compile("^(\\d+(?:\\.\\d+)?)\\/(\\d+(?:\\.\\d+)?)[\\/]?R(\\d+(?:\\.\\d+)?)$")
	if err != OK:
		return false
	var m := re.search(cleaned)
	if m == null:
		return false
	tire_width_mm = float(m.get_string(1))
	tire_aspect_percent = float(m.get_string(2))
	tire_rim_diameter_inch = float(m.get_string(3))
	# Keep rim diameter in sync by default
	rim_diameter_inch = tire_rim_diameter_inch
	return true


func set_from_rim_string(s: String) -> bool:
	# Accepts "5.5x13 ET35 4x98", "5.5Jx13 ET35 4x98", "5,5x13 ET35 4x98"
	var cleaned := s.strip_edges().to_upper().replace(",", ".")
	var re := RegEx.new()
	var err := re.compile("^(\\d+(?:\\.\\d+)?)[A-Z]*X(\\d+(?:\\.\\d+)?)\\s+ET(-?\\d+(?:\\.\\d+)?)\\s+(\\d+)X(\\d+(?:\\.\\d+)?)$")
	if err != OK:
		return false
	var m := re.search(cleaned)
	if m == null:
		return false
	rim_width_inch = float(m.get_string(1))
	rim_diameter_inch = float(m.get_string(2))
	rim_offset_mm = float(m.get_string(3))
	rim_bolts_count = int(m.get_string(4))
	rim_pcd_mm = float(m.get_string(5))
	tire_rim_diameter_inch = rim_diameter_inch
	return true


func _make_material(color: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	# Double-sided so mirrored left wheels render correctly.
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


func _build_tire_mesh(spec: Dictionary) -> ArrayMesh:
	# Cross-section profile in (axial_x, radius_y). Revolved around X axis.
	var half_w: float = spec["tire_width_m"] * 0.5
	var r_in: float = spec["rim_radius_m"] + 0.01
	var r_out: float = spec["outer_radius_m"]
	var shoulder_r: float = spec["sidewall_m"] * 0.35

	# Profile points (outer surface), from inner-left to inner-right around the outside.
	var profile: PackedVector2Array = PackedVector2Array([
		Vector2(-half_w * 0.85, r_in),
		Vector2(-half_w, r_in + shoulder_r * 0.5),
		Vector2(-half_w, r_out - shoulder_r),
		Vector2(-half_w * 0.7, r_out - shoulder_r * 0.2),
		Vector2(-half_w * 0.3, r_out),
		Vector2(0.0, r_out),
		Vector2(half_w * 0.3, r_out),
		Vector2(half_w * 0.7, r_out - shoulder_r * 0.2),
		Vector2(half_w, r_out - shoulder_r),
		Vector2(half_w, r_in + shoulder_r * 0.5),
		Vector2(half_w * 0.85, r_in),
	])

	# Close inner side
	profile.append(Vector2(-half_w * 0.85, r_in))

	return _lathe_profile(profile, segments_radial, true)


func _build_rim_mesh(spec: Dictionary) -> ArrayMesh:
	var rim_r: float = spec["rim_radius_m"]
	var half_w: float = spec["rim_width_m"] * 0.5
	var offset: float = spec["offset_m"]
	var hub_r: float = maxf(spec["center_bore_m"] * 0.5 + 0.02, 0.045)
	var disc_x: float = offset # mounting surface offset from centerline

	# Rim barrel profile (outer shell) + center disc.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Barrel (simplified): outer and inner cylindrical surfaces.
	var r_outer := rim_r
	var r_inner := rim_r - 0.012
	_add_cylinder_band(st, -half_w, half_w, r_outer, r_outer, segments_radial, false) # outer
	_add_cylinder_band(st, -half_w, half_w, r_inner, r_inner, segments_radial, true)  # inner

	# Lip flanges
	_add_ring_disc(st, -half_w, r_inner, r_outer + 0.008, segments_radial, false)
	_add_ring_disc(st, half_w, r_inner, r_outer + 0.008, segments_radial, true)

	# Center disc
	var disc_thickness := 0.012
	_add_ring_disc(st, disc_x - disc_thickness * 0.5, hub_r, r_inner - 0.005, segments_radial, true)
	_add_ring_disc(st, disc_x + disc_thickness * 0.5, hub_r, r_inner - 0.005, segments_radial, false)
	_add_cylinder_band(st, disc_x - disc_thickness * 0.5, disc_x + disc_thickness * 0.5, hub_r, hub_r, segments_radial, true)

	# Simple spokes (boxes approximated as quads)
	var spokes := maxi(rim_bolts_count, 4)
	var spoke_inner := hub_r + 0.01
	var spoke_outer := r_inner - 0.015
	for i in range(spokes):
		var a := TAU * float(i) / float(spokes)
		_add_spoke(st, disc_x, a, spoke_inner, spoke_outer, 0.035, disc_thickness * 0.6)

	st.generate_normals()
	return st.commit()


func _build_bolts_mesh(spec: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pcd_r: float = spec["pcd_m"] * 0.5
	var disc_x: float = spec["offset_m"]
	var bolt_r := 0.007
	var bolt_len := 0.018
	var count := maxi(spec["bolts"], 3)

	for i in range(count):
		var a := TAU * float(i) / float(count)
		var cy := cos(a) * pcd_r
		var cz := sin(a) * pcd_r
		_add_bolt(st, Vector3(disc_x + 0.006, cy, cz), bolt_r, bolt_len, 10)

	st.generate_normals()
	return st.commit()


func _lathe_profile(profile: PackedVector2Array, segments: int, close_loop: bool) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := profile.size()
	var m := n - 1
	if close_loop:
		m = n - 1 # last point repeats first in our profile

	for seg in range(segments):
		var a0 := TAU * float(seg) / float(segments)
		var a1 := TAU * float(seg + 1) / float(segments)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		for i in range(m):
			var p0 := profile[i]
			var p1 := profile[i + 1]
			if p0.distance_to(p1) < 0.00001:
				continue
			var v00 := Vector3(p0.x, p0.y * c0, p0.y * s0)
			var v01 := Vector3(p0.x, p0.y * c1, p0.y * s1)
			var v10 := Vector3(p1.x, p1.y * c0, p1.y * s0)
			var v11 := Vector3(p1.x, p1.y * c1, p1.y * s1)
			# Two triangles
			_add_quad(st, v00, v10, v11, v01)

	st.generate_normals()
	return st.commit()


func _add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
	st.add_vertex(a)
	st.add_vertex(c)
	st.add_vertex(d)


func _add_cylinder_band(st: SurfaceTool, x0: float, x1: float, r0: float, r1: float, segments: int, invert: bool = false) -> void:
	for seg in range(segments):
		var a0 := TAU * float(seg) / float(segments)
		var a1 := TAU * float(seg + 1) / float(segments)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var v00 := Vector3(x0, r0 * c0, r0 * s0)
		var v01 := Vector3(x0, r0 * c1, r0 * s1)
		var v10 := Vector3(x1, r1 * c0, r1 * s0)
		var v11 := Vector3(x1, r1 * c1, r1 * s1)
		if invert:
			_add_quad(st, v00, v01, v11, v10)
		else:
			_add_quad(st, v00, v10, v11, v01)


func _add_ring_disc(st: SurfaceTool, x: float, r_in: float, r_out: float, segments: int, face_positive_x: bool) -> void:
	for seg in range(segments):
		var a0 := TAU * float(seg) / float(segments)
		var a1 := TAU * float(seg + 1) / float(segments)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var inner0 := Vector3(x, r_in * c0, r_in * s0)
		var inner1 := Vector3(x, r_in * c1, r_in * s1)
		var outer0 := Vector3(x, r_out * c0, r_out * s0)
		var outer1 := Vector3(x, r_out * c1, r_out * s1)
		if face_positive_x:
			_add_quad(st, inner0, outer0, outer1, inner1)
		else:
			_add_quad(st, inner0, inner1, outer1, outer0)


func _add_spoke(st: SurfaceTool, x: float, angle: float, r_in: float, r_out: float, width: float, thickness: float) -> void:
	# Spoke as a thin box-like prism aligned radially.
	var dir := Vector3(0, cos(angle), sin(angle))
	var side := Vector3(0, -sin(angle), cos(angle))
	var half_t := thickness * 0.5
	var half_w := width * 0.5

	var p := [
		Vector3(x - half_t, 0, 0) + dir * r_in + side * half_w,
		Vector3(x - half_t, 0, 0) + dir * r_out + side * half_w,
		Vector3(x - half_t, 0, 0) + dir * r_out - side * half_w,
		Vector3(x - half_t, 0, 0) + dir * r_in - side * half_w,
		Vector3(x + half_t, 0, 0) + dir * r_in + side * half_w,
		Vector3(x + half_t, 0, 0) + dir * r_out + side * half_w,
		Vector3(x + half_t, 0, 0) + dir * r_out - side * half_w,
		Vector3(x + half_t, 0, 0) + dir * r_in - side * half_w,
	]
	# front (-x)
	_add_quad(st, p[0], p[1], p[2], p[3])
	# back (+x)
	_add_quad(st, p[4], p[7], p[6], p[5])
	# sides
	_add_quad(st, p[0], p[4], p[5], p[1])
	_add_quad(st, p[1], p[5], p[6], p[2])
	_add_quad(st, p[2], p[6], p[7], p[3])
	_add_quad(st, p[3], p[7], p[4], p[0])


func _add_bolt(st: SurfaceTool, center: Vector3, radius: float, length: float, segments: int) -> void:
	# Small cylinder pointing outward (+X) from disc.
	var x0 := center.x
	var x1 := center.x + length
	for seg in range(segments):
		var a0 := TAU * float(seg) / float(segments)
		var a1 := TAU * float(seg + 1) / float(segments)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var v00 := Vector3(x0, center.y + radius * c0, center.z + radius * s0)
		var v01 := Vector3(x0, center.y + radius * c1, center.z + radius * s1)
		var v10 := Vector3(x1, center.y + radius * c0, center.z + radius * s0)
		var v11 := Vector3(x1, center.y + radius * c1, center.z + radius * s1)
		_add_quad(st, v00, v10, v11, v01)
	# cap
	for seg in range(segments):
		var a0 := TAU * float(seg) / float(segments)
		var a1 := TAU * float(seg + 1) / float(segments)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var v0 := Vector3(x1, center.y + radius * c0, center.z + radius * s0)
		var v1 := Vector3(x1, center.y + radius * c1, center.z + radius * s1)
		st.add_vertex(Vector3(x1, center.y, center.z))
		st.add_vertex(v0)
		st.add_vertex(v1)


