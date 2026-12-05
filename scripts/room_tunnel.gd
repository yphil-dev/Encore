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
const CELL_CORNERS: Array[Vector2] = [
	Vector2(-0.5, -0.5), Vector2(0.5, -0.5), Vector2(0.5, 0.5), Vector2(-0.5, 0.5),
]
const CELL_SIDES: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]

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
	# Contain after the ship moves, before the frame is drawn.
	process_physics_priority = 1

	_wall_material = StandardMaterial3D.new()
	_wall_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_wall_material.albedo_color = Color(vertex_color.r * 0.28, vertex_color.g * 0.28, vertex_color.b * 0.28)
	_vertex_material = _make_vertex_material(vertex_color)

	_build_path(leg_lengths, curved_turn_count, source_sphere_radius)
	_build_shell()


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player) or _exited or _spans.is_empty():
		return
	var position := to_local(_player.global_position)
	var span := _find_span(position)
	if span >= 0:
		_inside = true
		_last_safe_position = position
		if not _crossfade_prepared:
			_crossfade_prepared = true
			SFX.prepare_tunnel_crossfade(GameData.current_level + 1)
		SFX.set_tunnel_crossfade(_compute_normalized_progress(position, span))
		if not _prepared and span >= _prepare_span:
			_prepared = true
			prepare_next_room.emit(self)
		return

	if not _inside:
		return
	var exit_pos := _exit_local_transform.affine_inverse() * position
	if _prepared and exit_pos.z >= EXIT_CLEARANCE and _in_aperture(exit_pos):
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


func allows_passage(world_position: Vector3) -> bool:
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
	_add_shell_surface(cap, "DisconnectedEntrance")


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
		var next_direction := direction if last_leg else _turned_basis(direction, randi_range(0, 3))
		var curved_turn := not last_leg and leg < curved_turn_count
		var steps := lengths[leg]
		if not curved_turn:
			# A very short configured leg still has to fit both mitered ends.
			var start_skew := _ring_skew(start.basis, direction.z)
			var end_skew := 0.0 if last_leg else _ring_skew(_miter_basis(direction, next_direction), direction.z)
			steps = maxi(steps, ceili((start_skew + end_skew) / _cell_size) + 1)
		var end_position := start.origin + direction.z * (steps * _cell_size)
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
	for span in range(_rings.size() - 1):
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
				_add_quad(faces, a[side], a[next], b[next], b[side])
				_append_edge(edges, a[side], a[next])
				if span == _rings.size() - 2:
					_append_edge(edges, b[side], b[next])
				for corner in [side, next]:
					var key := Vector2(cell) + CELL_CORNERS[corner]
					if not longitudinal_edges.has(key):
						longitudinal_edges[key] = true
						_append_edge(edges, a[corner], b[corner])
			volumes.append(planes)
		_spans.append({"bounds": span_bounds.grow(0.02), "volumes": volumes})
	_add_shell_surface(faces, "TunnelShell")
	_build_vertex_edges(edges)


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


func _add_shell_surface(faces: PackedVector3Array, surface_name: String) -> void:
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
	var shell := ConcavePolygonShape3D.new()
	shell.set_faces(faces)
	shell.backface_collision = true
	var collider := CollisionShape3D.new()
	collider.shape = shell
	body.add_child(collider)
	add_child(body)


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


func _make_vertex_material(vertex_color: Color) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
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
	material.shader = shader
	material.set_shader_parameter("vertex_color", Color(vertex_color.r, vertex_color.g, vertex_color.b, 1.0))
	material.set_shader_parameter("fade_start", EDGE_FADE_START)
	material.set_shader_parameter("fade_end", EDGE_FADE_END)
	material.set_shader_parameter("minimum_visibility", EDGE_MIN_VISIBILITY)
	return material
