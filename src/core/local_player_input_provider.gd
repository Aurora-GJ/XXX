class_name LocalPlayerInputProvider
extends VehicleInputProvider

## Reads the local keyboard, mouse and gamepad through the InputMap actions that InputHub manages.
## Edge presses come from _unhandled_input, so keys and clicks consumed by the GUI (tweak panel,
## menus) never reach the car. Analog axes are polled each physics tick.

var _pending: VehicleInput = VehicleInput.new()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("drift"):
		_pending.drift_toggle_pressed = true
	elif event.is_action_pressed("manual_boost"):
		_pending.manual_boost_pressed = true
	elif event.is_action_pressed("reset_car"):
		_pending.reset_pressed = true

	if event.is_action_pressed("equip_item"):
		_pending.equip_item_pressed = true
	elif event.is_action_pressed("fire_item") or _is_unbound_left_click_fire(event):
		_pending.fire_item_pressed = true

	if event.is_action_pressed("aim_mode"):
		# A press after a release in the same tick means the button ends up held.
		_pending.aim_mode_pressed = true
		_pending.aim_mode_released = false
		_pending.aim_mode_held = true
	elif event.is_action_released("aim_mode"):
		_pending.aim_mode_released = true
		_pending.aim_mode_held = false


func fill_input(out: VehicleInput) -> void:
	out.throttle = Input.get_action_strength("move_forward")
	out.reverse = Input.get_action_strength("move_backward")
	out.steer = Input.get_action_strength("steer_right") - Input.get_action_strength("steer_left")
	out.drift_held = Input.is_action_pressed("drift")
	out.drift_toggle_pressed = _pending.drift_toggle_pressed
	out.manual_boost_pressed = _pending.manual_boost_pressed
	out.reset_pressed = _pending.reset_pressed
	out.equip_item_pressed = _pending.equip_item_pressed
	out.fire_item_pressed = _pending.fire_item_pressed
	out.aim_mode_held = _pending.aim_mode_held
	out.aim_mode_pressed = _pending.aim_mode_pressed
	out.aim_mode_released = _pending.aim_mode_released
	_pending.clear_edges()


func set_input_enabled(enabled: bool) -> void:
	super.set_input_enabled(enabled)
	_pending.clear_edges()
	_pending.aim_mode_held = false


static func _is_left_click(event: InputEvent) -> bool:
	var mouse_button: InputEventMouseButton = event as InputEventMouseButton
	return mouse_button != null and mouse_button.pressed and mouse_button.button_index == MOUSE_BUTTON_LEFT


static func _is_unbound_left_click_fire(event: InputEvent) -> bool:
	if not _is_left_click(event):
		return false
	for action in InputHub.ACTION_META:
		var action_name: StringName = StringName(action["action"])
		if action_name == &"fire_item":
			continue
		if InputMap.event_is_action(event, action_name):
			return false
	return true
