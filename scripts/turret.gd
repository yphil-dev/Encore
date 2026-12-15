class_name AutoTurret
extends Node3D

@export var max_ammo: int = 100
@export var laser_speed: float = 240.0
@export var rate_of_fire: float = 2.5 # shots per second
@export var rotation_speed: float = 3.5 # rad/s
@export var laser_damage: int = 1
@export var max_range: float = 220.0
@export var min_pitch_deg: float = 0.0   # prevents clipping into the ship's rear hull/thruster
@export var max_pitch_deg: float = 25.0  # 25° vertical rear defense cone
@export var rear_arc_deg: float = 160.0  # 160° horizontal rear cone (±80° around rear +Z)
@export var recoil_distance: float = 0.28

@export_group("Shell Jaw Animation")
@export var jaw_closed_value: float = 0.01852
@export var jaw_open_value: float = 1.0
@export var jaw_close_speed: float = 9.0

var ammo: int = 0
var _fire_cooldown: float = 0.0
var _yaw_node: Node3D
var _pitch_node: Node3D
var _jaw_mesh: MeshInstance3D
var _jaw_blend_prop: StringName = &"blend_shapes/Open"
var _jaw_current: float = 0.01852
var _muzzles: Array[Marker3D] = []

var _bolts: Array[Dictionary] = []
var _current_yaw: float = PI
var _current_pitch: float = 0.0
var _recoil_offset: float = 0.0
var _base_pitch_pos: Vector3 = Vector3.ZERO
var _is_calibrating: bool = false
var _is_parking: bool = false

@onready var _ship: CharacterBody3D = get_parent().get_parent() as CharacterBody3D
@onready var _hud := get_tree().current_scene.get_node_or_null("GameHUD")


func _ready() -> void:
	_resolve_turret_rig()
	ammo = clampi(GameData.turret_ammo, 0, max_ammo)
	visible = ammo > 0
	_current_yaw = 0.0 if ammo > 0 else PI
	_current_pitch = 0.0
	_jaw_current = jaw_closed_value
	_apply_rig_angles()
	_apply_jaw_blend()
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

	_base_pitch_pos = _pitch_node.position
	_jaw_mesh = find_child("StJack_UP", true, false) as MeshInstance3D

	for child in find_children("*", "Marker3D", true, false):
		_muzzles.append(child as Marker3D)


func _apply_jaw_blend() -> void:
	if is_instance_valid(_jaw_mesh):
		_jaw_mesh.set(_jaw_blend_prop, _jaw_current)


func reload_turret() -> void:
	var was_locked := not ("turret" in GameData.unlocked_weapons)
	if was_locked:
		GameData.unlocked_weapons.append("turret")
	ammo = max_ammo
	GameData.turret_ammo = ammo
	_is_parking = false
	visible = true
	if was_locked and is_instance_valid(_ship) and _ship.has_method("reveal_weapon_attachment"):
		_ship.reveal_weapon_attachment(self, Color(0.2, 1.0, 0.45), true)
	_sync_hud(true)
	_run_calibration_spin()


func _run_calibration_spin() -> void:
	_is_calibrating = true
	var start_yaw := _current_yaw
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		_current_yaw = lerpf(start_yaw, start_yaw + TAU, t)
		_current_pitch = sin(t * PI) * deg_to_rad(max_pitch_deg * 0.85)
		_jaw_current = lerpf(jaw_closed_value, jaw_open_value * 0.75, sin(t * PI))
		_apply_rig_angles()
		_apply_jaw_blend()
	, 0.0, 1.0, 0.65).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_method(func(t: float) -> void:
		_current_yaw = lerp_angle(start_yaw, 0.0, t)
		_current_pitch = lerpf(_current_pitch, 0.0, t)
		_jaw_current = lerpf(_jaw_current, jaw_closed_value, t)
		_apply_rig_angles()
		_apply_jaw_blend()
	, 0.0, 1.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func() -> void:
		_current_yaw = 0.0
		_current_pitch = 0.0
		_jaw_current = jaw_closed_value
		_apply_rig_angles()
		_apply_jaw_blend()
		_is_calibrating = false
	)


func _park_to_front_and_hide() -> void:
	if _is_parking:
		return
	_is_parking = true
	_is_calibrating = false
	var start_yaw := _current_yaw
	var start_pitch := _current_pitch
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		_current_yaw = lerp_angle(start_yaw, PI, t)
		_current_pitch = lerpf(start_pitch, 0.0, t)
		_apply_rig_angles()
	, 0.0, 1.0, 0.48).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func() -> void:
		_current_yaw = PI
		_current_pitch = 0.0
		_apply_rig_angles()
		_is_parking = false
		if ammo <= 0:
			visible = false
			_sync_hud(false)
	)


func _sync_hud(just_collected: bool) -> void:
	if is_instance_valid(_hud) and _hud.has_method("update_turret_ammo"):
		_hud.update_turret_ammo(ammo, max_ammo, visible, just_collected)


func _physics_process(delta: float) -> void:
	_update_bolts(delta)

	# Recover barrel recoil smoothly every frame
	if _recoil_offset > 0.0001:
		_recoil_offset = lerpf(_recoil_offset, 0.0, clampf(16.0 * delta, 0.0, 1.0))
		_apply_rig_angles()

	# Smoothly close the shell jaw back to rest pose (0.01852) after firing
	if not _is_calibrating and absf(_jaw_current - jaw_closed_value) > 0.0005:
		_jaw_current = lerpf(_jaw_current, jaw_closed_value, clampf(jaw_close_speed * delta, 0.0, 1.0))
		_apply_jaw_blend()

	if ammo <= 0:
		if visible and not _is_parking:
			_park_to_front_and_hide()
		return

	if not visible:
		visible = true

	if _is_calibrating or _is_parking:
		return

	# Pause firing during ship fly-in intro or victory cinematic
	if is_instance_valid(_ship):
		if _ship.get("_intro_timer") > 0.0 or _ship.get("_victory_cinematic") == true or _ship.get("_is_dead") == true:
			return

	_fire_cooldown = maxf(0.0, _fire_cooldown - delta)

	var target := _find_rear_enemy()
	if not is_instance_valid(target):
		# Gently return turret to rear center (0.0) while armed and scanning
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

	# Clamp desired yaw strictly within the 160° rear cone (±80° around rear +Z = 0.0)
	var raw_yaw := atan2(local_target.x, local_target.z)
	var half_rear_rad := deg_to_rad(rear_arc_deg * 0.5)
	var desired_yaw := clampf(angle_difference(0.0, raw_yaw), -half_rear_rad, half_rear_rad)

	var horiz_dist := sqrt(local_target.x * local_target.x + local_target.z * local_target.z)
	var desired_pitch := -clampf(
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
	# Recoil kicks the shell toward its hinge (-Z) when firing out of +Z
	_pitch_node.position = _base_pitch_pos - (_pitch_node.transform.basis.z * _recoil_offset)


func _move_angle_toward(from_ang: float, to_ang: float, max_step: float) -> float:
	var diff := angle_difference(from_ang, to_ang)
	if absf(diff) <= max_step:
		return to_ang
	return from_ang + signf(diff) * max_step


func _find_rear_enemy() -> Area3D:
	var best: Area3D = null
	var best_dist := max_range
	var my_pos := global_position
	var parent_node := get_parent() as Node3D
	var half_rear_rad := deg_to_rad(rear_arc_deg * 0.5)
	var min_p := deg_to_rad(min_pitch_deg)
	var max_p := deg_to_rad(max_pitch_deg)

	for node in get_tree().get_nodes_in_group("enemy_drone"):
		if not is_instance_valid(node) or not (node is Area3D):
			continue
		var target_pos := (node as Area3D).global_position
		var d := my_pos.distance_to(target_pos)
		if d >= best_dist or d < 1.0:
			continue
		var local_pos := parent_node.to_local(target_pos) - position
		var yaw := atan2(-local_pos.x, -local_pos.z)
		if absf(angle_difference(PI, yaw)) > half_rear_rad:
			continue
		var horiz := sqrt(local_pos.x * local_pos.x + local_pos.z * local_pos.z)
		var pitch := atan2(local_pos.y, maxf(horiz, 0.001))
		if pitch < min_p or pitch > max_p:
			continue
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

	_jaw_current = jaw_open_value
	_apply_jaw_blend()

	var aim_basis := _pitch_node.global_transform.basis
	var shoot_dir := aim_basis.z.normalized()

	if _muzzles.is_empty():
		_spawn_turret_bolt(_get_muzzle_origin(), shoot_dir)
	else:
		for m in _muzzles:
			if is_instance_valid(m):
				_spawn_turret_bolt(m.global_position, shoot_dir)

	_recoil_offset = recoil_distance
	_apply_rig_angles()

	SFX.play("laser", -11.0, 0.22)

	if ammo <= 0:
		_park_to_front_and_hide()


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
