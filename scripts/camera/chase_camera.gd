extends Node3D
## Simple chase camera for prototype.
## GDD: rear close/far, hood, cockpit, eyes, bumper; FOV 40-100; shake, inertia.

@export var target_path: NodePath = NodePath("..")
@export var follow_speed: float = 8.0
@export var look_speed: float = 10.0
@export var default_fov: float = 72.0

@onready var arm: SpringArm3D = $SpringArm3D
@onready var camera: Camera3D = $SpringArm3D/Camera3D

var _target: Node3D
var _mode: int = 0

const MODES := [
	{"name": "chase_far", "spring": 7.5, "height": 2.2, "pitch_deg": -18.0, "fov": 72.0},
	{"name": "chase_close", "spring": 5.2, "height": 1.7, "pitch_deg": -14.0, "fov": 75.0},
	{"name": "hood", "spring": 0.0, "height": 1.05, "pitch_deg": -5.0, "fov": 82.0, "local": Vector3(0.0, 1.05, -0.9)},
]


func _ready() -> void:
	_target = get_node_or_null(target_path) as Node3D
	top_level = true
	_apply_mode()
	# Avoid camera clipping against the car body.
	if _target is CollisionObject3D:
		arm.add_excluded_object(_target.get_rid())
	# Snap to target initially
	if _target:
		global_position = _target.global_position


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("camera_switch"):
		_mode = (_mode + 1) % MODES.size()
		_apply_mode()


func _apply_mode() -> void:
	var m: Dictionary = MODES[_mode]
	arm.spring_length = m["spring"]
	arm.rotation_degrees.x = m["pitch_deg"]
	camera.fov = m["fov"]


func _physics_process(delta: float) -> void:
	if _target == null:
		_target = get_node_or_null(target_path) as Node3D
		if _target == null:
			return

	var m: Dictionary = MODES[_mode]
	if m.get("local", null) != null:
		# Hood camera: rigidly follow car-local point
		var local: Vector3 = m["local"]
		var desired := _target.global_transform * local
		global_transform.origin = global_transform.origin.lerp(desired, clampf(look_speed * delta, 0.0, 1.0))
		# Match car yaw/pitch smoothly
		var target_basis := _target.global_transform.basis
		global_transform.basis = global_transform.basis.orthonormalized().slerp(target_basis.orthonormalized(), clampf(look_speed * delta, 0.0, 1.0))
		arm.rotation_degrees.x = m["pitch_deg"]
		return

	# Chase camera: follow position, look in car's forward direction with smoothing
	var desired_pos := _target.global_position + Vector3.UP * float(m["height"])
	global_position = global_position.lerp(desired_pos, clampf(follow_speed * delta, 0.0, 1.0))

	# Smooth yaw follow (only yaw, keep upright)
	var target_yaw := _target.global_rotation.y
	var current_yaw := global_rotation.y
	global_rotation = Vector3(0.0, lerp_angle(current_yaw, target_yaw, clampf(4.0 * delta, 0.0, 1.0)), 0.0)



