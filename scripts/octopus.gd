class_name OctopusSwimmer
extends Node3D

@export var swim_speed: float = 20.0
@export var turn_speed: float = 2.4
@export var cycle_rate: float = 0.65
@export var cage_radius: float = 0.85

enum TrappedState { IDLE, PACE_AROUND, LOOK_AT_PLAYER }
enum FreeState { CELEBRATE, FOLLOW_FLOCK, ALIGN_HOVER, HOVER }

const CELEBRATION_DURATION := 1.6
const RELEASE_DRIFT_DURATION := 0.45
const FLOCK_GROUP := &"freed_octopus"
const SHIP_CLEARANCE := 5.5
const BLOOD_MIST := preload("res://scripts/blood_mist.gd")
const DEATH_FADE_DURATION := 0.16

const FLOCK_LANE_CLEARANCE: float = 3.2
const FLOCK_SCREEN_SLOTS: int = 3

@export_group("Flock Formation")
@export var flock_height_offset: float = -35.0
@export var flock_height_row_step: float = -1.5
@export var flock_follow_distance: float = -22.0
@export var flock_follow_row_step: float = -7.0
@export var flock_side_spread: float = 7.0

const FLOCK_MAX_DIVE := 0.24
const FLOCK_MAX_CLIMB := 0.20
const FLOCK_HOVER_ARRIVAL := 1.2
const FLOCK_HOVER_ROLL_TIME := 2.8
const FLOCK_THRUST_DELAY := 0.5
const HEAD_AIM_LIMIT := 32.0 * PI / 180.0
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
var _hover_ship_heading := Vector3.FORWARD
var _hover_roll_time := 0.0
var _hover_roll_sign := 1.0
var _hover_blink_pending := false
var _room_ray := PhysicsRayQueryParameters3D.new()
static var _free_flock_frame := -1
static var _free_flock_members: Array[Node] = []
static var _flock_course_frame := -1
static var _flock_course_player := 0
static var _flock_course := Basis.IDENTITY
static var _flock_thrust_time := 0.0
static var _flock_advancing := false
var _escaping_tunnel := false
var _victory_scatter_course := Vector3.ZERO
var _victory_scatter_lane := Vector3.ZERO
var _victory_scatter_ship: Node3D
var _hit_points := 3
var _death_material_overrides: Dictionary[MeshInstance3D, Material] = {}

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
var _twist_axes: Dictionary = {} # Skeleton3D -> Array[Vector3]

var _arm_phases: Array[float] = []
var _arm_scales: Array[float] = []
var _arm_brains: Array[Dictionary] = []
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
	_apply_random_shader_offset(self, _rng.randf_range(0.0, 250.0))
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
	_celebrate_offset = 0.0
	_celebrate_basis = release_pose.basis.orthonormalized()
	_celebrate_entry_speed = maxf(_motion_velocity.dot(_celebrate_basis.y), 0.0)
	_celebrate_spin_dir = 1.0 if _rng.randf() > 0.5 else -1.0

	top_level = false
	var scene_root := get_tree().current_scene
	if is_instance_valid(scene_root) and get_parent() != scene_root:
		get_parent().remove_child(self)
		scene_root.add_child(self)
	global_position = release_pose.origin
	global_basis = _celebrate_basis
	scale = _base_scale
	_claim_flock_slot()
	GameData.octo_attack_signaled = true
	get_tree().call_group("enemies", "on_octo_liberated", release_pose.origin)


func can_take_enemy_fire() -> bool:
	return not is_trapped and not _escaping_tunnel and _hit_points > 0 and not is_queued_for_deletion()


func get_enemy_hit_radius() -> float:
	return maxf(cage_radius, 0.6)


func take_enemy_bolt_hit() -> void:
	if not can_take_enemy_fire():
		return
	_hit_points -= 1
	if _hit_points > 0:
		return

	remove_from_group(FLOCK_GROUP)
	set_physics_process(false)
	SFX.play("octo_death", 1.0, 0.0)
	BLOOD_MIST.spawn(get_tree().current_scene, global_position, 0.75)

	# Use a transparent material so the fade also works in Compatibility.
	var fade := StandardMaterial3D.new()
	fade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fade.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fade.albedo_color = Color(0.15, 0.55, 0.65, 0.8)
	for child in find_children("*", "MeshInstance3D", true, false):
		var mesh := child as MeshInstance3D
		_death_material_overrides[mesh] = mesh.material_override
		mesh.material_override = fade
	var tween := create_tween()
	tween.tween_property(fade, "albedo_color:a", 0.0, DEATH_FADE_DURATION)
	tween.tween_callback(_finish_death)


func _finish_death() -> void:
	hide()
	_restore_death_materials()
	queue_free()


func _exit_tree() -> void:
	_restore_death_materials()


func _restore_death_materials() -> void:
	for mesh in _death_material_overrides:
		if is_instance_valid(mesh):
			mesh.material_override = _death_material_overrides[mesh]
	_death_material_overrides.clear()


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


func _update_head_rig(delta: float, unfold_target: float, squeeze_amount: float, swivel_head: bool = true) -> void:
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
	var head_lead := Quaternion.IDENTITY
	if swivel_head:
		var local_heading := attitude.transposed() * (frame * _head_heading)
		var lead := _swing_between(Vector3.UP, local_heading, HEAD_AIM_LIMIT, Vector3.RIGHT)
		if lead.get_angle() > 0.00001:
			head_lead = Quaternion((_head_aim_space * lead.get_axis()).normalized(), lead.get_angle())
	_head_stretch = lerpf(_head_stretch, clampf(unfold_target, 0.0, 1.0), 1.0 - exp(-5.0 * delta))
	_head_squeeze = lerpf(_head_squeeze, squeeze_amount, 1.0 - exp(-12.0 * delta))
	for b in range(_head_skeleton.get_bone_count()):
		var rest := _head_rest_poses[b]
		var axis := _head_unfold_axes[b]
		# Positive pitch around +X lifts the backward-folded mantle straight up into the sleek swimming silhouette
		var bone_angle := _head_stretch * (0.52 if b > 0 else (0.12 if swivel_head else 0.0))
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
	if base_t >= 0.42:
		if base_t <= 0.68:
			return sin(((base_t - 0.42) / 0.26) * PI)
	return 0.0


static var _cached_cam: Camera3D = null


func _get_anim_step_multiplier() -> int:
	if _escaping_tunnel:
		return 1
	if not is_trapped:
		return 1
	if not is_instance_valid(_cached_cam):
		var vp := get_viewport()
		_cached_cam = vp.get_camera_3d() if vp != null else null
	if not is_instance_valid(_cached_cam):
		return 2
	var to_octo := global_position - _cached_cam.global_position
	var dist_sq := to_octo.length_squared()
	if dist_sq > 130.0 * 130.0:
		return 0
	if to_octo.dot(-_cached_cam.global_transform.basis.z) < -4.0:
		return 0
	if dist_sq > 55.0 * 55.0:
		return 4
	return 2


func _animate_trapped(delta: float, swim_blend: float = 0.0) -> float:
	var step := _get_anim_step_multiplier()
	if step == 0:
		return _get_swim_thrust()
	if step > 1:
		if ((Engine.get_physics_frames() + get_instance_id()) % step) != 0:
			return _get_swim_thrust()

	var eff_delta := delta * float(step)
	var vertical_drag := clampf(-_head_vel.y / maxf(1.0, cage_radius * 1.5), -1.0, 1.0)
	var do_swim := swim_blend > 0.001
	var blend_k := clampf(eff_delta * 1.1, 0.0, 1.0)

	for s_idx in range(_skeletons.size()):
		var skel := _skeletons[s_idx]
		var rests: Array = _rest_poses[skel]
		var hinges: Array = _hinge_axes[skel]
		var sways: Array = _sway_axes[skel]
		var twists: Array = _twist_axes[skel]
		var brain: Dictionary = _arm_brains[s_idx]
		var bone_count := skel.get_bone_count()
		var inv_count := 1.0 / float(maxi(1, bone_count))

		var b_timer: float = float(brain["timer"]) - eff_delta
		var b_speed: float = float(brain["speed"])
		var b_target_speed: float = float(brain["target_speed"])
		var b_spread: float = float(brain["spread"])
		var b_target_spread: float = float(brain["target_spread"])

		if b_timer <= 0.0:
			b_timer = _rng.randf_range(1.6, 3.6)
			b_target_speed = _rng.randf_range(0.38, 0.68)
			b_target_spread = _rng.randf_range(0.18, 0.44)

		b_speed = lerpf(b_speed, b_target_speed, blend_k)
		b_spread = lerpf(b_spread, b_target_spread, blend_k)

		var arm_phase: float = float(brain["phase"]) + eff_delta * b_speed * TAU
		var sway_phase: float = float(brain["sway_phase"]) + eff_delta * b_speed * 0.79 * TAU
		var twist_phase: float = float(brain["twist_phase"]) + eff_delta * b_speed * 0.53 * TAU

		brain["timer"] = b_timer
		brain["speed"] = b_speed
		brain["target_speed"] = b_target_speed
		brain["spread"] = b_spread
		brain["target_spread"] = b_target_spread
		brain["phase"] = arm_phase
		brain["sway_phase"] = sway_phase
		brain["twist_phase"] = twist_phase

		var wave_amp: float = float(brain["wave_amp"]) * 0.95
		var sway_amp: float = float(brain["sway_amp"])
		var freq_tau: float = TAU * maxf(float(brain["spatial_freq"]), 2.35)
		var lat_freq_tau: float = TAU * maxf(float(brain["lateral_freq"]), 2.0)
		var amp: float = _arm_scales[s_idx]

		var bell_open := 0.0
		var arm_t := 0.0
		if do_swim:
			arm_t = fmod(_phase + _arm_phases[s_idx] + 1.0, 1.0)
			if arm_t < 0.42:
				bell_open = sin((arm_t / 0.42) * PI * 0.5)
			elif arm_t < 0.64:
				bell_open = cos(((arm_t - 0.42) / 0.22) * PI * 0.5)

		var prev_total_radial := 0.0
		var prev_total_lateral := 0.0
		var posture_amp := b_spread * 0.22 + vertical_drag * 0.18
		for b in range(bone_count):
			var t := float(b) * inv_count
			var is_passive_tip := (b >= bone_count - 2)
			var rest_radial := 0.0
			var rest_lateral := 0.0
			var axial_twist := 0.0

			if is_passive_tip:
				rest_radial = -prev_total_radial * 0.35
				rest_lateral = -prev_total_lateral * 0.35
			else:
				var drive_env := sin(clampf((t + 0.12) / 0.92, 0.0, 1.0) * PI) * amp
				rest_radial = sin(t * TAU * 1.5) * posture_amp + sin(arm_phase - t * freq_tau) * wave_amp * drive_env
				rest_lateral = (
					cos(sway_phase - t * lat_freq_tau) * (sway_amp * 0.9)
					+ sin(sway_phase * 1.35 - t * 19.477874) * (sway_amp * 0.35)
				) * drive_env
				axial_twist = sin(twist_phase - t * 11.309734) * 0.15 * (drive_env / maxf(amp, 0.001))

			prev_total_radial = rest_radial
			prev_total_lateral = rest_lateral

			var final_radial := rest_radial
			var final_lateral := rest_lateral
			var final_twist := axial_twist
			if do_swim:
				var swim_radial := 0.0
				var swim_lateral := 0.0
				if is_passive_tip:
					swim_radial = -prev_total_radial * 0.3
					swim_lateral = -prev_total_lateral * 0.3
				else:
					var scoop_s := bell_open * 0.14 * amp * sin(t * TAU * 1.25)
					var s_wave := sin((arm_t * 2.0 - t * 2.1) * TAU) * 0.14 * (0.4 + bell_open * 0.6) * amp
					swim_radial = scoop_s + s_wave
					swim_lateral = cos((arm_t * 2.0 - t * 2.1 + 0.25) * TAU) * 0.06 * (0.35 + bell_open * 0.65) * 0.95
				final_radial = lerpf(rest_radial, swim_radial, swim_blend)
				final_lateral = lerpf(rest_lateral, swim_lateral, swim_blend)
				final_twist = lerpf(axial_twist, 0.0, swim_blend)

			var bend := (
				Quaternion(hinges[b] as Vector3, final_radial)
				* Quaternion(sways[b] as Vector3, final_lateral)
				* Quaternion(twists[b] as Vector3, final_twist)
			)
			skel.set_bone_pose_rotation(b, (rests[b] as Quaternion) * bend)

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
	if not can_take_enemy_fire():
		return false
	_escaping_tunnel = true
	remove_from_group(FLOCK_GROUP)
	var into_tunnel := tunnel.global_basis.orthonormalized().transposed()
	_head_heading = into_tunnel * _head_heading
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


func begin_victory_scatter(course: Vector3, group_center: Vector3, ship: Node3D) -> void:
	if not can_take_enemy_fire() or course.is_zero_approx():
		return
	_victory_scatter_course = course.normalized()
	_victory_scatter_lane = group_center.lerp(global_position, 0.8)
	_victory_scatter_ship = ship
	_motion_velocity = Vector3.ZERO
	_head_heading = global_basis.y.normalized()


func _step_victory_scatter(delta: float) -> void:
	var course := _victory_scatter_course
	var cruise := swim_speed * 1.35
	# Keep a little of each octo's lateral offset so a group swims together without merging.
	var lane_error := (_victory_scatter_lane - global_position).slide(course)
	var desired := course * cruise + (lane_error * 1.5).limit_length(cruise * 0.35)
	var wall := _flock_room_hit(global_position, global_position + desired.normalized() * 6.0)
	if not wall.is_empty():
		var normal: Vector3 = wall.get("normal", Vector3.UP)
		var tangent := desired.slide(normal)
		if tangent.length_squared() < 0.01:
			tangent = normal.cross(Vector3.UP)
			if tangent.length_squared() < 0.01:
				tangent = normal.cross(Vector3.FORWARD)
		desired = (tangent.normalized() + normal * 0.25).normalized() * cruise

	desired = _avoid_ship_on_step(desired, _victory_scatter_ship, Vector3.ZERO, 0.3)
	var velocity := _head_first_velocity(desired, delta, 7.0, 3.6)
	_motion_velocity = Vector3.ZERO
	var next := global_position + velocity * delta
	if _ship_step_is_clear(velocity, _victory_scatter_ship, Vector3.ZERO, delta) and _flock_room_hit(global_position, next).is_empty():
		global_position = next
		_motion_velocity = velocity


func _move_free_follow(delta: float) -> void:
	var player := _find_player()
	var ship_velocity := (player as CharacterBody3D).velocity if player is CharacterBody3D else Vector3.ZERO
	var scattering := not _victory_scatter_course.is_zero_approx()
	if scattering:
		_step_victory_scatter(delta)
	elif _free_state == FreeState.CELEBRATE:
		_update_celebration(delta, player, ship_velocity)
		return
	elif is_instance_valid(player):
		_update_free_formation(player, ship_velocity, delta)
	else:
		_free_state = FreeState.FOLLOW_FLOCK
		_motion_velocity = Vector3.ZERO

	var effort := smoothstep(0.6, 9.0, _motion_velocity.length())
	var target_blend := lerpf(0.25, 1.0, effort) if scattering or is_instance_valid(player) else 0.0
	_swim_blend = lerpf(_swim_blend, target_blend, 1.0 - exp(-3.5 * delta))
	_advance_phase(delta, lerpf(0.52, cycle_rate * 1.1, effort))
	var thrust := _animate_trapped(delta, _swim_blend)
	_update_head_rig(delta, _swim_blend, _get_swim_squeeze() * _swim_blend, false)
	_apply_mantle_breathing(lerpf(sin(_phase * TAU) * 0.085, (thrust - 0.3) * 0.09, _swim_blend), delta)


func _sample_flock_course(player: Node3D, ship_velocity: Vector3, delta: float) -> void:
	var frame := Engine.get_physics_frames()
	var player_id := player.get_instance_id()
	if _flock_course_frame == frame and _flock_course_player == player_id:
		return
	var current_course := player.global_basis.orthonormalized()
	if _flock_course_player != player_id or frame > _flock_course_frame + 1:
		_flock_course = current_course
		_flock_thrust_time = 0.0
	_flock_course_player = player_id
	_flock_course_frame = frame
	var forward_thrust := Input.get_action_strength(&"thrust") > 0.08
	_flock_thrust_time = minf(_flock_thrust_time + delta, FLOCK_THRUST_DELAY) if forward_thrust else 0.0
	_flock_advancing = _flock_thrust_time >= FLOCK_THRUST_DELAY - 0.00001 and ship_velocity.dot(-current_course.z) > 0.3
	if _flock_advancing:
		_flock_course = current_course


func _update_free_formation(player: Node3D, ship_velocity: Vector3, delta: float) -> void:
	var raw_fwd := -player.global_basis.z.slide(Vector3.UP).normalized()
	if raw_fwd.is_zero_approx():
		raw_fwd = Vector3.FORWARD
	var target_course := player.global_basis.orthonormalized()
	# Slower course lag creates a wider, more graceful flock turning arc
	_flock_course = _flock_course.orthonormalized().slerp(target_course, 1.0 - exp(-1.8 * delta))

	var waypoint := _flock_waypoint(player, _flock_course)
	var to_waypoint := waypoint - global_position
	var dist := to_waypoint.length()

	# Smoothly glide into slot with wider momentum carry-through
	var pull_speed := clampf(dist * 1.4, 0.0, 42.0)
	var pull_vel := (to_waypoint / dist) * pull_speed if dist > 0.15 else Vector3.ZERO
	var desired := ship_velocity + pull_vel + _free_flock_separation(_flock_course)

	var wall_hit := _flock_room_hit(global_position, global_position + desired.limit_length(40.0) * 0.25)
	if not wall_hit.is_empty():
		var normal: Vector3 = wall_hit["normal"]
		desired = desired.slide(normal) + normal * 2.0

	_motion_velocity = _motion_velocity.lerp(desired, 1.0 - exp(-2.4 * delta))
	global_position += _motion_velocity * delta

	# Continuously blend between head-first swim tilt and upright cruise posture (no hard threshold snap)
	var upright_basis := Basis.looking_at(raw_fwd, Vector3.UP, true)
	var target_basis := upright_basis
	var speed_sq := _motion_velocity.length_squared()
	if speed_sq > 0.25:
		var swim_head := _motion_velocity.normalized()
		var eye_hint := raw_fwd.slide(swim_head)
		if eye_hint.length_squared() < 0.001:
			eye_hint = global_basis.z.slide(swim_head)
		if eye_hint.length_squared() >= 0.001:
			eye_hint = eye_hint.normalized()
			var right_axis := swim_head.cross(eye_hint).normalized()
			var swim_basis := Basis(right_axis, swim_head, eye_hint).orthonormalized()
			var swim_weight := smoothstep(1.5, 16.0, dist) * smoothstep(1.0, 12.0, sqrt(speed_sq))
			target_basis = upright_basis.slerp(swim_basis, swim_weight).orthonormalized()

	var saved_scale := scale
	global_basis = global_basis.orthonormalized().slerp(target_basis, 1.0 - exp(-1.6 * delta))
	scale = saved_scale


func _schedule_hover_roll() -> void:
	_hover_roll_time = -_rng.randf_range(6.0, 16.0)
	_hover_roll_sign = -1.0 if _rng.randf() < 0.5 else 1.0
	_hover_blink_pending = _rng.randf() < 0.65


func _update_hover_roll(player: Node3D, delta: float) -> void:
	var before := clampf(_hover_roll_time / FLOCK_HOVER_ROLL_TIME, 0.0, 1.0)
	_hover_roll_time += delta
	if _hover_roll_time <= 0.0:
		return
	var after := minf(_hover_roll_time / FLOCK_HOVER_ROLL_TIME, 1.0)
	var roll := (smoothstep(0.0, 1.0, after) - smoothstep(0.0, 1.0, before)) * TAU * _hover_roll_sign
	var saved_scale := scale
	global_basis = global_basis.orthonormalized() * Basis(Vector3.UP, roll)
	scale = saved_scale
	if _hover_blink_pending:
		var camera := player.get_node_or_null("Camera3D") as Camera3D
		if is_instance_valid(camera):
			var toward_camera := (camera.global_position - global_position).slide(global_basis.y.normalized()).normalized()
			if global_basis.z.normalized().dot(toward_camera) > 0.94:
				_hover_blink_pending = false
				_blink_progress = maxf(_blink_progress, 0.24)
				_blink_timer = _rng.randf_range(2.8, 6.2)
	if after >= 1.0:
		_schedule_hover_roll()


func _step_free_flock(desired: Vector3, player: Node3D, ship_velocity: Vector3, delta: float) -> void:
	var speed_target := desired.length()
	var carried_speed := _motion_velocity.length()
	_motion_velocity = Vector3.ZERO
	if speed_target < 0.05:
		return

	var attitude := global_basis.orthonormalized()
	var forward := attitude.z.slide(Vector3.UP).normalized()
	if forward.is_zero_approx():
		forward = Vector3.FORWARD
	var lateral := desired.slide(Vector3.UP)
	if lateral.length_squared() < 0.01:
		lateral = forward * maxf(0.7, absf(desired.y) * 1.5)
	var goal := (lateral + Vector3.UP * clampf(desired.y, -lateral.length() * FLOCK_MAX_DIVE, lateral.length() * FLOCK_MAX_CLIMB)).normalized()
	var turn := turn_speed * 1.4 * delta
	var heading := _free_flock_heading(forward, goal, turn)
	_head_heading = heading
	_head_has_input = true
	var drive := lerpf(0.35, 1.0, smoothstep(0.0, 0.95, heading.dot(goal)))
	var speed := lerpf(carried_speed, speed_target * drive, 1.0 - exp(-6.0 * delta))
	var velocity := heading * speed
	if not _free_flock_step_is_clear(velocity, player, ship_velocity, delta):
		return
	if (velocity * delta).length_squared() < 0.000000001:
		return

	var flat_heading := Vector3(heading.x, 0.0, heading.z)
	if flat_heading.length_squared() > 0.0001:
		flat_heading = flat_heading.normalized()
		var target_yaw := atan2(flat_heading.x, flat_heading.z)
		var cur_yaw := atan2(attitude.z.x, attitude.z.z)
		var next_yaw := cur_yaw + clampf(angle_difference(cur_yaw, target_yaw), -turn, turn)
		var saved_scale := scale
		global_basis = Basis(Vector3.UP, next_yaw)
		scale = saved_scale
	global_position += velocity * delta
	_motion_velocity = velocity


func _free_flock_heading(from: Vector3, to: Vector3, turn: float) -> Vector3:
	var flat_from := from.slide(Vector3.UP).normalized()
	var flat_to := to.slide(Vector3.UP).normalized()
	if flat_from.is_zero_approx():
		flat_from = flat_to
	if flat_to.is_zero_approx():
		flat_to = flat_from
	if flat_from.is_zero_approx():
		return from
	var yaw := clampf(flat_from.signed_angle_to(flat_to, Vector3.UP), -turn, turn)
	var pitch := move_toward(asin(clampf(from.y, -1.0, 1.0)), asin(clampf(to.y, -1.0, 1.0)), turn)
	return flat_from.rotated(Vector3.UP, yaw) * cos(pitch) + Vector3.UP * sin(pitch)


func _free_flock_step_is_clear(velocity: Vector3, player: Node3D, ship_velocity: Vector3, delta: float) -> bool:
	var next := global_position + velocity * delta
	return _ship_step_is_clear(velocity, player, ship_velocity, delta) and _free_step_clears_tunnel(next) and _flock_room_hit(global_position, next).is_empty()


func _free_flock_separation(ship_basis: Basis) -> Vector3:
	var frame := Engine.get_physics_frames()
	if _free_flock_frame != frame:
		_free_flock_frame = frame
		_free_flock_members = get_tree().get_nodes_in_group(FLOCK_GROUP)
	var separation := Vector3.ZERO
	for node in _free_flock_members:
		if not is_instance_valid(node) or node == self or node.is_queued_for_deletion() or not node.is_in_group(FLOCK_GROUP) or not (node is OctopusSwimmer):
			continue
		var other := node as OctopusSwimmer
		var offset := global_position - other.global_position
		var distance := offset.length()
		if distance >= FLOCK_LANE_CLEARANCE:
			continue
		var away := offset.slide(Vector3.UP).normalized()
		if away.is_zero_approx():
			away = ship_basis.x * signf(float(_flock_slot - other._flock_slot))
		separation += away * (FLOCK_LANE_CLEARANCE - distance) * 2.0
	return separation.limit_length(swim_speed * 0.55)


func _flock_waypoint(player: Node3D, ship_basis: Basis) -> Vector3:
	var ship_pos := player.global_position
	var slot := ship_pos + ship_basis * _flock_offset()

	if player is CollisionObject3D:
		_room_ray.exclude = [(player as CollisionObject3D).get_rid()]
	for attempt in range(2):
		var hit := _flock_room_hit(ship_pos, slot)
		if hit.is_empty():
			break
		var normal: Vector3 = hit["normal"]
		var point: Vector3 = hit["position"]
		var margin := clampf(_base_scale.y * 0.36, 1.15, 2.5) if normal.y > 0.55 else 2.5
		slot += normal * maxf(margin - (slot - point).dot(normal), 0.0)
	if not _flock_room_hit(ship_pos, slot).is_empty():
		slot = global_position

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


func _project_free_slot(camera: Camera3D, slot: Vector3, screen_y: float) -> Vector3:
	var pixel := camera.unproject_position(slot)
	pixel.y = screen_y
	return camera.project_position(pixel, -camera.to_local(slot).z)


func _flock_room_hit(from: Vector3, to: Vector3) -> Dictionary:
	if from.distance_squared_to(to) < 0.00000001:
		return {}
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
	var aim_dir := (player.global_position - global_position).slide(Vector3.UP) if is_instance_valid(player) else Vector3(_celebrate_basis.z.x, 0.0, _celebrate_basis.z.z)
	if aim_dir.length_squared() < 0.0001:
		aim_dir = Vector3.FORWARD
	var target_upright := Basis.looking_at(aim_dir.normalized(), Vector3.UP, true)
	var leveled_basis := _celebrate_basis.slerp(target_upright, eased).orthonormalized()
	var spin := Basis(Vector3.UP, _celebrate_spin_dir * TAU * 2.0 * eased)
	var saved_scale := scale
	global_basis = leveled_basis * spin
	scale = saved_scale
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
		_motion_velocity = dance_velocity * 0.35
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
	var stagger := (0.5 if int(row) % 2 == 1 else -0.5) * 2.5
	return Vector3(
		column * (flock_side_spread + row * 3.5) + stagger,
		flock_height_offset + row * flock_height_row_step,
		flock_follow_distance - absf(column) * 3.0 + row * flock_follow_row_step
	)


func _pick_new_swim_direction() -> void:
	_wander_timer = _rng.randf_range(2.8, 5.8)
	var dir := Vector3(_rng.randf_range(-0.35, 0.35), _rng.randf_range(-0.25, 0.35), _rng.randf_range(-1.0, -0.45)).normalized()
	_swim_dir = dir if dir.length_squared() > 0.01 else Vector3.FORWARD


func _apply_random_shader_offset(node: Node, offset: float) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).set_instance_shader_parameter(&"time_offset", offset)
	for child in node.get_children():
		_apply_random_shader_offset(child, offset)
