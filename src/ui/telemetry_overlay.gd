class_name TelemetryOverlay
extends CanvasLayer

## F3-toggled top-right telemetry overlay (never covers top-left minimap).
## Tracks motion, suspension, drift, physics timing, camera state, and recent events.

var target_car: DriftCar
var target_cam: DriftCamera

var _panel: PanelContainer
var _text_label: Label
var _events: Array[String] = []


func _ready() -> void:
	layer = 15
	_build_ui()
	_panel.visible = false
	if target_car != null:
		target_car.telemetry_event.connect(_on_event)


## Follows another car and camera (GameManager calls this after each map load).
func set_targets(car: DriftCar, cam: DriftCamera) -> void:
	if target_car != null and is_instance_valid(target_car) and target_car.telemetry_event.is_connected(_on_event):
		target_car.telemetry_event.disconnect(_on_event)
	target_car = car
	target_cam = cam
	_events.clear()
	if target_car != null:
		target_car.telemetry_event.connect(_on_event)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_telemetry"):
		_panel.visible = not _panel.visible
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.offset_left = -410
	_panel.offset_top = 48
	_panel.offset_right = -14
	_panel.offset_bottom = 390
	_panel.self_modulate = Color(0.08, 0.10, 0.14, 0.85)
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_panel)

	_text_label = Label.new()
	_text_label.add_theme_font_size_override("font_size", 12)
	_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_text_label)


func _on_event(msg: String) -> void:
	var stamp: String = "%.1fs" % (Time.get_ticks_msec() / 1000.0)
	_events.append("[%s] %s" % [stamp, msg])
	while _events.size() > 6:
		_events.pop_front()


func _process(_delta: float) -> void:
	if not _panel.visible or target_car == null:
		return

	var c: DriftCar = target_car
	var d: DriftController = c.controller
	var cam_dist: float = target_cam.current_distance_m if target_cam != null else 0.0
	var cam_comp: String = "YES" if (target_cam != null and target_cam.spring_arm_compressed) else "NO"
	var w: PackedFloat32Array = c.wheel_compressions

	var lines: PackedStringArray = PackedStringArray([
		"=== F3 TELEMETRY (120Hz Jolt) ===",
		"Speed: %.1f km/h (%.1f m/s) | vy: %.2f" % [c.speed_kmh, c.signed_speed_mps, c.linear_velocity.y],
		"Accel: a_long=%.2fg | a_lat=%.2fg | yaw=%.2f rad/s" % [c.long_accel_mps2 / 9.81, c.lat_accel_mps2 / 9.81, c.angular_velocity.y],
		"Drift: %s | T%d | beta=%.1f° (tgt=%.1f°)" % [d.get_state_label(), d.drift_tier, c.actual_slip_deg, d.signed_beta_deg],
		"Path:  omega=%.2f rad/s | R_est=%.1f m | FLUX=%.1f%%" % [d.path_yaw_rate, d.estimated_radius_m, d.flux_energy],
		"Susp:  wheels=%d/4 | air=%.2fm | comp=[%.2f %.2f %.2f %.2f]" % [c.grounded_wheels, c.air_height_m, w[0], w[1], w[2], w[3]],
		"Phys:  car_step=%.2f ms | mass=%.0f kg" % [c.last_physics_usec / 1000.0, c.mass],
		"Cam:   dist=%.2fm | spring_arm=%s | aim=%s" % [cam_dist, cam_comp, "360°" if (target_cam != null and target_cam.is_aiming) else "CHASE"],
		"--- Recent Events ---",
	])
	for ev in _events:
		lines.append(ev)
	_text_label.text = "\n".join(lines)
