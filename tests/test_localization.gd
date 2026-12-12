extends SceneTree

## Checks the imported CSV translations and localized map metadata in both supported locales.

var _failures: int = 0


func _initialize() -> void:
	_run.call_deferred()


func _assert(condition: bool, message: String) -> void:
	if condition:
		print("[PASS] ", message)
	else:
		push_error("[FAIL] " + message)
		_failures += 1


func _run() -> void:
	var chinese: Translation = load("res://data/localization/ui.zh_CN.translation") as Translation
	var english: Translation = load("res://data/localization/ui.en.translation") as Translation
	_assert(chinese != null and english != null, "Imported Chinese and English translation resources load")
	if chinese == null or english == null:
		_finish()
		return
	TranslationServer.add_translation(chinese)
	TranslationServer.add_translation(english)
	TranslationServer.set_locale("zh_CN")
	_assert(TranslationServer.translate("MENU_START") == "开始游戏", "Chinese menu labels resolve")
	_assert(TranslationServer.translate("HUD_RACE_TIMER").contains("赛道计时"), "Chinese formatted HUD labels resolve")
	_assert(TranslationServer.translate("SETTINGS_LANGUAGE") == "语言", "Chinese language setting label resolves")
	_assert(TranslationServer.translate("REBIND_PROMPT") != "REBIND_PROMPT", "Rebind prompt has a translation")
	var registry: MapRegistry = load("res://data/maps/map_registry.tres") as MapRegistry
	var proving_map: MapDefinition = registry.find_map(&"drift_arena")
	var frozen_map: MapDefinition = registry.find_map(&"frozen_drift_arena")
	_assert(proving_map.get_localized_title() == "原试车场", "Proving Ground title resolves in Chinese")
	_assert(frozen_map.get_localized_description().contains("冰崖"), "Frozen map description resolves in Chinese")
	TranslationServer.set_locale("en")
	_assert(TranslationServer.translate("MENU_START") == "Start game", "English menu labels resolve")
	_assert(TranslationServer.translate("HUD_RACE_TIMER").contains("Track time"), "English formatted HUD labels resolve")
	_assert(TranslationServer.translate("SETTINGS_LANGUAGE") == "Language", "English language setting label resolves")
	_assert(proving_map.get_localized_title() == "Proving Ground", "Proving Ground title resolves in English")
	_assert(frozen_map.get_localized_description().contains("ice cliffs"), "Frozen map description resolves in English")
	await _test_runtime_locale_refresh(registry)
	_finish()


func _test_runtime_locale_refresh(registry: MapRegistry) -> void:
	var hub: InputHub = InputHub.new()
	hub._init_default_bindings()
	hub.locale = "en"
	var previous_input_hub: InputHub = InputHub.instance
	InputHub.instance = hub
	var menu: GameMenuSystem = GameMenuSystem.new()
	var hud: ArcadeHud = ArcadeHud.new()
	var loading: LoadingOverlay = LoadingOverlay.new()
	root.add_child(menu)
	root.add_child(hud)
	root.add_child(loading)
	menu.set_maps(registry.maps, &"drift_arena")
	menu.show_title_screen()
	_assert(menu._title_first_btn.text == "Start game", "Title menu initializes in the selected locale")
	menu._set_state(GameMenuSystem.MenuState.SETTINGS)
	menu._switch_settings_tab(0)
	hub.set_locale("zh_CN", false)
	await process_frame
	_assert(menu._title_first_btn.text == "开始游戏", "Title menu refreshes after locale changes")
	_assert(menu._btn_locale.text == "简体中文", "Language selector shows the active locale")
	_assert(_has_label_text(menu._map_cards[0], "原试车场"), "Map cards refresh their localized title")
	_assert(hud._help_label.text.contains("油门刹车"), "HUD control prompts refresh after locale changes")
	loading.show_for_map(registry.find_map(&"frozen_drift_arena"))
	_assert(loading._heading_label.text == "加载中", "Loading overlay refreshes after locale changes")
	menu._switch_settings_tab(1)
	menu._start_rebind("drift", false, menu._rebind_buttons["drift::kb"])
	hub.set_locale("en", false)
	await process_frame
	_assert(menu._rebind_overlay.visible and menu._rebind_prompt_label.text.contains("Rebinding ["), "Active rebinding prompt refreshes in the new locale")
	_assert(is_instance_valid(menu._listening_return_btn), "Locale refresh replaces the rebinding return control safely")
	menu._cancel_rebind()
	_assert(not hub.is_listening_rebind, "Rebinding still cancels after a locale refresh")
	hub.set_locale("zh_CN", false)
	hub.set_locale("en", false)
	hub.set_locale("zh_CN", false)
	await process_frame
	_assert(menu._title_first_btn.text == "开始游戏" and menu._map_cards.size() == registry.maps.size(), "Rapid locale changes keep one translated menu tree")
	menu.show_title_screen()
	menu._set_state(GameMenuSystem.MenuState.PAUSE)
	for frame in range(25):
		await process_frame
	_assert(menu.state == GameMenuSystem.MenuState.PAUSE, "Title display cannot overwrite a newer menu state")
	menu.free()
	hud.free()
	loading.free()
	hub.free()
	InputHub.instance = previous_input_hub
	TranslationServer.set_locale("zh_CN")


func _has_label_text(control: Control, expected: String) -> bool:
	for node in control.find_children("*", "Label", true, false):
		if (node as Label).text == expected:
			return true
	return false


func _finish() -> void:
	TranslationServer.set_locale("zh_CN")
	if _failures == 0:
		print("=== ALL LOCALIZATION TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d LOCALIZATION TEST(S) FAILED ===" % _failures)
		quit(1)
