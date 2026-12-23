extends RefCounted
class_name CarRegistry
## Scans res://cars/ for car folders (one folder = one car).
## A valid car folder contains car.json.

const CARS_DIR := "res://cars"


static func list_cars() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var dir := DirAccess.open(CARS_DIR)
	if dir == null:
		push_warning("CarRegistry: cannot open %s" % CARS_DIR)
		return result
	dir.list_dir_begin()
	var names: Array[String] = []
	while true:
		var name := dir.get_next()
		if name == "":
			break
		if name.begins_with("."):
			continue
		if dir.current_is_dir():
			names.append(name)
	dir.list_dir_end()
	names.sort()

	for car_id in names:
		var car_dir := CARS_DIR + "/" + car_id
		var cfg_path := car_dir + "/car.json"
		if not FileAccess.file_exists(cfg_path):
			continue
		var info := load_car_info(car_dir)
		if info.is_empty():
			info = {"id": car_id, "name": car_id, "dir": car_dir, "config_path": cfg_path}
		result.append(info)
	return result


static func load_car_info(car_dir: String) -> Dictionary:
	var cfg_path := car_dir.rstrip("/") + "/car.json"
	var info: Dictionary = {
		"id": car_dir.get_file(),
		"name": car_dir.get_file(),
		"dir": car_dir.rstrip("/"),
		"config_path": cfg_path,
		"model_path": car_dir.rstrip("/") + "/model.tscn",
	}
	if not FileAccess.file_exists(cfg_path):
		return {}
	var file := FileAccess.open(cfg_path, FileAccess.READ)
	if file == null:
		return info
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) == TYPE_DICTIONARY:
		var cfg: Dictionary = parsed
		info["name"] = str(cfg.get("name", info["name"]))
		info["mass_kg"] = float(cfg.get("mass_kg", 0.0))
	return info


static func random_car() -> Dictionary:
	var cars := list_cars()
	if cars.is_empty():
		return {}
	return cars[randi() % cars.size()]
