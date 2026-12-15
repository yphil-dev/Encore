extends Node

const MUSIC_FULL_MIX_EXO_RATIO: float = 0.75
const ENEMY_PLAYER_MIN_DISTANCE: float = 5.0
const ENEMY_PLAYER_AVOIDANCE_DISTANCE: float = 12.0
const DEFAULT_ENEMY_DEPLOYMENT_TIME: float = 3.0
const OCTOPUS_FLOCK_SCREEN_Y: float = 0.88 # 0 = top, 1 = bottom.

# Final-sector victory cinematic tuning.
const VICTORY_GROWL_DURATION: float = 2.8 # Legacy generated sound length; not used by the victory sequence.
const VICTORY_ROOM_SHATTER_DURATION: float = 3.2 # Legacy generated sound length; not used by the victory sequence.
const VICTORY_WOBBLE_STOP_DURATION: float = 2.6
const VICTORY_ACTIVATION_GROW_DURATION: float = 4.5
const VICTORY_ACTIVATION_RECESS_DURATION: float = 0.5
const VICTORY_SHIP_APPROACH_DURATION: float = 2.4
const VICTORY_SHIP_IDLE_DURATION: float = 1.0
const VICTORY_SHIP_ESCAPE_DURATION: float = 2.6
const VICTORY_WHITE_FADE_DURATION: float = 2.8
const VICTORY_GRID_FLICKER_DURATION: float = 0.6
const VICTORY_CELL_OSCILLATION_DURATION: float = 0.34
const VICTORY_CELL_RECOVERY_DURATION: float = 0.28
const VICTORY_CELL_EXPLOSION_DURATION: float = 8.0
const VICTORY_CELL_SHATTER_SOUND_COUNT: int = 16
const VICTORY_PROJECTILE_FADE_DURATION: float = 0.2
const VICTORY_ENEMY_EXPLOSION_INTERVAL: float = 0.2
const VICTORY_ENEMY_EXPLOSION_JITTER: float = 0.07
const VICTORY_SHIP_MOVE_DURATION: float = 3.0
const VICTORY_TICKER_TEXT: String = "Encore Again encore, a late 2026 Patate PIERRE Production blah blah"

# Difficulty presets scale around "pilot" (1.0x normal baseline).
const DIFFICULTY_IDS := ["cadet", "pilot", "ace"]
var difficulty: String = "pilot"

const DIFFICULTY_PRESETS := {
	"cadet": { "label": "CADET", "enemy_hp_mult": 0.75, "enemy_speed_mult": 0.85, "max_enemies_mult": 0.75, "deploy_interval_mult": 1.30 },
	"pilot": { "label": "PILOT", "enemy_hp_mult": 1.00, "enemy_speed_mult": 1.00, "max_enemies_mult": 1.00, "deploy_interval_mult": 1.00 },
	"ace":   { "label": "ACE",   "enemy_hp_mult": 1.35, "enemy_speed_mult": 1.15, "max_enemies_mult": 1.35, "deploy_interval_mult": 0.80 },
}


# Self-contained sector definitions ("normal" difficulty baseline).
# - Arena layout & Exos (room_shape, pillar_spawn_interval, exo_density, breach_hp)
# - Combat pacing (max_active_enemies, enemy_deploy_interval, enemy_hp_mult, enemy_speed_mult)
# - Exact wave composition (enemy_waves: each wave spawns 'count' enemies of 'type', rotating types so clones never flood)
const LEVELS := [
	{
		"num": 1, "name": "SECTOR 01 // EMERALD GRID",
		"pillar_color": Color(0.15, 1.0, 0.42), "pillar_recover_time": 3.0, "pillar_spawn_interval": 4.5,
		"max_pillars": 8, "exo_density": 14, "octo_quota": 7, "breach_hp": 10,
		"tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 0,
		"bonus_interval": 10.0, "bonus_duration": 10.0,
		"max_active_enemies": 7, "enemy_deploy_interval": 5.0, "enemy_deployment_time": 1.0,
		"enemy_hp_mult": 1.0, "enemy_speed_mult": 1.05,
		"enemy_waves": [
			{ "type": "quad", "count": 2, "weight": 3 },
			{ "type": "eye",  "count": 2, "weight": 3 },
			],
		},
	{
		"num": 2, "name": "SECTOR 02 // COBALT ATRIX",
		"pillar_color": Color(0.15, 0.82, 1.0), "pillar_recover_time": 3.0, "pillar_spawn_interval": 6.5,
		"max_pillars": 8, "exo_density": 16, "octo_quota": 8, "breach_hp": 12,
		"tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 1,
		"bonus_interval": 11.0, "bonus_duration": 9.5,
		"max_active_enemies": 6, "enemy_deploy_interval": 7.0,
		"enemy_hp_mult": 1.0, "enemy_speed_mult": 1.05,
		"enemy_waves": [
			{ "type": "quad", "count": 3, "weight": 3 },
			{ "type": "eye",  "count": 3, "weight": 3 },
			{ "type": "wing", "count": 1, "weight": 2 },
			],
		},
	{
		"num": 3, "name": "SECTOR 03 // SOLAAR MOOON",
		"pillar_color": Color(1.0, 0.88, 0.15), "pillar_recover_time": 3.0, "pillar_spawn_interval": 6.0,
		"max_pillars": 10, "exo_density": 18, "octo_quota": 9, "breach_hp": 16,
		"tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2,
		"bonus_interval": 12.0, "bonus_duration": 9.0,
		"max_active_enemies": 8, "enemy_deploy_interval": 6.0,
		"enemy_hp_mult": 1.15, "enemy_speed_mult": 1.08,
		"enemy_waves": [
			{ "type": "quad", "count": 2, "weight": 2 },
			{ "type": "eye",  "count": 2, "weight": 3 },
			{ "type": "wing", "count": 2, "weight": 2 },
			],
		},
	{
		"num": 4, "name": "SECTOR 04 // AMBERAL CORE",
		"pillar_color": Color(1.0, 0.48, 0.10), "pillar_recover_time": 3.0, "pillar_spawn_interval": 5.5,
		"max_pillars": 12, "exo_density": 22, "octo_quota": 11, "breach_hp": 20,
		"tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2,
		"bonus_interval": 13.0, "bonus_duration": 8.5,
		"max_active_enemies": 9, "enemy_deploy_interval": 5.5,
		"enemy_hp_mult": 1.25, "enemy_speed_mult": 1.12,
		"enemy_waves": [
			{ "type": "quad", "count": 3, "weight": 2 },
			{ "type": "eye",  "count": 2, "weight": 3 },
			{ "type": "wing", "count": 2, "weight": 3 },
			{ "type": "tank", "count": 1, "weight": 1 },
			],
		},
	{
		"num": 5, "name": "SECTOR 05 // FARAWAY ICO",
		"room_shape": "sphere",
		"pillar_color": Color(1.0, 0.18, 0.65), "pillar_recover_time": 3.0, "pillar_spawn_interval": 7.0,
		"max_pillars": 14, "exo_density": 26, "octo_quota": 13, "breach_hp": 24,
		"tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2,
		"bonus_interval": 14.0, "bonus_duration": 8.0,
		"max_active_enemies": 11, "enemy_deploy_interval": 5.0,
		"enemy_hp_mult": 1.4, "enemy_speed_mult": 1.15,
		"enemy_waves": [
			{ "type": "quad", "count": 3, "weight": 2 },
			{ "type": "eye",  "count": 3, "weight": 3 },
			{ "type": "wing", "count": 2, "weight": 3 },
			{ "type": "tank", "count": 1, "weight": 1 },
			],
		},
	{
		"num": 6, "name": "SECTOR 06 // TO SINGULAR",
		"room_shape": "wobbly_cube",
		"pillar_color": Color(0.68, 0.25, 1.0), "pillar_recover_time": 3.0, "pillar_spawn_interval": 5.5, "pillar_spawn_warning_visual": false,
		"max_pillars": 16, "exo_density": 30, "octo_quota": 15, "breach_hp": 30,
		"tunnel_length": Vector3(10, 10, 10), "tunnel_curved_turns": 2,
		"bonus_interval": 15.0, "bonus_duration": 7.5,
		"max_active_enemies": 13, "enemy_deploy_interval": 4.5,
		"enemy_hp_mult": 1.6, "enemy_speed_mult": 1.2,
		"enemy_waves": [
			{ "type": "quad", "count": 3, "weight": 2 },
			{ "type": "eye",  "count": 3, "weight": 3 },
			{ "type": "wing", "count": 3, "weight": 3 },
			{ "type": "tank", "count": 1, "weight": 2 },
			],
		},
	]


# Intrinsic enemy archetype stats (spawn counts & pacing belong to LEVELS above, not here).
const ENEMY_PROFILES := {
	"quad": {
		"hit_points": 1, "movement_speed": 40.0, "ship_distance": 5.0, "horiz_level_time": 0.65,
		"octo_target_distance": 36.0,
		"steering_response": 3.4, "aim_evasion_strength": 2.0, "score_value": 100,
		"projectile_speed": 62.0, "volleys_per_second": 0.85, "burst_shot_count": 1,
		"burst_shots_per_second": 5.0, "burst_spread": 0.0, "burst_speed_multiplier": 1.0,
		"fire_alignment_retry": 0.08, "friendly_fire_vulnerable": true,
		"radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 1.05,
	},
	"eye": {
		"hit_points": 2, "movement_speed": 34.0, "shooting_distance": 54.0, "horiz_level_time": 0.35,
		"octo_target_distance": 54.0,
		"steering_response": 8.0, "aim_evasion_strength": 0.0, "score_value": 150,
		"projectile_speed": 120.0, "volleys_per_second": 0.65, "burst_shot_count": 2,
		"burst_shots_per_second": 8.0, "burst_spread": 0.0, "burst_speed_multiplier": 1.0,
		"fire_alignment_retry": 0.08, "friendly_fire_vulnerable": true,
		"radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 0.8,
		"eye_guard_radius": 34.0, "eye_guard_speed_multiplier": 1.0,
		"eye_fast_speed_multiplier": 2.2, "eye_guard_pause": 0.45,
		"eye_search_step_duration": 0.12, "eye_attack_focus_hold": 0.25,
		"eye_altitude_range": 12.0,
	},
	"wing": {
		"hit_points": 3, "movement_speed": 26.0, "ship_distance": 82.0, "horiz_level_time": 0.65,
		"octo_target_distance": 68.0,
		"steering_response": 1.8, "aim_evasion_strength": 1.0, "score_value": 100,
		"projectile_speed": 145.0, "volleys_per_second": 0.55, "burst_shot_count": 3,
		"burst_shots_per_second": 6.5, "burst_spread": 0.03, "burst_speed_multiplier": 1.0,
		"fire_alignment_retry": 0.08, "friendly_fire_vulnerable": true,
		"radar_blip_radius": 3.2, "aim_evasion_enabled": false, "hit_retreat_duration": 1.05,
		"patrol_radius": 122.0, "approach_distance": 105.0, "post_attack_evasion_duration": 1.65,
	},
	"tank": {
		"hit_points": 12, "movement_speed": 11.0, "ship_distance": 45.0, "horiz_level_time": 0.45,
		"octo_target_distance": 30.0,
		"steering_response": 1.4, "aim_evasion_strength": 0.0, "score_value": 400,
		"projectile_speed": 88.0, "volleys_per_second": 0.42, "burst_shot_count": 4,
		"burst_shots_per_second": 12.0, "burst_spread": 0.095, "burst_speed_multiplier": 1.0,
		"fire_alignment_retry": 0.08, "friendly_fire_vulnerable": false,
		"radar_blip_radius": 5.5, "aim_evasion_enabled": false, "hit_retreat_duration": 0.0,
		"tank_exo_guard_radius": 30.0, "tank_guard_lateral_range": 22.0, "tank_guard_lateral_speed": 0.35,
		"tank_departure_distance": 12.0, "tank_guard_arrival_distance": 8.0,
		"tank_engagement_radius": 185.0, "tank_engagement_delay": 0.5,
		"tank_escort_count": 1,
		"tank_escort_forward_offset": 8.0, "tank_escort_vertical_offset": 6.0,
		"tank_escort_speed_multiplier": 0.65, "tank_escort_claim_interval": 0.75,
		"missile_cadence": 5.5, "missile_speed": 72.0, "missile_launch_speed_ratio": 0.45,
		"missile_alignment_retry": 0.1, "missile_damage": 2, "missile_is_homing": true,
	},
}

# Level-specific Exo presentation and durability. Colors are applied to the generated wire/core shaders.
const EXO_PROFILES := {
	1: { "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 1 },
	2: { "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 3 },
	3: { "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 3 },
	4: { "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 4 },
	5: { "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 4 },
	6: { "visual_type": "metaballs_cube", "visual_scale": 6.0, "damage_heat_enabled": true, "destruction_type": "blue_goo", "base_wire_color": Color(0.03, 0.28, 0.42, 1.0), "pulse_color": Color(0.28, 0.85, 1.0, 1.0), "void_fog_color": Color(0.01, 0.04, 0.06, 1.0), "core_color": Color(1.0, 0.94, 0.82, 1.0), "halo_color": Color(1.0, 0.24, 0.05, 1.0), "hit_points": 5 },
}

# Persistent run state across levels
var unlocked_weapons: Array[String] = []
var regular_missiles: int = 0
var homing_missiles: int = 0
var turret_ammo: int = 0

var saved_lives: int = -1 # -1 = use ship's max_lives on fresh run
var saved_hull: int = -1  # -1 = use ship's max_hull on fresh run
var voice_muted: bool = false
var auto_stabilize: bool = false
var octo_attack_signaled: bool = false

# Room breach balance: a compact random shape of edge-connected grid cells.
const ROOM_BREACH_CELL_COUNT: int = 9
const ROOM_BREACH_MAX_SPAN: int = 5
const ROOM_CRITICAL_RATIO: float = 0.55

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
	turret_ammo = 0
	saved_lives = -1
	saved_hull = -1
	blast_charges = 0
	octo_attack_signaled = false


func _ensure_default_kb_bindings() -> void:
	var defaults := {
		&"thrust": [[KEY_W, KEY_LOCATION_UNSPECIFIED]],
		&"airbrake": [[KEY_S, KEY_LOCATION_UNSPECIFIED]],
		&"strafe_left": [[KEY_A, KEY_LOCATION_UNSPECIFIED]],
		&"strafe_right": [[KEY_D, KEY_LOCATION_UNSPECIFIED]],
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


const SAVE_PATH := "user://highscore.save"
var high_score: int = 0

var current_level: int = 1
var show_splash: bool = true


func get_difficulty_preset() -> Dictionary:
	return DIFFICULTY_PRESETS.get(difficulty, DIFFICULTY_PRESETS["pilot"])


func get_level_data() -> Dictionary:
	var idx := clampi(current_level - 1, 0, LEVELS.size() - 1)
	var lvl := (LEVELS[idx] as Dictionary).duplicate(true)
	var diff := get_difficulty_preset()
	lvl["max_active_enemies"] = maxi(1, int(round(float(lvl.get("max_active_enemies", 6)) * float(diff.get("max_enemies_mult", 1.0)))))
	lvl["enemy_deploy_interval"] = float(lvl.get("enemy_deploy_interval", 6.0)) * float(diff.get("deploy_interval_mult", 1.0))
	return lvl


func get_enemy_profile(enemy_name: String, level: int = current_level) -> Dictionary:
	var enemy_key := enemy_name.to_lower()
	var defaults: Dictionary = ENEMY_PROFILES.get(enemy_key, {})
	if defaults.is_empty():
		return {}
	var profile := defaults.duplicate(true)
	var idx := clampi(level - 1, 0, LEVELS.size() - 1)
	var lvl: Dictionary = LEVELS[idx]
	var diff := get_difficulty_preset()

	var hp_mult := float(lvl.get("enemy_hp_mult", 1.0)) * float(diff.get("enemy_hp_mult", 1.0))
	var spd_mult := float(lvl.get("enemy_speed_mult", 1.0)) * float(diff.get("enemy_speed_mult", 1.0))
	profile["hit_points"] = maxi(1, int(round(float(profile["hit_points"]) * hp_mult)))
	profile["movement_speed"] = float(profile["movement_speed"]) * spd_mult
	profile["deployment_ramp_time"] = float(lvl.get("enemy_deployment_time", DEFAULT_ENEMY_DEPLOYMENT_TIME))

	# Resolve wave squad count from this sector's enemy_waves table
	var waves: Array = lvl.get("enemy_waves", [])
	var squad := 0
	for w in waves:
		if str(w.get("type", "")) == enemy_key:
			squad = int(w.get("count", 1))
			break
	profile["squad_size"] = squad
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
