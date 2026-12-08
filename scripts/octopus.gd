class_name OctopusSwimmer
extends Node3D

@export var swim_speed: float = 20.0
@export var turn_speed: float = 2.4
@export var cycle_rate: float = 0.65
@export var cage_radius: float = 0.85

enum TrappedState { IDLE, PACE_AROUND, LOOK_AT_PLAYER }
enum FreeState { CELEBRATE, FOLLOW_FLOCK }

const CELEBRATION_DURATION := 1.6
const RELEASE_DRIFT_DURATION := 0.45
const FLOCK_GROUP := &"freed_octopus"
const SHIP_CLEARANCE := 5.5
const HEAD_AIM_LIMIT := 32.0 * PI / 180.0
const SHOULDER_RESPONSE := 25.0
const TIP_RESPONSE := 6.5
const ARM_GESTURE_LAG := 0.62
const ARM_MAX_STRAIN := 0.24
const IDLE_DRIFT_RADIUS := 1.1
const IDLE_DRIFT_RATE := 0.26

var is_trapped: bool = true
var _free_state: FreeState = FreeState.CELEBRATE
var _celebrate_elapsed: float = 0.0
var _celebrate_offset: float = 0.0
var _celebrate_basis: Basis = Basis.IDENTITY
var _celebrate_entry_speed: float = 0.0
var _celebrate_spin_dir: float = 1.0
var _motion_velocity: Vector3 = Vector3.ZERO
var _flock_slot: int = -1
var _room_ray := PhysicsRayQueryParameters3D.new()
var _escaping_tunnel := false

var _cage_exo: Node3D = null
var _trapped_state: TrappedState = TrappedState.IDLE
var _state_timer: float = 0.0

var _orbit_angle: float = 0.0
var _orbit_dir: float = 1.0
var _orbit_basis: Basis = Basis.IDENTITY
var _swim_blend: float = 0.0 # Smoothly blends between resting undulation (0.0) and swimming (1.0)

var _base_scale: Vector3 = Vector3.ONE

var _head_skeleton: Skeleton3D = null
var _head_rest_poses: Array[Quaternion] = []
var _head_unfold_axes: Array[Vector3] = []
var _head_aim_space := Basis.IDENTITY
var _head_heading := Vector3.ZERO
var _head_has_input := false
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
class ArmGeometry:
	var offsets := PackedVector3Array()
	var scales := PackedVector3Array()
	var arc := PackedFloat32Array()

var _arm_geometry: Array[ArmGeometry] = []
var _arm_phases: Array[float] = []
var _arm_scales: Array[float] = []
var _arm_chain_dirs: Array = [] # Lagged forward axes per bone, in world or tunnel space.
var _arm_bend_state: Array[PackedVector3Array] = []
var _arm_rng := RandomNumberGenerator.new()
var _gesturing_arms := Vector2i(-1, -1)
var _arm_gesture_age := 0.0
var _arm_gesture_duration := 0.0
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
	_collect_skeletons(self)
	if is_trapped and is_instance_valid(_cage_exo):
		global_position = _cage_exo.global_position + _cage_orbit_offset(cage_radius * IDLE_DRIFT_RADIUS)
	_prev_head_pos = global_position
	if _rng.randf() < 0.5:
		_enter_trapped_state(TrappedState.PACE_AROUND)
	else:
		_enter_trapped_state(TrappedState.IDLE)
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
		# The 3-bone head rig leads the eight 13-joint tentacle chains.
		if skel.get_bone_count() <= 4 and _head_skeleton == null:
			_head_skeleton = skel
			_head_rest_poses.clear()
			_head_unfold_axes.clear()
			for b in range(skel.get_bone_count()):
				_head_rest_poses.append(skel.get_bone_pose_rotation(b))
				var bone_global_basis := skel.global_transform.basis * skel.get_bone_global_pose(b).basis
				if b == 0:
					_head_aim_space = (bone_global_basis.inverse() * global_basis).orthonormalized()
				# global_transform.basis.x is the octopus's ear-to-ear pitch axis
				var local_pitch := (bone_global_basis.inverse() * global_transform.basis.x).normalized()
				_head_unfold_axes.append(local_pitch)
			for child in node.get_children():
				_collect_skeletons(child)
			return
		_skeletons.append(skel)
		_arm_phases.append(_rng.randf_range(-0.14, 0.14))
		_arm_scales.append(_rng.randf_range(0.78, 1.24))
		_arm_bias.append(_rng.randf_range(-0.05, 0.05))
		var geometry := ArmGeometry.new()
		var rest_length := 0.0
		var init_dirs: Array[Vector3] = []
		for b in range(skel.get_bone_count()):
			var offset := skel.get_bone_pose_position(b)
			if b > 0:
				rest_length += offset.length()
			geometry.offsets.append(offset)
			geometry.scales.append(skel.get_bone_pose_scale(b))
			geometry.arc.append(rest_length)
			init_dirs.append(Vector3.ZERO)
		if rest_length > 0.0:
			for b in range(geometry.arc.size()):
				geometry.arc[b] /= rest_length
		_arm_geometry.append(geometry)
		_arm_chain_dirs.append(init_dirs)
		var initial_bends := PackedVector3Array()
		initial_bends.resize(skel.get_bone_count())
		_arm_bend_state.append(initial_bends)

		var rests: Array[Quaternion] = []
		var hinges: Array[Vector3] = []
		var sways: Array[Vector3] = []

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

		_rest_poses[skel] = rests
		_hinge_axes[skel] = hinges
		_sway_axes[skel] = sways

	for child in node.get_children():
		_collect_skeletons(child)

func liberate() -> void:
	if not is_trapped:
		return
	var release_pose := global_transform
	is_trapped = false
	_free_state = FreeState.CELEBRATE
	_celebrate_elapsed = 0.0
	_celebrate_offset = 0.0
	_celebrate_basis = release_pose.basis.orthonormalized()
	_celebrate_entry_speed = maxf(_motion_velocity.dot(_celebrate_basis.y), 0.0)
	_celebrate_spin_dir = 1.0 if _rng.randf() > 0.5 else -1.0

	var scene_root := get_tree().current_scene
	if is_instance_valid(scene_root) and get_parent() != scene_root:
		reparent(scene_root)
	top_level = false
	global_transform = release_pose
	_claim_flock_slot()


func _physics_process(delta: float) -> void:
	if _escaping_tunnel:
		return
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
		TrappedState.IDLE:
			_state_timer = _rng.randf_range(3.0, 5.5)
		TrappedState.PACE_AROUND:
			_state_timer = _rng.randf_range(7.5, 11.5)
		TrappedState.LOOK_AT_PLAYER:
			_state_timer = _rng.randf_range(2.5, 4.2)

func _process_trapped(delta: float) -> void:
	if not is_instance_valid(_cage_exo):
		liberate()
		return
	if not top_level and _cage_exo.is_inside_tree():
		var start_position := global_position
		top_level = true
		global_position = start_position
		_prev_head_pos = start_position
		scale = _base_scale

	_state_timer -= delta
	if _state_timer <= 0.0:
		_pick_next_trapped_state()

	var cage_center := _cage_exo.global_position
	var player := _find_player()
	var to_player := player.global_position - global_position if is_instance_valid(player) else Vector3.ZERO
	var dist_to_player := to_player.length() if is_instance_valid(player) else INF
	var pacing := _trapped_state == TrappedState.PACE_AROUND
	var watching := _trapped_state == TrappedState.LOOK_AT_PLAYER
	_swim_blend = lerpf(_swim_blend, 1.0 if pacing else 0.0, clampf(delta * 2.2, 0.0, 1.0))
	_advance_phase(delta, cycle_rate * 0.9 if pacing else (0.48 if watching else 0.42))

	# All three states use the same tilted path, so a transition never sends the head across the center.
	var thrust := _get_swim_thrust()
	var angular_speed := lerpf(IDLE_DRIFT_RATE, 0.85 + thrust * 1.15, _swim_blend)
	_orbit_angle += angular_speed * _orbit_dir * delta
	var orbit_r := cage_radius * lerpf(IDLE_DRIFT_RADIUS, 2.0, _swim_blend)
	_move_trapped_toward(cage_center + _cage_orbit_offset(orbit_r), delta, lerpf(1.8, 4.5, _swim_blend))
	if watching:
		_roll_to_face(to_player, delta, 4.5)
		if dist_to_player >= 105.0:
			_enter_trapped_state(TrappedState.IDLE)
	elif not pacing and dist_to_player < 80.0 and _rng.randf() < delta * 0.65:
		_enter_trapped_state(TrappedState.LOOK_AT_PLAYER)

	_animate_trapped(delta, _swim_blend)
	var idle_breath := sin(_phase * TAU) * (0.06 if watching else 0.07)
	_apply_mantle_breathing(lerpf(idle_breath, (thrust - 0.3) * 0.09, _swim_blend), delta)
	_update_head_rig(delta, _swim_blend, _get_swim_squeeze() * _swim_blend)


func _cage_orbit_offset(radius: float) -> Vector3:
	return _orbit_basis * Vector3(cos(_orbit_angle) * radius, 0.0, sin(_orbit_angle) * radius)


func _move_trapped_toward(target: Vector3, delta: float, response: float) -> void:
	var to_target := target - global_position
	_motion_velocity = _head_first_velocity(to_target * response, delta, 10.0, 1.7)
	global_position += (_motion_velocity * delta).limit_length(to_target.length())


func _advance_phase(delta: float, target_rate: float) -> void:
	_phase_rate = lerpf(_phase_rate, target_rate, 1.0 - exp(-5.0 * delta))
	_phase += _phase_rate * delta


func _steering_frame() -> Basis:
	if _escaping_tunnel:
		return (get_parent() as Node3D).global_basis.orthonormalized()
	return Basis.IDENTITY


func _swing_between(from: Vector3, to: Vector3, max_angle: float, fallback_axis: Vector3) -> Quaternion:
	var axis := from.cross(to)
	var angle := atan2(axis.length(), clampf(from.dot(to), -1.0, 1.0))
	if angle < 0.000001:
		return Quaternion.IDENTITY
	if axis.length_squared() < 0.00000001:
		axis = fallback_axis.slide(from)
		if axis.length_squared() < 0.00000001:
			axis = Vector3.FORWARD.slide(from)
	return Quaternion(axis.normalized(), minf(angle, max_angle))


func _turn_swim_axis(direction: Vector3, delta: float, turn_multiplier: float = 1.0, preview: Vector3 = Vector3.ZERO) -> float:
	if direction.length_squared() < 0.00000001:
		return 1.0
	var target := direction.normalized()
	var attitude := global_basis.orthonormalized()
	var forward := attitude.y
	var frame := _steering_frame()
	var head_before := forward if _head_heading.is_zero_approx() else frame * _head_heading
	var on_rail := not preview.is_zero_approx()
	var head_goal := target
	if on_rail:
		head_goal = _swing_between(target, preview.normalized(), HEAD_AIM_LIMIT * 0.65, attitude.x) * target
	var head_target := _swing_between(forward, head_goal, HEAD_AIM_LIMIT, attitude.x) * forward
	var turn := turn_speed * turn_multiplier * delta
	_head_heading = frame.transposed() * (_swing_between(head_before, head_target, turn * 2.6, attitude.x) * head_before)
	_head_has_input = true

	# An already anticipated rail step can align exactly while the head looks into the next bend.
	var body_target := target if on_rail and head_before.dot(target) >= cos(HEAD_AIM_LIMIT) else head_before
	var step_angle := atan2(forward.cross(target).length(), clampf(forward.dot(target), -1.0, 1.0))
	var aligned_step := on_rail and body_target == target and step_angle <= turn
	var body_swing := Quaternion(forward, target) if aligned_step else _swing_between(forward, body_target, turn, attitude.x)
	var new_attitude := Basis(body_swing) * attitude
	var saved_scale := scale
	global_basis = new_attitude
	scale = saved_scale
	if aligned_step:
		return 1.0
	var alignment := new_attitude.y.dot(target)
	if alignment > 0.0 and new_attitude.y.cross(target).length_squared() < 0.0000000001:
		return 1.0
	return minf(alignment, 0.99999)


func _head_first_velocity(desired: Vector3, delta: float, response: float, turn_multiplier: float = 1.0) -> Vector3:
	var speed_target := desired.length()
	if speed_target < 0.01:
		return Vector3.ZERO
	var alignment := _turn_swim_axis(desired, delta, turn_multiplier)
	var drive := smoothstep(0.94, 0.998, alignment)
	var speed := lerpf(_motion_velocity.length(), speed_target, 1.0 - exp(-response * delta))
	return global_basis.y.normalized() * (speed * drive)


func _pick_next_trapped_state() -> void:
	if _trapped_state != TrappedState.IDLE:
		_enter_trapped_state(TrappedState.IDLE)
	else:
		_enter_trapped_state(TrappedState.PACE_AROUND)


func _roll_to_face(world_dir: Vector3, delta: float, look_rate: float) -> void:
	# The eyes face +Z. Look around without altering the +Y swim direction.
	var attitude := global_basis.orthonormalized()
	var look := world_dir.slide(attitude.y)
	if look.length_squared() < 0.0001:
		return
	var angle := attitude.z.signed_angle_to(look.normalized(), attitude.y)
	rotate_object_local(Vector3.UP, angle * (1.0 - exp(-look_rate * delta)))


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
	var frame := _steering_frame()
	var attitude := global_basis.orthonormalized()
	if _head_heading.is_zero_approx():
		_head_heading = frame.transposed() * attitude.y
	elif not _head_has_input:
		var aim := frame * _head_heading
		_head_heading = frame.transposed() * (_swing_between(aim, attitude.y, turn_speed * 2.6 * delta, attitude.x) * aim)
	_head_has_input = false
	if not is_instance_valid(_head_skeleton):
		return
	var local_heading := attitude.transposed() * (frame * _head_heading)
	var lead := _swing_between(Vector3.UP, local_heading, HEAD_AIM_LIMIT, Vector3.RIGHT)
	var head_lead := Quaternion.IDENTITY
	if lead.get_angle() > 0.00001:
		head_lead = Quaternion((_head_aim_space * lead.get_axis()).normalized(), lead.get_angle())
	_head_stretch = lerpf(_head_stretch, clampf(unfold_target, 0.0, 1.0), 1.0 - exp(-5.0 * delta))
	_head_squeeze = lerpf(_head_squeeze, squeeze_amount, 1.0 - exp(-12.0 * delta))
	for b in range(_head_skeleton.get_bone_count()):
		var rest := _head_rest_poses[b]
		var axis := _head_unfold_axes[b]
		# Positive pitch around +X lifts the backward-folded mantle straight up into the sleek swimming silhouette
		var bone_angle := (_head_stretch * 0.12) if b == 0 else (_head_stretch * 0.52)
		var bend := Quaternion(axis, bone_angle)
		_head_skeleton.set_bone_pose_rotation(b, rest * (head_lead * bend if b == 0 else bend))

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

func _get_swim_thrust() -> float:
	var base_t := fmod(_phase, 1.0)
	return sin(((base_t - 0.42) / 0.26) * PI) if base_t >= 0.42 and base_t <= 0.68 else 0.0


func _advance_arm_gesture(delta: float) -> void:
	_arm_gesture_age += delta
	if _gesturing_arms.x >= 0 and _arm_gesture_age < _arm_gesture_duration + ARM_GESTURE_LAG + 0.10:
		return
	var count := _skeletons.size()
	var first := _arm_rng.randi_range(0, count - 1)
	if count > 1 and first == _gesturing_arms.x:
		first = (first + _arm_rng.randi_range(1, count - 1)) % count
	var second := -1
	if count > 1 and _arm_rng.randf() < 0.35:
		second = (first + _arm_rng.randi_range(1, count - 1)) % count
	_gesturing_arms = Vector2i(first, second)
	_arm_gesture_duration = _arm_rng.randf_range(1.45, 2.35)
	_arm_gesture_age = -_arm_rng.randf_range(0.2, 0.65)


func _sample_arm_gesture(distance: float, onset: float) -> float:
	var progress := (_arm_gesture_age - onset - distance * ARM_GESTURE_LAG) / _arm_gesture_duration
	if progress <= 0.0 or progress >= 1.0:
		return 0.0
	if progress < 0.30:
		return -smoothstep(0.0, 0.30, progress)
	if progress < 0.66:
		return lerpf(-1.0, 1.0, smoothstep(0.30, 0.66, progress))
	return 1.0 - smoothstep(0.66, 1.0, progress)


func _animate_trapped(delta: float, swim_blend: float = 0.0) -> float:
	if _skeletons.is_empty():
		return _get_swim_thrust()
	_advance_arm_gesture(delta)
	var tracking_basis := _steering_frame().transposed() * global_basis.orthonormalized()
	var into_body := tracking_basis.transposed()

	for s_idx in range(_skeletons.size()):
		var skel := _skeletons[s_idx]
		var rests: Array = _rest_poses[skel]
		var hinges: Array = _hinge_axes[skel]
		var sways: Array = _sway_axes[skel]
		var geometry := _arm_geometry[s_idx]
		var chain_dirs: Array = _arm_chain_dirs[s_idx]
		var bends := _arm_bend_state[s_idx]
		var bone_count := skel.get_bone_count()
		var active := s_idx == _gesturing_arms.x or s_idx == _gesturing_arms.y
		var onset := 0.10 if s_idx == _gesturing_arms.y else 0.0
		var amp := _arm_scales[s_idx]
		var bias := _arm_bias[s_idx]

		var root_local := to_local(skel.global_transform * geometry.offsets[0])
		var radial_local := Vector3(root_local.x, 0.0, root_local.z).normalized()
		if radial_local.is_zero_approx():
			radial_local = Vector3.RIGHT
		var tangent_local := Vector3.DOWN.cross(radial_local).normalized()
		var leading_axis := tracking_basis.y if _head_heading.is_zero_approx() else _head_heading
		var segment_length_scale := 1.0
		var parent_width := 1.0

		for b in range(bone_count):
			var next := mini(b + 1, bone_count - 1)
			var t := float(geometry.arc[b])
			var segment_center := (t + geometry.arc[next]) * 0.5
			var proximal := 1.0 - smoothstep(0.12, 0.59, segment_center)
			var distal := smoothstep(0.42, 0.95, t)
			var gesture := amp * _sample_arm_gesture(segment_center, onset) if active else 0.0
			var curl_weight := clampf((geometry.arc[next] - t) * float(bone_count - 1), 0.28, 1.5)
			var fan := lerpf(0.13, 0.03, swim_blend) * proximal - 0.07 * distal
			var target_bend := Vector3(
				fan - gesture * (0.20 * proximal - 0.10 * distal),
				bias * (proximal + 0.45 * distal) + gesture * bias * (0.5 + distal),
				0.0
			) * curl_weight

			# Steering and a proximal gesture arrive first at the shoulder; the end follows.
			var response := lerpf(SHOULDER_RESPONSE, TIP_RESPONSE, smoothstep(0.0, 1.0, t))
			var follow_weight := 1.0 - exp(-response * delta)
			var old_axis: Vector3 = chain_dirs[b]
			var first_pose := old_axis.is_zero_approx()
			if first_pose:
				old_axis = leading_axis
			var trailing_axis := old_axis.lerp(leading_axis, follow_weight).normalized()
			if trailing_axis.is_zero_approx():
				trailing_axis = old_axis
			chain_dirs[b] = trailing_axis
			var turn_bend := into_body * leading_axis.cross(trailing_axis)
			leading_axis = old_axis

			target_bend += Vector3(turn_bend.dot(tangent_local), turn_bend.dot(radial_local), 0.0).limit_length(0.10)
			var filtered := target_bend if first_pose else bends[b].lerp(target_bend, follow_weight)
			bends[b] = filtered
			var bend := Quaternion(hinges[b] as Vector3, filtered.x) * Quaternion(sways[b] as Vector3, filtered.y)
			skel.set_bone_pose_rotation(b, (rests[b] as Quaternion) * bend)

			# Change segment length, not root position. Counter-scale width in the local X/Z plane.
			skel.set_bone_pose_position(b, geometry.offsets[b] * segment_length_scale)
			segment_length_scale = 1.0 + ARM_MAX_STRAIN * gesture * proximal
			var width := 1.0 / sqrt(segment_length_scale)
			var width_ratio := width / parent_width
			skel.set_bone_pose_scale(b, geometry.scales[b] * Vector3(width_ratio, 1.0, width_ratio))
			parent_width = width
		_arm_bend_state[s_idx] = bends

	return _get_swim_thrust()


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


func begin_tunnel_escape(tunnel: Node3D) -> bool:
	if is_trapped or _escaping_tunnel:
		return false
	_escaping_tunnel = true
	remove_from_group(FLOCK_GROUP)
	var into_tunnel := tunnel.global_basis.orthonormalized().transposed()
	_head_heading = into_tunnel * _head_heading
	for chain: Array in _arm_chain_dirs:
		for i in range(chain.size()):
			chain[i] = into_tunnel * (chain[i] as Vector3)
	reparent(tunnel)
	return true


func swim_tunnel_step(target: Vector3, delta: float, on_rail: bool, roll_step: float = 0.0, rail_preview: Vector3 = Vector3.ZERO) -> bool:
	var old_position := global_position
	var tunnel := get_parent() as Node3D
	var parent_basis := tunnel.global_basis
	var to_target := parent_basis * (target - position)
	var rail_advanced := false
	if on_rail:
		# Preview the next bend, but only move when +Y is aligned with this step.
		var preview := parent_basis * rail_preview
		if preview.is_zero_approx():
			preview = to_target
		if _turn_swim_axis(to_target, delta, 1.7, preview) >= 1.0 and bool(tunnel.call("swim_step_is_clear", position, target)):
			position = target
			rail_advanced = true
	else:
		var desired_velocity := (to_target * 1.8).limit_length(swim_speed * 1.8)
		var velocity := _head_first_velocity(desired_velocity, delta, 5.0, 1.7)
		var next := global_position + (velocity * delta).limit_length(to_target.length())
		if bool(tunnel.call("swim_step_is_clear", position, tunnel.to_local(next))):
			global_position = next
	if not is_zero_approx(roll_step):
		rotate_object_local(Vector3.UP, roll_step)

	_motion_velocity = (global_position - old_position) / maxf(delta, 0.0001)
	_head_vel = _head_vel.lerp(_motion_velocity, 1.0 - exp(-8.0 * delta))
	_update_blink(delta)
	var effort := smoothstep(0.5, swim_speed, _motion_velocity.length())
	_swim_blend = lerpf(_swim_blend, effort, 1.0 - exp(-3.5 * delta))
	_advance_phase(delta, lerpf(0.42, cycle_rate * 1.1, effort))
	var thrust := _animate_trapped(delta, _swim_blend)
	_update_head_rig(delta, _swim_blend, _get_swim_squeeze() * _swim_blend)
	_apply_mantle_breathing(lerpf(sin(_phase * TAU) * 0.07, (thrust - 0.3) * 0.09, _swim_blend), delta)
	return rail_advanced if on_rail else position.distance_squared_to(target) < 0.01


func _move_free_follow(delta: float) -> void:
	var player := _find_player()
	var ship_velocity := (player as CharacterBody3D).velocity if player is CharacterBody3D else Vector3.ZERO
	if _free_state == FreeState.CELEBRATE:
		_update_celebration(delta, player, ship_velocity)
		return

	var desired_velocity := Vector3.ZERO
	if is_instance_valid(player):
		var ship_basis := player.global_transform.basis.orthonormalized()
		var waypoint := _flock_waypoint(player, ship_basis)
		var to_waypoint := waypoint - global_position
		desired_velocity = ship_velocity + (to_waypoint * 1.6).limit_length(swim_speed)

	# Avoidance picks a heading; it must not add a sideways shove after the turn.
	desired_velocity = _avoid_ship_on_step(desired_velocity, player, ship_velocity, delta)
	_motion_velocity = _head_first_velocity(desired_velocity, delta, 4.0)
	var next := global_position + _motion_velocity * delta
	if _ship_step_is_clear(_motion_velocity, player, ship_velocity, delta) and _free_step_clears_tunnel(next):
		global_position = next
	else:
		_motion_velocity = Vector3.ZERO
	var effort := smoothstep(0.5, swim_speed, _motion_velocity.length())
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


func _free_step_clears_tunnel(next: Vector3) -> bool:
	var scene := get_tree().current_scene
	var tunnel := scene.get_node_or_null("RoomTunnel") as Node3D if is_instance_valid(scene) else null
	return not is_instance_valid(tunnel) or bool(tunnel.call("swim_step_is_clear", tunnel.to_local(global_position), tunnel.to_local(next)))


func _ship_step_is_clear(velocity: Vector3, player: Node3D, ship_velocity: Vector3, delta: float) -> bool:
	if not is_instance_valid(player):
		return true
	var offset := global_position - player.global_position
	var relative_motion := (velocity - ship_velocity) * delta
	if offset.length_squared() < SHIP_CLEARANCE * SHIP_CLEARANCE:
		return offset.dot(relative_motion) >= 0.0
	return _clears_ship(offset, offset + relative_motion)


func _update_celebration(delta: float, player: Node3D, ship_velocity: Vector3) -> void:
	_celebrate_elapsed = minf(_celebrate_elapsed + delta, CELEBRATION_DURATION)
	var progress := _celebrate_elapsed / CELEBRATION_DURATION
	var envelope := pow(sin(progress * PI), 2.0)
	var drift_t := minf(_celebrate_elapsed / RELEASE_DRIFT_DURATION, 1.0)
	# Carry only head-first momentum into the roll, with no sideways drift or bank.
	var drift := _celebrate_entry_speed * RELEASE_DRIFT_DURATION * (drift_t - drift_t * drift_t + drift_t * drift_t * drift_t / 3.0)
	var eased := smoothstep(0.0, 1.0, progress)
	var offset := drift + 2.2 * eased
	var dance_velocity := _celebrate_basis.y * ((offset - _celebrate_offset) / maxf(delta, 0.0001))
	var spin := Basis(Vector3.UP, _celebrate_spin_dir * TAU * 2.0 * eased)
	global_basis = _celebrate_basis * spin
	var next := global_position + dance_velocity * delta
	if _ship_step_is_clear(dance_velocity, player, ship_velocity, delta) and _free_step_clears_tunnel(next):
		global_position = next
	_celebrate_offset = offset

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
