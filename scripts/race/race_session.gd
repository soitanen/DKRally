extends Node3D
## Race/session scene: loads selected track, spawns selected car, attaches HUD.

const PLAYER_CAR_SCENE := preload("res://scenes/car/player_car.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const CarRegistry = preload("res://scripts/car/car_registry.gd")
const TrackRegistry = preload("res://scripts/race/track_registry.gd")

@onready var track_root: Node3D = $TrackRoot
@onready var cars_root: Node3D = $CarsRoot

var _car: Node3D
var _track: Node3D
var _spawn_transform: Transform3D = Transform3D.IDENTITY


func _ready() -> void:
	_load_track()
	_spawn_car()
	_add_hud()
	GameState.start_stage()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		# Return to menu on Esc for now (pause menu can be added later).
		get_tree().paused = false
		get_tree().change_scene_to_file("res://scenes/menu/main_menu.tscn")


func _load_track() -> void:
	var track_path := GameState.selected_track_scene
	if track_path == "" or not ResourceLoader.exists(track_path):
		# Fallback to first available track.
		var tracks := TrackRegistry.list_tracks()
		if tracks.is_empty():
			push_error("RaceSession: no tracks found")
			return
		track_path = str(tracks[0]["scene_path"])
		GameState.selected_track_scene = track_path

	var packed := load(track_path) as PackedScene
	if packed == null:
		push_error("RaceSession: failed to load track: %s" % track_path)
		return
	_track = packed.instantiate() as Node3D
	track_root.add_child(_track)

	var spawn := _track.find_child("SpawnPoint", true, false)
	if spawn is Node3D:
		_spawn_transform = (spawn as Node3D).global_transform
	else:
		_spawn_transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))


func _spawn_car() -> void:
	_car = PLAYER_CAR_SCENE.instantiate()
	var car_dir := GameState.selected_car_dir
	if car_dir == "":
		var car := CarRegistry.random_car()
		car_dir = str(car.get("dir", "res://cars/vaz_21083"))
		GameState.selected_car_dir = car_dir
		GameState.selected_car_id = str(car.get("id", "vaz_21083"))
	_car.set("car_dir", car_dir)
	# Also set config path for compatibility.
	_car.set("car_config_path", car_dir.rstrip("/") + "/car.json")
	cars_root.add_child(_car)
	_car.global_transform = _spawn_transform
	if _car.has_method("reset_to_transform"):
		_car.reset_to_transform(_spawn_transform)
	if _car.has_signal("reset_requested"):
		_car.connect("reset_requested", Callable(self, "_on_reset_requested"))


func _add_hud() -> void:
	var hud := HUD_SCENE.instantiate()
	add_child(hud)


func _on_reset_requested() -> void:
	if _car and _car.has_method("reset_to_transform"):
		_car.reset_to_transform(_spawn_transform)
		GameState.start_stage()
