extends Node3D

var max_missiles: int = 8

var regular_missiles: int = 0
var homing_missiles: int = 0
var has_regular_mag: bool = false
var has_homing_mag: bool = false

var _missiles := Array()
var _next_left: bool = true
var _fire_was_pressed: bool = false

@onready var _ship: CharacterBody3D = get_parent()
@onready var _left_gun: Marker3D = get_node("../player_ship/LeftGun")
@onready var _right_gun: Marker3D = get_node("../player_ship/RightGun")
@onready var _hud := get_tree().current_scene.get_node_or_null("GameHUD")

func _ready() -> void:
	max_missiles = maxi(int(_ship.get("missile_mag_capacity")), 1)
	has_regular_mag = "missiles" in GameData.unlocked_weapons
	has_homing_mag = "homing_missiles" in GameData.unlocked_weapons
	regular_missiles = clampi(GameData.regular_missiles, 0, max_missiles)
	homing_missiles = clampi(GameData.homing_missiles, 0, max_missiles)
	GameData.regular_missiles = regular_missiles
	GameData.homing_missiles = homing_missiles
	_sync_hud(false)


func _physics_process(delta: float) -> void:
	var pressed := Input.is_action_pressed("fire_missile") or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	# Ignore held fire input during the ship fly-in intro.
	if is_instance_valid(_ship) and _ship.get("_intro_timer") > 0.0:
		_fire_was_pressed = pressed
		_update_missiles(delta)
		return

	if pressed and not _fire_was_pressed:
		if not ("laser" in GameData.unlocked_weapons):
			SFX.play("dry_fire", -2.0, 0.0)
		else:
			var locked_target: Area3D = _ship.get_locked_target() if is_instance_valid(_ship) else null
			if is_instance_valid(locked_target) and homing_missiles > 0:
				homing_missiles -= 1
				GameData.homing_missiles = homing_missiles
				_sync_hud(false)
				_launch(locked_target, true)
			elif regular_missiles > 0:
				regular_missiles -= 1
				GameData.regular_missiles = regular_missiles
				_sync_hud(false)
				_launch(null, false)
			elif homing_missiles > 0:
				homing_missiles -= 1
				GameData.homing_missiles = homing_missiles
				_sync_hud(false)
				_launch(null, true)
			else:
				SFX.play("dry_fire", -2.0, 0.0)

	_fire_was_pressed = pressed
	_update_missiles(delta)


static var _missile_mesh: CapsuleMesh
static var _ring_mesh: TorusMesh


func _launch(target: Area3D, is_homing: bool) -> void:
	# Match the exact colors of the two missile bonuses
	var warhead_col := Color(1.0, 0.48, 0.10, 1.0) if is_homing else Color(0.2, 0.72, 1.0, 1.0)

	if _missile_mesh == null:
		_missile_mesh = CapsuleMesh.new()
		_missile_mesh.radius = 0.24
		_missile_mesh.height = 1.9
		_missile_mesh.radial_segments = 10
		_missile_mesh.rings = 4

	var body_mat := StandardMaterial3D.new()
	body_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	body_mat.albedo_color = warhead_col

	var missile := Node3D.new()
	var body := MeshInstance3D.new()
	body.mesh = _missile_mesh
	body.material_override = body_mat
	body.rotation_degrees.x = 90.0
	missile.add_child(body)
	get_tree().current_scene.add_child(missile)

	var spawn_pos := _left_gun.global_position if _next_left else _right_gun.global_position
	_next_left = not _next_left
	missile.global_position = spawn_pos

	var cam := _ship.get_node_or_null("Camera3D") as Camera3D
	var aim_point := spawn_pos + (-_ship.global_transform.basis.z * 320.0)
	if is_instance_valid(cam):
		aim_point = cam.global_position + (-cam.global_transform.basis.z * 320.0)

	var forward := (aim_point - spawn_pos).normalized()
	if is_instance_valid(target):
		var wing_out := _ship.global_transform.basis.x * (-0.28 if not _next_left else 0.28)
		var lift_up := _ship.global_transform.basis.y * 0.12
		forward = (forward + wing_out + lift_up).normalized()

	missile.look_at(spawn_pos + forward, Vector3.UP)

	var launch_speed := float(_ship.get("homing_launch_speed" if is_homing else "missile_launch_speed"))
	var max_speed := float(_ship.get("homing_speed" if is_homing else "missile_speed"))
	var acceleration := float(_ship.get("homing_acceleration" if is_homing else "missile_acceleration"))
	var acceleration_delay := float(_ship.get("homing_guidance_delay" if is_homing else "missile_acceleration_delay"))
	var missile_turn_rate := float(_ship.get("homing_turn_rate")) if is_homing else 0.0
	var damage := int(_ship.get("homing_damage" if is_homing else "missile_damage"))
	var lifetime := float(_ship.get("homing_lifetime" if is_homing else "missile_lifetime"))
	var init_vel: Vector3 = (_ship.velocity * 0.25) + (forward * launch_speed)
	_missiles.append({
		"node": missile,
		"vel": init_vel,
		"target": target,
		"age": 0.0,
		"life": lifetime,
		"puff": 0.0,
		"trail_color": warhead_col,
		"max_speed": max_speed,
		"acceleration": acceleration,
		"acceleration_delay": acceleration_delay,
		"turn_rate": missile_turn_rate,
		"damage": damage,
	})


func reload_missiles(homing: bool) -> void:
	if homing:
		if not ("homing_missiles" in GameData.unlocked_weapons):
			GameData.unlocked_weapons.append("homing_missiles")
		has_homing_mag = true
		homing_missiles = max_missiles
		GameData.homing_missiles = homing_missiles
	else:
		if not ("missiles" in GameData.unlocked_weapons):
			GameData.unlocked_weapons.append("missiles")
		has_regular_mag = true
		regular_missiles = max_missiles
		GameData.regular_missiles = regular_missiles
	_sync_hud(true)
	SFX.play("lock_on", 3.5 if homing else 2.0, 0.0)


func fill_all_magazines() -> void:
	if not ("missiles" in GameData.unlocked_weapons):
		GameData.unlocked_weapons.append("missiles")
	if not ("homing_missiles" in GameData.unlocked_weapons):
		GameData.unlocked_weapons.append("homing_missiles")
	has_regular_mag = true
	has_homing_mag = true
	regular_missiles = max_missiles
	homing_missiles = max_missiles
	GameData.regular_missiles = regular_missiles
	GameData.homing_missiles = homing_missiles
	_sync_hud(true)


func _sync_hud(just_collected: bool) -> void:
	if is_instance_valid(_hud) and _hud.has_method("update_missile_magazines"):
		_hud.update_missile_magazines(
			regular_missiles, max_missiles, has_regular_mag,
			homing_missiles, max_missiles, has_homing_mag,
			just_collected
		)

func _update_missiles(delta: float) -> void:
	var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
	for i in range(_missiles.size() - 1, -1, -1):
		var m: Dictionary = _missiles.get(i)
		if not is_instance_valid(m.get("node")):
			_missiles.remove_at(i)
			continue

		var node: Node3D = m.get("node")
		var old_pos := node.global_position
		var vel: Vector3 = m.get("vel")
		m["age"] += delta
		m["life"] -= delta
		m["puff"] += delta

		if m["age"] > float(m.get("acceleration_delay", 0.16)):
			var spd := move_toward(vel.length(), float(m.get("max_speed", 82.0)), float(m.get("acceleration", 95.0)) * delta)
			var dir := vel.normalized()
			var tgt = m.get("target")
			if is_instance_valid(tgt) and (tgt as Node).is_in_group("target"):
				var to_t := (tgt as Node3D).global_position - old_pos
				var dist := to_t.length()
				if dist > 0.01:
					var rate := float(m.get("turn_rate", 0.0)) * (2.5 if dist < 18.0 else 1.0)
					dir = dir.slerp(to_t / dist, clampf(rate * delta, 0.0, 1.0)).normalized()
			vel = dir * spd
			m["vel"] = vel

		var new_pos := old_pos + vel * delta
		node.global_position = new_pos
		if vel.length_squared() > 0.01:
			node.look_at(new_pos + vel.normalized(), Vector3.UP)

		if m["puff"] >= 0.032:
			m["puff"] = 0.0
			var tail_pos := old_pos - (vel.normalized() * 0.95)
			var trail_col: Color = m.get("trail_color", Color(0.2, 0.72, 1.0, 1.0))
			_spawn_puff(tail_pos, vel, trail_col)

		# 1. Check enemy / target hits
		var hit := _check_hit(old_pos, new_pos)
		if hit != null:
			if hit.has_method("register_hit"):
				hit.register_hit(old_pos, int(m.get("damage", 16)))
			elif spawner and spawner.has_method("destroy_target"):
				spawner.destroy_target(hit)
			node.queue_free()
			_missiles.remove_at(i)
			continue

		# 2. Check active GridPillars (1-hit instant shatter)
		var hit_pillar: Node = null
		var pillar_hit_pos: Vector3 = new_pos
		for p in get_tree().get_nodes_in_group("pillar"):
			if is_instance_valid(p) and p.has_method("check_segment_hit"):
				var res = p.check_segment_hit(old_pos, new_pos)
				if res != null:
					hit_pillar = p
					pillar_hit_pos = res
					break

		# 0. Check active Bonus bubbles (shooting pops & collects them)
		var collected_bonus := false
		for b in get_tree().get_nodes_in_group("bonus"):
			if is_instance_valid(b) and b is Node3D:
				var b_pos := (b as Node3D).global_position
				var r: float = b.get("hit_radius") if b.get("hit_radius") != null else 15.0
				if Geometry3D.get_closest_point_to_segment(b_pos, old_pos, new_pos).distance_to(b_pos) <= r:
					if b.has_method("collect"):
						b.collect()
					collected_bonus = true
					break
		if collected_bonus:
			node.queue_free()
			_missiles.remove_at(i)
			continue


		if hit_pillar != null:
			hit_pillar.take_missile_hit(pillar_hit_pos)
			node.queue_free()
			_missiles.remove_at(i)
			continue

		if m["life"] <= 0.0:
			node.queue_free()
			_missiles.remove_at(i)

func _spawn_puff(pos: Vector3, vel_vec: Vector3, col: Color = Color(0.2, 0.72, 1.0, 1.0)) -> void:
	if _ring_mesh == null:
		_ring_mesh = TorusMesh.new()
		_ring_mesh.inner_radius = 0.36
		_ring_mesh.outer_radius = 0.48
		_ring_mesh.rings = 16
		_ring_mesh.ring_segments = 4

	var holder := Node3D.new()
	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh
	ring.rotation_degrees.x = 90.0

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.9)
	ring.material_override = mat

	holder.add_child(ring)
	get_tree().current_scene.add_child(holder)
	holder.global_position = pos
	if vel_vec.length_squared() > 0.01:
		var dir := vel_vec.normalized()
		var up_ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		holder.look_at(pos + dir, up_ref)

	var base_scale := randf_range(0.45, 1.35)
	holder.scale = Vector3.ONE * base_scale

	var tw := holder.create_tween().set_parallel(true)
	tw.tween_property(holder, "scale", Vector3.ONE * (base_scale * 2.1), 0.36)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.36)
	tw.chain().tween_callback(holder.queue_free)

func _check_hit(a: Vector3, b: Vector3) -> Area3D:
	for t in get_tree().get_nodes_in_group("target"):
		if not is_instance_valid(t) or not (t is Area3D):
			continue
		var area := t as Area3D
		var r := 10.5 if area.is_in_group("enemy_drone") else 4.8
		if area.has_method("get_hit_radius"):
			r = float(area.call("get_hit_radius"))
		if Geometry3D.get_closest_point_to_segment(area.global_position, a, b).distance_to(area.global_position) <= r:
			return area
	return null
