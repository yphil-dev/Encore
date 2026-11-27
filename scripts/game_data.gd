extends Node

const LEVELS := [
	{ "num": 1, "name": "SECTOR 01 // EMERALD GRID",      "pillar_color": Color(0.15, 1.0, 0.42), "pillar_hp": 4, "branch_interval": 16.0, "dumb": 1.0, "smart": 0.0, "genius": 0.0, "goal": 6,  "exo_density": 6, "bonus_interval": 10.0, "bonus_duration": 10.0 },
	{ "num": 2, "name": "SECTOR 02 // COBALT MATRIX",     "pillar_color": Color(0.15, 0.82, 1.0), "pillar_hp": 4, "branch_interval": 13.0, "dumb": 0.7, "smart": 0.3, "genius": 0.0, "goal": 8,  "exo_density": 12, "bonus_interval": 11.0, "bonus_duration": 9.5 },
	{ "num": 3, "name": "SECTOR 03 // SOLAR LATTICE",     "pillar_color": Color(1.0, 0.88, 0.15), "pillar_hp": 5, "branch_interval": 10.5, "dumb": 0.4, "smart": 0.6, "genius": 0.0, "goal": 10, "exo_density": 16, "bonus_interval": 12.0, "bonus_duration": 9.0 },
	{ "num": 4, "name": "SECTOR 04 // AMBER CORE",        "pillar_color": Color(1.0, 0.48, 0.10), "pillar_hp": 5, "branch_interval": 8.5,  "dumb": 0.2, "smart": 0.6, "genius": 0.2, "goal": 12, "exo_density": 22, "bonus_interval": 13.0, "bonus_duration": 8.5 },
	{ "num": 5, "name": "SECTOR 05 // CRIMSON SPHERE",    "room_shape": "sphere",      "pillar_color": Color(1.0, 0.18, 0.65), "pillar_hp": 6, "branch_interval": 7.0,  "dumb": 0.0, "smart": 0.4, "genius": 0.6, "goal": 14, "exo_density": 26, "bonus_interval": 14.0, "bonus_duration": 8.0 },
	{ "num": 6, "name": "SECTOR 06 // OMEGA SINGULARITY", "room_shape": "wobbly_cube", "pillar_color": Color(0.68, 0.25, 1.0), "pillar_hp": 6, "branch_interval": 5.5,  "dumb": 0.0, "smart": 0.0, "genius": 1.0, "goal": 16, "exo_density": 30, "bonus_interval": 15.0, "bonus_duration": 7.5 },
]

const DEBUG_MODE: bool = true

# Persistent run state across levels
var unlocked_weapons: Array[String] = []
var regular_missiles: int = 0
var homing_missiles: int = 0
var saved_lives: int = -1 # -1 = use ship's max_lives on fresh run
var saved_hull: int = -1  # -1 = use ship's max_hull on fresh run
var voice_muted: bool = false
var auto_stabilize: bool = true

const MAX_BLAST_CHARGES := 4
var blast_charges: int = 0

# Persistent user preferences
const PREFS_PATH := "user://prefs.cfg"
var invert_pitch: bool = false
var music_volume: float = 0.8
var sfx_volume: float = 0.8


func _ready() -> void:
	load_high_score()
	load_prefs()
	apply_audio_prefs()


func reset_run() -> void:
	unlocked_weapons = []
	regular_missiles = 0
	homing_missiles = 0
	saved_lives = -1
	saved_hull = -1
	blast_charges = 0

func save_prefs() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "music_volume", music_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "voice_muted", SFX.voice_muted)
	cfg.set_value("controls", "invert_pitch", invert_pitch)
	cfg.save(PREFS_PATH)


func load_prefs() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) != OK:
		return
	music_volume = clampf(float(cfg.get_value("audio", "music_volume", 0.8)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.8)), 0.0, 1.0)
	SFX.voice_muted = bool(cfg.get_value("audio", "voice_muted", false))
	invert_pitch = bool(cfg.get_value("controls", "invert_pitch", false))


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
