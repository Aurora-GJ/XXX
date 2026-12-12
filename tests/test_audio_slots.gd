extends SceneTree

## Checks optional audio slots and bus routing without requiring any sound assets.


var _failures: int = 0


func _initialize() -> void:
	_assert(AudioServer.get_bus_index(GameAudio.BUS_MASTER) >= 0, "Master bus exists")
	_assert(AudioServer.get_bus_index(GameAudio.BUS_SFX) >= 0, "SFX bus exists")
	_assert(AudioServer.get_bus_index(GameAudio.BUS_MUSIC) >= 0, "Music bus exists")
	_assert(AudioServer.get_bus_index(GameAudio.BUS_UI) >= 0, "UI bus exists")
	_assert(GameAudio.load_music_slot("missing_test_asset") == null, "Missing music slot remains silent")
	_assert(GameAudio.load_ui_slot("missing_test_asset") == null, "Missing UI slot remains silent")
	_assert(GameAudio.load_sfx_slot("missing_test_asset", false) == null, "Missing SFX slot remains silent")
	var button: Button = Button.new()
	root.add_child(button)
	var click_count: Array[int] = []
	var click_handler: Callable = func() -> void: click_count.append(1)
	var manager: Node = root.get_node("GameAudioManager")
	manager._connect_button_click(button, click_handler)
	manager._connect_button_click(button, click_handler)
	_assert(button.pressed.get_connections().size() == 1, "UI click handler connects once per button")
	button.pressed.emit()
	_assert(click_count.size() == 1, "UI button press triggers one click callback")
	button.free()
	if DisplayServer.get_name() == "headless":
		var audio_manager: Node = root.get_node_or_null("GameAudioManager")
		_assert(audio_manager != null, "Audio manager autoload exists")
		if audio_manager != null:
			_assert(audio_manager.get_child_count() == 0, "Headless audio manager creates no players")
	_finish()


func _assert(condition: bool, message: String) -> void:
	if condition:
		print("[PASS] ", message)
	else:
		push_error("[FAIL] " + message)
		_failures += 1


func _finish() -> void:
	if _failures == 0:
		print("=== ALL AUDIO SLOT TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d AUDIO SLOT TEST(S) FAILED ===" % _failures)
		quit(1)
