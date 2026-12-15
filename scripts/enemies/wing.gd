class_name WingVisual
extends Node3D

@export_group("Wing Thrusters & Bank")
@export var idle_exhaust_color: Color = Color("#661124")
@export var boost_exhaust_color: Color = Color("#ff2a55")

@export var max_roll_bank_deg: float = 34.0
@export var max_pitch_tilt_deg: float = 12.0
@export var max_turn_rate_deg: float = 65.0

var _exhaust_mats: Array[StandardMaterial3D] = []
var _exhaust_center: Node3D = null
var _exhaust_left: Node3D = null
var _exhaust_right: Node3D = null
var _exhaust_base_scales: Dictionary = {}
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _smooth_fwd: Vector3 = Vector3.ZERO

var _throttle: float = 0.0
var _lateral_thrust: float = 0.0
var _vertical_thrust: float = 0.0

var align_to_velocity: bool = false
var _bank_roll: float = 0.0
var _pitch_tilt: float = 0.0
var _roll_override: float = 0.0

var _hum_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0
var _bank_boost: float = 0.0

enum CombatState { STALK, LOCK_FIRE, SWEEP_EVADE }

var _combat_host: Node3D = null
var _combat_player: Node3D = null
var _combat_enabled: bool = false
var _combat_state: CombatState = CombatState.STALK
var _patrol_radius: float = 120.0
var _altitude_offset: float = 0.0
var _attack_cooldown: float = 3.0
var _state_timer: float = 0.0
var _dodge_cooldown: float = 0.0
var _dodge_dir: Vector3 = Vector3.ZERO
var _dodge_sign: float = 1.0
var _shots_fired_in_pass: int = 0
var _aim_threat_timer: float = 0.0


func _ready() -> void:
	_collect_exhaust_materials(self)
	_exhaust_center = get_node_or_null("Exhaust/Center") as Node3D
	_exhaust_left = get_node_or_null("Exhaust/Left") as Node3D
	_exhaust_right = get_node_or_null("Exhaust/Right") as Node3D
	for ex in [_exhaust_center, _exhaust_left, _exhaust_right]:
		if is_instance_valid(ex):
			_exhaust_base_scales[ex] = ex.scale
	if is_instance_valid(SFX):
		var stream := SFX.get_stream("wing_hum")
		if stream != null:
			_base_pitch = randf_range(0.96, 1.04)
			_hum_player = AudioStreamPlayer.new()
			_hum_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
			_hum_player.stream = stream
			_hum_player.pitch_scale = _base_pitch
			_hum_player.volume_db = -13.0
			add_child(_hum_player)
			_hum_player.play(randf())


func _collect_exhaust_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for s in range(mi.mesh.get_surface_count() if mi.mesh != null else 0):
			var orig := mi.mesh.surface_get_material(s)
			var mat_name := orig.resource_name.to_lower() if orig != null else ""
			if "exhaust" in mat_name or "thruster" in mat_name:
				var base := orig if orig is StandardMaterial3D else StandardMaterial3D.new()
				var dup := base.duplicate() as StandardMaterial3D
				dup.albedo_color = idle_exhaust_color
				dup.emission_enabled = true
				dup.emission = boost_exhaust_color
				dup.emission_energy_multiplier = 0.6
				mi.set_surface_override_material(s, dup)
				_exhaust_mats.append(dup)
	for child in node.get_children():
		_collect_exhaust_materials(child)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	var local_vel := Vector3.ZERO
	var speed_norm := 0.0
	if _has_prev_pos:
		var scale_x := maxf(global_transform.basis.get_scale().x, 0.001)
		var world_vel := (global_position - _prev_pos) / delta
		speed_norm = world_vel.length() / scale_x
		if align_to_velocity and world_vel.length_squared() > 0.0004:
			var raw_fwd := world_vel.normalized()
			if absf(raw_fwd.dot(Vector3.UP)) < 0.995:
				var target_basis := Transform3D().looking_at(raw_fwd, Vector3.UP).basis
				var cur_rot := global_transform.basis.orthonormalized()
				var angle_diff := cur_rot.get_rotation_quaternion().angle_to(target_basis.get_rotation_quaternion())
				var max_step := deg_to_rad(max_turn_rate_deg) * delta
				var weight := 1.0 if angle_diff <= 0.0001 else minf(1.0, max_step / angle_diff)
				var s := scale
				global_transform.basis = cur_rot.slerp(target_basis, weight)
				scale = s
		local_vel = (global_transform.basis.orthonormalized().inverse() * world_vel) / scale_x
	_prev_pos = global_position
	_has_prev_pos = true

	var target_throttle := clampf((speed_norm - 2.0) / 18.0, 0.0, 1.0)
	_throttle = lerpf(_throttle, target_throttle, clampf(delta * 9.0, 0.0, 1.0))
	var target_lat := clampf(local_vel.x / 22.0, -1.0, 1.0)
	_lateral_thrust = lerpf(_lateral_thrust, target_lat, clampf(delta * 12.0, 0.0, 1.0))
	var target_vert := clampf(local_vel.y / 14.0, -1.0, 1.0)
	_vertical_thrust = lerpf(_vertical_thrust, target_vert, clampf(delta * 12.0, 0.0, 1.0))

	for mat in _exhaust_mats:
		if is_instance_valid(mat):
			mat.albedo_color = idle_exhaust_color.lerp(boost_exhaust_color, _throttle)
			mat.emission_energy_multiplier = lerpf(0.6, 3.6, _throttle)

	_update_exhaust_plumes()

	var target_roll := clampf(-local_vel.x * 0.032, -1.0, 1.0) * deg_to_rad(max_roll_bank_deg)
	var target_pitch := clampf(local_vel.y * 0.015, -1.0, 1.0) * deg_to_rad(max_pitch_tilt_deg)
	_bank_roll = lerpf(_bank_roll, target_roll, clampf(delta * 8.5, 0.0, 1.0))
	_pitch_tilt = lerpf(_pitch_tilt, target_pitch, clampf(delta * 8.5, 0.0, 1.0))

	for child in get_children():
		if child is Node3D and child.name != "Muzzle" and child.name != "Exhaust":
			var c3d := child as Node3D
			c3d.rotation.x = _pitch_tilt
			c3d.rotation.z = _bank_roll + _roll_override

	_bank_boost = move_toward(_bank_boost, 0.0, delta * 2.0)
	if is_instance_valid(_hum_player):
		if not _hum_player.playing:
			_hum_player.play(randf())
		var energy := clampf(_throttle + _bank_boost * 0.4, 0.0, 1.3)
		var target_audio_pitch := _base_pitch * lerpf(0.90, 1.24, energy)
		var target_vol := lerpf(-13.0, -6.5, energy)
		_hum_player.pitch_scale = lerpf(_hum_player.pitch_scale, target_audio_pitch, clampf(delta * 7.0, 0.0, 1.0))
		_hum_player.volume_db = lerpf(_hum_player.volume_db, target_vol, clampf(delta * 7.0, 0.0, 1.0))


func _update_exhaust_plumes() -> void:
	# Moving right (+local_vel.x) fires the Left thruster; moving left fires the Right thruster
	var left_boost := clampf(-_lateral_thrust * 1.4, 0.0, 1.35)
	var right_boost := clampf(_lateral_thrust * 1.4, 0.0, 1.35)
	var center_boost := _throttle + _bank_boost * 0.5

	if is_instance_valid(_exhaust_center) and _exhaust_base_scales.has(_exhaust_center):
		var bs: Vector3 = _exhaust_base_scales[_exhaust_center]
		_exhaust_center.scale = Vector3(bs.x * lerpf(0.85, 1.25, center_boost), bs.y * lerpf(0.85, 1.25, center_boost), bs.z * lerpf(0.6, 1.65, center_boost))
	var lift_boost := absf(_vertical_thrust) * 1.45
	if is_instance_valid(_exhaust_left) and _exhaust_base_scales.has(_exhaust_left):
		var bs: Vector3 = _exhaust_base_scales[_exhaust_left]
		var flare := clampf(left_boost + lift_boost, 0.0, 1.5)
		var lvl := clampf(0.35 + center_boost * 0.45 + flare, 0.25, 2.4)
		_exhaust_left.scale = Vector3(bs.x * lerpf(0.8, 1.45, flare), bs.y * lerpf(0.8, 1.45, flare), bs.z * lvl)
	if is_instance_valid(_exhaust_right) and _exhaust_base_scales.has(_exhaust_right):
		var bs: Vector3 = _exhaust_base_scales[_exhaust_right]
		var flare := clampf(right_boost + lift_boost, 0.0, 1.5)
		var lvl := clampf(0.35 + center_boost * 0.45 + flare, 0.25, 2.4)
		_exhaust_right.scale = Vector3(bs.x * lerpf(0.8, 1.45, flare), bs.y * lerpf(0.8, 1.45, flare), bs.z * lvl)


func setup_combat(host: Node3D, player: Node3D) -> void:
	_combat_host = host
	_combat_player = player
	var profile: Dictionary = GameData.get_enemy_profile("wing")
	_patrol_radius = float(profile.get("patrol_radius", 68.0))
	var volley_interval: float = float(_combat_host.get("_volley_interval"))
	_altitude_offset = randf_range(-2.0, 2.0)
	_attack_cooldown = 0.25 if GameData.octo_attack_signaled else randf_range(volley_interval * 0.5, volley_interval * 0.9)
	_combat_state = CombatState.STALK
	_combat_enabled = true


func update_combat(delta: float) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	if not is_instance_valid(_combat_player):
		var scene := get_tree().current_scene
		if is_instance_valid(scene):
			_combat_player = scene.get_node_or_null("PlayerShip") as Node3D
	if not is_instance_valid(_combat_player):
		return

	_dodge_cooldown = maxf(0.0, _dodge_cooldown - delta)
	var to_player: Vector3 = _combat_player.global_position - _combat_host.global_position
	var dist: float = to_player.length()
	var dir_to_player: Vector3 = to_player / dist if dist >= 0.01 else -_combat_host.global_transform.basis.z.normalized()
	var vel: Vector3 = _combat_host.get("_vel") as Vector3
	var prev_vel := vel
	var host_speed: float = float(_combat_host.get("speed"))
	var steering: float = float(_combat_host.get("steering_response"))
	var strafe_sign: float = float(_combat_host.get("_strafe_sign"))
	var avoid_steer: Vector3 = _combat_host.call("_get_universal_avoidance")

	var player_aim := -_combat_player.global_transform.basis.z.normalized()
	var spotted_by_player := dist < 175.0 and player_aim.dot(-dir_to_player) > 0.96
	if _combat_state == CombatState.STALK and _dodge_cooldown <= 0.0 and spotted_by_player:
		_aim_threat_timer += delta
		if _aim_threat_timer >= 0.45:
			_aim_threat_timer = 0.0
			_trigger_rolling_strafe(dir_to_player, strafe_sign, vel)
	else:
		_aim_threat_timer = maxf(0.0, _aim_threat_timer - delta * 2.0)

	var target_alt := clampf(_combat_player.global_position.y + _altitude_offset, 10.0, 138.0)
	var alt_vel_y := clampf((target_alt - _combat_host.global_position.y) * 2.4, -22.0, 22.0)
	var octopus_target := _combat_host.call("get_octopus_target") as Node3D

	match _combat_state:
		CombatState.STALK:
			_attack_cooldown -= delta
			var flank_pos := _get_pack_flank_position()
			var to_flank := flank_pos - _combat_host.global_position
			var flank_dist := to_flank.length()
			var stalk_dir := to_flank.normalized() if flank_dist > 1.0 else dir_to_player.cross(Vector3.UP).normalized() * strafe_sign
			var stalk_speed := host_speed * clampf(flank_dist / 42.0, 0.55, 0.95)
			var raw_stalk := stalk_dir * stalk_speed + avoid_steer
			raw_stalk.y = alt_vel_y
			var desired_vel: Vector3 = _combat_host.call("_apply_player_avoidance", raw_stalk, dir_to_player, dist)
			vel = vel.lerp(desired_vel, clampf(delta * steering, 0.0, 1.0))
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, to_player.lerp(vel, 0.25), prev_vel, false)

			if _attack_cooldown <= 0.0 and (octopus_target != null or (dist >= 75.0 and dist <= 220.0)):
				_combat_state = CombatState.LOCK_FIRE
				_state_timer = 2.1
				_shots_fired_in_pass = 0

		CombatState.LOCK_FIRE:
			_state_timer -= delta
			var side := dir_to_player.cross(Vector3.UP).normalized()
			if side.length_squared() < 0.01:
				side = Vector3.RIGHT
			var hold_radial := clampf((dist - _patrol_radius) / 35.0, -0.75, 0.30)
			var drift_dir := (side * (strafe_sign * 0.85) + dir_to_player * hold_radial).normalized()
			var raw_lock := drift_dir * (host_speed * 0.28) + avoid_steer
			raw_lock.y = alt_vel_y
			var desired_vel: Vector3 = _combat_host.call("_apply_player_avoidance", raw_lock, dir_to_player, dist)
			vel = vel.lerp(desired_vel, clampf(delta * 2.2, 0.0, 1.0))
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)

			_combat_host.call("_update_attack_burst", delta)

			var aim_vec := octopus_target.global_position - _combat_host.global_position if octopus_target != null else _get_lead_aim_vector(dist)
			_apply_wing_orientation(delta, aim_vec, prev_vel, true)

			if _shots_fired_in_pass == 0 and (octopus_target != null or (dist >= 70.0 and dist <= 220.0)):
				var aim_direction := aim_vec.normalized() if octopus_target != null else dir_to_player
				var nose_fwd := -_combat_host.global_transform.basis.z.normalized()
				if nose_fwd.dot(aim_direction) >= 0.89:
					_combat_host.call("_execute_attack_volley", dist)
					_shots_fired_in_pass = 1

			var burst_left := int(_combat_host.get("_burst_shots_remaining"))
			if (_shots_fired_in_pass > 0 and burst_left <= 0) or _state_timer <= 0.0:
				_trigger_rolling_strafe(dir_to_player, strafe_sign, vel)

		CombatState.SWEEP_EVADE:
			_state_timer -= delta
			var arc_t := 1.0 - clampf(_state_timer / 1.65, 0.0, 1.0)
			var tangent := dir_to_player.cross(Vector3.UP).normalized() * _dodge_sign
			if tangent.length_squared() < 0.01:
				tangent = Vector3.RIGHT * _dodge_sign
			var push_out := clampf((_patrol_radius - dist) / 38.0, 0.0, 0.85)
			var sweep_dir := _dodge_dir.lerp((tangent + (-dir_to_player) * push_out).normalized(), arc_t * 0.55).normalized()
			var raw_sweep := sweep_dir * (host_speed * 1.15) + avoid_steer
			raw_sweep.y = alt_vel_y
			var desired_vel: Vector3 = _combat_host.call("_apply_player_avoidance", raw_sweep, dir_to_player, dist)
			vel = vel.lerp(desired_vel, clampf(delta * 1.8, 0.0, 1.0))
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, vel.lerp(to_player, 0.35), prev_vel, false)

			if _state_timer <= 0.0:
				_combat_host.set("_strafe_sign", _dodge_sign)
				_combat_state = CombatState.STALK
				_attack_cooldown = float(_combat_host.get("_volley_interval"))

	_combat_host.call("_enforce_player_clearance")
	var rotor := _combat_host.get("_rotor_audio") as AudioStreamPlayer3D
	if is_instance_valid(rotor):
		var spd_ratio := clampf((_combat_host.get("_vel") as Vector3).length() / maxf(host_speed, 1.0), 0.0, 1.3)
		rotor.pitch_scale = lerpf(rotor.pitch_scale, 0.94 + spd_ratio * 0.16, clampf(delta * 5.0, 0.0, 1.0))
	_combat_host.call("_clamp_to_arena")


func _get_pack_flank_position() -> Vector3:
	var pack_index := 0
	var pack_count := 0
	var my_id := _combat_host.get_instance_id()
	for node in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(node) or str(node.get("enemy_name")) != "WING":
			continue
		if node.get_instance_id() < my_id:
			pack_index += 1
		pack_count += 1
	pack_count = maxi(1, pack_count)

	var player_fwd := -_combat_player.global_transform.basis.z
	player_fwd.y = 0.0
	if player_fwd.length_squared() < 0.01:
		player_fwd = Vector3.FORWARD
	player_fwd = player_fwd.normalized()

	# Fan the pack across a wide front-flank arc (-75 deg .. +75 deg) so you see the hunters glide and shoot
	var spread_t := (float(pack_index) + 0.5) / float(pack_count)
	var base_angle := lerpf(deg_to_rad(-75.0), deg_to_rad(75.0), spread_t)
	var drift := sin(Time.get_ticks_msec() * 0.00045 + float(pack_index) * 1.9) * deg_to_rad(18.0)
	var offset_dir := player_fwd.rotated(Vector3.UP, base_angle + drift)
	var target := _combat_player.global_position + offset_dir * _patrol_radius
	target.y = clampf(_combat_player.global_position.y + _altitude_offset, 10.0, 138.0)
	target.x = clampf(target.x, -124.0, 124.0)
	target.z = clampf(target.z, -124.0, 124.0)
	return target


func _get_lead_aim_vector(dist: float) -> Vector3:
	var target_pos := _combat_player.global_position
	var player_vel_variant = _combat_player.get("velocity")
	if player_vel_variant is Vector3:
		var bolt_speed := maxf(float(_combat_host.get("_projectile_speed")), 1.0)
		var lead_time := clampf(dist / bolt_speed, 0.0, 0.85)
		target_pos += (player_vel_variant as Vector3) * (lead_time * 0.65)
	return target_pos - _combat_host.global_position


func _trigger_rolling_strafe(dir_to_player: Vector3, preferred_sign: float, current_vel: Vector3 = Vector3.ZERO) -> void:
	var side := dir_to_player.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	_dodge_sign = -preferred_sign if randf() < 0.6 else preferred_sign
	var carry := current_vel.normalized() * 0.25 if current_vel.length_squared() > 1.0 else Vector3.ZERO
	_dodge_dir = (carry + side * (_dodge_sign * 0.85) - dir_to_player * 0.45).normalized()
	_combat_state = CombatState.SWEEP_EVADE
	_state_timer = 1.65
	_dodge_cooldown = 3.2
	wing_bank(_dodge_sign, false)


func _apply_wing_orientation(delta: float, look_vector: Vector3, prev_vel: Vector3, aiming: bool, forced_roll: float = 0.0) -> void:
	if not is_instance_valid(_combat_host) or look_vector.length_squared() < 0.01:
		return
	var forward := look_vector.normalized()
	var up_vec: Vector3 = _combat_host.call("_get_horizon_up_for", forward)
	var target_basis := Transform3D().looking_at(forward, up_vec).basis
	var cur_vel: Vector3 = _combat_host.get("_vel") as Vector3
	if absf(forced_roll) > 0.001:
		target_basis *= Basis(Vector3.FORWARD, forced_roll)
	elif not aiming and prev_vel.length_squared() > 0.01 and cur_vel.length_squared() > 0.01:
		var turn_amount := prev_vel.normalized().cross(cur_vel.normalized()).dot(up_vec)
		var bank_angle := clampf(turn_amount * 26.0, -0.95, 0.95)
		target_basis *= Basis(Vector3.FORWARD, bank_angle)
	var saved_scale := _combat_host.scale
	var orientation_rate := 6.5 if aiming else 3.2
	_combat_host.global_transform.basis = _combat_host.global_transform.basis.orthonormalized().slerp(target_basis, clampf(orientation_rate * delta, 0.0, 1.0))
	_combat_host.scale = saved_scale


func on_host_hit(_impact_from: Vector3) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host) or not is_instance_valid(_combat_player):
		return
	if _combat_state == CombatState.SWEEP_EVADE or _dodge_cooldown > 0.0:
		return
	var to_player := _combat_player.global_position - _combat_host.global_position
	var dir_to_player := to_player.normalized() if to_player.length_squared() > 0.01 else -_combat_host.global_transform.basis.z
	var strafe_sign: float = float(_combat_host.get("_strafe_sign"))
	var vel: Vector3 = _combat_host.get("_vel") as Vector3
	_trigger_rolling_strafe(dir_to_player, strafe_sign, vel)


func on_octo_liberated(_octo_pos: Vector3 = Vector3.ZERO) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	_attack_cooldown = 0.0
	if _combat_state == CombatState.STALK:
		_combat_state = CombatState.LOCK_FIRE
		_state_timer = 2.1
		_shots_fired_in_pass = 0


func on_combat_exit() -> void:
	_combat_enabled = false


## Agile swept-wing bank / snap-roll gesture for intro & evasion
func wing_bank(roll_sign: float = 1.0, full_barrel: bool = false) -> void:
	_throttle = 1.0
	_bank_boost = 1.0
	var tw := create_tween()
	if full_barrel:
		tw.tween_property(self, "_roll_override", TAU * roll_sign, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(func() -> void: _roll_override = 0.0)
	else:
		tw.tween_property(self, "_roll_override", deg_to_rad(max_roll_bank_deg * 1.2 * roll_sign), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "_roll_override", 0.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
