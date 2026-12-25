extends RefCounted
class_name SuspensionAxle
## Базовый класс модели подвески одной оси (два колеса).
##
## Физика машины остаётся лучевой (4 raycast-пружины), но модель оси может
## добавлять связи между колёсами, кинематику (развал/сход) и точку приложения
## силы пружины. Методы вызываются каждый физический тик из car_controller.gd.
##
## Индексы колёс: 0=FL, 1=FR, 2=RL, 3=RR.

var type: String = "independent"
var indices: Array[int] = []


func configure(_cfg: Dictionary) -> void:
	pass


## Дополнительная вертикальная сила на каждое колесо (Н), знак + вверх.
## compressions/compression_vels — массивы из 4 элементов, track_width — колея (м).
func coupling_force(_compressions: Array[float], _compression_vels: Array[float], _track_width: float) -> Array[float]:
	return [0.0, 0.0, 0.0, 0.0]


## Эффективный развал колеса относительно дороги (рад).
func camber_angle(_i: int, _compressions: Array[float], _track_width: float) -> float:
	return 0.0


## Коэффициент camber thrust: доля нормальной силы на радиан развала.
func camber_thrust_coeff() -> float:
	return 0.0


## Сход/развал от хода подвески (рад), прикладывается к rotation.y рейкаста.
func toe_angle(_i: int, _compressions: Array[float]) -> float:
	return 0.0


## Добавочная вертикальная сила от продольной геометрии рычагов (anti-squat / anti-lift), Н.
## Зависит от продольной силы шины, поэтому в статике равна нулю и не меняет
## распределение веса по осям.
func anti_geometry_force(_long_force: float) -> float:
	return 0.0


## Смещение точки приложения силы пружины в мировых координатах.
## ВНИМАНИЕ: перенос вертикальной силы пружины меняет СТАТИЧЕСКУЮ развесовку,
## поэтому для корректной модели здесь всегда нуль (геометрия рычагов должна
## влиять только через силы, зависящие от тяги/торможения).
func force_offset(_i: int, _compressions: Array[float], _basis: Basis) -> Vector3:
	return Vector3.ZERO


func _left() -> int:
	return indices[0] if indices.size() > 0 else 2


func _right() -> int:
	return indices[1] if indices.size() > 1 else 3


func _roll(compressions: Array[float], track_width: float) -> float:
	# Крен кузова относительно оси: положительный = правая сторона сжата сильнее.
	return (compressions[_right()] - compressions[_left()]) / maxf(track_width, 0.1)
