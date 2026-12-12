class_name GameMenuSystem
extends CanvasLayer

## Title screen, map select, pause menu and settings (general + key / gamepad rebinding).
## - Runs with PROCESS_MODE_ALWAYS so it keeps working while get_tree().paused = true.
## - Fully keyboard & gamepad navigable; mouse hover moves focus so there is one highlight.
## - Navigation and keybind prompts update automatically when the input device changes.
## - Pure view: it reports page changes and requests through signals. GameManager owns pausing,
##   HUD visibility and map loading, and feeds the map list in with set_maps().

enum MenuState {
	NONE,
	TITLE,
	MAP_SELECT,
	PAUSE,
	SETTINGS,
	RESULTS,
}

const COLOR_INK: Color = Color("#0A111C")
const COLOR_PANEL: Color = Color(0.05, 0.08, 0.13, 0.92)
const COLOR_ICE: Color = Color("#EEF6FB")
const COLOR_MUTED: Color = Color("#93A7BC")
const COLOR_ACCENT: Color = Color("#FF7A1A")
const COLOR_CYAN: Color = Color("#5CE1E6")
const FONT_HEADING_PATH: String = "res://assets/fonts/BarlowCondensed-Bold.ttf"
const CJK_FONT_NAMES: PackedStringArray = ["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "sans-serif"]
const DEV_TOOL_ACTIONS: PackedStringArray = ["toggle_tweak_panel", "toggle_telemetry"]

signal reset_car_requested()
signal restart_requested()
## A map card was chosen. Emitted before the menu closes, also when it is the map already loaded.
signal map_requested(map_id: StringName)
## Emitted after every page change; NONE means all menus are closed.
signal menu_state_changed(new_state: MenuState)

var _maps: Array[MapDefinition] = []
var _current_map_id: StringName = &""

var state: MenuState = MenuState.NONE
var _return_state: MenuState = MenuState.TITLE
var _map_return_state: MenuState = MenuState.TITLE
var _settings_tab: int = 0 # 0 = General, 1 = Controls
var _ui_root: Control
var _last_results: Dictionary = {}
var _locale_refresh_queued: bool = false

var _body_font: Font
var _heading_font: Font
var _logo_font: Font

var _title_backdrop: TextureRect
var _dim_backdrop: ColorRect
var _title_panel: Control
var _map_panel: Control
var _pause_panel: Control
var _settings_panel: Control
var _results_panel: Control
var _results_text: Label
var _results_first_btn: Button
var _countdown_label: Label
var _rebind_overlay: PanelContainer
var _rebind_prompt_label: Label
var _rebind_status_label: Label
var _rebind_status_timer: float = 0.0
var _footer_panel: PanelContainer
var _footer_hint: Label

var _title_first_btn: Button
var _map_card_row: HBoxContainer
var _map_cards: Array[Button] = []
var _pause_first_btn: Button
var _settings_tab_gen_btn: Button
var _settings_tab_bind_btn: Button
var _settings_gen_page: VBoxContainer
var _settings_bind_page: VBoxContainer
var _settings_first_gen: Control
var _settings_first_bind: Control
var _settings_scroll: ScrollContainer

# General settings widgets
var _cb_fullscreen: CheckBox
var _cb_vsync: CheckBox
var _btn_resolution: Button
var _btn_fps_cap: Button
var _btn_quality: Button
var _btn_locale: Button
var _sl_master_volume: HSlider
var _lbl_master_volume: Label
var _sl_sfx_volume: HSlider
var _lbl_sfx_volume: Label
var _sl_music_volume: HSlider
var _lbl_music_volume: Label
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


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_fonts()
	_build_ui()
	if InputHub.instance != null:
		InputHub.instance.device_changed.connect(_on_device_changed)
		InputHub.instance.bindings_changed.connect(_refresh_rebind_labels)
		InputHub.instance.locale_changed.connect(_on_locale_changed)
	_refresh_footer_hint()
	_sync_general_widgets()
	_refresh_rebind_labels()
	_set_state(MenuState.NONE)


## Shows the title over the loaded map. Opening immediately avoids an older delayed request
## overriding a newer menu state after a map load.
func show_title_screen() -> void:
	_title_backdrop.visible = true
	_set_state(MenuState.TITLE)


func show_results(results: Dictionary) -> void:
	_last_results = results.duplicate(true)
	_countdown_label.visible = false
	_results_text.text = _format_results(results)
	_set_state(MenuState.RESULTS)


func show_countdown(active: bool) -> void:
	_countdown_label.visible = active
	if active:
		_countdown_label.text = tr("MENU_COUNTDOWN")


func _format_results(results: Dictionary) -> String:
	if results.is_empty():
		return tr("MENU_RESULTS")
	var lines: PackedStringArray = [tr("MENU_RESULTS")]
	for key in results.keys():
		var value: Variant = results[key]
		lines.append("%s  %s" % [String(key), str(value)])
	return "\n".join(lines)


## Replaces the map cards. current_map_id marks the card of the map that is loaded right now.
func set_maps(maps: Array[MapDefinition], current_map_id: StringName) -> void:
	_maps = maps
	_current_map_id = current_map_id
	for card in _map_cards:
		card.free()
	_map_cards.clear()
	for map_def in _maps:
		var card: Button = _make_map_card(map_def)
		_map_card_row.add_child(card)
		_map_cards.append(card)


func _process(delta: float) -> void:
	if _rebind_status_timer > 0.0:
		_rebind_status_timer = maxf(0.0, _rebind_status_timer - delta)
		if _rebind_status_timer <= 0.0 and _rebind_status_label != null:
			_rebind_status_label.visible = false


func is_menu_open() -> bool:
	return state != MenuState.NONE


# ---------------------------------------------------------------------------
# Fonts & styles
# ---------------------------------------------------------------------------

func _load_fonts() -> void:
	var cjk_regular: SystemFont = SystemFont.new()
	cjk_regular.font_names = CJK_FONT_NAMES
	cjk_regular.font_weight = 400
	_body_font = cjk_regular

	var cjk_bold: SystemFont = SystemFont.new()
	cjk_bold.font_names = CJK_FONT_NAMES
	cjk_bold.font_weight = 700

	var barlow: Font = load(FONT_HEADING_PATH) as Font
	var heading: FontVariation = FontVariation.new()
	heading.base_font = barlow
	heading.fallbacks = [cjk_bold]
	_heading_font = heading

	var logo: FontVariation = FontVariation.new()
	logo.base_font = barlow
	logo.fallbacks = [cjk_bold]
	logo.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.22, 1.0), Vector2.ZERO)
	logo.spacing_glyph = 2
	_logo_font = logo


func _make_box(bg: Color, radius: int = 4, border: Color = Color.TRANSPARENT, border_width: int = 0) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


func _make_label(text: String, size: int, color: Color, font: Font = null) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", color)
	if font != null:
		lbl.add_theme_font_override("font", font)
	return lbl


## Large left-aligned menu entry used on the title and pause screens.
func _make_menu_button(text: String, font_size: int = 32) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	btn.custom_minimum_size = Vector2(460, 64)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn.add_theme_font_override("font", _heading_font)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", COLOR_ICE)
	for color_name in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		btn.add_theme_color_override(color_name, COLOR_INK)

	var normal: StyleBoxFlat = _make_box(Color(1.0, 1.0, 1.0, 0.05), 2)
	normal.border_color = Color(1.0, 1.0, 1.0, 0.30)
	normal.border_width_left = 4
	normal.skew = Vector2(0.18, 0.0)
	normal.content_margin_left = 34
	var active: StyleBoxFlat = normal.duplicate()
	active.bg_color = COLOR_ACCENT
	active.border_color = COLOR_ICE
	active.border_width_left = 10
	active.shadow_color = Color(1.0, 0.45, 0.1, 0.35)
	active.shadow_size = 16
	btn.add_theme_stylebox_override("normal", normal)
	for style_name in ["hover", "pressed", "hover_pressed", "focus"]:
		btn.add_theme_stylebox_override(style_name, active)
	btn.mouse_entered.connect(btn.grab_focus)
	return btn


## Compact button used inside settings and rebinding rows.
func _style_btn(btn: Button, font_sz: int = 16) -> void:
	btn.add_theme_font_size_override("font_size", font_sz)
	btn.add_theme_color_override("font_color", COLOR_ICE)
	btn.add_theme_color_override("font_focus_color", COLOR_INK)
	btn.add_theme_color_override("font_hover_color", COLOR_ICE)
	var normal: StyleBoxFlat = _make_box(Color(1.0, 1.0, 1.0, 0.06), 4, Color(1.0, 1.0, 1.0, 0.14), 1)
	normal.content_margin_top = 7
	normal.content_margin_bottom = 7
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(1.0, 1.0, 1.0, 0.14)
	hover.border_color = COLOR_CYAN
	var focus: StyleBoxFlat = normal.duplicate()
	focus.bg_color = COLOR_ACCENT
	focus.border_color = COLOR_ICE
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", focus)


func _style_check(cb: CheckBox) -> void:
	cb.add_theme_font_size_override("font_size", 19)
	cb.add_theme_color_override("font_color", COLOR_ICE)
	cb.add_theme_color_override("font_focus_color", COLOR_ACCENT)
	cb.add_theme_color_override("font_hover_color", COLOR_ICE)
	var focus: StyleBoxFlat = _make_box(Color(1.0, 0.48, 0.1, 0.14), 4, COLOR_ACCENT, 1)
	focus.content_margin_top = 4
	focus.content_margin_bottom = 4
	focus.content_margin_left = 8
	cb.add_theme_stylebox_override("focus", focus)


func _style_slider(slider: HSlider) -> void:
	var track: StyleBoxFlat = StyleBoxFlat.new()
	track.bg_color = Color(1.0, 1.0, 1.0, 0.16)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill: StyleBoxFlat = track.duplicate()
	fill.bg_color = COLOR_CYAN
	var fill_focus: StyleBoxFlat = track.duplicate()
	fill_focus.bg_color = COLOR_ACCENT
	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill_focus)
	slider.focus_entered.connect(func() -> void: slider.add_theme_stylebox_override("grabber_area", fill_focus))
	slider.focus_exited.connect(func() -> void: slider.add_theme_stylebox_override("grabber_area", fill))


# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var root: Control = Control.new()
	_ui_root = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var theme: Theme = Theme.new()
	theme.default_font = _body_font
	theme.default_font_size = 18
	root.theme = theme
	add_child(root)

	# Title backdrop: dark on the left behind the logo, opening up to the live map on the right.
	var gradient: Gradient = Gradient.new()
	gradient.set_color(0, Color(0.03, 0.05, 0.09, 0.94))
	gradient.set_color(1, Color(0.03, 0.05, 0.09, 0.0))
	gradient.add_point(0.45, Color(0.03, 0.05, 0.09, 0.66))
	var gradient_tex: GradientTexture2D = GradientTexture2D.new()
	gradient_tex.gradient = gradient
	gradient_tex.width = 512
	gradient_tex.height = 8
	_title_backdrop = TextureRect.new()
	_title_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_title_backdrop.texture = gradient_tex
	_title_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_title_backdrop.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(_title_backdrop)

	_dim_backdrop = ColorRect.new()
	_dim_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim_backdrop.color = Color(0.03, 0.05, 0.09, 0.80)
	root.add_child(_dim_backdrop)

	_build_title_panel(root)
	_build_map_panel(root)
	_build_pause_panel(root)
	_build_settings_panel(root)
	_build_results_panel(root)
	_build_rebind_overlay(root)
	_countdown_label = _make_label(tr("MENU_COUNTDOWN"), 56, COLOR_ICE, _heading_font)
	_countdown_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_countdown_label.offset_left = -320
	_countdown_label.offset_right = 320
	_countdown_label.offset_top = 84
	_countdown_label.offset_bottom = 160
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.visible = false
	root.add_child(_countdown_label)

	# Bottom-right navigation prompt (auto-switches Keyboard <-> Gamepad)
	_footer_panel = PanelContainer.new()
	_footer_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_footer_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_footer_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_footer_panel.offset_left = -40
	_footer_panel.offset_top = -32
	_footer_panel.offset_right = -40
	_footer_panel.offset_bottom = -32
	_footer_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var footer_style: StyleBoxFlat = _make_box(Color(0.03, 0.05, 0.09, 0.72), 4)
	footer_style.content_margin_top = 8
	footer_style.content_margin_bottom = 8
	_footer_panel.add_theme_stylebox_override("panel", footer_style)
	root.add_child(_footer_panel)

	_footer_hint = _make_label("", 15, COLOR_MUTED)
	_footer_panel.add_child(_footer_hint)


func _build_left_column(root: Control) -> VBoxContainer:
	var column: VBoxContainer = VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	column.offset_left = 140
	column.offset_right = 900
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 14)
	root.add_child(column)
	return column


func _add_spacer(parent: Control, height: float) -> void:
	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(spacer)


func _add_accent_bar(parent: Control) -> void:
	var bar_row: HBoxContainer = HBoxContainer.new()
	bar_row.add_theme_constant_override("separation", 8)
	bar_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar_row)
	var long_bar: ColorRect = ColorRect.new()
	long_bar.custom_minimum_size = Vector2(150, 6)
	long_bar.color = COLOR_ACCENT
	bar_row.add_child(long_bar)
	var short_bar: ColorRect = ColorRect.new()
	short_bar.custom_minimum_size = Vector2(36, 6)
	short_bar.color = COLOR_CYAN
	bar_row.add_child(short_bar)


func _add_logo_line(parent: Control, text: String, color: Color, font_size: int) -> void:
	var line: Label = _make_label(text, font_size, color, _logo_font)
	line.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))
	line.add_theme_constant_override("shadow_offset_x", 4)
	line.add_theme_constant_override("shadow_offset_y", 6)
	parent.add_child(line)


func _build_title_panel(root: Control) -> void:
	var column: VBoxContainer = _build_left_column(root)
	_title_panel = column

	# Tight stack: Barlow's line box is much taller than its capitals.
	var logo_stack: VBoxContainer = VBoxContainer.new()
	logo_stack.add_theme_constant_override("separation", -46)
	logo_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(logo_stack)
	_add_logo_line(logo_stack, "DRIFTING", COLOR_ICE, 180)
	_add_logo_line(logo_stack, "IS ALL", COLOR_ACCENT, 180)

	_add_accent_bar(column)
	column.add_child(_make_label(tr("GAME_TAGLINE"), 26, COLOR_MUTED))
	_add_spacer(column, 40)

	var start_btn: Button = _make_menu_button(tr("MENU_START"))
	start_btn.pressed.connect(_open_map_select.bind(MenuState.TITLE))
	column.add_child(start_btn)
	_title_first_btn = start_btn

	var settings_btn: Button = _make_menu_button(tr("MENU_SETTINGS"))
	settings_btn.pressed.connect(_open_settings.bind(MenuState.TITLE))
	column.add_child(settings_btn)

	var quit_btn: Button = _make_menu_button(tr("MENU_QUIT"))
	quit_btn.pressed.connect(_on_quit_pressed)
	column.add_child(quit_btn)


func _build_map_panel(root: Control) -> void:
	var page: VBoxContainer = VBoxContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.offset_left = 120
	page.offset_right = -120
	page.offset_top = 80
	page.offset_bottom = -110
	page.add_theme_constant_override("separation", 30)
	root.add_child(page)
	_map_panel = page

	var header_row: HBoxContainer = HBoxContainer.new()
	page.add_child(header_row)
	var header_text: VBoxContainer = VBoxContainer.new()
	header_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_text.add_theme_constant_override("separation", 8)
	header_row.add_child(header_text)
	header_text.add_child(_make_label(tr("MAP_SELECT_TITLE"), 64, COLOR_ICE, _heading_font))
	_add_accent_bar(header_text)

	var back_btn: Button = Button.new()
	back_btn.text = tr("MENU_BACK")
	back_btn.custom_minimum_size = Vector2(160, 52)
	back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_btn(back_btn, 20)
	back_btn.mouse_entered.connect(back_btn.grab_focus)
	back_btn.pressed.connect(_close_map_select)
	header_row.add_child(back_btn)

	var card_row: HBoxContainer = HBoxContainer.new()
	card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	card_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_row.add_theme_constant_override("separation", 48)
	page.add_child(card_row)
	_map_card_row = card_row


func _make_map_card(map_def: MapDefinition) -> Button:
	var card: Button = Button.new()
	card.custom_minimum_size = Vector2(700, 610)
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	card.set_meta("map_id", map_def.map_id)
	var normal: StyleBoxFlat = _make_box(COLOR_PANEL, 8, Color(1.0, 1.0, 1.0, 0.12), 2)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.border_color = COLOR_CYAN
	var focus: StyleBoxFlat = normal.duplicate()
	focus.border_color = COLOR_ACCENT
	focus.set_border_width_all(4)
	focus.shadow_color = Color(1.0, 0.45, 0.1, 0.30)
	focus.shadow_size = 22
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", focus)
	card.add_theme_stylebox_override("focus", focus)
	card.mouse_entered.connect(card.grab_focus)
	card.pressed.connect(_on_map_card_pressed.bind(map_def.map_id))

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(side, 14)
	card.add_child(margin)

	var content: VBoxContainer = VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_theme_constant_override("separation", 12)
	margin.add_child(content)

	var preview_frame: Control = Control.new()
	preview_frame.custom_minimum_size = Vector2(672, 378)
	preview_frame.clip_contents = true
	preview_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(preview_frame)

	var fallback: ColorRect = ColorRect.new()
	fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	fallback.color = map_def.tint
	fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_frame.add_child(fallback)

	if map_def.preview != null:
		var preview: TextureRect = TextureRect.new()
		preview.set_anchors_preset(Control.PRESET_FULL_RECT)
		preview.texture = map_def.preview
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
		preview_frame.add_child(preview)

	if map_def.map_id == _current_map_id:
		var tag: PanelContainer = PanelContainer.new()
		tag.position = Vector2(14, 14)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var tag_style: StyleBoxFlat = _make_box(COLOR_CYAN, 3)
		tag_style.content_margin_left = 12
		tag_style.content_margin_right = 12
		tag_style.content_margin_top = 4
		tag_style.content_margin_bottom = 4
		tag.add_theme_stylebox_override("panel", tag_style)
		tag.add_child(_make_label(tr("MAP_CURRENT"), 16, COLOR_INK))
		preview_frame.add_child(tag)

	var text_box: MarginContainer = MarginContainer.new()
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_theme_constant_override("margin_left", 12)
	text_box.add_theme_constant_override("margin_right", 12)
	content.add_child(text_box)
	var text_column: VBoxContainer = VBoxContainer.new()
	text_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_column.add_theme_constant_override("separation", 8)
	text_box.add_child(text_column)

	var title_row: HBoxContainer = HBoxContainer.new()
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_theme_constant_override("separation", 16)
	text_column.add_child(title_row)
	title_row.add_child(_make_label(map_def.get_localized_title(), 40, COLOR_ICE, _heading_font))
	var subtitle: Label = _make_label(map_def.get_localized_subtitle(), 26, COLOR_CYAN, _heading_font)
	subtitle.size_flags_vertical = Control.SIZE_SHRINK_END
	title_row.add_child(subtitle)

	var description: Label = _make_label(map_def.get_localized_description(), 18, Color("#C7D4E0"))
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(640, 0)
	text_column.add_child(description)

	text_column.add_child(_make_label(map_def.get_localized_facts(), 16, COLOR_MUTED))
	return card


func _build_pause_panel(root: Control) -> void:
	var column: VBoxContainer = _build_left_column(root)
	_pause_panel = column

	_add_logo_line(column, tr("MENU_PAUSED"), COLOR_ICE, 120)
	_add_accent_bar(column)
	column.add_child(_make_label(tr("MENU_PAUSED"), 24, COLOR_MUTED))
	_add_spacer(column, 26)

	var resume_btn: Button = _make_menu_button(tr("MENU_RESUME"))
	resume_btn.pressed.connect(_on_resume_pressed)
	column.add_child(resume_btn)
	_pause_first_btn = resume_btn

	var reset_btn: Button = _make_menu_button(tr("MENU_RESET_CAR"), 28)
	reset_btn.pressed.connect(_on_reset_car_pressed)
	column.add_child(reset_btn)

	var map_btn: Button = _make_menu_button(tr("MAP_SELECT_TITLE"), 28)
	map_btn.pressed.connect(_open_map_select.bind(MenuState.PAUSE))
	column.add_child(map_btn)

	var settings_btn: Button = _make_menu_button(tr("MENU_SETTINGS"), 28)
	settings_btn.pressed.connect(_open_settings.bind(MenuState.PAUSE))
	column.add_child(settings_btn)

	var title_btn: Button = _make_menu_button(tr("MENU_RETURN_TITLE"), 28)
	title_btn.pressed.connect(_set_state.bind(MenuState.TITLE))
	column.add_child(title_btn)

	var quit_btn: Button = _make_menu_button(tr("MENU_QUIT"), 28)
	quit_btn.pressed.connect(_on_quit_pressed)
	column.add_child(quit_btn)


func _build_results_panel(root: Control) -> void:
	var column: VBoxContainer = _build_left_column(root)
	_results_panel = column
	_add_logo_line(column, tr("RESULTS_HEADING"), COLOR_ICE, 112)
	_add_accent_bar(column)
	_results_text = _make_label(tr("MENU_RESULTS"), 26, COLOR_MUTED)
	column.add_child(_results_text)
	_add_spacer(column, 26)

	var restart_btn: Button = _make_menu_button(tr("MENU_RESTART"))
	restart_btn.pressed.connect(_on_restart_pressed)
	column.add_child(restart_btn)
	_results_first_btn = restart_btn

	var title_btn: Button = _make_menu_button(tr("MENU_RETURN_TITLE"), 28)
	title_btn.pressed.connect(_on_results_return_to_title_pressed)
	column.add_child(title_btn)


func _make_setting_row(parent: Control, caption: String, value_label: Label) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	parent.add_child(row)
	var caption_label: Label = _make_label(caption, 19, COLOR_ICE)
	caption_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption_label)
	value_label.add_theme_font_size_override("font_size", 19)
	value_label.add_theme_color_override("font_color", COLOR_ACCENT)
	row.add_child(value_label)


func _add_section_label(parent: Control, text: String) -> void:
	var label: Label = _make_label(text, 16, COLOR_CYAN)
	parent.add_child(label)


## Setting row whose value button steps to the next option on every press, so mouse, keyboard and
## gamepad all change it the same way.
func _make_cycle_row(parent: Control, caption: String, on_pressed: Callable) -> Button:
	var row: HBoxContainer = HBoxContainer.new()
	parent.add_child(row)
	var caption_label: Label = _make_label(caption, 19, COLOR_ICE)
	caption_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption_label)
	var button: Button = Button.new()
	button.custom_minimum_size = Vector2(240, 40)
	_style_btn(button, 17)
	button.pressed.connect(on_pressed)
	row.add_child(button)
	return button


## Volume slider shown as 0–100 %. `apply_volume` receives the linear value 0..1.
func _add_volume_slider(parent: Control, caption: String, value_label: Label, apply_volume: Callable) -> HSlider:
	_make_setting_row(parent, caption, value_label)
	var slider: HSlider = HSlider.new()
	slider.scrollable = false
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 5.0
	_style_slider(slider)
	slider.value_changed.connect(func(v: float) -> void:
		apply_volume.call(v / 100.0)
		value_label.text = "%d%%" % roundi(v)
	)
	parent.add_child(slider)
	return slider


func _build_settings_panel(root: Control) -> void:
	var panel: PanelContainer = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -500
	panel.offset_right = 500
	panel.offset_top = -400
	panel.offset_bottom = 380
	var panel_style: StyleBoxFlat = _make_box(COLOR_PANEL, 8, Color(1.0, 1.0, 1.0, 0.10), 1)
	panel_style.border_width_top = 4
	panel_style.border_color = COLOR_ACCENT
	panel_style.content_margin_left = 40
	panel_style.content_margin_right = 40
	panel_style.content_margin_top = 30
	panel_style.content_margin_bottom = 30
	panel.add_theme_stylebox_override("panel", panel_style)
	root.add_child(panel)
	_settings_panel = panel

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)

	vb.add_child(_make_label(tr("MENU_SETTINGS"), 52, COLOR_ICE, _heading_font))

	var tab_row: HBoxContainer = HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	vb.add_child(tab_row)

	_settings_tab_gen_btn = Button.new()
	_settings_tab_gen_btn.text = tr("SETTINGS_GENERAL_DISPLAY")
	_settings_tab_gen_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_tab_gen_btn.custom_minimum_size = Vector2(0, 46)
	_style_btn(_settings_tab_gen_btn, 19)
	_settings_tab_gen_btn.pressed.connect(_switch_settings_tab.bind(0))
	tab_row.add_child(_settings_tab_gen_btn)

	_settings_tab_bind_btn = Button.new()
	_settings_tab_bind_btn.text = tr("SETTINGS_CONTROLS")
	_settings_tab_bind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_tab_bind_btn.custom_minimum_size = Vector2(0, 46)
	_style_btn(_settings_tab_bind_btn, 19)
	_settings_tab_bind_btn.pressed.connect(_switch_settings_tab.bind(1))
	tab_row.add_child(_settings_tab_bind_btn)

	_settings_scroll = ScrollContainer.new()
	_settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_settings_scroll.follow_focus = true
	vb.add_child(_settings_scroll)

	var body: VBoxContainer = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_scroll.add_child(body)

	# --- Tab 0: General & Display ---
	_settings_gen_page = VBoxContainer.new()
	_settings_gen_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_settings_gen_page.add_theme_constant_override("separation", 14)
	body.add_child(_settings_gen_page)

	_btn_locale = _make_cycle_row(_settings_gen_page, tr("SETTINGS_LANGUAGE"), _cycle_locale)
	_settings_first_gen = _btn_locale
	_add_section_label(_settings_gen_page, tr("SETTINGS_DISPLAY"))
	_cb_fullscreen = CheckBox.new()
	_cb_fullscreen.text = tr("SETTINGS_FULLSCREEN")
	_style_check(_cb_fullscreen)
	_cb_fullscreen.toggled.connect(func(on: bool) -> void:
		if InputHub.instance != null: InputHub.instance.set_fullscreen(on)
	)
	_settings_gen_page.add_child(_cb_fullscreen)

	_cb_vsync = CheckBox.new()
	_cb_vsync.text = tr("SETTINGS_VSYNC")
	_style_check(_cb_vsync)
	_cb_vsync.toggled.connect(func(on: bool) -> void:
		if InputHub.instance != null: InputHub.instance.set_vsync(on)
	)
	_settings_gen_page.add_child(_cb_vsync)

	_btn_resolution = _make_cycle_row(_settings_gen_page, tr("SETTINGS_WINDOW_RESOLUTION"), _cycle_resolution)
	_btn_fps_cap = _make_cycle_row(_settings_gen_page, tr("SETTINGS_FPS_CAP"), _cycle_fps_cap)

	_add_section_label(_settings_gen_page, tr("SETTINGS_QUALITY"))
	_btn_quality = _make_cycle_row(_settings_gen_page, tr("SETTINGS_QUALITY_PRESET"), _cycle_quality)

	_add_section_label(_settings_gen_page, tr("SETTINGS_AUDIO"))
	_lbl_master_volume = Label.new()
	_sl_master_volume = _add_volume_slider(_settings_gen_page, tr("SETTINGS_MASTER_VOLUME"), _lbl_master_volume, func(v: float) -> void:
		if InputHub.instance != null: InputHub.instance.set_master_volume(v)
	)
	_lbl_sfx_volume = Label.new()
	_sl_sfx_volume = _add_volume_slider(_settings_gen_page, tr("SETTINGS_SFX_VOLUME"), _lbl_sfx_volume, func(v: float) -> void:
		if InputHub.instance != null: InputHub.instance.set_sfx_volume(v)
	)
	_lbl_music_volume = Label.new()
	_sl_music_volume = _add_volume_slider(_settings_gen_page, tr("SETTINGS_MUSIC_VOLUME"), _lbl_music_volume, func(v: float) -> void:
		if InputHub.instance != null: InputHub.instance.set_music_volume(v)
	)

	_add_section_label(_settings_gen_page, tr("SETTINGS_INPUT"))
	_cb_invert_y = CheckBox.new()
	_cb_invert_y.text = tr("SETTINGS_INVERT_Y")
	_style_check(_cb_invert_y)
	_cb_invert_y.toggled.connect(func(on: bool) -> void:
		if InputHub.instance != null: InputHub.instance.set_invert_aim_y(on)
	)
	_settings_gen_page.add_child(_cb_invert_y)

	_lbl_pad_sens = Label.new()
	_make_setting_row(_settings_gen_page, tr("SETTINGS_PAD_SENSITIVITY"), _lbl_pad_sens)
	_sl_pad_sens = HSlider.new()
	_sl_pad_sens.scrollable = false
	_sl_pad_sens.min_value = 0.2
	_sl_pad_sens.max_value = 3.0
	_sl_pad_sens.step = 0.05
	_style_slider(_sl_pad_sens)
	_sl_pad_sens.value_changed.connect(func(v: float) -> void:
		if InputHub.instance != null: InputHub.instance.set_gamepad_aim_sensitivity(v)
		_lbl_pad_sens.text = "%.2f×" % v
	)
	_settings_gen_page.add_child(_sl_pad_sens)

	_lbl_deadzone = Label.new()
	_make_setting_row(_settings_gen_page, tr("SETTINGS_STICK_DEADZONE"), _lbl_deadzone)
	_sl_deadzone = HSlider.new()
	_sl_deadzone.scrollable = false
	_sl_deadzone.min_value = 0.05
	_sl_deadzone.max_value = 0.40
	_sl_deadzone.step = 0.01
	_style_slider(_sl_deadzone)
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

	_rebind_status_label = _make_label("", 15, COLOR_ACCENT)
	_rebind_status_label.visible = false
	_settings_bind_page.add_child(_rebind_status_label)

	var col_hdr: HBoxContainer = HBoxContainer.new()
	col_hdr.add_theme_constant_override("separation", 8)
	_settings_bind_page.add_child(col_hdr)
	var h1: Label = _make_label(tr("SETTINGS_ACTION"), 16, COLOR_CYAN)
	h1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_hdr.add_child(h1)
	var h2: Label = _make_label(tr("SETTINGS_KEYBOARD"), 16, COLOR_CYAN)
	h2.custom_minimum_size = Vector2(190, 0)
	h2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col_hdr.add_child(h2)
	var h3: Label = _make_label(tr("SETTINGS_GAMEPAD"), 16, COLOR_CYAN)
	h3.custom_minimum_size = Vector2(190, 0)
	h3.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col_hdr.add_child(h3)

	for meta in InputHub.ACTION_META:
		var act: String = String(meta["action"])
		# The tweak panel and telemetry are removed from release builds, so their bindings are hidden too.
		if act in DEV_TOOL_ACTIONS and not GameManager.is_dev_tools_enabled():
			continue
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_settings_bind_page.add_child(row)

		var lbl: Label = _make_label(tr(String(meta["label"])), 17, COLOR_ICE)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)

		var kb_btn: Button = Button.new()
		kb_btn.custom_minimum_size = Vector2(190, 38)
		_style_btn(kb_btn, 15)
		kb_btn.pressed.connect(_start_rebind.bind(act, false, kb_btn))
		row.add_child(kb_btn)
		_rebind_buttons[act + "::kb"] = kb_btn
		if _settings_first_bind == null:
			_settings_first_bind = kb_btn

		var pad_btn: Button = Button.new()
		pad_btn.custom_minimum_size = Vector2(190, 38)
		_style_btn(pad_btn, 15)
		pad_btn.pressed.connect(_start_rebind.bind(act, true, pad_btn))
		row.add_child(pad_btn)
		_rebind_buttons[act + "::pad"] = pad_btn

	var bot_row: HBoxContainer = HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 12)
	vb.add_child(bot_row)

	var reset_bind_btn: Button = Button.new()
	reset_bind_btn.text = tr("SETTINGS_RESTORE_BINDINGS")
	reset_bind_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_bind_btn.custom_minimum_size = Vector2(0, 48)
	_style_btn(reset_bind_btn, 18)
	reset_bind_btn.pressed.connect(func() -> void:
		if InputHub.instance != null: InputHub.instance.reset_all_bindings()
	)
	bot_row.add_child(reset_bind_btn)

	var back_btn: Button = Button.new()
	back_btn.text = tr("MENU_BACK")
	back_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back_btn.custom_minimum_size = Vector2(0, 48)
	_style_btn(back_btn, 18)
	back_btn.pressed.connect(_close_settings)
	bot_row.add_child(back_btn)


func _build_rebind_overlay(root: Control) -> void:
	_rebind_overlay = PanelContainer.new()
	_rebind_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_rebind_overlay.offset_left = -300
	_rebind_overlay.offset_right = 300
	_rebind_overlay.offset_top = -90
	_rebind_overlay.offset_bottom = 90
	var sb: StyleBoxFlat = _make_box(Color(0.04, 0.06, 0.10, 0.98), 8, COLOR_ACCENT, 2)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.6)
	sb.shadow_size = 30
	_rebind_overlay.add_theme_stylebox_override("panel", sb)
	_rebind_overlay.visible = false
	root.add_child(_rebind_overlay)

	_rebind_prompt_label = _make_label("", 19, COLOR_ACCENT)
	_rebind_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rebind_prompt_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rebind_prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rebind_overlay.add_child(_rebind_prompt_label)


# ---------------------------------------------------------------------------
# Input & state
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	# 1. Active key/gamepad rebinding capture
	if not _listening_action.is_empty():
		if event is InputEventMouseMotion:
			return
		if event is InputEventKey:
			var ke: InputEventKey = event as InputEventKey
			if not ke.pressed or ke.echo:
				return
			if _listening_for_gamepad and ke.keycode == KEY_ESCAPE:
				_cancel_rebind()
				get_viewport().set_input_as_handled()
				return
			if not _listening_for_gamepad:
				_attempt_rebind(event, false)
				get_viewport().set_input_as_handled()
				return
		elif event is InputEventMouseButton:
			var mb: InputEventMouseButton = event as InputEventMouseButton
			if not mb.pressed:
				return
			if not _listening_for_gamepad:
				_attempt_rebind(event, false)
			get_viewport().set_input_as_handled()
			return
		elif event is InputEventJoypadButton:
			var jb: InputEventJoypadButton = event as InputEventJoypadButton
			if not jb.pressed:
				return
			if _listening_for_gamepad:
				_attempt_rebind(event, true)
			elif jb.button_index == JOY_BUTTON_B:
				_cancel_rebind()
			get_viewport().set_input_as_handled()
			return
		elif event is InputEventJoypadMotion:
			var jm: InputEventJoypadMotion = event as InputEventJoypadMotion
			if _listening_for_gamepad and absf(jm.axis_value) >= 0.65:
				_attempt_rebind(event, true)
				get_viewport().set_input_as_handled()
			return
		return

	# 2. Pause toggle (Esc / Start) and Back (ui_cancel = B / Esc)
	var pause_pressed: bool = event.is_action_pressed("pause_game")
	var back_pressed: bool = state != MenuState.NONE and event.is_action_pressed("ui_cancel")
	if pause_pressed or back_pressed:
		var handled: bool = true
		match state:
			MenuState.NONE:
				_set_state(MenuState.PAUSE)
			MenuState.PAUSE:
				_set_state(MenuState.NONE)
			MenuState.RESULTS:
				_set_state(MenuState.TITLE)
			MenuState.SETTINGS:
				_close_settings()
			MenuState.MAP_SELECT:
				_close_map_select()
			MenuState.TITLE:
				handled = false
		if handled:
			get_viewport().set_input_as_handled()
		return

	# 3. Gamepad LB/RB tab switching in Settings
	if state == MenuState.SETTINGS and event is InputEventJoypadButton:
		var tab_button: InputEventJoypadButton = event as InputEventJoypadButton
		if tab_button.pressed:
			if tab_button.button_index == JOY_BUTTON_LEFT_SHOULDER:
				_switch_settings_tab(0)
				get_viewport().set_input_as_handled()
			elif tab_button.button_index == JOY_BUTTON_RIGHT_SHOULDER:
				_switch_settings_tab(1)
				get_viewport().set_input_as_handled()


func _set_state(new_state: MenuState) -> void:
	state = new_state
	var open: bool = (state != MenuState.NONE)
	_title_backdrop.visible = (state == MenuState.TITLE)
	_dim_backdrop.visible = open and state != MenuState.TITLE
	_footer_panel.visible = open
	_title_panel.visible = (state == MenuState.TITLE)
	_map_panel.visible = (state == MenuState.MAP_SELECT)
	_pause_panel.visible = (state == MenuState.PAUSE)
	_settings_panel.visible = (state == MenuState.SETTINGS)
	_results_panel.visible = (state == MenuState.RESULTS)
	_rebind_overlay.visible = false

	if open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		match state:
			MenuState.TITLE:
				_fade_in(_title_panel)
				_title_first_btn.grab_focus()
			MenuState.MAP_SELECT:
				_fade_in(_map_panel)
				_focus_current_map_card()
			MenuState.PAUSE:
				_fade_in(_pause_panel)
				_pause_first_btn.grab_focus()
			MenuState.RESULTS:
				_fade_in(_results_panel)
				_results_first_btn.grab_focus()
			MenuState.SETTINGS:
				_fade_in(_settings_panel)
				_sync_general_widgets()
				_refresh_rebind_labels()
				_switch_settings_tab(_settings_tab)
	else:
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.gui_release_focus()
	menu_state_changed.emit(state)


func _fade_in(panel: Control) -> void:
	panel.modulate.a = 0.0
	var tween: Tween = create_tween()
	tween.tween_property(panel, "modulate:a", 1.0, 0.18)


func _focus_current_map_card() -> void:
	for card in _map_cards:
		if StringName(card.get_meta("map_id")) == _current_map_id:
			card.grab_focus()
			return
	if not _map_cards.is_empty():
		_map_cards[0].grab_focus()


func _open_map_select(from_state: MenuState) -> void:
	_map_return_state = from_state
	_set_state(MenuState.MAP_SELECT)


func _close_map_select() -> void:
	_set_state(_map_return_state)


func _open_settings(from_state: MenuState) -> void:
	_return_state = from_state
	_set_state(MenuState.SETTINGS)


func _close_settings() -> void:
	_set_state(_return_state)


func _switch_settings_tab(idx: int) -> void:
	_settings_tab = idx
	_settings_gen_page.visible = (idx == 0)
	_settings_bind_page.visible = (idx == 1)
	_settings_tab_gen_btn.add_theme_color_override("font_color", COLOR_ACCENT if idx == 0 else COLOR_MUTED)
	_settings_tab_bind_btn.add_theme_color_override("font_color", COLOR_ACCENT if idx == 1 else COLOR_MUTED)
	if state == MenuState.SETTINGS:
		if idx == 0 and _settings_first_gen != null:
			_settings_first_gen.grab_focus()
		elif idx == 1 and _settings_first_bind != null:
			_settings_first_bind.grab_focus()
	# follow_focus scrolls in a deferred call, so reset afterwards to keep the first section header visible.
	_settings_scroll.set_deferred("scroll_vertical", 0)


func _start_rebind(action: String, for_gamepad: bool, btn: Button) -> void:
	_listening_action = action
	_listening_for_gamepad = for_gamepad
	_listening_return_btn = btn
	if InputHub.instance != null:
		InputHub.instance.is_listening_rebind = true
	var dev_str: String = tr("REBIND_PROMPT_GAMEPAD") if for_gamepad else tr("REBIND_PROMPT_KEYBOARD")
	_rebind_prompt_label.add_theme_color_override("font_color", COLOR_ACCENT)
	_rebind_prompt_label.text = tr("REBIND_PROMPT") % [
		_action_display_name(action),
		dev_str,
		tr("REBIND_CANCEL_GAMEPAD") if for_gamepad else tr("REBIND_CANCEL_KEYBOARD"),
	]
	_rebind_overlay.visible = true


func _attempt_rebind(event: InputEvent, for_gamepad: bool) -> void:
	if InputHub.instance == null:
		return
	if InputHub.instance.rebind_action_from_event(_listening_action, event, for_gamepad):
		_finish_rebind(InputHub.instance.last_rebind_message)
		return
	_rebind_prompt_label.add_theme_color_override("font_color", Color("#FF8A8A"))
	_rebind_prompt_label.text = tr("REBIND_PROMPT_ERROR") % InputHub.instance.last_rebind_message


func _finish_rebind(success_message: String = "") -> void:
	_listening_action = ""
	if InputHub.instance != null:
		InputHub.instance.is_listening_rebind = false
	_rebind_overlay.visible = false
	if not success_message.is_empty() and _rebind_status_label != null:
		_rebind_status_label.text = success_message
		_rebind_status_label.visible = true
		_rebind_status_timer = 2.8
	_refresh_rebind_labels()
	if is_instance_valid(_listening_return_btn):
		_listening_return_btn.grab_focus()


func _cancel_rebind() -> void:
	_finish_rebind()


func _action_display_name(action: String) -> String:
	for meta in InputHub.ACTION_META:
		if String(meta["action"]) == action:
			return tr(String(meta["label"]))
	return action


func _sync_general_widgets() -> void:
	var ih: InputHub = InputHub.instance
	if ih == null:
		return
	_btn_locale.text = InputHub.LOCALE_LABELS[InputHub.SUPPORTED_LOCALES.find(ih.locale)]
	_cb_fullscreen.set_pressed_no_signal(ih.fullscreen_enabled)
	_cb_vsync.set_pressed_no_signal(ih.vsync_enabled)
	_btn_resolution.text = "%d × %d" % [ih.window_resolution.x, ih.window_resolution.y]
	_btn_fps_cap.text = tr("SETTINGS_NO_LIMIT") if ih.max_fps == 0 else "%d FPS" % ih.max_fps
	_btn_quality.text = tr(InputHub.QUALITY_LABELS[ih.quality_preset])
	_sync_volume_slider(_sl_master_volume, _lbl_master_volume, ih.master_volume)
	_sync_volume_slider(_sl_sfx_volume, _lbl_sfx_volume, ih.sfx_volume)
	_sync_volume_slider(_sl_music_volume, _lbl_music_volume, ih.music_volume)
	_cb_invert_y.set_pressed_no_signal(ih.invert_aim_y)
	_sl_pad_sens.set_value_no_signal(ih.gamepad_aim_sensitivity)
	_lbl_pad_sens.text = "%.2f×" % ih.gamepad_aim_sensitivity
	_sl_deadzone.set_value_no_signal(ih.stick_deadzone)
	_lbl_deadzone.text = "%.2f" % ih.stick_deadzone


func _sync_volume_slider(slider: HSlider, value_label: Label, linear: float) -> void:
	slider.set_value_no_signal(linear * 100.0)
	value_label.text = "%d%%" % roundi(linear * 100.0)


## The cycle buttons step through InputHub's option lists and wrap around at the end.
func _cycle_resolution() -> void:
	var ih: InputHub = InputHub.instance
	if ih == null:
		return
	var presets: Array[Vector2i] = InputHub.RESOLUTION_PRESETS
	var next_index: int = (presets.find(ih.window_resolution) + 1) % presets.size()
	ih.set_window_resolution(presets[next_index])
	_sync_general_widgets()


func _cycle_fps_cap() -> void:
	var ih: InputHub = InputHub.instance
	if ih == null:
		return
	var options: Array[int] = InputHub.FPS_CAP_OPTIONS
	var next_index: int = (options.find(ih.max_fps) + 1) % options.size()
	ih.set_max_fps(options[next_index])
	_sync_general_widgets()


func _cycle_quality() -> void:
	var ih: InputHub = InputHub.instance
	if ih == null:
		return
	var next_preset: int = (int(ih.quality_preset) + 1) % InputHub.QUALITY_PRESETS.size()
	ih.set_quality_preset(next_preset as InputHub.QualityPreset)
	_sync_general_widgets()


func _cycle_locale() -> void:
	var ih: InputHub = InputHub.instance
	if ih == null:
		return
	var next_index: int = (InputHub.SUPPORTED_LOCALES.find(ih.locale) + 1) % InputHub.SUPPORTED_LOCALES.size()
	ih.set_locale(InputHub.SUPPORTED_LOCALES[next_index])


func _on_locale_changed(_locale: String) -> void:
	if _locale_refresh_queued:
		return
	_locale_refresh_queued = true
	_refresh_localized_ui.call_deferred()


func _refresh_localized_ui() -> void:
	_locale_refresh_queued = false
	var countdown_visible: bool = _countdown_label.visible
	var settings_scroll: int = _settings_scroll.scroll_vertical
	_ui_root.free()
	_map_cards.clear()
	_rebind_buttons.clear()
	_settings_first_bind = null
	_build_ui()
	set_maps(_maps, _current_map_id)
	_refresh_footer_hint()
	_sync_general_widgets()
	_refresh_rebind_labels()
	_results_text.text = _format_results(_last_results)
	_set_state(state)
	_countdown_label.visible = countdown_visible
	if state == MenuState.SETTINGS:
		_settings_scroll.set_deferred("scroll_vertical", settings_scroll)
		if _settings_tab == 0:
			_btn_locale.grab_focus()
	if not _listening_action.is_empty():
		var binding_slot: String = "pad" if _listening_for_gamepad else "kb"
		var binding_button: Button = _rebind_buttons.get(_listening_action + "::" + binding_slot)
		_start_rebind(_listening_action, _listening_for_gamepad, binding_button)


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
		_footer_hint.text = tr("MENU_NAV_GAMEPAD")
	else:
		_footer_hint.text = tr("MENU_NAV_KEYBOARD")


func _on_map_card_pressed(map_id: StringName) -> void:
	map_requested.emit(map_id)
	_set_state(MenuState.NONE)


func _on_resume_pressed() -> void:
	_set_state(MenuState.NONE)


func _on_reset_car_pressed() -> void:
	_set_state(MenuState.NONE)
	reset_car_requested.emit()


func _on_restart_pressed() -> void:
	_set_state(MenuState.NONE)
	restart_requested.emit()


func _on_results_return_to_title_pressed() -> void:
	_set_state(MenuState.TITLE)


func _on_quit_pressed() -> void:
	get_tree().quit()
