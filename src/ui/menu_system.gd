class_name GameMenuSystem
extends CanvasLayer

## Commercial-grade Title Screen, Pause Menu, and Settings Menu (General + Key/Gamepad Rebinding):
## - Runs with PROCESS_MODE_ALWAYS so it works seamlessly while get_tree().paused = true.
## - 100% Keyboard & Gamepad navigable with crisp focus highlights & LB/RB tab switching.
## - Automatically updates all navigation & keybind prompts when device switches!

enum MenuState {
	NONE,
	TITLE,
	PAUSE,
	SETTINGS,
}

signal game_started()
signal reset_car_requested()

var target_cam: DriftCamera
var start_in_title: bool = true

var state: MenuState = MenuState.NONE
var _return_state: MenuState = MenuState.TITLE
var _settings_tab: int = 0 # 0 = General, 1 = Controls

var _backdrop: ColorRect
var _title_panel: Control
var _pause_panel: Control
var _settings_panel: Control
var _rebind_overlay: PanelContainer
var _rebind_prompt_label: Label
var _footer_hint: Label

var _title_first_btn: Button
var _pause_first_btn: Button
var _settings_tab_gen_btn: Button
var _settings_tab_bind_btn: Button
var _settings_gen_page: VBoxContainer
var _settings_bind_page: VBoxContainer
var _settings_first_gen: Control
var _settings_first_bind: Control

# General settings widgets
var _cb_fullscreen: CheckBox
var _cb_vsync: CheckBox
var _cb_invert_y: CheckBox
var _sl_pad_sens: HSlider
var _lbl_pad_sens: Label
var _sl_deadzone: HSlider
var _lbl_deadzone: Label

# Rebind state
var _rebind_buttons: Dictionary = {} ## "action::kb" / "action::pad" -> Button
var _listening_action: String = ""
var _listening_for_gamepad: bool = false
var _listening_return_btn: Button

# Shared button styles for crisp Keyboard/Gamepad focus visibility
var _btn_normal_style: StyleBoxFlat
var _btn_hover_style: StyleBoxFlat
var _btn_focus_style: StyleBoxFlat


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_init_styles()
	_build_ui()
	if InputHub.instance != null:
		InputHub.instance.device_changed.connect(_on_device_changed)
		InputHub.instance.bindings_changed.connect(_refresh_rebind_labels)
	_refresh_footer_hint()
	_sync_general_widgets()
	_refresh_rebind_labels()
	if start_in_title:
		_set_state(MenuState.TITLE)
	else:
		_set_state(MenuState.NONE)


func is_menu_open() -> bool:
	return state != MenuState.NONE


func _init_styles() -> void:
	_btn_normal_style = StyleBoxFlat.new()
	_btn_normal_style.bg_color = Color(0.13, 0.17, 0.24, 0.92)
	_btn_normal_style.border_color = Color(0.28, 0.36, 0.48, 0.65)
	_btn_normal_style.set_border_width_all(1)
	_btn_normal_style.set_corner_radius_all(7)
	_btn_normal_style.content_margin_left = 14
	_btn_normal_style.content_margin_right = 14
	_btn_normal_style.content_margin_top = 8
	_btn_normal_style.content_margin_bottom = 8

	_btn_hover_style = _btn_normal_style.duplicate()
	_btn_hover_style.bg_color = Color(0.19, 0.27, 0.38, 0.96)
	_btn_hover_style.border_color = Color(0.45, 0.78, 1.0, 0.90)

	_btn_focus_style = _btn_normal_style.duplicate()
	_btn_focus_style.bg_color = Color(0.20, 0.32, 0.46, 0.98)
	_btn_focus_style.border_color = Color("#FFD166")
	_btn_focus_style.set_border_width_all(2)


func _style_btn(btn: Button, font_sz: int = 16) -> void:
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_stylebox_override("normal", _btn_normal_style)
	btn.add_theme_stylebox_override("hover", _btn_hover_style)
	btn.add_theme_stylebox_override("pressed", _btn_hover_style)
	btn.add_theme_stylebox_override("focus", _btn_focus_style)


func _build_ui() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.04, 0.06, 0.10, 0.58)
	root.add_child(_backdrop)

	_build_title_panel(root)
	_build_pause_panel(root)
	_build_settings_panel(root)
	_build_rebind_overlay(root)

	# Bottom dynamic navigation prompt bar (auto-switches Keyboard <-> Gamepad!)
	var footer_panel: PanelContainer = PanelContainer.new()
	footer_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer_panel.offset_top = -44
	footer_panel.offset_bottom = -8
	footer_panel.offset_left = 24
	footer_panel.offset_right = -24
	footer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fsb: StyleBoxFlat = StyleBoxFlat.new()
	fsb.bg_color = Color(0.06, 0.08, 0.12, 0.84)
	fsb.set_corner_radius_all(8)
	fsb.content_margin_left = 16
	fsb.content_margin_right = 16
	fsb.content_margin_top = 6
	fsb.content_margin_bottom = 6
	footer_panel.add_theme_stylebox_override("panel", fsb)
	_backdrop.add_child(footer_panel)

	_footer_hint = Label.new()
	_footer_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_footer_hint.add_theme_font_size_override("font_size", 14)
	_footer_hint.modulate = Color("#E2E8F0")
	footer_panel.add_child(_footer_hint)


func _make_card_style() -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.09, 0.13, 0.93)
	sb.border_color = Color(0.32, 0.68, 0.96, 0.60)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 28
	sb.content_margin_right = 28
	sb.content_margin_top = 24
	sb.content_margin_bottom = 24
	return sb


func _build_title_panel(root: Control) -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -240
	panel.offset_right = 240
	panel.offset_top = -190
	panel.offset_bottom = 190
	panel.add_theme_stylebox_override("panel", _make_card_style())
	root.add_child(panel)
	_title_panel = panel

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 14)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vb)

	var logo: Label = Label.new()
	logo.text = "DRIFTING IS ALL"
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	logo.add_theme_font_size_override("font_size", 36)
	logo.modulate = Color("#FFD166")
	vb.add_child(logo)

	var sub: Label = Label.new()
	sub.text = "漂移即一切 · 街机漂移 & 模块化载具试驾场"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 14)
	sub.modulate = Color("#94A3B8")
	vb.add_child(sub)

	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 10)
	vb.add_child(spacer)

	var start_btn: Button = Button.new()
	start_btn.text = "开始试驾"
	_style_btn(start_btn, 18)
	start_btn.pressed.connect(_on_start_pressed)
	vb.add_child(start_btn)
	_title_first_btn = start_btn

	var set_btn: Button = Button.new()
	set_btn.text = "游戏设置 & 键位"
	_style_btn(set_btn, 16)
	set_btn.pressed.connect(_open_settings.bind(MenuState.TITLE))
	vb.add_child(set_btn)

	var quit_btn: Button = Button.new()
	quit_btn.text = "退出游戏"
	_style_btn(quit_btn, 16)
	quit_btn.pressed.connect(_on_quit_pressed)
	vb.add_child(quit_btn)


func _build_pause_panel(root: Control) -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -210
	panel.offset_right = 210
	panel.offset_top = -195
	panel.offset_bottom = 195
	panel.add_theme_stylebox_override("panel", _make_card_style())
	root.add_child(panel)
	_pause_panel = panel

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(vb)

	var hdr: Label = Label.new()
	hdr.text = "游戏暂停"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 28)
	hdr.modulate = Color("#F8FAFC")
	vb.add_child(hdr)

	var resume_btn: Button = Button.new()
	resume_btn.text = "继续游戏"
	_style_btn(resume_btn, 17)
	resume_btn.pressed.connect(_on_resume_pressed)
	vb.add_child(resume_btn)
	_pause_first_btn = resume_btn

	var reset_btn: Button = Button.new()
	reset_btn.text = "重置车辆位置"
	_style_btn(reset_btn, 16)
	reset_btn.pressed.connect(_on_reset_car_pressed)
	vb.add_child(reset_btn)

	var set_btn: Button = Button.new()
	set_btn.text = "游戏设置 & 键位"
	_style_btn(set_btn, 16)
	set_btn.pressed.connect(_open_settings.bind(MenuState.PAUSE))
	vb.add_child(set_btn)

	var title_btn: Button = Button.new()
	title_btn.text = "返回开始界面"
	_style_btn(title_btn, 16)
	title_btn.pressed.connect(_set_state.bind(MenuState.TITLE))
	vb.add_child(title_btn)

	var quit_btn: Button = Button.new()
	quit_btn.text = "退出游戏"
	_style_btn(quit_btn, 16)
	quit_btn.pressed.connect(_on_quit_pressed)
	vb.add_child(quit_btn)


func _build_settings_panel(root: Control) -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -390
	panel.offset_right = 390
	panel.offset_top = -310
	panel.offset_bottom = 290
	panel.add_theme_stylebox_override("panel", _make_card_style())
	root.add_child(panel)
	_settings_panel = panel

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var hdr: Label = Label.new()
	hdr.text = "游戏设置"
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr.add_theme_font_size_override("font_size", 24)
	hdr.modulate = Color("#F8FAFC")
	vb.add_child(hdr)

	# 2 Settings Tabs
	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	vb.add_child(tab_row)

	_settings_tab_gen_btn = Button.new()
	_settings_tab_gen_btn.text = "通用与画面"
	_settings_tab_gen_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(_settings_tab_gen_btn, 15)
	_settings_tab_gen_btn.pressed.connect(_switch_settings_tab.bind(0))
	tab_row.add_child(_settings_tab_gen_btn)

	_settings_tab_bind_btn = Button.new()
	_settings_tab_bind_btn.text = "键鼠 / 手柄键位设置"
	_settings_tab_bind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(_settings_tab_bind_btn, 15)
	_settings_tab_bind_btn.pressed.connect(_switch_settings_tab.bind(1))
	tab_row.add_child(_settings_tab_bind_btn)

	# Scroll body
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)

	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	# --- Tab 0: General & Display ---
	_settings_gen_page = VBoxContainer.new()
	_settings_gen_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_gen_page.add_theme_constant_override("separation", 12)
	body.add_child(_settings_gen_page)

	_cb_fullscreen = CheckBox.new()
	_cb_fullscreen.text = "全屏显示"
	_cb_fullscreen.add_theme_font_size_override("font_size", 15)
	_cb_fullscreen.toggled.connect(func(on: bool) -> void:
		if InputHub.instance != null: InputHub.instance.set_fullscreen(on)
	)
	_settings_gen_page.add_child(_cb_fullscreen)
	_settings_first_gen = _cb_fullscreen

	_cb_vsync = CheckBox.new()
	_cb_vsync.text = "垂直同步 (VSync)"
	_cb_vsync.add_theme_font_size_override("font_size", 15)
	_cb_vsync.toggled.connect(func(on: bool) -> void:
		if InputHub.instance != null: InputHub.instance.set_vsync(on)
	)
	_settings_gen_page.add_child(_cb_vsync)

	_cb_invert_y = CheckBox.new()
	_cb_invert_y.text = "反转瞄准 Y 轴（上下反向）"
	_cb_invert_y.add_theme_font_size_override("font_size", 15)
	_cb_invert_y.toggled.connect(func(on: bool) -> void:
		if InputHub.instance != null: InputHub.instance.set_invert_aim_y(on)
	)
	_settings_gen_page.add_child(_cb_invert_y)

	# Gamepad Aim Sensitivity slider
	var sens_row: HBoxContainer = HBoxContainer.new()
	_settings_gen_page.add_child(sens_row)
	var sens_t: Label = Label.new()
	sens_t.text = "手柄右摇杆瞄准灵敏度"
	sens_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens_t.add_theme_font_size_override("font_size", 15)
	sens_row.add_child(sens_t)
	_lbl_pad_sens = Label.new()
	_lbl_pad_sens.add_theme_font_size_override("font_size", 15)
	_lbl_pad_sens.modulate = Color("#FFD166")
	sens_row.add_child(_lbl_pad_sens)

	_sl_pad_sens = HSlider.new()
	_sl_pad_sens.scrollable = false
	_sl_pad_sens.min_value = 0.2
	_sl_pad_sens.max_value = 3.0
	_sl_pad_sens.step = 0.05
	_sl_pad_sens.value_changed.connect(func(v: float) -> void:
		if InputHub.instance != null: InputHub.instance.set_gamepad_aim_sensitivity(v)
		_lbl_pad_sens.text = "%.2f×" % v
	)
	_settings_gen_page.add_child(_sl_pad_sens)

	# Stick Deadzone slider
	var dz_row: HBoxContainer = HBoxContainer.new()
	_settings_gen_page.add_child(dz_row)
	var dz_t: Label = Label.new()
	dz_t.text = "手柄摇杆死区"
	dz_t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dz_t.add_theme_font_size_override("font_size", 15)
	dz_row.add_child(dz_t)
	_lbl_deadzone = Label.new()
	_lbl_deadzone.add_theme_font_size_override("font_size", 15)
	_lbl_deadzone.modulate = Color("#FFD166")
	dz_row.add_child(_lbl_deadzone)

	_sl_deadzone = HSlider.new()
	_sl_deadzone.scrollable = false
	_sl_deadzone.min_value = 0.05
	_sl_deadzone.max_value = 0.40
	_sl_deadzone.step = 0.01
	_sl_deadzone.value_changed.connect(func(v: float) -> void:
		if InputHub.instance != null: InputHub.instance.set_stick_deadzone(v)
		_lbl_deadzone.text = "%.2f" % v
	)
	_settings_gen_page.add_child(_sl_deadzone)

	# --- Tab 1: Keyboard/Mouse & Gamepad Rebinding Table ---
	_settings_bind_page = VBoxContainer.new()
	_settings_bind_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_bind_page.add_theme_constant_override("separation", 6)
	_settings_bind_page.visible = false
	body.add_child(_settings_bind_page)

	var col_hdr: HBoxContainer = HBoxContainer.new()
	_settings_bind_page.add_child(col_hdr)
	var h1: Label = Label.new()
	h1.text = "操作功能"
	h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h1.modulate = Color("#74C7FF")
	col_hdr.add_child(h1)
	var h2: Label = Label.new()
	h2.text = "键鼠按键"
	h2.custom_minimum_size = Vector2(150, 0)
	h2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h2.modulate = Color("#74C7FF")
	col_hdr.add_child(h2)
	var h3: Label = Label.new()
	h3.text = "手柄按键"
	h3.custom_minimum_size = Vector2(150, 0)
	h3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	h3.modulate = Color("#74C7FF")
	col_hdr.add_child(h3)

	for meta in InputHub.ACTION_META:
		var act: String = String(meta["action"])
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_settings_bind_page.add_child(row)

		var lbl: Label = Label.new()
		lbl.text = String(meta["label"])
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 14)
		row.add_child(lbl)

		var kb_btn: Button = Button.new()
		kb_btn.custom_minimum_size = Vector2(150, 34)
		_style_btn(kb_btn, 13)
		kb_btn.pressed.connect(_start_rebind.bind(act, false, kb_btn))
		row.add_child(kb_btn)
		_rebind_buttons[act + "::kb"] = kb_btn
		if _settings_first_bind == null:
			_settings_first_bind = kb_btn

		var pad_btn: Button = Button.new()
		pad_btn.custom_minimum_size = Vector2(150, 34)
		_style_btn(pad_btn, 13)
		pad_btn.pressed.connect(_start_rebind.bind(act, true, pad_btn))
		row.add_child(pad_btn)
		_rebind_buttons[act + "::pad"] = pad_btn

	# Bottom bar: Reset Bindings + Back
	var bot_row: HBoxContainer = HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 10)
	vb.add_child(bot_row)

	var reset_bind_btn: Button = Button.new()
	reset_bind_btn.text = "恢复默认键位"
	reset_bind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(reset_bind_btn, 15)
	reset_bind_btn.pressed.connect(func() -> void:
		if InputHub.instance != null: InputHub.instance.reset_all_bindings()
	)
	bot_row.add_child(reset_bind_btn)

	var back_btn: Button = Button.new()
	back_btn.text = "返回"
	back_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(back_btn, 15)
	back_btn.pressed.connect(_close_settings)
	bot_row.add_child(back_btn)


func _build_rebind_overlay(root: Control) -> void:
	_rebind_overlay = PanelContainer.new()
	_rebind_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_rebind_overlay.offset_left = -250
	_rebind_overlay.offset_right = 250
	_rebind_overlay.offset_top = -70
	_rebind_overlay.offset_bottom = 70
	var sb: StyleBoxFlat = _make_card_style()
	sb.border_color = Color("#FFD166")
	sb.set_border_width_all(2)
	_rebind_overlay.add_theme_stylebox_override("panel", sb)
	_rebind_overlay.visible = false
	root.add_child(_rebind_overlay)

	_rebind_prompt_label = Label.new()
	_rebind_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rebind_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rebind_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rebind_prompt_label.add_theme_font_size_override("font_size", 16)
	_rebind_prompt_label.modulate = Color("#FFD166")
	_rebind_overlay.add_child(_rebind_prompt_label)


func _input(event: InputEvent) -> void:
	# 1. Active key/gamepad rebinding capture
	if not _listening_action.is_empty():
		if event is InputEventMouseMotion:
			return
		# Cancel on Esc (when binding gamepad) or Back/Start
		if event is InputEventKey:
			var ke: InputEventKey = event as InputEventKey
			if not ke.pressed or ke.echo:
				return
			if _listening_for_gamepad and ke.keycode == KEY_ESCAPE:
				_cancel_rebind()
				get_viewport().set_input_as_handled()
				return
			if not _listening_for_gamepad:
				if InputHub.instance != null and InputHub.instance.rebind_action_from_event(_listening_action, event, false):
					_finish_rebind()
				get_viewport().set_input_as_handled()
				return
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if not mb.pressed:
				return
			if not _listening_for_gamepad:
				if InputHub.instance != null and InputHub.instance.rebind_action_from_event(_listening_action, event, false):
					_finish_rebind()
			get_viewport().set_input_as_handled()
			return
		elif event is InputEventJoypadButton:
			var jb: InputEventJoypadButton = event as InputEventJoypadButton
			if not jb.pressed:
				return
			if _listening_for_gamepad:
				if InputHub.instance != null and InputHub.instance.rebind_action_from_event(_listening_action, event, true):
					_finish_rebind()
			elif jb.button_index == JOY_BUTTON_B:
				_cancel_rebind()
			get_viewport().set_input_as_handled()
			return
		elif event is InputEventJoypadMotion:
			var jm: InputEventJoypadMotion = event as InputEventJoypadMotion
			if _listening_for_gamepad and absf(jm.axis_value) >= 0.65:
				if InputHub.instance != null and InputHub.instance.rebind_action_from_event(_listening_action, event, true):
					_finish_rebind()
				get_viewport().set_input_as_handled()
			return
		return

	# 2. Pause toggle (Esc / Gamepad Start)
	if event.is_action_pressed("pause_game"):
		if state == MenuState.NONE:
			_set_state(MenuState.PAUSE)
			get_viewport().set_input_as_handled()
			return
		elif state == MenuState.PAUSE:
			_set_state(MenuState.NONE)
			get_viewport().set_input_as_handled()
			return
		elif state == MenuState.SETTINGS:
			_close_settings()
			get_viewport().set_input_as_handled()
			return

	# 3. Menu Back (ui_cancel = B / Esc) & Gamepad LB/RB tab switching in Settings
	if state != MenuState.NONE:
		if event.is_action_pressed("ui_cancel"):
			if state == MenuState.SETTINGS:
				_close_settings()
				get_viewport().set_input_as_handled()
				return
			elif state == MenuState.PAUSE:
				_set_state(MenuState.NONE)
				get_viewport().set_input_as_handled()
				return
		if state == MenuState.SETTINGS and event is InputEventJoypadButton:
			var jb: InputEventJoypadButton = event as InputEventJoypadButton
			if jb.pressed:
				if jb.button_index == JOY_BUTTON_LEFT_SHOULDER:
					_switch_settings_tab(0)
					get_viewport().set_input_as_handled()
				elif jb.button_index == JOY_BUTTON_RIGHT_SHOULDER:
					_switch_settings_tab(1)
					get_viewport().set_input_as_handled()


func _set_state(new_state: MenuState) -> void:
	state = new_state
	var open: bool = (state != MenuState.NONE)
	_backdrop.visible = open
	_title_panel.visible = (state == MenuState.TITLE)
	_pause_panel.visible = (state == MenuState.PAUSE)
	_settings_panel.visible = (state == MenuState.SETTINGS)
	_rebind_overlay.visible = false

	get_tree().paused = open
	if open:
		if target_cam != null and target_cam.is_aiming:
			target_cam.is_aiming = false
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		match state:
			MenuState.TITLE:
				_title_first_btn.grab_focus()
			MenuState.PAUSE:
				_pause_first_btn.grab_focus()
			MenuState.SETTINGS:
				_sync_general_widgets()
				_refresh_rebind_labels()
				_switch_settings_tab(_settings_tab)
	else:
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.gui_release_focus()


func _open_settings(from_state: MenuState) -> void:
	_return_state = from_state
	_set_state(MenuState.SETTINGS)


func _close_settings() -> void:
	_set_state(_return_state)


func _switch_settings_tab(idx: int) -> void:
	_settings_tab = idx
	_settings_gen_page.visible = (idx == 0)
	_settings_bind_page.visible = (idx == 1)
	_settings_tab_gen_btn.modulate = Color("#FFD166") if idx == 0 else Color(0.76, 0.80, 0.86)
	_settings_tab_bind_btn.modulate = Color("#FFD166") if idx == 1 else Color(0.76, 0.80, 0.86)
	if state == MenuState.SETTINGS:
		if idx == 0 and _settings_first_gen != null:
			_settings_first_gen.grab_focus()
		elif idx == 1 and _settings_first_bind != null:
			_settings_first_bind.grab_focus()


func _start_rebind(action: String, for_gamepad: bool, btn: Button) -> void:
	_listening_action = action
	_listening_for_gamepad = for_gamepad
	_listening_return_btn = btn
	if InputHub.instance != null:
		InputHub.instance.is_listening_rebind = true
	var dev_str: String = "手柄按键 / 扳机 / 摇杆" if for_gamepad else "键盘按键 / 鼠标按键"
	_rebind_prompt_label.text = "正在修改 [%s]\n请按下新的%s...\n(%s)" % [
		_action_display_name(action),
		dev_str,
		"按 Esc 取消" if for_gamepad else "手柄按 B 取消",
	]
	_rebind_overlay.visible = true


func _finish_rebind() -> void:
	_listening_action = ""
	if InputHub.instance != null:
		InputHub.instance.is_listening_rebind = false
	_rebind_overlay.visible = false
	_refresh_rebind_labels()
	if is_instance_valid(_listening_return_btn):
		_listening_return_btn.grab_focus()


func _cancel_rebind() -> void:
	_finish_rebind()


func _action_display_name(action: String) -> String:
	for meta in InputHub.ACTION_META:
		if String(meta["action"]) == action:
			return String(meta["label"])
	return action


func _sync_general_widgets() -> void:
	var ih: InputHub = InputHub.instance
	if ih == null:
		return
	_cb_fullscreen.set_pressed_no_signal(ih.fullscreen_enabled)
	_cb_vsync.set_pressed_no_signal(ih.vsync_enabled)
	_cb_invert_y.set_pressed_no_signal(ih.invert_aim_y)
	_sl_pad_sens.set_value_no_signal(ih.gamepad_aim_sensitivity)
	_lbl_pad_sens.text = "%.2f×" % ih.gamepad_aim_sensitivity
	_sl_deadzone.set_value_no_signal(ih.stick_deadzone)
	_lbl_deadzone.text = "%.2f" % ih.stick_deadzone


func _refresh_rebind_labels() -> void:
	for meta in InputHub.ACTION_META:
		var act: String = String(meta["action"])
		var kb_btn: Button = _rebind_buttons.get(act + "::kb", null)
		if kb_btn != null:
			kb_btn.text = InputHub.prompt_for(act, InputHub.DeviceType.KEYBOARD_MOUSE)
		var pad_btn: Button = _rebind_buttons.get(act + "::pad", null)
		if pad_btn != null:
			pad_btn.text = InputHub.prompt_for(act, InputHub.DeviceType.GAMEPAD)


func _on_device_changed(_dev: int) -> void:
	_refresh_footer_hint()


func _refresh_footer_hint() -> void:
	if InputHub.gamepad_active():
		_footer_hint.text = "[当前设备: 手柄]  LS / 十字键 导航  |  A 确认  |  B 返回  |  LB / RB 切换分页"
	else:
		_footer_hint.text = "[当前设备: 键鼠]  ↑↓←→ 导航  |  Enter / 左键 确认  |  Esc 返回"


func _on_start_pressed() -> void:
	_set_state(MenuState.NONE)
	game_started.emit()


func _on_resume_pressed() -> void:
	_set_state(MenuState.NONE)


func _on_reset_car_pressed() -> void:
	_set_state(MenuState.NONE)
	reset_car_requested.emit()


func _on_quit_pressed() -> void:
	get_tree().quit()
