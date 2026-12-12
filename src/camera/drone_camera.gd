class_name DroneCamera
extends Camera3D

## Free-flying inspection camera for looking around a map.
## Mouse look while the cursor is captured, WASD to fly, Space / E up, Ctrl / Q down,
## Shift to fly faster, mouse wheel to change the base speed.

const MIN_SPEED: float = 4.0
const MAX_SPEED: float = 260.0
const PITCH_LIMIT_DEG: float = 89.0
const STICK_DEADZONE: float = 0.15

@export var mouse_sensitivity: float = 0.0022
@export var gamepad_look_speed: float = 2.4
@export var base_speed: float = 28.0
@export var fast_multiplier: float = 4.0
@export var acceleration: float = 9.0

var is_active: bool = false

var _yaw: float = 0.0
var _pitch: float = 0.0
var _velocity: Vector3 = Vector3.ZERO
var _hint_layer: CanvasLayer
var _hint_label: Label


func _ready() -> void:
	far = 2400.0
	fov = 70.0
	_build_hint()
	_hint_layer.visible = false


func activate_from(view: Transform3D) -> void:
	global_position = view.origin
	var forward: Vector3 = -view.basis.z.normalized()
	_yaw = atan2(-forward.x, -forward.z)
	_pitch = asin(clampf(forward.y, -1.0, 1.0))
	_apply_rotation()
	_velocity = Vector3.ZERO
	is_active = true
	make_current()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_refresh_hint()
	_hint_layer.visible = true


func deactivate() -> void:
	is_active = false
	_velocity = Vector3.ZERO
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hint_layer.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not is_active:
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			return
		var motion: InputEventMouseMotion = event as InputEventMouseMotion
		_yaw -= motion.relative.x * mouse_sensitivity
		_pitch -= motion.relative.y * mouse_sensitivity
		_apply_rotation()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var button: InputEventMouseButton = event as InputEventMouseButton
		if not button.pressed:
			return
		match button.button_index:
			MOUSE_BUTTON_LEFT:
				# Clicking recaptures the cursor after the pause menu or alt-tab released it.
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			MOUSE_BUTTON_WHEEL_UP:
				base_speed = clampf(base_speed * 1.2, MIN_SPEED, MAX_SPEED)
				_refresh_hint()
			MOUSE_BUTTON_WHEEL_DOWN:
				base_speed = clampf(base_speed / 1.2, MIN_SPEED, MAX_SPEED)
				_refresh_hint()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not is_active:
		return
	var pad_device: int = InputHub.active_gamepad_device()
	var look_stick: Vector2 = Vector2(Input.get_joy_axis(pad_device, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad_device, JOY_AXIS_RIGHT_Y))
	if look_stick.length() > STICK_DEADZONE:
		_yaw -= look_stick.x * gamepad_look_speed * delta
		_pitch -= look_stick.y * gamepad_look_speed * delta
		_apply_rotation()

	var forward_input: float = _key_axis(KEY_S, KEY_W)
	var right_input: float = _key_axis(KEY_A, KEY_D)
	var up_input: float = clampf(_key_axis(KEY_CTRL, KEY_SPACE) + _key_axis(KEY_Q, KEY_E), -1.0, 1.0)
	var move_stick: Vector2 = Vector2(Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad_device, JOY_AXIS_LEFT_Y))
	if move_stick.length() > STICK_DEADZONE:
		right_input += move_stick.x
		forward_input -= move_stick.y
	up_input += Input.get_joy_axis(pad_device, JOY_AXIS_TRIGGER_RIGHT) - Input.get_joy_axis(pad_device, JOY_AXIS_TRIGGER_LEFT)

	# Forward follows the view direction so you can dive toward whatever you look at.
	var view_forward: Vector3 = -global_transform.basis.z
	var flat_right: Vector3 = Vector3(cos(_yaw), 0.0, -sin(_yaw))
	var direction: Vector3 = view_forward * forward_input + flat_right * right_input + Vector3.UP * up_input
	if direction.length() > 1.0:
		direction = direction.normalized()
	var speed: float = base_speed
	if Input.is_physical_key_pressed(KEY_SHIFT):
		speed *= fast_multiplier
	_velocity = _velocity.lerp(direction * speed, clampf(acceleration * delta, 0.0, 1.0))
	global_position += _velocity * delta


func _key_axis(negative_key: Key, positive_key: Key) -> float:
	var value: float = 0.0
	if Input.is_physical_key_pressed(positive_key):
		value += 1.0
	if Input.is_physical_key_pressed(negative_key):
		value -= 1.0
	return value


func _apply_rotation() -> void:
	var limit: float = deg_to_rad(PITCH_LIMIT_DEG)
	_pitch = clampf(_pitch, -limit, limit)
	rotation = Vector3(_pitch, _yaw, 0.0)


func _build_hint() -> void:
	_hint_layer = CanvasLayer.new()
	_hint_layer.layer = 12
	add_child(_hint_layer)

	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.offset_top = 18
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.07, 0.12, 0.80)
	style.border_color = Color("#5CE1E6")
	style.border_width_left = 4
	style.set_corner_radius_all(4)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	_hint_layer.add_child(panel)

	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_font_size_override("font_size", 16)
	_hint_label.add_theme_color_override("font_color", Color("#E8F6FA"))
	panel.add_child(_hint_label)


func _refresh_hint() -> void:
	var toggle_prompt: String = InputHub.prompt_for("toggle_drone_cam")
	_hint_label.text = "无人机视角   鼠标 环视 | WASD 飞行 | Space/E 上升 | Ctrl/Q 下降 | Shift 加速 | 滚轮 调速 %.0f m/s | %s 返回车辆" % [
		base_speed, toggle_prompt
	]
