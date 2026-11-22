extends Node

@export_group("Laser Synth")
@export_range(0.04, 0.5, 0.01) var laser_duration: float = 0.20
@export_range(80.0, 3500.0, 10.0) var laser_start_hz: float = 280.0
@export_range(30.0, 1200.0, 5.0) var laser_end_hz: float = 55.0
@export_range(0.15, 2.5, 0.05) var laser_drop_curve: float = 0.45
@export_enum("Pulse", "Sawtooth", "Sine", "Noise+Pulse") var laser_waveform: int = 2 # Sine/Sub-bass punch
@export_range(0.05, 0.5, 0.05) var laser_pulse_width: float = 0.45
@export_range(0.1, 1.0, 0.05) var laser_gain: float = 0.85

const RADIO_SOUNDS := [
	"luck", "life", "repair", "missiles", "homing_missiles", "shield", "blast",
	"voice_laser", "weapon_prefix", "deployed_suffix",
	"voice_cog", "voice_knot", "voice_pyramid", "voice_honeycomb",
	"voice_diamond", "voice_ico", "voice_star", "voice_enemy_locked"
]

const ENGINE_HUM_MAX_VOLUME_DB: float = -10.0 # Adjust engine hum loudness here (-40.0 = quiet, -12.0 = loud)
const SAMPLE_RATE := 16000

var _level_music: Dictionary = {}
var _active_music_level: int = -1


var _sounds: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _engine_player: AudioStreamPlayer
var _music_player: AudioStreamPlayer
var _dry_fire_player: AudioStreamPlayer
var _music_filter: AudioEffectLowPassFilter

var voice_muted: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS

	# 1. Create the dedicated "SFX" bus BEFORE creating players that route to it
	var sfx_bus_idx := AudioServer.get_bus_index(&"SFX")
	if sfx_bus_idx == -1:
		sfx_bus_idx = AudioServer.bus_count
		AudioServer.add_bus(sfx_bus_idx)
		AudioServer.set_bus_name(sfx_bus_idx, &"SFX")
		AudioServer.set_bus_send(sfx_bus_idx, &"Master")

	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.38   # Large arena cube reflections
	reverb.damping = 0.45     # Warm high-frequency roll-off so lasers don't harsh out
	reverb.spread = 0.15      # Wide stereo arena space
	reverb.wet = 0.16         # Subtle 16% wet mix (crisp dry punch + spacious tail)
	reverb.dry = 0.92
	AudioServer.add_bus_effect(sfx_bus_idx, reverb)

	# 2. Create the dedicated "Music" bus with a resonant Low-Pass Filter
	var bus_idx := AudioServer.get_bus_index(&"Music")
	if bus_idx == -1:
		bus_idx = AudioServer.bus_count
		AudioServer.add_bus(bus_idx)
		AudioServer.set_bus_name(bus_idx, &"Music")
		AudioServer.set_bus_send(bus_idx, &"Master")

	_music_filter = AudioEffectLowPassFilter.new()
	_music_filter.cutoff_hz = 650.0
	_music_filter.resonance = 0.65 # Extra acid squelch bite when sweeping
	AudioServer.add_bus_effect(bus_idx, _music_filter)

	_setup_radio_bus()

	# 3. Pool of 12 players so rapid laser fire & explosions never cut each other off
	for i in range(12):
		var p := AudioStreamPlayer.new()
		p.bus = &"SFX"
		add_child(p)
		_players.append(p)

	_sounds["laser"] = _gen_laser()
	_sounds["missile"] = _gen_missile()
	_sounds["explosion"] = _gen_explosion()
	_sounds["ring"] = _gen_ring_pass()
	_sounds["pillar_warn"] = _gen_pillar_warn()
	_sounds["pillar_slam"] = _gen_pillar_slam()
	_sounds["lock_on"] = _gen_lock_on()
	_sounds["hull_hit"] = _gen_hull_hit()
	_sounds["pillar_growl"] = _gen_pillar_growl()
	_sounds["pillar_shatter"] = _gen_pillar_shatter()
	_sounds["pillar_spit"] = _gen_pillar_spit()
	_sounds["enemy_laser"] = _gen_enemy_laser()

	if ResourceLoader.exists("res://audio/critical.wav"):
		_sounds["critical"] = load("res://audio/critical.wav")

	if ResourceLoader.exists("res://audio/luck.wav"):
		_sounds["luck"] = load("res://audio/luck.wav")

	if ResourceLoader.exists("res://audio/encore.wav"):
		_sounds["encore"] = load("res://audio/encore.wav")

	if ResourceLoader.exists("res://audio/life.wav"):
		_sounds["life"] = load("res://audio/life.wav")

	if ResourceLoader.exists("res://audio/missiles.wav"):
		_sounds["missiles"] = load("res://audio/missiles.wav")

	if ResourceLoader.exists("res://audio/homing_missiles.wav"):
		_sounds["homing_missiles"] = load("res://audio/homing_missiles.wav")

	if ResourceLoader.exists("res://audio/empty.ogg"):
		_sounds["dry_fire"] = load("res://audio/empty.ogg")

	if ResourceLoader.exists("res://audio/shield.wav"):
		_sounds["shield"] = load("res://audio/shield.wav")

	if ResourceLoader.exists("res://audio/repair.wav"):
		_sounds["repair"] = load("res://audio/repair.wav")

	if ResourceLoader.exists("res://audio/blast.wav"):
		_sounds["blast"] = load("res://audio/blast.wav")

	if ResourceLoader.exists("res://audio/weapon.wav"):
		_sounds["weapon_prefix"] = load("res://audio/weapon.wav")

	if ResourceLoader.exists("res://audio/laser.wav"):
		_sounds["voice_laser"] = load("res://audio/laser.wav")

	if ResourceLoader.exists("res://audio/bonus.ogg"):
		var bonus_stream := load("res://audio/bonus.ogg")
		if bonus_stream is AudioStreamOggVorbis:
			(bonus_stream as AudioStreamOggVorbis).loop = false
		_sounds["bonus"] = bonus_stream

	if ResourceLoader.exists("res://audio/explosion.ogg"):
		var blast_boom := load("res://audio/explosion.ogg")
		if blast_boom is AudioStreamOggVorbis:
			(blast_boom as AudioStreamOggVorbis).loop = false
		_sounds["blast_boom"] = blast_boom

	if ResourceLoader.exists("res://audio/deployed.wav"):
		_sounds["deployed_suffix"] = load("res://audio/deployed.wav")

	for v_name in ["cog", "knot", "pyramid", "honeycomb", "diamond", "ico", "star"]:
		var name_path := "res://audio/%s.wav" % v_name
		if ResourceLoader.exists(name_path):
			_sounds["voice_" + v_name] = load(name_path)

	if ResourceLoader.exists("res://audio/locked.wav"):
		_sounds["voice_enemy_locked"] = load("res://audio/locked.wav")

	_dry_fire_player = AudioStreamPlayer.new()
	_dry_fire_player.bus = &"SFX"
	add_child(_dry_fire_player)
	if ResourceLoader.exists("res://audio/empty.ogg"):
		var empty_stream := load("res://audio/empty.ogg")
		if empty_stream is AudioStreamOggVorbis:
			(empty_stream as AudioStreamOggVorbis).loop = false
		_dry_fire_player.stream = empty_stream

	_music_player = AudioStreamPlayer.new()
	_music_player.bus = &"Music"
	_music_player.volume_db = -10.0
	add_child(_music_player)

	# Continuous bubbly propeller / thruster loop
	_engine_player = AudioStreamPlayer.new()
	_engine_player.bus = &"SFX"
	_engine_player.stream = _gen_engine_sound()
	_engine_player.volume_db = -14.0
	add_child(_engine_player)
	_engine_player.volume_db = ENGINE_HUM_MAX_VOLUME_DB - 6.0
	_engine_player.play()
	play_level_music(GameData.current_level)
	GameData.apply_audio_prefs()


func play_level_music(lvl_num: int) -> void:
	if _active_music_level == lvl_num and is_instance_valid(_music_player) and _music_player.playing:
		return
	_active_music_level = lvl_num

	if not _level_music.has(lvl_num):
		_level_music[lvl_num] = _gen_synthwave_loop(lvl_num)

	if is_instance_valid(_music_player):
		_music_player.stop()
		_music_player.stream = _level_music.get(lvl_num)
		_music_player.play()

func set_music_enabled(enabled: bool) -> void:
	if not is_instance_valid(_music_player):
		return
	if enabled and not _music_player.playing:
		_music_player.play()
	elif not enabled and _music_player.playing:
		_music_player.stop()

func play(sound_name: String, volume_db: float = -4.0, pitch_variance: float = 0.08) -> void:
	if sound_name == "dry_fire":
		if is_instance_valid(_dry_fire_player) and _dry_fire_player.stream != null:
			_dry_fire_player.volume_db = volume_db
			_dry_fire_player.pitch_scale = 1.0
			_dry_fire_player.play()
		return

	if not _sounds.has(sound_name):
		return

	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = _sounds[sound_name]
	p.volume_db = volume_db
	p.pitch_scale = 1.0 if sound_name in RADIO_SOUNDS else randf_range(1.0 - pitch_variance, 1.0 + pitch_variance)
	p.bus = &"Radio" if sound_name in RADIO_SOUNDS else &"SFX"
	p.play()


func play_new_weapon(weapon_sound: String) -> void:
	if voice_muted:
		return
	var prefix_stream: AudioStream = _sounds.get("weapon_prefix", null)
	var name_stream: AudioStream = _sounds.get(weapon_sound, null)

	if prefix_stream != null:
		play("weapon_prefix", 2.0, 0.0)
		var wait_len := maxf(prefix_stream.get_length() - 0.06, 0.45)
		get_tree().create_timer(wait_len).timeout.connect(func() -> void:
			if not voice_muted and name_stream != null:
				play(weapon_sound, 2.0, 0.0)
		)
	elif name_stream != null:
		play(weapon_sound, 2.0, 0.0)


func play_enemy_deployed(enemy_name: String) -> void:
	if voice_muted:
		return
	var key := "voice_" + enemy_name.to_lower()
	var name_stream: AudioStream = _sounds.get(key, null)
	var suffix_stream: AudioStream = _sounds.get("deployed_suffix", null)

	if name_stream != null:
		play(key, 2.0, 0.0)
		if suffix_stream != null:
			var wait_len := maxf(name_stream.get_length() - 0.06, 0.35)
			get_tree().create_timer(wait_len).timeout.connect(func() -> void:
				if not voice_muted:
					play("deployed_suffix", 2.0, 0.0)
			)


func stop_all_sfx() -> void:
	stop_engine()
	for p in _players:
		if is_instance_valid(p) and p.playing:
			p.stop()

func stop_engine() -> void:
	if is_instance_valid(_engine_player):
		_engine_player.stop()

func update_engine(speed_ratio: float, is_boosting: bool, is_active: bool = true) -> void:
	var clamped_speed := clampf(speed_ratio, 0.0, 1.0)

	# 1. Speed-reactive acid filter & tempo (always active even when ship idles!)
	if is_instance_valid(_music_player) and is_instance_valid(_music_filter):
		# Tempo scales smoothly from 0.94x (cruising/idle) up to 1.12x (full boost)
		var target_music_pitch := lerpf(0.94, 1.05, clamped_speed)
		if is_boosting:
			target_music_pitch = 1.12
		_music_player.pitch_scale = lerpf(_music_player.pitch_scale, target_music_pitch, 0.06)

		# Low-pass filter opens from deep muffled sub-bass (450 Hz) to screaming open acid (5500 Hz)
		var target_cutoff := lerpf(450.0, 2600.0, pow(clamped_speed, 1.3))
		if is_boosting:
			target_cutoff = 5500.0
		_music_filter.cutoff_hz = lerpf(_music_filter.cutoff_hz, target_cutoff, 0.08)

	# 2. Bubbly propeller loop (fades out after 1.5s idle)
	if not is_instance_valid(_engine_player):
		return

	if not is_active:
		_engine_player.volume_db = lerpf(_engine_player.volume_db, -45.0, 0.08)
		_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, 0.55, 0.08)
		if _engine_player.volume_db <= -40.0 and _engine_player.playing:
			_engine_player.stop()
		return

	if not _engine_player.playing:
		_engine_player.play()

	var target_pitch := lerpf(0.75, 1.55, clamped_speed)
	if is_boosting:
		target_pitch += 0.35 + sin(Time.get_ticks_msec() * 0.025) * 0.08
	_engine_player.pitch_scale = lerpf(_engine_player.pitch_scale, target_pitch, 0.12)

	var target_vol := lerpf(ENGINE_HUM_MAX_VOLUME_DB - 8.0, ENGINE_HUM_MAX_VOLUME_DB, clamped_speed)
	if is_boosting:
		target_vol += 3.0
	_engine_player.volume_db = lerpf(_engine_player.volume_db, target_vol, 0.1)


# --- SYNTHESIZERS ---

func _make_wav(samples: PackedByteArray) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = samples
	return wav

func _gen_engine_sound() -> AudioStreamWAV:
	# Seamless 1.0s smooth sci-fi turbine / reactor hum (exact integer cycles = zero loop click)
	var duration := 1.0
	var count := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count)

	var base_hz := 64.0
	for i in range(count):
		var t := float(i) / float(count)
		# Gentle slow chorus shimmer (2 Hz LFO)
		var lfo := 0.88 + 0.12 * sin(t * 2.0 * TAU)
		var fund := sin(t * base_hz * TAU) * 0.62
		var oct := sin(t * (base_hz * 2.0) * TAU) * 0.26 * lfo
		var fifth := sin(t * (base_hz * 3.0) * TAU) * 0.12
		var wave := fund + oct + fifth
		data[i] = int(clampf(wave * 0.65, -1.0, 1.0) * 127.0)

	var wav := _make_wav(data)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _gen_laser() -> AudioStreamWAV:
	var count := int(SAMPLE_RATE * laser_duration)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0

	for i in range(count):
		var t := float(i) / count
		var freq := lerpf(laser_start_hz, laser_end_hz, pow(t, laser_drop_curve))
		phase += freq / SAMPLE_RATE
		var p := fmod(phase, 1.0)

		var wave := 0.0
		match laser_waveform:
			0: # Pulse (classic arcade laser)
				wave = 1.0 if p < laser_pulse_width else -1.0
			1: # Sawtooth (buzzy sci-fi blaster)
				wave = p * 2.0 - 1.0
			2: # Sine (clean/soft sci-fi)
				wave = sin(p * TAU)
			3: # Noise + Pulse (gritty plasma)
				var sq := 1.0 if p < laser_pulse_width else -1.0
				wave = sq * 0.75 + randf_range(-1.0, 1.0) * 0.25

		var env := (1.0 - t) * laser_gain
		data[i] = int(clampf(wave * env, -1.0, 1.0) * 127.0)

	return _make_wav(data)


func _gen_missile() -> AudioStreamWAV:
	# Filtered white-noise whoosh + rising sub-harmonic (0.45s)
	var count := int(SAMPLE_RATE * 0.45)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0
	var lp := 0.0
	for i in range(count):
		var t := float(i) / count
		var noise := randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.25)
		phase += lerpf(140.0, 320.0, t) / SAMPLE_RATE
		var tone := sin(phase * TAU) * 0.35
		var env := sin(minf(t * 5.0, 1.0) * PI * 0.5) * (1.0 - t)
		data[i] = int(clampf((lp * 0.8 + tone) * env * 0.85, -1.0, 1.0) * 127.0)
	return _make_wav(data)

func _gen_explosion() -> AudioStreamWAV:
	# Crunchy low-passed noise burst + sub-bass drop (0.55s)
	var count := int(SAMPLE_RATE * 0.55)
	var data := PackedByteArray()
	data.resize(count)
	var lp := 0.0
	var phase := 0.0
	for i in range(count):
		var t := float(i) / count
		var noise := randf_range(-1.0, 1.0)
		var cutoff := lerpf(0.38, 0.04, t)
		lp = lerpf(lp, noise, cutoff)
		phase += lerpf(110.0, 28.0, pow(t, 0.5)) / SAMPLE_RATE
		var sub := sin(phase * TAU) * 0.65
		var env := pow(1.0 - t, 1.4)
		data[i] = int(clampf((lp * 1.3 + sub) * env * 0.9, -1.0, 1.0) * 127.0)
	return _make_wav(data)

func _gen_ring_pass() -> AudioStreamWAV:
	# Bright dual-tone arcade chime (0.28s)
	var count := int(SAMPLE_RATE * 0.28)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0
	for i in range(count):
		var t := float(i) / count
		var freq := 587.33 if t < 0.42 else 880.0
		phase += freq / SAMPLE_RATE
		var wave := sin(phase * TAU) * 0.6 + (1.0 if fmod(phase, 1.0) < 0.5 else -1.0) * 0.2
		var env := (1.0 - t) * 0.65
		data[i] = int(clampf(wave * env, -1.0, 1.0) * 127.0)
	return _make_wav(data)

func _gen_pillar_warn() -> AudioStreamWAV:
	# Low radar pulse beep (0.16s)
	var count := int(SAMPLE_RATE * 0.16)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0
	for i in range(count):
		var t := float(i) / count
		phase += 190.0 / SAMPLE_RATE
		var wave := sin(phase * TAU)
		var env := sin(t * PI) * 0.55
		data[i] = int(clampf(wave * env, -1.0, 1.0) * 127.0)
	return _make_wav(data)

func _gen_pillar_slam() -> AudioStreamWAV:
	# Heavy seismic bass thud + metallic grid ring (0.65s)
	var count := int(SAMPLE_RATE * 0.65)
	var data := PackedByteArray()
	data.resize(count)
	var p1 := 0.0
	var p2 := 0.0
	var lp := 0.0
	for i in range(count):
		var t := float(i) / count
		p1 += lerpf(95.0, 32.0, pow(t, 0.4)) / SAMPLE_RATE
		p2 += 240.0 / SAMPLE_RATE
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.12)
		var sub := sin(p1 * TAU) * 0.85
		var metal := sin(p2 * TAU) * exp(-t * 9.0) * 0.35
		var env := pow(1.0 - t, 1.2)
		data[i] = int(clampf((sub + metal + lp * 0.4) * env, -1.0, 1.0) * 127.0)
	return _make_wav(data)


func _gen_lock_on() -> AudioStreamWAV:
	# Harsh military fighter HUD target lock (instant attack, 25% duty pulse wave, 0.14s)
	var count := int(SAMPLE_RATE * 0.14)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0

	for i in range(count):
		var t := float(i) / count
		var env := 0.0
		var freq := 1850.0

		# Two ultra-sharp, gated radar pips with instant zero-attack onset
		if t < 0.36:
			var p1 := t / 0.36
			freq = 1760.0 # High A6 tactical ping
			# Instant snap on (first 2ms), flat sustain, razor-sharp gate off
			env = 1.0 if p1 < 0.85 else (1.0 - (p1 - 0.85) / 0.15)
		elif t >= 0.48 and t < 0.96:
			var p2 := (t - 0.48) / 0.48
			freq = 2349.32 # Piercing D7 confirmation pip
			env = 1.0 if p2 < 0.88 else (1.0 - (p2 - 0.88) / 0.12)

		phase += freq / SAMPLE_RATE
		# Narrow 25% pulse wave + slight harmonic bite (eliminates all flute-like sine softness)
		var pulse := 1.0 if fmod(phase, 1.0) < 0.25 else -1.0
		var sub_edge := 1.0 if fmod(phase * 0.5, 1.0) < 0.5 else -1.0
		var raw := (pulse * 0.78 + sub_edge * 0.22)

		data[i] = int(clampf(raw * env * 0.72, -1.0, 1.0) * 127.0)

	return _make_wav(data)

func _gen_hull_hit() -> AudioStreamWAV:
	# Metallic hull thud + crackling electric shield deflection (0.26s)
	var count := int(SAMPLE_RATE * 0.26)
	var data := PackedByteArray()
	data.resize(count)
	var sub_phase := 0.0
	var buzz_phase := 0.0
	var lp := 0.0

	for i in range(count):
		var t := float(i) / count
		# Heavy bass impact drop (140 Hz -> 38 Hz)
		sub_phase += lerpf(140.0, 38.0, pow(t, 0.35)) / SAMPLE_RATE
		var thud := sin(sub_phase * TAU) * exp(-t * 9.0) * 0.85

		# Electric shield buzz (harsh 110 Hz saw + filtered noise)
		buzz_phase += 110.0 / SAMPLE_RATE
		var saw := (fmod(buzz_phase, 1.0) * 2.0 - 1.0)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.35)
		var shield := (saw * 0.4 + lp * 0.6) * exp(-t * 12.0) * 0.65

		data[i] = int(clampf(thud + shield, -1.0, 1.0) * 127.0)

	return _make_wav(data)

func _gen_pillar_growl() -> AudioStreamWAV:
	# Deep, menacing sub-harmonic reactor growl (0.65s)
	var count := int(SAMPLE_RATE * 0.65)
	var data := PackedByteArray()
	data.resize(count)
	var p1 := 0.0
	var p2 := 0.0
	var lp := 0.0

	for i in range(count):
		var t := float(i) / count
		# Low rumbling sawtooth + detuned sub-octave growl (52 Hz -> 78 Hz -> 46 Hz)
		var base_hz := lerpf(48.0, 74.0, sin(t * PI))
		p1 += base_hz / SAMPLE_RATE
		p2 += (base_hz * 1.49) / SAMPLE_RATE # Dissonant fifth for heavy growl

		var saw1 := fmod(p1, 1.0) * 2.0 - 1.0
		var saw2 := fmod(p2, 1.0) * 2.0 - 1.0
		var grit := randf_range(-1.0, 1.0) * 0.25
		lp = lerpf(lp, (saw1 * 0.65 + saw2 * 0.35 + grit), 0.16)

		var env := sin(minf(t * 4.0, 1.0) * PI * 0.5) * pow(1.0 - t, 0.7)
		data[i] = int(clampf(lp * env * 1.3, -1.0, 1.0) * 127.0)

	return _make_wav(data)

func _gen_pillar_shatter() -> AudioStreamWAV:
	# High-frequency crystalline glass shatter burst + cascading tinkles (0.75s)
	var count := int(SAMPLE_RATE * 0.75)
	var data := PackedByteArray()
	data.resize(count)
	var prev_noise := 0.0
	var p1 := 0.0
	var p2 := 0.0

	for i in range(count):
		var t := float(i) / count
		# High-passed white noise for crisp glass crackle
		var noise := randf_range(-1.0, 1.0)
		var hp_noise := noise - prev_noise
		prev_noise = noise

		# Sparkling high-pitched glass shard chimes (2800 Hz - 5400 Hz)
		var chime_step := int(t * 24.0)
		var f1 := 2900.0 + fmod(float(chime_step * 733), 2400.0)
		var f2 := 3600.0 + fmod(float(chime_step * 1193), 2600.0)
		p1 += f1 / SAMPLE_RATE
		p2 += f2 / SAMPLE_RATE

		var shard_ring := (sin(p1 * TAU) + sin(p2 * TAU)) * 0.5
		var crack_env := exp(-t * 14.0)
		var sparkle_env := pow(1.0 - t, 1.5) * (0.5 + 0.5 * sin(t * 95.0))

		var mix := hp_noise * crack_env * 0.85 + shard_ring * sparkle_env * 0.55
		data[i] = int(clampf(mix, -1.0, 1.0) * 127.0)

	return _make_wav(data)

func _gen_pillar_spit() -> AudioStreamWAV:
	# Pressurized pneumatic "ptoo!" spit burst + upward pop (0.18s)
	var count := int(SAMPLE_RATE * 0.18)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0
	var lp := 0.0

	for i in range(count):
		var t := float(i) / count
		# Fast upward pitch pop (110 Hz -> 520 Hz)
		var freq := lerpf(110.0, 520.0, pow(t, 0.45))
		phase += freq / SAMPLE_RATE
		var pop := sin(phase * TAU) * 0.65

		# Filtered air-blast burst
		var noise := randf_range(-1.0, 1.0)
		lp = lerpf(lp, noise, 0.35)
		var air_env := sin(minf(t * 8.0, 1.0) * PI * 0.5) * exp(-t * 14.0)

		var mix := (pop + lp * 0.85) * air_env
		data[i] = int(clampf(mix * 1.1, -1.0, 1.0) * 127.0)

	return _make_wav(data)

func _gen_enemy_laser() -> AudioStreamWAV:
	# Menacing lower-pitched alien/enemy plasma zap (0.16s)
	var count := int(SAMPLE_RATE * 0.16)
	var data := PackedByteArray()
	data.resize(count)
	var phase := 0.0
	for i in range(count):
		var t := float(i) / count
		var freq := lerpf(620.0, 140.0, pow(t, 0.5))
		phase += freq / SAMPLE_RATE
		var p := fmod(phase, 1.0)
		var saw := (p * 2.0 - 1.0) * 0.65 + (1.0 if p < 0.2 else -1.0) * 0.35
		var env := (1.0 - t) * 0.55
		data[i] = int(clampf(saw * env, -1.0, 1.0) * 127.0)
	return _make_wav(data)

func _gen_synthwave_loop(lvl_num: int = 1) -> AudioStreamWAV:
	# Deep D1/D2 sub-bassline across all 6 levels, evolving through groove, time variations & percussion
	var bpm := 122.0
	var note_low := 36.71 # Deep D1 sub-bass
	var note_high := 73.42 # D2 octave
	var bass_str := "0,0,1,0,2,0,1,0,0,1,2,0,1,0,2,1"
	var kick_str := "1,0,0,0,1,0,0,0,1,0,0,0,1,0,0,0"
	var snare_str := "0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,0"
	var hat_str := "0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0"  # 1 = closed hat, 2 = open hat
	var perc_str := "0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0" # 1 = FM rimshot, 2 = synth tom
	var swing := 0.0
	var accent_cutoff := 0.52
	var accent_res := 0.58

	match clampi(lvl_num, 1, 6):
		1:
			# Sector 1: Pure hypnotic original D1/D2 groove
			bpm = 122.0
		2:
			# Sector 2: Crisp off-beat open hi-hats + syncopated kick pickup
			bpm = 124.0
			bass_str  = "0,0,1,0,2,0,1,0,0,1,2,0,1,0,2,1"
			kick_str  = "1,0,0,0,1,0,0,0,1,0,0,0,1,0,1,0"
			hat_str   = "1,0,2,0,1,0,2,0,1,0,2,0,1,0,2,1"
			swing = 0.06
		3:
			# Sector 3: Syncopated FM rimshot/clave + bouncy dotted-16th bass
			bpm = 126.0
			bass_str  = "0,2,0,1,0,0,2,1,0,2,0,1,2,0,1,0"
			kick_str  = "1,0,0,0,1,0,0,0,1,0,0,1,1,0,0,0"
			hat_str   = "1,1,2,0,1,1,2,0,1,1,2,0,1,1,2,1"
			perc_str  = "0,0,0,1,0,0,1,0,0,0,0,1,0,0,1,0"
			swing = 0.10
			accent_cutoff = 0.56
		4:
			# Sector 4: Classic Electro Breakbeat kick + rolling hat ratchets
			bpm = 128.0
			bass_str  = "2,0,1,0,0,1,2,0,1,0,2,0,1,2,0,1"
			kick_str  = "1,0,0,1,0,0,1,0,0,0,1,0,0,1,0,0"
			snare_str = "0,0,0,0,1,0,0,0,0,0,0,0,1,0,0,1"
			hat_str   = "1,0,2,1,1,0,2,1,1,0,2,1,2,2,2,2"
			perc_str  = "0,0,1,0,0,0,0,1,0,1,0,0,0,0,1,0"
			accent_cutoff = 0.60
			accent_res = 0.62
		5:
			# Sector 5: Polyrhythmic 3-against-4 synth toms + driving 16th octave bass
			bpm = 131.0
			bass_str  = "0,1,2,1,0,1,2,1,0,1,2,1,2,1,0,2"
			kick_str  = "1,0,0,0,1,0,0,0,1,0,0,0,1,0,1,1"
			hat_str   = "2,1,1,2,1,1,2,1,2,1,1,2,1,2,1,2"
			perc_str  = "0,0,0,2,0,0,2,0,0,2,0,0,2,0,2,0"
			accent_cutoff = 0.64
			accent_res = 0.65
		6:
			# Sector 6: Full warehouse acid percussion finale (deep D1/D2)
			bpm = 134.0
			bass_str  = "2,1,2,0,2,1,2,1,2,2,1,2,0,2,2,1"
			kick_str  = "1,0,0,1,1,0,0,0,1,0,1,0,1,0,1,1"
			snare_str = "0,0,0,0,1,0,0,1,0,0,0,0,1,0,0,0"
			hat_str   = "1,2,1,2,1,2,1,2,1,2,1,2,2,2,2,2"
			perc_str  = "0,0,1,2,0,1,0,2,0,0,1,2,0,1,2,0"
			accent_cutoff = 0.68
			accent_res = 0.68

	var bass_pat := _parse_step_pattern(bass_str)
	var kick_pat := _parse_step_pattern(kick_str)
	var snare_pat := _parse_step_pattern(snare_str)
	var hat_pat := _parse_step_pattern(hat_str)
	var perc_pat := _parse_step_pattern(perc_str)

	var beat_dur := 60.0 / bpm
	var bar_dur := beat_dur * 4.0
	var total_bars := 2
	var total_dur := bar_dur * total_bars
	var count := int(SAMPLE_RATE * total_dur)

	var data := PackedByteArray()
	data.resize(count)

	var step_dur := beat_dur * 0.25
	var bass_phase := 0.0
	var current_freq := note_low
	var lp1 := 0.0
	var lp2 := 0.0
	var snare_lp := 0.0
	var prev_noise := 0.0

	for i in range(count):
		var time_sec := float(i) / SAMPLE_RATE
		var bar_time := fmod(time_sec, bar_dur)
		var bar_idx := int(time_sec / bar_dur)
		var beat_in_bar := bar_time / beat_dur
		var beat_frac := fmod(beat_in_bar, 1.0)

		# Apply subtle 16th-note shuffle/swing to odd steps
		var raw_step := bar_time / step_dur
		var step_idx := int(raw_step) % 16
		var step_frac := fmod(raw_step, 1.0)
		if step_idx % 2 == 1 and swing > 0.0:
			step_frac = clampf((step_frac - swing) / (1.0 - swing), 0.0, 1.0)

		# 1. Punchy sub-kick
		var kick := 0.0
		if kick_pat.get(step_idx) == 1 and step_frac < 0.95:
			var kt := step_frac
			var kick_freq := lerpf(132.0, 38.0, pow(kt, 0.32))
			kick = sin(kt * kick_freq * step_dur * TAU) * exp(-kt * 4.2) * 0.66

		# 2. Crisp snare / clap
		var snare := 0.0
		if snare_pat.get(step_idx) == 1:
			snare_lp = lerpf(snare_lp, randf_range(-1.0, 1.0), 0.55)
			var body := sin(step_frac * 185.0 * step_dur * TAU) * exp(-step_frac * 9.0) * 0.22
			snare = (snare_lp * exp(-step_frac * 5.5) * 0.44) + body

		# 3. High-passed metallic Closed (1) & Open (2) Hi-Hats
		var hat := 0.0
		var h_type: int = hat_pat.get(step_idx)
		if h_type > 0:
			var white := randf_range(-1.0, 1.0)
			var hp := white - prev_noise
			prev_noise = white
			# Bar 2 turnaround adds a fast 32nd-note hat double-tap on step 15
			var hat_env := exp(-step_frac * (14.0 if h_type == 1 else 4.2))
			if bar_idx == 1 and step_idx == 15:
				hat_env = exp(-fmod(step_frac * 2.0, 1.0) * 12.0)
			hat = hp * hat_env * (0.24 if h_type == 1 else 0.30)

		# 4. Creative Percussion: Metallic FM Rimshot (1) & Resonant Synth Tom (2)
		var perc := 0.0
		var p_type: int = perc_pat.get(step_idx)
		if p_type == 1:
			# Crisp FM woodblock/rimshot transient
			var mod := sin(step_frac * 940.0 * step_dur * TAU) * 1.8
			perc = sin((step_frac * 410.0 * step_dur * TAU) + mod) * exp(-step_frac * 14.0) * 0.32
		elif p_type == 2:
			# Deep tribal electro synth tom
			var tom_hz := lerpf(118.0, 64.0, pow(step_frac, 0.45))
			perc = sin(step_frac * tom_hz * step_dur * TAU) * exp(-step_frac * 6.5) * 0.42

		# 5. Deep D1/D2 TB-303 Resonant Acid Bassline
		var step_type: int = bass_pat.get(step_idx)
		var target_freq := note_low if step_type == 0 else note_high
		current_freq = lerpf(current_freq, target_freq, 0.015)

		bass_phase += current_freq / SAMPLE_RATE
		var saw := (fmod(bass_phase, 1.0) * 2.0 - 1.0)

		var is_accent := (step_type == 2)
		var start_cutoff := accent_cutoff if is_accent else 0.24
		var cutoff := lerpf(start_cutoff, 0.045, pow(step_frac, 0.55))
		var resonance := accent_res if is_accent else 0.38

		var feedback := resonance * (lp1 - lp2)
		lp1 = lerpf(lp1, saw + feedback, cutoff)
		lp2 = lerpf(lp2, lp1, cutoff)

		var sidechain := lerpf(0.22, 1.0, minf(beat_frac * 3.5, 1.0))
		var bass_gain := 0.72 if is_accent else 0.56
		var bass := clampf(lp2 * 1.4, -1.0, 1.0) * (1.0 - step_frac * 0.25) * sidechain * bass_gain

		var mix := kick + snare + hat + perc + bass
		data[i] = int(clampf(mix, -1.0, 1.0) * 127.0)

	var wav := _make_wav(data)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _parse_step_pattern(csv: String) -> Array:
	var arr := Array()
	for tok in csv.split(","):
		arr.append(int(tok))
	return arr


func announce_enemy_deployed(enemy_label: String) -> void:
	if voice_muted:
		return
	var key := "voice_" + enemy_label.to_lower().strip_edges()
	if _sounds.has(key):
		play(key, 3.0, 0.03)


func announce_enemy_locked(_enemy_label: String = "") -> void:
	if _sounds.has("voice_enemy_locked"):
		play("voice_enemy_locked", 3.0, 0.02)


func _setup_radio_bus() -> void:
	if AudioServer.get_bus_index("Radio") == -1:
		var idx := AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, "Radio")
		AudioServer.set_bus_send(idx, "Master")

		# 1. Band-pass telephone/cockpit radio EQ (cuts sub-350Hz & above 3kHz, boosts 1.4kHz nasal presence)
		var eq := AudioEffectEQ6.new()
		eq.set_band_gain_db(0, -24.0) # 32 Hz
		eq.set_band_gain_db(1, -18.0) # 100 Hz
		eq.set_band_gain_db(2, -4.0)  # 320 Hz
		eq.set_band_gain_db(3, 6.5)   # 1000 Hz (classic radio nasal mid-boost)
		eq.set_band_gain_db(4, 3.5)   # 3200 Hz (consonant bite)
		eq.set_band_gain_db(5, -24.0) # 10000 Hz (rolls off clean hi-fi air)
		AudioServer.add_bus_effect(idx, eq)

		# 2. Warm buzzy radio saturation / grit
		var dist := AudioEffectDistortion.new()
		dist.mode = AudioEffectDistortion.MODE_OVERDRIVE
		dist.drive = 0.36
		dist.pre_gain = 4.0
		dist.post_gain = -3.0
		AudioServer.add_bus_effect(idx, dist)

		# 3. Tight comms compressor so every callout punches clearly over lasers & music
		var comp := AudioEffectCompressor.new()
		comp.threshold = -14.0
		comp.ratio = 5.0
		comp.attack_us = 2000.0
		comp.release_ms = 80.0
		comp.gain = 3.0
		AudioServer.add_bus_effect(idx, comp)
