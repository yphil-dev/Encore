class_name OctopusSwimmer
extends Node3D

@export var swim_speed: float = 20.0
@export var turn_speed: float = 2.4
@export var cycle_rate: float = 0.65
@export var cage_radius: float = 0.85

enum TrappedState { IDLE_CENTER, PACE_AROUND, LOOK_AT_PLAYER }
enum FreeState { CELEBRATE, FOLLOW_FLOCK }

const CELEBRATION_DURATION := 1.6
const RELEASE_DRIFT_DURATION := 0.45
const FLOCK_GROUP := &"freed_octopus"
const SHIP_CLEARANCE := 5.5

var is_trapped: bool = true
var _free_state: FreeState = FreeState.CELEBRATE
var _celebrate_elapsed: float = 0.0
var _celebrate_offset: Vector3 = Vector3.ZERO
var _celebrate_basis: Basis = Basis.IDENTITY
var _celebrate_entry_velocity: Vector3 = Vector3.ZERO
var _celebrate_spin_dir: float = 1.0
var _motion_velocity: Vector3 = Vector3.ZERO
var _flock_slot: int = -1
var _room_ray := PhysicsRayQueryParameters3D.new()

var _cage_exo: Node3D = null
var _trapped_state: TrappedState = TrappedState.IDLE_CENTER
var _state_timer: float = 0.0

var _orbit_angle: float = 0.0
var _orbit_dir: float = 1.0
var _orbit_basis: Basis = Basis.IDENTITY
var _trapped_look_dir: Vector3 = Vector3.FORWARD
var _swim_blend: float = 0.0 # Smoothly blends between resting undulation (0.0) and swimming (1.0)

var _base_scale: Vector3 = Vector3.ONE

var _head_skeleton: Skeleton3D = null
var _head_rest_poses: Array[Quaternion] = []
var _head_unfold_axes: Array[Vector3] = []
var _head_stretch: float = 0.0
var _head_squeeze: float = 0.0
var _mantle_breathing: float = 0.0

var _eyes_mesh: MeshInstance3D = null
var _blink_blend_idx: int = -1
var _blink_timer: float = 1.5
var _blink_progress: float = -1.0 # -1.0 = eyes open; 0.0 -> 1.0 = slow poulpe blink cycle

var _skeletons: Array[Skeleton3D] = []
var _rest_poses: Dictionary = {} # Skeleton3D -> Array[Quaternion]
var _hinge_axes: Dictionary = {} # Skeleton3D -> Array[Vector3]
var _sway_axes: Dictionary = {} # Skeleton3D -> Array[Vector3]
var _twist_axes: Dictionary = {} # Skeleton3D -> Array[Vector3]

var _arm_phases: Array[float] = []
var _arm_scales: Array[float] = []
var _arm_brains: Array[Dictionary] = []
var _arm_chain_dirs: Array = [] # Array[Array[Vector3]] — world-space lagged bone directions
var _prev_head_pos: Vector3 = Vector3.ZERO
var _head_vel: Vector3 = Vector3.ZERO

var _arm_bias: Array[float] = []

var _swim_dir: Vector3 = Vector3.FORWARD
var _wander_timer: float = 0.0
var _phase: float = 0.0
var _phase_rate: float = 0.42
var _velocity_boost: float = 0.0

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = hash(get_instance_id()) ^ int(Time.get_ticks_usec())
	_base_scale = scale
	_cage_exo = get_parent() as Node3D
	_phase = _rng.randf_range(0.0, 1.0)
	_orbit_angle = _rng.randf_range(0.0, TAU)
	_orbit_dir = 1.0 if _rng.randf() > 0.5 else -1.0
	_orbit_basis = _random_tilted_orbit_basis()
	_trapped_look_dir = Vector3(_rng.randfn(), 0.0, _rng.randfn()).normalized()
	_collect_skeletons(self)
	_prev_head_pos = global_position
	if _rng.randf() < 0.5:
		_enter_trapped_state(TrappedState.PACE_AROUND)
	else:
		_enter_trapped_state(TrappedState.IDLE_CENTER)
	_pick_new_swim_direction()


func _random_tilted_orbit_basis() -> Basis:
	var axis := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
	if axis.length_squared() < 0.01:
		axis = Vector3(0.4, 0.8, 0.4).normalized()
	return Basis(axis, _rng.randf_range(0.0, TAU)).orthonormalized()


func _collect_skeletons(node: Node) -> void:
	if node is MeshInstance3D and _blink_blend_idx < 0:
		var mi := node as MeshInstance3D
		var idx := mi.find_blend_shape_by_name("Blink")
		if idx < 0 and mi.name.to_lower().contains("eye") and mi.get_blend_shape_count() > 0:
			idx = 0
		if idx >= 0:
			_eyes_mesh = mi
			_blink_blend_idx = idx

	if node is Skeleton3D:
		var skel := node as Skeleton3D
		if skel.get_bone_count() == 0:
			return
		# 3-bone spine is HeadSkel; 10-bone chains are the 8 tentacles
		if skel.get_bone_count() <= 4 and _head_skeleton == null:
			_head_skeleton = skel
			_head_rest_poses.clear()
			_head_unfold_axes.clear()
			for b in range(skel.get_bone_count()):
				_head_rest_poses.append(skel.get_bone_pose_rotation(b))
				var bone_global_basis := skel.global_transform.basis * skel.get_bone_global_pose(b).basis
				# global_transform.basis.x is the octopus's ear-to-ear pitch axis
				var local_pitch := (bone_global_basis.inverse() * global_transform.basis.x).normalized()
				_head_unfold_axes.append(local_pitch)
			for child in node.get_children():
				_collect_skeletons(child)
			return
		_skeletons.append(skel)
		_arm_phases.append(_rng.randf_range(-0.14, 0.14))
		_arm_scales.append(_rng.randf_range(0.78, 1.24))
		_arm_bias.append(_rng.randf_range(-0.035, 0.045))
		_arm_brains.append({
			"phase": _rng.randf_range(0.0, TAU),
			"sway_phase": _rng.randf_range(0.0, TAU),
			"twist_phase": _rng.randf_range(0.0, TAU),
			"speed": _rng.randf_range(0.45, 0.75),
			"target_speed": _rng.randf_range(0.45, 0.75),
			"spread": _rng.randf_range(0.18, 0.42),
			"target_spread": _rng.randf_range(0.18, 0.45),
			"wave_amp": _rng.randf_range(0.32, 0.46),
			"sway_amp": _rng.randf_range(0.26, 0.40),
			"spatial_freq": _rng.randf_range(2.25, 2.85),
			"lateral_freq": _rng.randf_range(1.75, 2.35),
			"timer": _rng.randf_range(0.6, 2.8),
		})

		var init_dirs: Array[Vector3] = []
		for b in range(skel.get_bone_count()):
			init_dirs.append(Vector3.DOWN)
		_arm_chain_dirs.append(init_dirs)

		var rests: Array[Quaternion] = []
		var hinges: Array[Vector3] = []
		var sways: Array[Vector3] = []
		var twists: Array[Vector3] = []

		var root_octo := to_local(skel.global_transform * skel.get_bone_global_pose(0).origin)
		var tip_octo := to_local(skel.global_transform * skel.get_bone_global_pose(skel.get_bone_count() - 1).origin)
		var arm_dir_octo := (tip_octo - root_octo).normalized()

		var radial_octo := root_octo - arm_dir_octo * root_octo.dot(arm_dir_octo)
		if radial_octo.length_squared() < 0.00001:
			radial_octo = Vector3.RIGHT
		else:
			radial_octo = radial_octo.normalized()

		# Cross product ordered so positive angle strictly flares OUTWARD away from the central axis
		var hinge_octo := arm_dir_octo.cross(radial_octo).normalized()

		for b in range(skel.get_bone_count()):
			rests.append(skel.get_bone_pose_rotation(b))
			var bone_global_basis := skel.global_transform.basis * skel.get_bone_global_pose(b).basis
			var inv_basis := bone_global_basis.inverse()
			hinges.append((inv_basis * (global_transform.basis * hinge_octo)).normalized())
			sways.append((inv_basis * (global_transform.basis * radial_octo)).normalized())
			twists.append((inv_basis * (global_transform.basis * arm_dir_octo)).normalized())

		_rest_poses[skel] = rests
		_hinge_axes[skel] = hinges
		_sway_axes[skel] = sways
		_twist_axes[skel] = twists

	for child in node.get_children():
		_collect_skeletons(child)

func liberate() -> void:
	if not is_trapped:
		return
	var release_pose := global_transform
	is_trapped = false
	_free_state = FreeState.CELEBRATE
	_celebrate_elapsed = 0.0
	_celebrate_offset = Vector3.ZERO
	_celebrate_basis = release_pose.basis.orthonormalized()
	_celebrate_entry_velocity = _motion_velocity
	_celebrate_spin_dir = 1.0 if _rng.randf() > 0.5 else -1.0

	var scene_root := get_tree().current_scene
	if is_instance_valid(scene_root) and get_parent() != scene_root:
		reparent(scene_root)
	top_level = false
	global_transform = release_pose
	_claim_flock_slot()


func _physics_process(delta: float) -> void:
	if delta > 0.0001:
		var raw_vel := (global_position - _prev_head_pos) / delta
		_head_vel = _head_vel.lerp(raw_vel, clampf(delta * 8.0, 0.0, 1.0))
	_prev_head_pos = global_position
	_update_blink(delta)
	if is_trapped:
		_process_trapped(delta)
	else:
		_move_free_follow(delta)

func _enter_trapped_state(new_state: TrappedState) -> void:
	_trapped_state = new_state
	match new_state:
		TrappedState.IDLE_CENTER:
			_state_timer = _rng.randf_range(3.0, 5.5)
		TrappedState.PACE_AROUND:
			_state_timer = _rng.randf_range(7.5, 11.5)
			_orbit_dir = 1.0 if _rng.randf() > 0.5 else -1.0
			_orbit_basis = _random_tilted_orbit_basis()
		TrappedState.LOOK_AT_PLAYER:
			_state_timer = _rng.randf_range(2.5, 4.2)

func _process_trapped(delta: float) -> void:
	if not is_instance_valid(_cage_exo):
		liberate()
		return
	if not top_level and _cage_exo.is_inside_tree():
		top_level = true
		global_position = _cage_exo.global_position
		_prev_head_pos = global_position
		scale = _base_scale

	_state_timer -= delta
	if _state_timer <= 0.0:
		_pick_next_trapped_state()

	var cage_center := _cage_exo.global_position
	var player := _find_player()
	var dist_to_player := INF
	var flat_dir_to_player := Vector3.FORWARD
	if is_instance_valid(player):
		var to_p := player.global_position - global_position
		dist_to_player = to_p.length()
		var flat_p := Vector3(to_p.x, 0.0, to_p.z)
		if flat_p.length_squared() > 0.001:
			flat_dir_to_player = flat_p.normalized()

	var target_swim_blend := 1.0 if _trapped_state == TrappedState.PACE_AROUND else 0.0
	_swim_blend = lerpf(_swim_blend, target_swim_blend, clampf(delta * 2.2, 0.0, 1.0))

	match _trapped_state:
		TrappedState.IDLE_CENTER:
			_advance_phase(delta, 0.42)
			var bob_pos := cage_center + Vector3(0.0, sin(_phase * TAU) * (cage_radius * 0.25), 0.0)
			_move_trapped_toward(bob_pos, delta, 2.0)
			_animate_trapped(delta, _swim_blend)

			if dist_to_player < 80.0 and _rng.randf() < delta * 0.65:
				_enter_trapped_state(TrappedState.LOOK_AT_PLAYER)
			else:
				_steer_upright_yaw(_trapped_look_dir, delta * 1.8)
			_apply_mantle_breathing(sin(_phase * TAU) * 0.07, delta)
			_update_head_rig(delta, _swim_blend, 0.0)

		TrappedState.LOOK_AT_PLAYER:
			_advance_phase(delta, 0.48)
			var bob_pos := cage_center + Vector3(0.0, sin(_phase * TAU) * (cage_radius * 0.20), 0.0)
			_move_trapped_toward(bob_pos, delta, 2.2)
			_animate_trapped(delta, _swim_blend)

			if is_instance_valid(player) and dist_to_player < 105.0:
				_steer_upright_yaw(flat_dir_to_player, delta * 4.5)
			else:
				_enter_trapped_state(TrappedState.IDLE_CENTER)
			_apply_mantle_breathing(sin(_phase * TAU) * 0.06, delta)
			_update_head_rig(delta, _swim_blend, 0.0)

		TrappedState.PACE_AROUND:
			_advance_phase(delta, cycle_rate * 0.9)
			var thrust := _animate_trapped(delta, _swim_blend)

			var angular_speed := (0.85 + thrust * 1.15) * _orbit_dir
			_orbit_angle += angular_speed * delta

			# Wide 3D tilted orbit (4.2m - 6.0m radius) so it visibly swims laps inside the Exo cage!
			var orbit_r := maxf(cage_radius * 4.2, 4.2)
			var local_circle := Vector3(cos(_orbit_angle) * orbit_r, 0.0, sin(_orbit_angle) * orbit_r)
			var orbit_offset := _orbit_basis * local_circle
			var target_pos := cage_center + orbit_offset
			_move_trapped_toward(target_pos, delta, 4.5)

			var local_tangent := Vector3(-sin(_orbit_angle) * _orbit_dir, 0.0, cos(_orbit_angle) * _orbit_dir)
			var world_tangent := (_orbit_basis * local_tangent).normalized()
			_steer_swim_attitude(world_tangent, delta * 4.0)
			_apply_mantle_breathing((thrust - 0.3) * 0.09, delta)
			_update_head_rig(delta, _swim_blend, _get_swim_squeeze() * _swim_blend)


func _move_trapped_toward(target: Vector3, delta: float, response: float) -> void:
	var desired_velocity := (target - global_position) * response
	_motion_velocity = _motion_velocity.lerp(desired_velocity, 1.0 - exp(-10.0 * delta))
	global_position += _motion_velocity * delta


func _advance_phase(delta: float, target_rate: float) -> void:
	_phase_rate = lerpf(_phase_rate, target_rate, 1.0 - exp(-5.0 * delta))
	_phase += _phase_rate * delta


func _steer_swim_attitude(swim_dir: Vector3, weight: float) -> void:
	var head_forward := swim_dir.normalized()
	if head_forward.length_squared() < 0.0001:
		return
	var up_ref := Vector3.UP if absf(head_forward.dot(Vector3.UP)) < 0.96 else Vector3.FORWARD
	var right_dir := up_ref.cross(head_forward).normalized()
	var face_dir := right_dir.cross(head_forward).normalized()
	var target_basis := Basis(right_dir, head_forward, face_dir).orthonormalized()
	var current_basis := global_transform.basis.orthonormalized()
	global_transform.basis = current_basis.slerp(target_basis, clampf(weight, 0.0, 1.0)).orthonormalized()


func _pick_next_trapped_state() -> void:
	if _trapped_state != TrappedState.IDLE_CENTER:
		_enter_trapped_state(TrappedState.IDLE_CENTER)
	else:
		_enter_trapped_state(TrappedState.PACE_AROUND)


func _steer_upright_yaw(world_dir: Vector3, weight: float) -> void:
	var flat := Vector3(world_dir.x, 0.0, world_dir.z)
	if flat.length_squared() < 0.0001:
		return
	# The eyes face +Z. Blend the full attitude so pitch and roll settle too.
	var upright := Basis(Vector3.UP, atan2(flat.x, flat.z))
	var current := global_transform.basis.orthonormalized()
	global_transform.basis = current.slerp(upright, clampf(weight, 0.0, 1.0))


func _apply_mantle_breathing(amount: float, delta: float) -> void:
	_mantle_breathing = lerpf(_mantle_breathing, amount, 1.0 - exp(-12.0 * delta))
	var radial_bulge := 1.0 + _mantle_breathing
	var height_stretch := 1.0 - _mantle_breathing * 0.65
	scale = Vector3(
		_base_scale.x * radial_bulge,
		_base_scale.y * height_stretch,
		_base_scale.z * radial_bulge
	)


func _get_swim_squeeze() -> float:
	# Peaks while tentacles group/scoop (0.18..0.56) right before jet propulsion!
	var base_t := fmod(_phase, 1.0)
	if base_t >= 0.18 and base_t <= 0.56:
		return sin(((base_t - 0.18) / 0.38) * PI)
	return 0.0


func _update_head_rig(delta: float, unfold_target: float, squeeze_amount: float) -> void:
	if not is_instance_valid(_head_skeleton):
		return
	_head_stretch = lerpf(_head_stretch, clampf(unfold_target, 0.0, 1.0), 1.0 - exp(-5.0 * delta))
	_head_squeeze = lerpf(_head_squeeze, squeeze_amount, 1.0 - exp(-12.0 * delta))
	for b in range(_head_skeleton.get_bone_count()):
		var rest := _head_rest_poses[b]
		var axis := _head_unfold_axes[b]
		# Positive pitch around +X lifts the backward-folded mantle straight up into the sleek swimming silhouette
		var bone_angle := (_head_stretch * 0.12) if b == 0 else (_head_stretch * 0.52)
		_head_skeleton.set_bone_pose_rotation(b, rest * Quaternion(axis, bone_angle))

		# Squeezes mantle Z (front-back depth) and slightly Y (height) while grouping before propulsion
		if b >= 1:
			var s_z := 1.0 - _head_squeeze * 0.22
			var s_y := 1.0 - _head_squeeze * 0.08
			var s_x := 1.0 + _head_squeeze * 0.08
			_head_skeleton.set_bone_pose_scale(b, Vector3(s_x, s_y, s_z))


func _update_blink(delta: float) -> void:
	if not is_instance_valid(_eyes_mesh) or _blink_blend_idx < 0:
		return

	if _blink_progress < 0.0:
		_blink_timer -= delta
		if _blink_timer <= 0.0:
			_blink_progress = 0.0
			_blink_timer = _rng.randf_range(2.8, 6.2)
		else:
			_eyes_mesh.set_blend_shape_value(_blink_blend_idx, 0.0)
			return

	_blink_progress += delta / 0.75
	if _blink_progress >= 1.0:
		_blink_progress = -1.0
		_eyes_mesh.set_blend_shape_value(_blink_blend_idx, 0.0)
		return

	var val := 0.0
	if _blink_progress < 0.38:
		val = sin((_blink_progress / 0.38) * PI * 0.5)
	elif _blink_progress < 0.62:
		val = 1.0
	else:
		val = cos(((_blink_progress - 0.62) / 0.38) * PI * 0.5)

	_eyes_mesh.set_blend_shape_value(_blink_blend_idx, clampf(val, 0.0, 1.0))



func _find_player() -> Node3D:
	var players := get_tree().get_nodes_in_group("player")
	if not players.is_empty() and players[0] is Node3D:
		return players[0] as Node3D
	return get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D

func _animate_trapped(delta: float, swim_blend: float = 0.0) -> float:
	var base_t := fmod(_phase, 1.0)
	var global_thrust := 0.0
	if base_t >= 0.42 and base_t <= 0.68:
		global_thrust = sin(((base_t - 0.42) / 0.26) * PI)

	var t_now := Time.get_ticks_msec() * 0.001
	var water_current := Vector3(
		sin(t_now * 0.72 + global_position.z * 0.05) * 0.30,
		0.0,
		cos(t_now * 0.58 + global_position.x * 0.05) * 0.30
	)

	var vertical_drag := clampf(-_head_vel.y / maxf(1.0, cage_radius * 1.5), -1.0, 1.0)
	var horiz_drag := Vector3(-_head_vel.x, 0.0, -_head_vel.z) * (0.25 / maxf(1.0, cage_radius))
	if horiz_drag.length() > 0.7:
		horiz_drag = horiz_drag.normalized() * 0.7

	for s_idx in range(_skeletons.size()):
		var skel := _skeletons[s_idx]
		var rests: Array = _rest_poses[skel]
		var hinges: Array = _hinge_axes[skel]
		var sways: Array = _sway_axes[skel]
		var twists: Array = _twist_axes[skel]
		var brain: Dictionary = _arm_brains[s_idx]
		var chain_dirs: Array = _arm_chain_dirs[s_idx]
		var bone_count := skel.get_bone_count()
		var count := float(maxi(1, bone_count))

		brain["timer"] = float(brain["timer"]) - delta
		if float(brain["timer"]) <= 0.0:
			brain["timer"] = _rng.randf_range(1.6, 3.6)
			brain["target_speed"] = _rng.randf_range(0.38, 0.68)
			brain["target_spread"] = _rng.randf_range(0.18, 0.44)

		brain["speed"] = lerpf(float(brain["speed"]), float(brain["target_speed"]), delta * 1.1)
		brain["spread"] = lerpf(float(brain["spread"]), float(brain["target_spread"]), delta * 1.1)
		brain["phase"] = float(brain["phase"]) + delta * float(brain["speed"]) * TAU
		brain["sway_phase"] = float(brain["sway_phase"]) + delta * float(brain["speed"]) * 0.79 * TAU
		brain["twist_phase"] = float(brain["twist_phase"]) + delta * float(brain["speed"]) * 0.53 * TAU

		var arm_phase := float(brain["phase"])
		var sway_phase := float(brain["sway_phase"])
		var twist_phase := float(brain["twist_phase"])
		var spread := float(brain["spread"])
		var wave_amp := float(brain["wave_amp"])
		var sway_amp := float(brain["sway_amp"])
		var freq := float(brain["spatial_freq"])
		var lat_freq := float(brain["lateral_freq"])
		var amp := _arm_scales[s_idx]

		# Swimming stroke bell_open (used smoothly when swim_blend > 0)
		var arm_t := fmod(_phase + _arm_phases[s_idx] + 1.0, 1.0)
		var bell_open := 0.0
		if arm_t < 0.42:
			bell_open = sin((arm_t / 0.42) * PI * 0.5)
		elif arm_t < 0.64:
			bell_open = cos(((arm_t - 0.42) / 0.22) * PI * 0.5)

		var root_local := to_local(skel.global_transform * skel.get_bone_global_pose(0).origin)
		var radial_local := Vector3(root_local.x, 0.0, root_local.z)
		if radial_local.length_squared() < 0.0001:
			radial_local = Vector3.RIGHT
		else:
			radial_local = radial_local.normalized()
		var radial_world := (global_transform.basis * radial_local).normalized()
		var tangent_local := Vector3.DOWN.cross(radial_local).normalized()

		var prev_world_dir := Vector3.DOWN
		var prev_radial_angle := 0.0
		var prev_lateral_angle := 0.0
		var prev_total_radial := 0.0
		var prev_total_lateral := 0.0

		for b in range(bone_count):
			var t := float(b) / count
			var is_passive_tip := (b >= bone_count - 2)

			var rest_radial := 0.0
			var rest_lateral := 0.0
			var axial_twist := 0.0

			if is_passive_tip:
				# Last 2 bones NEVER initiate waves and NEVER form a 3-point C-hook:
				# they gently counter-relax the parent's bend so the tip trails like silk!
				rest_radial = -prev_total_radial * 0.35
				rest_lateral = -prev_total_lateral * 0.35
			else:
				# Pure zero-mean multi-crest S-wave (2.3+ full cycles across the 13 bones -> guaranteed 4-5+ inflection points!)
				var drive_envelope := sin(clampf((t + 0.12) / 0.92, 0.0, 1.0) * PI)
				# Slight upper-shoulder deployment flare (b = 0..2) balanced by inward mid-curve (b = 3..6)
				var s_posture := sin(t * TAU * 1.5) * (spread * 0.22 + vertical_drag * 0.18)
				var radial_s_wave := sin(arm_phase - t * TAU * maxf(freq, 2.35)) * (wave_amp * 0.95) * drive_envelope * amp
				var lateral_s_wave := (
					cos(sway_phase - t * TAU * maxf(lat_freq, 2.0)) * (sway_amp * 0.9)
					+ sin(sway_phase * 1.35 - t * TAU * 3.1) * (sway_amp * 0.35)
				) * drive_envelope * amp
				rest_radial = s_posture + radial_s_wave
				rest_lateral = lateral_s_wave
				axial_twist = sin(twist_phase - t * TAU * 1.8) * 0.15 * drive_envelope

			prev_total_radial = rest_radial
			prev_total_lateral = rest_lateral

			# Swimming stroke pose (also uses S-wave instead of monotonic C-curve!)
			var swim_radial := 0.0
			var swim_lateral := 0.0
			if swim_blend > 0.001:
				if is_passive_tip:
					swim_radial = -prev_total_radial * 0.3
					swim_lateral = -prev_total_lateral * 0.3
				else:
					var scoop_s := bell_open * 0.14 * amp * sin(t * TAU * 1.25)
					var s_wave := sin((arm_t * 2.0 - t * 2.1) * TAU) * 0.14 * (0.4 + bell_open * 0.6) * amp
					swim_radial = scoop_s + s_wave
					swim_lateral = cos((arm_t * 2.0 - t * 2.1 + 0.25) * TAU) * 0.06 * (0.35 + bell_open * 0.65) * 0.95

			var final_radial := lerpf(rest_radial, swim_radial, swim_blend)
			var final_lateral := lerpf(rest_lateral, swim_lateral, swim_blend)
			var final_twist := lerpf(axial_twist, 0.0, swim_blend)

			var bend := (
				Quaternion(hinges[b] as Vector3, final_radial)
				* Quaternion(sways[b] as Vector3, final_lateral)
				* Quaternion(twists[b] as Vector3, final_twist)
			)
			skel.set_bone_pose_rotation(b, (rests[b] as Quaternion) * bend)

	return global_thrust


func _animate_swimming(intensity: float) -> float:
	var base_t := fmod(_phase, 1.0)
	var global_thrust := 0.0

	if base_t >= 0.42 and base_t <= 0.68:
		var u := (base_t - 0.42) / 0.26
		global_thrust = sin(u * PI)

	for s_idx in range(_skeletons.size()):
		var skel := _skeletons[s_idx]
		var rests: Array = _rest_poses[skel]
		var hinges: Array = _hinge_axes[skel]
		var sways: Array = _sway_axes[skel]
		var count := float(maxi(1, skel.get_bone_count()))

		var arm_t := fmod(_phase + _arm_phases[s_idx] + 1.0, 1.0)
		var amp := _arm_scales[s_idx] * intensity

		# 0.00..0.42: Flare open to scoop water (0 -> 1.0)
		# 0.42..0.64: Snap back to parallel bundle (1.0 -> 0.0)
		# 0.64..1.00: Parallel streamlined glide (0.0)
		var bell_open := 0.0
		if arm_t < 0.42:
			bell_open = sin((arm_t / 0.42) * PI * 0.5)
		elif arm_t < 0.64:
			bell_open = cos(((arm_t - 0.42) / 0.22) * PI * 0.5)

		var bone_count := skel.get_bone_count()
		var prev_angle := 0.0
		var prev_lateral := 0.0
		for b in range(bone_count):
			var t := float(b) / count
			var is_passive_tip := (b >= bone_count - 2)
			var angle := 0.0
			var lateral_wave := 0.0
			if is_passive_tip:
				angle = -prev_angle * 0.3
				lateral_wave = -prev_lateral * 0.3
			else:
				var scoop_s := bell_open * 0.14 * amp * sin(t * TAU * 1.25)
				var s_wave := sin((arm_t * 2.0 - t * 2.1) * TAU) * 0.14 * (0.4 + bell_open * 0.6) * amp
				angle = scoop_s + s_wave
				lateral_wave = cos((arm_t * 2.0 - t * 2.1 + 0.25) * TAU) * 0.06 * (0.35 + bell_open * 0.65) * intensity
			prev_angle = angle
			prev_lateral = lateral_wave

			var bend := Quaternion(hinges[b] as Vector3, angle) * Quaternion(sways[b] as Vector3, lateral_wave)
			skel.set_bone_pose_rotation(b, (rests[b] as Quaternion) * bend)

	return global_thrust


func _move_free_follow(delta: float) -> void:
	var player := _find_player()
	var ship_velocity := (player as CharacterBody3D).velocity if player is CharacterBody3D else Vector3.ZERO
	if _free_state == FreeState.CELEBRATE:
		_update_celebration(delta, player, ship_velocity)
		return

	var desired_velocity := Vector3.ZERO
	var effort := 0.0
	if is_instance_valid(player):
		var ship_basis := player.global_transform.basis.orthonormalized()
		var waypoint := _flock_waypoint(player, ship_basis)
		var to_waypoint := waypoint - global_position
		desired_velocity = ship_velocity + (to_waypoint * 1.6).limit_length(swim_speed)
		effort = smoothstep(2.0, 14.0, to_waypoint.length())
		var look_dir := (-ship_basis.z).lerp(to_waypoint.normalized(), effort)
		_steer_swim_attitude(look_dir, 1.0 - exp(-turn_speed * delta))

	# Feed forward the ship's motion and ease into the flock slot.
	_motion_velocity = _motion_velocity.lerp(desired_velocity, 1.0 - exp(-4.0 * delta))
	_motion_velocity = _avoid_ship_on_step(_motion_velocity, player, ship_velocity, delta)
	global_position += _motion_velocity * delta
	var target_blend := lerpf(0.25, 1.0, effort) if is_instance_valid(player) else 0.0
	_swim_blend = lerpf(_swim_blend, target_blend, 1.0 - exp(-3.5 * delta))
	_advance_phase(delta, lerpf(0.52, cycle_rate * 1.1, effort))
	var thrust := _animate_trapped(delta, _swim_blend)
	_update_head_rig(delta, _swim_blend, _get_swim_squeeze() * _swim_blend)
	_apply_mantle_breathing(lerpf(sin(_phase * TAU) * 0.085, (thrust - 0.3) * 0.09, _swim_blend), delta)


func _flock_waypoint(player: Node3D, ship_basis: Basis) -> Vector3:
	var ship_pos := player.global_position
	var slot := ship_pos + ship_basis * _flock_offset()
	var ray_origin := ship_pos
	var camera := player.get_node_or_null("Camera3D") as Camera3D
	if is_instance_valid(camera) and not camera.is_position_behind(slot):
		var view := camera.get_viewport().get_visible_rect()
		var screen_slot := camera.unproject_position(slot)
		var row := floorf(float(_flock_slot) / 3.0)
		var screen_y := GameData.OCTOPUS_FLOCK_SCREEN_Y + minf(row * 0.013, 0.05)
		screen_slot.y = view.position.y + view.size.y * screen_y
		slot = camera.project_position(screen_slot, -camera.to_local(slot).z)
		ray_origin = camera.global_position

	if player is CollisionObject3D:
		_room_ray.exclude = [(player as CollisionObject3D).get_rid()]
	var slot_hit := _flock_room_hit(ray_origin, slot)
	if not slot_hit.is_empty():
		# Shorten the view ray rather than raising the slot behind the hull.
		slot = (slot_hit["position"] as Vector3).move_toward(ray_origin, 1.0)
	var start := global_position - ship_pos
	var finish := slot - ship_pos
	if _clears_ship(start, finish):
		return slot

	# Try underneath first, then the nearer side and the opposite side.
	var side := -1.0 if start.dot(ship_basis.x) < 0.0 else 1.0
	var detours: Array[Vector3] = [Vector3(0, -12, 0), Vector3(side * 12.0, 0, 0), Vector3(-side * 12.0, 0, 0)]
	for local_detour in detours:
		var detour := ship_basis * local_detour
		if _clears_ship(start, detour) and _clears_ship(detour, finish):
			var world_detour := ship_pos + detour
			if _flock_room_hit(ship_pos, world_detour).is_empty() and _flock_room_hit(global_position, world_detour).is_empty():
				return world_detour

	# If already inside the clearance zone or boxed in, move away before rejoining.
	var away := start.normalized() if start.length_squared() > 0.0001 else ship_basis.x * side
	return global_position + away * SHIP_CLEARANCE


func _flock_room_hit(from: Vector3, to: Vector3) -> Dictionary:
	_room_ray.from = from
	_room_ray.to = to
	return get_world_3d().direct_space_state.intersect_ray(_room_ray)


func _clears_ship(from: Vector3, to: Vector3) -> bool:
	var closest := Geometry3D.get_closest_point_to_segment(Vector3.ZERO, from, to)
	return closest.length_squared() >= SHIP_CLEARANCE * SHIP_CLEARANCE


func _avoid_ship_on_step(next_velocity: Vector3, player: Node3D, ship_velocity: Vector3, delta: float) -> Vector3:
	if not is_instance_valid(player):
		return next_velocity
	var offset := global_position - player.global_position
	var relative_velocity := next_velocity - ship_velocity
	if _clears_ship(offset, offset + relative_velocity * delta):
		return next_velocity
	var distance := offset.length()
	var outward := offset / distance if distance > 0.001 else player.global_transform.basis.x.normalized()
	var closing_speed := minf(relative_velocity.dot(outward), 0.0)
	var escape_speed := minf(maxf(SHIP_CLEARANCE - distance, 0.0) * 4.0, swim_speed)
	return next_velocity + outward * (escape_speed - closing_speed)


func _update_celebration(delta: float, player: Node3D, ship_velocity: Vector3) -> void:
	_celebrate_elapsed = minf(_celebrate_elapsed + delta, CELEBRATION_DURATION)
	var progress := _celebrate_elapsed / CELEBRATION_DURATION
	var envelope := pow(sin(progress * PI), 2.0)
	var drift_t := minf(_celebrate_elapsed / RELEASE_DRIFT_DURATION, 1.0)
	# Integrate a quadratic velocity fade so the release carries momentum without a jump.
	var drift := _celebrate_entry_velocity * RELEASE_DRIFT_DURATION * (drift_t - drift_t * drift_t + drift_t * drift_t * drift_t / 3.0)
	var offset := drift + Vector3.UP * (envelope * 2.2)
	var dance_velocity := (offset - _celebrate_offset) / maxf(delta, 0.0001)
	global_position += _avoid_ship_on_step(dance_velocity, player, ship_velocity, delta) * delta
	_celebrate_offset = offset
	var spin := Basis(Vector3.UP, _celebrate_spin_dir * TAU * 2.0 * smoothstep(0.0, 1.0, progress))
	var bank := Basis(Vector3.BACK, sin(progress * TAU * 2.0) * envelope * 0.35)
	global_transform.basis = spin * _celebrate_basis * bank

	_swim_blend = lerpf(_swim_blend, 1.0, 1.0 - exp(-5.0 * delta))
	_advance_phase(delta, lerpf(cycle_rate * 1.1, 1.45, envelope))
	_animate_trapped(delta, _swim_blend)
	_update_head_rig(delta, _swim_blend, _get_swim_squeeze() * _swim_blend)
	_apply_mantle_breathing(sin(_phase * TAU * 2.0) * lerpf(0.07, 0.14, envelope), delta)

	if _celebrate_elapsed >= CELEBRATION_DURATION:
		_motion_velocity = Vector3.ZERO
		_free_state = FreeState.FOLLOW_FLOCK


func _claim_flock_slot() -> void:
	var used: Array[int] = []
	for other in get_tree().get_nodes_in_group(FLOCK_GROUP):
		if other is OctopusSwimmer and not other.is_queued_for_deletion():
			used.append((other as OctopusSwimmer)._flock_slot)
	_flock_slot = 0
	while _flock_slot in used:
		_flock_slot += 1
	add_to_group(FLOCK_GROUP)


func _flock_offset() -> Vector3:
	var lane := _flock_slot % 3
	var column := 0.0 if lane == 0 else (-1.0 if lane == 1 else 1.0)
	var row := floorf(float(_flock_slot) / 3.0)
	return Vector3(column * 7.0, 0.0, -34.0 - float(lane) * 4.5 - row * 4.0)


func _pick_new_swim_direction() -> void:
	_wander_timer = _rng.randf_range(2.8, 5.8)
	var dir := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.25, 0.35), _rng.randf_range(-1.0, -0.45)).normalized()
	_swim_dir = dir if dir.length_squared() > 0.01 else Vector3.FORWARD
