extends Node3D
## Prototype test stage.
## Simple playground for drivability testing (GDD milestone 0 / vertical slice seed).

@onready var car: Node3D = $PlayerCar
@onready var spawn_point: Marker3D = $SpawnPoint

var _paused := false


func _ready() -> void:
	GameState.start_stage()
	if car and car.has_signal("reset_requested"):
		car.connect("reset_requested", Callable(self, "_on_reset_requested"))
	# Ensure car starts at spawn
	if car and spawn_point:
		car.global_transform = spawn_point.global_transform
		if car.has_method("reset_to_transform"):
			car.reset_to_transform(spawn_point.global_transform)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_toggle_pause()
	# Fallback reset if signal not wired
	if event.is_action_pressed("reset_car") and car and spawn_point and car.has_method("reset_to_transform"):
		# car_controller also handles this; this is a safe fallback
		pass


func _on_reset_requested() -> void:
	if car and spawn_point and car.has_method("reset_to_transform"):
		car.reset_to_transform(spawn_point.global_transform)
		GameState.start_stage()


func _toggle_pause() -> void:
	_paused = not _paused
	get_tree().paused = _paused
