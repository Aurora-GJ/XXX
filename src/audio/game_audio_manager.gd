extends Node

## Optional title music and menu click feedback. Missing files leave the matching bus silent.

const MUSIC_SLOT: String = "title_theme"
const UI_CLICK_SLOT: String = "button_click"

var _music_player: AudioStreamPlayer
var _ui_player: AudioStreamPlayer
var _ui_click: AudioStream
var _menu_system: GameMenuSystem


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		return
	_ui_click = GameAudio.load_ui_slot(UI_CLICK_SLOT)
	if _ui_click != null:
		_ui_player = AudioStreamPlayer.new()
		_ui_player.name = "UIButtonAudioPlayer"
		_ui_player.bus = GameAudio.BUS_UI
		add_child(_ui_player)
	var music: AudioStream = GameAudio.load_music_slot(MUSIC_SLOT)
	if music != null:
		_music_player = AudioStreamPlayer.new()
		_music_player.name = "TitleMusicPlayer"
		_music_player.stream = music
		_music_player.bus = GameAudio.BUS_MUSIC
		add_child(_music_player)
	get_tree().node_added.connect(_on_node_added)
	for node in get_tree().root.find_children("*", "Button", true, false):
		_hook_button(node as Button)


func _on_node_added(node: Node) -> void:
	if node is Button:
		_hook_button(node as Button)
	elif node is GameMenuSystem:
		_menu_system = node as GameMenuSystem
		_menu_system.menu_state_changed.connect(_on_menu_state_changed)
		_on_menu_state_changed(_menu_system.state)


func _hook_button(button: Button) -> void:
	if _ui_player == null or _ui_click == null:
		return
	_connect_button_click(button, _play_ui_click)


func _connect_button_click(button: Button, handler: Callable) -> void:
	if not button.pressed.is_connected(handler):
		button.pressed.connect(handler)


func _play_ui_click() -> void:
	if _ui_player == null or _ui_click == null:
		return
	_ui_player.stream = _ui_click
	_ui_player.play()


func _on_menu_state_changed(menu_state: GameMenuSystem.MenuState) -> void:
	if _music_player == null:
		return
	if menu_state == GameMenuSystem.MenuState.TITLE:
		if not _music_player.playing:
			_music_player.play()
		_music_player.stream_paused = false
	else:
		_music_player.stream_paused = true
