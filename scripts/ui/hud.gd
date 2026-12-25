extends CanvasLayer
## Debug HUD: tachometer, speedometer, steering/pedals input display.

var _car: Node
var _root: Control
var _time_label: Label
var _font: Font

# Cached values
var _rpm := 0.0
var _gear := "N"
var _speed_kmh := 0.0
var _wheelspin_ratio := 0.0
var _steer_raw := 0.0
var _steer_actual := 0.0
var _throttle_raw := 0.0
var _throttle_actual := 0.0
var _brake_raw := 0.0
var _brake_actual := 0.0
var _clutch_raw := 0.0
var _clutch_actual := 0.0

const RPM_MAX := 8000.0
const SPEED_MAX := 180.0


func _ready() -> void:
	_build_ui()
	_build_assist_panel()
	call_deferred("_find_car")


func _build_assist_panel() -> void:
	# Панель ручного включения/выключения ассистов (все выключены по умолчанию).
	var panel := PanelContainer.new()
	panel.name = "AssistPanel"
	panel.anchor_left = 1.0
	panel.anchor_top = 0.0
	panel.anchor_right = 1.0
	panel.anchor_bottom = 0.0
	panel.offset_left = -260.0
	panel.offset_top = 16.0
	panel.offset_right = -16.0
	panel.offset_bottom = 264.0
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	var box := VBoxContainer.new()
	box.name = "Assists"
	panel.add_child(box)
	var title := Label.new()
	title.text = "Ассисты"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var items := [
		["Рулевой (steering)", "assist_steering"],
		["Тяга (traction)", "assist_traction"],
		["Дрифт (drift)", "assist_drift"],
		["ABS (brakes)", "assist_abs"],
		["Плавный руль", "assist_steering_help"],
		["Плавные педали", "assist_pedal_ramps"],
		["Автомат КПП", "assist_auto_clutch"],
	]
	for item in items:
		var btn := CheckButton.new()
		btn.text = str(item[0])
		btn.button_pressed = bool(Settings.get(str(item[1])))
		btn.toggled.connect(_on_assist_toggled.bind(str(item[1])))
		box.add_child(btn)


func _on_assist_toggled(pressed: bool, key: String) -> void:
	Settings.set(key, pressed)
	print("[HUD] assist %s = %s" % [key, str(pressed)])


func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.set_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.draw.connect(_on_draw)
	add_child(_root)

	_font = _root.get_theme_default_font()

	_time_label = Label.new()
	_time_label.position = Vector2(24, 16)
	_time_label.add_theme_font_size_override("font_size", 24)
	_time_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_time_label)

	var hint := Label.new()
	hint.text = "WASD/Стрелки — управление | Space — ручник | E/Q — передачи | R — сброс | C — камера | Esc — меню"
	hint.anchor_left = 0.0
	hint.anchor_top = 1.0
	hint.anchor_right = 1.0
	hint.anchor_bottom = 1.0
	hint.offset_left = 24
	hint.offset_top = -36
	hint.offset_right = -24
	hint.offset_bottom = -10
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(hint)


func _find_car() -> void:
	var cars := get_tree().get_nodes_in_group("player_car")
	if cars.size() > 0:
		_car = cars[0]


func _process(_delta: float) -> void:
	if _car == null:
		_find_car()
	if _car != null:
		_rpm = float(_car.get_rpm()) if _car.has_method("get_rpm") else 0.0
		_gear = str(_car.get_gear_label()) if _car.has_method("get_gear_label") else "N"
		# Спидометр показывает ВЫХОД КОРОБКИ ПЕРЕДАЧ (среднюю скорость
		# ведущих колёс = скорость водила дифференциала), как и задумывалось.
		# Бесконечной раскрутки быть не должно: дифференциал связывает колёса.
		if _car.has_method("get_gearbox_speed_kmh"):
			_speed_kmh = float(_car.get_gearbox_speed_kmh())
		elif _car.has_method("get_speed_kmh"):
			_speed_kmh = float(_car.get_speed_kmh())
		else:
			_speed_kmh = 0.0
		# Отдельно индикатор пробуксовки: скорость вращения колёс выше скорости кузова.
		_wheelspin_ratio = 0.0
		if _car.has_method("get_speed_kmh"):
			_wheelspin_ratio = _speed_kmh / maxf(float(_car.get_speed_kmh()), 3.0)

		_steer_raw = float(_car.steer_input_raw) if "steer_input_raw" in _car else 0.0
		_steer_actual = float(_car.steer_input) if "steer_input" in _car else 0.0
		_throttle_raw = float(_car.throttle_input_raw) if "throttle_input_raw" in _car else 0.0
		_throttle_actual = float(_car.throttle_input) if "throttle_input" in _car else 0.0
		_brake_raw = float(_car.brake_input_raw) if "brake_input_raw" in _car else 0.0
		_brake_actual = float(_car.brake_input) if "brake_input" in _car else 0.0
		_clutch_raw = float(_car.clutch_input_raw) if "clutch_input_raw" in _car else 0.0
		_clutch_actual = float(_car.clutch) if "clutch" in _car else 0.0

	_time_label.text = "Время: %s" % GameState.format_time(GameState.stage_time_sec)
	_root.queue_redraw()


func _on_draw() -> void:
	var vp := _root.get_viewport_rect().size
	var margin := 28.0
	var gauge_r := clampf(vp.x * 0.095, 110.0, 155.0)

	# Tachometer (left)
	var tacho_center := Vector2(margin + gauge_r + 10.0, vp.y - margin - gauge_r - 30.0)
	_draw_tachometer(tacho_center, gauge_r)

	# Speedometer (right of tachometer)
	var speed_center := Vector2(tacho_center.x + gauge_r * 2.2, tacho_center.y)
	_draw_speedometer(speed_center, gauge_r)

	# Input panel (right side)
	var panel_center := Vector2(vp.x - margin - 220.0, vp.y - margin - 150.0)
	_draw_input_panel(panel_center)


func _draw_gauge_face(center: Vector2, radius: float, label: String, min_val: float, max_val: float, step: float, red_from: float = -1.0) -> void:
	# Face
	_root.draw_circle(center, radius + 6.0, Color(0.08, 0.08, 0.09, 0.95))
	_root.draw_arc(center, radius + 6.0, 0.0, TAU, 64, Color(0.7, 0.7, 0.72, 0.9), 2.0)
	_root.draw_circle(center, radius - 2.0, Color(0.12, 0.12, 0.13, 0.95))

	var start_ang := deg_to_rad(135.0)   # bottom-left
	var end_ang := deg_to_rad(405.0)     # bottom-right (270 degree sweep)
	var sweep := end_ang - start_ang

	# Ticks and numbers
	var font := _font
	var val := min_val
	while val <= max_val + 0.001:
		var t := (val - min_val) / maxf(max_val - min_val, 0.001)
		var ang := start_ang + t * sweep
		var outer := center + Vector2(cos(ang), sin(ang)) * (radius - 8.0)
		var inner_r := radius - 22.0 if fmod(val, step * 2.0) < 0.01 or step * 2.0 <= 0.01 else radius - 16.0
		var inner := center + Vector2(cos(ang), sin(ang)) * inner_r
		var col := Color(0.92, 0.92, 0.92, 1.0)
		if red_from >= 0.0 and val >= red_from:
			col = Color(0.95, 0.25, 0.2, 1.0)
		_root.draw_line(inner, outer, col, 2.0)

		# Number labels at major ticks
		if fmod(val, step * 2.0) < 0.01 or step >= 20.0:
			var txt := str(int(val))
			var txt_pos := center + Vector2(cos(ang), sin(ang)) * (radius - 36.0) + Vector2(-8, 5)
			_root.draw_string(font, txt_pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, col)
		val += step

	# Label
	_root.draw_string(font, center + Vector2(-28, radius - 30), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.8, 0.8, 0.82, 1.0))


func _draw_needle(center: Vector2, radius: float, value: float, min_val: float, max_val: float, color: Color) -> void:
	var start_ang := deg_to_rad(135.0)
	var end_ang := deg_to_rad(405.0)
	var t := clampf((value - min_val) / maxf(max_val - min_val, 0.001), 0.0, 1.0)
	var ang := start_ang + t * (end_ang - start_ang)
	var tip := center + Vector2(cos(ang), sin(ang)) * (radius - 18.0)
	var tail := center - Vector2(cos(ang), sin(ang)) * 18.0
	_root.draw_line(tail, tip, color, 3.0)
	_root.draw_circle(center, 7.0, Color(0.85, 0.85, 0.85, 1.0))
	_root.draw_circle(center, 3.0, Color(0.2, 0.2, 0.2, 1.0))


func _draw_tachometer(center: Vector2, radius: float) -> void:
	_draw_gauge_face(center, radius, "RPM x1000", 0.0, 8.0, 1.0, 7.0)
	_draw_needle(center, radius, _rpm / 1000.0, 0.0, 8.0, Color(0.95, 0.3, 0.2, 1.0))

	# Gear display
	var font := _font
	var gear_text := _gear
	_root.draw_string(font, center + Vector2(-14, 18), gear_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 42, Color(0.95, 0.95, 0.95, 1.0))
	_root.draw_string(font, center + Vector2(-22, 44), "GEAR", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.7, 0.7, 1.0))


func _draw_speedometer(center: Vector2, radius: float) -> void:
	_draw_gauge_face(center, radius, "km/h", 0.0, 180.0, 20.0, -1.0)
	_draw_needle(center, radius, _speed_kmh, 0.0, 180.0, Color(0.3, 0.85, 1.0, 1.0))
	# Digital readout
	var font := _font
	var txt := "%d" % int(roundf(clampf(_speed_kmh, 0.0, 999.0)))
	_root.draw_string(font, center + Vector2(-18, 44), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(0.9, 0.95, 1.0, 1.0))
	# Индикатор пробуксовки/вывешенного колеса: скорость вращения колёс
	# значительно выше реальной скорости кузова.
	if _wheelspin_ratio > 1.3:
		var spin_txt := "ПРОБУКСОВКА x%.1f" % minf(_wheelspin_ratio, 99.0)
		_root.draw_string(font, center + Vector2(-62, radius - 46), spin_txt,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1.0, 0.65, 0.2, 1.0))


func _draw_input_panel(center: Vector2) -> void:
	var font := _font
	_root.draw_string(font, center + Vector2(-120, -150), "Ввод / Физика", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.9, 0.9, 0.9, 1.0))

	# Steering wheel
	var wheel_center := center + Vector2(-70, -40)
	_draw_steering_wheel(wheel_center, 72.0)

	# Pedals
	var pedal_base := center + Vector2(60, 40)
	_draw_pedal_bar(pedal_base + Vector2(0, 0), "Сцепл", _clutch_raw, _clutch_actual, Color(0.4, 0.7, 1.0))
	_draw_pedal_bar(pedal_base + Vector2(55, 0), "Торм", _brake_raw, _brake_actual, Color(0.95, 0.35, 0.3))
	_draw_pedal_bar(pedal_base + Vector2(110, 0), "Газ", _throttle_raw, _throttle_actual, Color(0.4, 0.95, 0.45))

	# Steering numeric
	var steer_txt := "Руль raw %+0.2f  phys %+0.2f" % [_steer_raw, _steer_actual]
	_root.draw_string(font, center + Vector2(-150, 88), steer_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.85, 0.85, 0.85, 1.0))


func _draw_steering_wheel(center: Vector2, radius: float) -> void:
	# Outer rim
	_root.draw_arc(center, radius, 0.0, TAU, 48, Color(0.2, 0.2, 0.22, 1.0), 10.0)
	_root.draw_arc(center, radius, 0.0, TAU, 48, Color(0.7, 0.7, 0.72, 1.0), 2.0)

	# Rotation: 160 degrees left/right based on actual physics steer.
	var rot := deg_to_rad(160.0) * clampf(_steer_actual, -1.0, 1.0)

	# Spokes: two strictly left/right, one down (in local wheel space), then rotated.
	var spokes: Array[Vector2] = [
		Vector2.LEFT,
		Vector2.RIGHT,
		Vector2.DOWN,
	]
	for s: Vector2 in spokes:
		var dir: Vector2 = s.rotated(rot)
		_root.draw_line(center + dir * 18.0, center + dir * (radius - 6.0), Color(0.55, 0.55, 0.58, 1.0), 8.0)

	# Hub
	_root.draw_circle(center, 18.0, Color(0.25, 0.25, 0.27, 1.0))
	_root.draw_arc(center, 18.0, 0.0, TAU, 32, Color(0.75, 0.75, 0.78, 1.0), 2.0)

	# Colored top-center mark (on rim), rotates with wheel.
	var mark_dir: Vector2 = Vector2.UP.rotated(rot)
	var mark_pos: Vector2 = center + mark_dir * (radius - 2.0)
	var mark_tangent := Vector2(-mark_dir.y, mark_dir.x)
	_root.draw_line(mark_pos - mark_tangent * 10.0, mark_pos + mark_tangent * 10.0, Color(0.95, 0.2, 0.15, 1.0), 5.0)

	# Raw input indicator (small marker around rim) to show assist correction.
	var raw_rot: float = deg_to_rad(160.0) * clampf(_steer_raw, -1.0, 1.0)
	var raw_dir: Vector2 = Vector2.UP.rotated(raw_rot)
	var raw_pos: Vector2 = center + raw_dir * (radius + 12.0)
	_root.draw_circle(raw_pos, 4.0, Color(1.0, 0.9, 0.2, 0.9))

	# Legend
	_root.draw_string(_font, center + Vector2(-58, radius + 28), "красная метка = физика", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.9, 0.6, 0.6, 1.0))
	_root.draw_string(_font, center + Vector2(-58, radius + 42), "жёлтая точка = ввод", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.95, 0.9, 0.5, 1.0))


func _draw_pedal_bar(pos: Vector2, label: String, raw_val: float, actual_val: float, color: Color) -> void:
	var size := Vector2(34, 120)
	var top_left := pos + Vector2(-size.x * 0.5, -size.y)
	# Background
	_root.draw_rect(Rect2(top_left, size), Color(0.12, 0.12, 0.13, 0.9), true)
	_root.draw_rect(Rect2(top_left, size), Color(0.7, 0.7, 0.72, 0.8), false, 1.0)

	# Raw input (full-width, dimmer)
	var raw_h := clampf(raw_val, 0.0, 1.0) * size.y
	if raw_h > 0.5:
		_root.draw_rect(Rect2(Vector2(top_left.x + 2, top_left.y + size.y - raw_h), Vector2(size.x - 4, raw_h)), Color(color.r, color.g, color.b, 0.25), true)

	# Actual physics value (narrower, bright)
	var act_h := clampf(actual_val, 0.0, 1.0) * size.y
	if act_h > 0.5:
		_root.draw_rect(Rect2(Vector2(top_left.x + 7, top_left.y + size.y - act_h), Vector2(size.x - 14, act_h)), color, true)

	# Center line marker for actual
	var y := top_left.y + size.y - act_h
	_root.draw_line(Vector2(top_left.x - 3, y), Vector2(top_left.x + size.x + 3, y), Color(1, 1, 1, 0.9), 1.5)

	# Labels
	var font := _font
	_root.draw_string(font, pos + Vector2(-18, 18), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.9, 0.9, 0.9, 1.0))
	_root.draw_string(font, pos + Vector2(-14, 34), "%0.2f" % actual_val, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.8, 0.8, 0.8, 1.0))
