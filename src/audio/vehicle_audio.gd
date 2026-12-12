class_name VehicleAudio
extends Node

## Vehicle sound engine, played through the SFX bus:
## 1. Continuous engine loop with simulated 5-speed RPM & reverse gear whine
## 2. Continuous tire screech modulated by slip angle & speed
## 3. Arcade one-shots for drift toggle, whip-snap turbo flutter, and nitro boost fire
##
## Each sound first looks for a real file in assets/audio/sfx/ (slots engine_loop, tire_screech_loop,
## drift_toggle, whip_snap, boost_fire, see GameAudio). A slot without a file falls back to the baked
## procedural placeholder when synth_audio_enabled is on, and stays silent otherwise.

const SAMPLE_RATE: int = 44100

## Baked PCM buffers shared by every VehicleAudio instance. They are generated once, the first time
## a car with synth audio enabled enters the tree, instead of once per car.
static var _engine_loop_stream: AudioStreamWAV
static var _screech_loop_stream: AudioStreamWAV
static var _whip_stream: AudioStreamWAV
static var _boost_stream: AudioStreamWAV
static var _toggle_stream: AudioStreamWAV

var _engine_player: AudioStreamPlayer
var _screech_player: AudioStreamPlayer
var _sfx_player: AudioStreamPlayer

var _toggle_sound: AudioStream
var _whip_sound: AudioStream
var _boost_sound: AudioStream

var _smooth_screech_vol: float = 0.0


## Procedural placeholder for slots that have no real file in assets/audio/sfx/. Off by default.
@export var synth_audio_enabled: bool = false
## Engine and tire-screech loops. DriftCar turns these off for non-player target cars.
@export var continuous_loops_enabled: bool = true

func _ready() -> void:
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.name = "ArcadeSfxPlayer"
	_sfx_player.bus = GameAudio.BUS_SFX
	add_child(_sfx_player)
	if synth_audio_enabled:
		_bake_shared_streams()
	_toggle_sound = _resolve_sound("drift_toggle", false, _toggle_stream)
	_whip_sound = _resolve_sound("whip_snap", false, _whip_stream)
	_boost_sound = _resolve_sound("boost_fire", false, _boost_stream)
	if not continuous_loops_enabled:
		return
	var engine_sound: AudioStream = _resolve_sound("engine_loop", true, _engine_loop_stream)
	var screech_sound: AudioStream = _resolve_sound("tire_screech_loop", true, _screech_loop_stream)
	if engine_sound != null or screech_sound != null:
		_engine_player = _start_loop_player("EngineLoop", engine_sound)
		_screech_player = _start_loop_player("TireScreechLoop", screech_sound)


## Real file from assets/audio/sfx/ first, then the baked placeholder (null when synth audio is off).
func _resolve_sound(slot: String, looping: bool, placeholder: AudioStreamWAV) -> AudioStream:
	var file_stream: AudioStream = GameAudio.load_sfx_slot(slot, looping)
	if file_stream != null:
		return file_stream
	return placeholder if synth_audio_enabled else null


static func _bake_shared_streams() -> void:
	if _engine_loop_stream != null:
		return
	_engine_loop_stream = _bake_v8_engine_loop(0.5)
	_screech_loop_stream = _bake_tire_screech_loop(1.2)
	_whip_stream = _bake_whip_snap_wav(0.18)
	_boost_stream = _bake_boost_whoosh_wav(0.45)
	_toggle_stream = _bake_toggle_click_wav(0.045)


func _start_loop_player(player_name: String, stream: AudioStream) -> AudioStreamPlayer:
	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.name = player_name
	player.stream = stream
	player.volume_db = -80.0
	player.bus = GameAudio.BUS_SFX
	add_child(player)
	if stream != null:
		player.play()
	return player


func update_continuous(delta: float, speed_kmh: float, signed_speed_mps: float, slip_deg: float, grounded_wheels: int, drift_tier: int, is_boosting: bool) -> void:
	# Loop players only exist when continuous loops are enabled and at least one loop has a sound.
	if _engine_player == null:
		return
	# 1. Engine RPM & pitch modulation (5-gear sawtooth cadence + boost/tier lift)
	var gear_frac: float = fmod(speed_kmh, 52.0) / 52.0
	var rpm_norm: float = clampf(0.22 + gear_frac * 0.52 + (speed_kmh / 300.0) * 0.42 + float(drift_tier) * 0.06, 0.2, 1.55)
	if is_boosting:
		rpm_norm += 0.16
	if signed_speed_mps < -1.5:
		rpm_norm += 0.18 # Higher reverse gear whine pitch
	_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, clampf(0.65 + rpm_norm * 0.95, 0.6, 2.3), clampf(10.0 * delta, 0.0, 1.0))
	var eng_vol_db: float = lerpf(-17.0, -7.5, clampf(speed_kmh / 220.0, 0.0, 1.0))
	_engine_player.volume_db = lerpf(_engine_player.volume_db, eng_vol_db, clampf(8.0 * delta, 0.0, 1.0))

	# 2. Tire screech modulation (only when grounded >= 2 wheels, speed > 20 km/h, |slip| > 8 deg)
	var slip_abs: float = absf(slip_deg)
	var target_screech: float = 0.0
	if grounded_wheels >= 2 and speed_kmh > 20.0 and slip_abs > 8.0:
		var slip_t: float = clampf((slip_abs - 8.0) / 34.0, 0.0, 1.0)
		var spd_t: float = clampf((speed_kmh - 20.0) / 90.0, 0.25, 1.0)
		target_screech = slip_t * spd_t

	_smooth_screech_vol = lerpf(_smooth_screech_vol, target_screech, clampf(14.0 * delta, 0.0, 1.0))
	if _smooth_screech_vol <= 0.01:
		_screech_player.volume_db = -60.0
	else:
		_screech_player.volume_db = lerpf(-26.0, -5.5, _smooth_screech_vol)
		_screech_player.pitch_scale = lerpf(0.86, 1.28, clampf(slip_abs / 52.0, 0.0, 1.0))


func play_drift_toggle(entering: bool) -> void:
	if _toggle_sound == null:
		return
	_sfx_player.stream = _toggle_sound
	_sfx_player.volume_db = -8.0
	_sfx_player.pitch_scale = 1.18 if entering else 0.84
	_sfx_player.play()


func play_whip_snap() -> void:
	if _whip_sound == null:
		return
	_sfx_player.stream = _whip_sound
	_sfx_player.volume_db = -4.0
	_sfx_player.pitch_scale = randf_range(0.95, 1.10)
	_sfx_player.play()


func play_boost_fire(tier: int) -> void:
	if _boost_sound == null:
		return
	_sfx_player.stream = _boost_sound
	_sfx_player.volume_db = -3.0 if tier >= 2 else -6.0
	_sfx_player.pitch_scale = 0.92 + float(tier) * 0.12
	_sfx_player.play()


static func _bake_v8_engine_loop(duration_sec: float) -> AudioStreamWAV:
	# Integer number of cycles for 100% click-free seamless loop
	var base_freq: float = 64.0
	var n: int = int(roundf(duration_sec * base_freq)) * int(roundf(float(SAMPLE_RATE) / base_freq))
	var actual_freq: float = float(SAMPLE_RATE) / roundf(float(SAMPLE_RATE) / base_freq)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)

	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		# Deep V8 rumble harmonics (fundamental + 1.5x cross-plane growl + 2x + 3x + 4x)
		var sig: float = (
			sin(TAU * actual_freq * t) * 0.48 +
			sin(TAU * actual_freq * 1.5 * t) * 0.24 +
			sin(TAU * actual_freq * 2.0 * t) * 0.30 +
			sin(TAU * actual_freq * 3.0 * t) * 0.16 +
			sin(TAU * actual_freq * 4.0 * t) * 0.10
		)
		var sample: float = tanh(sig * 1.4) * 0.72
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	return _make_wav(data, true)


static func _bake_tire_screech_loop(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 77103

	# Band-pass filtered rubber friction noise + subtle resonant tire squeal harmonics
	var bp_y1: float = 0.0
	var bp_y2: float = 0.0
	var f0: float = 1080.0
	var q: float = 5.2
	var w0: float = TAU * f0 / float(SAMPLE_RATE)
	var alpha: float = sin(w0) / (2.0 * q)
	var a0: float = 1.0 + alpha
	var b0: float = alpha / a0
	var a1: float = (-2.0 * cos(w0)) / a0
	var a2: float = (1.0 - alpha) / a0
	var x1: float = 0.0
	var x2: float = 0.0

	var raw_samples: PackedFloat32Array = PackedFloat32Array()
	raw_samples.resize(n)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var x0: float = rng.randf_range(-1.0, 1.0)
		var y0: float = b0 * (x0 - x2) - a1 * bp_y1 - a2 * bp_y2
		x2 = x1
		x1 = x0
		bp_y2 = bp_y1
		bp_y1 = y0

		# Add subtle organic pitch-wobble rubber squeal tone
		var wobble: float = sin(TAU * 6.5 * t) * 18.0
		var squeal: float = sin(TAU * (980.0 + wobble) * t) * 0.22 + sin(TAU * (1490.0 + wobble * 1.4) * t) * 0.14
		raw_samples[i] = tanh((y0 * 4.2 + squeal) * 1.1) * 0.78

	# Crossfade last 1500 samples into first 1500 samples for seamless looping
	var fade_len: int = mini(1500, n / 6)
	for i in range(fade_len):
		var k: float = float(i) / float(fade_len)
		raw_samples[i] = lerpf(raw_samples[n - fade_len + i], raw_samples[i], k)

	for i in range(n):
		var s16: int = int(roundf(clampf(raw_samples[i], -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	return _make_wav(data, true)


static func _bake_whip_snap_wav(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 31907

	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.22)
		var hiss: float = (white - lp) * exp(-t * 20.0) * 0.85
		var pop: float = sin(TAU * (160.0 * exp(-t * 24.0)) * t) * exp(-t * 36.0) * 0.55
		var sample: float = tanh((hiss + pop) * 1.5) * 0.85
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_wav(data, false)


static func _bake_boost_whoosh_wav(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 55109

	var lp: float = 0.0
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var env: float = clampf(t / 0.03, 0.0, 1.0) * exp(-t * 6.5)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, white, 0.14)
		var jet: float = (lp * 1.6 + white * 0.25) * env
		var punch: float = sin(TAU * (92.0 + 110.0 * exp(-t * 14.0)) * t) * exp(-t * 9.0) * 0.65
		var sample: float = tanh((jet + punch) * 1.45) * 0.88
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_wav(data, false)


static func _bake_toggle_click_wav(duration_sec: float) -> AudioStreamWAV:
	var n: int = int(SAMPLE_RATE * duration_sec)
	var data: PackedByteArray = PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		var t: float = float(i) / float(SAMPLE_RATE)
		var sample: float = sin(TAU * (640.0 + t * 3200.0) * t) * exp(-t * 65.0) * 0.70
		var s16: int = int(roundf(clampf(sample, -1.0, 1.0) * 32767.0))
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_wav(data, false)


static func _make_wav(pcm_data: PackedByteArray, looping: bool) -> AudioStreamWAV:
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = pcm_data
	if looping:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = pcm_data.size() / 2
	return wav
