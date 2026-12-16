extends Node

var _active_stems: Array[AudioStreamPlayer] = []
var _incoming_stems: Array[AudioStreamPlayer] = []
var _active_music_level: int = 0
var _incoming_music_level: int = 0
var _crossfade_ratio: float = 0.0
var _title_level_fade: Tween

const MUSIC_BPM := 116.0
const BEAT_SEC := 60.0 / MUSIC_BPM
const BAR_SEC := BEAT_SEC * 4.0
const CROSSFADE_START_RATIO := 0.15
const CROSSFADE_END_RATIO := 0.85
const MUSIC_STEM_DB := -3.0
const TITLE_TO_LEVEL_ONE_FADE := 0.2
const TITLE_RARE_DIR := "res://audio/music/level_0/random_rare"

@export_group("Title Rare Loops")
@export_range(0, 32, 1) var title_rare_warmup_loops := 2
@export var title_rare_guarantee_first := true
@export_range(0.0, 1.0, 0.01) var title_rare_chance := 0.80
@export_range(0.0, 1.0, 0.01) var title_rare_extra_layer_chance := 0.35
@export_range(0.0, 1.0, 0.01) var title_rare_all_layers_chance := 0.15
@export_range(-30.0, 0.0, 0.5) var title_rare_gain_db := -12.0 # Gain of the combined layer mix relative to 1.wav.

var _title_rare_stems: Array[AudioStreamPlayer] = []
var _title_rare_selected: Array[int] = []
var _title_rare_rng := RandomNumberGenerator.new()
var _title_last_position := 0.0
var _title_completed_loops := 0
var _title_rare_has_played := false
var _title_options_open := false
var _title_loop_counts := false

var _victory_music_player: AudioStreamPlayer = null

@export_group("Laser Synth")
@export_range(0.04, 0.5, 0.01) var laser_duration: float = 0.20
@export_range(80.0, 3500.0, 10.0) var laser_start_hz: float = 280.0
@export_range(30.0, 1200.0, 5.0) var laser_end_hz: float = 55.0
@export_range(0.15, 2.5, 0.05) var laser_drop_curve: float = 0.45
@export_enum("Pulse", "Sawtooth", "Sine", "Noise+Pulse") var laser_waveform: int = 2 # Sine/Sub-bass punch
@export_range(0.05, 0.5, 0.05) var laser_pulse_width: float = 0.45
@export_range(0.1, 1.0, 0.05) var laser_gain: float = 0.85

const ENGINE_HUM_MAX_VOLUME_DB: float = -10.0 # Adjust engine hum loudness here (-40.0 = quiet, -12.0 = loud)
const VICTORY_STOP_DURATION: float = 2.11
const SAMPLE_RATE := 16000
const ENEMY_SOUNDS := [
	"drone_loop", "enemy_laser", "eye_cannon_deploy", "eye_click", "eye_hum", "eye_lens_whir",
	"quad_wind", "tank_cannon", "tank_missile", "tank_rumble", "tank_thruster_burst", "wing_hum",
]

var _level_music: Dictionary = {}
var _current_speed: float = 0.0
var _max_speed: float = 1.0

var _sounds: Dictionary = {}

var _players: Array[AudioStreamPlayer] = []
var _next_player: int = 0

var _engine_player: AudioStreamPlayer
var _final_explosion_player: AudioStreamPlayer = null
var _isolated_stop_player: AudioStreamPlayer3D = null
var _isolated_stop_active: bool = false
var _victory_engine_locked: bool = false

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

	# 2. Create the dedicated "Music" bus (dry — volume faders only)
	var bus_idx := AudioServer.get_bus_index(&"Music")
	if bus_idx == -1:
		bus_idx = AudioServer.bus_count
		AudioServer.add_bus(bus_idx)
		AudioServer.set_bus_name(bus_idx, &"Music")
		AudioServer.set_bus_send(bus_idx, &"Master")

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
	_sounds["ui_beep"] = _gen_ui_beep(-8.0)
	_sounds["hull_hit"] = _gen_hull_hit()
	_sounds["pillar_growl"] = _gen_pillar_growl()
	_sounds["victory_growl"] = _gen_victory_growl()
	_sounds["pillar_shatter"] = _gen_pillar_shatter()
	_sounds["room_shatter"] = _gen_room_shatter()
	_sounds["exo_shatter"] = _gen_exo_shatter()
	_sounds["exo_liquid_splash"] = _gen_exo_liquid_splash()
	_sounds["exo_inferno"] = _gen_exo_inferno()
	_sounds["pillar_spit"] = _gen_pillar_spit(-50.0)
	_sounds["port_open"] = _gen_port_open(-16.0)
	_sounds["electric_buzz"] = _gen_electric_buzz(-10.0)
	_sounds["enemy_laser"] = _gen_enemy_laser()
	_sounds["ship_intro"] = _gen_ship_intro()
	_sounds["quad_wind"] = _gen_quad_wind()
	_sounds["tank_rumble"] = _gen_tank_rumble()
	_sounds["tank_cannon"] = _gen_tank_cannon()
	_sounds["tank_missile"] = _gen_tank_missile()
	_sounds["tank_thruster_burst"] = _gen_tank_thruster_burst()
	_sounds["wing_hum"] = _gen_wing_hum()
	_sounds["eye_hum"] = _gen_eye_hum()
	_sounds["eye_click"] = _gen_eye_click()
	_sounds["eye_lens_whir"] = _gen_eye_lens_whir()
	_sounds["eye_cannon_deploy"] = _gen_eye_cannon_deploy()

	if ResourceLoader.exists("res://audio/power_down.wav"):
		_sounds["victory_power_down"] = load("res://audio/power_down.wav")

	if ResourceLoader.exists("res://audio/octo_death.wav"):
		_sounds["octo_death"] = load("res://audio/octo_death.wav")

	if ResourceLoader.exists("res://audio/octo_saved.wav"):
		_sounds["octo_saved"] = load("res://audio/octo_saved.wav")

	if ResourceLoader.exists("res://audio/watoowatoo.wav"):
		_sounds["watoowatoo"] = load("res://audio/watoowatoo.wav")

	if ResourceLoader.exists("res://audio/cage_off.wav"):
		_sounds["cage_off"] = load("res://audio/cage_off.wav")

	if ResourceLoader.exists("res://audio/breach_explosion.wav"):
		_sounds["breach_explosion"] = load("res://audio/breach_explosion.wav")

	if ResourceLoader.exists("res://audio/voice/radio/critical.wav"):
		_sounds["critical"] = load("res://audio/voice/radio/critical.wav")

	if ResourceLoader.exists("res://audio/encore.wav"):
		_sounds["encore"] = load("res://audio/encore.wav")

	if ResourceLoader.exists("res://audio/voice/radio/life.wav"):
		_sounds["life"] = load("res://audio/voice/radio/life.wav")

	if ResourceLoader.exists("res://audio/voice/radio/missiles.wav"):
		_sounds["missiles"] = load("res://audio/voice/radio/missiles.wav")

	if ResourceLoader.exists("res://audio/voice/radio/homing_missiles.wav"):
		_sounds["homing_missiles"] = load("res://audio/voice/radio/homing_missiles.wav")

	if ResourceLoader.exists("res://audio/empty.wav"):
		_sounds["dry_fire"] = load("res://audio/empty.wav")

	if ResourceLoader.exists("res://audio/voice/radio/shield.wav"):
		_sounds["shield"] = load("res://audio/voice/radio/shield.wav")

	if ResourceLoader.exists("res://audio/voice/radio/regenerate.wav"):
		_sounds["regenerate"] = load("res://audio/voice/radio/regenerate.wav")

	if ResourceLoader.exists("res://audio/voice/radio/blast.wav"):
		_sounds["blast"] = load("res://audio/voice/radio/blast.wav")

	if ResourceLoader.exists("res://audio/voice/radio/turret.wav"):
		_sounds["turret"] = load("res://audio/voice/radio/turret.wav")

	if ResourceLoader.exists("res://audio/voice/radio/get_out.wav"):
		_sounds["get_out"] = load("res://audio/voice/radio/get_out.wav")

	if ResourceLoader.exists("res://audio/voice/radio/uh_oh.wav"):
		_sounds["uh_oh"] = load("res://audio/voice/radio/uh_oh.wav")

	if ResourceLoader.exists("res://audio/voice/radio/laser.wav"):
		_sounds["voice_laser"] = load("res://audio/voice/radio/laser.wav")

	if ResourceLoader.exists("res://audio/room_depression.wav"):
		_sounds["room_depression"] = load("res://audio/room_depression.wav")

	if ResourceLoader.exists("res://audio/lights_out.wav"):
		_sounds["lights_out"] = load("res://audio/lights_out.wav")

	if ResourceLoader.exists("res://audio/bonus.wav"):
		_sounds["bonus"] = load("res://audio/bonus.wav")

	if ResourceLoader.exists("res://audio/explosion.wav"):
		_sounds["blast_boom"] = load("res://audio/explosion.wav")

	if ResourceLoader.exists("res://audio/voice/enemy/deployed.wav"):
		_sounds["deployed_suffix"] = load("res://audio/voice/enemy/deployed.wav")

	if ResourceLoader.exists("res://audio/voice/enemy/room_compromised.wav"):
		_sounds["room_compromised"] = load("res://audio/voice/enemy/room_compromised.wav")

	for enemy_name in ["quad", "eye", "wing", "tank"]:
		var enemy_path := "res://audio/voice/enemy/%s.wav" % enemy_name
		if ResourceLoader.exists(enemy_path):
			_sounds["voice_" + enemy_name] = load(enemy_path)

	if ResourceLoader.exists("res://audio/voice/radio/locked.wav"):
		_sounds["target_locked"] = load("res://audio/voice/radio/locked.wav")

	if ResourceLoader.exists("res://audio/voice/radio/liberate_the_octos.wav"):
		_sounds["liberate_the_octos"] = load("res://audio/voice/radio/liberate_the_octos.wav")

	# Continuous bubbly propeller / thruster loop
	_engine_player = AudioStreamPlayer.new()
	_engine_player.bus = &"SFX"
	_engine_player.stream = _gen_engine_sound()
	_engine_player.volume_db = -14.0
	add_child(_engine_player)
	_engine_player.volume_db = ENGINE_HUM_MAX_VOLUME_DB - 6.0
	play_level_music(GameData.current_level)
	GameData.apply_audio_prefs()


func set_music_speed(current_speed: float, max_speed: float) -> void:
	_current_speed = current_speed
	_max_speed = maxf(max_speed, 0.001)
	update_music_intensity()


func _create_level_stems(level: int, initial_db: float) -> Array[AudioStreamPlayer]:
	var clamped_level := clampi(level, 0, 6)
	var stems: Array[AudioStreamPlayer] = []
	var stem_count := 2 if clamped_level == 0 else 3
	for i in range(1, stem_count + 1):
		var player := AudioStreamPlayer.new()
		player.name = "LevelMusic_%d_Stem_%d" % [clamped_level, i]
		player.bus = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
		player.volume_db = initial_db
		add_child(player)
		var path := "res://audio/music/level_%d/%d.wav" % [clamped_level, i]
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStream
			if stream:
				player.stream = stream
		if player.stream == null:
			if clamped_level == 0:
				player.queue_free()
				continue
			player.stream = _gen_synthwave_loop(clamped_level)
		stems.append(player)
	return stems


func _create_title_rare_stems() -> void:
	if _active_stems.is_empty():
		return
	var main_length := _active_stems[0].stream.get_length()
	var files := ResourceLoader.list_directory(TITLE_RARE_DIR)
	files.sort()
	for file_name in files:
		if file_name.get_extension().to_lower() != "wav":
			continue
		var path := TITLE_RARE_DIR.path_join(file_name)
		var wav := load(path) as AudioStreamWAV
		if wav == null:
			continue
		if not is_equal_approx(wav.get_length(), main_length) or wav.loop_mode != AudioStreamWAV.LOOP_FORWARD:
			push_warning("Title rare layer must be a forward loop matching 1.wav: " + path)
			continue
		var stem := AudioStreamPlayer.new()
		stem.name = "TitleRare_" + file_name.get_basename()
		stem.bus = &"Music"
		stem.stream = wav
		stem.volume_db = -80.0
		add_child(stem)
		_title_rare_stems.append(stem)


func _process(_delta: float) -> void:
	if _active_music_level == 0 and not _active_stems.is_empty() and _incoming_stems.is_empty() and _active_stems[0].playing:
		_advance_title_loop_clock(_active_stems[0].get_playback_position())


func _advance_title_loop_clock(position: float) -> void:
	var wrapped := position + 0.04 < _title_last_position
	_title_last_position = position
	if not wrapped:
		return
	if _title_loop_counts:
		_title_completed_loops += 1
	_title_loop_counts = not _title_options_open
	_title_rare_selected.clear()
	if not _title_options_open and _title_completed_loops >= title_rare_warmup_loops and not _title_rare_stems.is_empty():
		var guaranteed := title_rare_guarantee_first and not _title_rare_has_played
		if guaranteed or _title_rare_rng.randf() < title_rare_chance:
			_title_rare_has_played = true
			if _title_rare_rng.randf() < title_rare_all_layers_chance:
				for i in range(_title_rare_stems.size()):
					_title_rare_selected.append(i)
			else:
				var primary := _title_rare_rng.randi_range(0, _title_rare_stems.size() - 1)
				for i in range(_title_rare_stems.size()):
					if i == primary or _title_rare_rng.randf() < title_rare_extra_layer_chance:
						_title_rare_selected.append(i)
	_apply_title_rare_gain()


func _apply_title_rare_gain(fade: float = 1.0) -> void:
	# Divide the layer mix so stacking all tracks still has the same headroom.
	var layer_gain := db_to_linear(MUSIC_STEM_DB + title_rare_gain_db) * fade / float(maxi(_title_rare_selected.size(), 1))
	for i in range(_title_rare_stems.size()):
		_title_rare_stems[i].volume_db = linear_to_db(layer_gain) if layer_gain > 0.0001 and i in _title_rare_selected else -80.0


func _free_stems(stems: Array[AudioStreamPlayer]) -> void:
	for player in stems:
		if is_instance_valid(player):
			player.stop()
			player.queue_free()
	stems.clear()


func play_level_music(level: int) -> void:
	if GameData.show_splash:
		return
	var clamped_level := clampi(level, 1, 6)
	if _incoming_music_level == clamped_level and not _incoming_stems.is_empty():
		return
	if _active_music_level == clamped_level and not _active_stems.is_empty():
		return

	stop_level_music()
	_active_music_level = clamped_level
	_crossfade_ratio = 0.0
	_active_stems = _create_level_stems(clamped_level, -80.0)
	if not _active_stems.is_empty():
		_active_stems[0].volume_db = MUSIC_STEM_DB
	for player in _active_stems:
		player.play()
	update_music_intensity()


func play_music_from_title(level: int) -> void:
	if level != 1 or _active_music_level != 0 or _active_stems.is_empty():
		play_level_music(level)
		return
	if is_instance_valid(_title_level_fade):
		return

	prepare_tunnel_crossfade(level)
	_set_music_crossfade_ratio(0.0)
	_title_level_fade = create_tween()
	_title_level_fade.tween_method(_set_music_crossfade_ratio, 0.0, 1.0, TITLE_TO_LEVEL_ONE_FADE)
	_title_level_fade.tween_callback(func() -> void:
		_title_level_fade = null
		commit_tunnel_crossfade()
	)


func prepare_tunnel_crossfade(next_level: int) -> void:
	var clamped_level := clampi(next_level, 1, 6)
	if _active_music_level == clamped_level or _incoming_music_level == clamped_level:
		return

	_free_stems(_incoming_stems)
	_incoming_music_level = clamped_level
	_crossfade_ratio = 0.0
	_incoming_stems = _create_level_stems(clamped_level, -80.0)

	var start_offset := 0.0
	if not _active_stems.is_empty() and is_instance_valid(_active_stems[0]) and _active_stems[0].playing:
		var active_pos := _active_stems[0].get_playback_position()
		start_offset = fmod(active_pos, BAR_SEC)

	for player in _incoming_stems:
		player.play(start_offset)


func set_tunnel_crossfade(normalized_tunnel_progress: float) -> void:
	_set_music_crossfade_ratio(smoothstep(CROSSFADE_START_RATIO, CROSSFADE_END_RATIO, clampf(normalized_tunnel_progress, 0.0, 1.0)))


func _set_music_crossfade_ratio(ratio: float) -> void:
	_crossfade_ratio = ratio
	update_music_intensity()


func commit_tunnel_crossfade() -> void:
	if _incoming_stems.is_empty():
		return
	_free_stems(_title_rare_stems)
	_title_rare_selected.clear()
	_free_stems(_active_stems)
	_active_stems = _incoming_stems
	_incoming_stems = []
	_active_music_level = _incoming_music_level
	_incoming_music_level = 0
	_crossfade_ratio = 0.0
	update_music_intensity()


func play_menu_music(options_open: bool = false) -> void:
	var start_stems := _active_music_level != 0 or _active_stems.is_empty() or is_instance_valid(_title_level_fade)
	if start_stems:
		stop_level_music()
		_active_stems = _create_level_stems(0, -80.0)
		_create_title_rare_stems()
		_title_loop_counts = not options_open
	_title_options_open = options_open
	if options_open:
		_title_loop_counts = false
		_title_rare_selected.clear()
		_apply_title_rare_gain()
	var weights := Vector3(0.0, 1.0, 0.0) if options_open and _active_stems.size() > 1 else Vector3(1.0, 0.0, 0.0)
	_apply_stem_weights(_active_stems, weights, db_to_linear(MUSIC_STEM_DB))
	if start_stems:
		for stem in _active_stems + _title_rare_stems:
			stem.play()


func stop_level_music() -> void:
	if is_instance_valid(_title_level_fade):
		_title_level_fade.kill()
		_title_level_fade = null
	_free_stems(_title_rare_stems)
	_title_rare_selected.clear()
	_title_last_position = 0.0
	_title_completed_loops = 0
	_title_rare_has_played = false
	_title_options_open = false
	_title_loop_counts = false
	_free_stems(_active_stems)
	_free_stems(_incoming_stems)
	_active_music_level = 0
	_incoming_music_level = 0
	_crossfade_ratio = 0.0


func play_victory_music_crossfade(duration: float = 6.0) -> void:
	if is_instance_valid(_victory_music_player):
		return
	var path := "res://audio/music/victory.wav"
	if not ResourceLoader.exists(path):
		return
	var stream := load(path) as AudioStreamWAV
	if stream == null:
		return

	# Configure Forward loop in victory.wav's Import dock instead.

	_victory_music_player = AudioStreamPlayer.new()
	_victory_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_victory_music_player.bus = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
	_victory_music_player.stream = stream
	_victory_music_player.volume_db = -80.0
	add_child(_victory_music_player)
	_victory_music_player.play()

	var tween := create_tween().set_parallel(true)
	for stem in _active_stems + _incoming_stems:
		if is_instance_valid(stem):
			tween.tween_property(stem, "volume_db", -80.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_victory_music_player, "volume_db", -2.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tween.finished

	stop_level_music()


func set_music_enabled(enabled: bool) -> void:
	var bus_idx := AudioServer.get_bus_index(&"Music")
	if bus_idx >= 0:
		AudioServer.set_bus_mute(bus_idx, not enabled)


func _bus_for_sound(sound_name: String, stream: AudioStream) -> StringName:
	if stream.resource_path.begins_with("res://audio/voice/"):
		return &"Radio"
	return &"Enemy" if sound_name in ENEMY_SOUNDS else &"SFX"


func play(sound_name: String, volume_db: float = -4.0, pitch_variance: float = 0.08) -> void:
	if _isolated_stop_active:
		return
	if not _sounds.has(sound_name):
		return

	var p: AudioStreamPlayer = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = _sounds[sound_name]
	var generated_volume_db := float(p.stream.get_meta(&"volume_db", 0.0))
	p.volume_db = volume_db + generated_volume_db
	p.pitch_scale = randf_range(1.0 - pitch_variance, 1.0 + pitch_variance)
	p.bus = _bus_for_sound(sound_name, p.stream)
	p.play()


func play_exo_liquid_splash(volume_db: float = 0.5, pitch_variance: float = 0.08) -> void:
	if _isolated_stop_active:
		return
	var stream := _sounds.get("exo_liquid_splash", null) as AudioStream
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.bus = &"SFX"
	player.stream = stream
	player.volume_db = volume_db + float(stream.get_meta(&"volume_db", 0.0))
	player.pitch_scale = randf_range(1.0 - pitch_variance, 1.0 + pitch_variance)
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func play_exo_inferno(volume_db: float = 2.0, pitch_variance: float = 0.06) -> void:
	if _isolated_stop_active:
		return
	var stream := _sounds.get("exo_inferno", null) as AudioStream
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.bus = &"SFX"
	player.stream = stream
	player.volume_db = volume_db + float(stream.get_meta(&"volume_db", 0.0))
	player.pitch_scale = randf_range(1.0 - pitch_variance, 1.0 + pitch_variance)
	player.finished.connect(player.queue_free)
	add_child(player)
	player.play()


func play_new_weapon(weapon_sound: String) -> void:
	play(weapon_sound, 2.5, 0.0)


func play_enemy_deployed(enemy_name: String, world_pos: Vector3 = Vector3.ZERO) -> void:
	if voice_muted or get_tree().paused:
		return
	var key := "voice_" + enemy_name.to_lower().replace(" ", "_")
	var name_stream := _sounds.get(key, null) as AudioStreamWAV
	var suffix_stream := _sounds.get("deployed_suffix", null) as AudioStreamWAV
	if name_stream == null:
		return

	var combined: AudioStreamWAV = name_stream
	if suffix_stream != null:
		combined = _concat_wavs(name_stream, suffix_stream)

	_play_spatial_pa(combined, world_pos, 4.5)


func _concat_wavs(a: AudioStreamWAV, b: AudioStreamWAV) -> AudioStreamWAV:
	if a.format != AudioStreamWAV.FORMAT_16_BITS or a.stereo:
		return a
	var b_pcm := _resample_16bit_mono(b, a.mix_rate) if (a.mix_rate != b.mix_rate or a.format != b.format or a.stereo != b.stereo) else b.data

	var trim_bytes := mini(int(a.mix_rate * 0.08) * 2, a.data.size() / 3)
	var a_slice := a.data.slice(0, a.data.size() - trim_bytes)

	var merged := PackedByteArray()
	merged.append_array(a_slice)
	merged.append_array(b_pcm)

	var out := AudioStreamWAV.new()
	out.format = AudioStreamWAV.FORMAT_16_BITS
	out.mix_rate = a.mix_rate
	out.stereo = false
	out.loop_mode = AudioStreamWAV.LOOP_DISABLED
	out.data = merged
	return out


func _resample_16bit_mono(src: AudioStreamWAV, target_rate: int) -> PackedByteArray:
	var src_samples := src.data.size() / 2
	if src_samples <= 1:
		return src.data
	var dst_samples := int(roundf(float(src_samples) * float(target_rate) / float(src.mix_rate)))
	var out := PackedByteArray()
	out.resize(dst_samples * 2)
	for i in range(dst_samples):
		var pos := float(i) * float(src_samples - 1) / float(maxi(dst_samples - 1, 1))
		var i0 := int(pos)
		var i1 := mini(i0 + 1, src_samples - 1)
		var frac := pos - float(i0)
		var s0 := src.data.decode_s16(i0 * 2)
		var s1 := src.data.decode_s16(i1 * 2)
		var s := int(lerpf(float(s0), float(s1), frac))
		out.encode_s16(i * 2, s)
	return out


func create_attached_sound(sound_name: String, anchor: Node, volume_db: float, pitch: float = 1.0) -> AudioStreamPlayer:
	var stream := get_stream(sound_name)
	if stream == null or not is_instance_valid(anchor):
		return null
	var player := AudioStreamPlayer.new()
	player.bus = _bus_for_sound(sound_name, stream)
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	anchor.add_child(player)
	return player


func start_attached_sound(player: AudioStreamPlayer, from_position: float = 0.0) -> void:
	if not _isolated_stop_active and is_instance_valid(player):
		player.play(from_position)


func stop_attached_sound(player: AudioStreamPlayer) -> void:
	if is_instance_valid(player):
		player.stop()


func play_attached_one_shot(sound_name: String, anchor: Node, volume_db: float, pitch: float) -> void:
	if _isolated_stop_active:
		return
	var player := create_attached_sound(sound_name, anchor, volume_db, pitch)
	if player != null:
		player.finished.connect(player.queue_free)
		start_attached_sound(player)


func play_attached_spatial_sound(sound_name: String, anchor: Node3D, local_position: Vector3, volume_db: float, unit_size: float, max_distance: float, pitch: float, panning: float = 1.0) -> AudioStreamPlayer3D:
	if _isolated_stop_active or not is_instance_valid(anchor):
		return null
	var stream := get_stream(sound_name)
	if stream == null:
		return null
	var player := AudioStreamPlayer3D.new()
	player.bus = _bus_for_sound(sound_name, stream)
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = pitch
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.panning_strength = panning
	player.position = local_position
	anchor.add_child(player)
	player.play()
	return player


func play_spatial_one_shot(sound_name: String, world_position: Vector3, volume_db: float, unit_size: float, max_distance: float, pitch: float) -> void:
	var scene := get_tree().current_scene as Node3D
	if not is_instance_valid(scene):
		return
	var player := play_attached_spatial_sound(sound_name, scene, scene.to_local(world_position), volume_db, unit_size, max_distance, pitch)
	if player != null:
		player.finished.connect(player.queue_free)


func play_spatial_loop(sound_name: String, anchor: Node3D, local_position: Vector3, volume_db: float, unit_size: float, max_distance: float) -> AudioStreamPlayer3D:
	if _isolated_stop_active or not is_instance_valid(anchor):
		return null
	var source := _sounds.get(sound_name) as AudioStreamWAV
	if source == null:
		return null
	var stream := source.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	var player := AudioStreamPlayer3D.new()
	player.bus = _bus_for_sound(sound_name, source)
	player.stream = stream
	player.volume_db = volume_db
	player.max_db = 0.0
	player.unit_size = unit_size
	player.max_distance = max_distance
	player.position = local_position
	anchor.add_child(player)
	player.play()
	return player


func fade_out_spatial_loop(player: AudioStreamPlayer3D, duration: float) -> void:
	if not is_instance_valid(player) or not player.playing:
		return
	var fade := player.create_tween()
	fade.tween_property(player, "volume_db", -60.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fade.tween_callback(player.stop)


func _play_spatial_pa(stream: AudioStream, world_pos: Vector3, vol_db: float = 3.5) -> AudioStreamPlayer3D:
	if _isolated_stop_active:
		return null
	var root := get_tree().current_scene
	if root == null:
		return null
	var p3d := AudioStreamPlayer3D.new()
	p3d.bus = &"Radio"
	p3d.stream = stream
	p3d.volume_db = vol_db
	p3d.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	p3d.panning_strength = 1.8
	root.add_child(p3d)
	p3d.global_position = world_pos
	p3d.play()
	get_tree().create_timer(maxf(stream.get_length() + 0.25, 0.6), false).timeout.connect(p3d.queue_free)
	return p3d


func stop_all_sfx() -> void:
	stop_engine()
	for p in _players:
		if is_instance_valid(p) and p.playing:
			p.stop()
	if is_instance_valid(_final_explosion_player):
		_final_explosion_player.stop()
		_final_explosion_player.queue_free()
		_final_explosion_player = null


func play_isolated_stop_at(world_position: Vector3) -> void:
	_victory_engine_locked = true
	_isolated_stop_active = true
	stop_level_music()
	for player in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
		if is_instance_valid(player):
			player.stop()
	for player in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
		if is_instance_valid(player):
			player.stop()
	if is_instance_valid(_isolated_stop_player):
		_isolated_stop_player.queue_free()
	var path := "res://audio/stop.wav"
	if not ResourceLoader.exists(path):
		_isolated_stop_active = false
		return

	_isolated_stop_player = AudioStreamPlayer3D.new()
	_isolated_stop_player.name = "VictoryStopSound"
	_isolated_stop_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_isolated_stop_player.bus = &"SFX"
	_isolated_stop_player.stream = load(path)
	_isolated_stop_player.volume_db = 5.0
	_isolated_stop_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_isolated_stop_player.unit_size = 80.0
	_isolated_stop_player.max_distance = 600.0
	get_tree().current_scene.add_child(_isolated_stop_player)
	_isolated_stop_player.global_position = world_position
	_isolated_stop_player.finished.connect(_finish_isolated_stop)
	get_tree().create_timer(VICTORY_STOP_DURATION).timeout.connect(_finish_isolated_stop)
	_isolated_stop_player.play()


func _finish_isolated_stop() -> void:
	_isolated_stop_active = false
	if not is_instance_valid(_isolated_stop_player):
		return
	_isolated_stop_player.stop()
	_isolated_stop_player.queue_free()
	_isolated_stop_player = null


func play_final_explosion(max_duration: float = 3.0) -> void:
	var path := "res://audio/final_explosion.wav"
	if not ResourceLoader.exists(path):
		return
	if is_instance_valid(_final_explosion_player):
		_final_explosion_player.stop()
		_final_explosion_player.queue_free()
	_final_explosion_player = AudioStreamPlayer.new()
	_final_explosion_player.process_mode = Node.PROCESS_MODE_ALWAYS
	_final_explosion_player.bus = &"SFX"
	_final_explosion_player.stream = load(path)
	_final_explosion_player.volume_db = 4.0
	add_child(_final_explosion_player)
	_final_explosion_player.play()

	var fade_duration := minf(0.2, max_duration)
	await get_tree().create_timer(maxf(max_duration - fade_duration, 0.0)).timeout
	if not is_instance_valid(_final_explosion_player):
		return
	var player := _final_explosion_player
	var tween := create_tween()
	tween.tween_property(player, "volume_db", -80.0, fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tween.finished
	if is_instance_valid(player):
		player.stop()
		player.queue_free()
	if _final_explosion_player == player:
		_final_explosion_player = null


func stop_engine() -> void:
	if is_instance_valid(_engine_player):
		_engine_player.stop()


func update_engine(speed_ratio: float, is_boosting: bool, is_active: bool = true) -> void:
	if _victory_engine_locked:
		stop_engine()
		return
	var clamped_speed := clampf(speed_ratio, 0.0, 1.0)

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

func _make_wav(samples: PackedByteArray, volume_db: float = 0.0) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_8_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = samples
	wav.set_meta(&"volume_db", volume_db)
	return wav

func _gen_engine_sound(volume_db: float = 0.0) -> AudioStreamWAV:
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

	var wav := _make_wav(data, volume_db)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _gen_laser(volume_db: float = 0.0) -> AudioStreamWAV:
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

	return _make_wav(data, volume_db)


func _gen_missile(volume_db: float = 0.0) -> AudioStreamWAV:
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
	return _make_wav(data, volume_db)

func _gen_explosion(volume_db: float = 0.0) -> AudioStreamWAV:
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
	return _make_wav(data, volume_db)

func _gen_ring_pass(volume_db: float = 0.0) -> AudioStreamWAV:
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
	return _make_wav(data, volume_db)


func _gen_pillar_warn(volume_db: float = 0.0) -> AudioStreamWAV:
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
	return _make_wav(data, volume_db)

func _gen_pillar_slam(volume_db: float = 0.0) -> AudioStreamWAV:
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
	return _make_wav(data, volume_db)


func _gen_lock_on(volume_db: float = 0.0) -> AudioStreamWAV:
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

	return _make_wav(data, volume_db)


func _gen_ui_beep(volume_db: float = 0.0) -> AudioStreamWAV:
	# Soft, crisp HUD UI tap (0.055s dual-harmonic chime with smooth envelope)
	var count := int(SAMPLE_RATE * 0.055)
	var data := PackedByteArray()
	data.resize(count)
	var p1 := 0.0
	var p2 := 0.0

	for i in range(count):
		var t := float(i) / float(count)
		var freq := lerpf(980.0, 1320.0, t)
		p1 += freq / SAMPLE_RATE
		p2 += (freq * 1.5) / SAMPLE_RATE
		var env := sin(minf(t * 6.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.6)
		var wave := sin(p1 * TAU) * 0.7 + sin(p2 * TAU) * 0.25
		data[i] = int(clampf(wave * env * 0.55, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_hull_hit(volume_db: float = 0.0) -> AudioStreamWAV:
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

	return _make_wav(data, volume_db)

func _gen_pillar_growl(volume_db: float = 0.0) -> AudioStreamWAV:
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

	return _make_wav(data, volume_db)

func _gen_victory_growl(volume_db: float = 0.0) -> AudioStreamWAV:
	# Deeper, louder final-sector reactor growl with a long sub-bass decay.
	var count := int(SAMPLE_RATE * GameData.VICTORY_GROWL_DURATION)
	var data := PackedByteArray()
	data.resize(count)
	var sub_phase := 0.0
	var growl_phase := 0.0
	var pulse_phase := 0.0
	var filtered_noise := 0.0

	for i in range(count):
		var t := float(i) / float(count)
		var sub_hz := lerpf(25.0, 18.0, t) + sin(t * TAU * 1.5) * 2.5
		var growl_hz := lerpf(39.0, 29.0, t) + sin(t * TAU * 2.2) * 4.0
		sub_phase += sub_hz / SAMPLE_RATE
		growl_phase += growl_hz / SAMPLE_RATE
		pulse_phase += lerpf(3.6, 1.8, t) / SAMPLE_RATE

		filtered_noise = lerpf(filtered_noise, randf_range(-1.0, 1.0), 0.035)
		var sub := sin(sub_phase * TAU) * 0.72
		var rough := (fmod(growl_phase, 1.0) * 2.0 - 1.0) * 0.34
		var pulse := 0.72 + sin(pulse_phase * TAU) * 0.28
		var attack := smoothstep(0.0, 0.12, t)
		var release_env := pow(1.0 - t, 0.32)
		var mixed_sample := (sub + rough + filtered_noise * 0.24) * pulse * attack * release_env
		data[i] = int(clampf(mixed_sample * 1.28, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_pillar_shatter(volume_db: float = 0.0) -> AudioStreamWAV:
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

	return _make_wav(data, volume_db)

func _gen_room_shatter(volume_db: float = 0.0) -> AudioStreamWAV:
	# Full-room collapse: initial tectonic impact, cascading cracks, and a long debris tail.
	var duration := GameData.VICTORY_ROOM_SHATTER_DURATION
	var count := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count)
	var sub_phase := 0.0
	var ring_phase := 0.0
	var low_noise := 0.0
	var previous_noise := 0.0

	for i in range(count):
		var seconds := float(i) / SAMPLE_RATE
		var t := seconds / duration
		var noise := randf_range(-1.0, 1.0)
		var crack := noise - previous_noise
		previous_noise = noise
		low_noise = lerpf(low_noise, noise, 0.028)

		sub_phase += lerpf(43.0, 19.0, t) / SAMPLE_RATE
		ring_phase += lerpf(760.0, 180.0, t) / SAMPLE_RATE
		var impact := sin(sub_phase * TAU) * exp(-t * 5.4) * 0.92
		var debris := low_noise * pow(1.0 - t, 0.72) * 0.72
		var crystal := sin(ring_phase * TAU) * exp(-t * 7.5) * 0.34
		var cascade := 0.0
		for strike in range(7):
			var strike_time := 0.10 + float(strike) * 0.31
			var strike_age := maxf(seconds - strike_time, 0.0)
			if seconds >= strike_time:
				cascade += crack * exp(-strike_age * 13.0) * (0.46 - float(strike) * 0.035)

		var mixed_sample := impact + debris + crystal + cascade
		data[i] = int(clampf(mixed_sample, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_exo_shatter(volume_db: float = 0.0) -> AudioStreamWAV:
	# Crisp high-tech energy lattice snap + cascading harmonic vertex chimes (0.55s)
	var count := int(SAMPLE_RATE * 0.55)
	var data := PackedByteArray()
	data.resize(count)
	var p1 := 0.0
	var p2 := 0.0
	var p3 := 0.0
	var prev_noise := 0.0

	for i in range(count):
		var t := float(i) / count
		# Tight initial plasma discharge snap (first 40ms)
		var noise := randf_range(-1.0, 1.0)
		var hp := noise - prev_noise
		prev_noise = noise
		var snap := hp * exp(-t * 38.0) * 0.7

		# Descending harmonic vertex pings (1850 Hz -> 920 Hz arpeggiated steps)
		var step := int(t * 18.0)
		var f1 := 1960.0 - fmod(float(step * 317), 980.0)
		var f2 := 2640.0 - fmod(float(step * 491), 1240.0)
		var f3 := lerpf(320.0, 95.0, pow(t, 0.4)) # Clean sub-thump
		p1 += f1 / SAMPLE_RATE
		p2 += f2 / SAMPLE_RATE
		p3 += f3 / SAMPLE_RATE

		var chime := (sin(p1 * TAU) * 0.45 + sin(p2 * TAU) * 0.35) * pow(1.0 - t, 1.6)
		var sub := sin(p3 * TAU) * exp(-t * 14.0) * 0.45
		data[i] = int(clampf(snap + chime + sub, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_exo_liquid_splash(volume_db: float = 0.0) -> AudioStreamWAV:
	# Wet impact, low liquid body, and descending bubble pops (0.85s).
	var count := int(SAMPLE_RATE * 0.85)
	var data := PackedByteArray()
	data.resize(count)
	var filtered_noise := 0.0
	var low_phase := 0.0
	var bubble_phase_1 := 0.0
	var bubble_phase_2 := 0.0
	var bubble_phase_3 := 0.0

	for i in range(count):
		var t := float(i) / count
		var noise := randf_range(-1.0, 1.0)
		filtered_noise += (noise - filtered_noise) * 0.055

		var low_frequency := lerpf(145.0, 42.0, pow(t, 0.42))
		low_phase += low_frequency / SAMPLE_RATE
		var liquid_thump := sin(low_phase * TAU) * exp(-t * 9.5) * 0.72
		var wet_slap := filtered_noise * exp(-t * 6.2) * 1.55
		var suction := filtered_noise * sin(t * 31.0) * pow(1.0 - t, 1.8) * 0.52

		bubble_phase_1 += lerpf(470.0, 180.0, t) / SAMPLE_RATE
		bubble_phase_2 += lerpf(360.0, 130.0, t) / SAMPLE_RATE
		bubble_phase_3 += lerpf(620.0, 220.0, t) / SAMPLE_RATE
		var bubble_env_1 := exp(-(t - 0.14) * 18.0) if t >= 0.14 else 0.0
		var bubble_env_2 := exp(-(t - 0.29) * 22.0) if t >= 0.29 else 0.0
		var bubble_env_3 := exp(-(t - 0.47) * 25.0) if t >= 0.47 else 0.0
		var bubbles := sin(bubble_phase_1 * TAU) * bubble_env_1 * 0.34
		bubbles += sin(bubble_phase_2 * TAU) * bubble_env_2 * 0.28
		bubbles += sin(bubble_phase_3 * TAU) * bubble_env_3 * 0.22

		var sample := liquid_thump + wet_slap + suction + bubbles
		data[i] = int(clampf(sample, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_exo_inferno(volume_db: float = 0.0) -> AudioStreamWAV:
	# Layered final-sector detonation: deep boom, flame roar, and sharp ember crackle (1.25s).
	var count := int(SAMPLE_RATE * 1.25)
	var data := PackedByteArray()
	data.resize(count)
	var boom_phase := 0.0
	var second_boom_phase := 0.0
	var filtered_noise := 0.0
	var previous_noise := 0.0

	for i in range(count):
		var t := float(i) / count
		var noise := randf_range(-1.0, 1.0)
		filtered_noise += (noise - filtered_noise) * 0.035
		var high_noise := noise - previous_noise
		previous_noise = noise

		var boom_frequency := lerpf(105.0, 28.0, pow(t, 0.38))
		boom_phase += boom_frequency / SAMPLE_RATE
		var boom := sin(boom_phase * TAU) * exp(-t * 5.4) * 0.82

		var second_t := maxf(0.0, t - 0.16)
		second_boom_phase += lerpf(78.0, 24.0, clampf(second_t * 2.2, 0.0, 1.0)) / SAMPLE_RATE
		var second_env := exp(-second_t * 7.0) if t >= 0.16 else 0.0
		var second_boom := sin(second_boom_phase * TAU) * second_env * 0.46

		var roar_env := minf(t * 22.0, 1.0) * pow(1.0 - t, 1.35)
		var flame_roar := filtered_noise * roar_env * 2.2
		var crackle_gate := pow(maxf(0.0, sin(t * 173.0) * sin(t * 311.0)), 5.0)
		var crackle := high_noise * crackle_gate * pow(1.0 - t, 1.8) * 0.72
		var sample := boom + second_boom + flame_roar + crackle
		data[i] = int(clampf(sample, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_electric_buzz(volume_db: float = 0.0) -> AudioStreamWAV:
	# High-frequency plasma sizzle & erratic arc crackles with zero sub-bass (~1.0s)
	var count := int(SAMPLE_RATE * 1.0)
	var data := PackedByteArray()
	data.resize(count)
	var phase_hi := 0.0
	var phase_mod := 0.0
	var snap_env := 0.0
	var prev_raw := 0.0

	for i in range(count):
		var t := float(i) / float(count)
		# Quick ignition, sustained erratic sputtering body, clean tail
		var env := minf(t * 35.0, 1.0) * pow(1.0 - t, 0.55)
		# Occasional micro-dropouts so the 1s arc sputters organically
		var sputter := 0.25 if sin(t * 47.0 + sin(t * 19.0) * 3.0) < -0.65 else 1.0

		# High-pitched 420Hz/1260Hz thin corona buzz (no 60Hz/180Hz bass)
		phase_hi += 420.0 / SAMPLE_RATE
		phase_mod += 1260.0 / SAMPLE_RATE
		var thin_buzz := ((1.0 if fmod(phase_hi, 1.0) < 0.18 else -0.18) * 0.18) + (sin(phase_mod * TAU) * 0.12)

		# Crisp high-voltage spark pops
		if randf() < 0.022:
			snap_env = randf_range(0.5, 1.0)
		snap_env *= 0.88
		var crackle := randf_range(-1.0, 1.0) * snap_env * 0.9

		# Simple 1-pole high-pass filter to completely remove low-end rumble
		var raw := (thin_buzz + crackle) * env * sputter
		var hp := raw - prev_raw * 0.92
		prev_raw = raw

		data[i] = int(clampf(hp * 1.35, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_pillar_spit(volume_db: float = 0.0) -> AudioStreamWAV:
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

	return _make_wav(data, volume_db)

func _gen_port_open(volume_db: float = 0.0) -> AudioStreamWAV:
	# Deep electric servo door hum + pneumatic seal hiss (0.95s)
	var duration := 0.95
	var count := int(SAMPLE_RATE * duration)
	var data := PackedByteArray()
	data.resize(count)

	var p_base := 0.0
	var p_hum := 0.0
	var lp_air := 0.0
	var prev_air := 0.0

	for i in range(count):
		var t := float(i) / count

		# 1. Smooth electric drive motor hum (60 Hz + 120 Hz transformer harmonic, subtle spin-up/down)
		var spin := 1.0 - 0.12 * pow(t - 0.45, 2.0)
		p_base += (62.0 * spin) / SAMPLE_RATE
		p_hum += (124.0 * spin) / SAMPLE_RATE
		var hum_env := sin(minf(t * 7.0, 1.0) * PI * 0.5) * sin(minf((1.0 - t) * 4.5, 1.0) * PI * 0.5)
		var electric_hum := (sin(p_base * TAU) * 0.65 + sin(p_hum * TAU) * 0.28 + sin(p_hum * TAU * 1.5) * 0.12) * hum_env

		# 2. Pneumatic seal depressurization (initial hiss burst + soft air slide)
		var noise := randf_range(-1.0, 1.0)
		lp_air = lerpf(lp_air, noise, 0.22)
		var bp_air := lp_air - prev_air
		prev_air = lp_air
		var seal_burst := exp(-t * 14.0) * 0.65
		var slide_air := hum_env * 0.28
		var pneumatic := (bp_air * 1.6 + lp_air * 0.35) * (seal_burst + slide_air)

		# 3. Soft cushioned end-stop thump when door reaches full open
		var stop_t := maxf(t - 0.80, 0.0)
		var cushion_stop := sin(stop_t * 280.0) * exp(-stop_t * 32.0) * (0.45 if t >= 0.80 else 0.0)

		var mix := electric_hum + pneumatic + cushion_stop
		data[i] = int(clampf(mix * 1.1, -1.0, 1.0) * 127.0)

	return _make_wav(data, volume_db)


func _gen_enemy_laser(volume_db: float = 0.0) -> AudioStreamWAV:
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
	return _make_wav(data, volume_db)

func _gen_synthwave_loop(lvl_num: int = 1, volume_db: float = 0.0) -> AudioStreamWAV:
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

	var wav := _make_wav(data, volume_db)
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = count
	return wav


func _gen_ship_intro(volume_db: float = 0.0) -> AudioStreamWAV:
	var sample_rate := 22050
	var duration := 1.65
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	# State-variable bandpass filter state for smooth resonant air whoosh
	var bp_low := 0.0
	var bp_band := 0.0
	var phase_sub := 0.0
	var phase_turb := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var norm := clampf(t / duration, 0.0, 1.0)

		# Smoothly swells up to 62% of the fly-in, then decelerates into idle hover
		var swell := sin(pow(norm, 0.72) * PI)
		var decel_tail := 1.0 - smoothstep(0.65, 1.0, norm)

		# 1. Resonant air-rush sweep (140 Hz -> 1650 Hz -> settles to 240 Hz)
		var sweep_hz := lerpf(140.0, 1650.0, sin(norm * PI * 0.85))
		var f := 2.0 * sin(PI * clampf(sweep_hz, 40.0, 6000.0) / float(sample_rate))
		var q := 0.28 # Rich airy resonance
		var noise := randf_range(-1.0, 1.0)
		bp_low += f * bp_band
		var bp_high := noise - bp_low - q * bp_band
		bp_band += f * bp_high
		var air_whoosh := bp_band * swell * 0.75

		# 2. Sub-bass thruster rumble (42 Hz -> 76 Hz -> 48 Hz)
		var sub_hz := lerpf(42.0, 76.0, sin(norm * PI * 0.8))
		phase_sub = fmod(phase_sub + sub_hz / float(sample_rate), 1.0)
		var sub_wave := sin(TAU * phase_sub) * swell * 0.42

		# 3. Sleek sci-fi turbine harmonic whine (190 Hz -> 520 Hz, fading as ship brakes)
		var turb_hz := lerpf(190.0, 520.0, pow(norm, 1.15))
		phase_turb = fmod(phase_turb + turb_hz / float(sample_rate), 1.0)
		var turb_wave := sin(TAU * phase_turb) * decel_tail * swell * 0.16

		var sig := tanh((air_whoosh + sub_wave + turb_wave) * 1.15) * 0.85
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func get_stream(sound_name: String) -> AudioStream:
	return _sounds.get(sound_name, null)


func _gen_quad_wind(volume_db: float = -9.0) -> AudioStreamWAV:
	# Seamless 1.0s airy, "windy" quadcopter downwash & soft rotor flutter (non-obnoxious)
	var sample_rate := 22050
	var duration := 1.0
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)

	# Bandpass 1: Low-mid rotor downwash (~250 Hz)
	var lp1 := 0.0
	var bp1 := 0.0
	var f1 := 2.0 * sin(PI * 250.0 / float(sample_rate))

	# Bandpass 2: Soft airy wind rush (~620 Hz)
	var lp2 := 0.0
	var bp2 := 0.0
	var f2 := 2.0 * sin(PI * 620.0 / float(sample_rate))

	for i in range(samples):
		var t := float(i) / float(sample_rate)

		# 1. Warm, muted brushless motor fundamental (66, 68, 69, 71 Hz - pure sines, zero buzz)
		var m1 := sin(TAU * 66.0 * t)
		var m2 := sin(TAU * 68.0 * t)
		var m3 := sin(TAU * 69.0 * t)
		var m4 := sin(TAU * 71.0 * t)
		var soft_hum := (m1 + m2 + m3 + m4) * 0.075

		# 2. Gentle blade-pass air chop modulation (26 Hz & 29 Hz subtle flutter)
		var air_flutter := 0.84 + 0.10 * sin(TAU * 26.0 * t) + 0.06 * sin(TAU * 29.0 * t)

		# 3. Dual bandpass filtered noise for "windy" rotor wash
		var noise := randf_range(-1.0, 1.0)
		lp1 += f1 * bp1
		var hp1 := noise - lp1 - 0.55 * bp1
		bp1 += f1 * hp1

		lp2 += f2 * bp2
		var hp2 := noise - lp2 - 0.72 * bp2
		bp2 += f2 * hp2

		var wind_wash := (bp1 * 0.46 + bp2 * 0.24) * air_flutter

		var sig := tanh((soft_hum + wind_wash) * 1.1) * 0.68 * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_tank_rumble(volume_db: float = -2.0) -> AudioStreamWAV:
	# Seamless 1.0s heavy avionic gunship turbine + deep rotor-blade thump (KISS, audible on all speakers)
	var sample_rate := 22050
	var duration := 1.0
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)
	var lp := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)

		# 1. Heavy avionic twin-turbine core (76 Hz + 114 Hz fifth + 152 Hz octave)
		var turb := sin(TAU * 76.0 * t) * 0.45 + sin(TAU * 114.0 * t) * 0.30 + sin(TAU * 152.0 * t) * 0.18

		# 2. Slow, heavy gunship rotor-blade thump (11 Hz pulse)
		var blade_thump := 0.72 + 0.28 * sin(TAU * 11.0 * t)

		# 3. Warm jet-wash air rumble (low-passed noise around ~220 Hz)
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.075)

		var sig := tanh((turb * blade_thump + lp * 0.55) * 1.25) * 0.78 * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_wing_hum(volume_db: float = -3.0) -> AudioStreamWAV:
	# Seamless 1.0s sleek electric ducted-fan hum + smooth laminar wing airflow (no piston noise)
	var sample_rate := 22050
	var duration := 1.0
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)
	var lp := 0.0
	var bp := 0.0
	var f_air := 2.0 * sin(PI * 420.0 / float(sample_rate))

	for i in range(samples):
		var t := float(i) / float(sample_rate)

		# 1. Warm, silky electric ducted-fan chord (92 Hz root + 138 Hz fifth + 184 Hz octave)
		var shimmer := 0.92 + 0.08 * sin(TAU * 2.0 * t)
		var root := sin(TAU * 92.0 * t) * 0.48
		var fifth := sin(TAU * 138.0 * t) * 0.24 * shimmer
		var octave := sin(TAU * 184.0 * t) * 0.14
		var motor_hum := root + fifth + octave

		# 2. Smooth laminar air glide over swept wings (soft 420 Hz bandpass noise)
		var noise := randf_range(-1.0, 1.0)
		lp += f_air * bp
		var hp := noise - lp - 0.85 * bp
		bp += f_air * hp
		var laminar_air := bp * 0.28

		var sig := tanh((motor_hum + laminar_air) * 1.1) * 0.72 * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_eye_hum(volume_db: float = -16.0) -> AudioStreamWAV:
	# Subtle, smooth modern brushless micro-motor hum (88 Hz warm core + gentle 176 Hz rotor harmonic)
	var sample_rate := 22050
	var duration := 1.0
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var rotor_mod := 0.94 + 0.06 * sin(TAU * 6.0 * t)
		var core := sin(TAU * 88.0 * t) * 0.72
		var harmonic := sin(TAU * 176.0 * t) * 0.22 * rotor_mod
		var air := sin(TAU * 352.0 * t) * 0.04
		var sig := (core + harmonic + air) * 0.32
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
	wav.loop_begin = 0
	wav.loop_end = samples
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_eye_click(volume_db: float = -14.0) -> AudioStreamWAV:
	# Smooth, subtle 65ms damped servo motor engage/disengage thump (no harsh relay click)
	var sample_rate := 22050
	var duration := 0.065
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var env := sin(minf(t / 0.008, 1.0) * PI * 0.5) * exp(-t * 68.0)
		var thump := sin(TAU * (115.0 - 35.0 * (t / duration)) * t) * 0.75
		var body := sin(TAU * 230.0 * t) * exp(-t * 95.0) * 0.25
		var sig := clampf((thump + body) * env * 0.45, -1.0, 1.0)
		var s16 := int(sig * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_eye_cannon_deploy(volume_db: float = -8.0) -> AudioStreamWAV:
	var sample_rate := 22050
	var duration := 0.34
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var phase := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var progress := t / duration
		var motor_frequency := lerpf(190.0, 520.0, smoothstep(0.0, 1.0, progress))
		phase += TAU * motor_frequency / float(sample_rate)
		var motor_env := sin(clampf(t / 0.025, 0.0, 1.0) * PI * 0.5) * clampf((duration - t) / 0.06, 0.0, 1.0)
		var motor := (sin(phase) * 0.55 + sin(phase * 2.0) * 0.18) * motor_env
		var rail := sin(TAU * 74.0 * t) * (0.18 + 0.10 * sin(TAU * 31.0 * t)) * motor_env
		var latch_time := duration - 0.045
		var latch_t := maxf(t - latch_time, 0.0)
		var latch := sin(TAU * 118.0 * latch_t) * exp(-latch_t * 85.0) * 0.75 if t >= latch_time else 0.0
		var sample_signal := tanh((motor + rail + latch) * 1.25) * 0.72
		var sample := int(clampf(sample_signal, -1.0, 1.0) * 32767.0)
		data[i * 2] = sample & 0xFF
		data[i * 2 + 1] = (sample >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_eye_lens_whir(volume_db: float = -17.0) -> AudioStreamWAV:
	# Snappy 0.18s high-speed micro-servo "wiiii!" zip
	var sample_rate := 22050
	var duration := 0.18
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)
	var phase := 0.0
	var ripple_phase := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var progress := t / duration

		# Fast exponential pitch ramp: jumps from 420 Hz -> 1350 Hz ("wiiii!")
		var pitch_curve := 1.0 - pow(1.0 - progress, 3.0)
		var freq := lerpf(420.0, 1350.0, pitch_curve)

		# Accumulate phase for click-free pitch sliding
		phase += TAU * freq / float(sample_rate)
		ripple_phase += TAU * (freq * 0.25) / float(sample_rate)

		# High-RPM micro-motor harmonics (fundamental + 2nd + whine harmonic)
		var motor := sin(phase) * 0.50 + sin(phase * 2.0) * 0.30 + sin(phase * 3.0) * 0.14
		# Fast micro-gear flutter
		var gear_flutter := 0.85 + 0.15 * sin(ripple_phase)
		var brush_noise := randf_range(-1.0, 1.0) * 0.03

		# Very fast 6ms attack + clean 30ms release tail
		var attack := clampf(t / 0.006, 0.0, 1.0)
		var release := clampf((duration - t) / 0.030, 0.0, 1.0)
		var env := attack * release

		var sig := tanh((motor * gear_flutter + brush_noise) * 1.4) * 0.65 * env * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _parse_step_pattern(csv: String) -> Array:
	var arr := Array()
	for tok in csv.split(","):
		arr.append(int(tok))
	return arr


func announce_enemy_deployed(enemy_label: String, world_pos: Vector3 = Vector3.ZERO) -> void:
	play_enemy_deployed(enemy_label, world_pos)


func announce_enemy_locked(_enemy_label: String = "") -> void:
	play("target_locked", 3.0, 0.0)


func start_adaptive_music(sector_dir: String = "res://audio/music") -> void:
	stop_level_music()
	var paths := [
		"%s/1.wav" % sector_dir,
		"%s/2.wav" % sector_dir,
		"%s/3.wav" % sector_dir,
	]
	for i in range(paths.size()):
		if not ResourceLoader.exists(paths[i]):
			continue
		var p := AudioStreamPlayer.new()
		p.bus = &"Music" if AudioServer.get_bus_index(&"Music") >= 0 else &"Master"
		p.stream = load(paths[i])
		p.volume_db = -3.0 if i == 0 else -80.0
		add_child(p)
		_active_stems.append(p)

	for p in _active_stems:
		p.play()


func stop_adaptive_music() -> void:
	stop_level_music()


func _compute_tier_weights() -> Vector3:
	var ratio := clampf(_current_speed / maxf(_max_speed, 0.001), 0.0, 1.0)
	if not _is_full_music_mix_unlocked():
		var t := clampf(ratio / 0.85, 0.0, 1.0)
		return Vector3(cos(t * PI * 0.5), sin(t * PI * 0.5), 0.0)
	if ratio <= 0.5:
		var t := clampf(ratio / 0.5, 0.0, 1.0)
		return Vector3(cos(t * PI * 0.5), sin(t * PI * 0.5), 0.0)
	var t := clampf((ratio - 0.5) / 0.5, 0.0, 1.0)
	return Vector3(0.0, cos(t * PI * 0.5), sin(t * PI * 0.5))


func update_music_intensity(speed_ratio: float = -1.0, _is_accel: bool = false, _delta: float = 0.0) -> void:
	if speed_ratio >= 0.0:
		_current_speed = clampf(speed_ratio, 0.0, 1.0)
		_max_speed = 1.0

	if _active_music_level == 0 and _incoming_stems.is_empty():
		return

	if _active_stems.size() < 3 and _incoming_stems.size() < 3:
		return

	var weights := _compute_tier_weights()
	var base_amp := db_to_linear(MUSIC_STEM_DB)
	var fade_a := cos(_crossfade_ratio * PI * 0.5)
	var fade_b := sin(_crossfade_ratio * PI * 0.5)
	var outgoing_weights := Vector3(1.0, 0.0, 0.0) if _active_music_level == 0 else weights
	_apply_stem_weights(_active_stems, outgoing_weights, base_amp, fade_a)
	_apply_stem_weights(_incoming_stems, weights, base_amp, fade_b)
	if _active_music_level == 0:
		_apply_title_rare_gain(fade_a)


func _apply_stem_weights(stems: Array[AudioStreamPlayer], weights: Vector3, base_amp: float, fade: float = 1.0) -> void:
	for i in range(mini(stems.size(), 3)):
		if is_instance_valid(stems[i]):
			var amp := base_amp * weights[i] * fade
			stems[i].volume_db = -80.0 if amp <= 0.0001 else linear_to_db(amp)


func _is_full_music_mix_unlocked() -> bool:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return false
	var spawner := scene.get_node_or_null("CourseSpawner")
	if not is_instance_valid(spawner):
		return false
	var exos_total := int(spawner.get("_exos_total"))
	if exos_total <= 0:
		return false
	var exos_destroyed := int(spawner.get("_exos_destroyed"))
	return float(exos_destroyed) / float(exos_total) >= GameData.MUSIC_FULL_MIX_EXO_RATIO

func _gen_tank_cannon(volume_db: float = 1.0) -> AudioStreamWAV:
	# Deep heavy siege-cannon boom + metallic recoil clank (0.38s)
	var sample_rate := 22050
	var duration := 0.38
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)
	var sub_phase := 0.0
	var metal_phase := 0.0
	var lp := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var norm := t / duration

		var sub_hz := lerpf(135.0, 28.0, pow(norm, 0.32))
		sub_phase += TAU * sub_hz / float(sample_rate)
		var boom := sin(sub_phase) * exp(-norm * 6.5) * 0.85

		metal_phase += TAU * 290.0 / float(sample_rate)
		var breech := sin(metal_phase) * exp(-norm * 18.0) * 0.32

		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.14)
		var blast := lp * exp(-norm * 9.0) * 0.65

		var sig := tanh((boom + breech + blast) * 1.3) * 0.88 * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_tank_missile(volume_db: float = 1.5) -> AudioStreamWAV:
	# Heavy pneumatic tube "thump!" + deep thruster ignition roar (0.58s)
	var sample_rate := 22050
	var duration := 0.58
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)
	var tube_phase := 0.0
	var lp := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var norm := t / duration

		# Pneumatic launch tube thump in first 90ms
		tube_phase += TAU * lerpf(92.0, 44.0, clampf(t / 0.09, 0.0, 1.0)) / float(sample_rate)
		var tube := sin(tube_phase) * exp(-t * 24.0) * 0.85

		# Heavy low-passed rocket roar swelling after tube exit
		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.11)
		var roar_env := smoothstep(0.03, 0.14, t) * pow(1.0 - norm, 0.9)
		var roar := lp * roar_env * 0.95

		var sig := tanh((tube + roar) * 1.25) * 0.85 * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


func _gen_tank_thruster_burst(volume_db: float = 0.0) -> AudioStreamWAV:
	# Deep pressurized lateral thruster vent when heavy Tank strafes on hit (0.42s)
	var sample_rate := 22050
	var duration := 0.42
	var samples := int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(samples * 2)

	var gain := db_to_linear(volume_db)
	var lp := 0.0
	var sub_phase := 0.0

	for i in range(samples):
		var t := float(i) / float(sample_rate)
		var norm := t / duration
		var env := sin(minf(t * 18.0, 1.0) * PI * 0.5) * pow(1.0 - norm, 1.1)

		lp = lerpf(lp, randf_range(-1.0, 1.0), 0.16)
		sub_phase += TAU * 54.0 / float(sample_rate)
		var sub := sin(sub_phase) * 0.45

		var sig := tanh((lp * 0.95 + sub) * env * 1.35) * 0.8 * gain
		var s16 := int(clampf(sig, -1.0, 1.0) * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = data
	wav.set_meta(&"volume_db", volume_db)
	return wav


# zzfx(...[1.1,,1480,.13,.22,.26,3,2.7,-7.5,-13.6,400,.1,,,6,,.05,.8,.04]); // Quick Octo Squeal
# zzfx(...[,0,987.77,.01,.22,.33,1,1.4,,,330,.06,.04,,,,,1.1,.02]); // Bright Arcade Chime
