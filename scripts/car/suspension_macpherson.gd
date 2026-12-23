extends "res://scripts/car/suspension_axle.gd"
class_name SuspensionMacPherson
## Передняя независимая подвеска MacPherson (заготовка модели оси).
##
## Колёса не связаны между собой: coupling_force = 0. Кинематика (развал от
## хода и крена, подруливание) задаётся параметрами и может уточняться позже.

var camber_gain: float = 0.25
var bump_steer: float = -0.01


func configure(cfg: Dictionary) -> void:
	type = "macpherson"
	camber_gain = float(cfg.get("camber_gain", camber_gain))
	bump_steer = float(cfg.get("bump_steer", bump_steer))


func camber_angle(_i: int, compressions: Array[float], track_width: float) -> float:
	# Независимая подвеска частично компенсирует крен кузова (camber recovery).
	return -camber_gain * _roll(compressions, track_width)


func toe_angle(i: int, compressions: Array[float]) -> float:
	var sgn := -1.0 if i == _left() else 1.0
	return sgn * bump_steer * compressions[i]
