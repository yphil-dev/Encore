class_name RoomTunnel
extends Node3D

signal prepare_next_room(tunnel: RoomTunnel)
signal tunnel_exited(tunnel: RoomTunnel)

const WALL_THICKNESS: float = 2.0
const WALL_SEGMENT_OVERLAP: float = 5.0
const EDGE_WIDTH: float = 0.72
const EDGE_FADE_START: float = 35.0
const EDGE_FADE_END: float = 280.0
const EDGE_MIN_VISIBILITY: float = 0.12
const CURVE_RADIUS_CELLS: float = 2.0
const CURVE_SEGMENTS: int = 10

var _cell_offsets: Array[Vector2i] = []
var _cell_lookup: Dictionary = {}
var _cell_size: float = 20.0
var _segments: Array[Dictionary] = []
var _sharp_turns: Array[Dictionary] = []
var _player: Node3D
var _wall_material: StandardMaterial3D
var _vertex_material: ShaderMaterial
var _edge_transforms: Array[Transform3D] = []
var _collision_body: StaticBody3D
var _prepare_segment_index: int = 0
var _prepared: bool = false
var _exited: bool = false
var _exit_local_transform := Transform3D.IDENTITY


func setup(
	breach_transform: Transform3D,
	cell_offsets: Array[Vector2i],
	cell_size: float,
	leg_lengths: Vector3,
	vertex_color: Color,
	curved_turns: bool,
	player: Node3D
) -> void:
	global_transform = breach_transform
	_cell_offsets = cell_offsets.duplicate()
	_cell_size = cell_size
	_player = player
	for cell in _cell_offsets:
		_cell_lookup[cell] = true

	_wall_material = StandardMaterial3D.new()
	_wall_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_wall_material.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	_vertex_material = _make_vertex_material(vertex_color)

	_collision_body = StaticBody3D.new()
	_collision_body.name = "TunnelCollision"
	add_child(_collision_body)
	add_to_group("room_tunnel")

	_build_path(leg_lengths, curved_turns)
	_build_walls()
	_build_turn_caps()
	_build_vertex_edges()


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(_player) or _segments.is_empty():
		return
	var nearest := _find_nearest_segment(_player.global_position)
	if nearest.is_empty():
		return
	var segment_index := int(nearest.get("index", -1))
	var distance_squared := float(nearest.get("distance_squared", INF))
	var trigger_radius := _cross_section_radius() + _cell_size
	if distance_squared > trigger_radius * trigger_radius:
		return
	if not _prepared and segment_index >= _prepare_segment_index:
		_prepared = true
		prepare_next_room.emit(self)
	if not _exited and segment_index >= _segments.size() - 1 and float(nearest.get("t", 0.0)) >= 0.72:
		_exited = true
		tunnel_exited.emit(self)


func allows_passage(world_position: Vector3) -> bool:
	var local_position := to_local(world_position)
	var half := _cell_size * 0.54
	for segment in _segments:
		var a: Vector3 = segment["a"]
		var b: Vector3 = segment["b"]
		var ab := b - a
		var length_squared := ab.length_squared()
		if length_squared <= 0.001:
			continue
		var t := clampf((local_position - a).dot(ab) / length_squared, -0.12, 1.12)
		var closest := a + ab * t
		var basis: Basis = segment["basis"]
		var offset := local_position - closest
		var cross_position := Vector2(offset.dot(basis.x), offset.dot(basis.y))
		for cell in _cell_offsets:
			var center := Vector2(float(cell.x), float(cell.y)) * _cell_size
			if absf(cross_position.x - center.x) <= half and absf(cross_position.y - center.y) <= half:
				return true
	return false


func align_exit_to_next_room(next_room_shape: String) -> void:
	if not is_instance_valid(_player):
		return
	var target_position := Vector3(0.0, 80.0, -140.0)
	if next_room_shape == "sphere":
		var shell_z := sqrt(maxf(0.0, 155.0 * 155.0 - target_position.y * target_position.y))
		target_position.z = -shell_z + _cell_size
	var target_basis := Basis(Vector3.RIGHT, Vector3.UP, Vector3.BACK).orthonormalized()
	var current_exit := global_transform * _exit_local_transform
	var delta_basis := target_basis * current_exit.basis.inverse()
	var delta_origin := target_position - delta_basis * current_exit.origin
	var delta_transform := Transform3D(delta_basis, delta_origin)
	global_transform = delta_transform * global_transform
	_player.global_transform = delta_transform * _player.global_transform
	if "velocity" in _player:
		var player_velocity: Vector3 = _player.get("velocity")
		_player.set("velocity", delta_basis * player_velocity)


func get_entry_cells() -> Array[Vector2i]:
	return _cell_offsets.duplicate()


func get_cell_size() -> float:
	return _cell_size


func _build_path(leg_lengths: Vector3, curved_turns: bool) -> void:
	_segments.clear()
	var lengths: Array[int] = [maxi(1, roundi(leg_lengths.x)), maxi(1, roundi(leg_lengths.y))]
	if roundi(leg_lengths.z) > 0:
		lengths.append(maxi(1, roundi(leg_lengths.z)))

	var position := Vector3.ZERO
	var path_basis := Basis.IDENTITY
	for leg_index in range(lengths.size()):
		for _step in range(lengths[leg_index]):
			var next_position := position + path_basis.z * _cell_size
			_add_segment(position, next_position, path_basis)
			position = next_position

		if leg_index >= lengths.size() - 1:
			continue
		if leg_index == lengths.size() - 2:
			_prepare_segment_index = maxi(0, _segments.size() - 2)
		var turn_choice := randi_range(0, 3)
		var turned_basis := _turned_basis(path_basis, turn_choice)
		if curved_turns:
			position = _add_curved_turn(position, path_basis, turned_basis)
		else:
			var exit_direction: Vector2i = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)][turn_choice]
			var incoming_segment: Dictionary = _segments[_segments.size() - 1]
			incoming_segment["turn_exit_direction"] = exit_direction
			_segments[_segments.size() - 1] = incoming_segment
			_sharp_turns.append({
				"position": position,
				"basis": path_basis,
			})
		path_basis = turned_basis

	_exit_local_transform = Transform3D(path_basis, position)


func _add_segment(a: Vector3, b: Vector3, path_basis: Basis) -> void:
	var forward := (b - a).normalized()
	var basis := Basis(path_basis.x, path_basis.y, forward).orthonormalized()
	_segments.append({"a": a, "b": b, "basis": basis})


func _turned_basis(path_basis: Basis, choice: int) -> Basis:
	var right := path_basis.x.normalized()
	var up := path_basis.y.normalized()
	var forward := path_basis.z.normalized()
	match choice:
		0:
			return Basis(-forward, up, right).orthonormalized()
		1:
			return Basis(forward, up, -right).orthonormalized()
		2:
			return Basis(right, -forward, up).orthonormalized()
		_:
			return Basis(right, forward, -up).orthonormalized()


func _add_curved_turn(position: Vector3, from_basis: Basis, to_basis: Basis) -> Vector3:
	var from_quaternion := from_basis.get_rotation_quaternion()
	var to_quaternion := to_basis.get_rotation_quaternion()
	var arc_length := CURVE_RADIUS_CELLS * _cell_size * PI * 0.5
	var step_length := arc_length / float(CURVE_SEGMENTS)
	var previous_basis := from_basis
	for sample_index in range(1, CURVE_SEGMENTS + 1):
		var weight := float(sample_index) / float(CURVE_SEGMENTS)
		var sample_basis := Basis(from_quaternion.slerp(to_quaternion, weight)).orthonormalized()
		var travel_direction := (previous_basis.z + sample_basis.z).normalized()
		var next_position := position + travel_direction * step_length
		_add_segment(position, next_position, sample_basis)
		position = next_position
		previous_basis = sample_basis
	return position


func _build_walls() -> void:
	for segment in _segments:
		var a: Vector3 = segment["a"]
		var b: Vector3 = segment["b"]
		var basis: Basis = segment["basis"]
		var segment_length := a.distance_to(b)
		var midpoint := (a + b) * 0.5
		var turn_exit_direction: Vector2i = segment.get("turn_exit_direction", Vector2i.ZERO)
		for cell in _cell_offsets:
			var cell_center := basis.x * float(cell.x) * _cell_size + basis.y * float(cell.y) * _cell_size
			_add_boundary_wall(cell, Vector2i(1, 0), midpoint, cell_center, basis, segment_length, turn_exit_direction)
			_add_boundary_wall(cell, Vector2i(-1, 0), midpoint, cell_center, basis, segment_length, turn_exit_direction)
			_add_boundary_wall(cell, Vector2i(0, 1), midpoint, cell_center, basis, segment_length, turn_exit_direction)
			_add_boundary_wall(cell, Vector2i(0, -1), midpoint, cell_center, basis, segment_length, turn_exit_direction)


func _add_boundary_wall(
	cell: Vector2i,
	direction: Vector2i,
	midpoint: Vector3,
	cell_center: Vector3,
	path_basis: Basis,
	segment_length: float,
	turn_exit_direction: Vector2i
) -> void:
	if _cell_lookup.has(cell + direction) or direction == turn_exit_direction:
		return
	var normal := path_basis.x * float(direction.x) + path_basis.y * float(direction.y)
	var tangent := path_basis.y if direction.x != 0 else path_basis.x
	var center := midpoint + cell_center + normal * (_cell_size * 0.5)
	var wall_basis := Basis(tangent.normalized(), normal.normalized(), path_basis.z.normalized()).orthonormalized()
	var wall_size := Vector3(_cell_size + 0.8, WALL_THICKNESS, segment_length + WALL_SEGMENT_OVERLAP)

	var mesh_instance := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = wall_size
	box_mesh.material = _wall_material
	mesh_instance.mesh = box_mesh
	mesh_instance.transform = Transform3D(wall_basis, center)
	add_child(mesh_instance)
	_append_wall_edges(center, wall_basis, segment_length)

	var collision := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = wall_size
	collision.shape = box_shape
	collision.transform = Transform3D(wall_basis, center)
	_collision_body.add_child(collision)


func _build_turn_caps() -> void:
	for turn in _sharp_turns:
		var turn_position: Vector3 = turn["position"]
		var turn_basis: Basis = turn["basis"]
		var cap_origin := turn_position + turn_basis.z * (_cell_size * 0.5)
		for cell in _cell_offsets:
			var center := cap_origin + turn_basis.x * float(cell.x) * _cell_size + turn_basis.y * float(cell.y) * _cell_size
			var cap_size := Vector3(_cell_size + 0.8, _cell_size + 0.8, WALL_THICKNESS)

			var mesh_instance := MeshInstance3D.new()
			var box_mesh := BoxMesh.new()
			box_mesh.size = cap_size
			box_mesh.material = _wall_material
			mesh_instance.mesh = box_mesh
			mesh_instance.transform = Transform3D(turn_basis, center)
			add_child(mesh_instance)
			_append_cap_edges(center, turn_basis)

			var collision := CollisionShape3D.new()
			var box_shape := BoxShape3D.new()
			box_shape.size = cap_size
			collision.shape = box_shape
			collision.transform = Transform3D(turn_basis, center)
			_collision_body.add_child(collision)


func _append_cap_edges(center: Vector3, cap_basis: Basis) -> void:
	var right := cap_basis.x.normalized()
	var up := cap_basis.y.normalized()
	var forward := cap_basis.z.normalized()
	var inner_center := center - forward * (WALL_THICKNESS * 0.56)
	var vertical_basis := Basis(
		right * EDGE_WIDTH,
		up * (_cell_size + 1.0),
		forward * EDGE_WIDTH
	)
	_edge_transforms.append(Transform3D(vertical_basis, inner_center + right * (_cell_size * 0.5)))
	_edge_transforms.append(Transform3D(vertical_basis, inner_center - right * (_cell_size * 0.5)))
	var horizontal_basis := Basis(
		right * (_cell_size + 1.0),
		up * EDGE_WIDTH,
		forward * EDGE_WIDTH
	)
	_edge_transforms.append(Transform3D(horizontal_basis, inner_center + up * (_cell_size * 0.5)))
	_edge_transforms.append(Transform3D(horizontal_basis, inner_center - up * (_cell_size * 0.5)))


func _append_wall_edges(center: Vector3, wall_basis: Basis, segment_length: float) -> void:
	var tangent := wall_basis.x.normalized()
	var normal := wall_basis.y.normalized()
	var forward := wall_basis.z.normalized()
	var inner_center := center - normal * (WALL_THICKNESS * 0.56)
	var longitudinal_basis := Basis(
		tangent * EDGE_WIDTH,
		normal * EDGE_WIDTH,
		forward * (segment_length + 2.0)
	)
	_edge_transforms.append(Transform3D(longitudinal_basis, inner_center + tangent * (_cell_size * 0.5)))
	_edge_transforms.append(Transform3D(longitudinal_basis, inner_center - tangent * (_cell_size * 0.5)))

	var cross_basis := Basis(
		tangent * (_cell_size + 1.0),
		normal * EDGE_WIDTH,
		forward * EDGE_WIDTH
	)
	_edge_transforms.append(Transform3D(cross_basis, inner_center + forward * (segment_length * 0.5)))
	_edge_transforms.append(Transform3D(cross_basis, inner_center - forward * (segment_length * 0.5)))


func _build_vertex_edges() -> void:
	if _edge_transforms.is_empty():
		return
	var edge_mesh := BoxMesh.new()
	edge_mesh.size = Vector3.ONE
	edge_mesh.material = _vertex_material
	var edge_multimesh := MultiMesh.new()
	edge_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	edge_multimesh.instance_count = _edge_transforms.size()
	edge_multimesh.mesh = edge_mesh
	for index in range(_edge_transforms.size()):
		edge_multimesh.set_instance_transform(index, _edge_transforms[index])
	var edge_instance := MultiMeshInstance3D.new()
	edge_instance.name = "TunnelVertices"
	edge_instance.multimesh = edge_multimesh
	add_child(edge_instance)


func _make_vertex_material(vertex_color: Color) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform vec4 vertex_color : source_color = vec4(0.2, 1.0, 0.5, 1.0);
uniform float fade_start = 35.0;
uniform float fade_end = 280.0;
uniform float minimum_visibility = 0.12;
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


func _find_nearest_segment(world_position: Vector3) -> Dictionary:
	var local_position := to_local(world_position)
	var nearest_distance_squared := INF
	var nearest_index := -1
	var nearest_t := 0.0
	for index in range(_segments.size()):
		var segment := _segments[index]
		var a: Vector3 = segment["a"]
		var b: Vector3 = segment["b"]
		var ab := b - a
		var length_squared := ab.length_squared()
		if length_squared <= 0.001:
			continue
		var t := clampf((local_position - a).dot(ab) / length_squared, 0.0, 1.0)
		var closest := a + ab * t
		var distance_squared := local_position.distance_squared_to(closest)
		if distance_squared < nearest_distance_squared:
			nearest_distance_squared = distance_squared
			nearest_index = index
			nearest_t = t
	return {"index": nearest_index, "distance_squared": nearest_distance_squared, "t": nearest_t}


func _cross_section_radius() -> float:
	var radius := _cell_size
	for cell in _cell_offsets:
		radius = maxf(radius, Vector2(cell).length() * _cell_size + _cell_size)
	return radius
