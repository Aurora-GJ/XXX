class_name InputHub
extends Node

## Global Input & Settings Autoload (`InputManager` / `InputHub`):
## - Automatically detects active input device (Keyboard/Mouse vs Gamepad) and emits `device_changed`.
## - Manages default & user-rebound bindings for BOTH Keyboard/Mouse AND Gamepad via Godot InputMap.
## - Persists all keybindings & display/gamepad settings to `user://user_settings.json`.
## - Static accessors (`InputHub.get_prompt()`, etc.) work cleanly both at runtime AND in standalone CLI tests.

static var instance: InputHub

enum DeviceType {
	KEYBOARD_MOUSE = 0,
	GAMEPAD = 1,
}

signal device_changed(device: int)
signal bindings_changed()
signal settings_changed()

const SETTINGS_PATH: String = "user://user_settings.json"
const STICK_SWITCH_THRESHOLD: float = 0.28
const MOUSE_SWITCH_PX: float = 10.0

## All rebindable gameplay actions in display order
const ACTION_META: Array[Dictionary] = [
	{"action": "move_forward", "label": "油门前进"},
	{"action": "move_backward", "label": "刹车 / 倒车"},
	{"action": "steer_left", "label": "向左转向"},
	{"action": "steer_right", "label": "向右转向"},
	{"action": "drift", "label": "起漂 / 收漂"},
	{"action": "manual_boost", "label": "氮气加速"},
	{"action": "aim_mode", "label": "自由瞄准"},
	{"action": "fire_item", "label": "发射道具"},
	{"action": "equip_item", "label": "装配 / 卸下道具"},
	{"action": "reset_car", "label": "重置车辆"},
	{"action": "toggle_tweak_panel", "label": "打开 / 关闭调参栏"},
	{"action": "toggle_telemetry", "label": "开关遥测面板"},
	{"action": "pause_game", "label": "暂停菜单"},
]

var current_device: int = DeviceType.KEYBOARD_MOUSE
var is_listening_rebind: bool = false

## General & Gamepad user settings
var fullscreen_enabled: bool = false
var vsync_enabled: bool = true
var invert_aim_y: bool = false
var gamepad_aim_sensitivity: float = 1.0
var stick_deadzone: float = 0.16

## Per-action serialized bindings: action -> {"kb": Dictionary, "pad": Dictionary}
var _bindings: Dictionary = {}


func _ready() -> void:
	instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_default_bindings()
	load_settings()
	_apply_all_bindings_to_input_map()
	_apply_display_settings()
	_ensure_ui_gamepad_nav()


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


func _input(event: InputEvent) -> void:
	if is_listening_rebind:
		return
	if event is InputEventJoypadButton:
		var jb: InputEventJoypadButton = event as InputEventJoypadButton
		if jb.pressed:
			_set_device(DeviceType.GAMEPAD)
	elif event is InputEventJoypadMotion:
		var jm: InputEventJoypadMotion = event as InputEventJoypadMotion
		if absf(jm.axis_value) >= STICK_SWITCH_THRESHOLD:
			_set_device(DeviceType.GAMEPAD)
	elif event is InputEventKey:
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
	if not _bindings.has(action):
		return false
	var spec: Dictionary = _event_to_spec(event, for_gamepad)
	if spec.is_empty():
		return false
	var slot: String = "pad" if for_gamepad else "kb"
	var entry: Dictionary = _bindings[action]
	entry[slot] = spec
	_bindings[action] = entry
	_apply_all_bindings_to_input_map()
	save_settings()
	bindings_changed.emit()
	return true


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
	var target_vsync: DisplayServer.VSyncMode = DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED
	DisplayServer.window_set_vsync_mode(target_vsync)


func save_settings() -> void:
	var data: Dictionary = {
		"fullscreen": fullscreen_enabled,
		"vsync": vsync_enabled,
		"invert_aim_y": invert_aim_y,
		"gamepad_aim_sensitivity": gamepad_aim_sensitivity,
		"stick_deadzone": stick_deadzone,
		"bindings": _bindings,
	}
	var f: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  "))
		f.close()


func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var f: FileAccess = FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var d: Dictionary = parsed as Dictionary
	if d.has("fullscreen") and d["fullscreen"] is bool:
		fullscreen_enabled = bool(d["fullscreen"])
	if d.has("vsync") and d["vsync"] is bool:
		vsync_enabled = bool(d["vsync"])
	if d.has("invert_aim_y") and d["invert_aim_y"] is bool:
		invert_aim_y = bool(d["invert_aim_y"])
	if d.has("gamepad_aim_sensitivity") and (d["gamepad_aim_sensitivity"] is float or d["gamepad_aim_sensitivity"] is int):
		gamepad_aim_sensitivity = clampf(float(d["gamepad_aim_sensitivity"]), 0.2, 3.0)
	if d.has("stick_deadzone") and (d["stick_deadzone"] is float or d["stick_deadzone"] is int):
		stick_deadzone = clampf(float(d["stick_deadzone"]), 0.05, 0.40)
	if d.has("bindings") and d["bindings"] is Dictionary:
		var saved_b: Dictionary = d["bindings"]
		for k in saved_b.keys():
			var ks: String = String(k)
			if _bindings.has(ks) and saved_b[k] is Dictionary:
				var sb: Dictionary = saved_b[k]
				if sb.has("kb") and sb["kb"] is Dictionary:
					_bindings[ks]["kb"] = sb["kb"]
				if sb.has("pad") and sb["pad"] is Dictionary:
					_bindings[ks]["pad"] = sb["pad"]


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
				MOUSE_BUTTON_LEFT: return "左键"
				MOUSE_BUTTON_RIGHT: return "右键"
				MOUSE_BUTTON_MIDDLE: return "中键"
				MOUSE_BUTTON_XBUTTON1: return "侧键1"
				MOUSE_BUTTON_XBUTTON2: return "侧键2"
				_: return "鼠标%d" % code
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
				JOY_BUTTON_DPAD_UP: return "十字↑"
				JOY_BUTTON_DPAD_DOWN: return "十字↓"
				JOY_BUTTON_DPAD_LEFT: return "十字←"
				JOY_BUTTON_DPAD_RIGHT: return "十字→"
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
