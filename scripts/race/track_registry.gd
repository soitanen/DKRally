extends RefCounted
class_name TrackRegistry
## Scans res://scenes/tracks/ for track scenes.

const TRACKS_DIR := "res://scenes/tracks"


static func list_tracks() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var dir := DirAccess.open(TRACKS_DIR)
	if dir == null:
		push_warning("TrackRegistry: cannot open %s" % TRACKS_DIR)
		return result

	var files: Array[String] = []
	dir.list_dir_begin()
	while true:
		var name := dir.get_next()
		if name == "":
			break
		if dir.current_is_dir():
			continue
		if name.ends_with(".tscn"):
			files.append(name)
	dir.list_dir_end()
	files.sort()

	for file_name in files:
		var scene_path := TRACKS_DIR + "/" + file_name
		var id := file_name.get_basename()
		result.append({
			"id": id,
			"name": _display_name(id),
			"scene_path": scene_path,
		})
	return result


static func random_track() -> Dictionary:
	var tracks := list_tracks()
	if tracks.is_empty():
		return {}
	return tracks[randi() % tracks.size()]


static func _display_name(id: String) -> String:
	match id:
		"test_ground":
			return "Тестовый полигон"
		"nevskoe_koltso":
			return "Невское кольцо (1993, реконструкция)"
		"neva_ring":
			return "Невское кольцо (NR2003)"
		"nurburgring_nordschleife":
			return "Нюрбургринг Нордшляйфе (NR2003)"
		_:
			return id.capitalize()
