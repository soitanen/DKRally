extends "res://scripts/tracks/nr2003_track.gd"
## "Невское кольцо" / Neva Ring — настоящая трасса из NASCAR Racing 2003 Season
## (Neva Ring v4.0, Владимир Быстров). Сконвертировано из neva_ring.dat:
## центрлайн (221 сегмент), поперечные сечения X/F/W, текстуры MIP и
## расстановки 3DO-объектов. Данные: res://assets/tracks/neva_ring/.
## Конвертер: tools/nr2003/convert.js.

func _init() -> void:
	data_dir = "res://assets/tracks/neva_ring"
	road_width = 12.0
	track_label = "NevaRing NR2003"


func _build_environment_ground() -> void:
	# Финский залив / Малая Нева, остров и северная протока.
	_add_box(Vector3(0, -0.65, 0), Vector3(2600, 0.4, 2600), _make_mat(Color(0.10, 0.22, 0.30, 1), 0.25, 0.1))
	_add_box(Vector3(0, -0.35, 0), Vector3(760, 0.4, 900), _make_mat(Color(0.22, 0.34, 0.20, 1)))
	_add_box(Vector3(0, -0.30, -470), Vector3(2600, 0.4, 190), _make_mat(Color(0.10, 0.22, 0.30, 1), 0.25, 0.1))
	_add_box(Vector3(320, -0.30, 380), Vector3(240, 0.4, 300), _make_mat(Color(0.10, 0.22, 0.30, 1), 0.25, 0.1))
