class_name RoomTunnel
extends Node3D

signal prepare_next_room(tunnel: RoomTunnel)
signal tunnel_exited(tunnel: RoomTunnel)

const EDGE_WIDTH := 0.72
const EDGE_FADE_START := 35.0
const EDGE_FADE_END := 280.0
const EDGE_MIN_VISIBILITY := 0.12
const CURVE_SEGMENTS := 10
const GATE_APPROACH := 40.0
const EXIT_CLEARANCE := 4.0
const REWARD_FIRST_DISTANCE := 6.0
const REWARD_SPACING := 30.0
const REWARD_SCALE := 0.4
const REWARD_PICKUP_RADIUS := 2.5
const CELL_CORNERS: Array[Vector2] = [
	Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5),
]
const CELL_SIDES: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const FLOCK_CRUISE_SPEED := 68.0
const FLOCK_ACCELERATION := 58.0
const HATCH_SPREAD_RADIUS := 0.36
const HATCH_SPREAD_ANGLE := 2.39996323
const HATCH_MARKED_CELLS := 32
const HATCH_AUDIO := preload("res://audio/watoowatoo.wav")
const HATCH_AUDIO_FADE := 1.1
const CAMERA_WALL_MARGIN := 0.45
const CAMERA_SHELL_LAYER := 1 << 30

class EscapeSwimmer:
	var octopus: OctopusSwimmer
	var progress := 0.0
	var speed := 0.0
	var joined := false
	var crossed := false
	var hatch_offset := Vector3.ZERO
	var lane := 0.0
	var phase := 0.0
	var time := 0.0
	var cruise_scale := 1.0
	var roll_sign := 1.0

var _escape_leg_start := -1
var _escape_leg_end := -1
var _escape_cell := Vector2i.ZERO
var _escape_side := 0
var _escape_center := Vector3.ZERO
var _escape_normal := Vector3.ZERO
var _escape_axis := Vector3.ZERO
var _escape_rail := Curve3D.new()
var _escape_turn_distance := 0.0
var _escape_length := 0.0
var _escape_flock: Array[EscapeSwimmer] = []
var _next_cage_cell: Dictionary = {}
var _hatch_sheen: ShaderMaterial
var _hatch_pulse := 0.0
var _hatch_audio: AudioStreamPlayer3D
var _hatch_audio_fading := false
var _flock_dispatched := false
var _rescue_sector := 1
var _octos_saved := 0
var _final_leg_start := Vector3.ZERO
var _reward_root: Node3D
var _retiring := false
var _entrance_cap: MeshInstance3D
var _entrance_faces := PackedVector3Array()
var _hatch_barrier := PackedVector3Array()

var _cell_offsets: Array[Vector2i] = []
var _cell_size := 20.0
var _rings: Array[Transform3D] = []
var _spans: Array[Dictionary] = []
var _player: Node3D
var _wall_material: StandardMaterial3D
var _vertex_material: ShaderMaterial
var _prepare_span := 0

var _inside: bool = false
var _prepared: bool = false
var _exited: bool = false
var _ring_distances: Array[float] = []
var _crossfade_prepared: bool = false

var _last_safe_position := Vector3.ZERO
var _exit_local_transform := Transform3D.IDENTITY
var _camera_sphere := SphereShape3D.new()
var _camera_query := PhysicsShapeQueryParameters3D.new()


func setup(
	breach_transform: Transform3D,
	cell_offsets: Array[Vector2i],
	cell_size: float,
	leg_lengths: Vector3,
	vertex_color: Color,
	curved_turn_count: int,
	player: Node3D,
	source_sphere_radius: float = 0.0
) -> void:
	global_transform = breach_transform
	_cell_offsets = cell_offsets.duplicate()
	_cell_size = cell_size
	_player = player
	_rescue_sector = GameData.current_level
	# Contain after the ship moves, before the frame is drawn.
	process_physics_priority = 1

	_wall_material = StandardMaterial3D.new()
	_wall_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wall_material.albedo_color = Color(vertex_color.r * 0.28, vertex_color.g * 0.28, vertex_color.b * 0.28)
	_vertex_material = _make_vertex_material(vertex_color)

	_build_path(leg_lengths, curved_turn_count, source_sphere_radius)
	_build_escape_rail()
	_build_shell()
	_build_escape_beam(vertex_color)
	_start_hatch_audio()


func _physics_process(delta: float) -> void:
	_update_escape_flock(delta)
	if _hatch_pulse > 0.0:
		_hatch_pulse = move_toward(_hatch_pulse, 0.0, delta * 1.7)
		_hatch_sheen.set_shader_parameter("pulse", _hatch_pulse)
	if not is_instance_valid(_player) or _exited or _spans.is_empty():
		return
	var position := to_local(_player.global_position)
	var span := _find_span(position)
	if span >= 0:
		_inside = true
		_last_safe_position = position
		if not _flock_dispatched:
			_dispatch_flock()
		if not _crossfade_prepared:
			_crossfade_prepared = true
			SFX.prepare_tunnel_crossfade(GameData.current_level + 1)
		SFX.set_tunnel_crossfade(_compute_normalized_progress(position, span))
		if not _prepared and span >= _prepare_span:
			_prepared = true
			prepare_next_room.emit(self)
		_constrain_camera()
		return

	if not _inside:
		return
	var exit_pos := _exit_local_transform.affine_inverse() * position
	if _prepared and exit_pos.z >= EXIT_CLEARANCE and _in_aperture(exit_pos):
		_constrain_camera()
		_exited = true
		SFX.commit_tunnel_crossfade()
		tunnel_exited.emit(self)
	elif not _prepared and position.z < _rings[0].origin.z and _in_aperture(position):
		# The source room is still connected, so the player can back out.
		_inside = false
		if _crossfade_prepared:
			SFX.set_tunnel_crossfade(0.0)
	elif not (_prepared and exit_pos.z >= 0.0 and _in_aperture(exit_pos)):
		_player.global_position = to_global(_last_safe_position)
		if _player is CharacterBody3D:
			(_player as CharacterBody3D).velocity = Vector3.ZERO
		_constrain_camera()


func retire_after_flock() -> void:
	if is_instance_valid(_reward_root):
		_reward_root.queue_free()
		_reward_root = null
	if _escape_flock.is_empty():
		_fade_hatch_audio()
		if not _hatch_audio_is_playing():
			queue_free()
			return
	_retiring = true
	# Stop acting as the active tunnel while the remaining swimmers finish.
	name = "DepartingFlockTunnel"
	for child in get_children():
		if child is StaticBody3D:
			child.set_deferred("collision_layer", 0)
			child.set_deferred("collision_mask", 0)


func allows_passage(world_position: Vector3) -> bool:
	if _exited:
		return false
	var position := to_local(world_position)
	if _find_span(position) >= 0:
		return true
	if not _prepared and position.z >= _rings[0].origin.z - GATE_APPROACH and position.z < _rings[0].origin.z:
		return _in_aperture(position)
	if _prepared:
		var exit_pos := _exit_local_transform.affine_inverse() * position
		return exit_pos.z >= 0.0 and exit_pos.z <= EXIT_CLEARANCE + _cell_size and _in_aperture(exit_pos)
	return false


func align_exit_to_next_room(next_room_shape: String) -> void:
	var target_position := Vector3(0.0, 80.0, -126.0)
	if next_room_shape == "sphere":
		# End the tube inside the sphere's playable radius, across its entire aperture.
		var playable_radius := 145.0
		var corner_radius := _aperture_radius()
		target_position = Vector3(0.0, 0.0, -sqrt(maxf(0.0, playable_radius * playable_radius - corner_radius * corner_radius)))
	var target_exit := Transform3D(Basis.IDENTITY, target_position)
	var delta_transform := target_exit * (global_transform * _exit_local_transform).affine_inverse()
	global_transform = delta_transform * global_transform
	if is_instance_valid(_player):
		_player.global_transform = delta_transform * _player.global_transform
		if _player is CharacterBody3D:
			var ship := _player as CharacterBody3D
			ship.velocity = delta_transform.basis * ship.velocity
	# This end no longer leads to the old room after the swap.
	var cap := PackedVector3Array()
	for cell in _cell_offsets:
		var points := _cell_ring(_rings[0], cell)
		_add_quad(cap, points[0], points[1], points[2], points[3])
	_entrance_faces = cap
	_entrance_cap = _add_shell_surface(cap, "DisconnectedEntrance")
	_entrance_cap.visible = _escape_flock.is_empty()


func get_entry_cells() -> Array[Vector2i]:
	return _cell_offsets.duplicate()


func get_cell_size() -> float:
	return _cell_size


func get_exit_transform() -> Transform3D:
	return global_transform * _exit_local_transform


func _in_aperture(position: Vector3) -> bool:
	var point := Vector2(position.x, position.y) / _cell_size
	for cell in _cell_offsets:
		var offset := (point - Vector2(cell)).abs()
		if maxf(offset.x, offset.y) <= 0.5001:
			return true
	return false


func _aperture_radius() -> float:
	var radius := 0.0
	for cell in _cell_offsets:
		for corner in CELL_CORNERS:
			radius = maxf(radius, (Vector2(cell) + corner).length() * _cell_size)
	return radius


func _build_path(leg_lengths: Vector3, curved_turn_count: int, source_sphere_radius: float) -> void:
	var lengths: Array[int] = [maxi(1, roundi(leg_lengths.x)), maxi(1, roundi(leg_lengths.y))]
	if roundi(leg_lengths.z) > 0:
		lengths.append(roundi(leg_lengths.z))
	curved_turn_count = clampi(curved_turn_count, 0, lengths.size() - 1)

	if source_sphere_radius > 0.0:
		var radius := source_sphere_radius - 10.0
		var corner_radius := _aperture_radius()
		var inner_z := sqrt(maxf(0.0, radius * radius - corner_radius * corner_radius))
		_rings.append(Transform3D(Basis.IDENTITY, Vector3.BACK * (inner_z - source_sphere_radius)))
	var start := Transform3D.IDENTITY
	_rings.append(start)
	var direction := Basis.IDENTITY
	for leg in range(lengths.size()):
		var last_leg := leg == lengths.size() - 1
		if last_leg:
			_final_leg_start = start.origin
		var next_direction := direction if last_leg else _turned_basis(direction, randi_range(0, 3))
		var curved_turn := not last_leg and leg < curved_turn_count
		var steps := lengths[leg]
		if not curved_turn:
			# A very short configured leg still has to fit both mitered ends.
			var start_skew := _ring_skew(start.basis, direction.z)
			var end_skew := 0.0 if last_leg else _ring_skew(_miter_basis(direction, next_direction), direction.z)
			steps = maxi(steps, ceili((start_skew + end_skew) / _cell_size) + 1)
		var end_position := start.origin + direction.z * (steps * _cell_size)
		if leg == 1:
			_escape_leg_start = _rings.size() - 1
			_escape_leg_end = _escape_leg_start + steps
			_choose_escape_cell(direction, start.origin.lerp(end_position, 0.5))
		var end_basis := direction if last_leg or curved_turn else _miter_basis(direction, next_direction)
		for step in range(1, steps + 1):
			var t := float(step) / float(steps)
			# Interpolate along the whole leg so the inside edge cannot fold back at a miter.
			var basis := Basis(start.basis.x.lerp(end_basis.x, t), start.basis.y.lerp(end_basis.y, t), direction.z)
			_rings.append(Transform3D(basis, start.origin.lerp(end_position, t)))
		if leg == lengths.size() - 2:
			_prepare_span = maxi(0, _rings.size() - 3)
		if curved_turn:
			_add_curve(end_position, direction, next_direction)
		start = _rings.back()
		direction = next_direction
	_exit_local_transform = Transform3D(direction, _rings.back().origin)

	_ring_distances.clear()
	var accum_dist := 0.0
	for i in range(_rings.size()):
		if i > 0:
			accum_dist += _rings[i - 1].origin.distance_to(_rings[i].origin)
		_ring_distances.append(accum_dist)


func _choose_escape_cell(basis: Basis, leg_center: Vector3) -> void:
	_escape_side = randi_range(0, 3)
	var side := CELL_SIDES[_escape_side]
	var outermost := -INF
	var candidates: Array[Vector2i] = []
	for cell in _cell_offsets:
		var edge := Vector2(side).dot(Vector2(cell))
		if edge > outermost:
			outermost = edge
			candidates.clear()
		if edge == outermost:
			candidates.append(cell)
	if candidates.is_empty():
		return
	_escape_cell = candidates.pick_random()
	_escape_axis = basis.z
	_escape_normal = basis.x * float(side.x) + basis.y * float(side.y)
	_escape_center = leg_center + (basis.x * float(_escape_cell.x) + basis.y * float(_escape_cell.y) + _escape_normal * 0.5) * _cell_size


func _build_escape_rail() -> void:
	if _escape_normal.is_zero_approx():
		return
	var corner := _escape_center - _escape_normal * (_cell_size * 0.5)
	var turn_start := corner - _escape_axis * (_cell_size * 0.35)
	for index in range(_escape_leg_end):
		var ring := _rings[index]
		if index >= _escape_leg_start and (_rings[index].origin - corner).dot(_escape_axis) >= -_cell_size * 0.8:
			break
		_escape_rail.add_point(ring * (Vector3(_escape_cell.x, _escape_cell.y, 0) * _cell_size))
	_escape_rail.add_point(turn_start)
	_escape_turn_distance = _escape_rail.get_baked_length()
	var turn_end := corner + _escape_normal * (_cell_size * 0.35)
	for step in range(1, 7):
		var t := float(step) / 6.0
		_escape_rail.add_point(turn_start.lerp(corner, t).lerp(corner.lerp(turn_end, t), t))
	_escape_rail.add_point(_escape_center + _escape_normal * (_cell_size * 0.8))
	_escape_length = _escape_rail.get_baked_length()

	# Route between adjoining cells rather than cutting diagonally through a concave bend.
	var connected: Array[Vector2i] = [_escape_cell]
	_next_cage_cell[_escape_cell] = _escape_cell
	var index := 0
	while index < connected.size():
		var cell := connected[index]
		for side in CELL_SIDES:
			var neighbor := cell + side
			if neighbor in _cell_offsets and not _next_cage_cell.has(neighbor):
				_next_cage_cell[neighbor] = cell
				connected.append(neighbor)
		index += 1


func _dispatch_flock() -> void:
	_flock_dispatched = true
	if _escape_length <= 0.0:
		return
	var flock := get_tree().get_nodes_in_group(OctopusSwimmer.FLOCK_GROUP)
	var hatch_width := _escape_axis.cross(_escape_normal) * _cell_size
	var hatch_length := _escape_axis * _cell_size
	for node in flock:
		if not (node is OctopusSwimmer) or node.is_queued_for_deletion():
			continue
		var octopus := node as OctopusSwimmer
		var local_position := to_local(octopus.global_position)
		var entry := EscapeSwimmer.new()
		entry.octopus = octopus
		entry.phase = randf() * TAU
		var index := _escape_flock.size()
		entry.lane = float((index % 3) - 1) * _cell_size * 0.20
		entry.cruise_scale = randf_range(0.78, 1.19)
		entry.roll_sign = -1.0 if randf() < 0.5 else 1.0
		# Spread paths over the plane of the opening; none of them need a reservation.
		if flock.size() > 1:
			var angle := float(index) * HATCH_SPREAD_ANGLE
			var radius := HATCH_SPREAD_RADIUS * sqrt((float(index) + 0.5) / float(flock.size()))
			entry.hatch_offset = (hatch_width * cos(angle) + hatch_length * sin(angle)) * radius
		if _find_span(local_position) >= 0:
			entry.progress = _escape_rail.get_closest_offset(local_position)
		if octopus.begin_tunnel_escape(self):
			_escape_flock.append(entry)


func _update_escape_flock(delta: float) -> void:
	var all_inside := true
	for index in range(_escape_flock.size() - 1, -1, -1):
		var entry := _escape_flock[index]
		if not is_instance_valid(entry.octopus):
			_escape_flock.remove_at(index)
			continue
		entry.time += delta
		var roll := entry.roll_sign * pow(maxf(0.0, sin(entry.time * 1.8 + entry.phase)), 2.0) * 4.0 * delta
		if not entry.joined:
			var anchor := _flock_rail_point(entry, entry.progress)
			var target := _flock_join_target(entry.octopus.position, anchor, entry.progress)
			entry.octopus.swim_tunnel_step(target, delta, false, roll)
			if entry.octopus.position.distance_squared_to(anchor) < 0.01:
				entry.joined = true
		else:
			_advance_escape_swimmer(entry, delta, roll)
		if _entrance_cap != null and not entry.joined and _find_span(entry.octopus.position) < 0:
			all_inside = false
		if entry.joined and entry.progress >= _escape_length - 0.001:
			_on_octopus_saved()
			entry.octopus.queue_free()
			_escape_flock.remove_at(index)

	if is_instance_valid(_entrance_cap) and not _entrance_cap.visible and all_inside:
		_entrance_cap.show()
	if _flock_dispatched and _escape_flock.is_empty():
		_fade_hatch_audio()
		if _retiring and not _hatch_audio_is_playing():
			queue_free()


func is_octo_rescue_active() -> bool:
	return _inside and not _exited


func get_rescue_sector() -> int:
	return _rescue_sector


func get_living_rescue_count() -> int:
	var alive := _octos_saved
	for entry in _escape_flock:
		if is_instance_valid(entry.octopus) and not entry.octopus.is_queued_for_deletion():
			alive += 1
	return alive


func _on_octopus_saved() -> void:
	_octos_saved += 1
	SFX.play("octo_saved", -6.0, 0.025)
	if is_instance_valid(_player) and _player.has_method("restore_life_from_octopus"):
		_player.call("restore_life_from_octopus")
	var quota: int = GameData.LEVELS[_rescue_sector - 1]["octo_quota"]
	if _octos_saved == quota and not _exited:
		_spawn_rescue_rewards()


func _spawn_rescue_rewards() -> void:
	var final_leg_length := _final_leg_start.distance_to(_exit_local_transform.origin)
	var types := Bonus.get_bonus_types_for_level(_rescue_sector)
	if types.is_empty() or final_leg_length <= REWARD_FIRST_DISTANCE:
		return

	_reward_root = Node3D.new()
	_reward_root.name = "RescueRewards"
	_reward_root.transform = Transform3D(_exit_local_transform.basis, _final_leg_start)
	add_child(_reward_root)
	for i in range(types.size()):
		var distance := REWARD_FIRST_DISTANCE + REWARD_SPACING * float(i)
		if distance >= final_leg_length:
			break
		var reward := Bonus.new()
		reward.bonus_type = types[i]
		reward.is_tunnel_reward = true
		reward.collect_radius = REWARD_PICKUP_RADIUS
		reward.hit_radius = REWARD_PICKUP_RADIUS
		reward.scale = Vector3.ONE * REWARD_SCALE
		reward.position = Vector3.BACK * distance
		_reward_root.add_child(reward)


func _advance_escape_swimmer(entry: EscapeSwimmer, delta: float, roll: float) -> void:
	entry.speed = move_toward(entry.speed, FLOCK_CRUISE_SPEED * entry.cruise_scale, FLOCK_ACCELERATION * delta)
	var next_progress := minf(entry.progress + entry.speed * delta, _escape_length)
	var target := _flock_rail_point(entry, next_progress)
	var preview_progress := minf(next_progress + maxf(2.0, entry.speed * 0.075), _escape_length)
	var preview := _flock_rail_point(entry, preview_progress)
	if not swim_step_is_clear(entry.octopus.position, target):
		target = _flock_rail_point(entry, next_progress, false)
		preview = _flock_rail_point(entry, preview_progress, false)
	if entry.octopus.swim_tunnel_step(target, delta, true, roll, preview - target):
		entry.progress = next_progress
	if not entry.crossed and (entry.octopus.position - _escape_center).dot(_escape_normal) >= 0.0:
		entry.crossed = true
		_hatch_pulse = 1.0


func _flock_rail_point(entry: EscapeSwimmer, offset: float, weave: bool = true) -> Vector3:
	var hatch_blend := smoothstep(_escape_turn_distance - _cell_size * 1.6, _escape_turn_distance + _cell_size * 0.4, offset)
	var hatch_offset := entry.hatch_offset * hatch_blend
	if not weave or offset >= _escape_turn_distance:
		return _escape_rail.sample_baked(offset) + hatch_offset
	var frame := _escape_rail.sample_baked_with_rotation(offset)
	var spread := 1.0 - smoothstep(_escape_turn_distance - _cell_size * 1.6, _escape_turn_distance, offset)
	var wave := entry.phase + offset * 0.093
	return frame.origin + hatch_offset + (frame.basis.x * (entry.lane + sin(wave) * 2.0) + frame.basis.y * (cos(wave * 1.2) * 2.4)) * spread


func _flock_join_target(start: Vector3, anchor: Vector3, progress: float) -> Vector3:
	if swim_step_is_clear(start, anchor):
		return anchor
	var span := _find_span(start)
	if span < 0:
		var approach := _escape_rail.sample_baked(0.0) - _rings[0].basis.z * (_cell_size * 0.55)
		if swim_step_is_clear(start, approach):
			return approach
		# Outside the shell, go back to the entrance plane before turning inward.
		return Vector3(start.x, start.y, approach.z)

	var ring_a := _rings[span]
	var ring_b := _rings[span + 1]
	var segment := ring_b.origin - ring_a.origin
	var t := clampf((start - ring_a.origin).dot(segment) / maxf(segment.length_squared(), 0.001), 0.0, 1.0)
	var ring := Transform3D(Basis(ring_a.basis.x.lerp(ring_b.basis.x, t), ring_a.basis.y.lerp(ring_b.basis.y, t), ring_a.basis.z), ring_a.origin.lerp(ring_b.origin, t))
	var cross_section := ring.affine_inverse() * start / _cell_size
	var cell := Vector2i(roundi(cross_section.x), roundi(cross_section.y))
	if _next_cage_cell.has(cell) and cell != _escape_cell:
		var next_cell: Vector2i = _next_cage_cell[cell]
		var neighbor := ring * (Vector3(next_cell.x, next_cell.y, 0.0) * _cell_size)
		if swim_step_is_clear(start, neighbor):
			return neighbor
	else:
		var here := _escape_rail.get_closest_offset(start)
		var next := _escape_rail.sample_baked(move_toward(here, progress, _cell_size * 0.35))
		if swim_step_is_clear(start, next):
			return next
	return ring * (Vector3(cell.x, cell.y, 0.0) * _cell_size)


func _compute_normalized_progress(local_position: Vector3, span: int) -> float:
	if _ring_distances.size() < 2 or span < 0 or span + 1 >= _ring_distances.size():
		return 0.0
	var total_length: float = _ring_distances[_ring_distances.size() - 1]
	if total_length <= 0.001:
		return 0.0

	var a := _rings[span].origin
	var b := _rings[span + 1].origin
	var seg := b - a
	var seg_len_sq := seg.length_squared()
	var local_t := clampf((local_position - a).dot(seg) / seg_len_sq, 0.0, 1.0) if seg_len_sq > 0.0001 else 0.0
	var current_dist := lerpf(_ring_distances[span], _ring_distances[span + 1], local_t)
	return clampf(current_dist / total_length, 0.0, 1.0)


func _ring_skew(basis: Basis, forward: Vector3) -> float:
	var depth := 0.0
	for cell in _cell_offsets:
		for corner in CELL_CORNERS:
			var point := (Vector2(cell) + corner) * _cell_size
			depth = maxf(depth, absf((basis.x * point.x + basis.y * point.y).dot(forward)))
	return depth


func _miter_basis(incoming: Basis, outgoing: Basis) -> Basis:
	var x := incoming.x if incoming.x.is_equal_approx(outgoing.x) else incoming.x + outgoing.x
	var y := incoming.y if incoming.y.is_equal_approx(outgoing.y) else incoming.y + outgoing.y
	return Basis(x, y, (incoming.z + outgoing.z).normalized())


func _turned_basis(path_basis: Basis, choice: int) -> Basis:
	var right := path_basis.x
	var up := path_basis.y
	var forward := path_basis.z
	match choice:
		0: return Basis(-forward, up, right)
		1: return Basis(forward, up, -right)
		2: return Basis(right, -forward, up)
		_: return Basis(right, forward, -up)


func _add_curve(position: Vector3, incoming: Basis, outgoing: Basis) -> void:
	var axis := incoming.z.cross(outgoing.z)
	# The inside of the curve must stay on the same side of its rotation axis.
	var inward_extent := 0.0
	for cell in _cell_offsets:
		for corner in CELL_CORNERS:
			var point := (Vector2(cell) + corner) * _cell_size
			inward_extent = maxf(inward_extent, (incoming.x * point.x + incoming.y * point.y).dot(outgoing.z))
	var radius := maxf(2.0 * _cell_size, inward_extent + _cell_size)
	var center := position + outgoing.z * radius
	for step in range(1, CURVE_SEGMENTS + 1):
		var angle := PI * 0.5 * float(step) / float(CURVE_SEGMENTS)
		var basis := Basis(axis, angle) * incoming
		var ring_position := center + (-outgoing.z * radius).rotated(axis, angle)
		_rings.append(Transform3D(basis, ring_position))


func _cell_ring(ring: Transform3D, cell: Vector2i) -> PackedVector3Array:
	var points := PackedVector3Array()
	for corner in CELL_CORNERS:
		var uv := (Vector2(cell) + corner) * _cell_size
		points.append(ring * Vector3(uv.x, uv.y, 0.0))
	return points


func _build_shell() -> void:
	var faces := PackedVector3Array()
	var edges: Array[Transform3D] = []
	var wall_cells: Array[Dictionary] = []
	for span in range(_rings.size() - 1):
		var span_faces := PackedVector3Array()
		var volumes: Array[PackedVector4Array] = []
		var span_bounds := AABB(_rings[span].origin, Vector3.ZERO)
		var longitudinal_edges := {}
		for cell in _cell_offsets:
			var a := _cell_ring(_rings[span], cell)
			var b := _cell_ring(_rings[span + 1], cell)
			var center := (a[0] + a[2] + b[0] + b[2]) * 0.25
			var planes := PackedVector4Array([_outward_plane(a[0], a[1], a[2], center), _outward_plane(b[0], b[1], b[2], center)])
			for side in range(4):
				var next := (side + 1) % 4
				span_bounds = span_bounds.expand(a[side]).expand(b[side])
				planes.append(_outward_plane(a[side], a[next], b[next], center))
				if cell + CELL_SIDES[side] in _cell_offsets:
					continue
				var first_vertex := span_faces.size()
				if _is_escape_wall(span, cell, side):
					_add_escape_wall_pieces(span_faces, [a[side], a[next], b[next], b[side]])
					_append_escape_edge(edges, a[side], a[next])
				else:
					_add_quad(span_faces, a[side], a[next], b[next], b[side])
					_append_edge(edges, a[side], a[next])
				if span_faces.size() > first_vertex:
					var panel_center := (a[side] + a[next] + b[next] + b[side]) * 0.25
					var plane := planes[side + 2]
					wall_cells.append({
						"distance": panel_center.distance_to(_escape_center),
						"faces": span_faces.slice(first_vertex),
						"inward": -Vector3(plane.x, plane.y, plane.z),
					})
				if span == _rings.size() - 2:
					_append_edge(edges, b[side], b[next])
				for corner in [side, next]:
					var key := Vector2(cell) + CELL_CORNERS[corner]
					if not longitudinal_edges.has(key):
						longitudinal_edges[key] = true
						if _is_escape_corner(span, key):
							_append_escape_edge(edges, a[corner], b[corner])
						else:
							_append_edge(edges, a[corner], b[corner])
			volumes.append(planes)
		_spans.append({"bounds": span_bounds.grow(0.02), "volumes": volumes, "walls": span_faces})
		faces.append_array(span_faces)

	var ship_barrier := PackedVector3Array()
	if not _escape_normal.is_zero_approx():
		var length_edge := _escape_axis * (_cell_size * 0.5)
		var width_edge := _escape_axis.cross(_escape_normal) * (_cell_size * 0.5)
		var a := _escape_center - length_edge - width_edge
		var b := _escape_center - length_edge + width_edge
		var c := _escape_center + length_edge + width_edge
		var d := _escape_center + length_edge - width_edge
		_add_quad(ship_barrier, a, b, c, d)
		_append_edge(edges, a, b)
		_append_edge(edges, c, d)
	_hatch_barrier = ship_barrier
	_add_shell_surface(faces, "TunnelShell", ship_barrier)
	_build_vertex_edges(edges)
	_build_hatch_gradient(wall_cells)


func _build_hatch_gradient(wall_cells: Array[Dictionary]) -> void:
	if _escape_normal.is_zero_approx() or wall_cells.is_empty():
		return
	wall_cells.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["distance"]) < float(b["distance"]))
	var count := mini(HATCH_MARKED_CELLS, wall_cells.size())
	var outer_distance := float(wall_cells[count - 1]["distance"]) + _cell_size * 0.5
	var vertices := PackedVector3Array()
	var colors := PackedColorArray()
	var distant := Color(0.10, 0.48, 0.49, 0.36)
	var highlight := Color(1.0, 0.86, 0.34, 0.84)
	for i in range(count):
		var panel := wall_cells[i]
		var panel_faces: PackedVector3Array = panel["faces"]
		var inward: Vector3 = panel["inward"]
		for point in panel_faces:
			vertices.append(point + inward * 0.05)
			var warmth := 1.0 - smoothstep(_cell_size * 0.35, outer_distance, point.distance_to(_escape_center))
			colors.append(distant.lerp(highlight, warmth))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.vertex_color_use_as_albedo = true
	var marked_cells := MeshInstance3D.new()
	marked_cells.name = "OctopusHatchGradient"
	marked_cells.mesh = mesh
	marked_cells.material_override = material
	marked_cells.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(marked_cells)


func _is_escape_wall(span: int, cell: Vector2i, side: int) -> bool:
	return span >= _escape_leg_start and span < _escape_leg_end and cell == _escape_cell and side == _escape_side


func _is_escape_corner(span: int, corner: Vector2) -> bool:
	if span < _escape_leg_start or span >= _escape_leg_end:
		return false
	var cell := Vector2(_escape_cell)
	return corner == cell + CELL_CORNERS[_escape_side] or corner == cell + CELL_CORNERS[(_escape_side + 1) % 4]


func _add_escape_wall_pieces(faces: PackedVector3Array, corners: Array[Vector3]) -> void:
	# Clip against planes normal to the leg, so the opening stays square at mitered bends.
	for side in [-1.0, 1.0]:
		var clipped := PackedVector3Array()
		var previous := corners.back() as Vector3
		var previous_dist := (previous - _escape_center).dot(_escape_axis) * float(side) - _cell_size * 0.5
		for point in corners:
			var distance := (point - _escape_center).dot(_escape_axis) * float(side) - _cell_size * 0.5
			if (distance >= 0.0) != (previous_dist >= 0.0):
				clipped.append(previous.lerp(point, previous_dist / (previous_dist - distance)))
			if distance >= 0.0:
				clipped.append(point)
			previous = point
			previous_dist = distance
		for index in range(1, clipped.size() - 1):
			faces.append_array(PackedVector3Array([clipped[0], clipped[index], clipped[index + 1]]))


func _append_escape_edge(edges: Array[Transform3D], a: Vector3, b: Vector3) -> void:
	for side in [-1.0, 1.0]:
		var a_dist := (a - _escape_center).dot(_escape_axis) * float(side) - _cell_size * 0.5
		var b_dist := (b - _escape_center).dot(_escape_axis) * float(side) - _cell_size * 0.5
		if a_dist >= 0.0 and b_dist >= 0.0:
			_append_edge(edges, a, b)
		elif (a_dist > 0.0) != (b_dist > 0.0):
			var boundary := a.lerp(b, a_dist / (a_dist - b_dist))
			_append_edge(edges, a if a_dist > 0.0 else b, boundary)


static var _cached_beam_shader: Shader = null
static var _cached_sheen_shader: Shader = null

func _build_escape_beam(color: Color) -> void:
	if _escape_normal.is_zero_approx():
		return
	var length := _cell_size * 2.2
	if _cached_beam_shader == null:
		_cached_beam_shader = Shader.new()
		_cached_beam_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 tint : source_color;
uniform float beam_length;
varying float fade;
void vertex() {
	float along_beam = clamp(VERTEX.z / beam_length + 0.5, 0.0, 1.0);
	VERTEX.xy *= mix(1.0, 2.4, along_beam);
	fade = 1.0 - smoothstep(0.05, 1.0, along_beam);
}
void fragment() {
	ALBEDO = tint.rgb;
	EMISSION = tint.rgb * 3.0;
	ALPHA = fade * 0.22;
}
"""
	var material := ShaderMaterial.new()
	material.shader = _cached_beam_shader
	material.set_shader_parameter(&"tint", color.lerp(Color(0.72, 0.96, 1.0), 0.55))
	material.set_shader_parameter(&"beam_length", length)
	var box := BoxMesh.new()
	box.size = Vector3(_cell_size, _cell_size, length)
	box.material = material
	var beam := MeshInstance3D.new()
	beam.name = "OctopusEscapeBeam"
	beam.mesh = box
	beam.extra_cull_margin = _cell_size * 0.7
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var inward := -_escape_normal
	var hatch_basis := Basis(_escape_axis.cross(inward), _escape_axis, inward)
	beam.transform = Transform3D(hatch_basis, _escape_center + inward * (length * 0.5))
	add_child(beam)

	if _cached_sheen_shader == null:
		_cached_sheen_shader = Shader.new()
		_cached_sheen_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform float pulse : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 p = UV - vec2(0.5);
	float square = max(abs(p.x), abs(p.y));
	float rim = smoothstep(0.44, 0.49, square);
	float sweep = fract(UV.y + UV.x * 0.55 - TIME * 0.49);
	float sheen = pow(1.0 - abs(sweep * 2.0 - 1.0), 8.0);
	float radius = mix(0.06, 0.73, 1.0 - pulse);
	float ripple = (1.0 - smoothstep(0.015, 0.064, abs(length(p) - radius))) * pulse;
	vec3 mint = vec3(0.30, 1.0, 0.78);
	vec3 gold = vec3(1.0, 0.84, 0.29);
	ALBEDO = mix(mint, gold, sheen * 0.7 + rim * 0.3);
	EMISSION = ALBEDO * (0.4 + 2.2 * rim + 2.0 * ripple);
	ALPHA = 0.09 + 0.61 * rim + 0.21 * sheen + 0.48 * ripple;
}
"""
	_hatch_sheen = ShaderMaterial.new()
	_hatch_sheen.shader = _cached_sheen_shader
	var opening := QuadMesh.new()
	opening.size = Vector2.ONE * _cell_size
	opening.material = _hatch_sheen
	var sheet := MeshInstance3D.new()
	sheet.name = "OctopusHatchSheen"
	sheet.mesh = opening
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sheet.transform = Transform3D(hatch_basis, _escape_center + inward * 0.05)
	add_child(sheet)


func _start_hatch_audio() -> void:
	if _escape_normal.is_zero_approx():
		return
	var stream := HATCH_AUDIO.duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	_hatch_audio = AudioStreamPlayer3D.new()
	_hatch_audio.name = "OctopusHatchAudio"
	_hatch_audio.stream = stream
	_hatch_audio.bus = &"SFX"
	_hatch_audio.unit_size = 28.0
	_hatch_audio.max_distance = _cell_size * 7.0
	_hatch_audio.volume_db = -8.0
	_hatch_audio.position = _escape_center
	add_child(_hatch_audio)
	_hatch_audio.play()


func _hatch_audio_is_playing() -> bool:
	return is_instance_valid(_hatch_audio) and _hatch_audio.playing


func _fade_hatch_audio() -> void:
	if _hatch_audio_fading or not _hatch_audio_is_playing():
		return
	_hatch_audio_fading = true
	var fade := _hatch_audio.create_tween()
	fade.tween_property(_hatch_audio, "volume_db", -60.0, HATCH_AUDIO_FADE).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	fade.tween_callback(_hatch_audio.stop)


func _outward_plane(a: Vector3, b: Vector3, c: Vector3, inside_point: Vector3) -> Vector4:
	var normal := (b - a).cross(c - a).normalized()
	if normal.dot(inside_point - a) > 0.0:
		normal = -normal
	return Vector4(normal.x, normal.y, normal.z, normal.dot(a))


func _find_span(position: Vector3) -> int:
	for index in range(_spans.size()):
		var span := _spans[index]
		var bounds: AABB = span["bounds"]
		if not bounds.has_point(position):
			continue
		for volume: PackedVector4Array in span["volumes"]:
			var inside := true
			for plane in volume:
				if Vector3(plane.x, plane.y, plane.z).dot(position) - plane.w > 0.02:
					inside = false
					break
			if inside:
				return index
	return -1


func _add_quad(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	faces.append_array(PackedVector3Array([a, b, c, a, c, d]))


func _add_shell_surface(faces: PackedVector3Array, surface_name: String, ship_barrier := PackedVector3Array()) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var visual := MeshInstance3D.new()
	visual.name = surface_name
	visual.mesh = mesh
	visual.material_override = _wall_material
	add_child(visual)

	var body := StaticBody3D.new()
	body.collision_layer |= CAMERA_SHELL_LAYER
	var shell := ConcavePolygonShape3D.new()
	var collision_faces := faces.duplicate()
	collision_faces.append_array(ship_barrier)
	shell.set_faces(collision_faces)
	shell.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shell
	body.add_child(collider)
	add_child(body)
	return visual


func swim_step_is_clear(from_local: Vector3, to_local_point: Vector3) -> bool:
	return _shell_hit_distance(from_local, to_local_point, false) >= from_local.distance_to(to_local_point)


func _shell_hit_distance(start: Vector3, finish: Vector3, camera_barriers: bool) -> float:
	var distance := start.distance_to(finish)
	if distance < 0.00001:
		return distance
	var bounds := AABB(start, Vector3.ZERO).expand(finish).grow(0.02)
	var nearest := distance
	for span in _spans:
		var span_bounds: AABB = span["bounds"]
		if span_bounds.intersects(bounds):
			nearest = _triangle_hit_distance(span["walls"], start, finish, nearest)
	if camera_barriers:
		nearest = _triangle_hit_distance(_hatch_barrier, start, finish, nearest)
		nearest = _triangle_hit_distance(_entrance_faces, start, finish, nearest)
	return nearest


func _triangle_hit_distance(triangles: PackedVector3Array, start: Vector3, finish: Vector3, nearest: float) -> float:
	for i in range(0, triangles.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(start, finish, triangles[i], triangles[i + 1], triangles[i + 2])
		if hit is Vector3:
			nearest = minf(nearest, start.distance_to(hit))
	return nearest


func _constrain_camera() -> void:
	var camera := _player.get_node_or_null("Camera3D") as Camera3D
	if not is_instance_valid(camera):
		return
	var goal := camera.global_position
	var view := camera.get_viewport().get_visible_rect()
	var near_corner := camera.project_position(view.end, camera.near)
	var radius := maxf(CAMERA_WALL_MARGIN, goal.distance_to(near_corner) + EDGE_WIDTH * 0.5)
	_camera_sphere.radius = radius
	_camera_query.shape = _camera_sphere
	_camera_query.collision_mask = CAMERA_SHELL_LAYER
	var space := get_world_3d().direct_space_state
	var anchor := _clear_camera_anchor(space, _player.global_position, radius)
	var travel := goal - anchor
	var distance := travel.length()
	if distance < 0.001:
		return

	# Cast the whole near-plane clearance sphere, including against the hatch and entrance cap.
	_camera_query.transform = Transform3D(Basis.IDENTITY, anchor)
	_camera_query.motion = travel
	var sweep := space.cast_motion(_camera_query)
	var allowed := distance * sweep[0] if not sweep.is_empty() else distance

	# A shape cast ignores initial overlaps. Keep a centerline check as a backstop.
	var probe := goal + travel * (radius / distance)
	var hit := _shell_hit_distance(to_local(anchor), to_local(probe), true)
	allowed = minf(allowed, maxf(hit - radius, 0.0))
	if allowed < distance - 0.0001:
		camera.global_position = anchor + travel * (allowed / distance)


func _clear_camera_anchor(space: PhysicsDirectSpaceState3D, anchor: Vector3, radius: float) -> Vector3:
	# The ship can fit closer to a wall than the camera. Start the sweep just inside it.
	_camera_query.motion = Vector3.ZERO
	for attempt in range(3):
		_camera_query.transform = Transform3D(Basis.IDENTITY, anchor)
		var contact := space.get_rest_info(_camera_query)
		if contact.is_empty():
			break
		var normal: Vector3 = contact["normal"]
		var point: Vector3 = contact["point"]
		anchor += normal * maxf(radius - (anchor - point).dot(normal), 0.0) + normal * 0.02
	return anchor


func _append_edge(edges: Array[Transform3D], a: Vector3, b: Vector3) -> void:
	var axis := (b - a).normalized()
	var hint := Vector3.UP if absf(axis.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var side := hint.cross(axis).normalized()
	var up := axis.cross(side)
	var basis := Basis(side * EDGE_WIDTH, up * EDGE_WIDTH, axis * (a.distance_to(b) + EDGE_WIDTH))
	edges.append(Transform3D(basis, (a + b) * 0.5))


func _build_vertex_edges(edges: Array[Transform3D]) -> void:
	var edge_mesh := BoxMesh.new()
	edge_mesh.size = Vector3.ONE
	edge_mesh.material = _vertex_material
	var edge_multimesh := MultiMesh.new()
	edge_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	edge_multimesh.instance_count = edges.size()
	edge_multimesh.mesh = edge_mesh
	for index in range(edges.size()):
		edge_multimesh.set_instance_transform(index, edges[index])
	var edge_instance := MultiMeshInstance3D.new()
	edge_instance.name = "TunnelVertices"
	edge_instance.multimesh = edge_multimesh
	add_child(edge_instance)


static var _cached_vertex_shader: Shader = null

func _make_vertex_material(vertex_color: Color) -> ShaderMaterial:
	if _cached_vertex_shader == null:
		_cached_vertex_shader = Shader.new()
		_cached_vertex_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec4 vertex_color : source_color;
uniform float fade_start;
uniform float fade_end;
uniform float minimum_visibility;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float distance_to_camera = distance(world_position, CAMERA_POSITION_WORLD);
	float distance_fade = 1.0 - smoothstep(fade_start, fade_end, distance_to_camera);
	float visibility = mix(minimum_visibility, 1.0, distance_fade);
	ALBEDO = vertex_color.rgb * visibility;
	EMISSION = vertex_color.rgb * visibility * 1.65;
	ALPHA = vertex_color.a * visibility;
}
"""
	var material := ShaderMaterial.new()
	material.shader = _cached_vertex_shader
	material.set_shader_parameter(&"vertex_color", Color(vertex_color.r, vertex_color.g, vertex_color.b, 1.0))
	material.set_shader_parameter(&"fade_start", EDGE_FADE_START)
	material.set_shader_parameter(&"fade_end", EDGE_FADE_END)
	material.set_shader_parameter(&"minimum_visibility", EDGE_MIN_VISIBILITY)
	return material
