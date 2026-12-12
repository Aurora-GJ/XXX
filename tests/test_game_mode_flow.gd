extends SceneTree

## Headless integration test for the GameManager mode lifecycle and results menu.
## Run with:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path <project> --script res://tests/test_game_mode_flow.gd

class CountdownTestMode:
	extends GameModeBase

	func uses_countdown() -> bool:
		return true

	func start_countdown() -> void:
		pass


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
	var main_scene: PackedScene = load("res://scenes/main.tscn") as PackedScene
	var scene_state: SceneState = main_scene.get_state()
	var has_static_dev_tools: bool = false
	for node_index in range(scene_state.get_node_count()):
		var node_name: StringName = scene_state.get_node_name(node_index)
		if node_name in [&"TweakPanel", &"TelemetryOverlay"]:
			has_static_dev_tools = true
	_assert(not has_static_dev_tools, "Main scene does not instantiate development overlays statically")

	var manager: GameManager = main_scene.instantiate() as GameManager
	root.add_child(manager)
	var frames: int = 0
	while (manager.get_current_arena() == null or manager.get_current_arena().get_player_car() == null) and frames < 7200:
		await process_frame
		frames += 1
	_assert(manager.get_current_arena() != null, "Default arena loads")
	if manager.get_current_arena() == null:
		_finish(manager)
		return

	var car: DriftCar = manager.get_current_arena().get_player_car()
	var menu: GameMenuSystem = manager.get_node("UIRoot/GameMenuSystem") as GameMenuSystem
	if GameManager.is_dev_tools_enabled():
		_assert(manager.ui_root.get_node_or_null("TweakPanel") != null, "Debug build creates the tweak panel dynamically")
		_assert(manager.ui_root.get_node_or_null("TelemetryOverlay") != null, "Debug build creates telemetry dynamically")
	var mode: CountdownTestMode = CountdownTestMode.new()
	manager.set_game_mode(mode)
	_assert(not manager.game_mode.is_queued_for_deletion(), "Replacing the active mode keeps the new mode alive")
	manager.set_game_mode(mode)
	_assert(manager.game_mode == mode and not mode.is_queued_for_deletion(), "Reassigning the same mode preserves it")
	car.input_state.throttle = 0.7
	car.input_state.steer = 0.5
	manager._start_gameplay()
	_assert(manager.state == GameManager.GameState.COUNTDOWN, "Countdown mode enters COUNTDOWN")
	_assert(not car.controls_enabled, "Player controls stay disabled during COUNTDOWN")
	await physics_frame
	_assert(is_zero_approx(car.input_state.throttle) and is_zero_approx(car.input_state.steer), "Countdown clears held vehicle input")

	mode.countdown_finished.emit()
	_assert(manager.state == GameManager.GameState.PLAYING, "Countdown signal enters PLAYING")
	_assert(car.controls_enabled, "Player controls enable in PLAYING")

	mode.mode_finished.emit({"score": 1250, "rank": "S"})
	_assert(manager.state == GameManager.GameState.RESULTS, "Mode completion enters RESULTS")
	_assert(not car.controls_enabled, "Player controls disable in RESULTS")
	await physics_frame
	_assert(is_zero_approx(car.input_state.throttle) and is_zero_approx(car.input_state.steer), "Results clears held vehicle input")
	_assert(paused, "Results screen pauses the arena")
	_assert(menu.state == GameMenuSystem.MenuState.RESULTS, "Results menu is displayed")
	_assert(menu._results_text.text.contains("1250"), "Results menu displays reported values")

	menu._on_restart_pressed()
	_assert(manager.state == GameManager.GameState.COUNTDOWN, "Restart begins a fresh countdown")
	_assert(not car.controls_enabled, "Restarted countdown keeps controls disabled")
	_assert(not paused, "Restart resumes the arena")
	_assert(manager.last_results.is_empty(), "Restart clears previous results")

	mode.countdown_finished.emit()
	mode.mode_finished.emit({"score": 1})
	menu._on_results_return_to_title_pressed()
	_assert(manager.state == GameManager.GameState.TITLE, "Results action returns to TITLE")
	_assert(not car.controls_enabled, "Title screen keeps player controls disabled")
	_assert(paused, "Title screen pauses the arena")
	_assert(menu.state == GameMenuSystem.MenuState.TITLE, "Title menu is displayed")

	var first_arena: ArenaBase = manager.get_current_arena()
	var first_arena_ref: WeakRef = weakref(first_arena)
	var first_arena_id: int = first_arena.get_instance_id()
	_assert(first_arena.find_children("*", "DriftCar", false, false).size() == 5, "Proving-ground target markers spawn exactly four target cars")
	manager.load_map(&"frozen_drift_arena", true)
	await _wait_for_map(manager, &"frozen_drift_arena")
	_assert(manager.get_current_map().map_id == &"frozen_drift_arena", "Frozen map loads through the registry")
	_assert(first_arena_ref.get_ref() == null, "Old proving-ground arena is released")
	_assert(manager.world_root.get_child_count() == 1, "Only one arena remains after the first switch")
	var frozen_arena: ArenaBase = manager.get_current_arena()
	_assert(frozen_arena.find_children("*", "DriftCar", false, false).size() == 3, "Frozen-map target markers spawn exactly two target cars")
	manager.load_map(&"drift_arena", true)
	await _wait_for_map(manager, &"drift_arena")
	_assert(not is_instance_id_valid(first_arena_id), "Old proving-ground instance remains freed after switching back")
	_assert(manager.world_root.get_child_count() == 1, "Only one arena remains after switching back")
	await _test_concurrent_load_and_invalid_arena(manager)
	await _test_freed_resettable_prop(manager)

	_finish(manager)


func _test_concurrent_load_and_invalid_arena(manager: GameManager) -> void:
	manager.load_map(&"frozen_drift_arena", true)
	await _wait_for_finish_loading(manager)
	_assert(manager._loading_map != null, "Loading remains locked while arena setup awaits frames")
	manager.load_map(&"drift_arena", true)
	await _wait_for_map(manager, &"frozen_drift_arena")
	_assert(manager.world_root.get_child_count() == 1, "Concurrent map request cannot leave two arenas in WorldRoot")
	_assert(manager.get_current_map().map_id == &"frozen_drift_arena", "First accepted map request completes without interleaving")

	var original_registry: MapRegistry = manager.map_registry
	var original_default_map: StringName = original_registry.default_map_id
	var broken_map: MapDefinition = MapDefinition.new()
	broken_map.map_id = &"broken_test_map"
	broken_map.scene_path = "res://tests/fixtures/missing_player_arena.tscn"
	var registry_copy: MapRegistry = MapRegistry.new()
	registry_copy.maps = [broken_map]
	registry_copy.default_map_id = broken_map.map_id
	manager.map_registry = registry_copy
	manager.load_map(broken_map.map_id, false)
	await _wait_for_title_after_failure(manager)
	_assert(manager.current_arena == null, "Arena without player car is rejected during load")
	_assert(manager.current_map == null, "Failed map load clears the previous map metadata")
	_assert(manager.world_root.get_child_count() == 0, "Rejected arena is removed from WorldRoot")
	_assert(not manager._loading_overlay.visible, "Failed map load clears the loading cover")
	_assert(not manager._is_finishing_map_load, "Failed map load releases the load-in-progress lock")
	manager.map_registry = original_registry
	manager.load_map(original_default_map, true)
	await _wait_for_map(manager, original_default_map)
	var retired_mode: GameModeBase = manager.game_mode
	var replacement_mode: GameModeBase = GameModeBase.new()
	manager.set_game_mode(replacement_mode)
	_assert(not retired_mode.is_inside_tree(), "Replaced mode is removed before deferred deletion")
	manager._start_gameplay()
	retired_mode.mode_finished.emit({"stale": true})
	_assert(manager.state == GameManager.GameState.PLAYING, "Signals from a replaced mode cannot finish the new session")


func _wait_for_title_after_failure(manager: GameManager) -> void:
	var frame_limit: int = 7200
	while frame_limit > 0 and (manager._loading_map != null or manager.state != GameManager.GameState.TITLE):
		frame_limit -= 1
		await process_frame
	_assert(manager._loading_map == null and manager.state == GameManager.GameState.TITLE, "Invalid map load returns to the title state")


func _test_freed_resettable_prop(manager: GameManager) -> void:
	var arena: ArenaBase = manager.current_arena
	var prop: RigidBody3D = RigidBody3D.new()
	prop.name = "FreedResettableProp"
	arena.add_child(prop)
	arena._register_resettable_prop(prop)
	var registered_count: int = arena._resettable_props.size()
	var prop_ref: WeakRef = weakref(prop)
	prop.queue_free()
	await process_frame
	arena.reset_arena()
	_assert(arena._resettable_props.size() == registered_count - 1, "Reset drops destroyed props from the reset registry")
	_assert(prop_ref.get_ref() == null, "Destroyed prop no longer remains strongly referenced by its arena")


func _wait_for_finish_loading(manager: GameManager) -> void:
	var frame_limit: int = 7200
	while frame_limit > 0 and not manager._is_finishing_map_load:
		frame_limit -= 1
		await process_frame
	_assert(manager._is_finishing_map_load, "Map reaches scene instantiation phase")
	await process_frame


func _wait_for_map(manager: GameManager, map_id: StringName) -> void:
	var frames: int = 0
	while frames < 7200:
		var current_map: MapDefinition = manager.get_current_map()
		if manager.state == GameManager.GameState.TITLE and current_map != null and current_map.map_id == map_id:
			return
		frames += 1
		await process_frame
	_assert(false, "Map %s loads before timeout" % map_id)


func _finish(manager: GameManager) -> void:
	paused = false
	manager.queue_free()
	await process_frame
	await process_frame
	if _failures == 0:
		print("=== ALL TESTS PASSED ===")
		quit(0)
	else:
		push_error("=== %d TEST(S) FAILED ===" % _failures)
		quit(1)
