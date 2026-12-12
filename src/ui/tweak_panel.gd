class_name TweakPanel
extends CanvasLayer

## Tab-toggled right-side semi-transparent live-preview tweak drawer.
## 100% decoupled & data-driven:
##   - Unified vehicle handling tab (no preset clutter)
##   - Dynamically generates one tab per mounted VehicleItemBase on target_car!
##   - Non-hijacking Tab toggle in _input() + scrollable=false on all sliders.

var target_car: DriftCar

var _ui_root: Control
var _panel: PanelContainer
var _close_btn: Button
var _status_label: Label
var _restore_btn: Button
var _factory_btn: Button
var _tab_row: HBoxContainer
var _scroll_root: VBoxContainer
var _advanced_box: VBoxContainer
var _advanced_toggle_btn: Button
var _tab_buttons: Dictionary = {} ## tab_id -> Button
var _tab_pages: Dictionary = {} ## tab_id -> VBoxContainer
var _vehicle_sliders: Dictionary = {} ## key -> {slider, val, unit}
var _item_sliders: Dictionary = {} ## "item_id::key" -> {item, key, slider, val, unit}
var _toggles: Dictionary = {} ## key -> CheckBox
var _toast_label: Label
var _toast_timer: float = 0.0
var _active_tab: String = "vehicle"


func _ready() -> void:
	layer = 20
	if InputHub.instance != null:
		InputHub.instance.device_changed.connect(func(_d: int) -> void: _refresh_close_label())
		InputHub.instance.bindings_changed.connect(_refresh_close_label)
	_rebuild()


## Points the panel at another car (GameManager calls this after each map load). The item tabs come
## from the car's mounted items, so the whole panel is rebuilt.
func set_target_car(car: DriftCar) -> void:
	target_car = car
	_rebuild()


func _rebuild() -> void:
	if _ui_root != null:
		_ui_root.free()
	_tab_buttons.clear()
	_tab_pages.clear()
	_vehicle_sliders.clear()
	_item_sliders.clear()
	_toggles.clear()
	_build_ui()
	_panel.visible = false
	_switch_tab("vehicle")
	sync_from_config()


func _input(event: InputEvent) -> void:
	if get_tree().paused:
		return
	var is_tab: bool = event.is_action_pressed("toggle_tweak_panel")
	if is_tab:
		_panel.visible = not _panel.visible
		if _panel.visible:
			_refresh_close_label()
			sync_from_config()
		else:
			var vp: Viewport = get_viewport()
			if vp != null:
				vp.gui_release_focus()
		get_viewport().set_input_as_handled()


func _refresh_close_label() -> void:
	if _close_btn != null:
		_close_btn.text = "%s 关闭" % InputHub.prompt_for("toggle_tweak_panel")


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false


func _build_ui() -> void:
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_ui_root = root

	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -450
	_panel.offset_top = 12
	_panel.offset_right = -12
	_panel.offset_bottom = -12

	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color(0.08, 0.10, 0.14, 0.90)
	bg_style.border_color = Color(0.32, 0.68, 0.96, 0.55)
	bg_style.set_border_width_all(1)
	bg_style.set_corner_radius_all(10)
	bg_style.content_margin_left = 14
	bg_style.content_margin_right = 14
	bg_style.content_margin_top = 12
	bg_style.content_margin_bottom = 12
	_panel.add_theme_stylebox_override("panel", bg_style)
	root.add_child(_panel)

	var main_vbox: VBoxContainer = VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 6)
	_panel.add_child(main_vbox)

	# Header
	var header_row: HBoxContainer = HBoxContainer.new()
	main_vbox.add_child(header_row)

	var title: Label = Label.new()
	title.text = "实时调参面板"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 18)
	title.modulate = Color("#F4F7FA")
	header_row.add_child(title)

	_close_btn = _make_btn("Tab 关闭")
	_close_btn.pressed.connect(_on_close_pressed)
	header_row.add_child(_close_btn)
	_refresh_close_label()

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 11)
	_status_label.modulate = Color("#FFD166")
	main_vbox.add_child(_status_label)

	# Dynamic Category Tabs (Vehicle + 1 tab per mounted VehicleItemBase!)
	_tab_row = HBoxContainer.new()
	_tab_row.add_theme_constant_override("separation", 6)
	main_vbox.add_child(_tab_row)

	# Scroll area
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main_vbox.add_child(scroll)

	_scroll_root = VBoxContainer.new()
	_scroll_root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll_root.add_theme_constant_override("separation", 6)
	scroll.add_child(_scroll_root)

	# --- Tab 1: Unified Vehicle Handling ---
	var vehicle_page: VBoxContainer = _register_tab("vehicle", "车辆手感")
	_add_group_banner(vehicle_page, "常用操控开关")
	for t_item in VehicleDriftConfig.get_toggle_schema():
		var cb: CheckBox = CheckBox.new()
		cb.text = String(t_item["label"])
		cb.focus_mode = Control.FOCUS_NONE
		cb.add_theme_font_size_override("font_size", 12)
		var k: String = String(t_item["key"])
		cb.toggled.connect(_on_toggle_changed.bind(k))
		vehicle_page.add_child(cb)
		_toggles[k] = cb

	_populate_vehicle_tier(vehicle_page, "basic")

	_advanced_toggle_btn = _make_btn("▶ 展开高级物理参数（专家）")
	_advanced_toggle_btn.pressed.connect(_on_toggle_advanced)
	vehicle_page.add_child(_advanced_toggle_btn)

	_advanced_box = VBoxContainer.new()
	_advanced_box.visible = false
	_advanced_box.add_theme_constant_override("separation", 5)
	vehicle_page.add_child(_advanced_box)
	_populate_vehicle_tier(_advanced_box, "advanced")

	# --- Dynamic Item Tabs (auto-discovered from target_car.mounted_items!) ---
	if target_car != null:
		for item in target_car.mounted_items:
			if item is VehicleItemBase:
				_register_item_tab(item as VehicleItemBase)

	# Toast message
	_toast_label = Label.new()
	_toast_label.visible = false
	_toast_label.modulate = Color("#48E59B")
	_toast_label.add_theme_font_size_override("font_size", 12)
	main_vbox.add_child(_toast_label)

	# Bottom 4 action buttons
	var btn_grid: GridContainer = GridContainer.new()
	btn_grid.columns = 2
	btn_grid.add_theme_constant_override("h_separation", 6)
	btn_grid.add_theme_constant_override("v_separation", 6)
	main_vbox.add_child(btn_grid)

	var save_btn: Button = _make_btn("设为我的默认")
	save_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_btn.pressed.connect(_on_save_user_default)
	btn_grid.add_child(save_btn)

	_restore_btn = _make_btn("恢复出厂默认")
	_restore_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_restore_btn.pressed.connect(_on_restore_default)
	btn_grid.add_child(_restore_btn)

	_factory_btn = _make_btn("重置出厂")
	_factory_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_factory_btn.pressed.connect(_on_reset_factory)
	btn_grid.add_child(_factory_btn)

	var copy_btn: Button = _make_btn("复制 JSON")
	copy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy_btn.pressed.connect(_on_copy_json)
	btn_grid.add_child(copy_btn)


func _register_tab(tab_id: String, tab_label: String) -> VBoxContainer:
	var btn: Button = _make_btn(tab_label)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_switch_tab.bind(tab_id))
	_tab_row.add_child(btn)
	_tab_buttons[tab_id] = btn

	var page: VBoxContainer = VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 5)
	page.visible = false
	_scroll_root.add_child(page)
	_tab_pages[tab_id] = page
	return page


func _register_item_tab(item: VehicleItemBase) -> void:
	var schema: Array[Dictionary] = item.get_tweak_schema()
	if schema.is_empty():
		return
	var tab_id: String = "item_" + item.item_id
	var page: VBoxContainer = _register_tab(tab_id, "道具：" + item.display_name)
	var last_group: String = ""
	for entry in schema:
		var grp: String = String(entry["group"])
		if grp != last_group:
			_add_group_banner(page, grp)
			last_group = grp
		var k: String = String(entry["key"])
		var full_key: String = "%s::%s" % [item.item_id, k]
		var rec: Dictionary = _add_slider_card(page, entry, _on_item_slider_changed.bind(full_key))
		rec["item"] = item
		rec["key"] = k
		_item_sliders[full_key] = rec


func _make_btn(text_str: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text_str
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_font_size_override("font_size", 12)
	return btn


func _add_group_banner(container: VBoxContainer, group_title: String) -> void:
	var bar: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.15, 0.24, 0.36, 0.75)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	bar.add_theme_stylebox_override("panel", sb)
	var gh: Label = Label.new()
	gh.text = group_title
	gh.add_theme_font_size_override("font_size", 13)
	gh.modulate = Color("#74C7FF")
	bar.add_child(gh)
	container.add_child(bar)


func _add_slider_card(container: VBoxContainer, item: Dictionary, cb: Callable) -> Dictionary:
	var card: VBoxContainer = VBoxContainer.new()
	card.add_theme_constant_override("separation", 1)
	container.add_child(card)

	var row: HBoxContainer = HBoxContainer.new()
	card.add_child(row)

	var lbl: Label = Label.new()
	lbl.text = String(item["label"])
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.modulate = Color("#EEF3F8")
	row.add_child(lbl)

	var val_lbl: Label = Label.new()
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.modulate = Color("#FFD166")
	row.add_child(val_lbl)

	var sl: HSlider = HSlider.new()
	sl.focus_mode = Control.FOCUS_NONE
	sl.scrollable = false
	sl.min_value = float(item["min"])
	sl.max_value = float(item["max"])
	sl.step = float(item["step"])
	sl.value_changed.connect(cb)
	card.add_child(sl)

	var desc: Label = Label.new()
	desc.text = String(item["desc"])
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.modulate = Color(0.68, 0.74, 0.82, 0.88)
	card.add_child(desc)

	return {"slider": sl, "val": val_lbl, "unit": String(item["unit"])}


func _populate_vehicle_tier(container: VBoxContainer, tier_name: String) -> void:
	var last_group: String = ""
	for item in VehicleDriftConfig.get_tweak_schema():
		if String(item["tier"]) != tier_name:
			continue
		var grp: String = String(item["group"])
		if grp != last_group:
			_add_group_banner(container, grp)
			last_group = grp
		var k: String = String(item["key"])
		_vehicle_sliders[k] = _add_slider_card(container, item, _on_vehicle_slider_changed.bind(k))


func _switch_tab(tab_id: String) -> void:
	_active_tab = tab_id
	for tid in _tab_pages.keys():
		(_tab_pages[tid] as Control).visible = (String(tid) == tab_id)
	for tid in _tab_buttons.keys():
		var b: Button = _tab_buttons[tid]
		b.modulate = Color("#FFD166") if String(tid) == tab_id else Color(0.75, 0.78, 0.84)


func _on_close_pressed() -> void:
	_panel.visible = false
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.gui_release_focus()


func sync_from_config() -> void:
	if target_car == null or target_car.config == null:
		return
	var cfg: VehicleDriftConfig = target_car.config
	for k in _vehicle_sliders.keys():
		var info: Dictionary = _vehicle_sliders[k]
		var v: float = float(cfg.get(k))
		(info["slider"] as HSlider).set_value_no_signal(v)
		(info["val"] as Label).text = "%s %s" % [String.num(v, 3), String(info["unit"])]
	for k in _toggles.keys():
		(_toggles[k] as CheckBox).set_pressed_no_signal(bool(cfg.get(k)))
	for fk in _item_sliders.keys():
		var info: Dictionary = _item_sliders[fk]
		var item: VehicleItemBase = info["item"]
		var v: float = float(item.params.get(String(info["key"]), 0.0))
		(info["slider"] as HSlider).set_value_no_signal(v)
		(info["val"] as Label).text = "%s %s" % [String.num(v, 3), String(info["unit"])]

	var has_custom: bool = VehicleDriftConfig.has_user_default()
	_restore_btn.text = "恢复我的默认" if has_custom else "恢复出厂默认"
	_factory_btn.disabled = not has_custom
	_status_label.text = "统一手感 · 已启用个人默认（下次启动自动生效）" if has_custom else "统一手感 · 出厂默认（所有参数实时生效）"


func _on_vehicle_slider_changed(val: float, key: String) -> void:
	if target_car == null or target_car.config == null:
		return
	target_car.config.set(key, val)
	var info: Dictionary = _vehicle_sliders[key]
	(info["val"] as Label).text = "%s %s" % [String.num(val, 3), String(info["unit"])]


func _on_item_slider_changed(val: float, full_key: String) -> void:
	var info: Dictionary = _item_sliders[full_key]
	var item: VehicleItemBase = info["item"]
	item.set_param(String(info["key"]), val)
	(info["val"] as Label).text = "%s %s" % [String.num(val, 3), String(info["unit"])]


func _on_toggle_changed(pressed: bool, key: String) -> void:
	if target_car == null or target_car.config == null:
		return
	target_car.config.set(key, pressed)


func _on_toggle_advanced() -> void:
	_advanced_box.visible = not _advanced_box.visible
	_advanced_toggle_btn.text = "▼ 收起高级物理参数（专家）" if _advanced_box.visible else "▶ 展开高级物理参数（专家）"


func _on_save_user_default() -> void:
	if target_car == null or target_car.config == null:
		return
	if target_car.config.save_user_default(target_car.mounted_items):
		sync_from_config()
		_show_toast("已保存车辆与道具默认参数，下次打开自动生效")


func _on_restore_default() -> void:
	if target_car == null or target_car.config == null:
		return
	if VehicleDriftConfig.has_user_default():
		target_car.config.load_user_default(target_car.mounted_items)
		_show_toast("已恢复为我的默认参数")
	else:
		target_car.config.reset_to_factory_defaults()
		for item in target_car.mounted_items:
			item.reset_params_to_defaults()
		_show_toast("已恢复出厂默认")
	sync_from_config()


func _on_reset_factory() -> void:
	if target_car == null or target_car.config == null:
		return
	VehicleDriftConfig.clear_user_default()
	target_car.config.reset_to_factory_defaults()
	for item in target_car.mounted_items:
		item.reset_params_to_defaults()
	sync_from_config()
	_show_toast("已清除个人默认并重置为出厂统一手感")


func _on_copy_json() -> void:
	if target_car == null or target_car.config == null:
		return
	var txt: String = JSON.stringify(target_car.config.to_tweak_dict(target_car.mounted_items), "  ")
	DisplayServer.clipboard_set(txt)
	_show_toast("已复制当前车辆与道具参数 JSON 到剪贴板")


func _show_toast(msg: String) -> void:
	_toast_label.text = msg
	_toast_label.visible = true
	_toast_timer = 3.0
