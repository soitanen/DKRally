extends Node
## Global settings (prototype stub).
## GDD: управление, камеры, графика, звук, ассисты, сложность, язык, тач-раскладка.

# Assists (all off by default per GDD 3.4)
var assist_auto_clutch: bool = true # prototype convenience; GDD default is off in full sim
var assist_abs: bool = false
var assist_stability: bool = false
var assist_steering_help: bool = true # keyboard smoothing aid for prototype
var assist_auto_countersteer: bool = false

# Steering
var steering_sensitivity: float = 1.0
var keyboard_steer_speed: float = 4.0
var keyboard_steer_return: float = 5.0

# Camera
var camera_fov: float = 70.0
var camera_shake: float = 0.4

# Audio (placeholders)
var volume_master_db: float = 0.0
var volume_engine_db: float = 0.0
var volume_tires_db: float = 0.0
var volume_copilot_db: float = 0.0


func apply_audio_bus(bus_name: String, db: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		AudioServer.set_bus_volume_db(idx, db)
