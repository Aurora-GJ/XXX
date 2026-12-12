class_name InputHub
extends Node

## Global Input & Settings Autoload (`InputManager` / `InputHub`):
## - Automatically detects active input device (Keyboard/Mouse vs Gamepad) and emits `device_changed`.
## - Manages default & user-rebound bindings for BOTH Keyboard/Mouse AND Gamepad via Godot InputMap.
## - Persists keybindings, display, quality, audio and gamepad settings to `user://user_settings.json`
##   (versioned by `schema_version`, older files are migrated on load).
## - Static accessors (`InputHub.get_prompt()`, etc.) work cleanly both at runtime AND in standalone CLI tests.
## - Display, quality and frame-rate settings are only applied when a real display exists (skipped headless).
##
## Single source of truth: `_init_default_bindings()` plus the saved user bindings define every gameplay
## action at runtime. `_ready()` erases and rebuilds the InputMap events of each ACTION_META action, so the
## `[input]` block in project.godot is only an editor-time mirror of these defaults. When adding or changing
## an action, edit ACTION_META / `_init_default_bindings()` first and keep project.godot in step.

static var instance: InputHub

enum DeviceType {
	KEYBOARD_MOUSE = 0,
	GAMEPAD = 1,
}

enum QualityPreset {
	LOW = 0,
	MEDIUM = 1,
	HIGH = 2,
}

signal device_changed(device: int)
signal bindings_changed()
signal settings_changed()
signal locale_changed(locale: String)

const SETTINGS_PATH: String = "user://user_settings.json"
## Copy of a settings file that could not be parsed, kept for manual recovery before defaults overwrite it.
const UNREADABLE_SETTINGS_BACKUP_PATH: String = "user://user_settings.unreadable.json"
## Version 1 is every file written before `schema_version` existed (no field present).
## Version 2 adds audio volumes, window resolution, quality preset and frame-rate cap.
const SETTINGS_SCHEMA_VERSION: int = 2
const DEFAULT_LOCALE: String = "zh_CN"
const SUPPORTED_LOCALES: PackedStringArray = ["zh_CN", "en"]
const LOCALE_LABELS: PackedStringArray = ["简体中文", "English"]
const STICK_SWITCH_THRESHOLD: float = 0.28
const MOUSE_SWITCH_PX: float = 10.0
## Arrow keys always drive the car as a second layout, so they cannot be rebound to other actions.
const FIXED_DRIVING_KEYS: Array[int] = [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]

const RESOLUTION_PRESETS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]
const DEFAULT_RESOLUTION: Vector2i = Vector2i(1920, 1080)
## 0 means unlimited.
const FPS_CAP_OPTIONS: Array[int] = [0, 60, 120, 144]
const QUALITY_LABELS: PackedStringArray = ["QUALITY_LOW", "QUALITY_MEDIUM", "QUALITY_HIGH"]
## HIGH matches the project defaults (4x MSAA, full 3D resolution, 4096 shadow atlases, soft-low filter).
const QUALITY_PRESETS: Array[Dictionary] = [
	{
		"msaa_3d": Viewport.MSAA_DISABLED,
		"scale_3d": 0.75,
		"shadow_atlas_size": 2048,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_HARD,
	},
	{
		"msaa_3d": Viewport.MSAA_2X,
		"scale_3d": 0.9,
		"shadow_atlas_size": 4096,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
	},
	{
		"msaa_3d": Viewport.MSAA_4X,
		"scale_3d": 1.0,
		"shadow_atlas_size": 4096,
		"soft_shadow_quality": RenderingServer.SHADOW_QUALITY_SOFT_LOW,
	},
]

## All rebindable gameplay actions in display order
const ACTION_META: Array[Dictionary] = [
	{"action": "move_forward", "label": "INPUT_MOVE_FORWARD"},
	{"action": "move_backward", "label": "INPUT_MOVE_BACKWARD"},
	{"action": "steer_left", "label": "INPUT_STEER_LEFT"},
	{"action": "steer_right", "label": "INPUT_STEER_RIGHT"},
	{"action": "drift", "label": "INPUT_DRIFT"},
	{"action": "manual_boost", "label": "INPUT_BOOST"},
	{"action": "aim_mode", "label": "INPUT_AIM"},
	{"action": "fire_item", "label": "INPUT_FIRE"},
	{"action": "equip_item", "label": "INPUT_EQUIP"},
	{"action": "reset_car", "label": "INPUT_RESET"},
	{"action": "toggle_tweak_panel", "label": "INPUT_TWEAK"},
	{"action": "toggle_telemetry", "label": "INPUT_TELEMETRY"},
	{"action": "toggle_drone_cam", "label": "INPUT_DRONE"},
	{"action": "pause_game", "label": "INPUT_PAUSE"},
]

var current_device: int = DeviceType.KEYBOARD_MOUSE
var is_listening_rebind: bool = false
var last_rebind_message: String = ""
var _active_gamepad_device_id: int = 0

## General & Gamepad user settings
var fullscreen_enabled: bool = false
var vsync_enabled: bool = true
var window_resolution: Vector2i = DEFAULT_RESOLUTION
var quality_preset: QualityPreset = QualityPreset.HIGH
var max_fps: int = 0
var master_volume: float = 1.0
var sfx_volume: float = 1.0
var music_volume: float = 1.0
var invert_aim_y: bool = false
var gamepad_aim_sensitivity: float = 1.0
var stick_deadzone: float = 0.16
var locale: String = DEFAULT_LOCALE

## Per-action serialized bindings: action -> {"kb": Dictionary, "pad": Dictionary}
var _bindings: Dictionary = {}
var _future_schema_settings: Dictionary = {}


func _ready() -> void:
	instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_default_bindings()
	load_settings()
	TranslationServer.set_locale(locale)
	_apply_all_bindings_to_input_map()
	_apply_display_settings()
	_apply_audio_settings()
	_ensure_ui_gamepad_nav()
	_refresh_active_gamepad_device()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)


static func prompt_for(action: String, force_device: int = -1) -> String:
	if instance != null:
		return instance.get_prompt(action, force_device)
	return action


static func gamepad_active() -> bool:
	return instance != null and instance.is_gamepad_active()


static func invert_y_enabled() -> bool:
	return instance != null and instance.invert_aim_y


static func pad_aim_sens() -> float:
	return instance.gamepad_aim_sensitivity if instance != null else 1.0


static func deadzone() -> float:
	return instance.stick_deadzone if instance != null else 0.16


static func active_gamepad_device() -> int:
	if instance != null:
		instance._refresh_active_gamepad_device()
		return instance._active_gamepad_device_id
	var connected: Array[int] = Input.get_connected_joypads()
	return connected[0] if not connected.is_empty() else 0


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton:
		var pad_button: InputEventJoypadButton = event as InputEventJoypadButton
		_active_gamepad_device_id = pad_button.device
		if not is_listening_rebind and pad_button.pressed:
			_set_device(DeviceType.GAMEPAD)
	elif event is InputEventJoypadMotion:
		var pad_motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		_active_gamepad_device_id = pad_motion.device
		if not is_listening_rebind and absf(pad_motion.axis_value) >= STICK_SWITCH_THRESHOLD:
			_set_device(DeviceType.GAMEPAD)
	if is_listening_rebind:
		return
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and not ke.echo:
			_set_device(DeviceType.KEYBOARD_MOUSE)
	elif event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed:
			_set_device(DeviceType.KEYBOARD_MOUSE)
	elif event is InputEventMouseMotion:
		var mm: InputEventMouseMotion = event as InputEventMouseMotion
		if mm.relative.length() >= MOUSE_SWITCH_PX:
			_set_device(DeviceType.KEYBOARD_MOUSE)


func _refresh_active_gamepad_device() -> void:
	var connected: Array[int] = Input.get_connected_joypads()
	if connected.has(_active_gamepad_device_id):
		return
	_active_gamepad_device_id = connected[0] if not connected.is_empty() else 0


func _on_joy_connection_changed(_device: int, _connected: bool) -> void:
	_refresh_active_gamepad_device()


func _set_device(dev: int) -> void:
	if current_device == dev:
		return
	current_device = dev
	device_changed.emit(current_device)


func is_gamepad_active() -> bool:
	return current_device == DeviceType.GAMEPAD


func _init_default_bindings() -> void:
	_bindings = {
		"move_forward": {"kb": _key_spec(KEY_W), "pad": _axis_spec(JOY_AXIS_TRIGGER_RIGHT, 1.0)},
		"move_backward": {"kb": _key_spec(KEY_S), "pad": _axis_spec(JOY_AXIS_TRIGGER_LEFT, 1.0)},
		"steer_left": {"kb": _key_spec(KEY_A), "pad": _axis_spec(JOY_AXIS_LEFT_X, -1.0)},
		"steer_right": {"kb": _key_spec(KEY_D), "pad": _axis_spec(JOY_AXIS_LEFT_X, 1.0)},
		"drift": {"kb": _key_spec(KEY_SPACE), "pad": _joy_btn_spec(JOY_BUTTON_A)},
		"manual_boost": {"kb": _key_spec(KEY_SHIFT), "pad": _joy_btn_spec(JOY_BUTTON_X)},
		"aim_mode": {"kb": _mouse_spec(MOUSE_BUTTON_RIGHT), "pad": _joy_btn_spec(JOY_BUTTON_LEFT_SHOULDER)},
		"fire_item": {"kb": _key_spec(KEY_E), "pad": _joy_btn_spec(JOY_BUTTON_RIGHT_SHOULDER)},
		"equip_item": {"kb": _key_spec(KEY_Q), "pad": _joy_btn_spec(JOY_BUTTON_Y)},
		"reset_car": {"kb": _key_spec(KEY_R), "pad": _joy_btn_spec(JOY_BUTTON_BACK)},
		"toggle_tweak_panel": {"kb": _key_spec(KEY_TAB), "pad": _joy_btn_spec(JOY_BUTTON_DPAD_DOWN)},
		"toggle_telemetry": {"kb": _key_spec(KEY_F3), "pad": _joy_btn_spec(JOY_BUTTON_DPAD_UP)},
		"toggle_drone_cam": {"kb": _key_spec(KEY_V), "pad": _joy_btn_spec(JOY_BUTTON_RIGHT_STICK)},
		"pause_game": {"kb": _key_spec(KEY_ESCAPE), "pad": _joy_btn_spec(JOY_BUTTON_START)},
	}


func _ensure_ui_gamepad_nav() -> void:
	# Ensure ui_accept / ui_cancel / ui_up / ui_down / ui_left / ui_right work seamlessly on gamepad + keyboard
	_add_event_if_missing("ui_accept", _make_joy_btn(JOY_BUTTON_A))
	_add_event_if_missing("ui_cancel", _make_joy_btn(JOY_BUTTON_B))
	_add_event_if_missing("ui_up", _make_joy_btn(JOY_BUTTON_DPAD_UP))
	_add_event_if_missing("ui_down", _make_joy_btn(JOY_BUTTON_DPAD_DOWN))
	_add_event_if_missing("ui_left", _make_joy_btn(JOY_BUTTON_DPAD_LEFT))
	_add_event_if_missing("ui_right", _make_joy_btn(JOY_BUTTON_DPAD_RIGHT))
	_add_event_if_missing("ui_up", _make_joy_axis(JOY_AXIS_LEFT_Y, -1.0))
	_add_event_if_missing("ui_down", _make_joy_axis(JOY_AXIS_LEFT_Y, 1.0))
	_add_event_if_missing("ui_left", _make_joy_axis(JOY_AXIS_LEFT_X, -1.0))
	_add_event_if_missing("ui_right", _make_joy_axis(JOY_AXIS_LEFT_X, 1.0))


func _add_event_if_missing(action: String, ev: InputEvent) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	if not InputMap.action_has_event(action, ev):
		InputMap.action_add_event(action, ev)


func _apply_all_bindings_to_input_map() -> void:
	for meta in ACTION_META:
		var action: String = String(meta["action"])
		if not InputMap.has_action(action):
			InputMap.add_action(action, stick_deadzone)
		else:
			InputMap.action_set_deadzone(action, stick_deadzone)
		InputMap.action_erase_events(action)
		var entry: Dictionary = _bindings.get(action, {})
		if entry.has("kb"):
			var ev_kb: InputEvent = _spec_to_event(entry["kb"])
			if ev_kb != null:
				InputMap.action_add_event(action, ev_kb)
		if entry.has("pad"):
			var ev_pad: InputEvent = _spec_to_event(entry["pad"])
			if ev_pad != null:
				InputMap.action_add_event(action, ev_pad)
		# Keep arrow keys as secondary convenience for driving
		match action:
			"move_forward":
				InputMap.action_add_event(action, _make_key(KEY_UP))
			"move_backward":
				InputMap.action_add_event(action, _make_key(KEY_DOWN))
			"steer_left":
				InputMap.action_add_event(action, _make_key(KEY_LEFT))
			"steer_right":
				InputMap.action_add_event(action, _make_key(KEY_RIGHT))


func rebind_action_from_event(action: String, event: InputEvent, for_gamepad: bool) -> bool:
	last_rebind_message = ""
	if not _bindings.has(action):
		last_rebind_message = TranslationServer.translate("REBIND_MISSING_ACTION")
		return false
	var spec: Dictionary = _event_to_spec(event, for_gamepad)
	if spec.is_empty():
		last_rebind_message = TranslationServer.translate("REBIND_INVALID_INPUT")
		return false
	var slot: String = "pad" if for_gamepad else "kb"
	if not for_gamepad and String(spec.get("type", "")) == "key":
		var key_code: int = int(spec.get("code", KEY_NONE))
		if key_code in FIXED_DRIVING_KEYS:
			last_rebind_message = TranslationServer.translate("REBIND_FIXED_ARROW")
			return false

	var old_spec: Dictionary = (_bindings[action] as Dictionary).get(slot, {}).duplicate(true)
	var occupied_action: String = ""
	for meta in ACTION_META:
		var other_action: String = String(meta["action"])
		if other_action == action:
			continue
		var other_binding: Dictionary = _bindings.get(other_action, {})
		var other_spec: Dictionary = other_binding.get(slot, {})
		if other_spec == spec:
			occupied_action = other_action
			break

	var new_entry: Dictionary = (_bindings[action] as Dictionary).duplicate(true)
	new_entry[slot] = spec
	_bindings[action] = new_entry
	if not occupied_action.is_empty():
		var occupied_entry: Dictionary = (_bindings[occupied_action] as Dictionary).duplicate(true)
		occupied_entry[slot] = old_spec
		_bindings[occupied_action] = occupied_entry
	_apply_all_bindings_to_input_map()
	save_settings()
	bindings_changed.emit()
	last_rebind_message = TranslationServer.translate("REBIND_STATUS_SAVED")
	if not occupied_action.is_empty():
		last_rebind_message = TranslationServer.translate("REBIND_SWAPPED") % _action_label(occupied_action)
	return true


func _action_label(action: String) -> String:
	for meta in ACTION_META:
		if String(meta["action"]) == action:
			return tr(String(meta["label"]))
	return action


func reset_all_bindings() -> void:
	_init_default_bindings()
	_apply_all_bindings_to_input_map()
	save_settings()
	bindings_changed.emit()


func get_prompt(action: String, force_device: int = -1) -> String:
	var dev: int = current_device if force_device < 0 else force_device
	var slot: String = "pad" if dev == DeviceType.GAMEPAD else "kb"
	var entry: Dictionary = _bindings.get(action, {})
	if not entry.has(slot):
		return "?"
	return _spec_to_label(entry[slot])


func set_locale(value: String, persist: bool = true) -> void:
	if not SUPPORTED_LOCALES.has(value):
		return
	if locale == value:
		return
	locale = value
	TranslationServer.set_locale(locale)
	if persist:
		save_settings()
	locale_changed.emit(locale)
	settings_changed.emit()


func set_fullscreen(enabled: bool) -> void:
	fullscreen_enabled = enabled
	_apply_display_settings()
	save_settings()
	settings_changed.emit()


func set_vsync(enabled: bool) -> void:
	vsync_enabled = enabled
	_apply_display_settings()
	save_settings()
	settings_changed.emit()


## Window size used in windowed mode. Only values from RESOLUTION_PRESETS are accepted.
func set_window_resolution(resolution: Vector2i) -> void:
	if not RESOLUTION_PRESETS.has(resolution):
		return
	window_resolution = resolution
	_apply_display_settings()
	save_settings()
	settings_changed.emit()


func set_quality_preset(preset: QualityPreset) -> void:
	quality_preset = clampi(preset, QualityPreset.LOW, QualityPreset.HIGH) as QualityPreset
	_apply_display_settings()
	save_settings()
	settings_changed.emit()


## Frame-rate cap in FPS, 0 for unlimited. Only values from FPS_CAP_OPTIONS are accepted.
func set_max_fps(fps: int) -> void:
	if not FPS_CAP_OPTIONS.has(fps):
		return
	max_fps = fps
	_apply_display_settings()
	save_settings()
	settings_changed.emit()


func set_master_volume(linear: float) -> void:
	master_volume = clampf(linear, 0.0, 1.0)
	_apply_audio_settings()
	save_settings()
	settings_changed.emit()


func set_sfx_volume(linear: float) -> void:
	sfx_volume = clampf(linear, 0.0, 1.0)
	_apply_audio_settings()
	save_settings()
	settings_changed.emit()


func set_music_volume(linear: float) -> void:
	music_volume = clampf(linear, 0.0, 1.0)
	_apply_audio_settings()
	save_settings()
	settings_changed.emit()


func set_invert_aim_y(enabled: bool) -> void:
	invert_aim_y = enabled
	save_settings()
	settings_changed.emit()


func set_gamepad_aim_sensitivity(val: float) -> void:
	gamepad_aim_sensitivity = clampf(val, 0.2, 3.0)
	save_settings()
	settings_changed.emit()


func set_stick_deadzone(val: float) -> void:
	stick_deadzone = clampf(val, 0.05, 0.40)
	_apply_all_bindings_to_input_map()
	save_settings()
	settings_changed.emit()


func _apply_display_settings() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var target_mode: DisplayServer.WindowMode = DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen_enabled else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != target_mode:
		DisplayServer.window_set_mode(target_mode)
	if not fullscreen_enabled:
		_apply_window_resolution()
	var target_vsync: DisplayServer.VSyncMode = DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED
	DisplayServer.window_set_vsync_mode(target_vsync)
	Engine.max_fps = max_fps
	_apply_quality_preset()


## Resizes and re-centres the window when it differs from the chosen preset. The size is clamped to
## the usable screen area so a 2560x1440 choice still fits on a 1080p monitor.
func _apply_window_resolution() -> void:
	var screen: int = DisplayServer.window_get_current_screen()
	var usable: Rect2i = DisplayServer.screen_get_usable_rect(screen)
	var target_size: Vector2i = window_resolution.min(usable.size)
	if DisplayServer.window_get_size() == target_size:
		return
	DisplayServer.window_set_size(target_size)
	DisplayServer.window_set_position(usable.position + (usable.size - target_size) / 2)


func _apply_quality_preset() -> void:
	var preset: Dictionary = QUALITY_PRESETS[quality_preset]
	var root_viewport: Viewport = get_tree().root
	var scale_3d: float = float(preset["scale_3d"])
	root_viewport.msaa_3d = preset["msaa_3d"] as Viewport.MSAA
	root_viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale_3d < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	root_viewport.scaling_3d_scale = scale_3d
	var atlas_size: int = int(preset["shadow_atlas_size"])
	var soft_quality: RenderingServer.ShadowQuality = preset["soft_shadow_quality"] as RenderingServer.ShadowQuality
	root_viewport.positional_shadow_atlas_size = atlas_size
	RenderingServer.directional_shadow_atlas_set_size(atlas_size, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(soft_quality)
	RenderingServer.positional_soft_shadow_filter_set_quality(soft_quality)


## Volumes are linear 0..1. Zero mutes the bus. Bus names come from default_bus_layout.tres.
func _apply_audio_settings() -> void:
	_set_bus_volume(GameAudio.BUS_MASTER, master_volume)
	_set_bus_volume(GameAudio.BUS_SFX, sfx_volume)
	_set_bus_volume(GameAudio.BUS_MUSIC, music_volume)


static func _set_bus_volume(bus_name: StringName, linear: float) -> void:
	var bus_index: int = AudioServer.get_bus_index(bus_name)
	if bus_index < 0:
		return
	AudioServer.set_bus_mute(bus_index, linear <= 0.0)
	AudioServer.set_bus_volume_db(bus_index, linear_to_db(maxf(linear, 0.0001)))


func save_settings() -> void:
	var f: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write %s (error %d)" % [SETTINGS_PATH, FileAccess.get_open_error()])
		return
	f.store_string(JSON.stringify(settings_to_dictionary(), "  "))
	f.close()


## Everything save_settings() writes, in the current schema.
func settings_to_dictionary() -> Dictionary:
	var current_settings: Dictionary = {
		"schema_version": SETTINGS_SCHEMA_VERSION,
		"locale": locale,
		"fullscreen": fullscreen_enabled,
		"vsync": vsync_enabled,
		"window_resolution": [window_resolution.x, window_resolution.y],
		"quality_preset": int(quality_preset),
		"max_fps": max_fps,
		"master_volume": master_volume,
		"sfx_volume": sfx_volume,
		"music_volume": music_volume,
		"invert_aim_y": invert_aim_y,
		"gamepad_aim_sensitivity": gamepad_aim_sensitivity,
		"stick_deadzone": stick_deadzone,
		"bindings": _bindings,
	}
	if _future_schema_settings.is_empty():
		return current_settings
	var preserved_settings: Dictionary = _future_schema_settings.duplicate(true)
	current_settings.erase("schema_version")
	preserved_settings.merge(current_settings, true)
	return preserved_settings


## Reads the settings file. An unreadable file is copied aside and defaults are used. A file older than
## SETTINGS_SCHEMA_VERSION is rewritten in the current format straight away.
func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
	if not (parsed is Dictionary):
		push_warning("%s could not be parsed. Using default settings, a copy is kept at %s" % [SETTINGS_PATH, UNREADABLE_SETTINGS_BACKUP_PATH])
		DirAccess.copy_absolute(SETTINGS_PATH, UNREADABLE_SETTINGS_BACKUP_PATH)
		return
	if apply_saved_settings(parsed as Dictionary):
		save_settings()


## Applies parsed settings data field by field. A missing, mistyped or out-of-range field keeps its
## current value and each saved binding is validated on its own. Returns true when the data is older
## than SETTINGS_SCHEMA_VERSION and should be written back in the current format.
func apply_saved_settings(d: Dictionary) -> bool:
	var saved_version: int = int(_read_number(d, "schema_version", 1.0, 1.0, 1000000.0))
	_future_schema_settings = d.duplicate(true) if saved_version > SETTINGS_SCHEMA_VERSION else {}
	locale = _read_locale(d.get("locale"))
	TranslationServer.set_locale(locale)
	fullscreen_enabled = _read_bool(d, "fullscreen", fullscreen_enabled)
	vsync_enabled = _read_bool(d, "vsync", vsync_enabled)
	window_resolution = _read_resolution(d.get("window_resolution"), window_resolution)
	quality_preset = int(_read_number(d, "quality_preset", quality_preset, QualityPreset.LOW, QualityPreset.HIGH)) as QualityPreset
	var saved_fps: int = int(_read_number(d, "max_fps", max_fps, 0.0, 1000.0))
	max_fps = saved_fps if FPS_CAP_OPTIONS.has(saved_fps) else max_fps
	master_volume = _read_number(d, "master_volume", master_volume, 0.0, 1.0)
	sfx_volume = _read_number(d, "sfx_volume", sfx_volume, 0.0, 1.0)
	music_volume = _read_number(d, "music_volume", music_volume, 0.0, 1.0)
	invert_aim_y = _read_bool(d, "invert_aim_y", invert_aim_y)
	gamepad_aim_sensitivity = _read_number(d, "gamepad_aim_sensitivity", gamepad_aim_sensitivity, 0.2, 3.0)
	stick_deadzone = _read_number(d, "stick_deadzone", stick_deadzone, 0.05, 0.40)
	var saved_bindings: Variant = d.get("bindings")
	if saved_bindings is Dictionary:
		_load_saved_bindings(saved_bindings as Dictionary)
	return saved_version < SETTINGS_SCHEMA_VERSION


func _load_saved_bindings(saved_bindings: Dictionary) -> void:
	for action_key in saved_bindings.keys():
		var action: String = String(action_key)
		var saved_entry: Variant = saved_bindings[action_key]
		if not _bindings.has(action) or not (saved_entry is Dictionary):
			continue
		for slot in ["kb", "pad"]:
			var spec: Dictionary = _sanitize_binding_spec((saved_entry as Dictionary).get(slot), slot)
			if not spec.is_empty():
				_bindings[action][slot] = spec


static func _read_bool(d: Dictionary, key: String, fallback: bool) -> bool:
	var value: Variant = d.get(key)
	return bool(value) if value is bool else fallback


static func _read_locale(value: Variant) -> String:
	return String(value) if value is String and SUPPORTED_LOCALES.has(value) else DEFAULT_LOCALE


static func _read_number(d: Dictionary, key: String, fallback: float, min_value: float, max_value: float) -> float:
	var value: Variant = d.get(key)
	if not (value is float or value is int):
		return fallback
	return clampf(float(value), min_value, max_value)


static func _read_resolution(value: Variant, fallback: Vector2i) -> Vector2i:
	if not (value is Array) or (value as Array).size() != 2:
		return fallback
	var pair: Array = value as Array
	if not ((pair[0] is float or pair[0] is int) and (pair[1] is float or pair[1] is int)):
		return fallback
	var resolution: Vector2i = Vector2i(int(pair[0]), int(pair[1]))
	return resolution if RESOLUTION_PRESETS.has(resolution) else fallback


## Returns a clean binding spec (integer codes, axis direction of exactly +1 or -1), or an empty
## Dictionary when the saved value is the wrong shape or does not belong in `slot` ("kb" or "pad").
static func _sanitize_binding_spec(raw: Variant, slot: String) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var spec: Dictionary = raw as Dictionary
	var type_value: Variant = spec.get("type")
	var code_value: Variant = spec.get("code")
	if not (type_value is String) or not (code_value is float or code_value is int):
		return {}
	var code: int = int(code_value)
	match String(type_value):
		"key":
			if slot == "kb" and code > KEY_NONE and not FIXED_DRIVING_KEYS.has(code):
				return _key_spec(code)
		"mouse":
			if slot == "kb" and code >= MOUSE_BUTTON_LEFT and code <= MOUSE_BUTTON_XBUTTON2:
				return _mouse_spec(code)
		"joy_btn":
			if slot == "pad" and code >= 0 and code < JOY_BUTTON_MAX:
				return _joy_btn_spec(code)
		"joy_axis":
			var dir_value: Variant = spec.get("dir", 1.0)
			var direction: float = -1.0 if (dir_value is float or dir_value is int) and float(dir_value) < 0.0 else 1.0
			if slot == "pad" and code >= 0 and code < JOY_AXIS_MAX:
				return _axis_spec(code, direction)
	return {}


static func _key_spec(keycode: int) -> Dictionary:
	return {"type": "key", "code": keycode}


static func _mouse_spec(btn: int) -> Dictionary:
	return {"type": "mouse", "code": btn}


static func _joy_btn_spec(btn: int) -> Dictionary:
	return {"type": "joy_btn", "code": btn}


static func _axis_spec(axis: int, dir: float) -> Dictionary:
	return {"type": "joy_axis", "code": axis, "dir": dir}


static func _make_key(keycode: int) -> InputEventKey:
	var ev: InputEventKey = InputEventKey.new()
	ev.physical_keycode = keycode as Key
	return ev


static func _make_joy_btn(btn: int) -> InputEventJoypadButton:
	var ev: InputEventJoypadButton = InputEventJoypadButton.new()
	ev.button_index = btn as JoyButton
	return ev


static func _make_joy_axis(axis: int, dir: float) -> InputEventJoypadMotion:
	var ev: InputEventJoypadMotion = InputEventJoypadMotion.new()
	ev.axis = axis as JoyAxis
	ev.axis_value = dir
	return ev


static func _spec_to_event(spec: Dictionary) -> InputEvent:
	var t: String = String(spec.get("type", ""))
	var code: int = int(spec.get("code", 0))
	match t:
		"key":
			return _make_key(code)
		"mouse":
			var mb: InputEventMouseButton = InputEventMouseButton.new()
			mb.button_index = code as MouseButton
			return mb
		"joy_btn":
			return _make_joy_btn(code)
		"joy_axis":
			return _make_joy_axis(code, float(spec.get("dir", 1.0)))
	return null


static func _event_to_spec(event: InputEvent, for_gamepad: bool) -> Dictionary:
	if not for_gamepad:
		if event is InputEventKey:
			var ke: InputEventKey = event as InputEventKey
			var code: int = ke.physical_keycode if ke.physical_keycode != KEY_NONE else ke.keycode
			if code != KEY_NONE:
				return _key_spec(code)
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			return _mouse_spec(mb.button_index)
	else:
		if event is InputEventJoypadButton:
			var jb: InputEventJoypadButton = event as InputEventJoypadButton
			return _joy_btn_spec(jb.button_index)
		elif event is InputEventJoypadMotion:
			var jm: InputEventJoypadMotion = event as InputEventJoypadMotion
			if absf(jm.axis_value) >= 0.55:
				return _axis_spec(jm.axis, 1.0 if jm.axis_value > 0.0 else -1.0)
	return {}


static func _spec_to_label(spec: Dictionary) -> String:
	var t: String = String(spec.get("type", ""))
	var code: int = int(spec.get("code", 0))
	match t:
		"key":
			match code:
				KEY_SPACE: return "Space"
				KEY_SHIFT: return "Shift"
				KEY_ESCAPE: return "Esc"
				KEY_TAB: return "Tab"
				KEY_CTRL: return "Ctrl"
				KEY_ALT: return "Alt"
				KEY_ENTER: return "Enter"
				_:
					return OS.get_keycode_string(code as Key)
		"mouse":
			match code:
				MOUSE_BUTTON_LEFT: return TranslationServer.translate("MOUSE_LEFT")
				MOUSE_BUTTON_RIGHT: return TranslationServer.translate("MOUSE_RIGHT")
				MOUSE_BUTTON_MIDDLE: return TranslationServer.translate("MOUSE_MIDDLE")
				MOUSE_BUTTON_XBUTTON1: return TranslationServer.translate("MOUSE_SIDE_1")
				MOUSE_BUTTON_XBUTTON2: return TranslationServer.translate("MOUSE_SIDE_2")
				_: return TranslationServer.translate("MOUSE_BUTTON") % code
		"joy_btn":
			match code:
				JOY_BUTTON_A: return "A"
				JOY_BUTTON_B: return "B"
				JOY_BUTTON_X: return "X"
				JOY_BUTTON_Y: return "Y"
				JOY_BUTTON_LEFT_SHOULDER: return "LB"
				JOY_BUTTON_RIGHT_SHOULDER: return "RB"
				JOY_BUTTON_LEFT_STICK: return "L3"
				JOY_BUTTON_RIGHT_STICK: return "R3"
				JOY_BUTTON_START: return "Menu"
				JOY_BUTTON_BACK: return "View"
				JOY_BUTTON_DPAD_UP: return TranslationServer.translate("DPAD_UP")
				JOY_BUTTON_DPAD_DOWN: return TranslationServer.translate("DPAD_DOWN")
				JOY_BUTTON_DPAD_LEFT: return TranslationServer.translate("DPAD_LEFT")
				JOY_BUTTON_DPAD_RIGHT: return TranslationServer.translate("DPAD_RIGHT")
				_: return "Pad%d" % code
		"joy_axis":
			var dir: float = float(spec.get("dir", 1.0))
			match code:
				JOY_AXIS_TRIGGER_RIGHT: return "RT"
				JOY_AXIS_TRIGGER_LEFT: return "LT"
				JOY_AXIS_LEFT_X: return "LS→" if dir > 0.0 else "LS←"
				JOY_AXIS_LEFT_Y: return "LS↓" if dir > 0.0 else "LS↑"
				JOY_AXIS_RIGHT_X: return "RS→" if dir > 0.0 else "RS←"
				JOY_AXIS_RIGHT_Y: return "RS↓" if dir > 0.0 else "RS↑"
				_: return "Axis%d" % code
	return "?"
