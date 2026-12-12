class_name LoadingOverlay
extends CanvasLayer

## Full-screen loading cover shown by GameManager while a map loads in the background.
## Shows the map preview, its name, a progress bar and the current step.

const COLOR_BACKDROP: Color = Color("#0A111C")
const COLOR_ICE: Color = Color("#EEF6FB")
const COLOR_MUTED: Color = Color("#93A7BC")
const COLOR_ACCENT: Color = Color("#FF7A1A")
const FONT_HEADING_PATH: String = "res://assets/fonts/BarlowCondensed-Bold.ttf"
const CJK_FONT_NAMES: PackedStringArray = ["Microsoft YaHei UI", "Microsoft YaHei", "PingFang SC", "Noto Sans CJK SC", "sans-serif"]

var _tint_rect: ColorRect
var _preview_rect: TextureRect
var _map_title_label: Label
var _status_label: Label
var _progress_bar: ProgressBar
var _map_definition: MapDefinition
var _status_text: String = "LOADING_READ_MAP"
var _heading_label: Label


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false
	if InputHub.instance != null:
		InputHub.instance.locale_changed.connect(_on_locale_changed)


func show_for_map(map_def: MapDefinition) -> void:
	_map_definition = map_def
	_tint_rect.color = map_def.tint.darkened(0.55)
	_preview_rect.texture = map_def.preview
	_map_title_label.text = "%s   %s" % [map_def.get_localized_title(), map_def.get_localized_subtitle()]
	set_progress(0.0, "LOADING_READ_MAP")
	visible = true


func set_progress(ratio: float, translation_key: String) -> void:
	_status_text = translation_key
	_progress_bar.value = clampf(ratio, 0.0, 1.0) * 100.0
	_status_label.text = tr(translation_key)


func _on_locale_changed(_locale: String) -> void:
	_heading_label.text = tr("LOADING_HEADING")
	if _map_definition != null:
		_map_title_label.text = "%s   %s" % [_map_definition.get_localized_title(), _map_definition.get_localized_subtitle()]
	set_progress(_progress_bar.value / 100.0, _status_text)


func _build_ui() -> void:
	var cjk_font: SystemFont = SystemFont.new()
	cjk_font.font_names = CJK_FONT_NAMES
	cjk_font.font_weight = 700
	var heading_font: FontVariation = FontVariation.new()
	heading_font.base_font = load(FONT_HEADING_PATH) as Font
	heading_font.fallbacks = [cjk_font]
	heading_font.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.22, 1.0), Vector2.ZERO)

	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Swallow clicks so nothing behind the cover reacts while loading.
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(root)

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = COLOR_BACKDROP
	root.add_child(backdrop)

	_tint_rect = ColorRect.new()
	_tint_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(_tint_rect)

	_preview_rect = TextureRect.new()
	_preview_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_preview_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_preview_rect.modulate = Color(0.55, 0.60, 0.68, 1.0)
	root.add_child(_preview_rect)

	# Bottom shade so the text stays readable on bright previews.
	var shade_gradient: Gradient = Gradient.new()
	shade_gradient.set_color(0, Color(0.04, 0.07, 0.11, 0.0))
	shade_gradient.set_color(1, Color(0.04, 0.07, 0.11, 0.94))
	var shade_texture: GradientTexture2D = GradientTexture2D.new()
	shade_texture.gradient = shade_gradient
	shade_texture.fill_from = Vector2(0.0, 0.0)
	shade_texture.fill_to = Vector2(0.0, 1.0)
	shade_texture.width = 8
	shade_texture.height = 256
	var shade: TextureRect = TextureRect.new()
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.texture = shade_texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	root.add_child(shade)

	var column: VBoxContainer = VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	column.grow_vertical = Control.GROW_DIRECTION_BEGIN
	column.offset_left = 120
	column.offset_right = -120
	column.offset_bottom = -90
	column.add_theme_constant_override("separation", 14)
	root.add_child(column)

	var heading: Label = Label.new()
	_heading_label = heading
	heading.text = tr("LOADING_HEADING")
	heading.add_theme_font_override("font", heading_font)
	heading.add_theme_font_size_override("font_size", 96)
	heading.add_theme_color_override("font_color", COLOR_ICE)
	column.add_child(heading)

	_map_title_label = Label.new()
	_map_title_label.add_theme_font_override("font", heading_font)
	_map_title_label.add_theme_font_size_override("font_size", 40)
	_map_title_label.add_theme_color_override("font_color", COLOR_ACCENT)
	column.add_child(_map_title_label)

	_progress_bar = ProgressBar.new()
	_progress_bar.custom_minimum_size = Vector2(0, 8)
	_progress_bar.show_percentage = false
	var bar_bg: StyleBoxFlat = StyleBoxFlat.new()
	bar_bg.bg_color = Color(1.0, 1.0, 1.0, 0.14)
	var bar_fill: StyleBoxFlat = StyleBoxFlat.new()
	bar_fill.bg_color = COLOR_ACCENT
	_progress_bar.add_theme_stylebox_override("background", bar_bg)
	_progress_bar.add_theme_stylebox_override("fill", bar_fill)
	column.add_child(_progress_bar)

	_status_label = Label.new()
	_status_label.add_theme_font_override("font", cjk_font)
	_status_label.add_theme_font_size_override("font_size", 20)
	_status_label.add_theme_color_override("font_color", COLOR_MUTED)
	column.add_child(_status_label)
