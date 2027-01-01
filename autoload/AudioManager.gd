extends Node
## Pre-warmed zero-allocation audio pool with synthesized 16-bit mono placeholder SFX.
## Accepts either a StringName placeholder key OR a real AudioStream so Milestone 3
## Lyria 3 / layered weapon SFX swap in with zero gameplay code changes.
## Must never reference res://modes/.

const POOL_2D_COUNT: int = 12
const POOL_3D_COUNT: int = 24
const MIX_RATE: int = 22050

var _players_2d: Array[AudioStreamPlayer] = []
var _idx_2d: int = 0
var _players_3d: Array[AudioStreamPlayer3D] = []
var _idx_3d: int = 0
var _placeholder_sfx: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 20121113
	_build_placeholder_sfx()
	_allocate_pools()


func _allocate_pools() -> void:
	for i: int in POOL_2D_COUNT:
		var p := AudioStreamPlayer.new()
		p.name = "SFX2D_%02d" % i
		add_child(p)
		_players_2d.append(p)

	for i: int in POOL_3D_COUNT:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "SFX3D_%02d" % i
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.max_distance = 35.0
		p3.unit_size = 5.0
		add_child(p3)
		_players_3d.append(p3)


func play_2d(key_or_stream: Variant, volume_db: float = 0.0, pitch_scale: float = 1.0) -> void:
	var stream: AudioStream = _resolve_stream(key_or_stream)
	if stream == null or _players_2d.is_empty():
		return
	var player: AudioStreamPlayer = _players_2d[_idx_2d]
	_idx_2d = (_idx_2d + 1) % _players_2d.size()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	player.play()


func play_3d(key_or_stream: Variant, world_pos: Vector3, volume_db: float = 0.0, pitch_scale: float = 1.0, max_distance: float = 35.0) -> void:
	var stream: AudioStream = _resolve_stream(key_or_stream)
	if stream == null or _players_3d.is_empty():
		return
	var player: AudioStreamPlayer3D = _players_3d[_idx_3d]
	_idx_3d = (_idx_3d + 1) % _players_3d.size()
	player.global_position = world_pos
	player.max_distance = max_distance
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch_scale
	player.play()


func _resolve_stream(key_or_stream: Variant) -> AudioStream:
	if key_or_stream is AudioStream:
		return key_or_stream
	if key_or_stream is StringName or key_or_stream is String:
		var key := StringName(key_or_stream)
		if _placeholder_sfx.has(key):
			return _placeholder_sfx[key]
	return null


func _build_placeholder_sfx() -> void:
	_placeholder_sfx[&"pistol_shot"] = _synth_gunshot(0.16, 175.0, 58.0, 0.72, 22.0)
	_placeholder_sfx[&"smg_shot"] = _synth_gunshot(0.11, 240.0, 82.0, 0.68, 30.0)
	_placeholder_sfx[&"dry_fire"] = _synth_tone_burst(0.04, 1400.0, 900.0, 0.35, 55.0)
	_placeholder_sfx[&"reload_start"] = _synth_tone_burst(0.07, 620.0, 340.0, 0.32, 26.0)
	_placeholder_sfx[&"reload_done"] = _synth_double_click(0.11, 880.0, 1320.0, 0.42)
	_placeholder_sfx[&"melee_swing"] = _synth_noise_decay(0.14, 0.32, 16.0, 0.35)
	_placeholder_sfx[&"melee_hit"] = _synth_gunshot(0.12, 140.0, 48.0, 0.65, 28.0)
	_placeholder_sfx[&"hitmarker"] = _synth_tone_burst(0.045, 2200.0, 1500.0, 0.32, 65.0)
	_placeholder_sfx[&"headshot_ding"] = _synth_double_click(0.14, 1760.0, 2340.0, 0.45)
	_placeholder_sfx[&"player_hurt"] = _synth_gunshot(0.22, 110.0, 40.0, 0.68, 13.0)
	_placeholder_sfx[&"lava_sizzle"] = _synth_noise_decay(0.28, 0.38, 8.0, 0.85)
	_placeholder_sfx[&"buy_confirm"] = _synth_double_click(0.22, 740.0, 1108.0, 0.45)
	_placeholder_sfx[&"buy_deny"] = _synth_tone_burst(0.16, 200.0, 150.0, 0.38, 12.0)
	_placeholder_sfx[&"round_start"] = _synth_round_horn(0.95)
	_placeholder_sfx[&"zombie_attack"] = _synth_gunshot(0.18, 135.0, 52.0, 0.55, 16.0)
	_placeholder_sfx[&"zombie_death"] = _synth_tone_burst(0.32, 190.0, 58.0, 0.42, 6.5)
	_placeholder_sfx[&"health_heartbeat"] = _synth_heartbeat(0.34)
	_placeholder_sfx[&"health_regen_start"] = _synth_breath_chime(0.42)
	_placeholder_sfx[&"health_regen_full"] = _synth_double_click(0.18, 523.25, 783.99, 0.28)
	_placeholder_sfx[&"door_open"] = _synth_gunshot(0.45, 95.0, 34.0, 0.60, 5.5)
	_placeholder_sfx[&"plank_tear"] = _synth_gunshot(0.16, 320.0, 110.0, 0.78, 22.0)
	_placeholder_sfx[&"plank_repair"] = _synth_double_click(0.16, 260.0, 390.0, 0.48)
	_placeholder_sfx[&"power_on"] = _synth_power_on(0.85)
	_placeholder_sfx[&"rifle_shot"] = _synth_gunshot(0.22, 165.0, 48.0, 0.74, 17.0)
	_placeholder_sfx[&"shotgun_shot"] = _synth_gunshot(0.28, 120.0, 34.0, 0.85, 11.5)
	_placeholder_sfx[&"ar_shot"] = _synth_gunshot(0.15, 200.0, 68.0, 0.72, 24.0)
	_placeholder_sfx[&"lmg_shot"] = _synth_gunshot(0.19, 145.0, 44.0, 0.76, 19.0)
	_placeholder_sfx[&"revolver_shot"] = _synth_gunshot(0.26, 130.0, 38.0, 0.70, 13.0)
	_placeholder_sfx[&"ray_gun_shot"] = _synth_laser_pew(0.20, 1480.0, 220.0)
	_placeholder_sfx[&"pap_shot"] = _synth_pap_shot(0.18)
	_placeholder_sfx[&"shell_insert"] = _synth_double_click(0.08, 920.0, 1420.0, 0.30)
	_placeholder_sfx[&"frag_pin"] = _synth_tone_burst(0.09, 1900.0, 1100.0, 0.34, 38.0)
	_placeholder_sfx[&"frag_bounce"] = _synth_tone_burst(0.06, 480.0, 220.0, 0.36, 42.0)
	_placeholder_sfx[&"explosion"] = _synth_explosion(0.58)
	_placeholder_sfx[&"box_jingle"] = _synth_arpeggio(1.2, [523.25, 659.25, 783.99, 1046.5, 783.99, 659.25])
	_placeholder_sfx[&"box_teddy"] = _synth_arpeggio(0.9, [311.13, 277.18, 246.94, 196.0])
	_placeholder_sfx[&"pap_upgrade"] = _synth_arpeggio(1.1, [261.63, 392.0, 523.25, 659.25, 783.99, 1046.5])
	_placeholder_sfx[&"perk_jugg"] = _synth_arpeggio(0.85, [293.66, 369.99, 440.0, 587.33])
	_placeholder_sfx[&"perk_revive"] = _synth_arpeggio(0.85, [329.63, 415.30, 493.88, 659.25])
	_placeholder_sfx[&"perk_speed"] = _synth_arpeggio(0.70, [392.0, 493.88, 587.33, 783.99, 987.77])
	_placeholder_sfx[&"perk_dtap"] = _synth_arpeggio(0.78, [349.23, 440.0, 523.25, 698.46])
	_placeholder_sfx[&"powerup_spawn"] = _synth_arpeggio(0.45, [659.25, 987.77, 1318.51])
	_placeholder_sfx[&"powerup_pickup"] = _synth_arpeggio(0.55, [523.25, 659.25, 783.99, 1046.5])
	_placeholder_sfx[&"nuke_boom"] = _synth_explosion(1.25)
	_placeholder_sfx[&"player_down"] = _synth_arpeggio(0.80, [293.66, 246.94, 207.65, 164.81])
	_placeholder_sfx[&"player_revive"] = _synth_arpeggio(0.75, [261.63, 329.63, 392.0, 523.25])


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	pcm.resize(samples.size() * 2)
	for i: int in samples.size():
		var s: float = clampf(samples[i], -1.0, 1.0)
		var v: int = int(round(s * 32767.0))
		pcm.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = pcm
	return wav


func _synth_gunshot(duration: float, f_start: float, f_end: float, noise_mix: float, decay: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		var freq: float = lerpf(f_start, f_end, u)
		phase += TAU * freq / float(MIX_RATE)
		var env: float = exp(-decay * t)
		var body: float = sin(phase) * (1.0 - noise_mix)
		var noise: float = _rng.randf_range(-1.0, 1.0) * noise_mix
		samples[i] = (body + noise) * env * 0.85
	return _make_wav(samples)


func _synth_tone_burst(duration: float, f_start: float, f_end: float, amp: float, decay: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		var freq: float = lerpf(f_start, f_end, u)
		phase += TAU * freq / float(MIX_RATE)
		samples[i] = sin(phase) * exp(-decay * t) * amp
	return _make_wav(samples)


func _synth_double_click(duration: float, f1: float, f2: float, amp: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var half: int = count / 2
	var phase: float = 0.0
	for i: int in count:
		var t_local: float = float(i if i < half else i - half) / float(MIX_RATE)
		var freq: float = f1 if i < half else f2
		phase += TAU * freq / float(MIX_RATE)
		samples[i] = sin(phase) * exp(-32.0 * t_local) * amp
	return _make_wav(samples)


func _synth_noise_decay(duration: float, amp: float, decay: float, smoothness: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var prev: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var n: float = _rng.randf_range(-1.0, 1.0)
		prev = lerpf(prev, n, smoothness)
		samples[i] = prev * exp(-decay * t) * amp
	return _make_wav(samples)


func _synth_round_horn(duration: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var p1: float = 0.0
	var p2: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var attack: float = clampf(t / 0.14, 0.0, 1.0)
		var release: float = exp(-2.4 * maxf(t - 0.14, 0.0))
		p1 += TAU * 92.5 / float(MIX_RATE)
		p2 += TAU * 138.6 / float(MIX_RATE)
		var tone: float = sin(p1) * 0.55 + sin(p2) * 0.35 + sin(p1 * 2.0) * 0.10
		samples[i] = tone * attack * release * 0.5
	return _make_wav(samples)


func _synth_heartbeat(duration: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var p1: float = 0.0
	var p2: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		p1 += TAU * 58.0 / float(MIX_RATE)
		p2 += TAU * 48.0 / float(MIX_RATE)
		var lub: float = sin(p1) * exp(-28.0 * t) * 0.72
		var dub_t: float = t - 0.14
		var dub: float = 0.0
		if dub_t >= 0.0:
			dub = sin(p2) * exp(-30.0 * dub_t) * 0.52
		samples[i] = lub + dub
	return _make_wav(samples)


func _synth_breath_chime(duration: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	var prev_n: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		var freq: float = lerpf(260.0, 440.0, u)
		phase += TAU * freq / float(MIX_RATE)
		var env: float = sin(u * PI)
		var n: float = _rng.randf_range(-1.0, 1.0)
		prev_n = lerpf(prev_n, n, 0.14)
		var breath: float = prev_n * 0.28 * env
		var tone: float = sin(phase) * 0.16 * env
		samples[i] = breath + tone
	return _make_wav(samples)


func _synth_power_on(duration: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		var clunk: float = 0.0
		if t < 0.09:
			clunk = (_rng.randf_range(-1.0, 1.0) * 0.65 + sin(TAU * 110.0 * t) * 0.35) * exp(-32.0 * t)
		var hum_freq: float = lerpf(60.0, 180.0, clampf((t - 0.06) / 0.72, 0.0, 1.0))
		phase += TAU * hum_freq / float(MIX_RATE)
		var hum_env: float = clampf((t - 0.04) / 0.12, 0.0, 1.0) * (1.0 - maxf((u - 0.75) / 0.25, 0.0))
		var hum: float = (sin(phase) * 0.42 + sin(phase * 2.0) * 0.16) * hum_env
		samples[i] = clunk * 0.55 + hum
	return _make_wav(samples)


func _synth_laser_pew(duration: float, f_start: float, f_end: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		var freq: float = lerpf(f_start, f_end, pow(u, 0.55))
		phase += TAU * freq / float(MIX_RATE)
		var env: float = exp(-12.0 * t)
		samples[i] = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.25) * env * 0.72
	return _make_wav(samples)


func _synth_pap_shot(duration: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var p1: float = 0.0
	var p2: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		p1 += TAU * lerpf(1180.0, 290.0, u) / float(MIX_RATE)
		p2 += TAU * lerpf(1760.0, 440.0, u) / float(MIX_RATE)
		var env: float = exp(-16.0 * t)
		samples[i] = (sin(p1) * 0.45 + sin(p2) * 0.35 + _rng.randf_range(-1.0, 1.0) * 0.20) * env * 0.62
	return _make_wav(samples)


func _synth_explosion(duration: float) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase: float = 0.0
	var prev_n: float = 0.0
	for i: int in count:
		var t: float = float(i) / float(MIX_RATE)
		var u: float = float(i) / float(max(count, 1))
		phase += TAU * lerpf(92.0, 26.0, u) / float(MIX_RATE)
		var n: float = _rng.randf_range(-1.0, 1.0)
		prev_n = lerpf(prev_n, n, 0.28)
		var env: float = exp(-5.2 * t)
		samples[i] = clampf((prev_n * 0.72 + sin(phase) * 0.48) * env, -1.0, 1.0)
	return _make_wav(samples)


func _synth_arpeggio(duration: float, notes: Array) -> AudioStreamWAV:
	var count: int = int(round(duration * float(MIX_RATE)))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var n_count: int = max(notes.size(), 1)
	var step_len: int = max(count / n_count, 1)
	var phase: float = 0.0
	for i: int in count:
		var idx: int = mini(i / step_len, n_count - 1)
		var local_t: float = float(i % step_len) / float(MIX_RATE)
		var freq: float = float(notes[idx])
		phase += TAU * freq / float(MIX_RATE)
		var env: float = exp(-6.5 * local_t) * clampf(local_t / 0.008, 0.0, 1.0)
		samples[i] = (sin(phase) * 0.65 + sin(phase * 2.0) * 0.22) * env * 0.42
	return _make_wav(samples)
