extends RefCounted
class_name TireCurve
## Кубическая Hermite-кривая сцепления шины (Vehicle Fundamentals, "Tire grip curves").
## Ключи задаются как [t, значение, наклон], t в 0..1:
##   продольная — по slip ratio, поперечная — по углу увода / 90°.
## Плоский наклон в вершине = пик кривой; за ним сцепление падает (слайд).

var keys: Array = []  # Array[Dictionary] { t, value, slope }


func configure(raw: Array) -> void:
	keys = []
	for k in raw:
		if k is Array and k.size() >= 2:
			keys.append({
				"t": float(k[0]),
				"value": float(k[1]),
				"slope": float(k[2]) if k.size() > 2 else 0.0,
			})
	keys.sort_custom(func(a, b): return a["t"] < b["t"])
	if keys.is_empty():
		keys = [{"t": 0.0, "value": 0.0, "slope": 0.0}, {"t": 1.0, "value": 1.0, "slope": 0.0}]


func default_longitudinal() -> void:
	configure([[0.0, 0.0, 6.6667], [0.15, 1.0, 0.0], [1.0, 0.7, 0.0058]])


func default_lateral() -> void:
	configure([[0.0, 0.0, 15.75], [0.0667, 1.05, 0.0], [0.2, 1.0, 0.0], [1.0, 0.75, 0.0]])


func evaluate(x: float) -> float:
	if keys.is_empty():
		return 0.0
	var t := clampf(x, float(keys[0]["t"]), float(keys[keys.size() - 1]["t"]))
	if t <= float(keys[0]["t"]):
		return float(keys[0]["value"])
	for i in range(keys.size() - 1):
		var a: Dictionary = keys[i]
		var b: Dictionary = keys[i + 1]
		if t <= float(b["t"]):
			var dt := float(b["t"]) - float(a["t"])
			if dt <= 0.000001:
				return float(b["value"])
			var u := (t - float(a["t"])) / dt
			var u2 := u * u
			var u3 := u2 * u
			var h00 := 2.0 * u3 - 3.0 * u2 + 1.0
			var h10 := u3 - 2.0 * u2 + u
			var h01 := -2.0 * u3 + 3.0 * u2
			var h11 := u3 - u2
			return h00 * float(a["value"]) + h10 * dt * float(a["slope"]) \
				+ h01 * float(b["value"]) + h11 * dt * float(b["slope"])
	return float(keys[keys.size() - 1]["value"])


func peak_value() -> float:
	var best := 0.0
	for k in keys:
		best = maxf(best, float(k["value"]))
	return best


func peak_time() -> float:
	var best := 0.0
	var best_v := -1.0
	for k in keys:
		if float(k["value"]) > best_v:
			best_v = float(k["value"])
			best = float(k["t"])
	return best
