extends RigidBody3D
class_name RallyCar
## Prototype rally car controller (raycast suspension + tire forces).
## Incrementally adopting ideas from Vehicle Fundamentals (prototypeeverything.com):
## - fixed-step physics (1000 Hz target from GDD)
## - one body snapshot per step
## - wheel rolling / own-spin states
## - tire force with relaxation and torque limit
## - rolling resistance as body force
## Production target (GDD): GDExtension C++ at 500-1000 Hz with Magic Formula tire.

signal reset_requested

## Path to car config JSON (all car-specific properties are loaded from this file).
## For new car layout prefer car_dir (res://cars/<name>); car.json is loaded from it.
@export_file("*.json") var car_config_path: String = ""
## Car folder (res://cars/<car_id>). If set, loads car.json and model.tscn from it.
@export_dir var car_dir: String = "res://cars/vaz_21083"

# Car properties (loaded from config file)
var car_name: String = ""
var mass_kg: float = 900.0
var center_of_mass_offset: Vector3 = Vector3.ZERO
var max_steer_deg: float = 35.0
var steer_speed: float = 4.5
var steer_return_speed: float = 6.0

# Engine
var max_rpm: float = 6000.0
var idle_rpm: float = 850.0
## Torque curve points: Array of { "rpm": float, "nm": float }
var torque_curve_points: Array = []
## gear index: 0=R, 1=N, 2..=forward gears
var gear_ratios: Array = [-3.5, 0.0, 3.6, 2.0, 1.36, 0.94, 0.78]
var final_drive: float = 3.9
var drivetrain_efficiency: float = 0.9
var drive_layout: String = "FWD"
var shift_time_sec: float = 0.6

# Brakes
var max_brake_torque: float = 1200.0
var handbrake_torque: float = 1600.0
var brake_bias_front: float = 0.68

# Suspension axle models (configured from car.json → suspension)
var suspension_front: SuspensionAxle
var suspension_rear: SuspensionAxle

# Wheels / suspension / tires
var wheel_radius: float = 0.288
var wheel_mass_kg: float = 14.0
var suspension_rest_length: float = 0.38
var suspension_stiffness: float = 32000.0
var suspension_damping: float = 3400.0
var suspension_travel: float = 0.18
var lateral_grip: float = 0.95
var longitudinal_grip: float = 1.0
var rolling_resistance_coefficient: float = 0.015
var tire_size: String = "175/70R13"
var rim_size: String = "5.0x13 ET35 4x98"

# Aero
var drag_coefficient: float = 0.468
var frontal_area: float = 1.8
var rear_downforce_n_at_144kmh: float = 158.0
var rear_axle_local_z: float = 1.25
var front_downforce_n_at_144kmh: float = -152.0
var front_axle_local_z: float = -1.25
# Runtime state
var throttle_input: float = 0.0
var brake_input: float = 0.0
var steer_input: float = 0.0
var handbrake_input: float = 0.0
var steer_angle_rad: float = 0.0

# Raw inputs (before assists) for debug HUD
var steer_input_raw: float = 0.0
var throttle_input_raw: float = 0.0
var brake_input_raw: float = 0.0
var clutch_input_raw: float = 1.0

var current_gear: int = 2 # 1st
var engine_rpm: float = 900.0
var clutch: float = 1.0 # 1 = engaged
var _shift_timer: float = 0.0
var _pending_gear: int = -1

# Per-wheel state
var wheel_angular_vel: Array[float] = [0.0, 0.0, 0.0, 0.0] # rad/s FL, FR, RL, RR
var wheel_contact: Array[bool] = [false, false, false, false]
var wheel_normal_force: Array[float] = [0.0, 0.0, 0.0, 0.0]
var wheel_long_grip_state: Array[float] = [0.0, 0.0, 0.0, 0.0] # relaxed mu_x
var wheel_lat_grip_state: Array[float] = [0.0, 0.0, 0.0, 0.0]  # relaxed mu_y
var wheel_has_own_spin: Array[bool] = [false, false, false, false]
var last_wheel_hit_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]

# Per-step suspension samples (filled before tire forces, so axle coupling sees both wheels)
var _wheel_compression: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wheel_compression_vel: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wheel_distance: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _wheel_hit_point: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _wheel_hit_normal: Array[Vector3] = [Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP]
var _wheel_contact_vel: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
var _axle_extra: Array[float] = [0.0, 0.0, 0.0, 0.0]

var speed_mps: float = 0.0
var grounded: bool = false

# Debug telemetry
var dbg_drive_force_total: float = 0.0
var dbg_long_force_total: float = 0.0
var dbg_lat_force_total: float = 0.0
var dbg_rr_force_total: float = 0.0

# Cached body snapshot (one per physics step)
var _body_pos: Vector3 = Vector3.ZERO
var _body_basis: Basis = Basis.IDENTITY
var _body_linear_vel: Vector3 = Vector3.ZERO
var _body_angular_vel: Vector3 = Vector3.ZERO

@onready var wheel_nodes: Array[RayCast3D] = [
	$Wheels/FL,
	$Wheels/FR,
	$Wheels/RL,
	$Wheels/RR,
]
@onready var wheel_visuals: Array[Node3D] = [
	$Wheels/FL/WheelPivot,
	$Wheels/FR/WheelPivot,
	$Wheels/RL/WheelPivot,
	$Wheels/RR/WheelPivot,
]


func _ready() -> void:
	add_to_group("player_car")
	var cfg_path := _resolve_car_config_path()
	_load_car_config(cfg_path)
	_apply_car_model()
	mass = mass_kg
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = center_of_mass_offset
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.5
	_setup_wheels_from_specs()
	for ray in wheel_nodes:
		ray.enabled = true
		ray.target_position = Vector3(0.0, -(suspension_rest_length + suspension_travel + wheel_radius), 0.0)
		ray.add_exception(self)
		ray.hit_from_inside = false
	# Stage timing is started by the track/game scene.


func _resolve_car_config_path() -> String:
	if car_dir != "":
		var p := car_dir.rstrip("/") + "/car.json"
		if FileAccess.file_exists(p):
			return p
	if car_config_path != "":
		return car_config_path
	return ""


func _apply_car_model() -> void:
	# If a per-car model scene exists, instance it and replace built-in body meshes.
	if car_dir == "":
		return
	var model_path := car_dir.rstrip("/") + "/model.tscn"
	if not ResourceLoader.exists(model_path):
		return
	var packed := load(model_path) as PackedScene
	if packed == null:
		return
	var model := packed.instantiate()
	if model == null:
		return
	model.name = "CarModel"
	# Remove built-in placeholder meshes if present.
	var old_body := get_node_or_null("BodyMesh")
	if old_body:
		old_body.free()
	var old_cabin := get_node_or_null("CabinMesh")
	if old_cabin:
		old_cabin.free()
	add_child(model)


func _load_car_config(path: String) -> void:
	if path == "":
		push_warning("Car config path is empty, using defaults")
		return
	if not FileAccess.file_exists(path):
		push_warning("Car config not found: %s" % path)
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("Cannot open car config: %s" % path)
		return
	var parsed = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Invalid car config JSON: %s" % path)
		return
	var cfg: Dictionary = parsed

	car_name = str(cfg.get("name", car_name))
	mass_kg = float(cfg.get("mass_kg", mass_kg))
	var com = cfg.get("center_of_mass", null)
	if com is Array and com.size() >= 3:
		center_of_mass_offset = Vector3(float(com[0]), float(com[1]), float(com[2]))
	max_steer_deg = float(cfg.get("max_steer_deg", max_steer_deg))
	steer_speed = float(cfg.get("steer_speed", steer_speed))
	steer_return_speed = float(cfg.get("steer_return_speed", steer_return_speed))

	var engine: Dictionary = cfg.get("engine", {})
	idle_rpm = float(engine.get("idle_rpm", idle_rpm))
	max_rpm = float(engine.get("max_rpm", max_rpm))
	var tc = engine.get("torque_curve", null)
	if tc is Array:
		torque_curve_points = []
		for p in tc:
			if p is Dictionary and p.has("rpm") and p.has("nm"):
				torque_curve_points.append({"rpm": float(p["rpm"]), "nm": float(p["nm"])})
		torque_curve_points.sort_custom(func(a, b): return float(a["rpm"]) < float(b["rpm"]))

	var drv: Dictionary = cfg.get("drivetrain", {})
	drive_layout = str(drv.get("layout", drive_layout))
	var ratios = drv.get("gear_ratios", null)
	if ratios is Array:
		gear_ratios = []
		for r in ratios:
			gear_ratios.append(float(r))
	final_drive = float(drv.get("final_drive", final_drive))
	drivetrain_efficiency = float(drv.get("efficiency", drivetrain_efficiency))
	shift_time_sec = float(drv.get("shift_time_sec", shift_time_sec))

	var brakes: Dictionary = cfg.get("brakes", {})
	max_brake_torque = float(brakes.get("max_brake_torque", max_brake_torque))
	handbrake_torque = float(brakes.get("handbrake_torque", handbrake_torque))
	brake_bias_front = float(brakes.get("brake_bias_front", brake_bias_front))

	var w: Dictionary = cfg.get("wheels", {})
	tire_size = str(w.get("tire_size", tire_size))
	rim_size = str(w.get("rim_size", rim_size))
	wheel_mass_kg = float(w.get("wheel_mass_kg", wheel_mass_kg))
	suspension_rest_length = float(w.get("suspension_rest_length", suspension_rest_length))
	suspension_stiffness = float(w.get("suspension_stiffness", suspension_stiffness))
	suspension_damping = float(w.get("suspension_damping", suspension_damping))
	suspension_travel = float(w.get("suspension_travel", suspension_travel))
	lateral_grip = float(w.get("lateral_grip", lateral_grip))
	longitudinal_grip = float(w.get("longitudinal_grip", longitudinal_grip))
	rolling_resistance_coefficient = float(w.get("rolling_resistance_coefficient", rolling_resistance_coefficient))

	var aero: Dictionary = cfg.get("aero", {})
	drag_coefficient = float(aero.get("drag_coefficient", drag_coefficient))
	frontal_area = float(aero.get("frontal_area", frontal_area))
	rear_downforce_n_at_144kmh = float(aero.get("rear_downforce_n_at_144kmh", rear_downforce_n_at_144kmh))
	rear_axle_local_z = float(aero.get("rear_axle_local_z", rear_axle_local_z))
	front_downforce_n_at_144kmh = float(aero.get("front_downforce_n_at_144kmh", front_downforce_n_at_144kmh))
	front_axle_local_z = float(aero.get("front_axle_local_z", front_axle_local_z))

	_setup_suspension_axles(cfg.get("suspension", {}))
	print("Loaded car config: %s (%s)" % [car_name, path])
	print("Suspension: front=%s rear=%s" % [suspension_front.type, suspension_rear.type])


func _setup_suspension_axles(cfg: Dictionary) -> void:
	var front_cfg: Dictionary = cfg.get("front", {})
	var rear_cfg: Dictionary = cfg.get("rear", {})
	suspension_front = _make_suspension_axle(front_cfg, [0, 1])
	suspension_rear = _make_suspension_axle(rear_cfg, [2, 3])


func _make_suspension_axle(cfg: Dictionary, indices: Array[int]) -> SuspensionAxle:
	var axle: SuspensionAxle
	match str(cfg.get("type", "independent")):
		"torsion_beam":
			axle = SuspensionTorsionBeam.new()
		"macpherson":
			axle = SuspensionMacPherson.new()
		_:
			axle = SuspensionAxle.new()
	axle.indices = indices
	axle.configure(cfg)
	return axle


func _track_width() -> float:
	return absf(wheel_nodes[1].position.x - wheel_nodes[0].position.x)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("shift_up"):
		shift_up()
	elif event.is_action_pressed("shift_down"):
		shift_down()
	elif event.is_action_pressed("reset_car"):
		request_reset()


func _physics_process(delta: float) -> void:
	_capture_body_snapshot()
	_read_inputs(delta)
	_update_steering(delta)
	_update_drivetrain(delta)
	_apply_wheel_forces(delta)
	_apply_aero()
	speed_mps = linear_velocity.length()
	grounded = wheel_contact.has(true)
	_auto_shift_simple()
	_maybe_run_measurements(delta)

	_debug_timer += delta
	if debug_auto_drive and _debug_timer >= 1.0:
		_debug_timer = 0.0
		var yaw_rate := angular_velocity.y
		var local_vel := global_transform.basis.inverse() * linear_velocity
		print("[DBG] t=%.1f gear=%s rpm=%.0f spd=%.1f thr=%.2f yaw=%.3f lat=%.2f drvF=%.0f longF=%.0f rr=%.0f g=%s" % [
			GameState.stage_time_sec, get_gear_label(), engine_rpm, get_gearbox_speed_kmh(), throttle_input, yaw_rate, local_vel.x, dbg_drive_force_total, dbg_long_force_total, dbg_rr_force_total, str(grounded)
		])


func _capture_body_snapshot() -> void:
	_body_pos = global_position
	_body_basis = global_transform.basis
	_body_linear_vel = linear_velocity
	_body_angular_vel = angular_velocity


func _setup_wheels_from_specs() -> void:
	# Apply tire/rim spec to procedural wheel models and sync physics radius.
	var wheel_models: Array[Node] = [
		get_node_or_null("Wheels/FL/WheelPivot/WheelModel"),
		get_node_or_null("Wheels/FR/WheelPivot/WheelModel"),
		get_node_or_null("Wheels/RL/WheelPivot/WheelModel"),
		get_node_or_null("Wheels/RR/WheelPivot/WheelModel"),
	]
	var spec_applied := false
	for i in wheel_models.size():
		var wm := wheel_models[i]
		if wm == null:
			continue
		if wm.has_method("set_from_tire_string"):
			wm.call("set_from_tire_string", tire_size)
		if wm.has_method("set_from_rim_string"):
			wm.call("set_from_rim_string", rim_size)
		# Mirror left-side wheels so bolts face outward.
		if i == 0 or i == 2:
			wm.scale = Vector3(-1.0, 1.0, 1.0)
		else:
			wm.scale = Vector3(1.0, 1.0, 1.0)
		if wm.has_method("rebuild"):
			wm.call("rebuild")
		if not spec_applied and wm.has_method("get_outer_radius_m"):
			wheel_radius = float(wm.call("get_outer_radius_m"))
			spec_applied = true

	# Keep suspension geometry consistent with tire radius.
	suspension_rest_length = maxf(suspension_rest_length, wheel_radius + 0.05)


var _debug_timer: float = 0.0
@export var debug_auto_drive: bool = false
@export var debug_measure_mode: bool = false
var debug_throttle_cmd: float = 0.0
var debug_brake_cmd: float = 0.0
var debug_steer_cmd: float = 0.0
var debug_disable_auto_shift: bool = false

# Measurement harness
var _m_state: int = 0
var _m_timer: float = 0.0
var _m_dist: float = 0.0
var _m_last_pos: Vector3 = Vector3.ZERO
var _m_t0_100: float = -1.0
var _m_t400: float = -1.0
var _m_t1000: float = -1.0
var _m_t60_100: float = -1.0
var _m_t80_120: float = -1.0
var _m_coast: float = -1.0
var _m_brake: float = -1.0

func _read_inputs(delta: float) -> void:
	throttle_input_raw = Input.get_action_strength("throttle")
	brake_input_raw = Input.get_action_strength("brake")
	handbrake_input = Input.get_action_strength("handbrake")

	throttle_input = throttle_input_raw
	brake_input = brake_input_raw
	if debug_auto_drive:
		throttle_input_raw = 1.0
		throttle_input = 1.0
		brake_input_raw = 0.0
		brake_input = 0.0
	if debug_measure_mode:
		throttle_input_raw = clampf(debug_throttle_cmd, 0.0, 1.0)
		brake_input_raw = clampf(debug_brake_cmd, 0.0, 1.0)
		throttle_input = throttle_input_raw
		brake_input = brake_input_raw

	var steer_axis := Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	if debug_measure_mode:
		steer_axis = debug_steer_cmd
	steer_input_raw = steer_axis
	var steer_target := steer_axis
	if Settings.assist_steering_help and not debug_measure_mode:
		steer_input = move_toward(steer_input, steer_target, (Settings.keyboard_steer_speed if absf(steer_target) > 0.01 else Settings.keyboard_steer_return) * delta)
	else:
		steer_input = steer_target
	steer_input = clampf(steer_input, -1.0, 1.0)

	if handbrake_input < 0.1 and Input.is_action_pressed("handbrake"):
		handbrake_input = 1.0


func _update_steering(delta: float) -> void:
	var target := deg_to_rad(max_steer_deg) * -steer_input
	var speed := steer_speed if absf(target) > absf(steer_angle_rad) else steer_return_speed
	steer_angle_rad = move_toward(steer_angle_rad, target, speed * delta)
	# Steering is applied to front raycasts (wheel meshes are children).
	wheel_nodes[0].rotation.y = steer_angle_rad
	wheel_nodes[1].rotation.y = steer_angle_rad


func _gear_ratio() -> float:
	if current_gear < 0 or current_gear >= gear_ratios.size():
		return 0.0
	return gear_ratios[current_gear] * final_drive


func _update_drivetrain(_delta: float) -> void:
	# Shift timer (power cut while shifting).
	if _shift_timer > 0.0:
		_shift_timer = maxf(0.0, _shift_timer - _delta)
		clutch = 0.0
		clutch_input_raw = 0.0
		if _shift_timer <= 0.0 and _pending_gear >= 0:
			current_gear = _pending_gear
			_pending_gear = -1
			# Sync RPM to wheel speed for the new gear to avoid false downshift.
			var ratio := _gear_ratio()
			if absf(ratio) > 0.01:
				var avg_w := 0.0
				var driven := _driven_wheel_indices()
				if driven.size() > 0:
					for i in driven:
						avg_w += wheel_angular_vel[i]
					avg_w /= float(driven.size())
				var wheel_rpm := absf(avg_w * ratio) * 60.0 / TAU
				engine_rpm = clampf(maxf(wheel_rpm, idle_rpm), idle_rpm, max_rpm)
			return
		# keep engine rpm from dropping too much during shift
		engine_rpm = lerpf(engine_rpm, maxf(idle_rpm, engine_rpm * 0.98), 0.1)
		return

	# Auto clutch for prototype convenience.
	clutch_input_raw = 0.0 if current_gear == 1 else 1.0
	if Settings.assist_auto_clutch:
		clutch = 1.0 if current_gear != 1 else 0.0
	else:
		clutch = clutch_input_raw

	var ratio := _gear_ratio()
	var driven_wheels := _driven_wheel_indices()
	var avg_wheel_omega := 0.0
	if driven_wheels.size() > 0:
		for i in driven_wheels:
			avg_wheel_omega += wheel_angular_vel[i]
		avg_wheel_omega /= float(driven_wheels.size())

	# Engine RPM follows wheel speed through gear when engaged, otherwise free-revs.
	var wheel_rpm_at_engine := absf(avg_wheel_omega * ratio) * 60.0 / TAU
	var target_rpm := idle_rpm + throttle_input * (max_rpm - idle_rpm)
	if absf(ratio) > 0.01 and clutch > 0.5:
		target_rpm = clampf(maxf(wheel_rpm_at_engine, idle_rpm), idle_rpm, max_rpm)
	else:
		target_rpm = clampf(idle_rpm + throttle_input * (max_rpm - idle_rpm), idle_rpm, max_rpm + 500.0)
	engine_rpm = lerpf(engine_rpm, target_rpm, 0.2)


func _engine_torque() -> float:
	var torque_nm := _torque_at_rpm(engine_rpm)
	return torque_nm * throttle_input


func _torque_at_rpm(rpm: float) -> float:
	# Torque curve is an array of {rpm, nm} points sorted by rpm.
	var n := torque_curve_points.size()
	if n == 0:
		return 0.0
	if n == 1:
		return float(torque_curve_points[0].get("nm", 0.0))

	if rpm <= float(torque_curve_points[0]["rpm"]):
		return float(torque_curve_points[0]["nm"])
	if rpm >= float(torque_curve_points[n - 1]["rpm"]):
		return float(torque_curve_points[n - 1]["nm"])

	for i in range(n - 1):
		var p0: Dictionary = torque_curve_points[i]
		var p1: Dictionary = torque_curve_points[i + 1]
		var r0 := float(p0["rpm"])
		var r1 := float(p1["rpm"])
		if rpm >= r0 and rpm <= r1:
			var t: float = (rpm - r0) / maxf(r1 - r0, 0.001)
			return lerpf(float(p0["nm"]), float(p1["nm"]), t)
	return float(torque_curve_points[n - 1]["nm"])


func _driven_wheel_indices() -> Array[int]:
	match drive_layout:
		"FWD":
			return [0, 1]
		"RWD":
			return [2, 3]
		"AWD":
			return [0, 1, 2, 3]
		_:
			return [0, 1]


func _wheel_inertia() -> float:
	# Solid disc approximation: I = 0.5 * m * r^2
	return 0.5 * wheel_mass_kg * wheel_radius * wheel_radius


func _apply_wheel_forces(delta: float) -> void:
	grounded = false
	dbg_drive_force_total = 0.0
	dbg_long_force_total = 0.0
	dbg_lat_force_total = 0.0
	dbg_rr_force_total = 0.0
	# Сначала сэмплируем все 4 рейкаста: модели осей должны видеть оба колеса.
	_sample_suspension()
	_compute_axle_coupling()
	for i in wheel_nodes.size():
		_apply_single_wheel(i, delta)


func _sample_suspension() -> void:
	for i in wheel_nodes.size():
		var ray := wheel_nodes[i]
		ray.force_raycast_update()
		wheel_contact[i] = ray.is_colliding()
		_wheel_compression[i] = 0.0
		_wheel_compression_vel[i] = 0.0
		_wheel_distance[i] = suspension_rest_length
		if not wheel_contact[i]:
			_wheel_hit_point[i] = ray.global_position - Vector3(0.0, suspension_rest_length, 0.0)
			_wheel_hit_normal[i] = Vector3.UP
			_wheel_contact_vel[i] = _point_velocity(_wheel_hit_point[i])
			continue
		var hp := ray.get_collision_point()
		var hn := ray.get_collision_normal()
		_wheel_hit_point[i] = hp
		_wheel_hit_normal[i] = hn
		last_wheel_hit_pos[i] = hp
		var distance := ray.global_position.distance_to(hp) - wheel_radius
		_wheel_distance[i] = distance
		_wheel_compression[i] = clampf(suspension_rest_length - distance, 0.0, suspension_travel)
		var cv := _point_velocity(hp)
		_wheel_contact_vel[i] = cv
		_wheel_compression_vel[i] = -hn.dot(cv)
	# Подруливание (toe change) от хода задних продольных рычагов.
	if suspension_rear:
		for i in [2, 3]:
			wheel_nodes[i].rotation.y = suspension_rear.toe_angle(i, _wheel_compression)


func _compute_axle_coupling() -> void:
	_axle_extra = [0.0, 0.0, 0.0, 0.0]
	var t := _track_width()
	var axles: Array[SuspensionAxle] = [suspension_front, suspension_rear]
	for axle: SuspensionAxle in axles:
		if axle == null:
			continue
		var extra := axle.coupling_force(_wheel_compression, _wheel_compression_vel, t)
		for i in 4:
			_axle_extra[i] += extra[i]


func _apply_single_wheel(index: int, delta: float) -> void:
	var ray := wheel_nodes[index]
	var is_front := index < 2
	var axle: SuspensionAxle = suspension_front if is_front else suspension_rear
	wheel_normal_force[index] = 0.0

	var drive_torque := _drive_torque_for_wheel(index)
	var brake_torque := _brake_torque_for_wheel(index, is_front)
	var inertia := _wheel_inertia()

	if not wheel_contact[index]:
		# In air: no tire force, wheel coasts down (small drag), suspension unloaded.
		wheel_has_own_spin[index] = true
		var air_drag_torque := 5.0
		wheel_angular_vel[index] = move_toward(wheel_angular_vel[index], 0.0, (air_drag_torque / maxf(inertia, 0.001)) * delta)
		wheel_angular_vel[index] = move_toward(wheel_angular_vel[index], 0.0, (brake_torque / maxf(inertia, 0.001)) * delta)
		wheel_long_grip_state[index] = 0.0
		wheel_lat_grip_state[index] = 0.0
		_update_wheel_visual(index, suspension_rest_length)
		return

	grounded = true
	var hit_point := _wheel_hit_point[index]
	var hit_normal := _wheel_hit_normal[index]
	var compression := _wheel_compression[index]
	var compression_vel := _wheel_compression_vel[index]
	var contact_vel := _wheel_contact_vel[index]
	var distance := _wheel_distance[index]

	# Пружина + демпфер + связь колёс оси (торсионная балка и т.п.).
	var spring_force := suspension_stiffness * compression
	var damper_force := suspension_damping * compression_vel
	var suspension_force := maxf(spring_force + damper_force + _axle_extra[index], 0.0)
	wheel_normal_force[index] = suspension_force
	var force_point := hit_point
	if axle:
		force_point += axle.force_offset(index, _wheel_compression, _body_basis)
	apply_force(hit_normal * suspension_force, force_point - _body_pos)

	# Tire directions in ground plane.
	var wheel_basis := ray.global_transform.basis
	var forward := (-wheel_basis.z - hit_normal * (-wheel_basis.z).dot(hit_normal)).normalized()
	var right := (wheel_basis.x - hit_normal * wheel_basis.x.dot(hit_normal)).normalized()
	if forward.length_squared() < 0.0001:
		forward = (-_body_basis.z).slide(hit_normal).normalized()
	if right.length_squared() < 0.0001:
		right = (_body_basis.x).slide(hit_normal).normalized()

	var v_forward := forward.dot(contact_vel)
	var v_right := right.dot(contact_vel)
	var v_slip_long := wheel_angular_vel[index] * wheel_radius - v_forward
	var v_slip_lat := v_right
	var speed_ref := maxf(absf(v_forward), 0.5)

	# --- Tire slip / grip (simplified, Vehicle Fundamentals-inspired) ---
	var slip_ratio: float = clampf(v_slip_long / speed_ref, -1.5, 1.5)
	var slip_angle: float = atan2(v_slip_lat, maxf(absf(v_forward), 0.8))

	# Lateral grip from slip angle (with low-speed fade).
	var target_lat_grip: float = -lateral_grip * _slip_curve(slip_angle * 4.5)
	var low_speed_fade: float = clampf(absf(v_forward) / 1.5, 0.0, 1.0)
	target_lat_grip *= low_speed_fade
	var lat_step: float = clampf(absf(v_slip_lat) / 0.35, 0.0, 1.0)
	wheel_lat_grip_state[index] = lerpf(wheel_lat_grip_state[index], target_lat_grip, lat_step)
	var lat_force: float = wheel_lat_grip_state[index] * suspension_force
	# Camber thrust от кинематики подвески (развал от крена/хода).
	if axle:
		var camber := axle.camber_angle(index, _wheel_compression, _track_width())
		lat_force += axle.camber_thrust_coeff() * camber * suspension_force

	# Longitudinal force: deliver drive torque when rolling, use slip curve when spinning/braking.
	var max_grip_force: float = longitudinal_grip * suspension_force
	var long_force: float = 0.0
	var desired_drive_force: float = drive_torque / maxf(wheel_radius, 0.001)

	if brake_torque > 0.01 and absf(throttle_input) < 0.05:
		# Braking: oppose motion.
		var brake_dir: float = -signf(v_forward) if absf(v_forward) > 0.5 else -signf(wheel_angular_vel[index])
		var brake_force: float = brake_dir * minf(brake_torque / maxf(wheel_radius, 0.001), max_grip_force)
		var brake_step: float = clampf(absf(v_forward) / 0.5, 0.0, 1.0)
		wheel_long_grip_state[index] = lerpf(wheel_long_grip_state[index], brake_force / maxf(suspension_force, 0.001), maxf(brake_step, 0.15))
		long_force = clampf(wheel_long_grip_state[index] * suspension_force, -max_grip_force, max_grip_force)
	elif wheel_has_own_spin[index] and absf(slip_ratio) > 0.12:
		# Spinning wheel: slip-curve limited force.
		var target_long_grip: float = longitudinal_grip * _slip_curve(slip_ratio * 6.0)
		var long_step: float = clampf(absf(v_slip_long) / 0.5, 0.0, 1.0)
		wheel_long_grip_state[index] = lerpf(wheel_long_grip_state[index], target_long_grip, long_step)
		long_force = clampf(wheel_long_grip_state[index] * suspension_force, -max_grip_force, max_grip_force)
	else:
		# Rolling: pass drive torque through to road, limited by grip.
		long_force = clampf(desired_drive_force, -max_grip_force, max_grip_force)
		wheel_long_grip_state[index] = long_force / maxf(suspension_force, 0.001)

	# Simple friction circle clamp.
	var combined: Vector2 = Vector2(long_force, lat_force)
	var limit_force: float = max_grip_force * 1.05
	if combined.length() > limit_force:
		combined = combined.normalized() * limit_force
		long_force = combined.x
		lat_force = combined.y
	# Rolling resistance as a body force (not wheel torque), faded in at low speed.
	var rr_speed_fade := clampf(absf(v_forward) / 0.3, 0.0, 1.0)
	var rolling_resistance := -rolling_resistance_coefficient * suspension_force * signf(v_forward) * rr_speed_fade

	# Apply tire forces at contact point.
	var force := forward * (long_force + rolling_resistance) + right * lat_force
	apply_force(force, hit_point - _body_pos)

	# Debug
	dbg_long_force_total += long_force
	dbg_lat_force_total += lat_force
	dbg_rr_force_total += rolling_resistance
	dbg_drive_force_total += desired_drive_force

	# --- Wheel spin / rotation update ---
	var tire_long_force_for_wheel := long_force # reaction through radius
	var spinning := wheel_has_own_spin[index]
	var over_torque := absf(drive_torque) > (1.25 * longitudinal_grip * suspension_force * wheel_radius)
	if spinning:
		# Own spin: integrate against inertia.
		var spin := wheel_angular_vel[index]
		spin += ((drive_torque - tire_long_force_for_wheel * wheel_radius) / maxf(inertia, 0.001)) * delta
		# Relax back toward road speed when not overloaded.
		if not over_torque and absf(v_forward) > 0.5:
			var road_omega := v_forward / maxf(wheel_radius, 0.001)
			spin = move_toward(spin, road_omega, 30.0 * delta)
		wheel_angular_vel[index] = spin
		if not over_torque and absf(wheel_angular_vel[index] * wheel_radius - v_forward) < maxf(0.2 * absf(v_forward), 1.0):
			spinning = false
	else:
		# Rolling: wheel follows road speed plus small drive contribution.
		wheel_angular_vel[index] = v_forward / maxf(wheel_radius, 0.001) + (drive_torque / maxf(inertia, 0.001)) * delta
		if over_torque and throttle_input > 0.2:
			spinning = true
			wheel_angular_vel[index] += (drive_torque / maxf(inertia, 0.001)) * delta

	# Brake comes last: can stop wheel but not reverse it.
	wheel_angular_vel[index] = move_toward(wheel_angular_vel[index], 0.0, (brake_torque / maxf(inertia, 0.001)) * delta)
	wheel_has_own_spin[index] = spinning or absf(v_forward) < 0.2

	# Update visual
	_update_wheel_visual(index, distance)


func _drive_torque_for_wheel(index: int) -> float:
	var ratio := _gear_ratio()
	if absf(ratio) < 0.001 or clutch < 0.5:
		return 0.0
	var driven := _driven_wheel_indices()
	if not (index in driven):
		return 0.0
	return _engine_torque() * ratio * drivetrain_efficiency / float(maxi(driven.size(), 1))


func _brake_torque_for_wheel(index: int, is_front: bool) -> float:
	var brake_front := max_brake_torque * brake_bias_front
	var brake_rear := max_brake_torque * (1.0 - brake_bias_front)
	var brake_torque := brake_front * brake_input if is_front else brake_rear * brake_input
	if not is_front and handbrake_input > 0.05:
		brake_torque = maxf(brake_torque, handbrake_torque * handbrake_input)
	return brake_torque


func _slip_curve(x: float) -> float:
	# Smooth S-curve with saturation, cheap Magic-Formula-like shape for prototype.
	return tanh(x * 0.9) * 1.05 - 0.08 * x * exp(-absf(x))


func _point_velocity(world_point: Vector3) -> Vector3:
	return _body_linear_vel + _body_angular_vel.cross(world_point - _body_pos)


func _update_wheel_visual(index: int, suspension_distance: float) -> void:
	var pivot := wheel_visuals[index]
	var target_y := -clampf(suspension_distance, suspension_rest_length - suspension_travel, suspension_rest_length + suspension_travel)
	pivot.position.y = target_y
	# Spin around local X (axle). WheelPivot is child of raycast, so steering is inherited.
	var dt := 1.0 / float(Engine.physics_ticks_per_second)
	pivot.rotate_x(wheel_angular_vel[index] * dt)


func _apply_aero() -> void:
	var v := linear_velocity.length()
	if v < 0.1:
		return
	var v_sq := v * v
	var drag_mag := 0.5 * 1.225 * drag_coefficient * frontal_area * v_sq
	var drag_dir := -linear_velocity.normalized()
	apply_central_force(drag_dir * drag_mag)

	# Axle aero vertical forces (downforce positive, lift negative), scale with v^2.
	# Reference: 144 km/h (40 m/s). Rear: +158 N, Front: -152 N.
	var axle_ref_speed := 40.0 # m/s (144 km/h)
	var ref_sq := axle_ref_speed * axle_ref_speed
	var down_dir := -global_transform.basis.y.normalized() # push into road

	var rear_downforce_n := rear_downforce_n_at_144kmh * (v_sq / ref_sq)
	var rear_axle_world := global_transform * Vector3(0.0, 0.0, rear_axle_local_z)
	apply_force(down_dir * rear_downforce_n, rear_axle_world - global_position)

	var front_downforce_n := front_downforce_n_at_144kmh * (v_sq / ref_sq)
	var front_axle_world := global_transform * Vector3(0.0, 0.0, front_axle_local_z)
	apply_force(down_dir * front_downforce_n, front_axle_world - global_position)


func shift_up() -> void:
	var max_gear := gear_ratios.size() - 1
	if _shift_timer > 0.0:
		return
	var target_gear := current_gear
	if current_gear == 0:
		target_gear = 1 # R -> N
	elif current_gear == 1:
		target_gear = 2 # N -> 1st
	elif current_gear < max_gear:
		target_gear = current_gear + 1
	if target_gear != current_gear:
		_start_shift(target_gear)


func shift_down() -> void:
	if _shift_timer > 0.0:
		return
	var target_gear := current_gear
	if current_gear > 2:
		target_gear = current_gear - 1
	elif current_gear == 2:
		target_gear = 1 # 1st -> N
	elif current_gear == 1:
		target_gear = 0 # N -> R
	elif current_gear == 0:
		target_gear = 1
	if target_gear != current_gear:
		_start_shift(target_gear)


func _start_shift(target_gear: int) -> void:
	if shift_time_sec <= 0.0:
		current_gear = target_gear
		_pending_gear = -1
		_shift_timer = 0.0
		return
	_pending_gear = target_gear
	_shift_timer = shift_time_sec
	# go through neutral during shift
	current_gear = 1


func get_gear_label() -> String:
	if current_gear == 0:
		return "R"
	if current_gear == 1:
		return "N"
	return str(current_gear - 1)


func get_speed_kmh() -> float:
	return speed_mps * 3.6


func get_gearbox_speed_kmh() -> float:
	# Speed from drivetrain/wheel rotation (gearbox output side): reflects wheel spin in air.
	var wheels := _driven_wheel_indices()
	if wheels.is_empty():
		wheels = [0, 1, 2, 3]
	var avg_omega := 0.0
	for i in wheels:
		avg_omega += absf(wheel_angular_vel[i])
	avg_omega /= float(wheels.size())
	return avg_omega * wheel_radius * 3.6


func get_rpm() -> float:
	return engine_rpm


func request_reset() -> void:
	emit_signal("reset_requested")


func reset_to_transform(t: Transform3D) -> void:
	global_transform = t
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	engine_rpm = idle_rpm
	for i in wheel_angular_vel.size():
		wheel_angular_vel[i] = 0.0
		wheel_long_grip_state[i] = 0.0
		wheel_lat_grip_state[i] = 0.0
		wheel_has_own_spin[i] = false
	steer_angle_rad = 0.0
	steer_input = 0.0


func _auto_shift_simple() -> void:
	# Prototype convenience: simple auto up/down shift by RPM.
	if debug_disable_auto_shift:
		return
	if not Settings.assist_auto_clutch:
		return
	if current_gear <= 1:
		return # N or R
	var max_gear := gear_ratios.size() - 1
	if engine_rpm > max_rpm - 300.0 and current_gear < max_gear:
		shift_up()
	elif engine_rpm < 1800.0 and current_gear > 2:
		shift_down()

func _m_reset(pos: Vector3, yaw: float = 0.0) -> void:
	global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	engine_rpm = idle_rpm
	for i in wheel_angular_vel.size():
		wheel_angular_vel[i] = 0.0
		wheel_long_grip_state[i] = 0.0
		wheel_lat_grip_state[i] = 0.0
		wheel_has_own_spin[i] = false
	steer_angle_rad = 0.0
	steer_input = 0.0
	_m_timer = 0.0
	_m_dist = 0.0
	_m_last_pos = global_position


func _m_prep_speed(target_kmh: float, gear: int) -> void:
	var yaw := 0.0
	var pos := Vector3(600, 2.0, 600)
	_m_reset(pos, yaw)
	current_gear = gear
	debug_disable_auto_shift = true
	var wheel_omega: float = (target_kmh / 3.6) / wheel_radius
	for i in wheel_angular_vel.size():
		wheel_angular_vel[i] = wheel_omega
	var forward := -global_transform.basis.z.normalized()
	linear_velocity = forward * (target_kmh / 3.6)
	var ratio: float = absf(float(gear_ratios[current_gear]) * final_drive)
	engine_rpm = clampf(wheel_omega * ratio * 60.0 / TAU, idle_rpm, max_rpm)
	_m_last_pos = global_position
	_m_dist = 0.0
	_m_timer = 0.0


func _maybe_run_measurements(delta: float) -> void:
	if not debug_measure_mode:
		return
	var speed_kmh := linear_velocity.length() * 3.6
	var pos := global_position
	var step_dist := pos.distance_to(_m_last_pos)
	if grounded:
		_m_dist += step_dist
	_m_last_pos = pos
	_m_timer += delta

	match _m_state:
		0:
			print("[MEASURE] start")
			_m_reset(Vector3(600, 2.0, 600), 0.0)
			debug_disable_auto_shift = false
			debug_throttle_cmd = 0.0
			debug_brake_cmd = 1.0
			_m_state = 1
		1:
			# settle
			debug_throttle_cmd = 0.0
			debug_brake_cmd = 1.0
			if _m_timer > 1.0:
				_m_reset(Vector3(600, 2.0, 600), 0.0)
				debug_disable_auto_shift = false
				debug_throttle_cmd = 1.0
				debug_brake_cmd = 0.0
				_m_t0_100 = -1.0
				_m_t400 = -1.0
				_m_t1000 = -1.0
				_m_state = 2
				print("[MEASURE] accel 0-100/400/1000")
		2:
			debug_throttle_cmd = 1.0
			debug_brake_cmd = 0.0
			if _m_t0_100 < 0.0 and speed_kmh >= 100.0:
				_m_t0_100 = _m_timer
				print("[MEASURE] 0-100: %.2f s" % _m_t0_100)
			if _m_t400 < 0.0 and _m_dist >= 400.0:
				_m_t400 = _m_timer
				print("[MEASURE] 0-400m: %.2f s (%.1f km/h)" % [_m_t400, speed_kmh])
			if _m_t1000 < 0.0 and _m_dist >= 1000.0:
				_m_t1000 = _m_timer
				print("[MEASURE] 0-1000m: %.2f s (%.1f km/h)" % [_m_t1000, speed_kmh])
				_m_prep_speed(60.0, 5) # 4th gear
				_m_state = 3
				print("[MEASURE] prep 60-100 4th")
			if _m_timer > 90.0:
				print("[MEASURE] timeout accel")
				_m_prep_speed(60.0, 5)
				_m_state = 3
		3:
			# 60-100 in 4th gear (gear index 5 -> "4th")
			debug_disable_auto_shift = true
			current_gear = 5
			debug_throttle_cmd = 1.0
			debug_brake_cmd = 0.0
			if speed_kmh >= 100.0:
				_m_t60_100 = _m_timer
				print("[MEASURE] 60-100 (4th): %.2f s" % _m_t60_100)
				_m_prep_speed(80.0, 6)
				_m_state = 4
				print("[MEASURE] prep 80-120 5th")
			elif _m_timer > 30.0:
				print("[MEASURE] timeout 60-100 at %.1f km/h" % speed_kmh)
				_m_prep_speed(80.0, 6)
				_m_state = 4
		4:
			# 80-120 in 5th gear (gear index 6 -> "5th")
			debug_disable_auto_shift = true
			current_gear = 6
			debug_throttle_cmd = 1.0
			debug_brake_cmd = 0.0
			if speed_kmh >= 120.0:
				_m_t80_120 = _m_timer
				print("[MEASURE] 80-120 (5th): %.2f s" % _m_t80_120)
				_m_prep_speed(50.0, 1)
				_m_state = 5
				print("[MEASURE] prep coast 50")
			elif _m_timer > 40.0:
				print("[MEASURE] timeout 80-120 at %.1f km/h" % speed_kmh)
				_m_prep_speed(50.0, 1)
				_m_state = 5
		5:
			# coastdown 50->0 in neutral
			debug_disable_auto_shift = true
			current_gear = 1
			debug_throttle_cmd = 0.0
			debug_brake_cmd = 0.0
			if speed_kmh <= 1.0:
				_m_coast = _m_dist
				print("[MEASURE] Coast 50->0 (N): %.1f m" % _m_coast)
				_m_prep_speed(80.0, 1)
				_m_state = 6
				print("[MEASURE] prep brake 80")
			elif _m_timer > 120.0:
				_m_coast = _m_dist
				print("[MEASURE] timeout coast at %.1f km/h dist %.1f" % [speed_kmh, _m_dist])
				_m_prep_speed(80.0, 1)
				_m_state = 6
		6:
			# braking 80->0
			debug_disable_auto_shift = true
			current_gear = 1
			debug_throttle_cmd = 0.0
			debug_brake_cmd = 1.0
			if speed_kmh <= 1.0:
				_m_brake = _m_dist
				print("[MEASURE] Brake 80->0: %.1f m" % _m_brake)
				_m_state = 7
			elif _m_timer > 20.0:
				_m_brake = _m_dist
				print("[MEASURE] timeout brake at %.1f km/h dist %.1f" % [speed_kmh, _m_dist])
				_m_state = 7
		7:
			debug_throttle_cmd = 0.0
			debug_brake_cmd = 0.0
			print("")
			print("========== MEASUREMENT RESULTS ==========")
			print("0-100 km/h:        %s" % ("%.2f s" % _m_t0_100 if _m_t0_100 > 0 else "N/A"))
			print("0-400 m:           %s" % ("%.2f s" % _m_t400 if _m_t400 > 0 else "N/A"))
			print("0-1000 m:          %s" % ("%.2f s" % _m_t1000 if _m_t1000 > 0 else "N/A"))
			print("60-100 km/h (4th): %s" % ("%.2f s" % _m_t60_100 if _m_t60_100 > 0 else "N/A"))
			print("80-120 km/h (5th): %s" % ("%.2f s" % _m_t80_120 if _m_t80_120 > 0 else "N/A"))
			print("Coast 50->0 (N):   %s" % ("%.1f m" % _m_coast if _m_coast >= 0 else "N/A"))
			print("Brake 80->0:       %s" % ("%.1f m" % _m_brake if _m_brake >= 0 else "N/A"))
			print("=========================================")
			print("")
			_m_state = 8
			debug_measure_mode = false
			get_tree().quit()
		8:
			pass
