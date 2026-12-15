extends Area3D

# Attack modes:
# orbit_shot: maintains a medium orbit and fires aimed bursts.
# eye: behavior is owned by EyeVisual in scripts/enemies/eye.gd.
# lead_volley: maintains long range and fires alternating spread bursts.
# tank_heavy: slow lateral pressure with spread bursts and an independent missile cannon.
# patrol_and_defend: distant fast patrol, brake/pivot, short approach, burst, then rolling side/rear evasion.
const ENEMY_CATALOG := [
	{ "name": "quad", "wireframe": false, "attack_mode": "orbit_shot", "scene_path": "res://scenes/enemy_quad.tscn", "color": Color("#38b000"), "is_ship": true, "scale": 1.6 },
	{ "name": "eye", "wireframe": false, "attack_mode": "eye", "scene_path": "res://scenes/enemy_eye.tscn", "color": Color("#00bbf9"), "is_ship": true, "scale": 2.2 },
	{ "name": "wing", "wireframe": false, "attack_mode": "patrol_and_defend", "scene_path": "res://scenes/enemy_wing.tscn", "color": Color("#ff2a55"), "is_ship": true, "scale": 2.4 },
	{ "name": "tank", "wireframe": false, "attack_mode": "tank_heavy", "scene_path": "res://scenes/enemy_tank.tscn", "color": Color("#ff5500"), "is_tank": true, "scale": 2.8, "has_missile_cannon": true },
]

var _projectile_speed: float = 0.0
var _volley_interval: float = 1.0
var _burst_shot_count: int = 1
var _burst_shot_interval: float = 0.2
var _burst_shots_remaining: int = 0
var _burst_shot_timer: float = 0.0
var _burst_spread: float = 0.0
var _burst_speed_multiplier: float = 1.0
var _fire_alignment_retry: float = 0.08

@export var _is_ship: bool = false
@export var _is_tank: bool = false

static var _glow_tex: ImageTexture
static var _last_deploy_voice_ms: int = 0

var _halo: MeshInstance3D
var _rotor_audio: AudioStreamPlayer3D = null

var hp: int = 1
var speed: float = 16.0
var ship_distance: float = 5.0
var horiz_level_time: float = 0.65
var steering_response: float = 3.4
var aim_evasion_strength: float = 0.0
var score_value: int = 100
var friendly_fire_vulnerable: bool = false
var radar_blip_radius: float = 4.2
var _hitbox_scale: float = 1.0
var _aim_evasion_enabled: bool = false
var _hit_retreat_duration: float = 1.05

var _vel: Vector3 = Vector3.ZERO
var _color: Color
var _spin_axis: Vector3
var _spin_speed: float
var _player: Node3D
var _retreat_timer: float = 0.0
var _hit_cooldown: float = 0.0
var _strafe_sign: float = 1.0
var _horizon_up: Vector3 = Vector3.UP

var enemy_name: String = "DRONE"
var attack_mode: String = "orbit_shot"
var debug_catalog_index: int = -1

var _model_root: Node3D

var _fire_timer: float = 1.2
var _preferred_range: float = 65.0

const HIT_COOLDOWN: float = 0.05
const OCTO_TARGET_SCAN_INTERVAL := 0.12
var _octo_target_distance := 0.0
var _octo_target_scan_timer := 0.0
var _octo_target: OctopusSwimmer

var _deployment_ramp_time: float = GameData.DEFAULT_ENEMY_DEPLOYMENT_TIME
var _deployment_timer: float = 0.0
var _deployment_direction: Vector3 = Vector3.ZERO
var _deployment_start_speed: float = 0.0

var _muzzle_mats: Array[StandardMaterial3D] = []
var _hit_flash_tween: Tween = null
var _hit_flash_active: bool = false
var _hit_flash_base_scale: Vector3 = Vector3.ONE
var _hit_flash_meshes: Array[MeshInstance3D] = []
var _hit_flash_original_materials: Array[Material] = []

var _center_muzzle: Marker3D = null
var _muzzle_points: Array[Marker3D] = []

func _ready() -> void:
	add_to_group("enemies")
	if GameData.octo_attack_signaled:
		call_deferred("on_octo_liberated", global_position)
	add_to_group("target")
	add_to_group("enemy_drone")
	_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	_horizon_up = global_transform.basis.y.normalized()
	_strafe_sign = 1.0 if randf() > 0.5 else -1.0

	_preferred_range = randf_range(36.0, 52.0)
	_build_enemy_visual()
	_fire_timer = randf_range(_volley_interval * 0.7, _volley_interval * 1.3)
	if is_instance_valid(_model_root) and _model_root.has_method("setup_combat"):
		_model_root.call("setup_combat", self, _player)
	_spin_axis = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
	if _spin_axis.length() < 0.1:
		_spin_axis = Vector3.UP
	_spin_speed = randf_range(0.8, 2.2)


func _physics_process(delta: float) -> void:
	if is_instance_valid(_halo):
		var cam := get_viewport().get_camera_3d()
		if is_instance_valid(cam):
			_halo.look_at(cam.global_position, Vector3.UP)

	_hit_cooldown = maxf(0.0, _hit_cooldown - delta)

	if not is_instance_valid(_player):
		_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	if not is_instance_valid(_player):
		return

	_update_player_horizon(delta)
	var to_player := _player.global_position - global_position
	var dist := to_player.length()
	var dir := to_player / dist if dist >= 0.01 else -global_transform.basis.z.normalized()
	var prev_vel := _vel

	if _deployment_timer > 0.0:
		_octo_target = null
		_octo_target_scan_timer = 0.0
		_deployment_timer = maxf(0.0, _deployment_timer - delta)
		var deployment_progress := 1.0 - (_deployment_timer / _deployment_ramp_time)
		var eased_progress := smoothstep(0.0, 1.0, deployment_progress)
		var exit_speed := maxf(_deployment_start_speed, speed * 0.65)
		var deployment_speed := lerpf(_deployment_start_speed, exit_speed, eased_progress)
		var deployment_velocity := _apply_player_avoidance(_deployment_direction * deployment_speed, dir, dist)
		_vel = _vel.lerp(deployment_velocity, clampf(delta * 1.25, 0.0, 1.0))
		global_position += _vel * delta
		_enforce_player_clearance()
		_apply_orientation(delta, to_player, prev_vel)
		_clamp_to_arena()
		return

	_update_octopus_target(delta)

	# Any enemy whose ModelRoot owns combat handles its own AI, firing, and hit reactions
	if is_instance_valid(_model_root) and _model_root.has_method("update_combat"):
		_model_root.call("update_combat", delta)
		return

	_update_attack_burst(delta)

	if _retreat_timer > 0.0:
		_retreat_timer -= delta
		var away := (-dir + Vector3(0.0, 0.25, 0.0)).normalized()
		_vel = _vel.lerp(away * (speed * 0.85), 4.5 * delta)
		_move_enemy(delta)
		_enforce_player_clearance()
		_apply_orientation(delta, to_player, prev_vel)
		_clamp_to_arena()
		return

	if is_instance_valid(_model_root) and _model_root.has_method("update_combat"):
		_model_root.call("update_combat", delta)
		return

	var desired := dir * speed
	var side := dir.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var sniper_range_err := dist - (_preferred_range * 1.25)
	var radial := clampf(sniper_range_err / 30.0, -0.8, 1.0)
	desired = (dir * radial + side * (_strafe_sign * 0.45)).normalized() * speed
	_fire_timer -= delta
	if _fire_timer <= 0.0 and (dist < 260.0 or get_octopus_target() != null):
		_execute_attack_volley(dist)
	desired += _get_squad_steering()
	desired = _apply_player_avoidance(desired, dir, dist)
	_vel = _vel.lerp(desired, clampf(steering_response * delta, 0.0, 1.0))
	_move_enemy(delta)
	_enforce_player_clearance()
	_apply_orientation(delta, to_player, prev_vel)
	_clamp_to_arena()


func _get_universal_avoidance() -> Vector3:
	var steer := Vector3.ZERO
	var buffer := _get_enemy_body_radius() * 2.5 + 10.0
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self or not (other is Node3D) or other.is_queued_for_deletion():
			continue
		var diff := global_position - (other as Node3D).global_position
		var d := diff.length()
		if d > 0.01 and d < buffer:
			steer += (diff / d) * ((buffer - d) / buffer) * 26.0
	return steer


func _get_enemy_body_radius() -> float:
	var cs := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if is_instance_valid(cs) and cs.shape != null:
		if cs.shape is SphereShape3D:
			return (cs.shape as SphereShape3D).radius * maxf(scale.x, maxf(scale.y, scale.z))
		elif cs.shape is BoxShape3D:
			var ext := (cs.shape as BoxShape3D).size * 0.5
			return maxf(ext.x, maxf(ext.y, ext.z)) * maxf(scale.x, maxf(scale.y, scale.z))
		elif cs.shape is CapsuleShape3D:
			var cap := cs.shape as CapsuleShape3D
			return maxf(cap.radius, cap.height * 0.5) * maxf(scale.x, maxf(scale.y, scale.z))
	return 3.5 * scale.x


func _enforce_enemy_separation() -> void:
	var my_radius := _get_enemy_body_radius()
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self or not (other is Node3D) or other.is_queued_for_deletion():
			continue
		var other_node := other as Node3D
		var dep_val = other_node.get("_deployment_timer")
		if dep_val != null and float(dep_val) > 0.0:
			continue
		var other_radius := float(other_node.call("_get_enemy_body_radius")) if other_node.has_method("_get_enemy_body_radius") else (3.5 * other_node.scale.x)
		var min_dist := my_radius + other_radius + 1.5
		var diff := global_position - other_node.global_position
		var dist := diff.length()
		if dist < min_dist:
			var push_dir := (diff / dist) if dist > 0.01 else Vector3(randf_range(-1.0, 1.0), randf_range(-0.5, 0.5), randf_range(-1.0, 1.0)).normalized()
			var overlap := min_dist - dist
			# Tanks are heavy; lighter ships yield more of the push
			var my_weight := 0.15 if _is_tank else 0.5
			if bool(other_node.get("_is_tank")) and not _is_tank:
				my_weight = 0.85
			global_position += push_dir * (overlap * my_weight)
			var closing_speed := _vel.dot(push_dir)
			if closing_speed < 0.0:
				_vel -= push_dir * closing_speed


func _move_enemy(delta: float) -> void:
	var motion := _vel * delta
	var collision_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if not is_instance_valid(collision_shape) or collision_shape.shape == null:
		global_position += motion
		_enforce_enemy_separation()
		return

	var space_state := get_world_3d().direct_space_state
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = collision_shape.shape
	query.transform = collision_shape.global_transform
	query.motion = motion
	query.margin = 0.08
	query.collision_mask = collision_mask
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = [get_rid()]

	if motion.length_squared() > 0.000001:
		var fractions := space_state.cast_motion(query)
		if fractions.is_empty() or fractions[0] >= 0.999:
			global_position += motion
		else:
			var safe_fraction := maxf(0.0, fractions[0] - (0.05 / maxf(motion.length(), 0.05)))
			var start_position := global_position
			global_position += motion * safe_fraction

			var ray_query := PhysicsRayQueryParameters3D.create(start_position, start_position + motion, collision_mask, [get_rid()])
			ray_query.collide_with_areas = false
			var hit := space_state.intersect_ray(ray_query)
			var hit_normal: Vector3 = hit.get("normal", Vector3.ZERO)
			var collider = hit.get("collider")
			if collider is GridPillar and _deployment_timer <= 0.0:
				if _vel.length() > 18.0:
					_die()
					return
				var hit_pos: Vector3 = hit.get("position", global_position)
				register_hit(hit_pos, 1)
				if is_queued_for_deletion():
					return
			if hit_normal.length_squared() > 0.01:
				_vel = _vel.slide(hit_normal) * 0.55
			else:
				_vel = Vector3.ZERO

	# Depenetrate if overlapping any pillar/static body after deployment
	query.transform = collision_shape.global_transform
	query.motion = Vector3.ZERO
	var rest_info := space_state.get_rest_info(query)
	if not rest_info.is_empty():
		var normal: Vector3 = rest_info.get("normal", Vector3.ZERO)
		var linear_depth: float = float(rest_info.get("linear_depth", 0.0))
		if normal.length_squared() > 0.01:
			global_position += normal.normalized() * (linear_depth + 0.15)
			var into_wall := _vel.dot(normal)
			if into_wall < 0.0:
				_vel -= normal * into_wall

	_enforce_enemy_separation()


func _update_player_horizon(delta: float) -> void:
	var player_up := _player.global_transform.basis.y.normalized()
	var alignment := clampf(_horizon_up.dot(player_up), -1.0, 1.0)
	var angle := acos(alignment)
	if angle <= 0.0001:
		_horizon_up = player_up
		return
	var rotation_axis := _horizon_up.cross(player_up)
	if rotation_axis.length_squared() < 0.0001:
		rotation_axis = _player.global_transform.basis.x.normalized()
	else:
		rotation_axis = rotation_axis.normalized()
	var alignment_rate := (PI * 0.5) / maxf(horiz_level_time, 0.01)
	_horizon_up = _horizon_up.rotated(rotation_axis, minf(angle, alignment_rate * delta)).normalized()


func _apply_player_avoidance(desired: Vector3, dir_to_player: Vector3, dist: float) -> Vector3:
	var avoidance_span := GameData.ENEMY_PLAYER_AVOIDANCE_DISTANCE - GameData.ENEMY_PLAYER_MIN_DISTANCE
	var avoidance_distance := ship_distance + maxf(avoidance_span, 0.01)
	if dist >= avoidance_distance:
		return desired
	var distance_span := avoidance_distance - ship_distance
	var proximity := 1.0 - clampf((dist - ship_distance) / distance_span, 0.0, 1.0)
	var avoidance_weight := smoothstep(0.0, 1.0, proximity)
	var away := -dir_to_player.normalized()
	if away.length_squared() < 0.01:
		away = global_transform.basis.z.normalized()
	var escape_speed := maxf(speed * 1.2, desired.length())
	return desired.lerp(away * escape_speed, avoidance_weight)


func _enforce_player_clearance() -> void:
	if _is_tank or not is_instance_valid(_player):
		return
	var shield_val = _player.get("_shield_timer")
	if shield_val != null and float(shield_val) > 0.0:
		return
	var from_player := global_position - _player.global_position
	var dist := from_player.length()
	if dist >= ship_distance:
		return
	var away := from_player.normalized()
	if away.length_squared() < 0.01:
		away = global_transform.basis.z.normalized()
	global_position = _player.global_position + away * ship_distance
	var outward_speed := _vel.dot(away)
	if outward_speed < 0.0:
		_vel -= away * outward_speed


func _get_horizon_up_for(forward: Vector3) -> Vector3:
	var normalized_forward := forward.normalized()
	var projected_up := _horizon_up - normalized_forward * _horizon_up.dot(normalized_forward)
	if projected_up.length_squared() < 0.0001:
		projected_up = Vector3.UP - normalized_forward * Vector3.UP.dot(normalized_forward)
	if projected_up.length_squared() < 0.0001:
		projected_up = Vector3.RIGHT - normalized_forward * Vector3.RIGHT.dot(normalized_forward)
	return projected_up.normalized()


func _apply_orientation(delta: float, to_player: Vector3, prev_vel: Vector3) -> void:
	var octo := get_octopus_target()
	var aim := octo.global_position - global_position if octo != null else to_player
	if _is_tank:
		var flat_aim := Vector3(aim.x, 0.0, aim.z)
		if flat_aim.length_squared() > 0.01:
			var forward := flat_aim.normalized()
			var target_basis := Transform3D().looking_at(forward, _get_horizon_up_for(forward)).basis
			var target_pitch := clampf(-_vel.y * 0.005, -0.06, 0.06)
			var lateral_speed := _vel.dot(global_transform.basis.x)
			var target_roll := clampf(-lateral_speed * 0.006, -0.07, 0.07)
			target_basis *= Basis(Vector3.RIGHT, target_pitch)
			target_basis *= Basis(Vector3.FORWARD, target_roll)
			var saved_scale := scale
			global_transform.basis = global_transform.basis.orthonormalized().slerp(target_basis, clampf(2.4 * delta, 0.0, 1.0))
			scale = saved_scale
	elif _is_ship:
		# Aim -Z nose at the shot target when hovering or close to firing; otherwise bank along velocity.
		var is_hovering := is_instance_valid(_model_root) and ("_hover_timer" in _model_root) and float(_model_root.get("_hover_timer")) > 0.0
		var aiming_shot := is_hovering or (_fire_timer <= 0.45)
		var look_vec := aim.normalized() if aiming_shot else _vel.normalized()
		if look_vec.length() > 0.2:
			var target_basis := Transform3D().looking_at(look_vec, _get_horizon_up_for(look_vec)).basis
			var bank_amount := _vel.cross(prev_vel).dot(_horizon_up)
			var bank_angle := 0.0 if aiming_shot else clampf(bank_amount * 0.08, -0.45, 0.45)
			var bank_basis := Basis(Vector3.FORWARD, bank_angle)
			var saved_scale := scale
			var turn_speed := 9.5 if aiming_shot else 6.5
			global_transform.basis = global_transform.basis.orthonormalized().slerp(target_basis * bank_basis, clampf(turn_speed * delta, 0.0, 1.0))
			scale = saved_scale


static func is_available_for_current_level(entry: Dictionary) -> bool:
	var profile := GameData.get_enemy_profile(str(entry.get("name", "")))
	return int(profile.get("squad_size", 0)) > 0


static func get_squad_count(entry: Dictionary) -> int:
	var profile := GameData.get_enemy_profile(str(entry.get("name", "")))
	return maxi(1, int(profile.get("squad_size", 1)))


func get_octopus_target() -> OctopusSwimmer:
	if is_instance_valid(_octo_target) and _octo_target.can_take_enemy_fire() and global_position.distance_squared_to(_octo_target.global_position) <= _octo_target_distance * _octo_target_distance:
		return _octo_target
	return null


func _update_octopus_target(delta: float) -> void:
	_octo_target_scan_timer -= delta
	if _octo_target_scan_timer > 0.0:
		return
	_octo_target_scan_timer = OCTO_TARGET_SCAN_INTERVAL
	_octo_target = null
	if _octo_target_distance <= 0.0:
		return

	var closest_sq := _octo_target_distance * _octo_target_distance
	for member in get_tree().get_nodes_in_group(OctopusSwimmer.FLOCK_GROUP):
		var octo := member as OctopusSwimmer
		if octo == null or not octo.can_take_enemy_fire():
			continue
		var distance_sq := global_position.distance_squared_to(octo.global_position)
		if distance_sq <= closest_sq and _is_octopus_in_sight(octo):
			closest_sq = distance_sq
			_octo_target = octo


func _is_octopus_in_sight(octo: OctopusSwimmer) -> bool:
	var from := global_position
	var to := octo.global_position
	var ray := PhysicsRayQueryParameters3D.create(from, to, 0xFFFFFFFF, [get_rid()])
	if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		return false
	for pillar in get_tree().get_nodes_in_group("pillar"):
		if is_instance_valid(pillar) and pillar.has_method("check_segment_hit") and pillar.call("check_segment_hit", from, to) != null:
			return false
	return true


func _can_fire_attack_burst() -> bool:
	if not _is_tank or get_octopus_target() != null:
		return true
	return is_instance_valid(_model_root) and _model_root.has_method("is_engaged") and bool(_model_root.call("is_engaged"))


func _execute_attack_volley(_dist: float) -> void:
	if not _can_fire_attack_burst():
		return
	if _burst_shots_remaining > 0:
		return
	_burst_shots_remaining = _burst_shot_count
	_burst_shot_timer = 0.0
	_fire_timer = _volley_interval
	_fire_next_burst_shot()


func _update_attack_burst(delta: float) -> void:
	if not _can_fire_attack_burst():
		_burst_shots_remaining = 0
		return
	if _burst_shots_remaining <= 0:
		return
	_burst_shot_timer -= delta
	if _burst_shot_timer <= 0.0:
		_fire_next_burst_shot()


func _fire_next_burst_shot() -> void:
	if not _can_fire_attack_burst():
		_burst_shots_remaining = 0
		return
	var shot_index := _burst_shot_count - _burst_shots_remaining
	var center_offset := float(_burst_shot_count - 1) * 0.5
	var yaw_spread := (float(shot_index) - center_offset) * _burst_spread
	var shot_speed := _projectile_speed * _burst_speed_multiplier
	if not _fire_enemy_bolt(shot_speed, yaw_spread):
		_burst_shots_remaining = 0
		return
	_burst_shots_remaining -= 1
	if _burst_shots_remaining > 0:
		_burst_shot_timer = _burst_shot_interval


func _fire_enemy_bolt(bolt_speed: float, yaw_spread_rad: float = 0.0) -> bool:
	if not is_instance_valid(_player):
		return false

	var octo := get_octopus_target()
	if octo != null and not _is_octopus_in_sight(octo):
		_octo_target = null
		_octo_target_scan_timer = 0.0
		_fire_timer = _fire_alignment_retry
		return false
	var target_pos := octo.global_position if octo != null else _player.global_position
	var nose_fwd := -global_transform.basis.z.normalized()
	var target_direction := (target_pos - global_position).normalized()
	var alignment_direction := target_direction
	if _is_tank:
		alignment_direction = Vector3(target_direction.x, 0.0, target_direction.z).normalized()
	if nose_fwd.dot(alignment_direction) < 0.88:
		_fire_timer = _fire_alignment_retry
		return false

	var valid_muzzles: Array[Marker3D] = []
	for mp in _muzzle_points:
		if is_instance_valid(mp):
			valid_muzzles.append(mp)
	if valid_muzzles.is_empty() and attack_mode == "eye" and is_instance_valid(_center_muzzle):
		valid_muzzles.append(_center_muzzle)

	if valid_muzzles.size() > 0:
		for mp in valid_muzzles:
			var muzzle_dir := (target_pos - mp.global_position).normalized() if _is_tank or octo != null else -mp.global_transform.basis.z.normalized()
			if absf(yaw_spread_rad) > 0.001:
				muzzle_dir = muzzle_dir.rotated(Vector3.UP, yaw_spread_rad).normalized()
			var bolt := EnemyBolt.new()
			bolt.add_to_group("enemy_projectile")
			get_tree().current_scene.add_child(bolt)
			bolt.setup(mp.global_position, muzzle_dir * bolt_speed, _color, self, _player)
	else:
		var shoot_dir := target_direction if _is_tank or octo != null else nose_fwd
		if absf(yaw_spread_rad) > 0.001:
			shoot_dir = shoot_dir.rotated(Vector3.UP, yaw_spread_rad).normalized()
		var spawn_offset := minf(8.0, global_position.distance_to(target_pos) * 0.5) if octo != null else 8.0
		var bolt := EnemyBolt.new()
		bolt.add_to_group("enemy_projectile")
		get_tree().current_scene.add_child(bolt)
		bolt.setup(global_position + shoot_dir * spawn_offset, shoot_dir * bolt_speed, _color, self, _player)

	_flash_muzzle()
	if attack_mode == "eye" and is_instance_valid(_model_root) and _model_root.has_method("eye_cannon_recoil"):
		_model_root.call("eye_cannon_recoil")
	SFX.play("tank_cannon" if _is_tank else "enemy_laser", -3.0 if _is_tank else -5.0, 0.10)
	return true


func _clamp_to_arena() -> void:
	global_position.x = clampf(global_position.x, -132.0, 132.0)
	global_position.z = clampf(global_position.z, -132.0, 132.0)
	global_position.y = clampf(global_position.y, 6.0, 142.0)
	_enforce_player_clearance()


func on_octo_liberated(octo_pos: Vector3 = Vector3.ZERO) -> void:
	_deployment_timer = 0.0
	_retreat_timer = 0.0
	_fire_timer = 0.0
	if is_instance_valid(_model_root) and _model_root.has_method("on_octo_liberated"):
		_model_root.call("on_octo_liberated", octo_pos)


func set_spit_velocity(vel: Vector3) -> void:
	_vel = vel
	_deployment_start_speed = vel.length()
	_deployment_direction = vel.normalized() if _deployment_start_speed > 0.01 else -global_transform.basis.z
	_deployment_timer = _deployment_ramp_time


func _build_enemy_visual() -> void:
	var active_catalog: Array[Dictionary] = []
	for item: Dictionary in ENEMY_CATALOG:
		if is_available_for_current_level(item):
			active_catalog.append(item)

	var entry: Dictionary
	if debug_catalog_index >= 0 and debug_catalog_index < ENEMY_CATALOG.size():
		entry = ENEMY_CATALOG[debug_catalog_index]
	else:
		var available := active_catalog if not active_catalog.is_empty() else ENEMY_CATALOG
		entry = available.pick_random()

	var profile := GameData.get_enemy_profile(str(entry.get("name", "")))
	_color = entry.get("color", Color.WHITE)
	_is_ship = entry.get("is_ship", false)
	_is_tank = entry.get("is_tank", false)
	_hitbox_scale = 1.0
	var collision_shape := get_node_or_null("CollisionShape3D") as CollisionShape3D

	enemy_name = str(entry.get("name", "DRONE")).to_upper()
	hp = int(profile.get("hit_points", 1))
	speed = float(profile.get("movement_speed", 16.0))
	_deployment_ramp_time = maxf(0.05, float(profile["deployment_ramp_time"]))
	ship_distance = maxf(0.0, float(profile.get("ship_distance", GameData.ENEMY_PLAYER_MIN_DISTANCE)))
	horiz_level_time = maxf(0.01, float(profile.get("horiz_level_time", 0.65)))
	steering_response = float(profile.get("steering_response", 3.4))
	aim_evasion_strength = float(profile.get("aim_evasion_strength", 0.0))
	score_value = int(profile.get("score_value", 100))
	friendly_fire_vulnerable = bool(profile.get("friendly_fire_vulnerable", false))
	radar_blip_radius = float(profile.get("radar_blip_radius", 4.2))
	_aim_evasion_enabled = bool(profile.get("aim_evasion_enabled", false))
	_hit_retreat_duration = float(profile.get("hit_retreat_duration", 1.05))

	var is_wireframe: bool = bool(entry.get("wireframe", false))
	attack_mode = str(entry.get("attack_mode", "orbit_shot"))
	_projectile_speed = maxf(0.01, float(profile["projectile_speed"]))
	_volley_interval = 1.0 / maxf(0.01, float(profile["volleys_per_second"]))
	_burst_shot_count = maxi(1, int(profile["burst_shot_count"]))
	_burst_shot_interval = 1.0 / maxf(0.01, float(profile["burst_shots_per_second"]))
	_burst_spread = maxf(0.0, float(profile["burst_spread"]))
	_burst_speed_multiplier = maxf(0.01, float(profile["burst_speed_multiplier"]))
	_fire_alignment_retry = maxf(0.01, float(profile["fire_alignment_retry"]))
	_octo_target_distance = maxf(0.0, float(profile.get("octo_target_distance", 0.0)))

	_model_root = get_node_or_null("ModelRoot") as Node3D
	if _model_root == null:
		var fallback_path := str(entry.get("scene_path", ""))
		if fallback_path != "" and ResourceLoader.exists(fallback_path):
			var packed := load(fallback_path) as PackedScene
			if packed:
				var temp_inst := packed.instantiate()
				var temp_model := temp_inst.get_node_or_null("ModelRoot") as Node3D
				if temp_model != null:
					temp_inst.remove_child(temp_model)
					_model_root = temp_model
					add_child(_model_root)
				temp_inst.queue_free()

	if _model_root != null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(_color.r * 1.4, _color.g * 1.4, _color.b * 1.4, 1.0)
		_apply_material_recursive(_model_root, mat, is_wireframe)

	scale = Vector3.ONE * float(entry.get("scale", 2.6))

	match enemy_name.to_lower():
		"quad":
			_attach_engine_audio("drone_loop", 6.0, 135.0)
		"tank":
			_attach_engine_audio("drone_loop", 6.5, 165.0)
		"eye":
			_attach_engine_audio("drone_loop", 4.0, 130.0)
		"wing":
			_attach_engine_audio("drone_loop", 2.5, 145.0)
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
	var material_folder := enemy_name.to_lower()
	if node.name == "Muzzle" and not (node is MeshInstance3D):
		for child in node.get_children():
			if child is Marker3D:
				if child.name == "Center":
					_center_muzzle = child as Marker3D
				else:
					_muzzle_points.append(child as Marker3D)
	elif node is MeshInstance3D and not _preserves_authored_materials(node):
		_apply_custom_tres_materials(node as MeshInstance3D, material_folder)
	for child in node.get_children():
		_apply_material_recursive(child, mat, wireframe)


func _preserves_authored_materials(node: Node) -> bool:
	var ancestor := node.get_parent()
	while ancestor != null:
		if ancestor.name == &"Exhaust" or ancestor.name == &"EyeCannon":
			return true
		if ancestor == _model_root:
			break
		ancestor = ancestor.get_parent()
	return false


func _apply_custom_tres_materials(mi: MeshInstance3D, folder: String) -> void:
	mi.material_override = null
	if mi.mesh == null:
		return
	var slot_keys := ["Body", "Belly", "Mouth", "Face", "Arm", "Motor", "Ring", "Sphere", "Eye.002", "Eye", "Iris", "Pupil", "Brows", "TopBack", "Hull", "Wings", "Rim", "Exhaust", "Barrel", "Muzzle"]
	var use_sector_color := folder in ["quad", "eye", "wing"]
	for s in range(mi.mesh.get_surface_count()):
		if use_sector_color:
			var accent := mi.get_active_material(s) as StandardMaterial3D
			if accent != null and accent.resource_path == "res://materials/shared/level_color.tres":
				var tinted := accent.duplicate() as StandardMaterial3D
				tinted.albedo_color = GameData.get_level_data().get("pillar_color", _color)
				mi.set_surface_override_material(s, tinted)
				continue
		var orig_mat := mi.mesh.surface_get_material(s)
		var raw_name := orig_mat.resource_name.to_lower() if orig_mat != null else ""
		var matched_tres := ""
		for k in slot_keys:
			if k.to_lower() in raw_name:
				matched_tres = k
				break
		if matched_tres == "":
			var n_lower := mi.name.to_lower()
			if n_lower == "pupil":
				matched_tres = "Pupil"
			elif "gun" in n_lower:
				matched_tres = ["Barrel", "Barrel", "Muzzle"][mini(s, 2)]
			elif "cylinder" in n_lower:
				matched_tres = "Barrel" if s == 0 else "Muzzle"
			elif "rotor" in n_lower:
				matched_tres = ["Arm", "Motor", "Ring"][mini(s, 2)]
			elif folder == "eye":
				matched_tres = ["Sphere", "Eye", "Iris", "Pupil"][mini(s, 3)]
			elif folder == "wing":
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
				if mi.name != "Cylinder_004":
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


func _get_aim_evasion_vector(dir_to_player: Vector3) -> Vector3:
	if not _aim_evasion_enabled or not is_instance_valid(_player):
		return Vector3.ZERO
	var player_forward := -_player.global_transform.basis.z
	var from_player := (global_position - _player.global_position).normalized()
	if player_forward.dot(from_player) <= 0.92:
		return Vector3.ZERO
	var side := dir_to_player.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var weave := sin(Time.get_ticks_msec() * 0.009 + get_instance_id()) * _strafe_sign
	return side * weave + Vector3.UP * cos(Time.get_ticks_msec() * 0.007) * 0.5

func get_hitbox_scale() -> float:
	return _hitbox_scale


func register_hit(impact_from: Vector3, amount: int = 1) -> void:
	if _hit_cooldown > 0.0:
		return

	hp -= amount
	_hit_cooldown = HIT_COOLDOWN
	if hp <= 0:
		SFX.play("hull_hit", -3.0, 0.15)
		_cancel_hit_flash()
		var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
		if spawner and spawner.has_method("destroy_target"):
			spawner.destroy_target(self)
		else:
			_die()
		var hud := get_tree().current_scene.get_node_or_null("GameHUD")
		if is_instance_valid(hud) and hud.has_method("add_score"):
			hud.add_score(score_value)
		return

	flash_hit()
	if is_instance_valid(_model_root) and _model_root.has_method("on_host_hit"):
		_model_root.call("on_host_hit", impact_from)

	if is_instance_valid(_model_root) and _model_root.has_method("update_combat"):
		if _model_root.has_method("on_host_hit"):
			_model_root.call("on_host_hit", impact_from)
		return

	# Fallback bounce-and-retreat only for generic drones without a custom combat controller
	var bounce_dir := (global_position - impact_from).normalized()
	if bounce_dir.length_squared() < 0.01:
		bounce_dir = Vector3.UP
	_vel = (bounce_dir + Vector3(0.0, 0.3, 0.0)).normalized() * (speed * 1.35)
	_retreat_timer = _hit_retreat_duration
	_strafe_sign *= -1.0


func take_damage(amount: float) -> void:
	var src := _player.global_position if is_instance_valid(_player) else global_position
	register_hit(src, int(ceilf(amount)))

func flash_hit() -> void:
	SFX.play("hull_hit", -3.0, 0.15)
	if not _hit_flash_active:
		_hit_flash_active = true
		_hit_flash_base_scale = scale
		_hit_flash_meshes.clear()
		_hit_flash_original_materials.clear()
		_collect_meshes(self, _hit_flash_meshes)
		for mesh in _hit_flash_meshes:
			_hit_flash_original_materials.append(mesh.material_override)

	if is_instance_valid(_hit_flash_tween):
		_hit_flash_tween.kill()

	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.albedo_color = Color(2.5, 2.5, 2.5, 1.0)
	for mesh in _hit_flash_meshes:
		if is_instance_valid(mesh):
			mesh.material_override = flash_mat

	scale = _hit_flash_base_scale * 1.18
	_hit_flash_tween = create_tween()
	_hit_flash_tween.tween_property(self, "scale", _hit_flash_base_scale, 0.1)
	_hit_flash_tween.tween_callback(_finish_hit_flash)


func _cancel_hit_flash() -> void:
	if not _hit_flash_active:
		return
	if is_instance_valid(_hit_flash_tween):
		_hit_flash_tween.kill()
	scale = _hit_flash_base_scale
	_finish_hit_flash()


func _finish_hit_flash() -> void:
	for i in range(_hit_flash_meshes.size()):
		if is_instance_valid(_hit_flash_meshes[i]):
			_hit_flash_meshes[i].material_override = _hit_flash_original_materials[i]
	_hit_flash_meshes.clear()
	_hit_flash_original_materials.clear()
	_hit_flash_active = false
	_hit_flash_tween = null


func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_meshes(child, out)

func _die(silent: bool = false) -> void:
	_cancel_hit_flash()
	if not silent:
		SFX.play("explosion", 1.5, 0.1)
	var root := get_tree().current_scene
	if root and root.has_method("on_enemy_killed"):
		root.on_enemy_killed(global_position, _color)
	queue_free()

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


func _exit_tree() -> void:
	if is_instance_valid(_model_root) and _model_root.has_method("on_combat_exit"):
		_model_root.call("on_combat_exit")
