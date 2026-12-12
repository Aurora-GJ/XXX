class_name GameAudio
extends RefCounted

## Audio bus names and optional sound-file slots shared by every audio player in the game.
## Bus layout lives in res://default_bus_layout.tres: Master <- SFX / Music / UI.
##
## Sound-file slots: drop `<slot>.ogg` or `<slot>.wav` into assets/audio/sfx/ (for example
## `engine_loop.ogg`) and the matching player uses it in place of the procedural placeholder.
## A slot with no file stays silent unless the player's synth_audio_enabled placeholder is on.

const BUS_MASTER: StringName = &"Master"
const BUS_SFX: StringName = &"SFX"
const BUS_MUSIC: StringName = &"Music"
const BUS_UI: StringName = &"UI"

const SFX_DIR: String = "res://assets/audio/sfx/"
const MUSIC_DIR: String = "res://assets/audio/music/"
const UI_DIR: String = "res://assets/audio/ui/"
const SLOT_EXTENSIONS: PackedStringArray = ["ogg", "wav"]


## Returns the sound file for `slot`, or null when assets/audio/sfx/ has no matching file.
## Looping slots get looping switched on, so the import settings do not need to be touched.
static func load_sfx_slot(slot: String, looping: bool) -> AudioStream:
	return _load_slot(SFX_DIR, slot, looping)


static func load_music_slot(slot: String, looping: bool = true) -> AudioStream:
	return _load_slot(MUSIC_DIR, slot, looping)


static func load_ui_slot(slot: String) -> AudioStream:
	return _load_slot(UI_DIR, slot, false)


static func _load_slot(directory: String, slot: String, looping: bool) -> AudioStream:
	for extension in SLOT_EXTENSIONS:
		var path: String = "%s%s.%s" % [directory, slot, extension]
		if not ResourceLoader.exists(path):
			continue
		var stream: AudioStream = load(path) as AudioStream
		if stream == null:
			continue
		if looping:
			_enable_looping(stream)
		return stream
	return null


static func _enable_looping(stream: AudioStream) -> void:
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		if wav.loop_mode == AudioStreamWAV.LOOP_DISABLED:
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
