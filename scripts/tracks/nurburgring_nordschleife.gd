extends "res://scripts/tracks/nr2003_track.gd"
## Нюрбургринг Нордшляйфе — настоящая трасса из NASCAR Racing 2003 Season.
## Сконвертировано из nurburg.dat: центрлайн (849 сегментов, 22.7 км),
## поперечные сечения X/F/W (включая реальные высоты 350–630 м),
## текстуры MIP и 918 расстановок 3DO-объектов.
## Данные: res://assets/tracks/nurburgring_nordschleife/.
## Конвертер: tools/nr2003/convert.js.

func _init() -> void:
	data_dir = "res://assets/tracks/nurburgring_nordschleife"
	road_width = 8.0
	track_label = "Nordschleife NR2003"


func _build_environment_ground() -> void:
	# Айфель: рельефный лесной массив, повторяющий высоты трассы из X-сечений.
	var half := 3800.0
	var cells := 40
	var verts: Array[Vector3] = []
	for iy in range(cells + 1):
		for ix in range(cells + 1):
			var x := -half + 2.0 * half * float(ix) / float(cells)
			var z := -half + 2.0 * half * float(iy) / float(cells)
			verts.append(Vector3(x, _terrain_height(x, z), z))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stride := cells + 1
	for iy in range(cells):
		for ix in range(cells):
			var i := iy * stride + ix
			_add_quad_uv(st, verts[i], verts[i + 1], verts[i + stride + 1], verts[i + stride],
				Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO)
	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = "Terrain"
	mi.mesh = st.commit()
	mi.material_override = _make_mat(Color(0.16, 0.28, 0.13, 1))
	add_child(mi)


func _terrain_height(x: float, z: float) -> float:
	# Сглаженная высота ближайших сегментов трассы (безрезкий рельеф Айфеля).
	var sum := 0.0
	var wsum := 0.0
	for i in range(_centerline.size() - 1):
		var p: Vector2 = _centerline[i]
		var dx: float = p.x - x
		var dz: float = p.y - z
		var w := 1.0 / (dx * dx + dz * dz + 40000.0)
		sum += _segment_height(i) * w
		wsum += w
	return sum / wsum - 3.0
