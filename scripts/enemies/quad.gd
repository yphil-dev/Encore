class_name QuadVisual
extends Node3D

@export_group("Quadcopters & Rotors")
@export var idle_rotor_rpm: float = 20.0
@export var boost_rotor_rpm: float = 48.0
@export var max_pitch_tilt_deg: float = 16.0
@export var max_roll_tilt_deg: float = 20.0
@export var hover_bob_amplitude: float = 0.06
@export var hover_bob_speed: float = 3.6
@export var lock_yaw_in_intro: bool = false

var _rotors: Array[Node3D] = []
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _throttle: float = 0.0
var _bob_phase: float = 0.0
var _tilt_pitch: float = 0.0
var _tilt_roll: float = 0.0
var _scan_roll: float = 0.0

var _wind_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0
var _swoosh_boost: float = 0.0

var _combat_host: Node3D = null
var _combat_player: Node3D = null
var _combat_enabled: bool = false
var _preferred_range: float = 44.0
var _hover_timer: float = 0.0
var _hover_cooldown: float = 3.0
var _escort_tank: Node3D = null
var _escort_slot: int = 0


func _ready() -> void:
	_collect_rotors(self)
	_bob_phase = randf() * TAU
	_init_quad_audio()


func _init_quad_audio() -> void:
	if not is_instance_valid(SFX):
		push_warning("QuadVisual: SFX autoload not found")
		return
	var stream := SFX.get_stream("quad_wind")
	if stream == null:
		push_warning("QuadVisual: 'quad_wind' stream missing in SFX")
		return

	_base_pitch = randf_range(0.92, 1.08)
	_wind_player = AudioStreamPlayer.new()
	# Fallback to Master if SFX bus isn't configured in default_bus_layout.tres
	_wind_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
	_wind_player.stream = stream
	_wind_player.pitch_scale = _base_pitch
	_wind_player.volume_db = -12.0
	add_child(_wind_player)
	_wind_player.play(randf())


func _collect_rotors(node: Node) -> void:
	if node != self and node is Node3D:
		var lower := node.name.to_lower()
		if "prop" in lower or "rotor" in lower or "blade" in lower or "fan" in lower:
			_rotors.append(node as Node3D)
			return
	for child in node.get_children():
		_collect_rotors(child)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	if lock_yaw_in_intro:
		global_rotation = Vector3.ZERO

	var local_vel := Vector3.ZERO
	var speed_norm := 0.0
	if _has_prev_pos:
		var scale_x := maxf(global_transform.basis.get_scale().x, 0.001)
		var world_vel := (global_position - _prev_pos) / delta
		speed_norm = world_vel.length() / scale_x
		local_vel = (global_transform.basis.orthonormalized().inverse() * world_vel) / scale_x
	_prev_pos = global_position
	_has_prev_pos = true

	var target_throttle := clampf((speed_norm - 1.5) / 16.0, 0.0, 1.0)
	_throttle = lerpf(_throttle, target_throttle, clampf(delta * 8.0, 0.0, 1.0))

	# Quadcopter aerodynamic tilt: pitch nose down into forward motion, roll into strafe
	var target_pitch := clampf(local_vel.z * 0.018, -1.0, 1.0) * deg_to_rad(max_pitch_tilt_deg)
	var target_roll := clampf(-local_vel.x * 0.022, -1.0, 1.0) * deg_to_rad(max_roll_tilt_deg)
	_tilt_pitch = lerpf(_tilt_pitch, target_pitch, clampf(delta * 9.0, 0.0, 1.0))
	_tilt_roll = lerpf(_tilt_roll, target_roll, clampf(delta * 9.0, 0.0, 1.0))

	_bob_phase = fmod(_bob_phase + delta * hover_bob_speed, TAU)
	var bob_offset := sin(_bob_phase) * hover_bob_amplitude * (1.0 - _throttle * 0.7)

	for child in get_children():
		if child is Node3D and child.name != "Muzzle":
			var c3d := child as Node3D
			c3d.rotation.x = _tilt_pitch
			c3d.rotation.z = _tilt_roll + _scan_roll
			c3d.position.y = bob_offset

	_swoosh_boost = move_toward(_swoosh_boost, 0.0, delta * 2.4)
	if is_instance_valid(_wind_player):
		if not _wind_player.playing:
			_wind_player.play(randf())
		var energy := clampf(_throttle + _swoosh_boost * 0.45, 0.0, 1.3)
		var target_audio_pitch := _base_pitch * lerpf(0.84, 1.28, energy)
		var target_vol := lerpf(-12.0, -4.0, energy)
		_wind_player.pitch_scale = lerpf(_wind_player.pitch_scale, target_audio_pitch, clampf(delta * 8.0, 0.0, 1.0))
		_wind_player.volume_db = lerpf(_wind_player.volume_db, target_vol, clampf(delta * 8.0, 0.0, 1.0))


func setup_combat(host: Node3D, player: Node3D) -> void:
	_combat_host = host
	_combat_player = player
	_preferred_range = randf_range(36.0, 52.0)
	_combat_enabled = true


func assign_escort(tank: Node3D, slot: int) -> void:
	_escort_tank = tank
	_escort_slot = slot


func clear_escort(tank: Node3D) -> void:
	if _escort_tank == tank:
		_escort_tank = null
		_escort_slot = 0


func get_escort_tank() -> Node3D:
	return _escort_tank


func get_escort_slot() -> int:
	return _escort_slot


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
	var dir: Vector3 = to_player / dist if dist >= 0.01 else -_combat_host.global_transform.basis.z.normalized()
	var prev_vel: Vector3 = _combat_host.get("_vel") as Vector3
	var host_speed: float = float(_combat_host.get("speed"))
	var steering: float = float(_combat_host.get("steering_response"))

	if is_instance_valid(_escort_tank) and not _escort_tank.is_queued_for_deletion():
		_update_escort(delta, to_player, dir, dist, host_speed, steering)
		return
	elif _escort_tank != null:
		_escort_tank = null
		_escort_slot = 0

	var octopus_in_range: bool = _combat_host.call("get_octopus_target") != null
	# Stationary hover / aim window
	if _hover_timer > 0.0:
		_hover_timer -= delta
		var hover_velocity: Vector3 = _combat_host.call("_apply_player_avoidance", Vector3.ZERO, dir, dist)
		var vel := prev_vel.lerp(hover_velocity, clampf(7.0 * delta, 0.0, 1.0))
		_combat_host.set("_vel", vel)
		_combat_host.call("_move_enemy", delta)
		_combat_host.call("_enforce_player_clearance")
		_combat_host.call("_apply_orientation", delta, to_player, prev_vel)
		var fire_timer: float = float(_combat_host.get("_fire_timer")) - delta
		_combat_host.set("_fire_timer", fire_timer)
		if fire_timer <= 0.0 and (dist < 240.0 or octopus_in_range):
			_combat_host.call("_execute_attack_volley", dist)
		_combat_host.call("_clamp_to_arena")
		return

	_hover_cooldown -= delta
	if _hover_cooldown <= 0.0 and dist < 210.0:
		_hover_timer = randf_range(1.2, 1.8)
		_hover_cooldown = randf_range(3.2, 5.0)
		quad_scan(float(_combat_host.get("_strafe_sign")))
		return

	var side := dir.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var strafe_sign: float = float(_combat_host.get("_strafe_sign"))
	var range_err := dist - _preferred_range
	var radial := clampf(range_err / 25.0, -0.85, 1.0)
	var desired := (dir * radial + side * (strafe_sign * 0.65)).normalized() * host_speed

	var fire_timer: float = float(_combat_host.get("_fire_timer")) - delta
	_combat_host.set("_fire_timer", fire_timer)
	if fire_timer <= 0.0 and (dist < 210.0 or octopus_in_range):
		_combat_host.call("_execute_attack_volley", dist)

	desired += _combat_host.call("_get_squad_steering")
	var evasion_strength: float = float(_combat_host.get("aim_evasion_strength"))
	if evasion_strength > 0.0:
		desired += (_combat_host.call("_get_aim_evasion_vector", dir) as Vector3) * evasion_strength
		desired = desired.limit_length(host_speed)

	desired = _combat_host.call("_apply_player_avoidance", desired, dir, dist)
	var vel := prev_vel.lerp(desired, clampf(steering * delta, 0.0, 1.0))
	_combat_host.set("_vel", vel)
	_combat_host.call("_move_enemy", delta)
	_combat_host.call("_enforce_player_clearance")
	_combat_host.call("_apply_orientation", delta, to_player, prev_vel)

	var rotor := _combat_host.get("_rotor_audio") as AudioStreamPlayer3D
	if is_instance_valid(rotor):
		var spd_ratio := clampf(vel.length() / maxf(host_speed, 1.0), 0.0, 1.3)
		rotor.pitch_scale = lerpf(rotor.pitch_scale, 0.94 + spd_ratio * 0.16, clampf(delta * 5.0, 0.0, 1.0))
	_combat_host.call("_clamp_to_arena")


func _update_escort(delta: float, to_player: Vector3, dir: Vector3, dist: float, host_speed: float, steering: float) -> void:
	var tank_right := _escort_tank.global_transform.basis.x.normalized()
	var tank_up := _escort_tank.global_transform.basis.y.normalized()
	var tank_forward := -_escort_tank.global_transform.basis.z.normalized()
	var tank_model := _escort_tank.get("_model_root") as Node
	var formation: Dictionary = tank_model.call("get_escort_formation", _escort_slot) if is_instance_valid(tank_model) and tank_model.has_method("get_escort_formation") else {}
	var lateral_distance := float(formation.get("lateral_distance", 42.0 * float(_escort_slot)))
	var forward_offset := float(formation.get("forward_offset", 8.0))
	var vertical_offset := float(formation.get("vertical_offset", 6.0))
	var speed_multiplier := float(formation.get("speed_multiplier", 0.65))

	var escort_target := (
		_escort_tank.global_position
		+ tank_right * lateral_distance
		+ tank_forward * forward_offset
		+ tank_up * vertical_offset
	)
	var desired_velocity := (escort_target - _combat_host.global_position).limit_length(host_speed * speed_multiplier)
	desired_velocity = _combat_host.call("_apply_player_avoidance", desired_velocity, dir, dist)
	var vel: Vector3 = (_combat_host.get("_vel") as Vector3).lerp(desired_velocity, clampf(steering * delta, 0.0, 1.0))
	_combat_host.set("_vel", vel)
	_combat_host.call("_move_enemy", delta)
	_combat_host.call("_enforce_player_clearance")
	_combat_host.call("_apply_orientation", delta, to_player, vel)

	var fire_timer: float = float(_combat_host.get("_fire_timer")) - delta
	_combat_host.set("_fire_timer", fire_timer)
	if fire_timer <= 0.0 and (dist < 210.0 or _combat_host.call("get_octopus_target") != null):
		_combat_host.call("_execute_attack_volley", dist)
	_combat_host.call("_clamp_to_arena")


func on_octo_liberated(_octo_pos: Vector3 = Vector3.ZERO) -> void:
	if not _combat_enabled or not is_instance_valid(_combat_host):
		return
	_hover_timer = 0.0
	_hover_cooldown = 0.0
	_combat_host.set("_fire_timer", 0.0)


func on_host_hit(_impact_from: Vector3) -> void:
	if not _combat_enabled:
		return
	_hover_timer = 0.0
	quad_scan(float(_combat_host.get("_strafe_sign")))


func on_combat_exit() -> void:
	_combat_enabled = false
	_escort_tank = null
	_escort_slot = 0


func quad_scan(bank_sign: float = 1.0) -> void:
	_throttle = maxf(_throttle, 0.65)
	_swoosh_boost = 1.0
	var tw := create_tween()
	tw.tween_property(self, "_scan_roll", deg_to_rad(max_roll_tilt_deg * 1.15 * bank_sign), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_scan_roll", 0.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
