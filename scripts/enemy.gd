extends Area3D

const PROFILES := {
	"dumb": { "hp": 1, "speed": 46.0, "turn": 3.4, "dodge": 0.0, "score": 100 },
	"smart": { "hp": 2, "speed": 50.0, "turn": 3.8, "dodge": 22.0, "score": 250 },
	"genius": { "hp": 4, "speed": 56.0, "turn": 4.6, "dodge": 48.0, "score": 500 },
}

const ENEMY_CATALOG := [
	{ "name": "QUAD ONE",  "health": 4, "wireframe": false, "attack_mode": "orbit_shot",  "scene": preload("res://scenes/quad_one.tscn"),  "color": Color("#38b000"), "type": "smart",  "is_ship": true, "scale": 1.6, "shot_speed": 62.0, "shot_frequency": 0.45, "level_speeds": [20.0, 24.0, 28.0, 32.0, 36.0, 40.0], "level_squad_nums": [2, 2, 4, 4, 5, 5] },
	{ "name": "EYE ONE",   "health": 3, "wireframe": false, "attack_mode": "flank_burst", "scene": preload("res://scenes/eye_one.tscn"),   "color": Color("#00bbf9"), "type": "smart",  "is_ship": true, "scale": 2.2, "shot_speed": 68.0, "shot_frequency": 0.40, "level_speeds": [24.0, 28.0, 32.0, 36.0, 40.0, 44.0], "level_squad_nums": [0, 3, 3, 4, 5, 6] },
	{ "name": "WING ONE",  "health": 3, "wireframe": false, "attack_mode": "flank_burst", "scene": preload("res://scenes/wing_one.tscn"),  "color": Color("#ff2a55"), "type": "genius", "is_ship": true, "scale": 2.4, "shot_speed": 74.0, "shot_frequency": 0.38, "level_speeds": [28.0, 32.0, 36.0, 40.0, 44.0, 48.0], "level_squad_nums": [0, 0, 2, 3, 4, 4] },
		{ "name": "TANKER ONE", "health": 8, "wireframe": false, "attack_mode": "lead_volley", "scene": preload("res://scenes/tanker_one.tscn"), "color": Color("#ff5500"), "type": "genius", "is_ship": true, "scale": 2.8, "shot_speed": 68.0, "shot_frequency": 0.35, "level_speeds": [14.0, 17.0, 20.0, 23.0, 26.0, 29.0], "level_squad_nums": [1, 0, 2, 3, 4, 4]},
	{ "name": "COG",       "health": 6, "wireframe": true,  "attack_mode": "lead_volley", "scene": preload("res://models/cog.glb"),       "color": Color("#00ff88"), "type": "genius", "is_ship": true, "scale": 2.8, "shot_speed": 78.0, "shot_frequency": 0.35, "level_speeds": [24.0, 28.0, 32.0, 36.0, 40.0, 44.0], "level_squad_nums": [0, 0, 0, 2, 2, 3] },
	{ "name": "KNOT",      "health": 5, "wireframe": true,  "attack_mode": "flank_burst", "scene": preload("res://models/knot.glb"),      "color": Color("#00bbf9"), "type": "genius", "is_ship": true, "scale": 2.8, "shot_speed": 72.0, "shot_frequency": 0.42, "level_speeds": [22.0, 26.0, 30.0, 34.0, 38.0, 42.0], "level_squad_nums": [0, 0, 0, 2, 3, 3] },
	{ "name": "PYRAMID",   "health": 3, "wireframe": true,  "attack_mode": "orbit_shot",  "scene": preload("res://models/pyramid.glb"),   "color": Color("#ff6b35"), "type": "smart",  "is_ship": true, "scale": 2.6, "shot_speed": 60.0, "shot_frequency": 0.45, "level_speeds": [16.0, 20.0, 24.0, 28.0, 32.0, 36.0], "level_squad_nums": [0, 0, 0, 0, 2, 3] },
	{ "name": "HONEYCOMB", "health": 1, "wireframe": true,  "attack_mode": "ram",         "scene": preload("res://models/honeycomb.glb"), "color": Color("#00f5d4"), "type": "dumb",   "is_ship": true, "scale": 2.4, "shot_speed": 55.0, "shot_frequency": 0.30, "level_speeds": [15.0, 18.0, 21.0, 24.0, 27.0, 30.0], "level_squad_nums": [0, 0, 0, 0, 0, 0] },
	{ "name": "DIAMOND",   "health": 2, "wireframe": false, "attack_mode": "ram",         "scene": preload("res://models/diamond.glb"),   "color": Color("#fee440"), "type": "dumb",   "is_ship": true, "scale": 2.4, "shot_speed": 55.0, "shot_frequency": 0.30, "level_speeds": [16.0, 19.0, 22.0, 25.0, 28.0, 31.0], "level_squad_nums": [0, 0, 0, 0, 0, 0] },
	{ "name": "ICO",       "health": 1, "wireframe": true,  "attack_mode": "ram",         "scene": preload("res://models/ico.glb"),       "color": Color("#9b5de5"), "type": "dumb",   "is_ship": true, "scale": 2.4, "shot_speed": 55.0, "shot_frequency": 0.30, "level_speeds": [15.0, 18.0, 21.0, 24.0, 27.0, 30.0], "level_squad_nums": [0, 0, 0, 0, 0, 0] },
	{ "name": "STAR",      "health": 2, "wireframe": true,  "attack_mode": "ram",         "scene": preload("res://models/star.glb"),      "color": Color("#f15bb5"), "type": "dumb",                    "scale": 2.4, "shot_speed": 55.0, "shot_frequency": 0.30, "level_speeds": [18.0, 21.0, 24.0, 27.0, 30.0, 33.0], "level_squad_nums": [0, 0, 0, 0, 0, 0] },
]

const MULTI_MAT_FOLDERS := {
	"QUAD ONE": "quad_one",
	"EYE ONE": "eye_one",
	"WING ONE": "wing_one",
	"TANKER ONE": "tanker_one",
}

var _shot_speed: float = 65.0
var _shot_frequency: float = 0.45


static var _glow_tex: ImageTexture
static var _last_deploy_voice_ms: int = 0

var _trail_mesh: ImmediateMesh = null
var _trail_node: MeshInstance3D = null
var _trail_points: Array[Vector3] = []

var _halo: MeshInstance3D
var _rotor_audio: AudioStreamPlayer3D = null

var hp: int = 1
var speed: float = 16.0
var turn_rate: float = 3.4
var dodge_power: float = 0.0
var score_value: int = 100
var enemy_type: String = "dumb"

var _vel: Vector3 = Vector3.ZERO
var _color: Color
var _spin_axis: Vector3
var _spin_speed: float
var _player: Node3D
var _retreat_timer: float = 0.0
var _hit_cooldown: float = 0.0
var _strafe_sign: float = 1.0

var enemy_name: String = "DRONE"
var attack_mode: String = "ram"
var debug_catalog_index: int = -1

var _is_ship: bool = false
var _model_root: Node3D

var _fire_timer: float = 1.2
var _preferred_range: float = 65.0

const HIT_COOLDOWN: float = 0.05

var _muzzle_mats: Array[StandardMaterial3D] = []
var _muzzle_points: Array[Marker3D] = []

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("target")
	add_to_group("enemy_drone")
	_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	_strafe_sign = 1.0 if randf() > 0.5 else -1.0

	_preferred_range = randf_range(36.0, 52.0)
	var base_interval := 1.0 / maxf(_shot_frequency, 0.05)
	_fire_timer = randf_range(base_interval * 0.7, base_interval * 1.3)


	_build_enemy_visual()
	_spin_axis = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
	if _spin_axis.length() < 0.1:
		_spin_axis = Vector3.UP
	_spin_speed = randf_range(0.8, 2.2)


	body_entered.connect(_on_body_entered)


var _hover_timer: float = 0.0
var _hover_cooldown: float = 3.0

var _flank_flip_timer: float = 2.2

func _physics_process(delta: float) -> void:
	if _is_ship:
		if _vel.length_squared() > 0.25:
			var fwd_dir := _vel.normalized()
			var desired_up := _player.global_transform.basis.y if is_instance_valid(_player) else Vector3.UP
			# Slowly blend enemy's current local up toward the player's canopy up
			var blended_up := global_transform.basis.y.lerp(desired_up, clampf(2.2 * delta, 0.0, 1.0)).normalized()
			if absf(fwd_dir.dot(blended_up)) > 0.98:
				blended_up = global_transform.basis.y
			var target_basis := Basis.looking_at(fwd_dir, blended_up)
			global_transform.basis = global_transform.basis.orthonormalized().slerp(target_basis, clampf(8.0 * delta, 0.0, 1.0))
			if is_instance_valid(_model_root):
				var side_speed := global_transform.basis.x.dot(_vel)
				_model_root.rotation.z = lerpf(_model_root.rotation.z, clampf(-side_speed * 0.025, -0.75, 0.75), 6.0 * delta)

	if is_instance_valid(_halo):
		var cam := get_viewport().get_camera_3d()
		if is_instance_valid(cam):
			_halo.look_at(cam.global_position, Vector3.UP)

	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)

	if not is_instance_valid(_player):
		_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	if not is_instance_valid(_player):
		return

	var to_player := _player.global_position - global_position
	var dist := to_player.length()
	if dist < 0.01:
		return
	var dir := to_player / dist

	# 1. RAM mode: charges directly into player hull
	if attack_mode == "ram" and dist <= 3.8 and _retreat_timer <= 0.0:
		_collide_with_player()
		return

	# Back off after taking a hit
	if _retreat_timer > 0.0:
		_retreat_timer -= delta
		var away := (-dir + Vector3(0.0, 0.25, 0.0)).normalized()
		_vel = _vel.lerp(away * (speed * 0.85), 4.5 * delta)
		global_position += _vel * delta
		_clamp_to_arena()
		return

	# Stationary hover / aim window so the player can lock onto them cleanly
	if _hover_timer > 0.0:
		_hover_timer -= delta
		_vel = _vel.lerp(Vector3.ZERO, 7.0 * delta)
		global_position += _vel * delta
		if attack_mode != "ram":
			_fire_timer -= delta
			if _fire_timer <= 0.0 and dist < 240.0:
				_execute_attack_volley(dist)
		_clamp_to_arena()
		return

	_hover_cooldown -= delta
	if _hover_cooldown <= 0.0 and dist < 210.0:
		_hover_timer = randf_range(1.2, 1.8)
		_hover_cooldown = randf_range(3.2, 5.0)
		return

	var desired := dir * speed
	var side := dir.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT

	# 2. Movement & Firing by attack_mode
	match attack_mode:
		"ram":
			desired = dir * speed
		"orbit_shot":
			var range_err := dist - _preferred_range
			var radial := clampf(range_err / 25.0, -0.85, 1.0)
			desired = (dir * radial + side * (_strafe_sign * 0.65)).normalized() * speed
			_fire_timer -= delta
			if _fire_timer <= 0.0 and dist < 210.0:
				_execute_attack_volley(dist)
		"flank_burst":
			_flank_flip_timer -= delta
			if _flank_flip_timer <= 0.0:
				_strafe_sign = -_strafe_sign
				_flank_flip_timer = randf_range(1.8, 2.6)
			var flank_range_err := dist - (_preferred_range * 0.85)
			var radial := clampf(flank_range_err / 22.0, -0.9, 1.0)
			var up_weave := Vector3.UP * (sin(Time.get_ticks_msec() * 0.003) * 0.35)
			desired = (dir * radial + side * (_strafe_sign * 1.15) + up_weave).normalized() * (speed * 1.12)
			_fire_timer -= delta
			if _fire_timer <= 0.0 and dist < 220.0:
				_execute_attack_volley(dist)
		"lead_volley":
			var sniper_range_err := dist - (_preferred_range * 1.25)
			var radial := clampf(sniper_range_err / 30.0, -0.8, 1.0)
			desired = (dir * radial + side * (_strafe_sign * 0.45)).normalized() * speed
			_fire_timer -= delta
			if _fire_timer <= 0.0 and dist < 260.0:
				_execute_attack_volley(dist)

	desired += _get_squad_steering()

	if dodge_power > 0.0:
		desired += _get_dodge_vector(dir) * dodge_power
		desired = desired.limit_length(speed)

	_vel = _vel.lerp(desired, clampf(turn_rate * delta, 0.0, 1.0))
	global_position += _vel * delta
	_update_propulsion_trail()

	if is_instance_valid(_rotor_audio):
		var spd_ratio := clampf(_vel.length() / maxf(speed, 1.0), 0.0, 1.3)
		_rotor_audio.pitch_scale = lerpf(_rotor_audio.pitch_scale, 0.94 + spd_ratio * 0.16, clampf(delta * 5.0, 0.0, 1.0))

	_clamp_to_arena()


static func get_squad_count(entry: Dictionary) -> int:
	var lvl_idx := clampi(GameData.current_level - 1, 0, 99)
	var squad_table: Array = entry.get("level_squad_nums", [1])
	if squad_table.is_empty():
		return 1
	return maxi(1, int(squad_table[mini(lvl_idx, squad_table.size() - 1)]))


func _execute_attack_volley(dist: float) -> void:
	var base_interval := 1.0 / maxf(_shot_frequency, 0.05)
	match attack_mode:
		"orbit_shot":
			_fire_enemy_bolt(_shot_speed, 0.25, 0.0)
			_fire_timer = base_interval * randf_range(0.9, 1.25)
		"flank_burst":
			_fire_enemy_bolt(_shot_speed, 0.35, 0.0)
			_fire_timer = base_interval * randf_range(1.0, 1.35)
		"lead_volley":
			_fire_enemy_bolt(_shot_speed * 1.08, 0.65, -0.07)
			_fire_enemy_bolt(_shot_speed * 1.08, 0.65, 0.07)
			_fire_timer = base_interval * randf_range(1.1, 1.45)
		_:
			_fire_enemy_bolt(_shot_speed, 0.0, 0.0)
			_fire_timer = base_interval


func _fire_enemy_bolt(bolt_speed: float = 82.0, lead_factor: float = 0.0, yaw_spread_rad: float = 0.0) -> void:
	var target_node: Node3D = _player
	var target_vel := Vector3.ZERO
	if is_instance_valid(_player) and _player is CharacterBody3D:
		target_vel = (_player as CharacterBody3D).velocity

	if not is_instance_valid(target_node):
		return

	var aim_pos := target_node.global_position
	if lead_factor > 0.0:
		var flight_time := global_position.distance_to(aim_pos) / maxf(bolt_speed, 1.0)
		aim_pos += target_vel * (flight_time * lead_factor)

	var shoot_dir := (aim_pos - global_position).normalized()
	if absf(yaw_spread_rad) > 0.001:
		shoot_dir = shoot_dir.rotated(Vector3.UP, yaw_spread_rad).normalized()

	var valid_muzzles: Array[Marker3D] = []
	for mp in _muzzle_points:
		if is_instance_valid(mp):
			valid_muzzles.append(mp)

	if valid_muzzles.size() > 0:
		for mp in valid_muzzles:
			var bolt := EnemyBolt.new()
			bolt.add_to_group("enemy_projectile")
			get_tree().current_scene.add_child(bolt)
			bolt.setup(mp.global_position, shoot_dir * bolt_speed, _color, self, _player)
	else:
		var bolt := EnemyBolt.new()
		bolt.add_to_group("enemy_projectile")
		get_tree().current_scene.add_child(bolt)
		bolt.setup(global_position + shoot_dir * 8.0, shoot_dir * bolt_speed, _color, self, _player)

	_flash_muzzle()
	SFX.play("enemy_laser", -5.0, 0.12)


func _clamp_to_arena() -> void:
	global_position.x = clampf(global_position.x, -132.0, 132.0)
	global_position.z = clampf(global_position.z, -132.0, 132.0)
	global_position.y = clampf(global_position.y, 6.0, 142.0)


func set_spit_velocity(vel: Vector3) -> void:
	_vel = vel

func _build_enemy_visual() -> void:
	var lvl: Dictionary = GameData.get_level_data()
	var lvl_idx := clampi(GameData.current_level - 1, 0, 99)
	var r := randf()
	var d_prob: float = lvl.get("dumb", 1.0)
	var s_prob: float = lvl.get("smart", 0.0)
	if r < d_prob:
		enemy_type = "dumb"
	elif r < d_prob + s_prob:
		enemy_type = "smart"
	else:
		enemy_type = "genius"

	var prof: Dictionary = PROFILES.get(enemy_type)
	hp = prof.get("hp", 1)

	speed = prof.get("speed", 34.0) * 0.72
	turn_rate = prof.get("turn", 2.8)
	dodge_power = prof.get("dodge", 0.0) * 0.55
	score_value = prof.get("score", 100)

	var matching := Array()
	var active_catalog := Array()

	for item in ENEMY_CATALOG:
		var sq_arr: Array = item.get("level_squad_nums",)
		var sq_num := int(sq_arr[mini(lvl_idx, sq_arr.size() - 1)]) if not sq_arr.is_empty() else 1
		if sq_num <= 0:
			continue
		active_catalog.append(item)
		if item.get("type") == enemy_type:
			matching.append(item)

	var entry: Dictionary = {}

	if debug_catalog_index >= 0 and debug_catalog_index < ENEMY_CATALOG.size():
		entry = ENEMY_CATALOG[debug_catalog_index]
		enemy_type = str(entry.get("type", "dumb"))
		prof = PROFILES.get(enemy_type)
		turn_rate = prof.get("turn", 2.8)
		dodge_power = prof.get("dodge", 0.0) * 0.55
		score_value = prof.get("score", 100)
	else:
		var fallback := active_catalog if not active_catalog.is_empty() else ENEMY_CATALOG
		entry = matching.pick_random() if not matching.is_empty() else fallback.pick_random()

	var speed_table: Array = entry.get("level_speeds", [])
	if not speed_table.is_empty():
		speed = float(speed_table[mini(lvl_idx, speed_table.size() - 1)])

	_color = entry.get("color", Color.WHITE)
	_is_ship = entry.get("is_ship", false)
	enemy_name = str(entry.get("name", "DRONE")).to_upper()
	hp = int(entry.get("health", prof.get("hp", 1)))
	var is_wireframe: bool = bool(entry.get("wireframe", false))
	attack_mode = str(entry.get("attack_mode", "ram"))

	_shot_speed = float(entry.get("shot_speed", 65.0))
	_shot_frequency = float(entry.get("shot_frequency", 0.45))

	var packed: PackedScene = entry.get("scene")
	if packed:
		_model_root = packed.instantiate()
		add_child(_model_root)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(_color.r * 1.4, _color.g * 1.4, _color.b * 1.4, 1.0)
		_apply_material_recursive(_model_root, mat, is_wireframe)

	scale = Vector3.ONE * float(entry.get("scale", 2.6))

	match enemy_name:
		"QUAD ONE":
			_attach_engine_audio("drone_loop", 6.0, 135.0)
		"TANKER ONE":
			_attach_engine_audio("drone_loop", 6.5, 165.0)
			_init_propulsion_trail(Color("#ff5500"))
		"EYE ONE":
			_attach_engine_audio("drone_loop", 4.0, 130.0)
			_init_propulsion_trail(Color("#00bbf9"))
		"WING ONE":
			_attach_engine_audio("drone_loop", 2.5, 145.0)
			_init_propulsion_trail(Color("#ff2a55"))
		_:
			_attach_engine_audio("drone_loop", 5.0, 125.0)

	_attach_distance_glow()

	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_deploy_voice_ms > 2200 and SFX.has_method("play_enemy_deployed"):
		_last_deploy_voice_ms = now_ms
		_announce_deployment_deferred.call_deferred()


func _announce_deployment_deferred() -> void:
	if is_instance_valid(self) and SFX.has_method("play_enemy_deployed"):
		SFX.play_enemy_deployed(enemy_name, global_position)


func _attach_distance_glow() -> void:
	if _glow_tex == null:
		var sz := 64
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var half := float(sz - 1) * 0.5
		for y in range(sz):
			for x in range(sz):
				var dx := (float(x) - half) / half
				var dy := (float(y) - half) / half
				var d := sqrt(dx * dx + dy * dy)
				var a := clampf(1.0 - d, 0.0, 1.0)
				# Smooth quadratic radial falloff
				a = pow(a, 1.8) * 0.85
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
		_glow_tex = ImageTexture.create_from_image(img)

	_halo = MeshInstance3D.new()
	var quad := QuadMesh.new()
	# Enemy root is scaled 8.4x
	quad.size = Vector2(2.5, 2.5)
	_halo.mesh = quad

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _glow_tex
	mat.albedo_color = Color(
		clampf(_color.r * 1.5, 0.0, 2.0),
		clampf(_color.g * 1.5, 0.0, 2.0),
		clampf(_color.b * 1.5, 0.0, 2.0),
		0.95
	)
	_halo.material_override = mat
	add_child(_halo)


func _apply_material_recursive(node: Node, mat: Material, wireframe: bool = false) -> void:
	if MULTI_MAT_FOLDERS.has(enemy_name):
		if node.name == "Muzzle" and not (node is MeshInstance3D):
			for child in node.get_children():
				if child is Marker3D:
					_muzzle_points.append(child as Marker3D)
		elif node is MeshInstance3D:
			_apply_custom_tres_materials(node as MeshInstance3D, MULTI_MAT_FOLDERS[enemy_name])
	elif node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if wireframe and mi.mesh != null:
			mi.mesh = _build_wireframe_mesh(mi.mesh)
		mi.material_override = mat

	for child in node.get_children():
		_apply_material_recursive(child, mat, wireframe)


func _apply_custom_tres_materials(mi: MeshInstance3D, folder: String) -> void:
	mi.material_override = null
	if mi.mesh == null:
		return
	var slot_keys := ["Body", "Belly", "Mouth", "Face", "Arm", "Motor", "Ring", "Sphere", "Eye.002", "Eye", "Iris", "Pupil", "TopBack", "Hull", "Wings", "Rim", "Exhaust", "Barrel", "Muzzle"]
	for s in range(mi.mesh.get_surface_count()):
		var orig_mat := mi.mesh.surface_get_material(s)
		var raw_name := orig_mat.resource_name.to_lower() if orig_mat != null else ""
		var matched_tres := ""
		for k in slot_keys:
			if k.to_lower() in raw_name:
				matched_tres = k
				break
		if matched_tres == "":
			var n_lower := mi.name.to_lower()
			if "gun" in n_lower:
				matched_tres = ["Barrel", "Barrel", "Muzzle"][mini(s, 2)]
			elif "cylinder" in n_lower:
				matched_tres = "Barrel" if s == 0 else "Muzzle"
			elif "rotor" in n_lower:
				matched_tres = ["Arm", "Motor", "Ring"][mini(s, 2)]
			elif folder == "eye_one":
				matched_tres = ["Sphere", "Eye", "Iris", "Pupil"][mini(s, 3)]
			elif folder == "wing_one":
				matched_tres = ["Body", "TopBack", "Eye", "Barrel", "Muzzle"][mini(s, 4)]
			else:
				matched_tres = ["Body", "Belly", "Mouth", "Face"][mini(s, 3)]

		var mat_path := "res://materials/%s/%s.tres" % [folder, matched_tres]
		if ResourceLoader.exists(mat_path):
			var loaded_mat := load(mat_path) as StandardMaterial3D
			if matched_tres == "Muzzle" and loaded_mat != null:
				var m_mat := loaded_mat.duplicate() as StandardMaterial3D
				m_mat.albedo_color = Color("#3a0d14")
				m_mat.emission_enabled = true
				m_mat.emission = Color("#ff1a2b")
				m_mat.emission_energy_multiplier = 0.0
				mi.set_surface_override_material(s, m_mat)
				_muzzle_mats.append(m_mat)
			else:
				mi.set_surface_override_material(s, loaded_mat)


func _build_wireframe_mesh(src_mesh: Mesh) -> ArrayMesh:
	var out_mesh := ArrayMesh.new()
	var line_verts := PackedVector3Array()

	for s in range(src_mesh.get_surface_count()):
		var arrays := src_mesh.surface_get_arrays(s)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]

		if indices != null and indices.size() >= 3:
			for i in range(0, indices.size() - 2, 3):
				var a := verts[indices[i]]
				var b := verts[indices[i + 1]]
				var c := verts[indices[i + 2]]
				line_verts.append(a); line_verts.append(b)
				line_verts.append(b); line_verts.append(c)
				line_verts.append(c); line_verts.append(a)
		else:
			for i in range(0, verts.size() - 2, 3):
				var a := verts[i]
				var b := verts[i + 1]
				var c := verts[i + 2]
				line_verts.append(a); line_verts.append(b)
				line_verts.append(b); line_verts.append(c)
				line_verts.append(c); line_verts.append(a)

	if not line_verts.is_empty():
		var line_arrays := []
		line_arrays.resize(Mesh.ARRAY_MAX)
		line_arrays[Mesh.ARRAY_VERTEX] = line_verts
		out_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
		return out_mesh
	return src_mesh as ArrayMesh


func _get_dodge_vector(dir_to_player: Vector3) -> Vector3:
	var dodge := Vector3.ZERO
	var side := dir_to_player.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT

	for bolt in get_tree().get_nodes_in_group("player_laser"):
		if not is_instance_valid(bolt) or not (bolt is Node3D):
			continue
		var bolt_node := bolt as Node3D
		var offset: Vector3 = global_position - bolt_node.global_position
		var b_dist := offset.length()
		if b_dist < 42.0 and b_dist > 0.1:
			var bolt_fwd := -bolt_node.global_transform.basis.z

	if enemy_type == "genius" and is_instance_valid(_player):
		var p_fwd := -_player.global_transform.basis.z
		var from_p := (global_position - _player.global_position).normalized()
		if p_fwd.dot(from_p) > 0.92:
			var weave := sin(Time.get_ticks_msec() * 0.009 + get_instance_id()) * _strafe_sign
			dodge += side * weave + Vector3.UP * cos(Time.get_ticks_msec() * 0.007) * 0.5

	return dodge

func register_hit(impact_from: Vector3, amount: int = 1) -> void:
	if _hit_cooldown > 0.0:
		return

	hp -= amount
	_hit_cooldown = HIT_COOLDOWN
	flash_hit()

	if hp <= 0:
		var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
		if spawner and spawner.has_method("destroy_target"):
			spawner.destroy_target(self)
		else:
			_die()
		var hud := get_tree().current_scene.get_node_or_null("GameHUD")
		if is_instance_valid(hud) and hud.has_method("add_score"):
			hud.add_score(score_value)
		return

	# Bounce back, retreat briefly, then re-attack
	var bounce_dir := (global_position - impact_from).normalized()
	if bounce_dir.length_squared() < 0.01:
		bounce_dir = Vector3.UP
	_vel = (bounce_dir + Vector3(0.0, 0.3, 0.0)).normalized() * (speed * 1.35)
	_retreat_timer = 1.25 if enemy_type == "smart" else 1.05
	_strafe_sign *= -1.0

func take_damage(amount: float) -> void:
	var src := _player.global_position if is_instance_valid(_player) else global_position
	register_hit(src, int(ceilf(amount)))

func flash_hit() -> void:
	SFX.play("hull_hit", -3.0, 0.15)
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(2.5, 2.5, 2.5, 1.0)

	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(self, meshes)
	var prev_mats: Array[Material] = []
	for m in meshes:
		prev_mats.append(m.material_override)
		m.material_override = flash_mat

	var orig_scale := scale
	scale = orig_scale * 1.18

	var tw := create_tween()
	tw.tween_property(self, "scale", orig_scale, 0.1)
	tw.tween_callback(func() -> void:
		for i in range(meshes.size()):
			if is_instance_valid(meshes[i]):
				meshes[i].material_override = prev_mats[i]
	)

func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_meshes(child, out)

func _die(silent: bool = false) -> void:
	if not silent:
		SFX.play("explosion", 1.5, 0.1)
	var root := get_tree().current_scene
	if root and root.has_method("on_enemy_killed"):
		root.on_enemy_killed(global_position, _color)
	queue_free()

func _on_body_entered(body: Node) -> void:
	if body == _player:
		_collide_with_player()

func _collide_with_player() -> void:
	if not is_instance_valid(_player) or _hit_cooldown > 0.0:
		return
	if _player.has_method("take_damage"):
		_player.take_damage(1)
	var push := (_player.global_position - global_position).normalized()
	if push.length_squared() > 0.01 and _player is CharacterBody3D:
		_player.velocity = push * 6.5
	register_hit(_player.global_position, 1)


func _flash_muzzle() -> void:
	for m_mat in _muzzle_mats:
		if m_mat == null:
			continue
		m_mat.albedo_color = Color("#ff2233")
		m_mat.emission_energy_multiplier = 4.5
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(m_mat, "emission_energy_multiplier", 0.0, 0.18).set_ease(Tween.EASE_OUT)
		tw.tween_property(m_mat, "albedo_color", Color("#3a0d14"), 0.18).set_ease(Tween.EASE_OUT)


func _attach_engine_audio(stream_key: String, vol_db: float = -2.0, max_dist: float = 150.0) -> void:
	var stream := SFX.get_stream(stream_key) if SFX.has_method("get_stream") else null
	if stream == null:
		return
	_rotor_audio = AudioStreamPlayer3D.new()
	_rotor_audio.bus = &"SFX"
	_rotor_audio.stream = stream
	_rotor_audio.volume_db = vol_db
	_rotor_audio.unit_size = 24.0
	_rotor_audio.max_distance = max_dist
	_rotor_audio.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	_rotor_audio.panning_strength = 1.6
	_rotor_audio.pitch_scale = randf_range(0.95, 1.05)
	add_child(_rotor_audio)
	_rotor_audio.play()


func _get_squad_steering() -> Vector3:
	var steer := Vector3.ZERO
	var mates := 0
	var center := Vector3.ZERO
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self or not (other is Node3D):
			continue
		var other_name := str(other.get("enemy_name"))
		if other_name != enemy_name:
			continue
		var diff := global_position - (other as Node3D).global_position
		var d := diff.length()
		if d < 0.01 or d > 65.0:
			continue
		mates += 1
		center += (other as Node3D).global_position
		if d < 12.0:
			# Soft repulsion so they don't clip inside each other
			steer += (diff / d) * ((12.0 - d) / 12.0) * 18.0
	if mates > 0:
		center /= float(mates)
		var to_center := center - global_position
		if to_center.length() > 18.0:
			# Gentle pull toward wingman so the squadron flies together
			steer += to_center.normalized() * 10.0
	return steer


func _init_propulsion_trail(trail_color: Color) -> void:
	_trail_mesh = ImmediateMesh.new()
	_trail_node = MeshInstance3D.new()
	_trail_node.mesh = _trail_mesh
	_trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = trail_color
	_trail_node.material_override = mat
	get_tree().current_scene.add_child(_trail_node)


func _update_propulsion_trail() -> void:
	if _trail_mesh == null or not is_instance_valid(_trail_node):
		return
	var exhaust_pos := global_position + global_transform.basis.z * (1.1 * scale.x)
	if _trail_points.is_empty() or _trail_points[0].distance_squared_to(exhaust_pos) > 0.35:
		_trail_points.push_front(exhaust_pos)
		if _trail_points.size() > 14:
			_trail_points.pop_back()
	_trail_mesh.clear_surfaces()
	if _trail_points.size() < 2:
		return
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if is_instance_valid(cam) else global_position + Vector3.UP * 20.0
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var total := float(_trail_points.size() - 1)
	for i in range(_trail_points.size()):
		var t := 1.0 - (float(i) / total)
		var p := _trail_points[i]
		var tangent := (_trail_points[maxi(0, i - 1)] - _trail_points[mini(_trail_points.size() - 1, i + 1)]).normalized()
		if tangent.length_squared() < 0.01:
			tangent = Vector3.FORWARD
		var to_cam := (cam_pos - p).normalized()
		var side := tangent.cross(to_cam).normalized() * (0.55 * t)
		var col := Color(0.2, 0.85, 1.0, t * 0.75)
		_trail_mesh.surface_set_color(col)
		_trail_mesh.surface_add_vertex(p - side)
		_trail_mesh.surface_set_color(col)
		_trail_mesh.surface_add_vertex(p + side)
	_trail_mesh.surface_end()


func _exit_tree() -> void:
	if is_instance_valid(_trail_node):
		_trail_node.queue_free()
