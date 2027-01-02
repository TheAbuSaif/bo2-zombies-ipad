extends Node
## Mode-agnostic audio manager with pooled 2D/3D voices, bus routing
## (Master w/ -1 dB limiter -> SFX, Music, Ambience, UI), disk-streamed .ogg
## music/jingles/ambience, Freesound CC0 .wav combat/foley SFX, 44.1 kHz
## procedural sci-fi/UI synthesis, and external ElevenLabs vocal drop-in hooks.
## Must never reference res://modes/.

const SAMPLE_RATE: int = 44100
const POOL_2D_SFX_SIZE: int = 16
const POOL_2D_UI_SIZE: int = 6
const POOL_3D_SFX_SIZE: int = 20
const POOL_3D_MUSIC_SIZE: int = 4

const SFX_DIR: String = "res://assets/audio/sfx/"
const MUSIC_DIR: String = "res://assets/audio/music/"
const AMBIENCE_PATH: String = "res://assets/audio/ambience/town_volcanic_loop.ogg"

var _streams: Dictionary = {}
var _music_streams: Dictionary = {}
var _step_asphalt_streams: Array[AudioStream] = []
var _step_wood_streams: Array[AudioStream] = []
var _vocal_banks: Dictionary = {}

var _pool_2d_sfx: Array[AudioStreamPlayer] = []
var _pool_2d_ui: Array[AudioStreamPlayer] = []
var _pool_3d_sfx: Array[AudioStreamPlayer3D] = []
var _pool_3d_music: Array[AudioStreamPlayer3D] = []
var _music_player_a: AudioStreamPlayer = null
var _music_player_b: AudioStreamPlayer = null
var _ambience_player: AudioStreamPlayer = null

var _cursor_2d_sfx: int = 0
var _cursor_2d_ui: int = 0
var _cursor_3d_sfx: int = 0
var _cursor_3d_music: int = 0
var _music_toggle: bool = false
var _ambience_should_loop: bool = false
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_allocate_pools()
	_build_procedural_library()
	_load_external_sfx_assets()
	_load_music_assets()
	_load_external_vocal_hooks()
	GameSettings.apply_audio_volumes()


func _allocate_pools() -> void:
	for i: int in POOL_2D_SFX_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx2D_%02d" % i
		p.bus = &"SFX"
		add_child(p)
		_pool_2d_sfx.append(p)

	for i: int in POOL_2D_UI_SIZE:
		var p := AudioStreamPlayer.new()
		p.name = "Ui2D_%02d" % i
		p.bus = &"UI"
		add_child(p)
		_pool_2d_ui.append(p)

	for i: int in POOL_3D_SFX_SIZE:
		var p3 := AudioStreamPlayer3D.new()
		p3.name = "Sfx3D_%02d" % i
		p3.bus = &"SFX"
		p3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p3.unit_size = 9.0
		p3.max_distance = 46.0
		add_child(p3)
		_pool_3d_sfx.append(p3)

	for i: int in POOL_3D_MUSIC_SIZE:
		var m3 := AudioStreamPlayer3D.new()
		m3.name = "Music3D_%02d" % i
		m3.bus = &"Music"
		m3.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		m3.unit_size = 7.5
		m3.max_distance = 36.0
		add_child(m3)
		_pool_3d_music.append(m3)

	_music_player_a = AudioStreamPlayer.new()
	_music_player_a.name = "MusicMainA"
	_music_player_a.bus = &"Music"
	add_child(_music_player_a)

	_music_player_b = AudioStreamPlayer.new()
	_music_player_b.name = "MusicMainB"
	_music_player_b.bus = &"Music"
	add_child(_music_player_b)

	_ambience_player = AudioStreamPlayer.new()
	_ambience_player.name = "AmbienceLoop"
	_ambience_player.bus = &"Ambience"
	_ambience_player.finished.connect(_on_ambience_finished)
	add_child(_ambience_player)


func _on_ambience_finished() -> void:
	if _ambience_should_loop and _ambience_player != null and _ambience_player.stream != null:
		_ambience_player.play()


func get_stream(key: StringName) -> AudioStream:
	if _streams.has(key):
		return _streams[key] as AudioStream
	if _music_streams.has(key):
		return _music_streams[key] as AudioStream
	return null


func play_2d(
		key_or_stream: Variant,
		volume_db: float = -6.0,
		pitch_scale: float = 1.0,
		bus_override: StringName = &""
) -> void:
	var stream: AudioStream = _resolve_stream(key_or_stream)
	if stream == null:
		return

	var target_bus: StringName = bus_override
	if target_bus.is_empty():
		if key_or_stream is StringName and _is_music_key(key_or_stream as StringName):
			play_music(key_or_stream, volume_db, true)
			return
		if key_or_stream is StringName and _is_ui_key(key_or_stream as StringName):
			target_bus = &"UI"
		else:
			target_bus = &"SFX"

	if target_bus == &"Music":
		play_music(stream, volume_db, true)
		return
	if target_bus == &"UI":
		var ui_p: AudioStreamPlayer = _pool_2d_ui[_cursor_2d_ui]
		_cursor_2d_ui = (_cursor_2d_ui + 1) % POOL_2D_UI_SIZE
		ui_p.stream = stream
		ui_p.volume_db = volume_db
		ui_p.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
		ui_p.play()
		return

	var p: AudioStreamPlayer = _pool_2d_sfx[_cursor_2d_sfx]
	_cursor_2d_sfx = (_cursor_2d_sfx + 1) % POOL_2D_SFX_SIZE
	p.bus = target_bus
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
	p.play()


func play_ui(key_or_stream: Variant, volume_db: float = -7.0, pitch_scale: float = 1.0) -> void:
	play_2d(key_or_stream, volume_db, pitch_scale, &"UI")


func play_3d(
		key_or_stream: Variant,
		world_pos: Vector3,
		volume_db: float = -4.0,
		pitch_scale: float = 1.0,
		max_dist: float = 36.0,
		bus_override: StringName = &""
) -> void:
	var stream: AudioStream = _resolve_stream(key_or_stream)
	if stream == null:
		return

	var is_music: bool = (
		bus_override == &"Music"
		or (bus_override.is_empty() and key_or_stream is StringName and _is_music_key(key_or_stream as StringName))
	)
	if is_music:
		play_music_3d(stream, world_pos, volume_db, max_dist)
		return

	var p3: AudioStreamPlayer3D = _pool_3d_sfx[_cursor_3d_sfx]
	_cursor_3d_sfx = (_cursor_3d_sfx + 1) % POOL_3D_SFX_SIZE
	p3.bus = bus_override if not bus_override.is_empty() else &"SFX"
	p3.global_position = world_pos
	p3.max_distance = max_dist
	p3.stream = stream
	p3.volume_db = volume_db
	p3.pitch_scale = clampf(pitch_scale, 0.5, 2.0)
	p3.play()


func play_music(key_or_stream: Variant, volume_db: float = -4.0, allow_overlap: bool = false) -> void:
	var stream: AudioStream = _resolve_stream(key_or_stream)
	if stream == null:
		return
	if not allow_overlap:
		if _music_player_a != null:
			_music_player_a.stop()
		if _music_player_b != null:
			_music_player_b.stop()
		_music_player_a.stream = stream
		_music_player_a.volume_db = volume_db
		_music_player_a.pitch_scale = 1.0
		_music_player_a.play()
		return

	_music_toggle = not _music_toggle
	var player: AudioStreamPlayer = _music_player_a if _music_toggle else _music_player_b
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = 1.0
	player.play()


func play_music_3d(
		key_or_stream: Variant,
		world_pos: Vector3,
		volume_db: float = -2.5,
		max_dist: float = 34.0
) -> void:
	var stream: AudioStream = _resolve_stream(key_or_stream)
	if stream == null:
		return
	var m3: AudioStreamPlayer3D = _pool_3d_music[_cursor_3d_music]
	_cursor_3d_music = (_cursor_3d_music + 1) % POOL_3D_MUSIC_SIZE
	m3.global_position = world_pos
	m3.max_distance = max_dist
	m3.stream = stream
	m3.volume_db = volume_db
	m3.pitch_scale = 1.0
	m3.play()


func stop_all_music() -> void:
	if _music_player_a != null:
		_music_player_a.stop()
	if _music_player_b != null:
		_music_player_b.stop()
	for m3: AudioStreamPlayer3D in _pool_3d_music:
		m3.stop()


func start_ambience(stream_path: String = AMBIENCE_PATH, volume_db: float = -7.5) -> void:
	if _ambience_player == null:
		return
	var stream: AudioStream = null
	if ResourceLoader.exists(stream_path):
		stream = load(stream_path) as AudioStream
	if stream == null:
		stream = _streams.get(&"ambience_fallback", null) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_ambience_should_loop = true
	if _ambience_player.playing and _ambience_player.stream == stream:
		_ambience_player.volume_db = volume_db
		return
	_ambience_player.stream = stream
	_ambience_player.volume_db = volume_db
	_ambience_player.play()


func stop_ambience() -> void:
	_ambience_should_loop = false
	if _ambience_player != null:
		_ambience_player.stop()


func play_footstep(is_wood: bool, is_sprinting: bool = false) -> void:
	var bank: Array[AudioStream] = _step_wood_streams if is_wood else _step_asphalt_streams
	if bank.is_empty():
		bank = _step_asphalt_streams
	if bank.is_empty():
		return
	var s: AudioStream = bank[_rng.randi() % bank.size()]
	var vol: float = -10.5 if is_sprinting else -14.5
	var pitch: float = _rng.randf_range(0.94, 1.08) if is_sprinting else _rng.randf_range(0.88, 1.02)
	play_2d(s, vol, pitch, &"SFX")


func play_zombie_vocal(kind: StringName, world_pos: Vector3, volume_db: float = -2.5) -> void:
	var key: StringName = &"zombie_%s" % String(kind)
	var bank: Variant = _vocal_banks.get(key, null)
	if bank is Array and not (bank as Array).is_empty():
		var arr: Array = bank as Array
		var s: AudioStream = arr[_rng.randi() % arr.size()] as AudioStream
		play_3d(s, world_pos, volume_db, _rng.randf_range(0.90, 1.10), 38.0, &"SFX")
		return
	play_3d(key, world_pos, volume_db, _rng.randf_range(0.85, 1.14), 38.0, &"SFX")


func play_announcer(kind: StringName, volume_db: float = -0.5, delay_sec: float = 0.16) -> void:
	var key: StringName = &"announcer_%s" % String(kind)
	var stream_to_play: Variant = null
	var bank: Variant = _vocal_banks.get(key, null)
	if bank is Array and not (bank as Array).is_empty():
		stream_to_play = (bank as Array)[0]
	elif _streams.has(key):
		stream_to_play = key
	if stream_to_play == null:
		return
	if delay_sec > 0.001 and is_inside_tree():
		var t: SceneTreeTimer = get_tree().create_timer(delay_sec, false)
		t.timeout.connect(func() -> void:
			play_2d(stream_to_play, volume_db, 1.0, &"SFX")
		)
	else:
		play_2d(stream_to_play, volume_db, 1.0, &"SFX")


func _resolve_stream(key_or_stream: Variant) -> AudioStream:
	if key_or_stream is AudioStream:
		return key_or_stream as AudioStream
	if key_or_stream is StringName or key_or_stream is String:
		var k: StringName = key_or_stream as StringName if key_or_stream is StringName else StringName(key_or_stream as String)
		var bank: Variant = _vocal_banks.get(k, null)
		if bank is Array and not (bank as Array).is_empty():
			var arr: Array = bank as Array
			return arr[_rng.randi() % arr.size()] as AudioStream
		if _streams.has(k):
			return _streams[k] as AudioStream
		if _music_streams.has(k):
			return _music_streams[k] as AudioStream
	return null


func _is_music_key(key: StringName) -> bool:
	return _music_streams.has(key)


func _is_ui_key(key: StringName) -> bool:
	match key:
		&"sfx_points_tick", &"points_tick", &"hit_confirm", &"buy_deny", \
		&"health_heartbeat", &"health_regen_start", &"health_regen_full", \
		&"ui_hover", &"ui_click":
			return true
		_:
			return false


# =============================================================================
# External Asset Loaders (Freesound .wav, Lyria .ogg, Optional ElevenLabs .wav)
# =============================================================================

func _load_wav(filename: String) -> AudioStream:
	var path: String = SFX_DIR + filename
	if ResourceLoader.exists(path):
		return load(path) as AudioStream
	return null


func _register_external_sfx(filename: String, aliases: Array[StringName]) -> AudioStream:
	var s: AudioStream = _load_wav(filename)
	if s == null:
		return null
	for k: StringName in aliases:
		_streams[k] = s
	return s


func _load_external_sfx_assets() -> void:
	# Weapons (single-shot bangs + shell clink)
	_register_external_sfx("sfx_m1911.wav", [&"sfx_m1911", &"m1911", &"pistol_shot"])
	_register_external_sfx("sfx_python.wav", [&"sfx_python", &"python", &"python_shot", &"revolver_shot"])
	_register_external_sfx("sfx_olympia.wav", [&"sfx_olympia", &"olympia", &"shotgun_shot"])
	_register_external_sfx("sfx_mp5.wav", [&"sfx_mp5", &"mp5", &"smg_shot"])
	_register_external_sfx("sfx_m14.wav", [&"sfx_m14", &"m14", &"rifle_shot"])
	_register_external_sfx("sfx_galil.wav", [&"sfx_galil", &"galil", &"galil_shot", &"ar_shot"])
	_register_external_sfx("sfx_hamr.wav", [&"sfx_hamr", &"hamr", &"lmg_shot"])
	_register_external_sfx("sfx_shell_clink.wav", [&"sfx_shell_clink", &"shell_clink"])

	# Reloads & Handling
	_register_external_sfx("sfx_mag_out.wav", [&"sfx_mag_out", &"mag_out", &"reload_start"])
	_register_external_sfx("sfx_mag_in.wav", [&"sfx_mag_in", &"mag_in"])
	_register_external_sfx("sfx_bolt_rack.wav", [&"sfx_bolt_rack", &"bolt_rack", &"reload_done"])
	_register_external_sfx("sfx_shell_load.wav", [&"sfx_shell_load", &"shell_load", &"shell_insert"])
	_register_external_sfx("sfx_weapon_swap.wav", [&"sfx_weapon_swap", &"weapon_swap"])

	# Explosives & Combat
	_register_external_sfx("sfx_frag_pin.wav", [&"sfx_frag_pin", &"frag_pin"])
	_register_external_sfx("sfx_frag_bounce.wav", [&"sfx_frag_bounce", &"frag_bounce"])
	_register_external_sfx("sfx_frag_explode.wav", [&"sfx_frag_explode", &"frag_explode", &"explosion"])
	_register_external_sfx("sfx_nuke_boom.wav", [&"sfx_nuke_boom", &"nuke_boom"])
	_register_external_sfx("sfx_knife_swipe.wav", [&"sfx_knife_swipe", &"knife_swipe", &"melee_swing"])
	_register_external_sfx("sfx_knife_hit.wav", [&"sfx_knife_hit", &"knife_hit", &"melee_hit"])
	_register_external_sfx("sfx_headshot_crunch.wav", [&"sfx_headshot_crunch", &"headshot_crunch", &"hit_headshot"])

	# World & Movement
	_step_asphalt_streams.clear()
	for i: int in [1, 2, 3]:
		var fname: String = "sfx_step_asphalt_%02d.wav" % i
		var s: AudioStream = _register_external_sfx(fname, [StringName("sfx_step_asphalt_%02d" % i)])
		if s != null:
			_step_asphalt_streams.append(s)

	_step_wood_streams.clear()
	for i: int in [1, 2, 3]:
		var fname: String = "sfx_step_wood_%02d.wav" % i
		var s: AudioStream = _register_external_sfx(fname, [StringName("sfx_step_wood_%02d" % i)])
		if s != null:
			_step_wood_streams.append(s)

	_register_external_sfx("sfx_fall_thud.wav", [&"sfx_fall_thud", &"fall_thud"])
	_register_external_sfx("sfx_lava_sizzle.wav", [&"sfx_lava_sizzle", &"lava_sizzle"])

	# Barricades & Machines
	_register_external_sfx("sfx_plank_repair.wav", [&"sfx_plank_repair", &"plank_repair"])
	_register_external_sfx("sfx_plank_tear.wav", [&"sfx_plank_tear", &"plank_tear"])
	_register_external_sfx("sfx_buy_chaching.wav", [&"sfx_buy_chaching", &"buy_chaching", &"buy_confirm"])
	_register_external_sfx("sfx_door_clear.wav", [&"sfx_door_clear", &"door_clear", &"door_open"])
	_register_external_sfx("sfx_box_open.wav", [&"sfx_box_open", &"box_open"])
	_register_external_sfx("sfx_box_close.wav", [&"sfx_box_close", &"box_close"])
	_register_external_sfx("sfx_perk_drink.wav", [&"sfx_perk_drink", &"perk_drink", &"perk_buy"])


func _load_music_assets() -> void:
	var mapping: Dictionary = {
		"round_start.ogg": [&"round_start"],
		"round_end.ogg": [&"round_end"],
		"perk_juggernog.ogg": [&"perk_juggernog", &"perk_jugg"],
		"perk_speed_cola.ogg": [&"perk_speed_cola", &"perk_speed"],
		"perk_double_tap.ogg": [&"perk_double_tap", &"perk_dtap"],
		"perk_quick_revive.ogg": [&"perk_quick_revive", &"perk_revive"],
		"mystery_box_jingle.ogg": [&"mystery_box_jingle", &"box_jingle"],
		"pack_a_punch_jingle.ogg": [&"pack_a_punch_jingle", &"pap_upgrade"],
		"game_over.ogg": [&"game_over"],
	}
	for fname: String in mapping.keys():
		var full: String = MUSIC_DIR + fname
		if ResourceLoader.exists(full):
			var stream: AudioStream = load(full) as AudioStream
			if stream != null:
				if stream is AudioStreamOggVorbis:
					(stream as AudioStreamOggVorbis).loop = false
				for alias: StringName in mapping[fname]:
					_music_streams[alias] = stream


func _load_external_vocal_hooks() -> void:
	# Auto-detect drop-in ElevenLabs / custom zombie & announcer WAV clips in assets/audio/sfx/.
	# Falls back seamlessly to procedural vocal synthesis until files are placed there.
	_scan_vocal_group(&"zombie_groan", ["zombie_groan.wav", "zombie_groan_01.wav", "zombie_groan_02.wav", "zombie_groan_03.wav"])
	_scan_vocal_group(&"zombie_attack", ["zombie_attack.wav", "zombie_attack_01.wav", "zombie_attack_02.wav", "zombie_attack_03.wav"])
	_scan_vocal_group(&"zombie_death", ["zombie_death.wav", "zombie_death_01.wav", "zombie_death_02.wav", "zombie_death_03.wav"])
	_scan_vocal_group(&"player_hurt", ["sfx_player_hurt_01.wav", "sfx_player_hurt_02.wav", "sfx_player_hurt_03.wav"])
	_scan_vocal_group(&"announcer_max_ammo", ["announcer_max_ammo.wav"])
	_scan_vocal_group(&"announcer_insta_kill", ["announcer_insta_kill.wav"])
	_scan_vocal_group(&"announcer_double_points", ["announcer_double_points.wav"])
	_scan_vocal_group(&"announcer_nuke", ["announcer_nuke.wav"])
	_scan_vocal_group(&"announcer_carpenter", ["announcer_carpenter.wav"])
	_scan_vocal_group(&"announcer_fire_sale", ["announcer_fire_sale.wav"])
	_scan_vocal_group(&"announcer_box_teddy", ["announcer_box_teddy.wav"])


func _scan_vocal_group(group_key: StringName, filenames: Array[String]) -> void:
	var loaded: Array[AudioStream] = []
	for fname: String in filenames:
		var s: AudioStream = _load_wav(fname)
		if s != null:
			loaded.append(s)
	if not loaded.is_empty():
		_vocal_banks[group_key] = loaded


# =============================================================================
# Part 3: Procedural 44.1 kHz 16-bit PCM Synthesis
# =============================================================================

func _build_procedural_library() -> void:
	# 1. Pack-a-Punch harmonic laser-pew layer (0.18s, 1400 -> 220 Hz sine+triangle + 35 Hz ring-mod)
	var pap_layer: AudioStreamWAV = _synth_pap_layer()
	_streams[&"sfx_pap_layer"] = pap_layer
	_streams[&"pap_shot"] = pap_layer

	# 2. Power-Up 3D floating loop (seamless 2.0s: 110 Hz + 113.5 Hz dual-sine + 0.5 Hz LFO)
	var pu_hum: AudioStreamWAV = _synth_powerup_hum()
	_streams[&"sfx_powerup_hum"] = pu_hum
	_streams[&"powerup_hum"] = pu_hum

	# 3. Ray Gun retro sci-fi plasma pew (0.22s FM 1800 -> 160 Hz) + fizzy filtered-noise splash (0.35s)
	var rg_fire: AudioStreamWAV = _synth_raygun_fire()
	_streams[&"sfx_raygun_fire"] = rg_fire
	_streams[&"ray_gun_shot"] = rg_fire

	var rg_splash: AudioStreamWAV = _synth_raygun_splash()
	_streams[&"sfx_raygun_splash"] = rg_splash
	_streams[&"ray_gun_splash"] = rg_splash

	# 4. Power-up pickup chime (0.4s minor-to-major swell) & dry mechanical points tick
	var pu_pickup: AudioStreamWAV = _synth_powerup_pickup()
	_streams[&"sfx_powerup_pickup"] = pu_pickup
	_streams[&"powerup_pickup"] = pu_pickup
	_streams[&"powerup_spawn"] = _synth_powerup_spawn()

	var pt_tick: AudioStreamWAV = _synth_points_tick()
	_streams[&"sfx_points_tick"] = pt_tick
	_streams[&"points_tick"] = pt_tick

	# Crisp UI / feedback / fallback SFX
	_streams[&"hit_confirm"] = _synth_hit_confirm()
	_streams[&"dry_fire"] = _synth_dry_fire()
	_streams[&"buy_deny"] = _synth_buy_deny()
	_streams[&"ui_hover"] = _synth_ui_hover()
	_streams[&"ui_click"] = _synth_ui_click()
	_streams[&"power_on"] = _synth_power_on()
	_streams[&"box_teddy"] = _synth_box_teddy()
	_streams[&"player_hurt"] = _synth_player_hurt()
	_streams[&"player_down"] = _synth_announcer_stinger(185.0, 62.0)
	_streams[&"player_revive"] = _synth_powerup_pickup()
	_streams[&"health_heartbeat"] = _synth_heartbeat()
	_streams[&"health_regen_start"] = _synth_regen_start()
	_streams[&"health_regen_full"] = _synth_regen_full()

	# Procedural zombie vocal fallbacks (auto-overridden if zombie_*.wav exist)
	_streams[&"zombie_groan"] = _synth_zombie_vocal(0.55, 118.0, 82.0, 0.42)
	_streams[&"zombie_attack"] = _synth_zombie_vocal(0.32, 195.0, 96.0, 0.72)
	_streams[&"zombie_death"] = _synth_zombie_vocal(0.62, 175.0, 54.0, 0.65)

	# Procedural announcer stinger fallbacks (auto-overridden if announcer_*.wav exist)
	_streams[&"announcer_max_ammo"] = _synth_announcer_stinger(220.0, 330.0)
	_streams[&"announcer_insta_kill"] = _synth_announcer_stinger(165.0, 123.0)
	_streams[&"announcer_double_points"] = _synth_announcer_stinger(261.6, 392.0)
	_streams[&"announcer_nuke"] = _synth_announcer_stinger(110.0, 73.4)
	_streams[&"announcer_carpenter"] = _synth_announcer_stinger(196.0, 293.7)
	_streams[&"announcer_fire_sale"] = _synth_announcer_stinger(293.7, 440.0)
	_streams[&"announcer_box_teddy"] = _streams[&"box_teddy"]

	# Fallback gun/foley synthesis in case any WAV were ever missing
	_streams[&"pistol_shot"] = _synth_gunshot_fallback(0.14, 170.0, 0.85)
	_streams[&"smg_shot"] = _synth_gunshot_fallback(0.10, 210.0, 0.78)
	_streams[&"rifle_shot"] = _synth_gunshot_fallback(0.18, 130.0, 0.90)
	_streams[&"shotgun_shot"] = _synth_gunshot_fallback(0.26, 85.0, 0.95)
	_streams[&"python_shot"] = _synth_gunshot_fallback(0.22, 110.0, 0.92)
	_streams[&"galil_shot"] = _synth_gunshot_fallback(0.15, 145.0, 0.86)
	_streams[&"lmg_shot"] = _synth_gunshot_fallback(0.16, 120.0, 0.90)
	_streams[&"explosion"] = _synth_gunshot_fallback(0.60, 52.0, 0.98)
	_streams[&"nuke_boom"] = _synth_gunshot_fallback(1.10, 38.0, 0.98)
	_streams[&"melee_swing"] = _synth_gunshot_fallback(0.13, 320.0, 0.45)
	_streams[&"melee_hit"] = _synth_gunshot_fallback(0.14, 125.0, 0.85)
	_streams[&"reload_start"] = _synth_points_tick()
	_streams[&"reload_done"] = _synth_points_tick()
	_streams[&"shell_insert"] = _synth_points_tick()
	_streams[&"frag_pin"] = _synth_points_tick()
	_streams[&"frag_bounce"] = _synth_points_tick()
	_streams[&"plank_repair"] = _synth_gunshot_fallback(0.12, 190.0, 0.65)
	_streams[&"plank_tear"] = _synth_gunshot_fallback(0.20, 120.0, 0.72)
	_streams[&"buy_confirm"] = pu_pickup
	_streams[&"door_open"] = _synth_gunshot_fallback(0.45, 70.0, 0.82)
	_streams[&"lava_sizzle"] = _synth_raygun_splash()
	_streams[&"ambience_fallback"] = pu_hum


func _pack_wav(samples: PackedFloat32Array, loop_audio: bool = false) -> AudioStreamWAV:
	var n: int = samples.size()
	var data := PackedByteArray()
	data.resize(n * 2)
	for i: int in n:
		var v: int = clampi(int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	if loop_audio:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	return wav


func _synth_pap_layer() -> AudioStreamWAV:
	# 0.18s: 1400 Hz -> 220 Hz sine + triangle + (+35 Hz) metallic ring-mod, sharp exp decay.
	var duration: float = 0.18
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var phase_c: float = 0.0
	var phase_m: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var freq: float = 1400.0 * pow(220.0 / 1400.0, pow(u, 0.65))
		phase_c += TAU * freq / float(SAMPLE_RATE)
		phase_m += TAU * (freq + 35.0) / float(SAMPLE_RATE)
		var sine_v: float = sin(phase_c)
		var tri_phase: float = fmod(phase_c / TAU, 1.0)
		var tri_v: float = 4.0 * absf(tri_phase - 0.5) - 1.0
		var carrier: float = 0.58 * sine_v + 0.42 * tri_v
		var ring_mod: float = carrier * (0.45 + 0.55 * sin(phase_m))
		var atk: float = minf(t / 0.0025, 1.0)
		var env: float = atk * exp(-16.5 * t)
		out[i] = (0.48 * carrier + 0.52 * ring_mod) * env * 0.88
	return _pack_wav(out)


func _synth_powerup_hum() -> AudioStreamWAV:
	# Seamless 2.0s loop: 110 Hz + 113.5 Hz detuned dual-sine drone with 0.5 Hz LFO pulse.
	var duration: float = 2.0
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var s1: float = sin(TAU * 110.0 * t)
		var s2: float = sin(TAU * 113.5 * t)
		var harm: float = 0.16 * sin(TAU * 220.0 * t) + 0.08 * sin(TAU * 330.0 * t)
		var lfo: float = 0.62 + 0.38 * sin(TAU * 0.5 * t)
		out[i] = ((s1 + s2) * 0.36 + harm) * lfo * 0.65
	return _pack_wav(out, true)


func _synth_raygun_fire() -> AudioStreamWAV:
	# Retro sci-fi plasma pew: 0.22s pitch-swept FM synth (1800 Hz -> 160 Hz).
	var duration: float = 0.22
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var ph_c: float = 0.0
	var ph_m: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var f_c: float = 1800.0 * pow(160.0 / 1800.0, pow(u, 0.58))
		var f_m: float = f_c * 2.15
		ph_c += TAU * f_c / float(SAMPLE_RATE)
		ph_m += TAU * f_m / float(SAMPLE_RATE)
		var fm_index: float = lerpf(3.4, 0.4, u)
		var sig: float = sin(ph_c + fm_index * sin(ph_m))
		var sub: float = 0.25 * sin(ph_c * 0.5)
		var env: float = minf(t / 0.003, 1.0) * exp(-10.5 * t)
		out[i] = (sig * 0.78 + sub) * env * 0.88
	return _pack_wav(out)


func _synth_raygun_splash() -> AudioStreamWAV:
	# Fizzy filtered-noise plasma splash burst (0.35s).
	var duration: float = 0.35
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var lp: float = 0.0
	var hp_prev_in: float = 0.0
	var hp_prev_out: float = 0.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 935115
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var white: float = rng.randf_range(-1.0, 1.0)
		var cutoff: float = lerpf(0.32, 0.06, u)
		lp += cutoff * (white - lp)
		hp_prev_out = 0.88 * (hp_prev_out + lp - hp_prev_in)
		hp_prev_in = lp
		var sizzle: float = sin(TAU * lerpf(620.0, 190.0, u) * t) * 0.28
		var env: float = minf(t / 0.005, 1.0) * exp(-8.0 * t)
		out[i] = clampf((hp_prev_out * 1.6 + sizzle) * env * 0.85, -1.0, 1.0)
	return _pack_wav(out)


func _synth_powerup_pickup() -> AudioStreamWAV:
	# Crisp harmonic chime: 0.40s minor-to-major swell (A4-C5-E5 -> A4-C#5-E5-A5).
	var duration: float = 0.40
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var third: float = lerpf(523.25, 554.37, clampf((u - 0.18) / 0.25, 0.0, 1.0))
		var s: float = (
			0.35 * sin(TAU * 440.0 * t)
			+ 0.30 * sin(TAU * third * t)
			+ 0.28 * sin(TAU * 659.25 * t)
			+ 0.22 * sin(TAU * 880.0 * t) * smoothstep(0.15, 0.45, u)
			+ 0.10 * sin(TAU * 1318.5 * t) * smoothstep(0.25, 0.60, u)
		)
		var env: float = minf(t / 0.018, 1.0) * exp(-4.8 * maxf(t - 0.04, 0.0))
		out[i] = s * env * 0.85
	return _pack_wav(out)


func _synth_powerup_spawn() -> AudioStreamWAV:
	var duration: float = 0.36
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var f: float = lerpf(260.0, 580.0, u)
		var s: float = sin(TAU * f * t) * 0.55 + sin(TAU * f * 1.5 * t) * 0.28
		var env: float = minf(t / 0.01, 1.0) * exp(-6.2 * t)
		out[i] = s * env * 0.72
	return _pack_wav(out)


func _synth_points_tick() -> AudioStreamWAV:
	# Subtle dry mechanical point tick (0.045s).
	var duration: float = 0.045
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var click: float = sin(TAU * 1850.0 * t) * 0.5 + sin(TAU * 3100.0 * t) * 0.25 + rng.randf_range(-0.35, 0.35)
		var env: float = exp(-95.0 * t)
		out[i] = click * env * 0.72
	return _pack_wav(out)


func _synth_hit_confirm() -> AudioStreamWAV:
	var duration: float = 0.055
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = sin(TAU * 1950.0 * t) * 0.65 + sin(TAU * 920.0 * t) * 0.35
		out[i] = s * exp(-78.0 * t) * 0.80
	return _pack_wav(out)


func _synth_dry_fire() -> AudioStreamWAV:
	var duration: float = 0.055
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = sin(TAU * 2400.0 * t) * exp(-110.0 * t) + 0.45 * sin(TAU * 760.0 * t) * exp(-85.0 * t)
		out[i] = s * 0.70
	return _pack_wav(out)


func _synth_buy_deny() -> AudioStreamWAV:
	var duration: float = 0.24
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var f: float = 155.0 if t < 0.11 else 128.0
		var env: float = exp(-12.0 * fmod(t, 0.11))
		var sq: float = clampf(sin(TAU * f * t) * 2.2, -1.0, 1.0)
		out[i] = sq * env * 0.55
	return _pack_wav(out)


func _synth_ui_hover() -> AudioStreamWAV:
	var duration: float = 0.04
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		out[i] = sin(TAU * 980.0 * t) * exp(-90.0 * t) * 0.35
	return _pack_wav(out)


func _synth_ui_click() -> AudioStreamWAV:
	var duration: float = 0.075
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		out[i] = (0.65 * sin(TAU * 620.0 * t) + 0.35 * sin(TAU * 1480.0 * t)) * exp(-55.0 * t) * 0.60
	return _pack_wav(out)


func _synth_power_on() -> AudioStreamWAV:
	var duration: float = 0.95
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var ph: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var f: float = lerpf(55.0, 320.0, u * u)
		ph += TAU * f / float(SAMPLE_RATE)
		var hum: float = sin(ph) * 0.55 + 0.25 * sin(ph * 2.0) + 0.12 * sin(ph * 3.0)
		var env: float = minf(t / 0.06, 1.0) * (1.0 - smoothstep(0.70, 1.0, u))
		out[i] = hum * env * 0.80
	return _pack_wav(out)


func _synth_box_teddy() -> AudioStreamWAV:
	# Eerie descending warped music-box laugh cue (0.90s).
	var duration: float = 0.90
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var ph: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var f: float = lerpf(620.0, 210.0, u) + sin(TAU * 9.5 * t) * 32.0
		ph += TAU * f / float(SAMPLE_RATE)
		var pulse: float = 0.45 + 0.55 * maxf(0.0, sin(TAU * 5.0 * t))
		var env: float = minf(t / 0.03, 1.0) * exp(-2.4 * t)
		out[i] = (sin(ph) * 0.65 + sin(ph * 1.498) * 0.25) * pulse * env * 0.78
	return _pack_wav(out)


func _synth_player_hurt() -> AudioStreamWAV:
	var duration: float = 0.24
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var lp: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var thump: float = sin(TAU * lerpf(135.0, 48.0, u) * t)
		lp += 0.14 * (rng.randf_range(-1.0, 1.0) - lp)
		out[i] = (thump * 0.65 + lp * 0.55) * exp(-12.5 * t) * 0.88
	return _pack_wav(out)


func _synth_heartbeat() -> AudioStreamWAV:
	var duration: float = 0.38
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.0
		if t < 0.14:
			s += sin(TAU * lerpf(68.0, 42.0, t / 0.14) * t) * exp(-24.0 * t)
		if t >= 0.14 and t < 0.34:
			var t2: float = t - 0.14
			s += 0.78 * sin(TAU * lerpf(62.0, 38.0, t2 / 0.20) * t2) * exp(-20.0 * t2)
		out[i] = s * 0.85
	return _pack_wav(out)


func _synth_regen_start() -> AudioStreamWAV:
	var duration: float = 0.48
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1091
	var lp: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		lp += 0.06 * (rng.randf_range(-1.0, 1.0) - lp)
		var breath: float = sin(PI * u)
		var tone: float = sin(TAU * lerpf(240.0, 360.0, u) * t) * 0.20
		out[i] = (lp * 0.75 + tone) * breath * 0.65
	return _pack_wav(out)


func _synth_regen_full() -> AudioStreamWAV:
	var duration: float = 0.26
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var s: float = 0.55 * sin(TAU * 440.0 * t) + 0.35 * sin(TAU * 659.25 * t)
		out[i] = s * minf(t / 0.015, 1.0) * exp(-10.0 * t) * 0.52
	return _pack_wav(out)


func _synth_zombie_vocal(duration: float, f_start: float, f_end: float, rasp: float) -> AudioStreamWAV:
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(f_start * 100.0)
	var ph: float = 0.0
	var lp: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var f: float = lerpf(f_start, f_end, u) + sin(TAU * 19.0 * t) * 9.0
		ph += TAU * f / float(SAMPLE_RATE)
		var throat: float = clampf((sin(ph) + 0.55 * sin(ph * 2.02) + 0.30 * sin(ph * 3.07)) * 1.35, -1.0, 1.0)
		lp += 0.16 * (rng.randf_range(-1.0, 1.0) - lp)
		var env: float = sin(PI * clampf(u, 0.0, 1.0)) * exp(-1.8 * u)
		out[i] = (throat * (1.0 - rasp * 0.4) + lp * rasp) * env * 0.80
	return _pack_wav(out)


func _synth_announcer_stinger(f0: float, f1: float) -> AudioStreamWAV:
	var duration: float = 0.52
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var f: float = lerpf(f0, f1, smoothstep(0.0, 0.65, u))
		var s: float = (
			0.45 * sin(TAU * f * t)
			+ 0.30 * sin(TAU * f * 0.5 * t)
			+ 0.22 * sin(TAU * f * 1.5 * t)
		)
		var env: float = minf(t / 0.02, 1.0) * exp(-4.2 * t)
		out[i] = s * env * 0.72
	return _pack_wav(out)


func _synth_gunshot_fallback(duration: float, low_hz: float, gain: float) -> AudioStreamWAV:
	var n: int = int(round(duration * SAMPLE_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(low_hz * 37.0)
	var lp: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(SAMPLE_RATE)
		var u: float = float(i) / float(n)
		var white: float = rng.randf_range(-1.0, 1.0)
		lp += 0.25 * (white - lp)
		var punch: float = sin(TAU * lerpf(low_hz * 1.8, low_hz * 0.55, u) * t)
		var env: float = exp(-14.0 * u)
		out[i] = clampf((white * 0.45 + lp * 0.35 + punch * 0.55) * env * gain, -1.0, 1.0)
	return _pack_wav(out)
