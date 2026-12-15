class_name EyeVisual
extends Node3D

@export_group("Eye Focus")
@export var auto_focus: bool = true
@export var pupil_max_z: float = -1.6
@export var pupil_min_z: float = -1.32
@export var distance_focus_step: float = 2.0
@export var distance_focus_cooldown: float = 0.18

@export_group("Eye Cannon")
@export var cannon_deployed_position: Vector3 = Vector3(0.0, -2.908, 0.334)
@export var cannon_deploy_duration: float = 0.34
@export var cannon_store_duration: float = 0.28
@export var cannon_pivot_limit_degrees: float = 10.0
@export var cannon_pivot_speed_degrees: float = 70.0
@export var cannon_recoil_distance: float = 0.28
@export var cannon_recoil_duration: float = 0.12

@onready var _eye_gun: Node3D = get_node_or_null("EyeGun")
@onready var _pupil: Node3D = get_node_or_null("EyeGun/Pupil")
@onready var _exhaust_rear: ExhaustVisual = get_node_or_null("Exhaust/Rear") as ExhaustVisual
@onready var _exhaust_below: ExhaustVisual = get_node_or_null("Exhaust/Below") as ExhaustVisual
@onready var _eye_cannon: Node3D = get_node_or_null("EyeCannon") as Node3D

static var _active_combat_eye: WeakRef = null

enum CombatState {
	GUARD_SCAN,
	GUARD_LINE,
	ALERT_SEARCH,
	ATTACK_LINE,
	ATTACK_SCAN,
	DEPLOY_FIRE,
	RETURN_LINE,
	RETURN_SCAN,
}

var _focus_target: Node3D = null
var _focus_tween: Tween = null
var _distance_focus_reference: float = -1.0
var _distance_focus_timer: float = 0.0
var _cannon_motion_tween: Tween = null
var _cannon_recoil_tween: Tween = null
var _cannon_deployed: bool = false
var _cannon_transitioning: bool = false
var _cannon_stored_position := Vector3.ZERO
var _cannon_stored_rotation := Vector3.ZERO
var _exhaust_sample_y := 0.0
var _exhaust_has_sample := false
var _gun_zero_rotation_z: float = 0.0
var _pupil_lens_offset_z: float = 0.0
var _lens_angle: float = 0.0
var _is_focused: bool = false
var _prev_spd: float = 0.0
var _heat: float = 0.0
var _hum_player: AudioStreamPlayer = null
var _whir_player: AudioStreamPlayer = null
var _was_moving: bool = false

var _combat_host: Node3D = null
var _combat_player: Node3D = null
var _guarded_exo: Node3D = null
var _combat_state: CombatState = CombatState.GUARD_SCAN
var _combat_enabled: bool = false
var _shooting_distance: float = 24.0
var _guard_radius: float = 34.0
var _guard_speed_multiplier: float = 1.0
var _fast_speed_multiplier: float = 2.2
var _guard_pause: float = 0.45
var _search_step_duration: float = 0.12
var _attack_focus_hold: float = 0.25
var _altitude_range: float = 12.0

var _segment_start: Vector3 = Vector3.ZERO
var _segment_target: Vector3 = Vector3.ZERO
var _segment_elapsed: float = 0.0
var _segment_duration: float = 0.0
var _segment_next_state: CombatState = CombatState.GUARD_SCAN
var _scan_direction: Vector3 = Vector3.FORWARD
var _scan_timer: float = 0.0
var _scan_steps_remaining: int = 0
var _fire_started: bool = false
var _fire_hold_timer: float = 0.0
var _octopus_only_fire := false


func _ready() -> void:
	if is_instance_valid(_eye_gun):
		_gun_zero_rotation_z = _eye_gun.rotation.z
		var lens := _eye_gun.get_node_or_null("EyeGun") as MeshInstance3D
		if is_instance_valid(lens):
			# The animated pupil is a sibling of the imported lens, so it doesn't inherit its depth.
			_pupil_lens_offset_z = lens.position.z
	_set_lens_angle(0.0)
	_init_eye_audio()
	if is_instance_valid(_eye_cannon):
		_cannon_stored_position = _eye_cannon.position
		_cannon_stored_rotation = _eye_cannon.rotation
	if _is_focused:
		eye_focus(true)


func _process(delta: float) -> void:
	if delta > 0.0:
		if is_instance_valid(_exhaust_rear):
			_heat = _exhaust_rear.intensity
			_update_eye_motor_audio(_exhaust_rear.current_speed, delta)
		if is_instance_valid(_exhaust_below):
			var height := global_position.y
			var visual_scale := maxf(_exhaust_below.global_basis.x.length(), 0.001)
			var vertical_speed := absf(height - _exhaust_sample_y) / (delta * visual_scale) if _exhaust_has_sample else 0.0
			_exhaust_below.set_manual_thrust_speed(vertical_speed)
			_exhaust_sample_y = height
			_exhaust_has_sample = true

	if not is_instance_valid(_focus_target):
		var scene := get_tree().current_scene
		if is_instance_valid(scene):
			_focus_target = scene.get_node_or_null("PlayerShip") as Node3D
	if not is_instance_valid(_focus_target):
		return

	if _cannon_deployed and not _cannon_transitioning:
		_update_cannon_aim(delta)

	if not auto_focus:
		return
	_distance_focus_timer = maxf(0.0, _distance_focus_timer - delta)
	var distance: float = global_position.distance_to(_focus_target.global_position)
	if _distance_focus_reference < 0.0:
		_distance_focus_reference = distance
	elif absf(distance - _distance_focus_reference) >= distance_focus_step and _distance_focus_timer <= 0.0:
		_distance_focus_reference = distance
		_distance_focus_timer = distance_focus_cooldown
		eye_focus(true, distance)


func setup_combat(host: Node3D, player: Node3D) -> void:
	_combat_host = host
	_combat_player = player
	_focus_target = player
	auto_focus = false
	var profile: Dictionary = GameData.get_enemy_profile("eye")
	_shooting_distance = float(profile["shooting_distance"])
	_guard_radius = float(profile["eye_guard_radius"])
	_guard_speed_multiplier = float(profile["eye_guard_speed_multiplier"])
	_fast_speed_multiplier = float(profile["eye_fast_speed_multiplier"])
	_guard_pause = float(profile["eye_guard_pause"])
	_search_step_duration = float(profile["eye_search_step_duration"])
	_attack_focus_hold = float(profile["eye_attack_focus_hold"])
	_altitude_range = float(profile["eye_altitude_range"])
	_combat_host.set("ship_distance", _shooting_distance)
	add_to_group("eye_behavior")
	_pick_nearest_exo()
	_combat_enabled = true
	_start_scan(CombatState.GUARD_SCAN, 2)
	store_eye_cannon()


func update_combat(delta: float) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	if not is_instance_valid(_combat_player):
		var scene := get_tree().current_scene
		if is_instance_valid(scene):
			_combat_player = scene.get_node_or_null("PlayerShip") as Node3D
	if not is_instance_valid(_combat_player):
		return

	match _combat_state:
		CombatState.GUARD_SCAN, CombatState.ALERT_SEARCH, CombatState.ATTACK_SCAN, CombatState.RETURN_SCAN:
			_update_scan(delta)
		CombatState.GUARD_LINE, CombatState.ATTACK_LINE, CombatState.RETURN_LINE:
			_update_line(delta)
		CombatState.DEPLOY_FIRE:
			_update_deploy_fire(delta)

	_update_combat_audio(delta)
	_combat_host.call("_clamp_to_arena")


func is_available_for_exo_alert() -> bool:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return false
	return _combat_state == CombatState.GUARD_SCAN or _combat_state == CombatState.GUARD_LINE


func on_octo_liberated(_octo_pos: Vector3 = Vector3.ZERO) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	if _combat_state == CombatState.DEPLOY_FIRE:
		return
	_active_combat_eye = weakref(self)
	_start_attack_line()


func on_exo_attacked(exo: Node3D) -> void:
	if not is_available_for_exo_alert():
		return
	_active_combat_eye = weakref(self)
	_guarded_exo = exo
	_set_host_velocity(Vector3.ZERO)
	_start_scan(CombatState.ALERT_SEARCH, 5)


func on_host_hit(_impact_from: Vector3) -> void:
	if not _combat_enabled:
		return
	if _get_active_combat_eye() == null and (_combat_state == CombatState.GUARD_SCAN or _combat_state == CombatState.GUARD_LINE):
		_active_combat_eye = weakref(self)
		_start_scan(CombatState.ALERT_SEARCH, 4)


func on_combat_exit() -> void:
	if _get_active_combat_eye() == self:
		_active_combat_eye = null
	remove_from_group("eye_behavior")
	_combat_enabled = false
	store_eye_cannon()


func _start_guard_line() -> void:
	_pick_nearest_exo()
	if not is_instance_valid(_guarded_exo):
		_start_scan(CombatState.GUARD_SCAN, 2)
		return
	var angle: float = randf() * TAU
	var radius: float = _guard_radius * randf_range(0.72, 1.0)
	var target := _guarded_exo.global_position + Vector3(
		cos(angle) * radius,
		randf_range(-_altitude_range, _altitude_range),
		sin(angle) * radius
	)
	_start_line(target, CombatState.GUARD_SCAN, _guard_speed_multiplier)


func _start_attack_line() -> void:
	if not is_instance_valid(_combat_player):
		_start_return_line()
		return
	var away := _combat_host.global_position - _combat_player.global_position
	if away.length_squared() < 0.01:
		away = _combat_host.global_transform.basis.z
	away = away.normalized()
	var flank := away.cross(Vector3.UP).normalized() * (1.0 if randf() > 0.5 else -1.0)
	var target := _combat_player.global_position + (away * 0.78 + flank * 0.55).normalized() * _shooting_distance
	_start_line(target, CombatState.ATTACK_SCAN, _fast_speed_multiplier)


func _start_return_line() -> void:
	_pick_nearest_exo()
	if not is_instance_valid(_guarded_exo):
		_start_scan(CombatState.RETURN_SCAN, 2)
		return
	var away := _combat_host.global_position - _guarded_exo.global_position
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
	away = away.normalized()
	var target := _guarded_exo.global_position + away * (_guard_radius * 0.78)
	target.y += randf_range(-_altitude_range, _altitude_range)
	_start_line(target, CombatState.RETURN_SCAN, _fast_speed_multiplier)


func _start_line(target: Vector3, next_state: CombatState, speed_multiplier: float) -> void:
	_segment_start = _combat_host.global_position
	_segment_target = Vector3(
		clampf(target.x, -128.0, 128.0),
		clampf(target.y, 8.0, 138.0),
		clampf(target.z, -128.0, 128.0)
	)
	_segment_elapsed = 0.0
	var host_speed: float = maxf(float(_combat_host.get("speed")), 1.0)
	_segment_duration = clampf(_segment_start.distance_to(_segment_target) / (host_speed * maxf(speed_multiplier, 0.1)), 0.18, 1.8)
	_segment_next_state = next_state
	if next_state == CombatState.GUARD_SCAN:
		_combat_state = CombatState.GUARD_LINE
	elif next_state == CombatState.ATTACK_SCAN:
		_combat_state = CombatState.ATTACK_LINE
	else:
		_combat_state = CombatState.RETURN_LINE


func _update_line(delta: float) -> void:
	_segment_elapsed = minf(_segment_elapsed + delta, _segment_duration)
	var ratio: float = clampf(_segment_elapsed / maxf(_segment_duration, 0.001), 0.0, 1.0)
	var eased: float = smoothstep(0.0, 1.0, ratio)
	var desired_position: Vector3 = _segment_start.lerp(_segment_target, eased)
	var velocity: Vector3 = (desired_position - _combat_host.global_position) / maxf(delta, 0.001)
	_set_host_velocity(velocity)
	_combat_host.call("_move_enemy", delta)
	_combat_host.call("_enforce_player_clearance")

	var look_direction := velocity
	if _combat_state == CombatState.ATTACK_LINE and is_instance_valid(_combat_player):
		look_direction = _combat_player.global_position - _combat_host.global_position
	elif (_combat_state == CombatState.GUARD_LINE or _combat_state == CombatState.RETURN_LINE) and is_instance_valid(_guarded_exo):
		look_direction = _guarded_exo.global_position - _combat_host.global_position
	_orient_host(look_direction, delta, 12.0)

	if ratio >= 1.0:
		_set_host_velocity(Vector3.ZERO)
		if _segment_next_state == CombatState.GUARD_SCAN:
			_start_scan(CombatState.GUARD_SCAN, 2)
		elif _segment_next_state == CombatState.ATTACK_SCAN:
			_start_scan(CombatState.ATTACK_SCAN, 3)
		else:
			_start_scan(CombatState.RETURN_SCAN, 2)


func _start_scan(state: CombatState, steps: int) -> void:
	_combat_state = state
	_scan_steps_remaining = maxi(steps, 1)
	_scan_timer = 0.0
	_set_host_velocity(Vector3.ZERO)
	_pick_scan_direction()


func _update_scan(delta: float) -> void:
	_set_host_velocity(Vector3.ZERO)
	_combat_host.call("_enforce_player_clearance")
	var turn_rate := 24.0 if _combat_state == CombatState.ALERT_SEARCH or _combat_state == CombatState.ATTACK_SCAN else 12.0
	_orient_host(_scan_direction, delta, turn_rate)
	_scan_timer -= delta
	if _scan_timer > 0.0:
		return

	var octopus_target := _combat_host.call("get_octopus_target") as Node3D
	if octopus_target != null:
		_start_deploy_fire(_combat_host.global_position.distance_to(octopus_target.global_position), true)
		return

	_scan_steps_remaining -= 1
	if _scan_steps_remaining > 0:
		_pick_scan_direction()
		return

	match _combat_state:
		CombatState.GUARD_SCAN:
			if is_instance_valid(_combat_player) and _combat_host.global_position.distance_to(_combat_player.global_position) < 175.0 and randf() < 0.65:
				_start_scan(CombatState.ALERT_SEARCH, 2)
			else:
				_start_guard_line()
		CombatState.ALERT_SEARCH:
			_start_attack_line()
		CombatState.ATTACK_SCAN:
			var player_distance: float = _combat_host.global_position.distance_to(_combat_player.global_position)
			if absf(player_distance - _shooting_distance) > 1.5:
				_start_attack_line()
			else:
				_start_deploy_fire(player_distance)
		CombatState.RETURN_SCAN:
			if _get_active_combat_eye() == self:
				_active_combat_eye = null
			_start_guard_line()


func _pick_scan_direction() -> void:
	var frantic := _combat_state == CombatState.ALERT_SEARCH or _combat_state == CombatState.ATTACK_SCAN
	var use_player := frantic and _scan_steps_remaining == 1
	if use_player and is_instance_valid(_combat_player):
		_scan_direction = (_combat_player.global_position - _combat_host.global_position).normalized()
	elif not frantic and is_instance_valid(_guarded_exo) and randf() < 0.62:
		_scan_direction = (_guarded_exo.global_position - _combat_host.global_position).normalized()
	elif not frantic and is_instance_valid(_combat_player) and randf() < 0.18:
		_scan_direction = (_combat_player.global_position - _combat_host.global_position).normalized()
	else:
		_scan_direction = Vector3(randf_range(-1.0, 1.0), randf_range(-0.65, 0.65), randf_range(-1.0, 1.0)).normalized()
	if _scan_direction.length_squared() < 0.01:
		_scan_direction = -_combat_host.global_transform.basis.z.normalized()

	if frantic:
		_scan_timer = _search_step_duration
		eye_focus(true, 45.0, randf_range(70.0, 350.0), randf_range(1.5, 2.2))
	else:
		_scan_timer = _guard_pause * 0.5
		eye_focus(true, 65.0, randf_range(25.0, 150.0), randf_range(0.9, 1.25))


func _start_deploy_fire(distance: float, octopus_only: bool = false) -> void:
	_combat_state = CombatState.DEPLOY_FIRE
	_fire_started = false
	_fire_hold_timer = _attack_focus_hold
	_octopus_only_fire = octopus_only
	eye_focus(true, distance, 340.0, 1.8)
	deploy_eye_cannon()


func _update_deploy_fire(delta: float) -> void:
	var octopus_target := _combat_host.call("get_octopus_target") as Node3D
	if _octopus_only_fire and octopus_target == null:
		_combat_host.set("_burst_shots_remaining", 0)
		_finish_deploy_fire()
		return
	_focus_target = octopus_target if octopus_target != null else _combat_player
	_orient_host(_focus_target.global_position - _combat_host.global_position, delta, 16.0)
	deploy_eye_cannon()
	if not is_eye_cannon_ready():
		return
	if _fire_hold_timer > 0.0:
		_fire_hold_timer -= delta
		return
	if not _fire_started:
		var distance: float = _combat_host.global_position.distance_to(_focus_target.global_position)
		_combat_host.call("_execute_attack_volley", distance)
		_fire_started = true
		return
	_combat_host.call("_update_attack_burst", delta)
	var remaining: int = int(_combat_host.get("_burst_shots_remaining"))
	if remaining <= 0:
		_finish_deploy_fire()


func _finish_deploy_fire() -> void:
	_focus_target = _combat_player
	store_eye_cannon()
	_start_return_line()


func _pick_nearest_exo() -> void:
	_guarded_exo = null
	if not is_instance_valid(_combat_host):
		return
	var nearest_distance := INF
	for candidate in get_tree().get_nodes_in_group("exo"):
		if not (candidate is Node3D) or candidate.is_queued_for_deletion():
			continue
		var exo := candidate as Node3D
		var distance: float = _combat_host.global_position.distance_squared_to(exo.global_position)
		if distance < nearest_distance:
			nearest_distance = distance
			_guarded_exo = exo


func _orient_host(direction: Vector3, delta: float, turn_rate: float) -> void:
	if not is_instance_valid(_combat_host) or direction.length_squared() < 0.01:
		return
	var forward := direction.normalized()
	var target_basis := Transform3D().looking_at(forward, _get_safe_up(forward)).basis
	var saved_scale := _combat_host.scale
	_combat_host.global_transform.basis = _combat_host.global_transform.basis.orthonormalized().slerp(target_basis, clampf(turn_rate * delta, 0.0, 1.0))
	_combat_host.scale = saved_scale


func _get_safe_up(forward: Vector3) -> Vector3:
	var safe_up := Vector3.UP - forward * Vector3.UP.dot(forward)
	if safe_up.length_squared() < 0.0001:
		safe_up = Vector3.FORWARD - forward * Vector3.FORWARD.dot(forward)
	if safe_up.length_squared() < 0.0001:
		safe_up = Vector3.RIGHT - forward * Vector3.RIGHT.dot(forward)
	return safe_up.normalized()


func _set_host_velocity(velocity: Vector3) -> void:
	if is_instance_valid(_combat_host):
		_combat_host.set("_vel", velocity)


func _update_combat_audio(delta: float) -> void:
	var rotor := _combat_host.get("_rotor_audio") as AudioStreamPlayer3D
	if not is_instance_valid(rotor):
		return
	var velocity: Vector3 = _combat_host.get("_vel") as Vector3
	var host_speed: float = maxf(float(_combat_host.get("speed")), 1.0)
	var speed_ratio: float = clampf(velocity.length() / host_speed, 0.0, 2.5)
	rotor.pitch_scale = lerpf(rotor.pitch_scale, 0.98 + speed_ratio * 0.18, clampf(delta * 6.0, 0.0, 1.0))


func _get_active_combat_eye() -> Node:
	if _active_combat_eye == null:
		return null
	var active := _active_combat_eye.get_ref() as Node
	if not is_instance_valid(active):
		_active_combat_eye = null
		return null
	return active


func deploy_eye_cannon() -> void:
	if not is_instance_valid(_eye_cannon) or _cannon_deployed or _cannon_transitioning:
		return
	_kill_cannon_tweens()
	_cannon_transitioning = true
	SFX.play("eye_cannon_deploy", -7.0, 0.04)
	_cannon_motion_tween = create_tween().set_parallel(true)
	_cannon_motion_tween.tween_property(_eye_cannon, "position", cannon_deployed_position, cannon_deploy_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_cannon_motion_tween.tween_property(_eye_cannon, "rotation", Vector3.ZERO, cannon_deploy_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_cannon_motion_tween.chain().tween_callback(func() -> void:
		_cannon_transitioning = false
		_cannon_deployed = true
	)


func store_eye_cannon() -> void:
	if not is_instance_valid(_eye_cannon):
		return
	_kill_cannon_tweens()
	_cannon_deployed = false
	_cannon_transitioning = true
	_cannon_motion_tween = create_tween().set_parallel(true)
	_cannon_motion_tween.tween_property(_eye_cannon, "position", _cannon_stored_position, cannon_store_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_cannon_motion_tween.tween_property(_eye_cannon, "rotation", _cannon_stored_rotation, cannon_store_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_cannon_motion_tween.chain().tween_callback(func() -> void:
		_cannon_transitioning = false
	)


func is_eye_cannon_ready() -> bool:
	return is_instance_valid(_eye_cannon) and _cannon_deployed and not _cannon_transitioning


func eye_cannon_recoil() -> void:
	if not is_eye_cannon_ready():
		return
	if is_instance_valid(_cannon_recoil_tween):
		_cannon_recoil_tween.kill()
	_eye_cannon.position = cannon_deployed_position + Vector3(0.0, 0.0, cannon_recoil_distance)
	_cannon_recoil_tween = create_tween()
	_cannon_recoil_tween.tween_property(_eye_cannon, "position", cannon_deployed_position, cannon_recoil_duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _kill_cannon_tweens() -> void:
	if is_instance_valid(_cannon_motion_tween):
		_cannon_motion_tween.kill()
	if is_instance_valid(_cannon_recoil_tween):
		_cannon_recoil_tween.kill()
	_cannon_motion_tween = null
	_cannon_recoil_tween = null


func _update_cannon_aim(delta: float) -> void:
	if not is_instance_valid(_eye_cannon) or not is_instance_valid(_focus_target):
		return
	var target_local: Vector3 = to_local(_focus_target.global_position)
	var local_direction: Vector3 = (target_local - _eye_cannon.position).normalized()
	if local_direction.length_squared() < 0.01:
		return
	var limit_rad: float = deg_to_rad(cannon_pivot_limit_degrees)
	var target_pitch: float = clampf(asin(clampf(local_direction.y, -1.0, 1.0)), -limit_rad, limit_rad)
	var target_yaw: float = clampf(atan2(-local_direction.x, -local_direction.z), -limit_rad, limit_rad)
	var max_step: float = deg_to_rad(cannon_pivot_speed_degrees) * delta
	_eye_cannon.rotation.x = move_toward(_eye_cannon.rotation.x, target_pitch, max_step)
	_eye_cannon.rotation.y = move_toward(_eye_cannon.rotation.y, target_yaw, max_step)
	_eye_cannon.rotation.z = 0.0


func _set_lens_angle(angle_rad: float) -> void:
	_lens_angle = clampf(angle_rad, 0.0, TAU)
	var ratio := _lens_angle / TAU
	if is_instance_valid(_eye_gun):
		_eye_gun.rotation.z = _gun_zero_rotation_z + _lens_angle
	if is_instance_valid(_pupil):
		_pupil.position.z = _pupil_lens_offset_z + lerpf(pupil_max_z, pupil_min_z, ratio)


func eye_focus(enabled: bool = true, target_distance: float = 65.0, custom_deg: float = -1.0, speed_mult: float = 1.0) -> void:
	_is_focused = enabled
	if not is_node_ready() or not is_instance_valid(_eye_gun) or not is_instance_valid(_pupil):
		return
	if is_instance_valid(_focus_tween):
		_focus_tween.kill()

	var target_angle := 0.0
	if enabled:
		if custom_deg >= 0.0:
			target_angle = deg_to_rad(clampf(custom_deg, 10.0, 360.0))
		else:
			var close_t := 1.0 - clampf((target_distance - 20.0) / 100.0, 0.0, 1.0)
			var deg := lerpf(25.0, 360.0, close_t)
			if absf(deg_to_rad(deg) - _lens_angle) < deg_to_rad(12.0):
				deg = clampf(deg + (45.0 if deg < 300.0 else -65.0), 10.0, 360.0)
			target_angle = deg_to_rad(deg)

	var delta_angle := target_angle - _lens_angle
	var travel_frac := absf(delta_angle) / TAU
	var duration := clampf(lerpf(0.14, 0.68, travel_frac) / maxf(speed_mult, 0.25), 0.10, 0.95)
	var start_angle := _lens_angle
	var avg_ang_speed := absf(delta_angle) / maxf(duration, 0.01)
	if travel_frac > 0.02 and is_inside_tree() and is_instance_valid(_whir_player) and _whir_player.stream != null:
		var init_rpm := clampf((avg_ang_speed - 1.5) / 14.0, 0.0, 1.0)
		_whir_player.pitch_scale = lerpf(0.72, 1.45, init_rpm)
		_whir_player.volume_db = lerpf(-18.0, -9.0, init_rpm)
		_whir_player.play()

	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		var prev_angle := _lens_angle
		_set_lens_angle(lerpf(start_angle, target_angle, t))
		if is_instance_valid(_whir_player) and _whir_player.playing:
			var dt := maxf(get_process_delta_time(), 0.001)
			var inst_ang_speed := absf(_lens_angle - prev_angle) / dt
			var rpm := clampf((inst_ang_speed - 1.0) / 18.0, 0.0, 1.0)
			_whir_player.pitch_scale = lerpf(0.68, 1.55, rpm)
			_whir_player.volume_db = lerpf(-20.0, -8.5, rpm)
	, 0.0, 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_focus_tween.tween_callback(func() -> void:
		if is_instance_valid(_whir_player) and _whir_player.playing:
			_whir_player.stop()
	)


func _init_eye_audio() -> void:
	if not is_instance_valid(SFX):
		return
	var hum_stream := SFX.get_stream("eye_hum")
	if hum_stream != null:
		_hum_player = AudioStreamPlayer.new()
		_hum_player.bus = &"SFX"
		_hum_player.stream = hum_stream
		_hum_player.volume_db = -32.0
		add_child(_hum_player)
		_hum_player.play()

	var whir_stream := SFX.get_stream("eye_lens_whir")
	if whir_stream != null:
		_whir_player = AudioStreamPlayer.new()
		_whir_player.bus = &"SFX"
		_whir_player.stream = whir_stream
		_whir_player.volume_db = -14.0
		add_child(_whir_player)


func _update_eye_motor_audio(normalized_speed: float, delta: float) -> void:
	var is_moving := normalized_speed > 2.2
	if is_moving != _was_moving:
		_was_moving = is_moving
		if is_inside_tree():
			var ref_spd := normalized_speed if is_moving else _prev_spd
			var spd_t := clampf((ref_spd - 2.0) / 16.0, 0.0, 1.0)
			var click_stream := SFX.get_stream("eye_click")
			if click_stream != null:
				var player := AudioStreamPlayer.new()
				player.bus = &"SFX"
				player.stream = click_stream
				player.pitch_scale = lerpf(0.78, 1.38, spd_t)
				player.volume_db = lerpf(-16.0, -6.5, spd_t)
				add_child(player)
				player.play()
				player.finished.connect(player.queue_free)
	_prev_spd = normalized_speed

	if not is_instance_valid(_hum_player):
		return
	if not _hum_player.playing:
		_hum_player.play()
	var target_pitch := lerpf(0.85, 1.55, _heat)
	var target_vol := lerpf(-26.0, -11.0, _heat)
	_hum_player.pitch_scale = lerpf(_hum_player.pitch_scale, target_pitch, clampf(delta * 10.0, 0.0, 1.0))
	_hum_player.volume_db = lerpf(_hum_player.volume_db, target_vol, clampf(delta * 10.0, 0.0, 1.0))


func set_focused(enabled: bool) -> void:
	eye_focus(enabled)


func set_focus_target(target: Node3D) -> void:
	_focus_target = target
	_distance_focus_reference = -1.0
