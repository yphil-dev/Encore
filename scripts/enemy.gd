extends Area3D

# Attack modes:
# orbit_shot: maintains a medium orbit and fires aimed bursts.
# eye_orbit: coordinated orbit, single-eye approach, close focus, and retreat.
# lead_volley: maintains long range and fires alternating spread bursts.
# tank_heavy: slow lateral pressure with spread bursts and an independent missile cannon.
# patrol_and_defend: distant fast patrol, brake/pivot, short approach, burst, then rolling side/rear evasion.
const ENEMY_CATALOG := [
	{ "name": "quad", "wireframe": false, "attack_mode": "orbit_shot", "scene_path": "res://scenes/enemy_quad.tscn", "color": Color("#38b000"), "is_ship": true, "scale": 1.6 },
	{ "name": "eye", "wireframe": false, "attack_mode": "eye_orbit", "scene_path": "res://scenes/enemy_eye.tscn", "color": Color("#00bbf9"), "is_ship": true, "scale": 2.2 },
	{ "name": "wing", "wireframe": false, "attack_mode": "patrol_and_defend", "scene_path": "res://scenes/enemy_wing.tscn", "color": Color("#ff2a55"), "is_ship": true, "scale": 2.4 },
	{ "name": "tank", "wireframe": false, "attack_mode": "tank_heavy", "scene_path": "res://scenes/enemy_tank.tscn", "color": Color("#ff5500"), "is_tank": true, "scale": 4.4, "has_missile_cannon": true },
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
static var _active_eye_attacker: WeakRef = null
static var _eye_turn_sequence: int = 0

var _trail_mesh: ImmediateMesh = null
var _trail_node: MeshInstance3D = null
var _trail_points: Array[Vector3] = []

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
const DEPLOYMENT_RAMP_TIME: float = 3.0

var _deployment_timer: float = 0.0
var _deployment_direction: Vector3 = Vector3.ZERO
var _deployment_start_speed: float = 0.0

var _muzzle_mats: Array[StandardMaterial3D] = []

var _center_muzzle: Marker3D = null
var _center_muzzle_mat: StandardMaterial3D = null
var _has_missile_cannon: bool = false
var _missile_cadence: float = 0.0
var _missile_speed: float = 0.0
var _missile_launch_speed_ratio: float = 0.0
var _missile_alignment_retry: float = 0.0
var _missile_damage: int = 0
var _missile_is_homing: bool = false
var _missile_timer: float = 0.0

var _tank_defended_exo: Node3D = null
var _tank_exo_guard_radius: float = 30.0
var _tank_guard_lateral_range: float = 22.0
var _tank_guard_lateral_speed: float = 0.35
var _tank_guard_phase: float = 0.0
var _tank_guard_direction: Vector3 = Vector3.FORWARD
var _tank_guard_side: Vector3 = Vector3.RIGHT
var _tank_departure_distance: float = 12.0
var _tank_departure_target: Vector3 = Vector3.ZERO
var _tank_departure_initialized: bool = false
var _tank_departing: bool = false
var _tank_guard_arrival_distance: float = 8.0
var _tank_engagement_radius: float = 90.0
var _tank_engagement_delay: float = 2.5
var _tank_engagement_timer: float = 0.0
var _tank_has_reached_guard: bool = false
var _tank_engaged: bool = false
var _tank_escort_count: int = 2
var _tank_escort_lateral_distance: float = 42.0
var _tank_escort_forward_offset: float = 8.0
var _tank_escort_vertical_offset: float = 6.0
var _tank_escort_speed_multiplier: float = 0.65
var _tank_escort_claim_interval: float = 0.75
var _tank_escort_claim_timer: float = 0.0
var _tank_escorts: Array[WeakRef] = []

var _escort_tank: Node3D = null
var _escort_slot: int = 0

var _muzzle_points: Array[Marker3D] = []

func _ready() -> void:
	add_to_group("enemies")
	add_to_group("target")
	add_to_group("enemy_drone")
	_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	_horizon_up = global_transform.basis.y.normalized()
	_strafe_sign = 1.0 if randf() > 0.5 else -1.0

	_preferred_range = randf_range(36.0, 52.0)
	_build_enemy_visual()
	if attack_mode == "eye_orbit":
		_initialize_eye_behavior()
	elif attack_mode == "tank_heavy":
		_tank_guard_phase = randf() * TAU
		_tank_escort_claim_timer = randf_range(0.0, _tank_escort_claim_interval)
	_fire_timer = randf_range(_volley_interval * 0.7, _volley_interval * 1.3)
	if attack_mode == "patrol_and_defend":
		_wing_altitude_offset = randf_range(-12.0, 18.0)
		_wing_attack_cooldown = randf_range(_volley_interval * 0.7, _volley_interval * 1.3)
	_spin_axis = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
	if _spin_axis.length() < 0.1:
		_spin_axis = Vector3.UP
	_spin_speed = randf_range(0.8, 2.2)




var _hover_timer: float = 0.0
var _hover_cooldown: float = 3.0

enum EyeAttackState { PATROL_EXO, SPOT_FOCUS, RUSH, RUSH_FOCUS, BACK_OFF, SHOOT_FOCUS, ROAM }
enum WingAttackState { PATROL, PIVOT, APPROACH, FIRE, EVADE }

var _eye_state: EyeAttackState = EyeAttackState.PATROL_EXO
var _eye_orbit_radius: float = 85.0
var _eye_retreat_radius: float = 95.0
var _eye_approach_distance: float = 48.0
var _eye_focus_trigger_distance: float = 115.0
var _eye_orbit_angular_speed: float = 0.45
var _eye_orbit_speed_multiplier: float = 0.85
var _eye_approach_speed_multiplier: float = 1.25
var _eye_retreat_speed_multiplier: float = 1.05
var _eye_close_hold_duration: float = 0.65
var _eye_turn_cooldown_duration: float = 3.5
var _eye_turn_cooldown: float = 0.0
var _eye_initial_turn_delay_min: float = 1.2
var _eye_initial_turn_delay_max: float = 3.0
var _eye_separation_distance: float = 24.0
var _eye_separation_strength: float = 18.0
var _eye_approach_side_offset: float = 12.0
var _eye_altitude_range: float = 12.0
var _eye_orbit_angle: float = 0.0
var _eye_orbit_direction: float = 1.0
var _eye_altitude_offset: float = 0.0
var _eye_approach_side: float = 1.0
var _eye_state_timer: float = 0.0
var _eye_focus_active: bool = false
var _eye_last_turn_sequence: int = 0
var _eye_guarded_exo: Node3D = null
var _eye_look_dir: Vector3 = Vector3.FORWARD
var _eye_twitch_timer: float = 0.0
var _eye_roam_vel: Vector3 = Vector3.ZERO

var _wing_state: WingAttackState = WingAttackState.PATROL
var _wing_patrol_radius: float = 120.0
var _wing_altitude_offset: float = 0.0
var _wing_attack_cooldown: float = 3.0
var _wing_state_timer: float = 0.0
var _wing_approach_origin: Vector3 = Vector3.ZERO
var _wing_approach_distance: float = 14.0
var _wing_post_attack_evasion_duration: float = 1.1
var _wing_burst_started: bool = false
var _wing_evade_direction: Vector3 = Vector3.ZERO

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
		_deployment_timer = maxf(0.0, _deployment_timer - delta)
		var deployment_progress := 1.0 - (_deployment_timer / DEPLOYMENT_RAMP_TIME)
		var eased_progress := smoothstep(0.0, 1.0, deployment_progress)
		var exit_speed := maxf(_deployment_start_speed, speed * 0.65)
		var deployment_speed := lerpf(_deployment_start_speed, exit_speed, eased_progress)
		var deployment_velocity := _apply_player_avoidance(_deployment_direction * deployment_speed, dir, dist)
		_vel = _vel.lerp(deployment_velocity, clampf(delta * 1.25, 0.0, 1.0))
		global_position += _vel * delta
		_enforce_player_clearance()
		_apply_orientation(delta, to_player, prev_vel)
		_update_propulsion_trail()
		_clamp_to_arena()
		return

	if attack_mode != "tank_heavy":
		_update_attack_burst(delta)

	# Back off after taking a hit
	if _retreat_timer > 0.0 and not _is_tank:
		_retreat_timer -= delta
		var away := (-dir + Vector3(0.0, 0.25, 0.0)).normalized()
		_vel = _vel.lerp(away * (speed * 0.85), 4.5 * delta)
		_move_enemy(delta)
		_enforce_player_clearance()
		_apply_orientation(delta, to_player, prev_vel)
		_update_missile_cannon(delta, dist)
		_clamp_to_arena()
		return

	if enemy_name == "QUAD":
		if _has_valid_escort_tank():
			_update_quad_escort(delta, to_player, dist)
			return
		elif _escort_tank != null:
			_escort_tank = null
			_escort_slot = 0

	if attack_mode == "eye_orbit":
		_update_eye_orbit_behavior(delta, to_player, dist)
		return

	if attack_mode == "tank_heavy":
		_update_tank_defense(delta)
		return

	if attack_mode == "patrol_and_defend":
		_update_patrol_and_defend(delta, to_player, dist, prev_vel)
		return

	# Stationary hover / aim window (skip forced stop on heavy tanks)
	if not _is_tank:
		if _hover_timer > 0.0:
			_hover_timer -= delta
			var hover_velocity := _apply_player_avoidance(Vector3.ZERO, dir, dist)
			_vel = _vel.lerp(hover_velocity, clampf(7.0 * delta, 0.0, 1.0))
			_move_enemy(delta)
			_enforce_player_clearance()
			_apply_orientation(delta, to_player, prev_vel)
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
		"orbit_shot":
			var range_err := dist - _preferred_range
			var radial := clampf(range_err / 25.0, -0.85, 1.0)
			desired = (dir * radial + side * (_strafe_sign * 0.65)).normalized() * speed
			_fire_timer -= delta
			if _fire_timer <= 0.0 and dist < 210.0:
				_execute_attack_volley(dist)
		"lead_volley":
			var sniper_range_err := dist - (_preferred_range * 1.25)
			var radial := clampf(sniper_range_err / 30.0, -0.8, 1.0)
			desired = (dir * radial + side * (_strafe_sign * 0.45)).normalized() * speed
			_fire_timer -= delta
			if _fire_timer <= 0.0 and dist < 260.0:
				_execute_attack_volley(dist)

	desired += _get_squad_steering()

	if aim_evasion_strength > 0.0 and not _is_tank:
		desired += _get_aim_evasion_vector(dir) * aim_evasion_strength
		desired = desired.limit_length(speed)

	desired = _apply_player_avoidance(desired, dir, dist)

	var accel_rate := 2.2 if _is_tank else steering_response
	_vel = _vel.lerp(desired, clampf(accel_rate * delta, 0.0, 1.0))
	_move_enemy(delta)
	_enforce_player_clearance()
	_apply_orientation(delta, to_player, prev_vel)
	_update_propulsion_trail()

	if is_instance_valid(_rotor_audio):
		var spd_ratio := clampf(_vel.length() / maxf(speed, 1.0), 0.0, 1.3)
		_rotor_audio.pitch_scale = lerpf(_rotor_audio.pitch_scale, 0.94 + spd_ratio * 0.16, clampf(delta * 5.0, 0.0, 1.0))

	_update_missile_cannon(delta, dist)
	_clamp_to_arena()


func _update_tank_defense(delta: float) -> void:
	_tank_escort_claim_timer -= delta
	if _tank_escort_claim_timer <= 0.0:
		_tank_escort_claim_timer = _tank_escort_claim_interval
		_claim_tank_escorts()

	if not is_instance_valid(_tank_defended_exo) or _tank_defended_exo.is_queued_for_deletion():
		_acquire_tank_defense_target()

	var desired_velocity := Vector3.ZERO
	var facing_direction := _tank_guard_direction
	var player_distance := (_player.global_position - global_position).length()

	if is_instance_valid(_tank_defended_exo) and not _tank_defended_exo.is_queued_for_deletion():
		var exo_pos := _tank_defended_exo.global_position
		var station_pos := exo_pos + _tank_guard_direction * _tank_exo_guard_radius
		var lateral_axis := _tank_guard_direction.cross(Vector3.UP)
		if lateral_axis.length_squared() < 0.01:
			lateral_axis = Vector3.RIGHT
		else:
			lateral_axis = lateral_axis.normalized()

		var to_station := station_pos - global_position
		if not _tank_has_reached_guard and to_station.length() <= _tank_guard_arrival_distance:
			_tank_has_reached_guard = true
			_tank_guard_phase = 0.0

		if _tank_has_reached_guard:
			# Hold defensive perimeter strictly around the Exo—never chase the player
			_tank_guard_phase += delta * _tank_guard_lateral_speed * TAU
			var patrol_target := station_pos + lateral_axis * (sin(_tank_guard_phase) * _tank_guard_lateral_range)
			desired_velocity = (patrol_target - global_position) * 2.2
			if desired_velocity.length() > speed * 0.7:
				desired_velocity = desired_velocity.normalized() * (speed * 0.7)
		else:
			# Transit directly to the Exo guard post
			if to_station.length() > 0.1:
				desired_velocity = to_station.normalized() * speed

		# Engage only when the player threatens the guarded Exo (or gets close to the Tank itself)
		var to_player_from_exo := _player.global_position - exo_pos
		var player_threatening_exo := to_player_from_exo.length() <= _tank_engagement_radius or player_distance <= _tank_engagement_radius
		if player_threatening_exo:
			_tank_engagement_timer += delta
			if _tank_engagement_timer >= _tank_engagement_delay:
				_tank_engaged = true
		else:
			_tank_engagement_timer = 0.0
			_tank_engaged = false

		if _tank_engaged:
			facing_direction = _player.global_position - global_position
	else:
		# All Exos destroyed: hold current position as a stationary defensive turret (never chase)
		desired_velocity = Vector3.ZERO
		_tank_engaged = player_distance <= _tank_engagement_radius
		if _tank_engaged:
			facing_direction = _player.global_position - global_position

	_vel = _vel.lerp(desired_velocity, clampf(1.4 * delta, 0.0, 1.0))
	_move_enemy(delta)
	if facing_direction.length_squared() > 0.01:
		_apply_orientation(delta, facing_direction, _vel)

	if _tank_engaged:
		_update_attack_burst(delta)
		_fire_timer -= delta
		if _fire_timer <= 0.0:
			_execute_attack_volley(player_distance)
		_update_missile_cannon(delta, player_distance)
	else:
		_burst_shots_remaining = 0

	_update_propulsion_trail()
	if is_instance_valid(_rotor_audio):
		_rotor_audio.pitch_scale = lerpf(_rotor_audio.pitch_scale, 0.85, clampf(delta * 3.0, 0.0, 1.0))
	_clamp_to_arena()


func _acquire_tank_defense_target() -> void:
	_tank_engaged = false
	_tank_has_reached_guard = false
	_tank_engagement_timer = _tank_engagement_delay
	_tank_defended_exo = _find_nearest_exo()
	if not is_instance_valid(_tank_defended_exo):
		return
	_tank_guard_direction = (global_position - _tank_defended_exo.global_position).normalized()
	if _tank_guard_direction.length_squared() < 0.01:
		_tank_guard_direction = global_transform.basis.z.normalized()
	if not _tank_departure_initialized:
		var away_from_player := global_position - _player.global_position
		away_from_player.y = 0.0
		if away_from_player.length_squared() < 0.01:
			away_from_player = global_transform.basis.z
		away_from_player = away_from_player.normalized()
		_tank_departure_target = global_position + away_from_player * _tank_departure_distance
		_tank_departure_target.x = clampf(_tank_departure_target.x, -96.0, 96.0)
		_tank_departure_target.z = clampf(_tank_departure_target.z, -96.0, 96.0)
		_tank_departure_target.y = global_position.y
		_tank_departure_initialized = true
		_tank_departing = global_position.distance_to(_tank_departure_target) > 2.0
	_tank_guard_side = _tank_guard_direction.cross(Vector3.UP).normalized()
	if _tank_guard_side.length_squared() < 0.01:
		_tank_guard_side = Vector3.RIGHT


func _find_nearest_exo() -> Node3D:
	var selected: Node3D = null
	var lowest_player_alignment := INF
	var farthest_player_distance := -INF
	var to_player_direction := (_player.global_position - global_position).normalized()
	for candidate in get_tree().get_nodes_in_group("asteroid"):
		if not (candidate is Node3D) or candidate.is_queued_for_deletion():
			continue
		var candidate_node := candidate as Node3D
		var to_candidate_direction := (candidate_node.global_position - global_position).normalized()
		var player_alignment := to_candidate_direction.dot(to_player_direction)
		var player_distance := candidate_node.global_position.distance_squared_to(_player.global_position)
		if player_alignment < lowest_player_alignment - 0.02 or (absf(player_alignment - lowest_player_alignment) <= 0.02 and player_distance > farthest_player_distance):
			selected = candidate_node
			lowest_player_alignment = player_alignment
			farthest_player_distance = player_distance
	return selected


func _claim_tank_escorts() -> void:
	for index in range(_tank_escorts.size() - 1, -1, -1):
		var escort := _tank_escorts[index].get_ref() as Node
		if not is_instance_valid(escort) or escort.get("_escort_tank") != self:
			_tank_escorts.remove_at(index)

	while _tank_escorts.size() < _tank_escort_count:
		var nearest_quad: Node3D = null
		var nearest_distance := INF
		for candidate in get_tree().get_nodes_in_group("enemies"):
			if not (candidate is Node3D) or str(candidate.get("enemy_name")) != "QUAD":
				continue
			var assigned_tank := candidate.get("_escort_tank") as Node
			if is_instance_valid(assigned_tank):
				continue
			var candidate_node := candidate as Node3D
			var candidate_distance := global_position.distance_squared_to(candidate_node.global_position)
			if candidate_distance < nearest_distance:
				nearest_quad = candidate_node
				nearest_distance = candidate_distance
		if not is_instance_valid(nearest_quad):
			break

		var used_left := false
		for escort_ref in _tank_escorts:
			var existing := escort_ref.get_ref() as Node
			if is_instance_valid(existing) and int(existing.get("_escort_slot")) < 0:
				used_left = true
				break
		var slot := 1 if used_left else -1
		nearest_quad.set("_escort_tank", self)
		nearest_quad.set("_escort_slot", slot)
		_tank_escorts.append(weakref(nearest_quad))


func _has_valid_escort_tank() -> bool:
	return is_instance_valid(_escort_tank) and not _escort_tank.is_queued_for_deletion()


func _update_quad_escort(delta: float, to_player: Vector3, dist: float) -> void:
	var tank_right := _escort_tank.global_transform.basis.x.normalized()
	var tank_up := _escort_tank.global_transform.basis.y.normalized()
	var tank_forward := -_escort_tank.global_transform.basis.z.normalized()
	var lateral_distance := float(_escort_tank.get("_tank_escort_lateral_distance"))
	var forward_offset := float(_escort_tank.get("_tank_escort_forward_offset"))
	var vertical_offset := float(_escort_tank.get("_tank_escort_vertical_offset"))
	var speed_multiplier := float(_escort_tank.get("_tank_escort_speed_multiplier"))
	var escort_target := (
		_escort_tank.global_position
		+ tank_right * float(_escort_slot) * lateral_distance
		+ tank_forward * forward_offset
		+ tank_up * vertical_offset
	)
	var desired_velocity := (escort_target - global_position).limit_length(speed * speed_multiplier)
	desired_velocity = _apply_player_avoidance(desired_velocity, to_player.normalized(), dist)
	_vel = _vel.lerp(desired_velocity, clampf(steering_response * delta, 0.0, 1.0))
	_move_enemy(delta)
	_enforce_player_clearance()
	_apply_orientation(delta, to_player, _vel)

	_fire_timer -= delta
	if _fire_timer <= 0.0 and dist < 210.0:
		_execute_attack_volley(dist)
	_update_propulsion_trail()
	_clamp_to_arena()


func _initialize_eye_behavior() -> void:
	_eye_state = EyeAttackState.PATROL_EXO
	_eye_orbit_direction = 1.0 if randf() > 0.5 else -1.0
	_eye_approach_side = 1.0 if randf() > 0.5 else -1.0
	_eye_altitude_offset = randf_range(-_eye_altitude_range, _eye_altitude_range)
	_eye_turn_cooldown = randf_range(_eye_initial_turn_delay_min, _eye_initial_turn_delay_max)
	_eye_orbit_angle = randf() * TAU
	_eye_look_dir = -global_transform.basis.z.normalized()
	_eye_twitch_timer = randf_range(0.18, 0.45)
	_pick_eye_guarded_exo()
	if is_instance_valid(_model_root):
		_model_root.set("auto_focus", false)
	_trigger_eye_focus(false, 90.0)


func _pick_eye_guarded_exo() -> void:
	var exos := get_tree().get_nodes_in_group("asteroid")
	var valid: Array[Node3D] = []
	for e in exos:
		if e is Node3D and not e.is_queued_for_deletion():
			valid.append(e as Node3D)
	if not valid.is_empty():
		_eye_guarded_exo = valid.pick_random()


func _trigger_eye_focus(enabled: bool, target_dist: float) -> void:
	_eye_focus_active = enabled
	if is_instance_valid(_model_root) and _model_root.has_method("eye_focus"):
		_model_root.call("eye_focus", enabled, target_dist)


func _update_eye_orbit_behavior(delta: float, to_player: Vector3, dist: float) -> void:
	var player_dir := to_player.normalized() if dist > 0.01 else -global_transform.basis.z.normalized()
	var desired_velocity := Vector3.ZERO
	var desired_look := player_dir
	var snap_rate := 16.0 # Fast bird-head snap turn rate

	match _eye_state:
		EyeAttackState.PATROL_EXO:
			_eye_turn_cooldown = maxf(0.0, _eye_turn_cooldown - delta)
			if not is_instance_valid(_eye_guarded_exo) or _eye_guarded_exo.is_queued_for_deletion():
				_pick_eye_guarded_exo()

			var patrol_center := _eye_guarded_exo.global_position if is_instance_valid(_eye_guarded_exo) else _player.global_position
			var patrol_r := 34.0 if is_instance_valid(_eye_guarded_exo) else _eye_orbit_radius
			_eye_orbit_angle += _eye_orbit_direction * (_eye_orbit_angular_speed * 1.9) * delta
			var orbit_pos := patrol_center + Vector3(
				cos(_eye_orbit_angle) * patrol_r,
				_eye_altitude_offset + sin(_eye_orbit_angle * 2.0) * 6.0,
				sin(_eye_orbit_angle) * patrol_r
			)
			desired_velocity = (orbit_pos - global_position).limit_length(speed * _eye_orbit_speed_multiplier)

			# Attentive bird-head twitching: snap-look in all directions while patrolling Exos
			_eye_twitch_timer -= delta
			if _eye_twitch_timer <= 0.0:
				_eye_twitch_timer = randf_range(0.22, 0.55)
				_eye_look_dir = Vector3(randf_range(-1.0, 1.0), randf_range(-0.55, 0.55), randf_range(-1.0, 1.0)).normalized()
			desired_look = _eye_look_dir

			# When player comes within detection distance & cooldown is ready: stop & lock on!
			if dist <= _eye_focus_trigger_distance and _eye_turn_cooldown <= 0.0 and _get_active_eye_attacker() == null and _is_next_eye_attacker():
				_eye_turn_sequence += 1
				_eye_last_turn_sequence = _eye_turn_sequence
				_active_eye_attacker = weakref(self)
				_eye_state = EyeAttackState.SPOT_FOCUS
				_eye_state_timer = 0.58
				_trigger_eye_focus(true, dist)

		EyeAttackState.SPOT_FOCUS:
			# Dead stop in mid-air, snap head directly to player, and run first focus sweep
			desired_velocity = Vector3.ZERO
			desired_look = player_dir
			snap_rate = 22.0
			_eye_state_timer -= delta
			if _eye_state_timer <= 0.0:
				_eye_state = EyeAttackState.RUSH
				_eye_state_timer = 1.15
				_eye_approach_side = 1.0 if randf() > 0.5 else -1.0

		EyeAttackState.RUSH:
			# Aggressive fast rush toward player
			var side := player_dir.cross(Vector3.UP).normalized()
			if side.length_squared() < 0.01:
				side = Vector3.RIGHT
			var rush_target := _player.global_position - player_dir * 26.0 + side * (_eye_approach_side * 8.0)
			desired_velocity = (rush_target - global_position).normalized() * (speed * _eye_approach_speed_multiplier)
			desired_look = player_dir
			_eye_state_timer -= delta
			if dist <= 32.0 or _eye_state_timer <= 0.0:
				_eye_state = EyeAttackState.RUSH_FOCUS
				_eye_state_timer = 0.52
				_trigger_eye_focus(true, dist)

		EyeAttackState.RUSH_FOCUS:
			# Brake hard at close range & run close-up focus sweep
			desired_velocity = Vector3.ZERO
			desired_look = player_dir
			snap_rate = 22.0
			_eye_state_timer -= delta
			if _eye_state_timer <= 0.0:
				_eye_state = EyeAttackState.BACK_OFF
				_eye_state_timer = 0.85
				_trigger_eye_focus(false, dist)

		EyeAttackState.BACK_OFF:
			# Dart backward while keeping eye locked on player
			var away := -player_dir
			desired_velocity = (away + Vector3(0.0, 0.18, 0.0)).normalized() * (speed * _eye_retreat_speed_multiplier)
			desired_look = player_dir
			_eye_state_timer -= delta
			if _eye_state_timer <= 0.0:
				_eye_state = EyeAttackState.SHOOT_FOCUS
				_eye_state_timer = 0.65
				_trigger_eye_focus(true, dist)
				_execute_attack_volley(dist)

		EyeAttackState.SHOOT_FOCUS:
			# Hold recoil stance, focus, and fire burst at player
			desired_velocity = Vector3.ZERO
			desired_look = player_dir
			snap_rate = 22.0
			_eye_state_timer -= delta
			if _eye_state_timer <= 0.0:
				_release_eye_attacker()
				_trigger_eye_focus(false, dist)
				_eye_state = EyeAttackState.ROAM
				_eye_state_timer = randf_range(2.5, 4.2)
				_eye_twitch_timer = 0.0

		EyeAttackState.ROAM:
			# Free roam for a few seconds, darting & looking around unpredictably before resuming Exo guard
			_eye_state_timer -= delta
			_eye_twitch_timer -= delta
			if _eye_twitch_timer <= 0.0:
				_eye_twitch_timer = randf_range(0.45, 0.95)
				var rand_dir := Vector3(randf_range(-1.0, 1.0), randf_range(-0.45, 0.45), randf_range(-1.0, 1.0)).normalized()
				_eye_roam_vel = rand_dir * (speed * 0.95)
				_eye_look_dir = rand_dir if randf() > 0.35 else player_dir
			desired_velocity = _eye_roam_vel
			desired_look = _eye_look_dir
			if _eye_state_timer <= 0.0:
				_eye_state = EyeAttackState.PATROL_EXO
				_eye_turn_cooldown = _eye_turn_cooldown_duration
				_pick_eye_guarded_exo()

	desired_velocity += _get_eye_separation() + _get_universal_avoidance()
	desired_velocity = _apply_player_avoidance(desired_velocity, player_dir, dist)
	# High acceleration (8.5) gives crisp bird-like stops and darts
	_vel = _vel.lerp(desired_velocity, clampf(8.5 * delta, 0.0, 1.0))
	_move_enemy(delta)
	_enforce_player_clearance()
	_apply_eye_orientation(delta, desired_look, snap_rate)

	_update_propulsion_trail()
	if is_instance_valid(_rotor_audio):
		var speed_ratio := clampf(_vel.length() / maxf(speed, 1.0), 0.0, 1.3)
		_rotor_audio.pitch_scale = lerpf(_rotor_audio.pitch_scale, 0.98 + speed_ratio * 0.22, clampf(delta * 6.0, 0.0, 1.0))
	_clamp_to_arena()


func _apply_eye_orientation(delta: float, look_dir: Vector3, turn_rate: float = 16.0) -> void:
	if look_dir.length_squared() < 0.01:
		return
	var target_basis := Transform3D().looking_at(look_dir.normalized(), _get_horizon_up_for(look_dir)).basis
	var saved_scale := scale
	global_transform.basis = global_transform.basis.orthonormalized().slerp(target_basis, clampf(turn_rate * delta, 0.0, 1.0))
	scale = saved_scale


func _get_eye_separation() -> Vector3:
	var separation := Vector3.ZERO
	for other in get_tree().get_nodes_in_group("enemies"):
		if other == self or not (other is Node3D) or str(other.get("enemy_name")) != "EYE":
			continue
		var offset := global_position - (other as Node3D).global_position
		var distance := offset.length()
		if distance <= 0.01 or distance >= _eye_separation_distance:
			continue
		separation += offset / distance * (1.0 - distance / _eye_separation_distance) * _eye_separation_strength
	return separation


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


func _is_next_eye_attacker() -> bool:
	var candidate: Node = null
	var candidate_sequence: int = 2147483647
	var candidate_id: int = 9223372036854775807
	for other in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(other) or str(other.get("attack_mode")) != "eye_orbit":
			continue
		if int(other.get("_eye_state")) != EyeAttackState.PATROL_EXO:
			continue
		if float(other.get("_eye_turn_cooldown")) > 0.0:
			continue
		var seq := int(other.get("_eye_last_turn_sequence"))
		var oid := other.get_instance_id()
		if seq < candidate_sequence or (seq == candidate_sequence and oid < candidate_id):
			candidate = other
			candidate_sequence = seq
			candidate_id = oid
	return candidate == self


func _get_active_eye_attacker() -> Node:
	if _active_eye_attacker == null:
		return null
	var active: Node = _active_eye_attacker.get_ref() as Node
	if not is_instance_valid(active):
		_active_eye_attacker = null
		return null
	return active


func _release_eye_attacker() -> void:
	if _get_active_eye_attacker() == self:
		_active_eye_attacker = null


func _set_eye_focus(enabled: bool) -> void:
	_trigger_eye_focus(enabled, 65.0)


func _update_patrol_and_defend(delta: float, to_player: Vector3, dist: float, prev_vel: Vector3) -> void:
	match _wing_state:
		WingAttackState.PATROL:
			_wing_attack_cooldown -= delta
			var flat_to_player := Vector3(to_player.x, 0.0, to_player.z)
			var flat_dist := flat_to_player.length()
			var inward := flat_to_player.normalized() if flat_dist > 0.1 else -global_transform.basis.z
			var tangent := Vector3(-inward.z, 0.0, inward.x) * _strafe_sign
			var radial_correction := clampf((flat_dist - _wing_patrol_radius) / 42.0, -0.55, 0.55)
			var target_y := clampf(_player.global_position.y + _wing_altitude_offset, 12.0, 136.0)
			var vertical_correction := clampf((target_y - global_position.y) / 38.0, -0.3, 0.3)
			var patrol_direction := (tangent + inward * radial_correction + Vector3.UP * vertical_correction).normalized()
			var patrol_velocity := _apply_player_avoidance(patrol_direction * speed + _get_universal_avoidance(), to_player.normalized(), dist)
			_vel = _vel.lerp(patrol_velocity, clampf(delta * steering_response, 0.0, 1.0))
			_move_enemy(delta)
			_apply_wing_orientation(delta, _vel, prev_vel, false)
			if _wing_attack_cooldown <= 0.0:
				_wing_state = WingAttackState.PIVOT
				_wing_state_timer = 0.55

		WingAttackState.PIVOT:
			_wing_state_timer -= delta
			var pivot_velocity := _apply_player_avoidance(Vector3.ZERO, to_player.normalized(), dist)
			if pivot_velocity.length_squared() > 0.01:
				_vel = _vel.lerp(pivot_velocity, clampf(delta * steering_response, 0.0, 1.0))
			else:
				_vel = _vel.move_toward(Vector3.ZERO, speed * 3.0 * delta)
			_move_enemy(delta)
			_apply_wing_orientation(delta, to_player, prev_vel, true)
			if _wing_state_timer <= 0.0 or _vel.length() <= 2.0:
				_wing_state = WingAttackState.APPROACH
				_wing_approach_origin = global_position

		WingAttackState.APPROACH:
			var approach_dir := to_player.normalized()
			var approach_velocity := _apply_player_avoidance(approach_dir * speed * 0.72, approach_dir, dist)
			_vel = _vel.lerp(approach_velocity, clampf(delta * steering_response, 0.0, 1.0))
			_move_enemy(delta)
			_apply_wing_orientation(delta, to_player, prev_vel, true)
			if global_position.distance_to(_wing_approach_origin) >= _wing_approach_distance or dist <= 18.0:
				_wing_state = WingAttackState.FIRE
				_wing_burst_started = false

		WingAttackState.FIRE:
			var fire_velocity := _apply_player_avoidance(Vector3.ZERO, to_player.normalized(), dist)
			if fire_velocity.length_squared() > 0.01:
				_vel = _vel.lerp(fire_velocity, clampf(delta * steering_response, 0.0, 1.0))
			else:
				_vel = _vel.move_toward(Vector3.ZERO, speed * 3.4 * delta)
			_move_enemy(delta)
			_apply_wing_orientation(delta, to_player, prev_vel, true)
			if not _wing_burst_started and _vel.length() <= maxf(2.0, speed * 0.08):
				_execute_attack_volley(dist)
				_wing_burst_started = true
			if _wing_burst_started and _burst_shots_remaining <= 0:
				var away := -to_player.normalized()
				var side := to_player.normalized().cross(Vector3.UP).normalized()
				if side.length_squared() < 0.01:
					side = Vector3.RIGHT
				_wing_evade_direction = (away * 0.78 + side * _strafe_sign + Vector3.UP * 0.18).normalized()
				_wing_state = WingAttackState.EVADE
				_wing_state_timer = _wing_post_attack_evasion_duration

		WingAttackState.EVADE:
			_wing_state_timer -= delta
			var evade_velocity := _apply_player_avoidance(_wing_evade_direction * speed, to_player.normalized(), dist)
			_vel = _vel.lerp(evade_velocity, clampf(delta * steering_response * 1.4, 0.0, 1.0))
			_move_enemy(delta)
			_apply_wing_orientation(delta, _vel, prev_vel, false, _strafe_sign * 1.15)
			if _wing_state_timer <= 0.0:
				_strafe_sign *= -1.0
				_wing_state = WingAttackState.PATROL
				_wing_attack_cooldown = _volley_interval

	_enforce_player_clearance()
	_update_propulsion_trail()
	if is_instance_valid(_rotor_audio):
		var spd_ratio := clampf(_vel.length() / maxf(speed, 1.0), 0.0, 1.3)
		_rotor_audio.pitch_scale = lerpf(_rotor_audio.pitch_scale, 0.94 + spd_ratio * 0.16, clampf(delta * 5.0, 0.0, 1.0))
	_clamp_to_arena()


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


func _apply_wing_orientation(delta: float, look_vector: Vector3, prev_vel: Vector3, aiming: bool, forced_roll: float = 0.0) -> void:
	if look_vector.length_squared() < 0.01:
		return
	var forward := look_vector.normalized()
	var target_basis := Transform3D().looking_at(forward, _get_horizon_up_for(forward)).basis
	if absf(forced_roll) > 0.001:
		target_basis *= Basis(Vector3.FORWARD, forced_roll)
	elif not aiming and prev_vel.length_squared() > 0.01 and _vel.length_squared() > 0.01:
		var turn_amount := prev_vel.normalized().cross(_vel.normalized()).dot(_horizon_up)
		var bank_angle := clampf(turn_amount * 18.0, -0.8, 0.8)
		target_basis *= Basis(Vector3.FORWARD, bank_angle)
	var saved_scale := scale
	var orientation_rate := 3.4 if aiming else 2.6
	global_transform.basis = global_transform.basis.orthonormalized().slerp(target_basis, clampf(orientation_rate * delta, 0.0, 1.0))
	scale = saved_scale


func _apply_orientation(delta: float, to_player: Vector3, prev_vel: Vector3) -> void:
	if _is_tank:
		var flat_aim := Vector3(to_player.x, 0.0, to_player.z)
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
		# Aim -Z nose at the player when hovering or within 0.45s of firing; otherwise bank along velocity.
		var aiming_shot := (_hover_timer > 0.0) or (_fire_timer <= 0.45)
		var look_vec := to_player.normalized() if aiming_shot else _vel.normalized()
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


func _execute_attack_volley(_dist: float) -> void:
	if _is_tank and not _tank_engaged:
		return
	if _burst_shots_remaining > 0:
		return
	_burst_shots_remaining = _burst_shot_count
	_burst_shot_timer = 0.0
	_fire_timer = _volley_interval
	_fire_next_burst_shot()


func _update_attack_burst(delta: float) -> void:
	if _is_tank and not _tank_engaged:
		_burst_shots_remaining = 0
		return
	if _burst_shots_remaining <= 0:
		return
	_burst_shot_timer -= delta
	if _burst_shot_timer <= 0.0:
		_fire_next_burst_shot()


func _fire_next_burst_shot() -> void:
	if _is_tank and not _tank_engaged:
		_burst_shots_remaining = 0
		return
	var shot_index := _burst_shot_count - _burst_shots_remaining
	var yaw_spread := 0.0
	if _burst_spread > 0.0:
		yaw_spread = -_burst_spread if shot_index % 2 == 0 else _burst_spread
	if not _fire_enemy_bolt(_projectile_speed * _burst_speed_multiplier, yaw_spread):
		_burst_shot_timer = _fire_alignment_retry
		return
	_burst_shots_remaining -= 1
	if _burst_shots_remaining > 0:
		_burst_shot_timer = _burst_shot_interval


func _fire_enemy_bolt(bolt_speed: float, yaw_spread_rad: float = 0.0) -> bool:
	if not is_instance_valid(_player):
		return false

	# Drone must orient its -Z forward axis toward the player before firing.
	var nose_fwd := -global_transform.basis.z.normalized()
	var to_player_dir := (_player.global_position - global_position).normalized()
	var alignment_direction := to_player_dir
	if _is_tank:
		alignment_direction = Vector3(to_player_dir.x, 0.0, to_player_dir.z).normalized()
	if nose_fwd.dot(alignment_direction) < 0.88:
		_fire_timer = _fire_alignment_retry
		return false

	var valid_muzzles: Array[Marker3D] = []
	for mp in _muzzle_points:
		if is_instance_valid(mp):
			valid_muzzles.append(mp)

	if valid_muzzles.size() > 0:
		for mp in valid_muzzles:
			var muzzle_dir := (_player.global_position - mp.global_position).normalized() if _is_tank else -mp.global_transform.basis.z.normalized()
			if absf(yaw_spread_rad) > 0.001:
				muzzle_dir = muzzle_dir.rotated(Vector3.UP, yaw_spread_rad).normalized()
			var bolt := EnemyBolt.new()
			bolt.add_to_group("enemy_projectile")
			get_tree().current_scene.add_child(bolt)
			bolt.setup(mp.global_position, muzzle_dir * bolt_speed, _color, self, _player)
	else:
		var shoot_dir := to_player_dir if _is_tank else nose_fwd
		if absf(yaw_spread_rad) > 0.001:
			shoot_dir = shoot_dir.rotated(Vector3.UP, yaw_spread_rad).normalized()
		var bolt := EnemyBolt.new()
		bolt.add_to_group("enemy_projectile")
		get_tree().current_scene.add_child(bolt)
		bolt.setup(global_position + shoot_dir * 8.0, shoot_dir * bolt_speed, _color, self, _player)

	_flash_muzzle()
	SFX.play("enemy_laser", -5.0, 0.12)
	return true


func _clamp_to_arena() -> void:
	global_position.x = clampf(global_position.x, -132.0, 132.0)
	global_position.z = clampf(global_position.z, -132.0, 132.0)
	global_position.y = clampf(global_position.y, 6.0, 142.0)
	_enforce_player_clearance()


func set_spit_velocity(vel: Vector3) -> void:
	_vel = vel
	_deployment_start_speed = vel.length()
	_deployment_direction = vel.normalized() if _deployment_start_speed > 0.01 else -global_transform.basis.z
	_deployment_timer = DEPLOYMENT_RAMP_TIME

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
	_wing_patrol_radius = float(profile.get("patrol_radius", 120.0))
	_wing_approach_distance = float(profile.get("approach_distance", 14.0))
	_wing_post_attack_evasion_duration = float(profile.get("post_attack_evasion_duration", 1.1))
	if attack_mode == "tank_heavy":
		_tank_exo_guard_radius = float(profile["tank_exo_guard_radius"])
		_tank_guard_lateral_range = float(profile["tank_guard_lateral_range"])
		_tank_guard_lateral_speed = float(profile["tank_guard_lateral_speed"])
		_tank_departure_distance = float(profile["tank_departure_distance"])
		_tank_guard_arrival_distance = float(profile["tank_guard_arrival_distance"])
		_tank_engagement_radius = float(profile["tank_engagement_radius"])
		_tank_engagement_delay = float(profile["tank_engagement_delay"])
		_tank_escort_count = int(profile["tank_escort_count"])
		_tank_escort_lateral_distance = float(profile["tank_escort_lateral_distance"])
		_tank_escort_forward_offset = float(profile["tank_escort_forward_offset"])
		_tank_escort_vertical_offset = float(profile["tank_escort_vertical_offset"])
		_tank_escort_speed_multiplier = float(profile["tank_escort_speed_multiplier"])
		_tank_escort_claim_interval = float(profile["tank_escort_claim_interval"])
	elif attack_mode == "eye_orbit":
		_eye_orbit_radius = float(profile["eye_orbit_radius"])
		_eye_retreat_radius = float(profile["eye_retreat_radius"])
		_eye_approach_distance = float(profile["eye_approach_distance"])
		_eye_focus_trigger_distance = float(profile["eye_focus_trigger_distance"])
		_eye_orbit_angular_speed = float(profile["eye_orbit_angular_speed"])
		_eye_orbit_speed_multiplier = float(profile["eye_orbit_speed_multiplier"])
		_eye_approach_speed_multiplier = float(profile["eye_approach_speed_multiplier"])
		_eye_retreat_speed_multiplier = float(profile["eye_retreat_speed_multiplier"])
		_eye_close_hold_duration = float(profile["eye_close_hold_duration"])
		_eye_turn_cooldown_duration = float(profile["eye_turn_cooldown"])
		_eye_initial_turn_delay_min = float(profile["eye_initial_turn_delay_min"])
		_eye_initial_turn_delay_max = float(profile["eye_initial_turn_delay_max"])
		_eye_separation_distance = float(profile["eye_separation_distance"])
		_eye_separation_strength = float(profile["eye_separation_strength"])
		_eye_approach_side_offset = float(profile["eye_approach_side_offset"])
		_eye_altitude_range = float(profile["eye_altitude_range"])

	_has_missile_cannon = bool(entry.get("has_missile_cannon", false))
	if _has_missile_cannon:
		_missile_cadence = maxf(0.01, float(profile["missile_cadence"]))
		_missile_speed = maxf(0.01, float(profile["missile_speed"]))
		_missile_launch_speed_ratio = clampf(float(profile["missile_launch_speed_ratio"]), 0.0, 1.0)
		_missile_alignment_retry = maxf(0.01, float(profile["missile_alignment_retry"]))
		_missile_damage = maxi(1, int(profile["missile_damage"]))
		_missile_is_homing = bool(profile["missile_is_homing"])
		_missile_timer = _missile_cadence * randf_range(0.75, 1.15)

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
			_init_propulsion_trail(Color("#ff5500"))
		"eye":
			_attach_engine_audio("drone_loop", 4.0, 130.0)
			_init_propulsion_trail(Color("#00bbf9"))
		"wing":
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
	var material_folder := enemy_name.to_lower()
	if node.name == "Muzzle" and not (node is MeshInstance3D):
		for child in node.get_children():
			if child is Marker3D:
				if child.name == "Center":
					_center_muzzle = child as Marker3D
				else:
					_muzzle_points.append(child as Marker3D)
	elif node is MeshInstance3D:
		_apply_custom_tres_materials(node as MeshInstance3D, material_folder)
	for child in node.get_children():
		_apply_material_recursive(child, mat, wireframe)


func _apply_custom_tres_materials(mi: MeshInstance3D, folder: String) -> void:
	mi.material_override = null
	if mi.mesh == null:
		return
	var slot_keys := ["Body", "Belly", "Mouth", "Face", "Arm", "Motor", "Ring", "Sphere", "Eye.002", "Eye", "Iris", "Pupil", "Brows", "TopBack", "Hull", "Wings", "Rim", "Exhaust", "Barrel", "Muzzle"]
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
				if mi.name == "Cylinder_004":
					_center_muzzle_mat = m_mat
				else:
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

	if _is_tank:
		_vel = Vector3.ZERO
		_retreat_timer = 0.0
		return

	# Bounce back, retreat briefly, then re-attack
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
	if attack_mode == "eye_orbit":
		_set_eye_focus(false)
		_release_eye_attacker()
	elif attack_mode == "tank_heavy":
		for escort_ref in _tank_escorts:
			var escort := escort_ref.get_ref() as Node
			if is_instance_valid(escort) and escort.get("_escort_tank") == self:
				escort.set("_escort_tank", null)
				escort.set("_escort_slot", 0)
		_tank_escorts.clear()
	if is_instance_valid(_trail_node):
		_trail_node.queue_free()


func _update_missile_cannon(delta: float, dist: float) -> void:
	if not _has_missile_cannon:
		return
	var reload_duration := maxf(_missile_cadence, 0.05)
	_missile_timer -= delta

	# Visual charge-up pulse on Muzzle/Center during the final 1.4s before firing
	if is_instance_valid(_center_muzzle_mat):
		var charge_window := minf(1.4, reload_duration * 0.65)
		if _missile_timer > 0.0 and _missile_timer <= charge_window:
			var charge_t := 1.0 - (_missile_timer / charge_window) # 0.0 -> 1.0
			var pulse_freq := lerpf(6.0, 24.0, charge_t)
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.001 * TAU * pulse_freq)
			_center_muzzle_mat.albedo_color = Color("#3a0d14").lerp(Color("#ff5500"), charge_t * (0.4 + 0.6 * pulse))
			_center_muzzle_mat.emission = Color("#ff4400")
			_center_muzzle_mat.emission_energy_multiplier = charge_t * (1.2 + 3.8 * pulse)
		elif _missile_timer > charge_window:
			_center_muzzle_mat.albedo_color = Color("#3a0d14")
			_center_muzzle_mat.emission_energy_multiplier = 0.0

	if _missile_timer <= 0.0 and dist < 260.0 and is_instance_valid(_player):
		# Drone must orient its -Z nose toward the player before firing!
		var muzzle_node: Node3D = _center_muzzle if is_instance_valid(_center_muzzle) else self
		var muzzle_fwd := -muzzle_node.global_transform.basis.z.normalized()
		var to_target := (_player.global_position - muzzle_node.global_position).normalized()
		if muzzle_fwd.dot(to_target) < 0.90:
			_missile_timer = _missile_alignment_retry # Hold fire at full charge until rotated into alignment
			return

		var homing_target: Node3D = _player if _missile_is_homing else null
		Missile.spawn(
			get_tree().current_scene,
			muzzle_node.global_position,
			muzzle_fwd,
			_missile_speed * _missile_launch_speed_ratio,
			_missile_speed,
			1.8 if _missile_is_homing else 0.0,
			_missile_damage,
			Color("#ff5500"),
			"enemy",
			homing_target,
			self
		)
		SFX.play("enemy_laser", -2.0, -0.25)
		if is_instance_valid(_center_muzzle_mat):
			_center_muzzle_mat.albedo_color = Color("#ff2200")
			_center_muzzle_mat.emission_energy_multiplier = 6.0
			var tw := create_tween()
			tw.tween_property(_center_muzzle_mat, "emission_energy_multiplier", 0.0, 0.25)
		_missile_timer = reload_duration
