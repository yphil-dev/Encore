extends Node

# tunnel_length stores first, second, and third leg lengths in grid cells.
# A trailing z value of 0 disables only the third leg and creates a two-leg tunnel.
# tunnel_curved_turns is the number of bends, starting at the entrance, rendered as curves.
const LEVELS := [
	{ "num": 1, "name": "SECTOR 01 // EMERALD GRID",      "pillar_color": Color(0.15, 1.0, 0.42), "pillar_hp": 4, "pillar_spawn_interval": 4.0, "enemy_deploy_interval": 10.0, "goal": 6,  "exo_density": 12, "breach_hp": 8,  "tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 0, "bonus_interval": 10.0, "bonus_duration": 10.0 },
	{ "num": 2, "name": "SECTOR 02 // COBALT ATRIX",     "pillar_color": Color(0.15, 0.82, 1.0), "pillar_hp": 4, "pillar_spawn_interval": 6.5, "enemy_deploy_interval": 4.5, "goal": 8,  "exo_density": 16, "breach_hp": 12, "tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 1, "bonus_interval": 11.0, "bonus_duration": 9.5 },
	{ "num": 3, "name": "SECTOR 03 // SOLAAR MOOON",     "pillar_color": Color(1.0, 0.88, 0.15), "pillar_hp": 5, "pillar_spawn_interval": 6.0, "enemy_deploy_interval": 4.5, "goal": 10, "exo_density": 18, "breach_hp": 16, "tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2, "bonus_interval": 12.0, "bonus_duration": 9.0 },
	{ "num": 4, "name": "SECTOR 04 // AMBERAL CORE",        "pillar_color": Color(1.0, 0.48, 0.10), "pillar_hp": 5, "pillar_spawn_interval": 5.5, "enemy_deploy_interval": 4.5, "goal": 12, "exo_density": 22, "breach_hp": 20, "tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2, "bonus_interval": 13.0, "bonus_duration": 8.5 },
	{ "num": 5, "name": "SECTOR 05 // FARAWAY ICO",    "room_shape": "sphere",      "pillar_color": Color(1.0, 0.18, 0.65), "pillar_hp": 6, "pillar_spawn_interval": 7.0, "enemy_deploy_interval": 4.5, "goal": 14, "exo_density": 26, "breach_hp": 24, "tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2, "bonus_interval": 14.0, "bonus_duration": 8.0 },
	{ "num": 6, "name": "SECTOR 06 // TO SINGULAR", "room_shape": "wobbly_cube", "pillar_color": Color(0.68, 0.25, 1.0), "pillar_hp": 6, "pillar_spawn_interval": 5.5, "enemy_deploy_interval": 4.5, "goal": 16, "exo_density": 30, "breach_hp": 30, "tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2, "bonus_interval": 15.0, "bonus_duration": 7.5 },
]

# Enemy profile field reference:
# hit_points: damage required to destroy the enemy.
# movement_speed: maximum travel speed in world units per second.
# steering_response: velocity steering responsiveness; larger values change direction faster.
# aim_evasion_strength: magnitude of aim-triggered lateral/vertical evasion.
# score_value: points awarded when destroyed.
# projectile_speed: enemy bolt travel speed in world units per second.
# attack_cadence: base seconds between attack cycles or volleys.
# burst_shot_count: firing events per attack cycle; every model muzzle fires once per event.
# shots_per_second: cadence inside a multi-shot burst; 5.0 equals 300 rounds per minute.
# squad_size: enemies deployed together; 0 disables this model for the level.
# friendly_fire_vulnerable: whether enemy bolts can damage this enemy.
# radar_blip_radius: player-HUD radar dot radius in pixels.
# aim_evasion_enabled: enables weaving when the player aims toward this enemy.
# hit_retreat_duration: seconds spent retreating after surviving a hit.
# Wing-only patrol_radius, approach_distance, and post_attack_evasion_duration tune patrol_and_defend.
# Tank-only missile_cadence is seconds between missile launches.
# ENEMY_PROFILES contains the unmodified default values for each enemy model.
const ENEMY_PROFILES := {
	"quad": { "hit_points": 1, "movement_speed": 40.0, "steering_response": 3.4, "aim_evasion_strength": 2.0, "score_value": 100, "projectile_speed": 62.0, "attack_cadence": 1.1765, "burst_shot_count": 1, "shots_per_second": 5.0, "squad_size": 3, "friendly_fire_vulnerable": true, "radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 1.05 },
	"eye":  { "hit_points": 2, "movement_speed": 36.0, "steering_response": 26.4, "aim_evasion_strength": 6.0, "score_value": 150, "projectile_speed": 80.0, "attack_cadence": 0.4167, "burst_shot_count": 1, "shots_per_second": 5.0, "squad_size": 2, "friendly_fire_vulnerable": true, "radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 1.05 },
	"wing": { "hit_points": 3, "movement_speed": 50.0, "steering_response": 1.4, "aim_evasion_strength": 1.0, "score_value": 100, "projectile_speed": 74.0, "attack_cadence": 2.6, "burst_shot_count": 2, "shots_per_second": 6.0, "squad_size": 0, "friendly_fire_vulnerable": true, "radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 1.05, "patrol_radius": 120.0, "approach_distance": 14.0, "post_attack_evasion_duration": 1.1 },
	"tank": { "hit_points": 10, "movement_speed": 12.0, "steering_response": 3.4, "aim_evasion_strength": 0.0, "score_value": 100, "projectile_speed": 68.0, "attack_cadence": 2.3810, "burst_shot_count": 2, "shots_per_second": 20.0, "squad_size": 0, "friendly_fire_vulnerable": true, "radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 1.05, "missile_cadence": 4.5455, "missile_speed": 58.0, "missile_damage": 2, "missile_is_homing": true },
}

# LEVEL_ENEMY_ADJUST contains additive changes relative to ENEMY_PROFILES.
# Missing fields retain their default. An empty enemy dictionary applies no changes.
# Numeric fields use ordinary signed deltas. Boolean fields use -1 = false, 0 = unchanged, 1 = true.
# Level 1 quad is intentionally expanded as a complete zero-adjustment reference.
const LEVEL_ENEMY_ADJUST := {
	1: {
		"quad": {},
		"eye": {},
		"wing": {},
		"tank": {},
	},
	2: {
		"quad": {},
		"eye":  {},
		"wing": { "squad_size": +1, "hit_points": +1, "movement_speed": +5.0 },
		"tank": {},
	},
	3: {
		"quad": { "hit_points": 3, "steering_response": 0.24, "aim_evasion_strength": 5.26, "score_value": 90, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"eye":  { "hit_points": 1, "movement_speed": 34.0, "steering_response": -22.76, "aim_evasion_strength": 1.26, "score_value": 40, "projectile_speed": -12.0, "attack_cadence": 2.0833, "squad_size": 1, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"wing": { "movement_speed": -14.0, "steering_response": 2.24, "aim_evasion_strength": 6.26, "score_value": 90, "attack_cadence": 0.0316, "shots_per_second": -1.0, "squad_size": 2 },
		"tank": { "movement_speed": 4.0, "steering_response": 0.24, "aim_evasion_strength": 7.26, "score_value": 90 },
	},
	4: {
		"quad": { "hit_points": 3, "movement_speed": -8.0, "steering_response": 0.48, "aim_evasion_strength": 10.54, "score_value": 170, "squad_size": 1, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"eye":  { "hit_points": 1, "steering_response": -22.52, "aim_evasion_strength": 6.54, "score_value": 120, "projectile_speed": -12.0, "attack_cadence": 2.0833, "squad_size": 1, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"wing": { "movement_speed": -10.0, "steering_response": 2.48, "aim_evasion_strength": 11.54, "score_value": 170, "attack_cadence": 0.0316, "shots_per_second": -1.0, "squad_size": 3, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "aim_evasion_enabled": 1 },
		"tank": { "movement_speed": 6.0, "steering_response": 0.48, "aim_evasion_strength": 12.54, "score_value": 170, "squad_size": 1, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "aim_evasion_enabled": 1 },
	},
	5: {
		"quad": { "hit_points": 3, "movement_speed": -4.0, "steering_response": 0.88, "aim_evasion_strength": 18.68, "score_value": 300, "squad_size": 2, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"eye":  { "hit_points": 1, "movement_speed": 4.0, "steering_response": -22.12, "aim_evasion_strength": 14.68, "score_value": 250, "projectile_speed": -12.0, "attack_cadence": 2.0833, "squad_size": 2, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"wing": { "movement_speed": -6.0, "steering_response": 2.88, "aim_evasion_strength": 19.68, "score_value": 300, "attack_cadence": 0.0316, "shots_per_second": -1.0, "squad_size": 4, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "aim_evasion_enabled": 1 },
		"tank": { "movement_speed": 8.0, "steering_response": 0.88, "aim_evasion_strength": 20.68, "score_value": 300, "squad_size": 2, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "aim_evasion_enabled": 1 },
	},
	6: {
		"quad": { "hit_points": 3, "steering_response": 1.2, "aim_evasion_strength": 24.4, "score_value": 400, "squad_size": 2, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"eye":  { "hit_points": 1, "movement_speed": 8.0, "steering_response": -21.8, "aim_evasion_strength": 20.4, "score_value": 350, "projectile_speed": -12.0, "attack_cadence": 2.0833, "squad_size": 3, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "hit_retreat_duration": 0.2 },
		"wing": { "movement_speed": -2.0, "steering_response": 3.2, "aim_evasion_strength": 25.4, "score_value": 400, "attack_cadence": 0.0316, "shots_per_second": -1.0, "squad_size": 4, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "aim_evasion_enabled": 1 },
		"tank": { "movement_speed": 10.0, "steering_response": 1.2, "aim_evasion_strength": 26.4, "score_value": 400, "squad_size": 3, "friendly_fire_vulnerable": -1, "radar_blip_radius": 1.0, "aim_evasion_enabled": 1 }
	},
}

# Level-specific Exo presentation and durability. Colors are applied to the generated wire/core shaders.
const EXO_PROFILES := {
	1: { "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 1 },
	2: { "visual_type": "swaying_model", "destruction_type": "polygon_inferno", "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 6 },
	3: { "visual_type": "swaying_model", "destruction_type": "blue_goo", "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 1 },
	4: { "visual_type": "swaying_model", "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 4 },
	5: { "visual_type": "swaying_model", "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 4 },
	6: { "visual_type": "metaballs_cube", "visual_scale": 6.0, "destruction_type": "blue_goo", "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 1 },
}

# Persistent run state across levels
var unlocked_weapons: Array[String] = []
var regular_missiles: int = 0
var homing_missiles: int = 0
var saved_lives: int = -1 # -1 = use ship's max_lives on fresh run
var saved_hull: int = -1  # -1 = use ship's max_hull on fresh run
var voice_muted: bool = false
var auto_stabilize: bool = false

# Player weapon damage balance
const PLAYER_LASER_DAMAGE: int = 1
const PLAYER_MISSILE_DAMAGE: int = 16
const PLAYER_BOMB_DAMAGE: int = 200

# Room breach balance: a compact random shape of edge-connected grid cells.
const ROOM_BREACH_CELL_COUNT: int = 9
const ROOM_BREACH_MAX_SPAN: int = 5

const MISSILE_MAG_CAPACITY := 8
const MAX_BLAST_CHARGES := 4
const PLAYER_STARTING_LIVES := 3
const PLAYER_MAX_LIVES := 8
var blast_charges: int = 0

# Persistent user preferences & bindings
const PREFS_PATH := "user://prefs.cfg"
const CONTROLS_SAVE_PATH := "user://controls.cfg"
var invert_pitch: bool = true
var music_volume: float = 0.8
var sfx_volume: float = 0.8
var _factory_bindings: Dictionary = {}


func _ready() -> void:
	load_high_score()
	_ensure_default_kb_bindings()
	_snapshot_factory_bindings()
	load_prefs()
	apply_audio_prefs()


func reset_run() -> void:
	unlocked_weapons = []
	regular_missiles = 0
	homing_missiles = 0
	saved_lives = -1
	saved_hull = -1
	blast_charges = 0


func _ensure_default_kb_bindings() -> void:
	var defaults := {
		&"thrust": [[KEY_W, KEY_LOCATION_UNSPECIFIED]],
		&"airbrake": [[KEY_S, KEY_LOCATION_UNSPECIFIED]],
		&"bank_left": [[KEY_A, KEY_LOCATION_UNSPECIFIED]],
		&"bank_right": [[KEY_D, KEY_LOCATION_UNSPECIFIED]],
		&"fire_laser": [[KEY_CTRL, KEY_LOCATION_LEFT]],
		&"target_lock": [[KEY_SHIFT, KEY_LOCATION_LEFT]],
		&"fire_missile": [[KEY_SPACE, KEY_LOCATION_UNSPECIFIED]],
		&"nova_blast": [[KEY_B, KEY_LOCATION_UNSPECIFIED]],
		&"pause_menu": [[KEY_ESCAPE, KEY_LOCATION_UNSPECIFIED]],
	}
	for action: StringName in defaults:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var has_kb := false
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				has_kb = true
				break
		if not has_kb:
			for pair in defaults[action]:
				var kev := InputEventKey.new()
				kev.physical_keycode = pair[0]
				kev.location = pair[1]
				InputMap.action_add_event(action, kev)


func _snapshot_factory_bindings() -> void:
	_factory_bindings.clear()
	for action in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		var cloned: Array[InputEvent] = []
		for ev in InputMap.action_get_events(action):
			cloned.append(ev.duplicate())
		_factory_bindings[action] = cloned


func save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "voice_muted", voice_muted)
	cfg.set_value("controls", "invert_pitch", invert_pitch)
	cfg.set_value("controls", "auto_stabilize", auto_stabilize)

	for action in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		var kb_events: Array[InputEvent] = []
		var pad_events: Array[InputEvent] = []
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				kb_events.append(ev)
			elif (ev is InputEventJoypadButton) or (ev is InputEventJoypadMotion):
				pad_events.append(ev)
		cfg.set_value("kb_bindings", str(action), kb_events)
		cfg.set_value("pad_bindings", str(action), pad_events)

	cfg.save(PREFS_PATH)


func load_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) != OK:
		return
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", 0.8)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.8)), 0.0, 1.0)
	voice_muted = bool(cfg.get_value("audio", "voice_muted", false))
	SFX.voice_muted = voice_muted
	invert_pitch = bool(cfg.get_value("controls", "invert_pitch", true))
	auto_stabilize = bool(cfg.get_value("controls", "auto_stabilize", false))

	if cfg.has_section("kb_bindings"):
		for action_str: String in cfg.get_section_keys("kb_bindings"):
			var action := StringName(action_str)
			if not InputMap.has_action(action):
				continue
			for existing in InputMap.action_get_events(action):
				if existing is InputEventKey:
					InputMap.action_erase_event(action, existing)
			for ev: InputEvent in cfg.get_value("kb_bindings", action_str, []):
				if ev is InputEventKey:
					var key_event := (ev as InputEventKey).duplicate() as InputEventKey
					if key_event.physical_keycode == KEY_NONE:
						key_event.physical_keycode = key_event.keycode
					key_event.keycode = KEY_NONE
					key_event.key_label = KEY_NONE
					key_event.unicode = 0
					InputMap.action_add_event(action, key_event)

	if cfg.has_section("pad_bindings"):
		for action_str: String in cfg.get_section_keys("pad_bindings"):
			var action := StringName(action_str)
			if not InputMap.has_action(action):
				continue
			for existing in InputMap.action_get_events(action):
				if (existing is InputEventJoypadButton) or (existing is InputEventJoypadMotion):
					InputMap.action_erase_event(action, existing)
			for ev: InputEvent in cfg.get_value("pad_bindings", action_str, []):
				InputMap.action_add_event(action, ev)


func are_settings_default() -> bool:
	if not is_equal_approx(music_volume, 0.8) or not is_equal_approx(sfx_volume, 0.8):
		return false
	if voice_muted or not invert_pitch or auto_stabilize:
		return false

	for action: StringName in _factory_bindings:
		if not InputMap.has_action(action):
			return false
		var current := InputMap.action_get_events(action)
		var defaults: Array[InputEvent] = _factory_bindings[action]
		if current.size() != defaults.size():
			return false
		var matched := PackedByteArray()
		matched.resize(current.size())
		for default_event: InputEvent in defaults:
			var found := false
			for i in range(current.size()):
				if matched[i] == 0 and default_event.is_match(current[i], true):
					matched[i] = 1
					found = true
					break
			if not found:
				return false
	return true


func reset_to_defaults() -> void:
	for path in [PREFS_PATH, CONTROLS_SAVE_PATH]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

	for action: StringName in _factory_bindings:
		if not InputMap.has_action(action):
			continue
		InputMap.action_erase_events(action)
		for ev: InputEvent in _factory_bindings[action]:
			InputMap.action_add_event(action, ev.duplicate())

	music_volume = 0.8
	sfx_volume = 0.8
	voice_muted = false
	SFX.voice_muted = false
	invert_pitch = true
	auto_stabilize = false
	apply_audio_prefs()


func apply_audio_prefs() -> void:
	var music_idx := AudioServer.get_bus_index("Music")
	if music_idx >= 0:
		AudioServer.set_bus_volume_db(music_idx, linear_to_db(maxf(music_volume, 0.0001)))
		AudioServer.set_bus_mute(music_idx, music_volume <= 0.001)

	var sfx_idx := AudioServer.get_bus_index("SFX")
	if sfx_idx >= 0:
		AudioServer.set_bus_volume_db(sfx_idx, linear_to_db(maxf(sfx_volume, 0.0001)))
		AudioServer.set_bus_mute(sfx_idx, sfx_volume <= 0.001)
	elif music_idx < 0:
		var master_vol := maxf(music_volume, sfx_volume)
		AudioServer.set_bus_volume_db(0, linear_to_db(maxf(master_vol, 0.0001)))
		AudioServer.set_bus_mute(0, master_vol <= 0.001)

	for bus_name in [&"SFX", &"Radio", &"ArenaPA"]:
		var b_idx := AudioServer.get_bus_index(bus_name)
		if b_idx >= 0:
			AudioServer.set_bus_volume_db(b_idx, linear_to_db(maxf(sfx_volume, 0.0001)))
			AudioServer.set_bus_mute(b_idx, sfx_volume <= 0.001)


const SAVE_PATH := "user://highscore.save"
var high_score: int = 0

var current_level: int = 1
var show_splash: bool = true


func get_level_data() -> Dictionary:
	var idx := clampi(current_level - 1, 0, LEVELS.size() - 1)
	return LEVELS.get(idx)


func get_enemy_profile(enemy_name: String, level: int = current_level) -> Dictionary:
	var enemy_key := enemy_name.to_lower()
	var defaults: Dictionary = ENEMY_PROFILES.get(enemy_key, {})
	if defaults.is_empty():
		return {}
	var profile := defaults.duplicate(true)
	var level_num := clampi(level, 1, LEVELS.size())
	var level_adjustments: Dictionary = LEVEL_ENEMY_ADJUST.get(level_num, {})
	var enemy_adjustments: Dictionary = level_adjustments.get(enemy_key, {})
	for field in enemy_adjustments:
		if not profile.has(field):
			continue
		var adjustment: Variant = enemy_adjustments[field]
		match typeof(profile[field]):
			TYPE_BOOL:
				match int(adjustment):
					-1:
						profile[field] = false
					1:
						profile[field] = true
			TYPE_INT:
				profile[field] = int(profile[field]) + int(adjustment)
			TYPE_FLOAT:
				profile[field] = float(profile[field]) + float(adjustment)
	return profile


func get_exo_profile(level: int = current_level) -> Dictionary:
	var level_num := clampi(level, 1, LEVELS.size())
	return EXO_PROFILES.get(level_num, EXO_PROFILES[1])


func load_high_score() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		high_score = int(cfg.get_value("records", "high_score", 0))


func try_update_high_score(new_score: int) -> bool:
	if new_score > high_score:
		high_score = new_score
		var cfg := ConfigFile.new()
		cfg.set_value("records", "high_score", high_score)
		cfg.save(SAVE_PATH)
		return true
	return false
