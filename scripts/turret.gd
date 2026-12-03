class_name AutoTurret
extends Node3D

@export var max_ammo: int = 100
@export var laser_speed: float = 240.0
@export var rate_of_fire: float = 2.5 # shots per second
@export var rotation_speed: float = 3.5 # rad/s
@export var laser_damage: int = 1
@export var max_range: float = 220.0
@export var min_pitch_deg: float = -12.0 # slight downward depression without hitting ship hull
@export var max_pitch_deg: float = 82.0  # nearly straight up dome coverage

var ammo: int = 0
var _fire_cooldown: float = 0.0
var _yaw_node: Node3D
var _pitch_node: Node3D
var _muzzles: Array[Marker3D] = []
var _bolts: Array[Dictionary] = []
var _current_yaw: float = 0.0
var _current_pitch: float = 0.0

@onready var _ship: CharacterBody3D = get_parent().get_parent() as CharacterBody3D
@onready var _hud := get_tree().current_scene.get_node_or_null("GameHUD")


func _ready() -> void:
	_resolve_turret_rig()
	ammo = clampi(GameData.turret_ammo, 0, max_ammo)
	visible = ammo > 0
	_sync_hud(false)


func _resolve_turret_rig() -> void:
	# Look for optional Yaw/Pitch child nodes in turret.glb; fallback to self if single-mesh
	_yaw_node = find_child("*Yaw*", true, false) as Node3D
	if _yaw_node == null:
		_yaw_node = find_child("*Base*", true, false) as Node3D
	if _yaw_node == null:
		_yaw_node = self

	_pitch_node = find_child("*Pitch*", true, false) as Node3D
	if _pitch_node == null:
		_pitch_node = find_child("*Head*", true, false) as Node3D
	if _pitch_node == null:
		_pitch_node = find_child("*Barrel*", true, false) as Node3D
	if _pitch_node == null:
		_pitch_node = _yaw_node

	for child in find_children("*", "Marker3D", true, false):
		_muzzles.append(child as Marker3D)


func reload_turret() -> void:
	var was_locked := not ("turret" in GameData.unlocked_weapons)
	if was_locked:
		GameData.unlocked_weapons.append("turret")
	ammo = max_ammo
	GameData.turret_ammo = ammo
	visible = true
	if was_locked and is_instance_valid(_ship) and _ship.has_method("reveal_weapon_attachment"):
		_ship.reveal_weapon_attachment(self, Color(0.2, 1.0, 0.45), true)
	_sync_hud(true)


func _sync_hud(just_collected: bool) -> void:
	if is_instance_valid(_hud) and _hud.has_method("update_turret_ammo"):
		_hud.update_turret_ammo(ammo, max_ammo, visible, just_collected)


func _physics_process(delta: float) -> void:
	_update_bolts(delta)

	if ammo <= 0:
		if visible:
			visible = false
			_sync_hud(false)
		return

	if not visible:
		visible = true

	# Pause firing during ship fly-in intro or victory cinematic
	if is_instance_valid(_ship):
		if _ship.get("_intro_timer") > 0.0 or _ship.get("_victory_cinematic") == true or _ship.get("_is_dead") == true:
			return

	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	var target := _find_nearest_enemy()
	if not is_instance_valid(target):
		# Gently return turret forward when idle
		_current_yaw = lerp_angle(_current_yaw, 0.0, 3.0 * delta)
		_current_pitch = lerpf(_current_pitch, 0.0, 3.0 * delta)
		_apply_rig_angles()
		return

	# Lead target slightly based on its velocity & bolt travel time
	var origin := _get_muzzle_origin()
	var target_pos := target.global_position
	var dist := origin.distance_to(target_pos)
	var target_vel_var = target.get("_vel")
	if target_vel_var is Vector3:
		target_pos += (target_vel_var as Vector3) * (dist / maxf(laser_speed, 1.0))

	# Convert aim direction into turret parent's local space (player_ship)
	var parent_node := get_parent() as Node3D
	var local_target := parent_node.to_local(target_pos) - position
	if local_target.length_squared() < 0.001:
		return

	# -Z is forward in Godot
	var desired_yaw := atan2(-local_target.x, -local_target.z)
	var horiz_dist := sqrt(local_target.x * local_target.x + local_target.z * local_target.z)
	var desired_pitch := clampf(
		atan2(local_target.y, maxf(horiz_dist, 0.001)),
		deg_to_rad(min_pitch_deg),
		deg_to_rad(max_pitch_deg)
	)

	_current_yaw = _move_angle_toward(_current_yaw, desired_yaw, rotation_speed * delta)
	_current_pitch = move_toward(_current_pitch, desired_pitch, rotation_speed * delta)
	_apply_rig_angles()

	# Fire when aligned within ~12 degrees
	var yaw_err := absf(angle_difference(_current_yaw, desired_yaw))
	var pitch_err := absf(_current_pitch - desired_pitch)
	if yaw_err < deg_to_rad(12.0) and pitch_err < deg_to_rad(12.0) and _fire_cooldown <= 0.0:
		_fire_shot()


func _apply_rig_angles() -> void:
	if _yaw_node == _pitch_node:
		_yaw_node.rotation = Vector3(_current_pitch, _current_yaw, 0.0)
	else:
		_yaw_node.rotation.y = _current_yaw
		_pitch_node.rotation.x = _current_pitch


func _move_angle_toward(from_ang: float, to_ang: float, max_step: float) -> float:
	var diff := angle_difference(from_ang, to_ang)
	if absf(diff) <= max_step:
		return to_ang
	return from_ang + signf(diff) * max_step


func _find_nearest_enemy() -> Area3D:
	var best: Area3D = null
	var best_dist := max_range
	var my_pos := global_position
	for node in get_tree().get_nodes_in_group("enemy_drone"):
		if not is_instance_valid(node) or not (node is Area3D):
			continue
		var d := my_pos.distance_to((node as Area3D).global_position)
		if d < best_dist:
			best_dist = d
			best = node as Area3D
	return best


func _get_muzzle_origin() -> Vector3:
	if not _muzzles.is_empty() and is_instance_valid(_muzzles[0]):
		return _muzzles[0].global_position
	return _pitch_node.global_position + Vector3.UP * 0.25


func _fire_shot() -> void:
	ammo = maxi(0, ammo - 1)
	GameData.turret_ammo = ammo
	_fire_cooldown = 1.0 / maxf(rate_of_fire, 0.1)
	_sync_hud(false)

	var aim_basis := _pitch_node.global_transform.basis
	var shoot_dir := -aim_basis.z.normalized()

	if _muzzles.is_empty():
		_spawn_turret_bolt(_get_muzzle_origin(), shoot_dir)
	else:
		for m in _muzzles:
			if is_instance_valid(m):
				_spawn_turret_bolt(m.global_position, shoot_dir)

	SFX.play("laser", -11.0, 0.22)

	if ammo <= 0:
		visible = false
		_sync_hud(false)


func _spawn_turret_bolt(spawn_pos: Vector3, shoot_dir: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.11, 0.11, 18.0)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.35, 3.0, 1.4, 1.0) # Crisp emerald-cyan automated bolt
	box.material = mat
	mi.mesh = box

	get_tree().current_scene.add_child(mi)
	mi.global_position = spawn_pos + shoot_dir * 9.0
	var up_ref := Vector3.UP if absf(shoot_dir.y) < 0.95 else Vector3.RIGHT
	mi.look_at(mi.global_position + shoot_dir, up_ref)

	var ship_vel: Vector3 = _ship.velocity if is_instance_valid(_ship) else Vector3.ZERO
	_bolts.append({
		"node": mi,
		"vel": shoot_dir * laser_speed + ship_vel * 0.25,
		"life": 1.6,
	})


func _update_bolts(delta: float) -> void:
	for i in range(_bolts.size() - 1, -1, -1):
		var b: Dictionary = _bolts[i]
		var node: Node3D = b.get("node")
		if not is_instance_valid(node):
			_bolts.remove_at(i)
			continue
		var old_pos := node.global_position
		var vel: Vector3 = b["vel"]
		var new_pos := old_pos + vel * delta
		node.global_position = new_pos
		b["life"] -= delta

		var hit_enemy: Area3D = null
		for t in get_tree().get_nodes_in_group("enemy_drone"):
			if not is_instance_valid(t) or not (t is Area3D):
				continue
			var area := t as Area3D
			var r := 3.6
			if area.has_method("get_hit_radius"):
				r = float(area.call("get_hit_radius"))
			if area.has_method("get_hitbox_scale"):
				r *= float(area.call("get_hitbox_scale"))
			if Geometry3D.get_closest_point_to_segment(area.global_position, old_pos, new_pos).distance_to(area.global_position) <= r:
				hit_enemy = area
				break

		if hit_enemy != null:
			if hit_enemy.has_method("register_hit"):
				hit_enemy.register_hit(old_pos, laser_damage)
			node.queue_free()
			_bolts.remove_at(i)
			continue

		if b["life"] <= 0.0:
			node.queue_free()
			_bolts.remove_at(i)
