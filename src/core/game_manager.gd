class_name GameManager
extends Node

## Root of scenes/main.tscn and the only owner of the game flow:
## - loads maps from the MapRegistry in the background into WorldRoot (one arena at a time),
## - keeps the menus, HUD, tweak panel, telemetry and loading cover alive across maps in UIRoot,
## - owns the pause state and the active GameModeBase.
##
## State flow:
##   LOADING -> TITLE (normal start) or COUNTDOWN / PLAYING (headless or map picked from a menu)
##   TITLE -> COUNTDOWN / PLAYING when the loaded map is picked, or LOADING for another map
##   COUNTDOWN -> PLAYING when the mode emits countdown_finished
##   COUNTDOWN / PLAYING / RESULTS <-> PAUSED via the pause menu, PAUSED -> TITLE via "返回开始界面"
##   PLAYING -> RESULTS when the mode emits mode_finished

enum GameState {
	LOADING,
	TITLE,
	COUNTDOWN,
	PLAYING,
	PAUSED,
	RESULTS,
}

const GAMEPLAY_STATES: Array[GameState] = [GameState.COUNTDOWN, GameState.PLAYING]

signal state_changed(new_state: GameState, old_state: GameState)
## Emitted once a newly loaded arena is in the tree and the UI is bound to it.
signal arena_loaded(arena: ArenaBase)

@export var map_registry: MapRegistry

@onready var world_root: Node3D = $WorldRoot
@onready var ui_root: Node = $UIRoot
@onready var _menu: GameMenuSystem = $UIRoot/GameMenuSystem
@onready var _hud: ArcadeHud = $UIRoot/ArcadeHud
@onready var _loading_overlay: LoadingOverlay = $UIRoot/LoadingOverlay

var _tweak_panel: TweakPanel
var _telemetry: TelemetryOverlay

var state: GameState = GameState.LOADING
var current_arena: ArenaBase
var current_map: MapDefinition
var game_mode: GameModeBase
## Results reported by the game mode when it entered RESULTS.
var last_results: Dictionary = {}

var _loading_map: MapDefinition
var _is_finishing_map_load: bool = false
var _title_after_load: bool = false
var _state_before_pause: GameState = GameState.PLAYING


## Tweak panel, telemetry, the K damage key and personal handling defaults are dev tools:
## available in the editor and debug exports, removed from release exports.
static func is_dev_tools_enabled() -> bool:
	return OS.is_debug_build()


func _ready() -> void:
	if is_dev_tools_enabled():
		_tweak_panel = TweakPanel.new()
		_tweak_panel.name = "TweakPanel"
		ui_root.add_child(_tweak_panel)
		_telemetry = TelemetryOverlay.new()
		_telemetry.name = "TelemetryOverlay"
		ui_root.add_child(_telemetry)
	_menu.map_requested.connect(_on_map_requested)
	_menu.menu_state_changed.connect(_on_menu_state_changed)
	_menu.reset_car_requested.connect(reset_arena)
	_menu.restart_requested.connect(_on_restart_requested)
	_hud.visible = false
	set_game_mode(GameModeBase.new())
	var show_title: bool = DisplayServer.get_name() != "headless"
	load_map(map_registry.default_map_id, show_title)


func get_current_arena() -> ArenaBase:
	return current_arena


func get_current_map() -> MapDefinition:
	return current_map


## Frees the current arena and loads another one in the background behind the loading cover.
## With show_title_after the title screen opens over the new map instead of starting play.
func load_map(map_id: StringName, show_title_after: bool = false) -> void:
	if _loading_map != null:
		return
	if map_registry == null:
		push_error("GameManager: map registry is not assigned")
		return
	var map_def: MapDefinition = map_registry.find_map(map_id)
	if map_def == null:
		push_error("GameManager: map '%s' is not in the map registry" % map_id)
		return
	_set_state(GameState.LOADING)
	_title_after_load = show_title_after
	_menu.set_process_input(false)
	_loading_overlay.show_for_map(map_def)
	_unload_current_arena()
	get_tree().paused = false
	_loading_map = map_def
	var error: Error = ResourceLoader.load_threaded_request(map_def.scene_path, "PackedScene")
	if error != OK:
		_on_load_failed(map_def, "load_threaded_request error %d" % error)
		return


## Same as the pause menu's "重置车辆": player car, target cars, props and track timer back to spawn.
func reset_arena() -> void:
	if current_arena != null:
		current_arena.reset_arena()


## Replaces the active game mode. The mode node pauses together with the world.
func set_game_mode(mode: GameModeBase) -> void:
	if mode == game_mode or mode == null:
		return
	if mode.get_parent() != null:
		push_error("GameManager: game mode must be unattached before it is assigned")
		return
	if game_mode != null:
		game_mode.on_arena_unloading()
		game_mode.countdown_finished.disconnect(_on_countdown_finished)
		game_mode.mode_finished.disconnect(_on_mode_finished)
		remove_child(game_mode)
		game_mode.queue_free()
	game_mode = mode
	game_mode.name = "GameMode"
	game_mode.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game_mode)
	game_mode.countdown_finished.connect(_on_countdown_finished)
	game_mode.mode_finished.connect(_on_mode_finished)
	if current_arena != null:
		game_mode.on_arena_loaded(current_arena)


func _process(_delta: float) -> void:
	if _loading_map == null or _is_finishing_map_load:
		return
	var progress: Array = []
	var status: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(_loading_map.scene_path, progress)
	match status:
		ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			_loading_overlay.set_progress(float(progress[0]) * 0.8, "LOADING_READ_MAP")
		ResourceLoader.THREAD_LOAD_LOADED:
			_is_finishing_map_load = true
			_finish_loading()
		_:
			var failed_map: MapDefinition = _loading_map
			_on_load_failed(failed_map, "thread load status %d" % status)


func _finish_loading() -> void:
	var map_def: MapDefinition = _loading_map
	if map_def == null:
		_is_finishing_map_load = false
		return
	var packed: PackedScene = ResourceLoader.load_threaded_get(map_def.scene_path) as PackedScene
	if packed == null:
		_on_load_failed(map_def, "loaded resource is not a PackedScene")
		return
	_loading_overlay.set_progress(0.85, "LOADING_BUILD_WORLD")
	# Instancing the map and spawning its cars runs on the main thread, so let the cover draw this step first.
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _loading_map != map_def:
		return
	var root_node: Node = packed.instantiate()
	var arena: ArenaBase = root_node as ArenaBase
	if arena == null:
		if root_node != null:
			root_node.free()
		_on_load_failed(map_def, "scene root does not extend ArenaBase")
		return
	world_root.add_child(arena)
	if arena.get_player_car() == null or arena.get_chase_camera() == null:
		world_root.remove_child(arena)
		arena.free()
		_on_load_failed(map_def, "arena did not create a player car and chase camera")
		return
	current_arena = arena
	current_map = map_def
	_bind_ui_to_arena(arena)
	_menu.set_maps(map_registry.maps, map_def.map_id)
	game_mode.on_arena_loaded(arena)
	_loading_map = null
	_is_finishing_map_load = false
	_loading_overlay.visible = false
	_menu.set_process_input(true)
	if _title_after_load:
		_set_state(GameState.TITLE)
		_menu.show_title_screen()
	else:
		_start_gameplay()
	arena_loaded.emit(arena)


func _on_load_failed(map_def: MapDefinition, reason: String) -> void:
	push_error("GameManager: could not load map '%s' (%s): %s" % [map_def.map_id, map_def.scene_path, reason])
	_loading_map = null
	_is_finishing_map_load = false
	get_tree().paused = false
	_loading_overlay.visible = false
	_menu.set_process_input(true)
	_menu.set_maps(map_registry.maps, &"")
	_set_state(GameState.TITLE)
	_menu.show_title_screen()


func _unload_current_arena() -> void:
	if current_arena == null:
		return
	game_mode.on_arena_unloading()
	_unbind_ui()
	world_root.remove_child(current_arena)
	current_arena.queue_free()
	current_arena = null
	current_map = null
	Hitstop.force_reset()


func _bind_ui_to_arena(arena: ArenaBase) -> void:
	var car: DriftCar = arena.get_player_car()
	var cam: DriftCamera = arena.get_chase_camera()
	_hud.target_car = car
	_hud.target_cam = cam
	_hud.target_track = arena.get_track_timer_source()
	if _tweak_panel != null:
		_tweak_panel.set_target_car(car)
	if _telemetry != null:
		_telemetry.set_targets(car, cam)
	car.vehicle_reset.connect(_on_player_vehicle_reset)


func _unbind_ui() -> void:
	_hud.target_car = null
	_hud.target_cam = null
	_hud.target_track = null
	if _tweak_panel != null:
		_tweak_panel.set_target_car(null)
	if _telemetry != null:
		_telemetry.set_targets(null, null)


func _set_state(new_state: GameState) -> void:
	if new_state == state:
		return
	var old_state: GameState = state
	state = new_state
	_menu.show_countdown(new_state == GameState.COUNTDOWN)
	var was_playing: bool = old_state in GAMEPLAY_STATES
	var is_playing: bool = new_state in GAMEPLAY_STATES
	_hud.visible = new_state in [GameState.COUNTDOWN, GameState.PLAYING]
	if current_arena != null:
		var player_car: DriftCar = current_arena.get_player_car()
		if player_car != null:
			player_car.controls_enabled = new_state == GameState.PLAYING
	if current_arena != null and was_playing and not is_playing:
		Hitstop.force_reset()
		current_arena.on_gameplay_paused()
	elif current_arena != null and is_playing and not was_playing:
		current_arena.on_gameplay_resumed()
	state_changed.emit(new_state, old_state)


func _start_gameplay() -> void:
	if game_mode.uses_countdown():
		_set_state(GameState.COUNTDOWN)
		game_mode.start_countdown()
	else:
		_set_state(GameState.PLAYING)
		game_mode.on_play_started()


func _on_map_requested(map_id: StringName) -> void:
	var is_loaded_map: bool = current_arena != null and current_map != null and current_map.map_id == map_id
	if not is_loaded_map:
		load_map(map_id)


func _on_menu_state_changed(menu_state: GameMenuSystem.MenuState) -> void:
	if state == GameState.LOADING:
		return
	get_tree().paused = menu_state != GameMenuSystem.MenuState.NONE
	match menu_state:
		GameMenuSystem.MenuState.NONE:
			if current_arena == null:
				return
			if state == GameState.TITLE:
				_start_gameplay()
			elif state == GameState.PAUSED:
				_set_state(_state_before_pause)
		GameMenuSystem.MenuState.TITLE:
			_set_state(GameState.TITLE)
		GameMenuSystem.MenuState.PAUSE:
			if state in GAMEPLAY_STATES:
				_state_before_pause = state
				_set_state(GameState.PAUSED)


func _on_countdown_finished() -> void:
	if state == GameState.COUNTDOWN:
		_set_state(GameState.PLAYING)
		game_mode.on_play_started()


func _on_mode_finished(results: Dictionary) -> void:
	last_results = results
	if state == GameState.PLAYING:
		_set_state(GameState.RESULTS)
		get_tree().paused = true
		_menu.show_results(last_results)


func _on_restart_requested() -> void:
	if state != GameState.RESULTS or current_arena == null:
		return
	last_results.clear()
	reset_arena()
	get_tree().paused = false
	_start_gameplay()


func _on_player_vehicle_reset() -> void:
	game_mode.on_arena_reset()
