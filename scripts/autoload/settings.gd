extends Node
## Global settings (prototype stub).
## GDD: управление, камеры, графика, звук, ассисты, сложность, язык, тач-раскладка.

# Assists — ВСЕ выключены по умолчанию (GDD 3.4). Включаются вручную
# в панели ассистов на экране (scripts/ui/hud.gd).
var assist_steering: bool = false    # steering: предел угла по сцеплению на скорости
var assist_traction: bool = false    # traction: предел тяги + traction brake
var assist_drift: bool = false       # drift: intent, handbrake limit, отпускание ассистов
var assist_abs: bool = false         # brakes/ABS: предел тормозного момента
var assist_steering_help: bool = false # сглаживание руля для клавиатуры
var assist_pedal_ramps: bool = false   # плавные педали (Keyboard input and pedal ramps)
var assist_auto_clutch: bool = false   # автомат КПП (переключения), не является ассистом VF
var assist_stability: bool = false
var assist_auto_countersteer: bool = false


func assist_strength(which: String) -> float:
	# 0..1, как strength в Vehicle Fundamentals ("What an assist does").
	match which:
		"steering": return 1.0 if assist_steering else 0.0
		"traction": return 1.0 if assist_traction else 0.0
		"drift": return 1.0 if assist_drift else 0.0
		"brakes": return 1.0 if assist_abs else 0.0
		_: return 0.0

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
