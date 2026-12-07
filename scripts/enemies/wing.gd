class_name WingVisual
extends Node3D

@export_group("Wing Thrusters & Bank")
@export var idle_exhaust_color: Color = Color("#661124")
@export var boost_exhaust_color: Color = Color("#ff2a55")

@export var max_roll_bank_deg: float = 34.0
@export var max_pitch_tilt_deg: float = 12.0
@export var max_turn_rate_deg: float = 65.0

var _exhaust_mats: Array[StandardMaterial3D] = []
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _smooth_fwd: Vector3 = Vector3.ZERO
var _throttle: float = 0.0
var align_to_velocity: bool = false
var _bank_roll: float = 0.0
var _pitch_tilt: float = 0.0
var _roll_override: float = 0.0

var _hum_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0
var _bank_boost: float = 0.0

enum CombatState { PATROL, PIVOT, APPROACH, FIRE, EVADE }

var _combat_host: Node3D = null
var _combat_player: Node3D = null
var _combat_enabled: bool = false
var _combat_state: CombatState = CombatState.PATROL
var _patrol_radius: float = 120.0
var _altitude_offset: float = 0.0
var _attack_cooldown: float = 3.0
var _state_timer: float = 0.0
var _approach_origin: Vector3 = Vector3.ZERO
var _approach_distance: float = 14.0
var _post_attack_evasion_duration: float = 1.1
var _burst_started: bool = false
var _evade_direction: Vector3 = Vector3.ZERO

func _ready() -> void:
	_collect_exhaust_materials(self)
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

	for mat in _exhaust_mats:
		if is_instance_valid(mat):
			mat.albedo_color = idle_exhaust_color.lerp(boost_exhaust_color, _throttle)
			mat.emission_energy_multiplier = lerpf(0.6, 3.6, _throttle)

	var target_roll := clampf(-local_vel.x * 0.028, -1.0, 1.0) * deg_to_rad(max_roll_bank_deg)
	var target_pitch := clampf(local_vel.y * 0.015, -1.0, 1.0) * deg_to_rad(max_pitch_tilt_deg)
	_bank_roll = lerpf(_bank_roll, target_roll, clampf(delta * 8.5, 0.0, 1.0))
	_pitch_tilt = lerpf(_pitch_tilt, target_pitch, clampf(delta * 8.5, 0.0, 1.0))

	for child in get_children():
		if child is Node3D and child.name != "Muzzle":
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


func setup_combat(host: Node3D, player: Node3D) -> void:
	_combat_host = host
	_combat_player = player
	var profile: Dictionary = GameData.get_enemy_profile("wing")
	_patrol_radius = float(profile.get("patrol_radius", 120.0))
	_approach_distance = float(profile.get("approach_distance", 14.0))
	_post_attack_evasion_duration = float(profile.get("post_attack_evasion_duration", 1.1))
	var volley_interval: float = float(_combat_host.get("_volley_interval"))
	_altitude_offset = randf_range(-12.0, 18.0)
	_attack_cooldown = randf_range(volley_interval * 0.7, volley_interval * 1.3)
	_combat_state = CombatState.PATROL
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

	var to_player: Vector3 = _combat_player.global_position - _combat_host.global_position
	var dist: float = to_player.length()
	var dir_to_player: Vector3 = to_player / dist if dist >= 0.01 else -_combat_host.global_transform.basis.z.normalized()
	var vel: Vector3 = _combat_host.get("_vel") as Vector3
	var prev_vel := vel
	var host_speed: float = float(_combat_host.get("speed"))
	var steering: float = float(_combat_host.get("steering_response"))
	var strafe_sign: float = float(_combat_host.get("_strafe_sign"))

	match _combat_state:
		CombatState.PATROL:
			_attack_cooldown -= delta
			var flat_to_player := Vector3(to_player.x, 0.0, to_player.z)
			var flat_dist := flat_to_player.length()
			var inward := flat_to_player.normalized() if flat_dist > 0.1 else -_combat_host.global_transform.basis.z
			var tangent := Vector3(-inward.z, 0.0, inward.x) * strafe_sign
			var radial_correction := clampf((flat_dist - _patrol_radius) / 42.0, -0.55, 0.55)
			var target_y := clampf(_combat_player.global_position.y + _altitude_offset, 12.0, 136.0)
			var vertical_correction := clampf((target_y - _combat_host.global_position.y) / 38.0, -0.3, 0.3)
			var patrol_direction := (tangent + inward * radial_correction + Vector3.UP * vertical_correction).normalized()
			var avoid_steer: Vector3 = _combat_host.call("_get_universal_avoidance")
			var patrol_velocity: Vector3 = _combat_host.call("_apply_player_avoidance", patrol_direction * host_speed + avoid_steer, dir_to_player, dist)
			vel = vel.lerp(patrol_velocity, clampf(delta * steering, 0.0, 1.0))
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, vel, prev_vel, false)
			if _attack_cooldown <= 0.0:
				_combat_state = CombatState.PIVOT
				_state_timer = 0.55

		CombatState.PIVOT:
			_state_timer -= delta
			var pivot_velocity: Vector3 = _combat_host.call("_apply_player_avoidance", Vector3.ZERO, dir_to_player, dist)
			if pivot_velocity.length_squared() > 0.01:
				vel = vel.lerp(pivot_velocity, clampf(delta * steering, 0.0, 1.0))
			else:
				vel = vel.move_toward(Vector3.ZERO, host_speed * 3.0 * delta)
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, to_player, prev_vel, true)
			if _state_timer <= 0.0 or vel.length() <= 2.0:
				_combat_state = CombatState.APPROACH
				_approach_origin = _combat_host.global_position

		CombatState.APPROACH:
			var approach_velocity: Vector3 = _combat_host.call("_apply_player_avoidance", dir_to_player * host_speed * 1.15, dir_to_player, dist)
			vel = vel.lerp(approach_velocity, clampf(delta * steering * 1.8, 0.0, 1.0))
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, to_player, prev_vel, true)
			if dist <= 46.0 or _combat_host.global_position.distance_to(_approach_origin) >= maxf(_approach_distance, 55.0):
				_combat_state = CombatState.FIRE
				_burst_started = false

		CombatState.FIRE:
			var fire_velocity: Vector3 = _combat_host.call("_apply_player_avoidance", Vector3.ZERO, dir_to_player, dist)
			if fire_velocity.length_squared() > 0.01:
				vel = vel.lerp(fire_velocity, clampf(delta * steering, 0.0, 1.0))
			else:
				vel = vel.move_toward(Vector3.ZERO, host_speed * 3.4 * delta)
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, to_player, prev_vel, true)
			if not _burst_started and vel.length() <= maxf(2.0, host_speed * 0.08):
				_combat_host.call("_execute_attack_volley", dist)
				_burst_started = true
			if _burst_started and int(_combat_host.get("_burst_shots_remaining")) <= 0:
				var away := -dir_to_player
				var side := dir_to_player.cross(Vector3.UP).normalized()
				if side.length_squared() < 0.01:
					side = Vector3.RIGHT
				_evade_direction = (away * 0.78 + side * strafe_sign + Vector3.UP * 0.18).normalized()
				_combat_state = CombatState.EVADE
				_state_timer = _post_attack_evasion_duration
				wing_bank(strafe_sign, true)

		CombatState.EVADE:
			_state_timer -= delta
			var evade_velocity: Vector3 = _combat_host.call("_apply_player_avoidance", _evade_direction * host_speed, dir_to_player, dist)
			vel = vel.lerp(evade_velocity, clampf(delta * steering * 1.4, 0.0, 1.0))
			_combat_host.set("_vel", vel)
			_combat_host.call("_move_enemy", delta)
			_apply_wing_orientation(delta, vel, prev_vel, false, strafe_sign * 1.15)
			if _state_timer <= 0.0:
				_combat_host.set("_strafe_sign", -strafe_sign)
				_combat_state = CombatState.PATROL
				_attack_cooldown = float(_combat_host.get("_volley_interval"))

	_combat_host.call("_enforce_player_clearance")
	var rotor := _combat_host.get("_rotor_audio") as AudioStreamPlayer3D
	if is_instance_valid(rotor):
		var spd_ratio := clampf((_combat_host.get("_vel") as Vector3).length() / maxf(host_speed, 1.0), 0.0, 1.3)
		rotor.pitch_scale = lerpf(rotor.pitch_scale, 0.94 + spd_ratio * 0.16, clampf(delta * 5.0, 0.0, 1.0))
	_combat_host.call("_clamp_to_arena")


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
		var bank_angle := clampf(turn_amount * 18.0, -0.8, 0.8)
		target_basis *= Basis(Vector3.FORWARD, bank_angle)
	var saved_scale := _combat_host.scale
	var orientation_rate := 3.4 if aiming else 2.6
	_combat_host.global_transform.basis = _combat_host.global_transform.basis.orthonormalized().slerp(target_basis, clampf(orientation_rate * delta, 0.0, 1.0))
	_combat_host.scale = saved_scale


func on_host_hit(_impact_from: Vector3) -> void:
	if not _combat_enabled:
		return
	var strafe_sign: float = float(_combat_host.get("_strafe_sign"))
	wing_bank(strafe_sign, false)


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
