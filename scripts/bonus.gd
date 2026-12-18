class_name Bonus
extends Node3D

const TUNNEL_REWARD_GROUP := &"tunnel_reward_bonus"

const BONUS_CATALOG := {
	"laser": {
		"name": "PULSE LASER",
		"is_weapon": true,
		"audio": "voice_laser",
		"radar_color": Color(0.2, 0.95, 1.0, 1.0), # Cyan
		"levels": [],
		"frequency": 0.0, # Placed once in Sector 1; never rolled as a random or tunnel bonus.
		},
	"blast": {
		"name": "BLAST WAVE",
		"scene": preload("res://models/blast.glb"),
		"radar_color": Color(1.0, 0.14, 0.36, 1.0), # Hot Crimson / Magenta
		"use_embedded_mats": true,
		"is_weapon": true,
		"audio": "blast",
		"levels": [4, 5, 6],
		"frequency": 0.45,
		},
	"life": {
		"name": "EXTRA LIFE",
		"scene": preload("res://models/life.glb"),
		"radar_color": Color(0.18, 1.0, 0.42, 1.0), # Bright Green
		"use_embedded_mats": true,
		"surface_mats": [
			preload("res://materials/life/Face.tres"),
			preload("res://materials/life/Side.tres"),
			],
		"audio": "life",
		"levels": [3, 4, 5, 6],
		"frequency": 0.35, # Rare
		},
	"regenerate": {
		"name": "HULL REGENERATE",
		"scene": preload("res://models/bonus/regenerate.glb"),
		"radar_color": Color(1.0, 0.82, 0.15, 1.0), # Amber / Gold Wrench
		"use_embedded_mats": true,
		"audio": "regenerate",
		"levels": [1, 2, 3, 4, 5, 6],
		"frequency": 1.4, # Common
		},
	"missiles": {
		"name": "MISSILES",
		"scene": preload("res://models/missile.glb"),
		"radar_color": Color(0.2, 0.72, 1.0, 1.0), # Electric Blue
		"use_embedded_mats": true,
		"is_weapon": true,
		"surface_mats": [
			preload("res://materials/missile/Body_straight.tres"),
			null,
			null,
			null,
			],
		"audio": "missiles",
		"levels": [2, 3, 4, 5, 6],
		"frequency": 1.2, # Common
		},
	"homing_missiles": {
		"name": "HOMING MISSILES",
		"scene": preload("res://models/missile.glb"),
		"radar_color": Color(1.0, 0.48, 0.10, 1.0), # Vivid Orange
		"use_embedded_mats": true,
		"surface_mats": [
			preload("res://materials/missile/Body_homing.tres"),
			null,
			null,
			null,
			],
		"audio": "homing_missiles",
		"is_weapon": true,
		"levels": [3, 4, 5, 6],
		"frequency": 0.8, # Uncommon
		},
	"shield": {
		"name": "AEGIS SHIELD",
		"scene": preload("res://models/shield.glb"),
		"radar_color": Color(0.25, 1.0, 0.78, 1.0), # Ice Mint
		"use_embedded_mats": true,
		"audio": "shield",
		"levels": [2, 3, 4, 5, 6],
		"frequency": 1.0, # Standard
		},
	"turret": {
		"name": "AUTO TURRET",
		"scene": preload("res://models/shell.glb"),
		"radar_color": Color(0.35, 1.0, 0.55, 1.0), # Emerald-Lime
		"use_embedded_mats": true,
		"surface_mats": [
			preload("res://materials/shell.tres"),
			],
		"is_weapon": true,
		"scale_mult": 2.2,
		"center_bounds": true,
		"audio": "turret",
		"levels":[4, 5, 6],
		"frequency": 0.9,
		}
	}


var bonus_type: String = "life"
var heal_amount: int = 4
var collect_radius: float = 12.0
var hit_radius: float = 14.0
var lifetime: float = 10.0
var is_tunnel_reward := false

var _model_holder: Node3D
var _bubble_mesh: MeshInstance3D
var _ring_mesh: MeshInstance3D
var _player: Node3D
var _base_y: float = 0.0
var _t: float = 0.0
var _collected: bool = false

func _ready() -> void:
	add_to_group("bonus")
	if is_tunnel_reward:
		add_to_group(TUNNEL_REWARD_GROUP)
	_base_y = position.y if is_tunnel_reward else global_position.y
	var cache_owner := get_tree().current_scene
	if not is_instance_valid(cache_owner):
		cache_owner = self
	_player = cache_owner.get_node_or_null("PlayerShip")

	var entry: Dictionary = BONUS_CATALOG.get(bonus_type, BONUS_CATALOG["life"])
	var bubble_color: Color = entry.get("radar_color", Color(0.25, 1.0, 0.78, 1.0))

	# 1. Instantiate & apply materials from BONUS_CATALOG
	_model_holder = Node3D.new()
	add_child(_model_holder)
	if bonus_type == "laser" and is_instance_valid(_player):
		var halo := _player.get_node_or_null("player_ship/TurtleRig/LaserHalo") as MeshInstance3D
		if is_instance_valid(halo):
			var pickup_halo := halo.duplicate(0) as MeshInstance3D
			pickup_halo.position = Vector3.ZERO
			pickup_halo.scale *= 5.25
			pickup_halo.show()
			_model_holder.add_child(pickup_halo)
	var scene: PackedScene = entry.get("scene")
	if scene != null:
		var inst := scene.instantiate()
		inst.scale = Vector3.ONE * 3.5

		if entry.has("surface_mats"):
			var mats: Array = entry["surface_mats"]
			_apply_surface_materials(inst, mats)
		if not bool(entry.get("use_embedded_mats", false)):
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = entry.get("icon_color", bubble_color)
			_apply_material_recursive(inst, mat)

		if bonus_type == "turret":
			var upper_shell := inst.find_child("StJack_UP", true, false) as MeshInstance3D
			if is_instance_valid(upper_shell):
				upper_shell.set(&"blend_shapes/Open", 1.75)

		var s_mult := float(entry.get("scale_mult", 1.0))
		if not is_equal_approx(s_mult, 1.0):
			inst.scale *= s_mult
		if bool(entry.get("center_bounds", false)):
			var aabb := _compute_visual_aabb(inst)
			if aabb.size.length_squared() > 0.0001:
				inst.position -= aabb.get_center() * inst.scale
		if entry.has("offset"):
			inst.position += entry["offset"]

		_model_holder.add_child(inst)

	var shared_meshes: Dictionary = cache_owner.get_meta(&"_cached_bonus_meshes", {}) as Dictionary
	if shared_meshes.is_empty():
		var base_sph := SphereMesh.new()
		base_sph.radius = 5.4
		base_sph.height = 10.8
		base_sph.radial_segments = 20
		base_sph.rings = 12
		var base_torus := TorusMesh.new()
		base_torus.inner_radius = 5.5
		base_torus.outer_radius = 5.85
		base_torus.rings = 24
		base_torus.ring_segments = 6
		shared_meshes = { "sph": base_sph, "torus": base_torus }
		cache_owner.set_meta(&"_cached_bonus_meshes", shared_meshes)

	var mat_cache: Dictionary = cache_owner.get_meta(&"_cached_bonus_mats", {}) as Dictionary
	var pair: Dictionary = mat_cache.get(bonus_type, {}) as Dictionary
	if pair.is_empty():
		var b_mat := StandardMaterial3D.new()
		b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		b_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		b_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		b_mat.albedo_color = Color(bubble_color.r, bubble_color.g, bubble_color.b, 0.22)

		var r_mat := StandardMaterial3D.new()
		r_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		r_mat.albedo_color = bubble_color

		pair = { "bubble": b_mat, "ring": r_mat }
		mat_cache[bonus_type] = pair
		cache_owner.set_meta(&"_cached_bonus_mats", mat_cache)

	_bubble_mesh = MeshInstance3D.new()
	_bubble_mesh.mesh = shared_meshes["sph"] as SphereMesh
	_bubble_mesh.material_override = pair["bubble"] as StandardMaterial3D
	add_child(_bubble_mesh)

	_ring_mesh = MeshInstance3D.new()
	_ring_mesh.mesh = shared_meshes["torus"] as TorusMesh
	_ring_mesh.material_override = pair["ring"] as StandardMaterial3D
	add_child(_ring_mesh)


static func get_bonus_types_for_level(level: int) -> Array[String]:
	var types: Array[String] = []
	for key in BONUS_CATALOG:
		var entry: Dictionary = BONUS_CATALOG[key]
		var levels: Array = entry.get("levels", [])
		if float(entry.get("frequency", 1.0)) > 0.0 and (levels.is_empty() or level in levels):
			types.append(key)
	return types


static func pick_bonus_for_level(level: int, player: Node = null) -> String:
	var candidates: Array[String] = []
	var weights: Array[float] = []
	var total_weight := 0.0

	var is_full_hull := false
	var is_max_lives := false
	var blast_capacity := 4
	if is_instance_valid(player):
		blast_capacity = maxi(int(player.get("blast_capacity")), 1)
		var hull_full: bool = player.hull >= player.max_hull
		var laser_hot: bool = ("_laser_overheated" in player and player._laser_overheated) or ("_laser_heat" in player and player._laser_heat > 0.25)
		is_full_hull = hull_full and not laser_hot
		is_max_lives = player.lives >= player.max_lives

	for key in get_bonus_types_for_level(level):
		if key == "regenerate" and is_full_hull:
			continue
		if key == "life" and is_max_lives:
			continue
		if key == "blast" and GameData.blast_charges >= blast_capacity:
			continue

		var freq := float(BONUS_CATALOG[key].get("frequency", 1.0))
		candidates.append(key)
		weights.append(freq)
		total_weight += freq

	if candidates.is_empty():
		return ""

	var roll := randf() * total_weight
	var cumulative := 0.0
	for i in range(candidates.size()):
		cumulative += weights[i]
		if roll <= cumulative:
			return candidates[i]

	return candidates.back()


func _compute_visual_aabb(root: Node3D) -> AABB:
	var result := AABB()
	var first := true
	for child in root.find_children("*", "VisualInstance3D", true, false):
		var vi := child as VisualInstance3D
		# Include the child mesh's local transform (e.g., Blender object location offset)
		var xform := Transform3D.IDENTITY
		var cur: Node = vi
		while cur != null and cur != root:
			if cur is Node3D:
				xform = (cur as Node3D).transform * xform
			cur = cur.get_parent()
		var b := xform * vi.get_aabb()
		if first:
			result = b
			first = false
		else:
			result = result.merge(b)
	return result



func _apply_material_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_apply_material_recursive(child, mat)

func _apply_surface_materials(node: Node, mats: Array) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		mi.material_override = null
		var count := mini(mi.get_surface_override_material_count(), mats.size())
		for s in range(count):
			if mats[s] is Material:
				mi.set_surface_override_material(s, mats[s])
	for child in node.get_children():
		_apply_surface_materials(child, mats)

func get_radar_color() -> Color:
	var entry: Dictionary = BONUS_CATALOG.get(bonus_type, BONUS_CATALOG["life"])
	return entry.get("radar_color", Color(0.25, 1.0, 0.78, 1.0))

func get_bonus_name() -> String:
	var entry: Dictionary = BONUS_CATALOG.get(bonus_type, BONUS_CATALOG["life"])
	return str(entry.get("name", "BONUS"))

func _process(delta: float) -> void:
	if _collected:
		return

	_t += delta
	if is_tunnel_reward:
		position.y = _base_y + sin(_t * 2.4) * 0.35
	else:
		lifetime -= delta
		if lifetime <= 0.0:
			queue_free()
			return
		global_position.y = _base_y + sin(_t * 2.4) * 1.4
	if is_instance_valid(_model_holder):
		_model_holder.rotate_x(1.35 * delta)
		_model_holder.rotate_y(2.15 * delta)
		_model_holder.rotate_z(0.95 * delta)
	if is_instance_valid(_ring_mesh):
		_ring_mesh.rotate_x(1.1 * delta)
		_ring_mesh.rotate_z(0.8 * delta)

	if not is_tunnel_reward and lifetime < 3.0:
		visible = int(_t * 10.0) % 2 == 0

	if not is_instance_valid(_player):
		_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	if is_instance_valid(_player):
		if global_position.distance_to(_player.global_position) <= collect_radius:
			_pop_and_collect()


func collect() -> void:
	if not _collected:
		_pop_and_collect()


func _pop_and_collect() -> void:
	_collected = true
	SFX.play("bonus", 2.0, 0.0)

	var entry: Dictionary = BONUS_CATALOG.get(bonus_type, {})
	var is_new_weapon := bool(entry.get("is_weapon", false)) and not (bonus_type in GameData.unlocked_weapons)
	var reveal_laser := bonus_type == "laser" and is_new_weapon and is_instance_valid(_player) and _player.has_method("grant_weapon_bonus")
	var audio_key: String = entry.get("audio", "")
	if not audio_key.is_empty() and not reveal_laser:
		if is_new_weapon and SFX.has_method("play_new_weapon"):
			SFX.play_new_weapon(audio_key)
		else:
			SFX.play(audio_key, 2.0, 0.0)

	var bonus_name: String = entry.get("name", bonus_type.to_upper())
	var bonus_col: Color = entry.get("radar_color", Color(0.2, 0.95, 1.0, 1.0))

	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if is_instance_valid(hud) and hud.has_method("show_banner"):
		var prefix := "NEW WEAPON // " if is_new_weapon else ""
		hud.show_banner(prefix + bonus_name, bonus_col)

	if is_instance_valid(_player):
		var pod := _player.get_node_or_null("missile_pod")
		match bonus_type:
			"laser":
				if _player.has_method("grant_weapon_bonus"):
					_player.call("grant_weapon_bonus", "laser", reveal_laser)
			"life":
				if _player.has_method("add_life"):
					_player.add_life(1)
			"regenerate":
				if _player.has_method("heal_hull"):
					_player.heal_hull(heal_amount)
			"missiles":
				if is_instance_valid(pod):
					pod.reload_missiles(false)
			"homing_missiles":
				if is_instance_valid(pod):
					pod.reload_missiles(true)
			"shield":
				if _player.has_method("activate_shield"):
					_player.activate_shield(10.0)
			"blast":
				if _player.has_method("add_blast_charge"):
					_player.add_blast_charge(1)
			"turret":
				var turret_node := _player.get_node_or_null("player_ship/turret")
				if is_instance_valid(turret_node) and turret_node.has_method("reload_turret"):
					turret_node.reload_turret()

	# Burst of colored particles + quick pop scale before freeing
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", Vector3.ONE * 1.45, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(queue_free)
