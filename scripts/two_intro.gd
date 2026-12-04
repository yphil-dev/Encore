extends Node3D

const EYE_SCENE: PackedScene = preload("res://scenes/enemies/eye.tscn")

@onready var _pivot_2: Node3D = $Pivot2
@onready var _tube_path: Path3D = $Pivot2/TubePath
@onready var _path_follow: PathFollow3D = $Pivot2/TubePath/PathFollow3D
@onready var _door_1: Marker3D = $Pivot2/TubePath/Door1
@onready var _door_2: Marker3D = $Pivot2/TubePath/Door2
@onready var _eye_stage: Node3D = $EyeStage

@export var rotation_period: float = 5.4
@export var rotations_inside: int = 3
@export var eye_scale: float = 0.016

var _eye: Node3D
var _spin_phase: float = 0.0
var _spin_active: bool = true
var _sequence_running: bool = false
var _sequence_id: int = 0


func _ready() -> void:
	_path_follow.loop = false
	_path_follow.rotation_mode = PathFollow3D.ROTATION_NONE
	# _smooth_tube_curve(0.32)
	start_intro_sequence()


func _spawn_eye() -> void:
	if is_instance_valid(_eye):
		_eye.queue_free()
		_eye = null
	_eye = EYE_SCENE.instantiate() as Node3D
	_eye.set("auto_focus", false)
	_eye_stage.add_child(_eye)
	_eye.scale = Vector3.ONE * eye_scale
	_eye.global_position = Vector3(2.25, -0.175, 0.0)


func _exit_tree() -> void:
	stop_intro_sequence()


func stop_intro_sequence() -> void:
	_sequence_id += 1
	_sequence_running = false
	_spin_active = false
	if is_instance_valid(_eye):
		_eye.queue_free()
		_eye = null
	if is_instance_valid(_eye_stage):
		for child in _eye_stage.get_children():
			child.queue_free()
	if is_instance_valid(_path_follow):
		for child in _path_follow.get_children():
			child.queue_free()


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


func start_intro_sequence() -> void:
	if _sequence_running:
		return
	_spin_active = true
	_sequence_id += 1
	_sequence_running = true
	_run_choreography(_sequence_id)


func _get_door_ratio(door: Marker3D, fallback_ratio: float) -> float:
	if not is_instance_valid(door) or not is_instance_valid(_tube_path) or _tube_path.curve == null:
		return fallback_ratio
	var curve_len := _tube_path.curve.get_baked_length()
	if curve_len <= 0.0001:
		return fallback_ratio
	var offset := _tube_path.curve.get_closest_offset(door.position)
	return clampf(offset / curve_len, 0.0, 1.0)


func _run_choreography(run_id: int) -> void:
	if not is_instance_valid(_eye):
		_spawn_eye()

	var from_right := randf() > 0.5

	var entry_door := _door_2 if from_right else _door_1
	var exit_door := _door_1 if from_right else _door_2
	var entry_ratio := _get_door_ratio(entry_door, 0.0 if from_right else 1.0)
	var exit_ratio := _get_door_ratio(exit_door, 1.0 if from_right else 0.0)

	var entry_y := entry_door.global_position.y if is_instance_valid(entry_door) else (-0.175 if from_right else -0.009)
	var start_x := 2.25 if from_right else -2.25
	var hover_x := 0.58 if from_right else -0.58
	var inward_dir := Vector3.LEFT if from_right else Vector3.RIGHT

	if _eye.get_parent() != _eye_stage:
		_eye.reparent(_eye_stage, false)
	_eye.scale = Vector3.ONE * eye_scale
	_eye.global_position = Vector3(start_x, entry_y, 0.06)
	_eye.global_rotation = Vector3(0.0, PI * 0.5 if from_right else -PI * 0.5, 0.0)

	# 1. Smooth horizontal entry from well off-screen (left or right randomly) with rot.x = 0 and gentle rot.z sway
	var hover_pos := Vector3(hover_x, entry_y, 0.06)
	var sway_sign := 1.0 if from_right else -1.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_eye, "global_position", hover_pos, 1.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(t: float) -> void:
		if is_instance_valid(_eye):
			_eye.global_rotation.x = 0.0
			_eye.global_rotation.z = sin(t * PI) * 0.16 * sway_sign
	, 0.0, 1.0, 1.55)
	await tw.finished
	if run_id != _sequence_id or not is_instance_valid(_eye):
		return
	_eye.global_rotation.x = 0.0
	_eye.global_rotation.z = 0.0

	# 2. Quick angular bird-like look-around before entering
	await _eye_look_around(run_id, hover_pos, inward_dir)
	if run_id != _sequence_id or not is_instance_valid(_eye):
		return

	# 3. Wait until the "2" faces front so the door aligns cleanly
	while _spin_phase > 0.12 and _spin_phase < 0.86:
		await get_tree().process_frame
		if run_id != _sequence_id or not is_instance_valid(_eye):
			return

	# 4. Crisp angular glide into the entry door (rot.x = 0, subtle rot.z bank)
	_path_follow.progress_ratio = entry_ratio
	var door_world := entry_door.global_position if is_instance_valid(entry_door) else _path_follow.global_position
	var enter_tw := create_tween().set_parallel(true)
	enter_tw.tween_property(_eye, "global_position", door_world, 0.38).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	enter_tw.tween_method(func(t: float) -> void:
		if is_instance_valid(_eye):
			_eye.global_rotation.x = 0.0
			_eye.global_rotation.z = sin(t * PI) * 0.22 * sway_sign
	, 0.0, 1.0, 0.38)
	await enter_tw.finished
	if run_id != _sequence_id or not is_instance_valid(_eye):
		return
	_eye.global_rotation.x = 0.0
	_eye.global_rotation.z = 0.0

	# 5. Keep Eye in EyeStage (uniform scale, never squashed by Pivot2) and follow TubePath world position!
	_eye.scale = Vector3.ONE * (eye_scale * 0.9)

	var total_inside_time := rotation_period * float(maxi(rotations_inside, 1))
	await _patrol_inside_two(run_id, entry_ratio, exit_ratio, total_inside_time)
	if run_id != _sequence_id or not is_instance_valid(_eye):
		return

	# 6. Escape out the exit door and fly off the opposite side (rot.x = 0 + rot.z sway)
	_eye.scale = Vector3.ONE * eye_scale
	_eye.global_rotation.x = 0.0
	if _eye.has_method("eye_focus"):
		_eye.call("eye_focus", true, 40.0)

	var exit_y := _eye.global_position.y
	var exit_pos := Vector3(-start_x * 1.15, exit_y + 0.05, 0.10)
	var exit_tw := create_tween().set_parallel(true)
	exit_tw.tween_property(_eye, "global_position", exit_pos, 1.15).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	exit_tw.tween_method(func(t: float) -> void:
		if is_instance_valid(_eye):
			_eye.global_rotation.x = 0.0
			_eye.global_rotation.z = sin(t * PI) * 0.24 * sway_sign
	, 0.0, 1.0, 1.15)
	await exit_tw.finished

	if run_id != _sequence_id:
		return
	if is_instance_valid(_eye):
		if _eye.has_method("eye_focus"):
			_eye.call("eye_focus", false, 90.0)
		_eye.queue_free()
		_eye = null
	_sequence_running = false

	# Replay after a pause only if this sequence wasn't stopped
	await get_tree().create_timer(4.5).timeout
	if run_id == _sequence_id and is_inside_tree() and is_visible_in_tree():
		start_intro_sequence()


func _patrol_inside_two(run_id: int, start_ratio: float, end_ratio: float, duration: float) -> void:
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
		if run_id != _sequence_id or not is_instance_valid(_eye):
			return
		var target_ratio: float = leg["to"]
		var move_dur: float = leg["move"]
		var look_dur: float = leg["look"]
		var dir_sign := signf(target_ratio - cur_ratio)
		if dir_sign == 0.0:
			dir_sign = 1.0

		var leg_tw := create_tween()
		leg_tw.tween_method(func(r: float) -> void:
			_path_follow.progress_ratio = r
			if is_instance_valid(_eye):
				_eye.global_position = _path_follow.global_position
				var u := absf(r - cur_ratio) / maxf(absf(target_ratio - cur_ratio), 0.0001)
				_eye.global_rotation.x = 0.0
				_eye.global_rotation.z = sin(u * PI) * 0.22 * dir_sign
		, cur_ratio, target_ratio, move_dur).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_IN_OUT)
		await leg_tw.finished
		if run_id != _sequence_id or not is_instance_valid(_eye):
			return
		_eye.global_rotation.x = 0.0
		_eye.global_rotation.z = 0.0
		cur_ratio = target_ratio

		if look_dur > 0.05:
			await _inside_random_looks(run_id, look_dur)


func _inside_random_looks(run_id: int, total_time: float) -> void:
	var remaining := total_time
	while remaining > 0.15 and run_id == _sequence_id and is_instance_valid(_eye):
		var step_time := minf(remaining, randf_range(0.45, 0.75))
		remaining -= step_time

		if _eye.has_method("eye_focus"):
			if randf() > 0.2:
				_eye.call("eye_focus", true, 50.0, randf_range(20.0, 360.0), randf_range(0.8, 1.6))
			else:
				_eye.call("eye_focus", false, 50.0, -1.0, randf_range(0.9, 1.5))

		var rand_dir := Vector3(
			randf_range(-1.0, 1.0),
			randf_range(-0.65, 0.65),
			randf_range(0.25, 1.0)
		).normalized()
		var start_rot := _eye.global_transform.basis.orthonormalized()
		var end_basis := Transform3D().looking_at(rand_dir, Vector3.UP).basis
		var target_scale := _eye.scale
		var snap_dur := minf(0.14, step_time * 0.35)

		var look_tw := create_tween()
		look_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(_eye):
				_eye.global_position = _path_follow.global_position
				_eye.global_transform.basis = start_rot.slerp(end_basis, t)
				_eye.scale = target_scale
		, 0.0, 1.0, snap_dur).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		await look_tw.finished
		if run_id != _sequence_id or not is_instance_valid(_eye):
			return

		var hold := maxf(0.0, step_time - snap_dur)
		if hold > 0.01:
			var hold_tw := create_tween()
			hold_tw.tween_method(func(_t: float) -> void:
				if is_instance_valid(_eye):
					_eye.global_position = _path_follow.global_position
			, 0.0, 1.0, hold)
			await hold_tw.finished

	if run_id == _sequence_id and is_instance_valid(_eye) and _eye.has_method("eye_focus"):
		_eye.call("eye_focus", false, 80.0)


func _eye_look_around(run_id: int, base_pos: Vector3, inward_dir: Vector3) -> void:
	var looks := [
		base_pos + inward_dir * 0.25 + Vector3(0.0, 0.14, 0.10),
		base_pos + Vector3(0.0, -0.02, 0.65),
		base_pos + inward_dir * 0.35,
	]
	var focus_angles := [55.0, 340.0, 140.0]
	var focus_speeds := [1.4, 0.95, 1.25]
	for idx in range(looks.size()):
		if run_id != _sequence_id or not is_instance_valid(_eye):
			return
		if _eye.has_method("eye_focus"):
			_eye.call("eye_focus", true, 45.0, focus_angles[idx], focus_speeds[idx])
		var target_pt: Vector3 = looks[idx]
		var start_rot := _eye.global_transform.basis.orthonormalized()
		var end_basis := Transform3D().looking_at((target_pt - _eye.global_position).normalized(), Vector3.UP).basis
		var target_scale := _eye.scale
		var look_tw := create_tween()
		look_tw.tween_method(func(t: float) -> void:
			if is_instance_valid(_eye):
				_eye.global_transform.basis = start_rot.slerp(end_basis, t)
				_eye.scale = target_scale
		, 0.0, 1.0, 0.14).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		await look_tw.finished
		if run_id != _sequence_id or not is_instance_valid(_eye):
			return
		await get_tree().create_timer(0.14).timeout
	if run_id == _sequence_id and is_instance_valid(_eye) and _eye.has_method("eye_focus"):
		_eye.call("eye_focus", false, 80.0)
