extends Node
## Global game state.
## GDD: Autoload GameState, Settings, Input, Audio, SaveSystem.

enum Mode { MENU, QUICK_RACE, TIME_TRIAL, CHAMPIONSHIP, RALLY }

var current_mode: Mode = Mode.MENU
var selected_car_id: String = "vaz_21083"
var selected_car_dir: String = "res://cars/vaz_21083"
var selected_track_id: String = "test_ground"
var selected_track_scene: String = "res://scenes/tracks/test_ground.tscn"

# Session timing
var stage_time_sec: float = 0.0
var stage_running: bool = false

# Last run summary
var last_result: Dictionary = {}


func start_stage() -> void:
	stage_time_sec = 0.0
	stage_running = true
	last_result = {}


func finish_stage() -> void:
	stage_running = false
	last_result = {
		"time_sec": stage_time_sec,
		"car_id": selected_car_id,
		"track_id": selected_track_id,
		"mode": current_mode,
	}


func _process(delta: float) -> void:
	if stage_running and not get_tree().paused:
		stage_time_sec += delta


func format_time(t: float) -> String:
	if t < 0.0:
		t = 0.0
	var minutes := int(t) / 60
	var seconds := int(t) % 60
	var millis := int(fmod(t, 1.0) * 1000.0)
	return "%02d:%02d.%03d" % [minutes, seconds, millis]


func set_selection(car: Dictionary, track: Dictionary) -> void:
	if not car.is_empty():
		selected_car_id = str(car.get("id", selected_car_id))
		selected_car_dir = str(car.get("dir", selected_car_dir))
	if not track.is_empty():
		selected_track_id = str(track.get("id", selected_track_id))
		selected_track_scene = str(track.get("scene_path", selected_track_scene))


func start_race(car: Dictionary, track: Dictionary, mode: Mode) -> void:
	current_mode = mode
	set_selection(car, track)
	stage_running = false
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/race/race.tscn")
