extends SceneTree

## Headless regression test for user_settings.json loading and schema migration (InputHub).
## Works on in-memory data only, so it never touches the real user://user_settings.json.
## Run with:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path D:\GameDevelopment\Game1\DriftingIsAll --script res://tests/test_settings_migration.gd

var _failures: int = 0


func _assert(cond: bool, msg: String) -> void:
	if cond:
		print("[PASS] ", msg)
	else:
		push_error("[FAIL] " + msg)
		_failures += 1


func _init() -> void:
	print("=== Running settings migration tests ===")
	_test_legacy_file_keeps_bindings()
	_test_corrupt_fields_fall_back()
	_test_current_schema_round_trip()
	_test_newer_schema_is_not_rewritten()
	_test_locale_setting_updates_runtime()

	if _failures == 0:
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d TEST(S) FAILED ===" % _failures)
		quit(1)


## A hub with default bindings that is never added to the tree, so _ready() does not read or write files.
func _make_hub() -> InputHub:
	var hub: InputHub = InputHub.new()
	hub._init_default_bindings()
	hub._future_schema_settings.clear()
	return hub


## Parsing through JSON mirrors a real file, where every number comes back as a float.
func _parse(json_text: String) -> Dictionary:
	return JSON.parse_string(json_text) as Dictionary


func _test_legacy_file_keeps_bindings() -> void:
	var hub: InputHub = _make_hub()
	var legacy: Dictionary = _parse("""{
		"fullscreen": true,
		"vsync": false,
		"invert_aim_y": true,
		"gamepad_aim_sensitivity": 1.5,
		"stick_deadzone": 0.22,
		"bindings": {
			"drift": {"kb": {"type": "key", "code": %d}, "pad": {"type": "joy_btn", "code": %d}},
			"steer_left": {"pad": {"type": "joy_axis", "code": %d, "dir": -1.0}},
			"aim_mode": {"kb": {"type": "mouse", "code": %d}}
		}
	}""" % [KEY_F, JOY_BUTTON_B, JOY_AXIS_RIGHT_X, MOUSE_BUTTON_MIDDLE])
	var needs_rewrite: bool = hub.apply_saved_settings(legacy)
	_assert(needs_rewrite, "Legacy file without schema_version is marked for rewrite")
	_assert(hub.fullscreen_enabled and not hub.vsync_enabled and hub.invert_aim_y, "Legacy display / aim flags kept")
	_assert(is_equal_approx(hub.gamepad_aim_sensitivity, 1.5) and is_equal_approx(hub.stick_deadzone, 0.22), "Legacy sensitivity / deadzone kept")
	_assert(hub._bindings["drift"]["kb"] == InputHub._key_spec(KEY_F), "Legacy keyboard rebinding kept with an integer key code")
	_assert(hub._bindings["drift"]["pad"] == InputHub._joy_btn_spec(JOY_BUTTON_B), "Legacy gamepad button rebinding kept")
	_assert(hub._bindings["steer_left"]["pad"] == InputHub._axis_spec(JOY_AXIS_RIGHT_X, -1.0), "Legacy gamepad axis rebinding kept")
	_assert(hub._bindings["aim_mode"]["kb"] == InputHub._mouse_spec(MOUSE_BUTTON_MIDDLE), "Legacy mouse rebinding kept")
	_assert(hub._bindings["steer_left"]["kb"] == InputHub._key_spec(KEY_A), "Slot missing from the legacy entry keeps its default")
	_assert(hub.get_prompt("drift", InputHub.DeviceType.KEYBOARD_MOUSE) == "F", "Prompt shows the migrated key")
	_assert(is_equal_approx(hub.master_volume, 1.0) and is_equal_approx(hub.sfx_volume, 1.0) and is_equal_approx(hub.music_volume, 1.0), "New volume fields default to 100%")
	_assert(hub.window_resolution == InputHub.DEFAULT_RESOLUTION, "New window resolution defaults to 1920x1080")
	_assert(hub.quality_preset == InputHub.QualityPreset.HIGH and hub.max_fps == 0, "New quality preset defaults to HIGH, frame cap to unlimited")
	_assert(hub.locale == InputHub.DEFAULT_LOCALE, "New locale setting defaults to Simplified Chinese")
	_assert(int(hub.settings_to_dictionary()["schema_version"]) == InputHub.SETTINGS_SCHEMA_VERSION, "Rewritten data carries schema_version 2")
	hub.free()


func _test_corrupt_fields_fall_back() -> void:
	var hub: InputHub = _make_hub()
	var corrupt: Dictionary = _parse("""{
		"schema_version": "two",
		"locale": "fr-FR",
		"fullscreen": "yes",
		"gamepad_aim_sensitivity": "fast",
		"stick_deadzone": 99,
		"window_resolution": "huge",
		"quality_preset": 7,
		"max_fps": 75,
		"master_volume": -3,
		"sfx_volume": 0.4,
		"bindings": {
			"drift": {"kb": "Space"},
			"reset_car": {"kb": {"type": "joy_btn", "code": 3}},
			"move_forward": {"kb": {"type": "key", "code": %d}},
			"equip_item": {"pad": {"type": "joy_axis", "code": 2, "dir": "up"}},
			"fire_item": {"kb": {"type": "key"}},
			"fly": {"kb": {"type": "key", "code": %d}},
			"pause_game": 12
		}
	}""" % [KEY_UP, KEY_G])
	var needs_rewrite: bool = hub.apply_saved_settings(corrupt)
	_assert(needs_rewrite, "Unreadable schema_version is treated as legacy")
	_assert(not hub.fullscreen_enabled, "Non-bool fullscreen keeps the default")
	_assert(hub.locale == InputHub.DEFAULT_LOCALE, "Unsupported locale falls back to Simplified Chinese")
	_assert(is_equal_approx(hub.gamepad_aim_sensitivity, 1.0), "Non-number sensitivity keeps the default")
	_assert(is_equal_approx(hub.stick_deadzone, 0.40), "Out-of-range deadzone is clamped")
	_assert(hub.window_resolution == InputHub.DEFAULT_RESOLUTION, "Invalid resolution keeps the default")
	_assert(hub.quality_preset == InputHub.QualityPreset.HIGH, "Out-of-range quality preset is clamped")
	_assert(hub.max_fps == 0, "Frame cap outside the option list keeps the default")
	_assert(is_equal_approx(hub.master_volume, 0.0) and is_equal_approx(hub.sfx_volume, 0.4), "Volumes are clamped to 0..1")
	_assert(hub._bindings["drift"]["kb"] == InputHub._key_spec(KEY_SPACE), "Non-dictionary binding keeps the default")
	_assert(hub._bindings["reset_car"]["kb"] == InputHub._key_spec(KEY_R), "Gamepad input in the keyboard slot is rejected")
	_assert(hub._bindings["move_forward"]["kb"] == InputHub._key_spec(KEY_W), "Fixed arrow key cannot replace a binding")
	_assert(hub._bindings["equip_item"]["pad"] == InputHub._axis_spec(2, 1.0), "Axis with a broken direction falls back to +1")
	_assert(hub._bindings["fire_item"]["kb"] == InputHub._key_spec(KEY_E), "Binding without a code keeps the default")
	_assert(not hub._bindings.has("fly"), "Unknown actions are ignored")
	_assert(hub._bindings["pause_game"]["kb"] == InputHub._key_spec(KEY_ESCAPE), "Non-dictionary action entry keeps the default")
	var local_provider: LocalPlayerInputProvider = LocalPlayerInputProvider.new()
	var mouse_click: InputEventMouseButton = InputEventMouseButton.new()
	mouse_click.button_index = MOUSE_BUTTON_LEFT
	mouse_click.pressed = true
	InputMap.action_add_event("equip_item", mouse_click)
	_assert(not LocalPlayerInputProvider._is_unbound_left_click_fire(mouse_click), "Left-click fallback respects another action binding")
	InputMap.action_erase_event("equip_item", mouse_click)
	_assert(LocalPlayerInputProvider._is_unbound_left_click_fire(mouse_click), "Left-click fallback fires when unbound")
	local_provider.free()
	hub.free()


func _test_current_schema_round_trip() -> void:
	var source: InputHub = _make_hub()
	source.apply_saved_settings(_parse("""{
		"schema_version": 2,
		"locale": "en",
		"window_resolution": [1600, 900],
		"quality_preset": 0,
		"max_fps": 144,
		"master_volume": 0.6,
		"music_volume": 0.25,
		"bindings": {"drift": {"kb": {"type": "key", "code": %d}}}
	}""" % KEY_C))
	var saved_text: String = JSON.stringify(source.settings_to_dictionary())
	var restored: InputHub = _make_hub()
	var needs_rewrite: bool = restored.apply_saved_settings(_parse(saved_text))
	_assert(not needs_rewrite, "Current schema is not rewritten on load")
	_assert(restored.window_resolution == Vector2i(1600, 900), "Window resolution survives a save / load")
	_assert(restored.locale == "en", "Locale survives a current-schema save / load")
	_assert(restored.quality_preset == InputHub.QualityPreset.LOW and restored.max_fps == 144, "Quality preset and frame cap survive a save / load")
	_assert(is_equal_approx(restored.master_volume, 0.6) and is_equal_approx(restored.music_volume, 0.25), "Volumes survive a save / load")
	_assert(restored.settings_to_dictionary() == source.settings_to_dictionary(), "Saved data is identical after a round trip")
	source.free()
	restored.free()


func _test_newer_schema_is_not_rewritten() -> void:
	var hub: InputHub = _make_hub()
	var future_data: Dictionary = _parse("""{"schema_version": 3, "locale": "en", "vsync": false, "future_field": 1, "future_settings": {"gamma": 1.2}}""")
	var needs_rewrite: bool = hub.apply_saved_settings(future_data)
	_assert(not needs_rewrite and not hub.vsync_enabled, "File from a newer build is read but not downgraded")
	_assert(hub.locale == "en", "Supported locale loads from a future schema")
	hub.vsync_enabled = true
	var saved_after_edit: Dictionary = hub.settings_to_dictionary()
	_assert(int(saved_after_edit["schema_version"]) == 3, "Saving a future-version settings file preserves its schema version")
	_assert(saved_after_edit["future_field"] == 1 and saved_after_edit["future_settings"] == {"gamma": 1.2}, "Unknown future settings survive a current-version edit")
	hub.free()


func _test_locale_setting_updates_runtime() -> void:
	var hub: InputHub = _make_hub()
	var changes: Array[String] = []
	hub.locale_changed.connect(func(new_locale: String) -> void: changes.append(new_locale))
	hub.set_locale("en", false)
	_assert(hub.locale == "en" and TranslationServer.get_locale().begins_with("en"), "Locale setting updates the runtime translation")
	_assert(hub.settings_to_dictionary()["locale"] == "en", "Selected locale is included in saved settings data")
	_assert(changes == ["en"], "Locale change emits one refresh signal")
	hub.set_locale("fr-FR", false)
	_assert(hub.locale == "en" and changes.size() == 1, "Unsupported runtime locale is ignored")
	hub.free()
	TranslationServer.set_locale(InputHub.DEFAULT_LOCALE)
