extends "res://scripts/car/suspension_axle.gd"
class_name SuspensionTorsionBeam
## Задняя полузависимая подвеска ВАЗ-2108/21083: торсионная (V-образная) балка
## с продольными рычагами, отдельные пружины и амортизаторы.
##
## Особенности, которые добавляет эта модель к базовой лучевой подвеске:
##  1. Крутильная связь колёс: при ходе одного колеса балка закручивается и
##     перераспределяет нагрузку на другое колесо (креновая жёсткость + демпфирование).
##  2. Ориентация колёс задаётся ЕДИНОЙ осью (линия между ступицами), а не
##     нормалью под каждым колесом: при наклоне балки оба колеса меняют развал
##     относительно своих поверхностей одинаково. camber thrust берётся из
##     реального развала колеса относительно плоскости контакта.
##     camber_gain даёт лишь малое закручивание балки (развал относительно оси).
##  3. Подруливание (bump steer / toe change) от хода рычага.
##  4. Геометрия продольного рычага: anti-lift момент при торможении, зависящий
##     от продольной силы шины (в статике равен нулю, развесовку не меняет).
##
## Параметры читаются из car.json → suspension.rear.

var torsion_stiffness: float = 18000.0   # Н·м/рад (крутильная жёсткость балки)
var torsion_damping: float = 900.0       # Н·м·с/рад
var trailing_arm_length: float = 0.55    # м (от переднего шарнира до ступицы)
var track_width: float = 1.56            # м
var camber_gain: float = 0.15            # развал на радиан ЗАКРУЧИВАНИЯ балки
var camber_thrust: float = 0.12          # 1/рад, доля Fz
var bump_steer: float = 0.03             # рад на метр хода (сход при ходе)
var anti_lift: float = 0.15              # доля продольной силы → вертикальная реакция


func configure(cfg: Dictionary) -> void:
	type = "torsion_beam"
	torsion_stiffness = float(cfg.get("torsion_stiffness", torsion_stiffness))
	torsion_damping = float(cfg.get("torsion_damping", torsion_damping))
	trailing_arm_length = float(cfg.get("trailing_arm_length", trailing_arm_length))
	track_width = float(cfg.get("track_width", track_width))
	camber_gain = float(cfg.get("camber_gain", camber_gain))
	camber_thrust = float(cfg.get("camber_thrust_coeff", camber_thrust))
	bump_steer = float(cfg.get("bump_steer", bump_steer))
	anti_lift = float(cfg.get("anti_lift_coeff", anti_lift))


func coupling_force(compressions: Array[float], compression_vels: Array[float], _track_width: float) -> Array[float]:
	var out: Array[float] = [0.0, 0.0, 0.0, 0.0]
	var l := _left()
	var r := _right()
	var t := maxf(track_width, 0.1)
	# Угол закручивания балки = разность ходов / колея.
	var twist := (compressions[l] - compressions[r]) / t
	var twist_rate := (compression_vels[l] - compression_vels[r]) / t
	var torque := torsion_stiffness * twist + torsion_damping * twist_rate
	var f := torque / t
	# Балка сопротивляется закручиванию: разгружает сжатое колесо, догружает другое.
	out[l] = -f
	out[r] = f
	return out


func camber_angle(_i: int, compressions: Array[float], _track_width: float) -> float:
	# Малый развал колёс ОТНОСИТЕЛЬНО БАЛКИ при её закручивании. Развал
	# относительно дороги определяется отдельно по геометрии (положение балки
	# относительно плоскостей опоры) — оба колеса оси наклоняются одинаково.
	var twist := (compressions[_left()] - compressions[_right()]) / maxf(track_width, 0.1)
	return camber_gain * twist


func camber_thrust_coeff() -> float:
	return camber_thrust


func toe_angle(i: int, compressions: Array[float]) -> float:
	# При ходе колесо получает небольшой сход/расход (симметрично по бортам).
	var sgn := -1.0 if i == _left() else 1.0
	return sgn * bump_steer * compressions[i]


func anti_geometry_force(long_force: float) -> float:
	# При торможении (long_force < 0) продольный рычаг создаёт прижимающую
	# заднюю ось реакцию (anti-lift), пропорциональную h_шарнира / L_рычага.
	return -anti_lift * long_force
