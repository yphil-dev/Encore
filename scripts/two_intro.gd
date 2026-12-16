extends Node3D

const DRONE_ROSTER := [
	{ "name": "eye",  "path": "res://scenes/enemies/eye.tscn",  "scale_mult": 1.00 },
	{ "name": "quad", "path": "res://scenes/enemies/quad.tscn", "scale_mult": 0.90 },
	{ "name": "wing", "path": "res://scenes/enemies/wing.tscn", "scale_mult": 0.68 },
	# { "name": "tank", "path": "res://scenes/enemies/tank.tscn", "scale_mult": 0.56 },
]

@onready var _pivot_2: Node3D = $Pivot2
@onready var _tube_path: Path3D = $Pivot2/TubePath
@onready var _path_follow: PathFollow3D = $Pivot2/TubePath/PathFollow3D
@onready var _door_1: Marker3D = $Pivot2/TubePath/Door1
@onready var _door_2: Marker3D = $Pivot2/TubePath/Door2
@onready var _eye_stage: Node3D = $EyeStage

@export var rotation_period: float = 5.4
@export var rotations_inside: int = 3
@export var eye_scale: float = 0.016
@export_range(0.0, 1.0) var eye_intro_deploy_chance: float = 0.45

const EYE_BACKWARD_ENTRY_CHANCE := 0.25
const ENGINE_VOLUME_OFFSET := -12.0

var _drone: Node3D
var _active_drone_name: String = "eye"
var _active_drone_scale: float = 0.016
var _roster_index: int = 0
var _spin_phase: float = 0.0
var _spin_active: bool = true
var _sequence_running: bool = false
var _sequence_id: int = 0


func _ready() -> void:
	_path_follow.loop = false
	_path_follow.rotation_mode = PathFollow3D.ROTATION_NONE
	start_intro_sequence()


func _spawn_drone() -> void:
	if is_instance_valid(_drone):
		_drone.queue_free()
		_drone = null
	var next_idx := randi() % DRONE_ROSTER.size()
	if DRONE_ROSTER.size() > 1 and next_idx == _roster_index:
		next_idx = (next_idx + 1 + randi() % (DRONE_ROSTER.size() - 1)) % DRONE_ROSTER.size()
	_roster_index = next_idx
	var entry: Dictionary = DRONE_ROSTER[_roster_index]
	var packed := load(str(entry["path"])) as PackedScene
	if packed == null:
		return
	_drone = packed.instantiate() as Node3D
	_active_drone_name = str(entry.get("name", "eye"))
	if "engine_volume_offset_db" in _drone:
		_drone.set("engine_volume_offset_db", ENGINE_VOLUME_OFFSET)
	if "auto_focus" in _drone:
		_drone.set("auto_focus", false)
	if "align_to_velocity" in _drone:
		_drone.set("align_to_velocity", _active_drone_name != "wing")
	if _active_drone_name == "wing":
		if "max_pitch_tilt_deg" in _drone:
			_drone.set("max_pitch_tilt_deg", 0.0)
		if "max_roll_bank_deg" in _drone:
			_drone.set("max_roll_bank_deg", 5.0)
	_active_drone_scale = eye_scale * float(entry.get("scale_mult", 1.0))
	_eye_stage.add_child(_drone)
	_drone.scale = Vector3.ONE * _active_drone_scale
	_drone.global_position = Vector3(2.25, -0.175, 0.0)


func _exit_tree() -> void:
	stop_intro_sequence()


func stop_intro_sequence() -> void:
	_sequence_id += 1
	_sequence_running = false
	_spin_active = false
	if is_instance_valid(_drone):
		_drone.queue_free()
		_drone = null


func _process(delta: float) -> void:
	if not _spin_active or not is_instance_valid(_pivot_2):
		return
	_spin_phase = fmod(_spin_phase + delta / maxf(rotation_period, 0.5), 1.0)
	_pivot_2.rotation.y = _eval_dwell_yaw(_spin_phase)



func _smooth_tube_curve(tension: float = 0.32) -> void:
	if not is_instance_valid(_tube_path) or _tube_path.curve == null:
		return
	var c := _tube_path.curve
	var count := c.point_count
	if count < 3:
		return
	for i in range(1, count - 1):
		var prev_p := c.get_point_position(i - 1)
		var next_p := c.get_point_position(i + 1)
		var tangent := (next_p - prev_p) * (tension * 0.5)
		c.set_point_in(i, -tangent)
		c.set_point_out(i, tangent)


## Maps phase [0..1] -> [0..TAU] with a slow dwell plateau around 0 / TAU (facing the camera)
func _eval_dwell_yaw(u: float) -> float:
	var ease_u := u - sin(u * TAU) / TAU
	ease_u = ease_u - sin(ease_u * TAU) / TAU
	return ease_u * TAU


func start_intro_sequence(first_pass: bool = true) -> void:
	if _sequence_running:
		return
	_spin_active = true
	_sequence_id += 1
	_sequence_running = true
	_run_choreography(_sequence_id, first_pass)


func _get_door_ratio(door: Marker3D, fallback_ratio: float) -> float:
	if not is_instance_valid(door) or not is_instance_valid(_tube_path) or _tube_path.curve == null:
		return fallback_ratio
	var curve_len := _tube_path.curve.get_baked_length()
	if curve_len <= 0.0001:
		return fallback_ratio
	var offset := _tube_path.curve.get_closest_offset(door.position)
	return clampf(offset / curve_len, 0.0, 1.0)


func _run_choreography(run_id: int, first_pass: bool) -> void:
	_spawn_drone()
	if not is_instance_valid(_drone):
		_sequence_running = false
		return

	var from_right := randf() > 0.5

	var entry_door := _door_2 if from_right else _door_1
	var exit_door := _door_1 if from_right else _door_2
	var entry_ratio := _get_door_ratio(entry_door, 0.0 if from_right else 1.0)
	var exit_ratio := _get_door_ratio(exit_door, 1.0 if from_right else 0.0)

	var entry_y := entry_door.global_position.y if is_instance_valid(entry_door) else (-0.175 if from_right else -0.009)
	var start_x := 2.25 if from_right else -2.25
	var hover_x := 0.58 if from_right else -0.58
	var inward_dir := Vector3.LEFT if from_right else Vector3.RIGHT

	if _drone.get_parent() != _eye_stage:
		_drone.reparent(_eye_stage, false)
	_drone.scale = Vector3.ONE * _active_drone_scale
	_drone.global_position = Vector3(start_x, entry_y, 0.0)
	_drone.global_rotation = Vector3(0.0, PI * 0.5 if from_right else -PI * 0.5, 0.0)

	# 1. Smooth horizontal entry on Z = 0.0 (each drone class handles its own attitude)
	var hover_pos := Vector3(hover_x, entry_y, 0.0)
	var tw := create_tween()
	tw.tween_property(_drone, "global_position", hover_pos, 1.65).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	await tw.finished

	if run_id != _sequence_id:
		return
	if not is_instance_valid(_drone):
		return
	_drone.global_rotation.x = 0.0
	_drone.global_rotation.z = 0.0

	# 2. Only the opening Eye may deploy, and it must finish stowing before entering.
	var cannon: Node3D = null
	var stored_pose := Transform3D.IDENTITY
	if first_pass and _active_drone_name == "eye" and randf() < eye_intro_deploy_chance:
		cannon = _drone.get_node_or_null("EyeCannon") as Node3D
		if is_instance_valid(cannon):
			stored_pose = cannon.transform
			_drone.call("deploy_eye_cannon")
			while run_id == _sequence_id and is_instance_valid(_drone) and not bool(_drone.call("is_eye_cannon_ready")):
				await get_tree().process_frame
			if run_id != _sequence_id or not is_instance_valid(_drone):
				return
	await _eye_look_around(run_id, hover_pos, inward_dir)
	if run_id != _sequence_id or not is_instance_valid(_drone):
		return
	if is_instance_valid(cannon):
		_drone.call("store_eye_cannon")
		while run_id == _sequence_id and is_instance_valid(cannon) and not cannon.transform.is_equal_approx(stored_pose):
			await get_tree().process_frame
		if run_id != _sequence_id or not is_instance_valid(_drone):
			return

	# 3. Wait until the "2" faces front so the door aligns cleanly
	while _spin_phase > 0.12 and _spin_phase < 0.86:
		await get_tree().process_frame
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return

	# 4. Glide into the entry door
	_path_follow.progress_ratio = entry_ratio
	var door_world := entry_door.global_position if is_instance_valid(entry_door) else _path_follow.global_position
	if _active_drone_name == "eye":
		await _face_eye_entry(door_world, inward_dir)
		if run_id != _sequence_id or not is_instance_valid(_drone):
			return
		door_world = entry_door.global_position if is_instance_valid(entry_door) else _path_follow.global_position
	var enter_tw := create_tween()
	enter_tw.tween_property(_drone, "global_position", door_world, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await enter_tw.finished
	if run_id != _sequence_id:
		return
	if not is_instance_valid(_drone):
		return

	# 5. Follow TubePath world position inside Pivot2 for 3 full rotations
	var total_inside_time := rotation_period * float(maxi(rotations_inside, 1))
	await _patrol_inside_two(run_id, entry_ratio, exit_ratio, total_inside_time)
	if run_id != _sequence_id:
		return
	if not is_instance_valid(_drone):
		return

	# 6. Escape out the exit door and fly off the opposite side
	if _drone.has_method("eye_focus"):
		_drone.call("eye_focus", true, 40.0)
	elif _drone.has_method("charge_cannon"):
		_drone.call("charge_cannon", 1.1)

	var exit_y := _drone.global_position.y
	var exit_pos := Vector3(-start_x * 1.15, exit_y, 0.0)
	var exit_tw := create_tween()
	exit_tw.tween_property(_drone, "global_position", exit_pos, 1.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await exit_tw.finished

	if run_id != _sequence_id:
		return
	if is_instance_valid(_drone):
		if _drone.has_method("eye_focus"):
			_drone.call("eye_focus", false, 90.0)
		_drone.queue_free()
		_drone = null
	_sequence_running = false

	# Replay after a pause with the next drone in DRONE_ROSTER
	await get_tree().create_timer(4.5).timeout
	if run_id != _sequence_id:
		return
	if not is_inside_tree():
		return
	if not is_visible_in_tree():
		return
	start_intro_sequence(false)


func _face_eye_entry(door_world: Vector3, fallback: Vector3) -> void:
	var direction := (door_world - _drone.global_position).slide(Vector3.UP).normalized()
	if direction.is_zero_approx():
		direction = fallback
	if randf() < EYE_BACKWARD_ENTRY_CHANCE:
		direction = -direction
	var start_yaw := _drone.global_rotation.y
	var yaw := atan2(-direction.x, -direction.z) + deg_to_rad(randf_range(-9.0, 9.0))
	var entry_rotation := Vector3(0.0, start_yaw + angle_difference(start_yaw, yaw), 0.0)
	var turn := create_tween()
	turn.tween_property(_drone, "global_rotation", entry_rotation, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await turn.finished


func _patrol_inside_two(run_id: int, start_ratio: float, end_ratio: float, duration: float) -> void:
	# Wing never stops mid-air: continuous sweeping avionic flight with a figure-8 loop-back
	if _active_drone_name == "wing":
		await _wing_avionic_patrol(run_id, start_ratio, end_ratio, duration * 0.72)
		return

	var mid_a := lerpf(start_ratio, end_ratio, 0.42)
	var mid_b := lerpf(start_ratio, end_ratio, 0.78)
	var mid_back := lerpf(start_ratio, end_ratio, 0.30)

	var legs := [
		{ "to": mid_a, "move": duration * 0.19, "look": duration * 0.15 },
		{ "to": mid_b, "move": duration * 0.18, "look": duration * 0.15 },
		{ "to": mid_back, "move": duration * 0.16, "look": 0.0 },
		{ "to": end_ratio, "move": duration * 0.17, "look": 0.0 },
	]

	var cur_ratio := start_ratio
	for leg in legs:
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return
		var target_ratio: float = leg["to"]
		var move_dur: float = leg["move"]
		var look_dur: float = leg["look"]
		var dir_sign := signf(target_ratio - cur_ratio)
		if dir_sign == 0.0:
			dir_sign = 1.0

		var is_tank := _active_drone_name == "tank"
		var leg_sway := 0.06 if is_tank else 0.22
		var leg_trans := Tween.TRANS_SINE if is_tank else Tween.TRANS_QUART
		var leg_tw := create_tween()
		leg_tw.tween_method(func(r: float) -> void:
			_path_follow.progress_ratio = r
			if is_instance_valid(_drone):
				_drone.global_position = _path_follow.global_position
				if _active_drone_name != "quad":
					var u := absf(r - cur_ratio) / maxf(absf(target_ratio - cur_ratio), 0.0001)
					_drone.global_rotation.x = 0.0
					_drone.global_rotation.z = sin(u * PI) * leg_sway * dir_sign
		, cur_ratio, target_ratio, move_dur).set_trans(leg_trans).set_ease(Tween.EASE_IN_OUT)
		await leg_tw.finished
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return
		_drone.global_rotation.x = 0.0
		_drone.global_rotation.z = 0.0
		cur_ratio = target_ratio

		if look_dur > 0.05:
			await _inside_random_looks(run_id, look_dur)


func _wing_avionic_patrol(run_id: int, start_ratio: float, end_ratio: float, duration: float) -> void:
	# Intro Wing stays level: path movement provides hover while orientation uses yaw and slight roll only.
	var pass_1 := lerpf(start_ratio, end_ratio, 0.82)
	var pass_2 := lerpf(start_ratio, end_ratio, 0.35)
	var segments := [
		{ "from": start_ratio, "to": pass_1, "dur": duration * 0.42 },
		{ "from": pass_1, "to": pass_2, "dur": duration * 0.26 },
		{ "from": pass_2, "to": end_ratio, "dur": duration * 0.32 },
	]

	for seg in segments:
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return
		var r0: float = seg["from"]
		var r1: float = seg["to"]
		var seg_dur: float = seg["dur"]
		var prev_pos := _drone.global_position
		var last_msec := Time.get_ticks_msec()
		var seg_tw := create_tween()
		seg_tw.tween_method(func(r: float) -> void:
			_path_follow.progress_ratio = r
			if is_instance_valid(_drone):
				var now_msec := Time.get_ticks_msec()
				var dt := clampf(float(now_msec - last_msec) * 0.001, 0.001, 0.05)
				last_msec = now_msec

				var cur_pos := _path_follow.global_position
				_drone.global_position = cur_pos
				var flat_tangent := cur_pos - prev_pos
				flat_tangent.y = 0.0
				if flat_tangent.length_squared() > 0.0000002:
					var flat_fwd := flat_tangent.normalized()
					var target_basis := Transform3D().looking_at(flat_fwd, Vector3.UP).basis
					var cur_rot := _drone.global_transform.basis.orthonormalized()
					var angle_diff := cur_rot.get_rotation_quaternion().angle_to(target_basis.get_rotation_quaternion())
					var max_step := deg_to_rad(55.0) * dt
					var weight := 1.0 if angle_diff <= 0.0001 else minf(1.0, max_step / angle_diff)
					var s := _drone.scale
					_drone.global_transform.basis = cur_rot.slerp(target_basis, weight)
					_drone.scale = s
					var stabilized_rotation := _drone.global_rotation
					stabilized_rotation.x = 0.0
					stabilized_rotation.z = clampf(-flat_fwd.x * 0.08, -0.08, 0.08)
					_drone.global_rotation = stabilized_rotation
				prev_pos = cur_pos
		, r0, r1, seg_dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		await seg_tw.finished

	if is_instance_valid(_drone):
		_drone.global_rotation.x = 0.0
		_drone.global_rotation.z = 0.0


func _inside_random_looks(run_id: int, total_time: float) -> void:
	var remaining := total_time
	var prev_pos := _drone.global_position if is_instance_valid(_drone) else Vector3.ZERO
	while remaining > 0.15:
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return
		var step_time := minf(remaining, randf_range(0.45, 0.75))
		remaining -= step_time

		var cur_pos := _drone.global_position
		var travel_dir := cur_pos - prev_pos
		prev_pos = cur_pos
		if travel_dir.length_squared() < 0.00001:
			travel_dir = Vector3.RIGHT
		else:
			travel_dir = travel_dir.normalized()

		var is_tank := _active_drone_name == "tank"
		var is_quad := _active_drone_name == "quad"
		var is_steady := is_tank or is_quad

		# The Quad favors the camera; other drones keep their original look distribution.
		var cam_pos := _get_camera_look_point()
		var roll := randf()
		var look_at_cam := roll < (0.75 if is_quad else 0.45)
		var target_pt := cam_pos if look_at_cam else (
			cur_pos + travel_dir * 0.85 if roll < 0.80 else
			cur_pos - travel_dir * 0.85
		)
		if is_quad:
			target_pt.y = cur_pos.y
		elif is_steady:
			target_pt.y = lerpf(cur_pos.y, target_pt.y, 0.25)

		if _drone.has_method("eye_focus"):
			if look_at_cam:
				_drone.call("eye_focus", true, cur_pos.distance_to(cam_pos), 320.0, 1.35)
			else:
				_drone.call("eye_focus", true, 55.0, randf_range(40.0, 180.0), randf_range(0.9, 1.4))
		elif _drone.has_method("charge_cannon") and look_at_cam and randf() > 0.45:
			_drone.call("charge_cannon", step_time * 0.85)
		elif _drone.has_method("quad_scan") and randf() > 0.45:
			_drone.call("quad_scan", 1.0 if randf() > 0.5 else -1.0)

		var look_dir := (target_pt - cur_pos).normalized()
		if look_dir.length_squared() < 0.001:
			look_dir = Vector3.BACK
		var start_rot := _drone.global_transform.basis.orthonormalized()
		var end_basis := Transform3D().looking_at(look_dir, Vector3.UP).basis
		var target_scale := _drone.scale
		var snap_dur := minf(0.45 if is_tank else (0.32 if is_quad else 0.14), step_time * (0.75 if is_steady else 0.35))

		var look_tw := create_tween()
		look_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(_drone):
				_drone.global_position = _path_follow.global_position
				_drone.global_transform.basis = start_rot.slerp(end_basis, t)
				_drone.scale = target_scale
		, 0.0, 1.0, snap_dur).set_trans(Tween.TRANS_SINE if is_steady else Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT if is_steady else Tween.EASE_OUT)
		await look_tw.finished
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return

		var hold := maxf(0.0, step_time - snap_dur)
		if hold > 0.01:
			var hold_tw := create_tween()
			hold_tw.tween_method(func(_t: float) -> void:
				if is_instance_valid(_drone):
					_drone.global_position = _path_follow.global_position
			, 0.0, 1.0, hold)
			await hold_tw.finished

	if run_id != _sequence_id:
		return
	if not is_instance_valid(_drone):
		return
	if _drone.has_method("eye_focus"):
		_drone.call("eye_focus", false, 80.0)


func _get_camera_look_point() -> Vector3:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if is_instance_valid(cam):
		return cam.global_position
	return Vector3(0.0, 0.0, 3.0)


func _eye_look_around(run_id: int, base_pos: Vector3, inward_dir: Vector3) -> void:
	var is_tank := _active_drone_name == "tank"
	var is_quad := _active_drone_name == "quad"
	var is_wing := _active_drone_name == "wing"

	# Wing banks smoothly straight into the door without hovering mid-air
	if is_wing:
		if _drone.has_method("wing_bank"):
			_drone.call("wing_bank", 1.0 if inward_dir.x < 0.0 else -1.0, false)
		return

	# Quad keeps its roll scan while turning toward the viewer.
	if is_quad:
		if _drone.has_method("quad_scan"):
			_drone.call("quad_scan", 1.0)
		var to_camera := _get_camera_look_point() - base_pos
		var start_yaw := _drone.global_rotation.y
		var camera_yaw := atan2(-to_camera.x, -to_camera.z)
		var turn := create_tween()
		turn.tween_property(_drone, "global_rotation:y", start_yaw + angle_difference(start_yaw, camera_yaw), 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		turn.tween_interval(0.15)
		await turn.finished
		return

	if is_tank and _drone.has_method("charge_cannon"):
		_drone.call("charge_cannon", 0.95)

	var cam_pos := _get_camera_look_point()
	var looks: Array[Vector3] = [
		base_pos + inward_dir * 0.45 + Vector3(0.0, 0.06, 0.05),  # 1. Where it's going (the door)
		cam_pos,                                                   # 2. The Camera (viewer eye contact)
		base_pos - inward_dir * 0.45 + Vector3(0.0, 0.08, 0.15),  # 3. Where it came from
	]
	var focus_angles := [55.0, 340.0, 140.0]
	var focus_speeds := [1.4, 0.95, 1.25]
	for idx in range(looks.size()):
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return
		var is_cam := (idx == 1)
		if _drone.has_method("eye_focus"):
			var focus_dist := _drone.global_position.distance_to(cam_pos) if is_cam else 45.0
			_drone.call("eye_focus", true, focus_dist, focus_angles[idx], focus_speeds[idx])
		var target_pt: Vector3 = looks[idx]
		if is_tank:
			target_pt.y = _drone.global_position.y
		var start_rot := _drone.global_transform.basis.orthonormalized()
		var end_basis := Transform3D().looking_at((target_pt - _drone.global_position).normalized(), Vector3.UP).basis
		var target_scale := _drone.scale
		var turn_dur := 0.38 if is_tank else 0.14
		var hold_dur := (0.30 if is_cam else 0.16) if not is_tank else 0.22
		var look_tw := create_tween()
		look_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(_drone):
				_drone.global_transform.basis = start_rot.slerp(end_basis, t)
				_drone.scale = target_scale
		, 0.0, 1.0, turn_dur).set_trans(Tween.TRANS_SINE if is_tank else Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT if is_tank else Tween.EASE_OUT)
		await look_tw.finished
		if run_id != _sequence_id:
			return
		if not is_instance_valid(_drone):
			return
		await get_tree().create_timer(hold_dur).timeout
	if run_id != _sequence_id:
		return
	if not is_instance_valid(_drone):
		return
	if _drone.has_method("eye_focus"):
		_drone.call("eye_focus", false, 80.0)
