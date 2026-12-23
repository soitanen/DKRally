extends Control
## Main menu: left-side navigation + right-side 3D cinematic preview.

const PLAYER_CAR_SCENE := preload("res://scenes/car/player_car.tscn")
const CarRegistry = preload("res://scripts/car/car_registry.gd")
const TrackRegistry = preload("res://scripts/race/track_registry.gd")

@onready var preview_viewport: SubViewport = %PreviewViewport
@onready var preview_root: Node3D = %PreviewRoot
@onready var menu_list: VBoxContainer = %MenuList
@onready var submenu_panel: PanelContainer = %SubMenuPanel
@onready var submenu_title: Label = %SubMenuTitle
@onready var car_list: ItemList = %CarList
@onready var track_list: ItemList = %TrackList
@onready var start_button: Button = %StartButton
@onready var back_button: Button = %BackButton
@onready var mode_hint: Label = %ModeHint

var _cars: Array[Dictionary] = []
var _tracks: Array[Dictionary] = []
var _pending_mode: GameState.Mode = GameState.Mode.QUICK_RACE
var _preview_car: Node3D
var _preview_track: Node3D
var _preview_camera: Camera3D
var _camera_pivot: Node3D
var _cam_angle: float = 0.0
var _cam_radius: float = 6.5
var _cam_height: float = 2.2
var _cam_look_height: float = 0.8

const MENU_ITEMS := [
	{"id": "go", "label": "Поехали!"},
	{"id": "championship", "label": "Чемпионат"},
	{"id": "rally", "label": "Ралли"},
	{"id": "test", "label": "Тестовый участок"},
	{"id": "settings", "label": "Настройки"},
	{"id": "exit", "label": "Выход"},
]


func _ready() -> void:
	get_tree().paused = false
	GameState.stage_running = false
	_build_menu()
	_load_catalogs()
	_setup_preview()
	_show_main_menu()


func _physics_process(delta: float) -> void:
	_update_preview_camera(delta)


func _build_menu() -> void:
	for child in menu_list.get_children():
		child.queue_free()
	for item in MENU_ITEMS:
		var btn := Button.new()
		btn.text = str(item["label"])
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.custom_minimum_size = Vector2(0, 44)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(_on_menu_pressed.bind(str(item["id"])))
		menu_list.add_child(btn)

	start_button.pressed.connect(_on_start_pressed)
	back_button.pressed.connect(_show_main_menu)
	car_list.item_selected.connect(_on_selection_changed)
	track_list.item_selected.connect(_on_selection_changed)


func _load_catalogs() -> void:
	_cars = CarRegistry.list_cars()
	_tracks = TrackRegistry.list_tracks()

	car_list.clear()
	for i in _cars.size():
		var c: Dictionary = _cars[i]
		var label := str(c.get("name", c.get("id", "car")))
		car_list.add_item(label)
		car_list.set_item_metadata(i, c)

	track_list.clear()
	for i in _tracks.size():
		var t: Dictionary = _tracks[i]
		track_list.add_item(str(t.get("name", t.get("id", "track"))))
		track_list.set_item_metadata(i, t)

	if car_list.item_count > 0:
		car_list.select(0)
	if track_list.item_count > 0:
		# default to test ground if present
		var default_idx := 0
		for i in _tracks.size():
			if str(_tracks[i].get("id", "")) == "test_ground":
				default_idx = i
				break
		track_list.select(default_idx)


func _setup_preview() -> void:
	# Clear previous
	for child in preview_root.get_children():
		child.queue_free()

	var track: Dictionary = TrackRegistry.random_track()
	if track.is_empty() and not _tracks.is_empty():
		track = _tracks[0]
	var car: Dictionary = CarRegistry.random_car()
	if car.is_empty() and not _cars.is_empty():
		car = _cars[0]

	_spawn_preview_world(car, track)


func _spawn_preview_world(car: Dictionary, track: Dictionary) -> void:
	# Track
	if not track.is_empty():
		var scene_path := str(track.get("scene_path", ""))
		if ResourceLoader.exists(scene_path):
			var packed := load(scene_path) as PackedScene
			if packed:
				_preview_track = packed.instantiate() as Node3D
				preview_root.add_child(_preview_track)

	# Car
	_preview_car = PLAYER_CAR_SCENE.instantiate()
	var car_dir := str(car.get("dir", "res://cars/vaz_21083"))
	_preview_car.set("car_dir", car_dir)
	_preview_car.set("car_config_path", car_dir.rstrip("/") + "/car.json")
	# Disable player camera in preview (we use our own)
	preview_root.add_child(_preview_car)

	# Place car at preview/spawn point
	var spawn_t := Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0))
	if _preview_track:
		var p := _preview_track.find_child("PreviewPoint", true, false)
		if p == null:
			p = _preview_track.find_child("SpawnPoint", true, false)
		if p is Node3D:
			spawn_t = (p as Node3D).global_transform
	_preview_car.global_transform = spawn_t
	if _preview_car.has_method("reset_to_transform"):
		_preview_car.reset_to_transform(spawn_t)

	# Disable car control/physics for preview.
	_preview_car.freeze = true
	_preview_car.set_physics_process(false)
	_preview_car.set_process_unhandled_input(false)
	_preview_car.set_process_input(false)
	# Disable its built-in camera rig.
	var cam_rig := _preview_car.find_child("CameraRig", true, false)
	if cam_rig:
		cam_rig.set_physics_process(false)
		cam_rig.set_process_unhandled_input(false)
	var cam := _preview_car.find_child("Camera3D", true, false)
	if cam is Camera3D:
		(cam as Camera3D).current = false

	# Cinematic camera
	_camera_pivot = Node3D.new()
	_camera_pivot.name = "CameraPivot"
	preview_root.add_child(_camera_pivot)
	_camera_pivot.global_position = _preview_car.global_position + Vector3(0, _cam_look_height, 0)

	_preview_camera = Camera3D.new()
	_preview_camera.name = "CinematicCamera"
	_preview_camera.current = true
	_preview_camera.fov = 55.0
	_preview_camera.near = 0.1
	_preview_camera.far = 1500.0
	_preview_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera_pivot.add_child(_preview_camera)
	_apply_camera_transform()


func _apply_camera_transform() -> void:
	if _preview_camera == null or _camera_pivot == null:
		return
	var x := cos(_cam_angle) * _cam_radius
	var z := sin(_cam_angle) * _cam_radius
	_preview_camera.position = Vector3(x, _cam_height, z)
	_preview_camera.look_at(_camera_pivot.global_position, Vector3.UP)


func _update_preview_camera(delta: float) -> void:
	_cam_angle += delta * 0.25
	_apply_camera_transform()


func _on_menu_pressed(id: String) -> void:
	match id:
		"go":
			_start_quick_go()
		"championship":
			_open_selection(GameState.Mode.CHAMPIONSHIP, "Чемпионат — выбор машины и трассы")
		"rally":
			_open_selection(GameState.Mode.RALLY, "Ралли — выбор машины и трассы")
		"test":
			_open_selection(GameState.Mode.TIME_TRIAL, "Тестовый участок — выбор машины и трассы")
		"settings":
			_open_settings()
		"exit":
			get_tree().quit()


func _start_quick_go() -> void:
	var car: Dictionary = CarRegistry.random_car()
	var track: Dictionary = TrackRegistry.random_track()
	if car.is_empty() and not _cars.is_empty():
		car = _cars[0]
	if track.is_empty() and not _tracks.is_empty():
		track = _tracks[0]
	GameState.start_race(car, track, GameState.Mode.QUICK_RACE)


func _open_selection(mode: GameState.Mode, title: String) -> void:
	_pending_mode = mode
	submenu_title.text = title
	mode_hint.text = "Выберите машину и трассу, затем нажмите \"Старт\"."
	submenu_panel.visible = true
	# Ensure something is selected
	if car_list.item_count > 0 and car_list.get_selected_items().is_empty():
		car_list.select(0)
	if track_list.item_count > 0 and track_list.get_selected_items().is_empty():
		track_list.select(0)
	_on_selection_changed(0)


func _open_settings() -> void:
	submenu_title.text = "Настройки"
	mode_hint.text = "Раздел настроек пока в разработке. Базовые параметры доступны в scripts/autoload/settings.gd."
	submenu_panel.visible = true
	car_list.visible = false
	track_list.visible = false
	start_button.visible = false
	# Show back only
	back_button.visible = true


func _show_main_menu() -> void:
	submenu_panel.visible = false
	car_list.visible = true
	track_list.visible = true
	start_button.visible = true
	back_button.visible = true
	mode_hint.text = ""


func _on_selection_changed(_index: int) -> void:
	# Update preview to reflect selected car/track (nice touch).
	if not submenu_panel.visible:
		return
	if not car_list.visible:
		return
	var car := _get_selected_car()
	var track := _get_selected_track()
	_refresh_preview(car, track)


func _refresh_preview(car: Dictionary, track: Dictionary) -> void:
	if car.is_empty() and track.is_empty():
		return
	# Rebuild preview to match selection.
	for child in preview_root.get_children():
		child.queue_free()
	_preview_car = null
	_preview_track = null
	_preview_camera = null
	_camera_pivot = null
	if track.is_empty() and not _tracks.is_empty():
		track = _tracks[0]
	if car.is_empty() and not _cars.is_empty():
		car = _cars[0]
	_spawn_preview_world(car, track)


func _get_selected_car() -> Dictionary:
	var sel := car_list.get_selected_items()
	if sel.is_empty():
		return {}
	return car_list.get_item_metadata(sel[0])


func _get_selected_track() -> Dictionary:
	var sel := track_list.get_selected_items()
	if sel.is_empty():
		return {}
	return track_list.get_item_metadata(sel[0])


func _on_start_pressed() -> void:
	var car := _get_selected_car()
	var track := _get_selected_track()
	if car.is_empty() or track.is_empty():
		mode_hint.text = "Сначала выберите машину и трассу."
		return
	GameState.start_race(car, track, _pending_mode)
