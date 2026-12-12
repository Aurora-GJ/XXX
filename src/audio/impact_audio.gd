class_name ProceduralImpactAudio
extends Node

## Metallic crash, guardrail scrape and bouncing part-detach audio, played through a 6-voice pool
## on the SFX bus. Each sound first looks for a real file in assets/audio/sfx/ (slots impact_crash,
## impact_scrape, part_detach, see GameAudio). A slot without a file falls back to the baked
## procedural placeholder when synth_audio_enabled is on, and stays silent otherwise.

const SAMPLE_RATE: int = 44100
const VOICE_COUNT: int = 6

## Baked PCM buffers shared by every ProceduralImpactAudio instance (generated once, on first use).
static var _crash_stream: AudioStreamWAV
static var _scrape_stream: AudioStreamWAV
static var _detach_stream: AudioStreamWAV

var _players: Array[AudioStreamPlayer] = []
var _voice_idx: int = 0
var _crash_sound: AudioStream
var _scrape_sound: AudioStream
var _detach_sound: AudioStream

## Procedural placeholder for slots that have no real file in assets/audio/sfx/. Off by default.
@export var synth_audio_enabled: bool = false


func _ready() -> void:
	for i in range(VOICE_COUNT):
		var p: AudioStreamPlayer = AudioStreamPlayer.new()
		p.name = "ImpactVoice_%d" % i
		p.bus = GameAudio.BUS_SFX
		add_child(p)
		_players.append(p)
	if synth_audio_enabled:
		_bake_shared_streams()
	_crash_sound = _resolve_sound("impact_crash", _crash_stream)
	_scrape_sound = _resolve_sound("impact_scrape", _scrape_stream)
	_detach_sound = _resolve_sound("part_detach", _detach_stream)


## Real file from assets/audio/sfx/ first, then the baked placeholder (null when synth audio is off).
func _resolve_sound(slot: String, placeholder: AudioStreamWAV) -> AudioStream:
	var file_stream: AudioStream = GameAudio.load_sfx_slot(slot, false)
	if file_stream != null:
		return file_stream
	return placeholder if synth_audio_enabled else null


static func _bake_shared_streams() -> void:
	if _crash_stream != null:
		return
	_crash_stream = _bake_heavy_metal_crash_wav(0.55)
	_scrape_stream = _bake_metal_scrape_wav(0.24)
	_detach_stream = _bake_part_detach_bounce_wav(0.42)


func play_impact(intensity: float) -> void:
	var norm: float = clampf(intensity, 0.15, 1.0)
	var sound: AudioStream = _crash_sound if norm >= 0.35 else _scrape_sound
	if sound == null:
		return
	var p: AudioStreamPlayer = _next_player()
	p.stream = sound
	p.volume_db = lerpf(-11.0, 1.5, norm)
	p.pitch_scale = randf_range(0.88, 1.12) - norm * 0.10
	p.play()


func play_part_detach() -> void:
	if _detach_sound == null:
		return
	var p: AudioStreamPlayer = _next_player()
	p.stream = _detach_sound
	p.volume_db = -1.5
	p.pitch_scale = randf_range(0.90, 1.16)
	p.play()


func _next_player() -> AudioStreamPlayer:
	var p: AudioStreamPlayer = _players[_voice_idx]
	_voice_idx = (_voice_idx + 1) % VOICE_COUNT
	return p


static func _bake_heavy_metal_crash_wav(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261209

	# 8 inharmonic sheet-metal & steel guardrail modal frequencies
	var modes: PackedFloat32Array = PackedFloat32Array([238.0, 391.0, 563.0, 817.0, 1142.0, 1635.0, 2290.0, 3140.0])
	var decays: PackedFloat32Array = PackedFloat32Array([8.5, 10.0, 12.5, 14.0, 17.0, 20.0, 25.0, 32.0])

	var lp1: float = 0.0
	var lp2: float = 0.0
	var thud_phase: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)

		# 1. Sub-bass punchy chassis thud with frequency drop (98Hz -> 28Hz)
		var f_thud: float = 28.0 + 70.0 * exp(-t * 32.0)
		thud_phase += TAU * f_thud / float(SAMPLE_RATE)
		var thud: float = tanh(sin(thud_phase) * 2.2) * exp(-t * 11.0) * 0.72

		# 2. Multi-modal steel guardrail ring
		var clang: float = 0.0
		for m in range(modes.size()):
			clang += sin(TAU * modes[m] * t) * exp(-t * decays[m]) * (0.20 / sqrt(float(m + 1)))

		# 3. Band-shaped metal crunch & tearing scrape noise
		var white: float = rng.randf_range(-1.0, 1.0)
		lp1 = lerpf(lp1, white, 0.24)
		lp2 = lerpf(lp2, lp1, 0.12)
		var band: float = lp1 - lp2
		var crunch: float = (white * 0.35 + band * 1.65) * exp(-t * 16.0) * 0.78

		# Soft-clip saturation for commercial arcade punch
		var sample: float = tanh((thud + clang * 0.85 + crunch) * 1.45) * 0.92
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	return _make_wav(data)


static func _bake_metal_scrape_wav(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 44519

	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = sin(clampf(t / 0.015, 0.0, 1.0) * PI * 0.5) * exp(-t * 13.0)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.18)
		var hiss: float = (white - lp) * 0.75
		var ring: float = (sin(TAU * 1420.0 * t) * 0.3 + sin(TAU * 2380.0 * t) * 0.22) * 0.55
		var sample: float = tanh((hiss + ring) * env * 1.8) * 0.85
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	return _make_wav(data)


static func _bake_part_detach_bounce_wav(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 88421

	# 3-hit metallic shear + 2 ground clatter bounces
	var hits: PackedFloat32Array = PackedFloat32Array([0.0, 0.115, 0.215])
	var amps: PackedFloat32Array = PackedFloat32Array([1.0, 0.55, 0.32])

	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var acc: float = 0.0
		for h in range(hits.size()):
			var dt: float = t - hits[h]
			if dt >= 0.0:
				var snap: float = rng.randf_range(-1.0, 1.0) * exp(-dt * 48.0) * 0.65
				var clang: float = (
					sin(TAU * 760.0 * dt) * 0.35 +
					sin(TAU * 1340.0 * dt) * 0.32 +
					sin(TAU * 2190.0 * dt) * 0.24 +
					sin(TAU * 3410.0 * dt) * 0.15
				) * exp(-dt * 18.0) * 0.65
				acc += (snap + clang) * amps[h]

		var sample: float = tanh(acc * 1.35) * 0.90
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	return _make_wav(data)


static func _make_wav(pcm_data: PackedByteArray) -> AudioStreamWAV:
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm_data
	return wav
