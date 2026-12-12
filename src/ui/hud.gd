class_name ArcadeHud
extends CanvasLayer

## Clean arcade HUD showing speed, slip angle, drift state/tier, FLUX bar, FPS, and controls.

var target_car: DriftCar
var target_cam: DriftCamera
var target_track: ProvingTrackTimer

var _speed_label: Label
var _gear_label: Label
var _slip_label: Label
var _state_label: Label
var _flux_bar: ProgressBar
var _flux_text: Label
var _fps_label: Label
var _preset_label: Label
var _help_label: Label
var _aim_hint_label: Label
var _track_timer_label: Label
var _item_label: Label
var _item_cd_bar: ProgressBar


func _ready() -> void:
	layer = 5
	_build_ui()
	if InputHub.instance != null:
		InputHub.instance.locale_changed.connect(_on_locale_changed)


func _on_locale_changed(_locale: String) -> void:
	_refresh_control_prompts()
	_preset_label.text = tr("HUD_PRESET")
	if target_car != null:
		_process(0.0)


func _build_ui() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top-left controls & preset badge
	var tl_panel: PanelContainer = PanelContainer.new()
	tl_panel.position = Vector2(16, 16)
	tl_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tl_panel)

	var tl_box: VBoxContainer = VBoxContainer.new()
	tl_panel.add_child(tl_box)

	_preset_label = Label.new()
	_preset_label.text = tr("HUD_PRESET")
	_preset_label.add_theme_font_size_override("font_size", 16)
	tl_box.add_child(_preset_label)

	_help_label = Label.new()
	_help_label.add_theme_font_size_override("font_size", 13)
	_help_label.modulate = Color(0.88, 0.92, 0.96, 0.9)
	tl_box.add_child(_help_label)
	if InputHub.instance != null:
		InputHub.instance.device_changed.connect(_on_prompts_changed)
		InputHub.instance.bindings_changed.connect(_refresh_control_prompts)
	_refresh_control_prompts()

	# Top-center Track Timer / Finish Banner
	_track_timer_label = Label.new()
	_track_timer_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_track_timer_label.offset_left = -220
	_track_timer_label.offset_top = 14
	_track_timer_label.offset_right = 220
	_track_timer_label.offset_bottom = 52
	_track_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_track_timer_label.add_theme_font_size_override("font_size", 22)
	_track_timer_label.visible = false
	root.add_child(_track_timer_label)

	# Top-right FPS counter
	_fps_label = Label.new()
	_fps_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_fps_label.offset_left = -160
	_fps_label.offset_top = 14
	_fps_label.offset_right = -16
	_fps_label.offset_bottom = 42
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_fps_label.add_theme_font_size_override("font_size", 18)
	root.add_child(_fps_label)

	# Center-bottom aim indicator
	_aim_hint_label = Label.new()
	_aim_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_aim_hint_label.offset_left = -180
	_aim_hint_label.offset_top = -120
	_aim_hint_label.offset_right = 180
	_aim_hint_label.offset_bottom = -90
	_aim_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aim_hint_label.add_theme_font_size_override("font_size", 16)
	_aim_hint_label.visible = false
	root.add_child(_aim_hint_label)

	# Bottom-right speedometer & FLUX cluster
	var br_panel: PanelContainer = PanelContainer.new()
	br_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	br_panel.offset_left = -310
	br_panel.offset_top = -175
	br_panel.offset_right = -20
	br_panel.offset_bottom = -20
	br_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(br_panel)

	var br_box: VBoxContainer = VBoxContainer.new()
	br_panel.add_child(br_box)

	var row1: HBoxContainer = HBoxContainer.new()
	br_box.add_child(row1)

	_speed_label = Label.new()
	_speed_label.text = "0"
	_speed_label.add_theme_font_size_override("font_size", 46)
	row1.add_child(_speed_label)

	var unit_lbl: Label = Label.new()
	unit_lbl.text = tr("HUD_SPEED_UNIT")
	unit_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	unit_lbl.add_theme_font_size_override("font_size", 18)
	row1.add_child(unit_lbl)

	_gear_label = Label.new()
	_gear_label.text = "  D"
	_gear_label.add_theme_font_size_override("font_size", 24)
	row1.add_child(_gear_label)

	var row2: HBoxContainer = HBoxContainer.new()
	br_box.add_child(row2)

	_state_label = Label.new()
	_state_label.text = tr("HUD_STATE_GRIP")
	_state_label.add_theme_font_size_override("font_size", 18)
	_state_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(_state_label)

	_slip_label = Label.new()
	_slip_label.text = "β 0.0°"
	_slip_label.add_theme_font_size_override("font_size", 16)
	row2.add_child(_slip_label)

	_flux_text = Label.new()
	_flux_text.text = "FLUX 0%"
	_flux_text.add_theme_font_size_override("font_size", 14)
	br_box.add_child(_flux_text)

	_flux_bar = ProgressBar.new()
	_flux_bar.min_value = 0.0
	_flux_bar.max_value = 100.0
	_flux_bar.show_percentage = false
	_flux_bar.custom_minimum_size = Vector2(260, 18)
	br_box.add_child(_flux_bar)

	# Bottom-left modular item card (Giant Cannon status + cooldown bar)
	var bl_panel: PanelContainer = PanelContainer.new()
	bl_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bl_panel.offset_left = 20
	bl_panel.offset_top = -92
	bl_panel.offset_right = 270
	bl_panel.offset_bottom = -20
	bl_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bl_panel)

	var bl_box: VBoxContainer = VBoxContainer.new()
	bl_panel.add_child(bl_box)

	_item_label = Label.new()
	_item_label.text = tr("HUD_ITEM_FIRE")
	_item_label.add_theme_font_size_override("font_size", 14)
	bl_box.add_child(_item_label)

	_item_cd_bar = ProgressBar.new()
	_item_cd_bar.min_value = 0.0
	_item_cd_bar.max_value = 100.0
	_item_cd_bar.value = 100.0
	_item_cd_bar.show_percentage = false
	_item_cd_bar.custom_minimum_size = Vector2(230, 12)
	bl_box.add_child(_item_cd_bar)


func _on_prompts_changed(_dev: int) -> void:
	_refresh_control_prompts()


func _refresh_control_prompts() -> void:
	if _help_label == null:
		return
	var dev_tag: String = "[%s]" % tr("MENU_DEVICE_GAMEPAD" if InputHub.gamepad_active() else "MENU_DEVICE_KEYBOARD")
	var p_fwd: String = InputHub.prompt_for("move_forward")
	var p_bwd: String = InputHub.prompt_for("move_backward")
	var p_sl: String = InputHub.prompt_for("steer_left")
	var p_sr: String = InputHub.prompt_for("steer_right")
	var p_drift: String = InputHub.prompt_for("drift")
	var p_boost: String = InputHub.prompt_for("manual_boost")
	var p_eq: String = InputHub.prompt_for("equip_item")
	var p_fire: String = InputHub.prompt_for("fire_item")
	var p_aim: String = InputHub.prompt_for("aim_mode")
	var p_rst: String = InputHub.prompt_for("reset_car")
	var p_twk: String = InputHub.prompt_for("toggle_tweak_panel")
	var p_tel: String = InputHub.prompt_for("toggle_telemetry")
	var p_pau: String = InputHub.prompt_for("pause_game")
	var p_drone: String = InputHub.prompt_for("toggle_drone_cam")
	var aim_extra: String = "+RS" if InputHub.gamepad_active() else ""
	# Tweak panel and telemetry only exist in debug builds, so release builds leave their prompts out.
	var dev_prompts: String = "%s %s | %s %s | " % [p_twk, tr("HUD_DEV_TWEAK"), p_tel, tr("HUD_DEV_TELEMETRY")] if GameManager.is_dev_tools_enabled() else ""
	_help_label.text = "%s %s/%s %s | %s/%s %s | %s %s | %s %s | %s %s | %s %s\n%s%s %s | %s %s | %s%s %s | %s %s" % [
		dev_tag, p_fwd, p_bwd, tr("HUD_THROTTLE"), p_sl, p_sr, tr("HUD_STEERING"),
		p_drift, tr("HUD_DRIFT_ACTION"), p_boost, tr("HUD_BOOST_ACTION"), p_eq, tr("HUD_EQUIP_ACTION"), p_fire, tr("HUD_FIRE_ACTION"),
		p_aim, aim_extra, tr("HUD_AIM_ACTION"), p_rst, tr("HUD_RESET_ACTION"), dev_prompts, p_drone, tr("HUD_DRONE_ACTION"), p_pau, tr("HUD_PAUSE_ACTION")
	]


func _process(_delta: float) -> void:
	_fps_label.text = "%d FPS" % Engine.get_frames_per_second()
	if target_car == null:
		return

	var ctrl: DriftController = target_car.controller
	var cfg: VehicleDriftConfig = target_car.config
	_speed_label.text = "%d" % int(roundf(target_car.speed_kmh))
	_gear_label.text = "  R" if target_car.signed_speed_mps < -1.0 else "  D"
	_slip_label.text = "β %.1f°" % absf(target_car.actual_slip_deg)

	var state_str: String = ctrl.get_state_label()
	match state_str:
		"DRIFT READY": state_str = tr("HUD_STATE_READY")
		"REVERSE DRIFT": state_str = tr("HUD_STATE_REVERSE_DRIFT")
		"OVERDRIFT": state_str = tr("HUD_STATE_OVERDRIFT")
		"DRIFTING": state_str = tr("HUD_STATE_DRIFTING")
		"RECOVERING": state_str = tr("HUD_STATE_RECOVERING")
		"GRIP": state_str = tr("HUD_STATE_GRIP")
	if ctrl.drift_tier > 0 and ctrl.is_drifting():
		state_str += " T%d" % ctrl.drift_tier
	if ctrl.boost_timer > 0.0:
		state_str += " [BOOST %.1fs]" % ctrl.boost_timer
	_state_label.text = state_str

	if ctrl.is_overdrift or ctrl.drift_tier >= 3:
		_state_label.modulate = Color("#FFB703")
	elif ctrl.is_reversing and ctrl.is_drifting():
		_state_label.modulate = Color("#38BDF8")
	elif ctrl.is_drifting():
		_state_label.modulate = Color("#FB8500")
	else:
		_state_label.modulate = Color("#F8FAFC")

	_flux_bar.value = ctrl.flux_energy
	_flux_text.text = tr("HUD_FLUX") % int(roundf(ctrl.flux_energy))

	var uses_custom: bool = GameManager.is_dev_tools_enabled() and VehicleDriftConfig.has_user_default()
	var custom_tag: String = " [%s]" % tr("HUD_CUSTOM_DEFAULT" if uses_custom else "HUD_FACTORY_DEFAULT")
	_preset_label.text = "%s%s" % [tr("HUD_PRESET"), custom_tag]

	if target_cam != null and target_cam.is_aiming:
		_aim_hint_label.visible = true
		_aim_hint_label.text = tr("HUD_AIMING") % [int(roundf(target_cam.active_max_range_m)), tr("HUD_AIM_CLAMPED") if target_cam.aim_clamped else ""]
	else:
		_aim_hint_label.visible = false

	if target_track != null:
		if target_track.finish_banner_timer > 0.0:
			_track_timer_label.visible = true
			_track_timer_label.modulate = Color("#FFD166")
			_track_timer_label.text = tr("HUD_RACE_FINISHED") % [target_track.last_finish_sec, target_track.best_time_sec]
		elif target_track.is_run_active:
			_track_timer_label.visible = true
			_track_timer_label.modulate = Color("#34D399")
			_track_timer_label.text = tr("HUD_RACE_TIMER") % target_track.run_time_sec
		else:
			_track_timer_label.visible = false

	var primary_item: VehicleItemBase = target_car.get_primary_item()
	if primary_item != null:
		var st: Dictionary = primary_item.get_hud_status()
		_item_label.text = String(st.get("label", primary_item.display_name))
		_item_label.modulate = st.get("color", Color("#34D399"))
		_item_cd_bar.value = float(st.get("ready_ratio", 0.0)) * 100.0
