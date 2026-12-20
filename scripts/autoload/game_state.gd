extends Node
## Global game state (prototype stub).
## GDD: Autoload GameState, Settings, Input, Audio, SaveSystem.

enum Mode { MENU, QUICK_RACE, TIME_TRIAL }

var current_mode: Mode = Mode.QUICK_RACE
var selected_car_id: String = "kern_1600"
var selected_stage_id: String = "prototype_test"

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
		"stage_id": selected_stage_id,
	}


func _process(delta: float) -> void:
	if stage_running:
		stage_time_sec += delta


func format_time(t: float) -> String:
	if t < 0.0:
		t = 0.0
	var minutes := int(t) / 60
	var seconds := int(t) % 60
	var millis := int(fmod(t, 1.0) * 1000.0)
	return "%02d:%02d.%03d" % [minutes, seconds, millis]
