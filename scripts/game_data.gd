extends Node

const LEVELS := [
	{ "num": 1, "name": "SECTOR 01 // EMERALD GRID",      "pillar_color": Color(0.15, 1.0, 0.42), "pillar_hp": 4, "branch_interval": 16.0, "dumb": 1.0, "smart": 0.0, "genius": 0.0, "goal": 6,  "critical_limit": 4,  "bonus_interval": 10.0, "bonus_duration": 10.0 },
	{ "num": 2, "name": "SECTOR 02 // COBALT MATRIX",     "pillar_color": Color(0.15, 0.82, 1.0), "pillar_hp": 4, "branch_interval": 13.0, "dumb": 0.7, "smart": 0.3, "genius": 0.0, "goal": 8,  "critical_limit": 24, "bonus_interval": 11.0, "bonus_duration": 9.5 },
	{ "num": 3, "name": "SECTOR 03 // SOLAR LATTICE",     "pillar_color": Color(1.0, 0.88, 0.15), "pillar_hp": 5, "branch_interval": 10.5, "dumb": 0.4, "smart": 0.6, "genius": 0.0, "goal": 10, "critical_limit": 22, "bonus_interval": 12.0, "bonus_duration": 9.0 },
	{ "num": 4, "name": "SECTOR 04 // AMBER CORE",        "pillar_color": Color(1.0, 0.48, 0.10), "pillar_hp": 5, "branch_interval": 8.5,  "dumb": 0.2, "smart": 0.6, "genius": 0.2, "goal": 12, "critical_limit": 22, "bonus_interval": 13.0, "bonus_duration": 8.5 },
	{ "num": 5, "name": "SECTOR 05 // CRIMSON NEXUS",     "pillar_color": Color(1.0, 0.18, 0.65), "pillar_hp": 6, "branch_interval": 7.0,  "dumb": 0.0, "smart": 0.4, "genius": 0.6, "goal": 14, "critical_limit": 20, "bonus_interval": 14.0, "bonus_duration": 8.0 },
	{ "num": 6, "name": "SECTOR 06 // OMEGA SINGULARITY", "pillar_color": Color(0.68, 0.25, 1.0), "pillar_hp": 6, "branch_interval": 5.5,  "dumb": 0.0, "smart": 0.0, "genius": 1.0, "goal": 16, "critical_limit": 18, "bonus_interval": 15.0, "bonus_duration": 7.5 },
]


const SAVE_PATH := "user://highscore.save"
var high_score: int = 0

var current_level: int = 1
var show_splash: bool = true


func get_level_data() -> Dictionary:
	var idx := clampi(current_level - 1, 0, LEVELS.size() - 1)
	return LEVELS.get(idx)


func _ready() -> void:
	load_high_score()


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
