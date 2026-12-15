class_name TankVisual
extends Node3D

@export_group("Tank Thruster & Cannon")
@export var idle_glow_color: Color = Color("#3a0d14")
@export var charge_glow_color: Color = Color("#ff4400")

var _center_muzzle_mat: StandardMaterial3D = null
var _charge_tween: Tween = null
var _is_charging: bool = false
var _rumble_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0

var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _move_energy: float = 0.0
var _local_vel_smooth: Vector3 = Vector3.ZERO

var _exhaust_rear_l: Node3D = null
var _exhaust_rear_r: Node3D = null
var _exhaust_front_l: Node3D = null
var _exhaust_front_r: Node3D = null
var _exhaust_base_scales: Dictionary = {}

var _combat_host: Node3D = null
var _combat_player: Node3D = null
var _combat_enabled: bool = false

var _defended_exo: Node3D = null
var _exo_guard_radius: float = 30.0
var _guard_lateral_range: float = 22.0
var _guard_lateral_speed: float = 0.35
var _guard_phase: float = 0.0
var _guard_direction: Vector3 = Vector3.FORWARD
var _guard_side: Vector3 = Vector3.RIGHT
var _departure_distance: float = 12.0
var _departure_target: Vector3 = Vector3.ZERO
var _departure_initialized: bool = false
var _departing: bool = false
var _guard_arrival_distance: float = 8.0

var _engagement_radius: float = 90.0
var _engagement_delay: float = 2.5
var _engagement_timer: float = 0.0
var _has_reached_guard: bool = false
var _engaged: bool = false
var _standoff_distance: float = 82.0
var _hit_strafe_timer: float = 0.0
var _hit_strafe_dir: float = 1.0

var _escort_count: int = 2
var _escort_lateral_distance: float = 42.0
var _escort_forward_offset: float = 8.0
var _escort_vertical_offset: float = 6.0
var _escort_speed_multiplier: float = 0.65
var _escort_claim_interval: float = 0.75
var _escort_claim_timer: float = 0.0
var _escorts: Array[WeakRef] = []

var _missile_cadence: float = 0.0
var _missile_speed: float = 0.0
var _missile_launch_speed_ratio: float = 0.0
var _missile_alignment_retry: float = 0.0
var _missile_damage: int = 0
var _missile_is_homing: bool = false
var _missile_timer: float = 0.0
var _charge_started: bool = false


func _ready() -> void:
	_find_center_muzzle_material(self)
	_exhaust_rear_l = get_node_or_null("Exhaust/Rear/Left") as Node3D
	_exhaust_rear_r = get_node_or_null("Exhaust/Rear/Right") as Node3D
	_exhaust_front_l = get_node_or_null("Exhaust/Front/Left") as Node3D
	_exhaust_front_r = get_node_or_null("Exhaust/Front/Right") as Node3D
	for ex in [_exhaust_rear_l, _exhaust_rear_r, _exhaust_front_l, _exhaust_front_r]:
		if is_instance_valid(ex):
			_exhaust_base_scales[ex] = ex.scale

	if is_instance_valid(SFX):
		var stream := SFX.get_stream("tank_rumble")
		if stream != null:
			_base_pitch = randf_range(0.95, 1.05)
			_rumble_player = AudioStreamPlayer.new()
			_rumble_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
			_rumble_player.stream = stream
			_rumble_player.pitch_scale = _base_pitch
			_rumble_player.volume_db = -10.0
			add_child(_rumble_player)
			_rumble_player.play(randf())


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	var world_vel := (global_position - _prev_pos) / delta if _has_prev_pos else Vector3.ZERO
	_prev_pos = global_position
	_has_prev_pos = true

	var local_vel := global_transform.basis.inverse() * world_vel
	_local_vel_smooth = _local_vel_smooth.lerp(local_vel, clampf(delta * 6.0, 0.0, 1.0))
	_update_tank_exhausts()

	if not is_instance_valid(_rumble_player):
		return
	var speed := world_vel.length()
	var target_energy := clampf((speed - 0.5) / 14.0, 0.0, 1.0)
	_move_energy = lerpf(_move_energy, target_energy, clampf(delta * 5.0, 0.0, 1.0))

	if not _rumble_player.playing:
		_rumble_player.play(randf())
	var charge_spool := 0.25 if _is_charging else 0.0

	var target_pitch := _base_pitch * lerpf(0.82, 1.05, _move_energy + charge_spool)
	var target_vol := lerpf(-8.0, -2.5, _move_energy + charge_spool)
	_rumble_player.pitch_scale = lerpf(_rumble_player.pitch_scale, target_pitch, clampf(delta * 6.0, 0.0, 1.0))
	_rumble_player.volume_db = lerpf(_rumble_player.volume_db, target_vol, clampf(delta * 6.0, 0.0, 1.0))


func _update_tank_exhausts() -> void:
	# -Z is forward in Godot; +X is right
	var fwd_drive := clampf(-_local_vel_smooth.z / 14.0, 0.0, 1.3)
	var retro_brake := clampf(_local_vel_smooth.z / 12.0, 0.0, 1.3)
	var strafe := clampf(_local_vel_smooth.x / 12.0, -1.0, 1.0)
	var charge_flare := 0.35 if _is_charging else 0.0

	# Rear main drives fire when advancing + differential thrust when strafing/turning
	var rear_l_lvl := clampf(0.45 + fwd_drive * 0.9 + maxf(0.0, strafe) * 0.55 + charge_flare, 0.3, 2.0)
	var rear_r_lvl := clampf(0.45 + fwd_drive * 0.9 + maxf(0.0, -strafe) * 0.55 + charge_flare, 0.3, 2.0)

	# Front retro/RCS thrusters flare when braking, holding position, or counter-strafing
	var front_l_lvl := clampf(0.25 + retro_brake * 0.95 + maxf(0.0, -strafe) * 0.75 + charge_flare, 0.15, 1.8)
	var front_r_lvl := clampf(0.25 + retro_brake * 0.95 + maxf(0.0, strafe) * 0.75 + charge_flare, 0.15, 1.8)

	_scale_plume(_exhaust_rear_l, rear_l_lvl)
	_scale_plume(_exhaust_rear_r, rear_r_lvl)
	_scale_plume(_exhaust_front_l, front_l_lvl)
	_scale_plume(_exhaust_front_r, front_r_lvl)


func _scale_plume(node: Node3D, power: float) -> void:
	if not is_instance_valid(node) or not _exhaust_base_scales.has(node):
		return
	var bs: Vector3 = _exhaust_base_scales[node]
	var width_scale := lerpf(0.85, 1.25, clampf(power * 0.6, 0.0, 1.0))
	node.scale = Vector3(bs.x * width_scale, bs.y * width_scale, bs.z * power)


func setup_combat(host: Node3D, player: Node3D) -> void:
	_combat_host = host
	_combat_player = player
	var profile: Dictionary = GameData.get_enemy_profile("tank")
	_standoff_distance = maxf(65.0, float(profile.get("ship_distance", 45.0)) * 1.85)
	_exo_guard_radius = float(profile.get("tank_exo_guard_radius", 30.0))
	_guard_lateral_range = float(profile.get("tank_guard_lateral_range", 22.0))
	_guard_lateral_speed = float(profile.get("tank_guard_lateral_speed", 0.35))
	_departure_distance = float(profile.get("tank_departure_distance", 12.0))
	_guard_arrival_distance = float(profile.get("tank_guard_arrival_distance", 8.0))
	_engagement_radius = float(profile.get("tank_engagement_radius", 185.0))
	_engagement_delay = float(profile.get("tank_engagement_delay", 0.5))
	_escort_count = int(profile.get("tank_escort_count", 1))
	_escort_lateral_distance = float(profile.get("tank_escort_lateral_distance", 42.0))
	_escort_forward_offset = float(profile.get("tank_escort_forward_offset", 8.0))
	_escort_vertical_offset = float(profile.get("tank_escort_vertical_offset", 6.0))
	_escort_speed_multiplier = float(profile.get("tank_escort_speed_multiplier", 0.65))
	_escort_claim_interval = float(profile.get("tank_escort_claim_interval", 0.75))

	_missile_cadence = maxf(0.01, float(profile.get("missile_cadence", 5.5)))
	_missile_speed = maxf(0.01, float(profile.get("missile_speed", 72.0)))
	_missile_launch_speed_ratio = clampf(float(profile.get("missile_launch_speed_ratio", 0.45)), 0.0, 1.0)
	_missile_alignment_retry = maxf(0.01, float(profile.get("missile_alignment_retry", 0.1)))
	_missile_damage = maxi(1, int(profile.get("missile_damage", 2)))
	_missile_is_homing = bool(profile.get("missile_is_homing", true))
	_missile_timer = _missile_cadence * randf_range(0.75, 1.15)

	_guard_phase = randf() * TAU
	_hit_strafe_dir = 1.0 if randf() > 0.5 else -1.0
	_escort_claim_timer = randf_range(0.0, _escort_claim_interval)
	_combat_enabled = true


func is_engaged() -> bool:
	return _engaged


func get_escort_formation(slot: int) -> Dictionary:
	return {
		"lateral_distance": _escort_lateral_distance * float(slot),
		"forward_offset": _escort_forward_offset,
		"vertical_offset": _escort_vertical_offset,
		"speed_multiplier": _escort_speed_multiplier,
	}


func update_combat(delta: float) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	if not is_instance_valid(_combat_player):
		var scene := get_tree().current_scene
		if is_instance_valid(scene):
			_combat_player = scene.get_node_or_null("PlayerShip") as Node3D
	if not is_instance_valid(_combat_player):
		return

	_escort_claim_timer -= delta
	if _escort_claim_timer <= 0.0:
		_escort_claim_timer = _escort_claim_interval
		_claim_escorts()

	if not is_instance_valid(_defended_exo) or _defended_exo.is_queued_for_deletion():
		_acquire_defense_target()

	var desired_velocity := Vector3.ZERO
	var facing_direction := _guard_direction
	var host_pos := _combat_host.global_position
	var host_speed: float = float(_combat_host.get("speed"))
	var player_distance := (_combat_player.global_position - host_pos).length()

	_hit_strafe_timer = maxf(0.0, _hit_strafe_timer - delta)
	var to_player := _combat_player.global_position - host_pos
	var dir_to_player := to_player / player_distance if player_distance > 0.01 else -_combat_host.global_transform.basis.z.normalized()
	var player_side := dir_to_player.cross(Vector3.UP).normalized()
	if player_side.length_squared() < 0.01:
		player_side = Vector3.RIGHT

	if is_instance_valid(_defended_exo) and not _defended_exo.is_queued_for_deletion():
		var exo_pos := _defended_exo.global_position
		var station_pos := exo_pos + _guard_direction * _exo_guard_radius
		var lateral_axis := _guard_direction.cross(Vector3.UP)
		lateral_axis = Vector3.RIGHT if lateral_axis.length_squared() < 0.01 else lateral_axis.normalized()

		var to_station := station_pos - host_pos
		if not _has_reached_guard and to_station.length() <= _guard_arrival_distance:
			_has_reached_guard = true
			_guard_phase = 0.0

		if _has_reached_guard:
			_guard_phase += delta * _guard_lateral_speed * TAU * 0.75
			var patrol_target := station_pos + lateral_axis * (sin(_guard_phase) * _guard_lateral_range)
			desired_velocity = (patrol_target - host_pos) * 1.4
			if desired_velocity.length() > host_speed * 0.55:
				desired_velocity = desired_velocity.normalized() * (host_speed * 0.55)
		elif to_station.length() > 0.1:
			desired_velocity = to_station.normalized() * (host_speed * 0.75)

		var player_threatening_exo := (_combat_player.global_position - exo_pos).length() <= _engagement_radius or player_distance <= _engagement_radius
		if player_threatening_exo:
			_engagement_timer += delta
			if _engagement_timer >= _engagement_delay:
				_engaged = true
		else:
			_engagement_timer = 0.0
			_engaged = false

		if _engaged:
			facing_direction = to_player
	else:
		# Stand-off siege mode: stays at distance, faces player squarely, never charges in
		_engaged = player_distance <= _engagement_radius
		facing_direction = to_player
		if _engaged and player_distance > 0.1:
			# Maintain stand-off range (back up if player gets closer than _standoff_distance)
			var range_error := player_distance - _standoff_distance
			var radial_speed := clampf(range_error * 0.35, -host_speed * 0.85, host_speed * 0.45)
			desired_velocity = dir_to_player * radial_speed
		else:
			desired_velocity = Vector3.ZERO

	# Heavy lateral thruster strafe whenever shot at!
	if _hit_strafe_timer > 0.0:
		var strafe_strength := smoothstep(0.0, 0.25, _hit_strafe_timer)
		var back_off := -dir_to_player * (host_speed * 0.45) if player_distance < _standoff_distance else Vector3.ZERO
		desired_velocity = player_side * (_hit_strafe_dir * host_speed * 1.85 * strafe_strength) + back_off
		facing_direction = to_player

	var vel: Vector3 = (_combat_host.get("_vel") as Vector3).lerp(desired_velocity, clampf(1.4 * delta, 0.0, 1.0))
	_combat_host.set("_vel", vel)
	_combat_host.call("_move_enemy", delta)
	if facing_direction.length_squared() > 0.01:
		_combat_host.call("_apply_orientation", delta, facing_direction, vel)

	if _engaged or _combat_host.call("get_octopus_target") != null:
		_combat_host.call("_update_attack_burst", delta)
		var fire_timer: float = float(_combat_host.get("_fire_timer")) - delta
		_combat_host.set("_fire_timer", fire_timer)
		if fire_timer <= 0.0:
			_combat_host.call("_execute_attack_volley", player_distance)
	else:
		_combat_host.set("_burst_shots_remaining", 0)
	if _engaged:
		_update_missile_cannon(delta, player_distance)

	var rotor := _combat_host.get("_rotor_audio") as AudioStreamPlayer3D
	if is_instance_valid(rotor):
		rotor.pitch_scale = lerpf(rotor.pitch_scale, 0.85, clampf(delta * 3.0, 0.0, 1.0))
	_combat_host.call("_clamp_to_arena")


func _acquire_defense_target() -> void:
	_engaged = false
	_has_reached_guard = false
	_engagement_timer = _engagement_delay
	_defended_exo = _find_nearest_exo()
	if not is_instance_valid(_defended_exo):
		return
	var host_pos := _combat_host.global_position
	_guard_direction = (host_pos - _defended_exo.global_position).normalized()
	if _guard_direction.length_squared() < 0.01:
		_guard_direction = _combat_host.global_transform.basis.z.normalized()
	if not _departure_initialized:
		var away_from_player := host_pos - _combat_player.global_position
		away_from_player.y = 0.0
		if away_from_player.length_squared() < 0.01:
			away_from_player = _combat_host.global_transform.basis.z
		away_from_player = away_from_player.normalized()
		_departure_target = host_pos + away_from_player * _departure_distance
		_departure_target.x = clampf(_departure_target.x, -96.0, 96.0)
		_departure_target.z = clampf(_departure_target.z, -96.0, 96.0)
		_departure_target.y = host_pos.y
		_departure_initialized = true
		_departing = host_pos.distance_to(_departure_target) > 2.0
	_guard_side = _guard_direction.cross(Vector3.UP).normalized()
	if _guard_side.length_squared() < 0.01:
		_guard_side = Vector3.RIGHT


func _find_nearest_exo() -> Node3D:
	var selected: Node3D = null
	var lowest_player_alignment := INF
	var farthest_player_distance := -INF
	var host_pos := _combat_host.global_position
	var to_player_direction := (_combat_player.global_position - host_pos).normalized()
	for candidate in get_tree().get_nodes_in_group("exo"):
		if not (candidate is Node3D) or candidate.is_queued_for_deletion():
			continue
		var candidate_node := candidate as Node3D
		var to_candidate_direction := (candidate_node.global_position - host_pos).normalized()
		var player_alignment := to_candidate_direction.dot(to_player_direction)
		var player_distance := candidate_node.global_position.distance_squared_to(_combat_player.global_position)
		if player_alignment < lowest_player_alignment - 0.02 or (absf(player_alignment - lowest_player_alignment) <= 0.02 and player_distance > farthest_player_distance):
			selected = candidate_node
			lowest_player_alignment = player_alignment
			farthest_player_distance = player_distance
	return selected


func _claim_escorts() -> void:
	for index in range(_escorts.size() - 1, -1, -1):
		var escort := _escorts[index].get_ref() as Node
		if not is_instance_valid(escort):
			_escorts.remove_at(index)
			continue
		var escort_model := escort.get("_model_root") as Node
		if not is_instance_valid(escort_model) or not escort_model.has_method("get_escort_tank") or escort_model.call("get_escort_tank") != _combat_host:
			_escorts.remove_at(index)

	while _escorts.size() < _escort_count:
		var nearest_quad: Node3D = null
		var nearest_distance := INF
		for candidate in get_tree().get_nodes_in_group("enemies"):
			if not (candidate is Node3D) or str(candidate.get("enemy_name")) != "QUAD":
				continue
			var quad_model := candidate.get("_model_root") as Node
			if not is_instance_valid(quad_model) or not quad_model.has_method("assign_escort"):
				continue
			if is_instance_valid(quad_model.call("get_escort_tank") as Node):
				continue
			var candidate_node := candidate as Node3D
			var candidate_distance := _combat_host.global_position.distance_squared_to(candidate_node.global_position)
			if candidate_distance < nearest_distance:
				nearest_quad = candidate_node
				nearest_distance = candidate_distance
		if not is_instance_valid(nearest_quad):
			break

		var used_left := false
		for escort_ref in _escorts:
			var existing := escort_ref.get_ref() as Node
			if is_instance_valid(existing):
				var ex_model := existing.get("_model_root") as Node
				if is_instance_valid(ex_model) and int(ex_model.call("get_escort_slot")) < 0:
					used_left = true
					break
		var slot := 1 if used_left else -1
		nearest_quad.get("_model_root").call("assign_escort", _combat_host, slot)
		_escorts.append(weakref(nearest_quad))


func _update_missile_cannon(delta: float, dist: float) -> void:
	var reload_duration := maxf(_missile_cadence, 0.05)
	_missile_timer -= delta

	var charge_window := minf(1.4, reload_duration * 0.65)
	if not _charge_started and _missile_timer > 0.0 and _missile_timer <= charge_window:
		_charge_started = true
		charge_cannon(charge_window)

	if _missile_timer <= 0.0 and dist < 260.0 and is_instance_valid(_combat_player):
		var center_muzzle := _combat_host.get("_center_muzzle") as Node3D
		var muzzle_node: Node3D = center_muzzle if is_instance_valid(center_muzzle) else _combat_host
		var muzzle_fwd := -muzzle_node.global_transform.basis.z.normalized()
		var to_target := (_combat_player.global_position - muzzle_node.global_position).normalized()
		if muzzle_fwd.dot(to_target) < 0.90:
			_missile_timer = _missile_alignment_retry
			return

		var homing_target: Node3D = _combat_player if _missile_is_homing else null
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
			_combat_host
		)
		SFX.play("tank_missile", -1.5, 0.06)
		_charge_started = false
		_missile_timer = reload_duration


func on_octo_liberated(_octo_pos: Vector3 = Vector3.ZERO) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	_engagement_timer = _engagement_delay
	_engaged = true
	_combat_host.set("_fire_timer", 0.0)
	_missile_timer = minf(_missile_timer, 0.6)


func on_host_hit(_impact_from: Vector3) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	_combat_host.set("_retreat_timer", 0.0)
	if _hit_strafe_timer <= 0.2:
		_hit_strafe_dir = -_hit_strafe_dir if randf() < 0.75 else _hit_strafe_dir
		SFX.play("tank_thruster_burst", -2.5, 0.08)
	_hit_strafe_timer = 1.35


func on_combat_exit() -> void:
	_combat_enabled = false
	for escort_ref in _escorts:
		var escort := escort_ref.get_ref() as Node
		if is_instance_valid(escort):
			var quad_model := escort.get("_model_root") as Node
			if is_instance_valid(quad_model) and quad_model.has_method("clear_escort"):
				quad_model.call("clear_escort", _combat_host)
	_escorts.clear()


func _find_center_muzzle_material(node: Node) -> void:
	if node is MeshInstance3D and node.name == "Cylinder_004":
		var mi := node as MeshInstance3D
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D and "muzzle" in mat.resource_name.to_lower():
				_center_muzzle_mat = mat as StandardMaterial3D
				return
	for child in node.get_children():
		_find_center_muzzle_material(child)


## Heavy avionic spool-up & muzzle glow pulse on the center missile cannon
func charge_cannon(duration: float = 1.2) -> void:
	if is_instance_valid(_charge_tween):
		_charge_tween.kill()
	_is_charging = true

	_charge_tween = create_tween()
	_charge_tween.tween_method(func(t: float) -> void:
		if is_instance_valid(_center_muzzle_mat):
			var pulse := 0.5 + 0.5 * sin(t * TAU * 8.0)
			_center_muzzle_mat.albedo_color = idle_glow_color.lerp(charge_glow_color, t * (0.4 + 0.6 * pulse))
			_center_muzzle_mat.emission_energy_multiplier = t * (1.5 + 3.5 * pulse)
	, 0.0, 1.0, maxf(duration, 0.1))
	_charge_tween.tween_callback(func() -> void:
		_is_charging = false
		if is_instance_valid(_center_muzzle_mat):
			_center_muzzle_mat.albedo_color = idle_glow_color
			_center_muzzle_mat.emission_energy_multiplier = 0.0
	)
