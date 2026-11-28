class_name RoomBreach
extends Area3D

signal breach_opened
signal breach_entered

const BREACH_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add;
uniform float integrity : hint_range(0.0, 1.0) = 1.0;
void fragment() {
	vec3 color = vec3(0.08, 0.72, 0.34);
	ALBEDO = color;
	EMISSION = color * 2.2;
	ALPHA = 0.34;
}
"""

const PORTAL_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;
uniform vec4 portal_color : source_color = vec4(0.15, 0.82, 1.0, 1.0);
void fragment() {
	float pulse = 0.5 + 0.5 * sin(TIME * 2.1);
	float strength = pow(pulse, 1.55);
	ALBEDO = portal_color.rgb;
	EMISSION = portal_color.rgb * (0.35 + strength * 2.4);
	ALPHA = strength * 0.82;
}
"""

const CELL_DIRECTIONS: Array[Vector2i] = [
	Vector2i.RIGHT,
	Vector2i.LEFT,
	Vector2i.UP,
	Vector2i.DOWN,
]

const MAX_ACTIVE_ARC_CHAINS: int = 8
const MAX_SHATTER_FRAGMENTS: int = 180
const BLUE_ARC_COLORS: Array[Color] = [
	Color(0.02, 0.08, 0.85, 1.0),
	Color(0.03, 0.25, 1.0, 1.0),
	Color(0.04, 0.52, 1.0, 1.0),
	Color(0.08, 0.72, 1.0, 1.0),
	Color(0.45, 0.82, 1.0, 1.0),
]

var hp: int = 1
var max_hp: int = 1
var hit_radius: float = 30.0

var _opened: bool = false
var _opening: bool = false
var _entered: bool = false
var _width: float = 60.0
var _cell_size: float = 20.0
var _cell_offsets: Array[Vector2i] = []
var _min_cell := Vector2i.ZERO
var _max_cell := Vector2i.ZERO
var _tiles: Array[MeshInstance3D] = []
var _tile_materials: Array[ShaderMaterial] = []
var _portal: Node3D
var _perimeter_edges: Array[Dictionary] = []
var _arc_timer: float = 0.12
var _arc_core_mat: StandardMaterial3D
var _arc_glow_mat: StandardMaterial3D
var _arc_core_mesh: CylinderMesh
var _arc_glow_mesh: CylinderMesh
var _arc_core_flash_mesh: SphereMesh
var _arc_glow_flash_mesh: SphereMesh
var _active_arc_chains: Array[Node3D] = []


func setup(
	world_center: Vector3,
	outward_normal: Vector3,
	up_hint: Vector3,
	cell_count: int,
	max_span: int,
	cell_size: float,
	health: int,
	portal_color: Color
) -> void:
	_cell_size = cell_size
	var count := maxi(cell_count, 1)
	var span := maxi(max_span, 1)
	while span * span < count:
		span += 1
	_cell_offsets = _generate_connected_cells(count, span)
	_update_cell_bounds()

	var bounds_cells := _max_cell - _min_cell + Vector2i.ONE
	_width = float(maxi(bounds_cells.x, bounds_cells.y)) * _cell_size
	var furthest_cell := 0.0
	for offset in _cell_offsets:
		furthest_cell = maxf(furthest_cell, Vector2(offset).length() * _cell_size)
	hit_radius = furthest_cell + _cell_size * 0.75
	hp = maxi(health, 1)
	max_hp = hp

	var normal := outward_normal.normalized()
	var right := up_hint.cross(normal).normalized()
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT.cross(normal).normalized()
	var local_up := normal.cross(right).normalized()
	global_transform = Transform3D(Basis(right, local_up, normal).orthonormalized(), world_center)

	add_to_group("target")
	add_to_group("room_breach")
	monitoring = true
	monitorable = true
	collision_layer = 0
	collision_mask = 1

	for offset in _cell_offsets:
		var shape := BoxShape3D.new()
		shape.size = Vector3(_cell_size * 0.92, _cell_size * 0.92, 8.0)
		var collision := CollisionShape3D.new()
		collision.shape = shape
		collision.position = Vector3(float(offset.x) * _cell_size, float(offset.y) * _cell_size, 0.0)
		add_child(collision)

	_build_tiles()
	_build_portal(portal_color)
	_build_electric_arc_sources()
	_build_electric_arc_resources()


func get_hit_radius() -> float:
	return hit_radius


func get_width() -> float:
	return _width


func get_bounds_size() -> Vector2:
	var bounds_cells := _max_cell - _min_cell + Vector2i.ONE
	return Vector2(float(bounds_cells.x) * _cell_size, float(bounds_cells.y) * _cell_size)


func get_blocker_world_centers() -> Array[Vector3]:
	var centers: Array[Vector3] = []
	for y in range(_min_cell.y, _max_cell.y + 1):
		for x in range(_min_cell.x, _max_cell.x + 1):
			var offset := Vector2i(x, y)
			if offset not in _cell_offsets:
				centers.append(to_global(Vector3(float(x) * _cell_size, float(y) * _cell_size, 0.0)))
	return centers


func get_cell_size() -> float:
	return _cell_size


func allows_passage(world_position: Vector3) -> bool:
	if not _opened:
		return false
	return _contains_local_position(to_local(world_position))


func register_hit(_impact_from: Vector3, amount: int = 1) -> void:
	if _opened or _opening or amount <= 0:
		return
	hp = maxi(hp - amount, 0)
	var integrity := float(hp) / float(maxi(max_hp, 1))
	for mat in _tile_materials:
		mat.set_shader_parameter("integrity", integrity)
	if hp <= 0:
		_begin_opening()


func apply_bomb_damage(amount: int) -> void:
	register_hit(global_position, amount)


func _physics_process(delta: float) -> void:
	if _opening:
		return
	if not _opened:
		_cleanup_electric_arcs()
		_arc_timer -= delta
		if _arc_timer <= 0.0:
			var runner_count := randi_range(1, 4)
			for i in range(runner_count):
				if _active_arc_chains.size() >= MAX_ACTIVE_ARC_CHAINS:
					break
				_spawn_electric_arc()
			_arc_timer = randf_range(0.45, 1.10)
		return
	if _entered:
		return
	var player := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
	if not is_instance_valid(player):
		return
	var local_pos := to_local(player.global_position)
	if _contains_local_position(local_pos) and local_pos.z >= 0.0 and local_pos.z <= 24.0:
		_entered = true
		breach_entered.emit()


func _contains_local_position(local_pos: Vector3) -> bool:
	var half_cell := _cell_size * 0.48
	for offset in _cell_offsets:
		var center := Vector2(float(offset.x) * _cell_size, float(offset.y) * _cell_size)
		if absf(local_pos.x - center.x) <= half_cell and absf(local_pos.y - center.y) <= half_cell:
			return true
	return false


func _generate_connected_cells(cell_count: int, max_span: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = [Vector2i.ZERO]
	var occupied := {Vector2i.ZERO: true}

	while cells.size() < cell_count:
		var candidates: Array[Vector2i] = []
		var candidate_set: Dictionary = {}
		for cell in cells:
			for direction in CELL_DIRECTIONS:
				var candidate := cell + direction
				if occupied.has(candidate) or candidate_set.has(candidate):
					continue
				if _shape_fits_with_candidate(cells, candidate, max_span):
					candidates.append(candidate)
					candidate_set[candidate] = true
		if candidates.is_empty():
			break
		var chosen: Vector2i = candidates.pick_random()
		cells.append(chosen)
		occupied[chosen] = true

	var min_cell := cells[0]
	var max_cell := cells[0]
	for cell in cells:
		min_cell.x = mini(min_cell.x, cell.x)
		min_cell.y = mini(min_cell.y, cell.y)
		max_cell.x = maxi(max_cell.x, cell.x)
		max_cell.y = maxi(max_cell.y, cell.y)
	var shift := Vector2i(
		floori(float(min_cell.x + max_cell.x) * 0.5),
		floori(float(min_cell.y + max_cell.y) * 0.5)
	)
	for i in range(cells.size()):
		cells[i] -= shift
	return cells


func _shape_fits_with_candidate(cells: Array[Vector2i], candidate: Vector2i, max_span: int) -> bool:
	var min_x := candidate.x
	var max_x := candidate.x
	var min_y := candidate.y
	var max_y := candidate.y
	for cell in cells:
		min_x = mini(min_x, cell.x)
		max_x = maxi(max_x, cell.x)
		min_y = mini(min_y, cell.y)
		max_y = maxi(max_y, cell.y)
	return max_x - min_x + 1 <= max_span and max_y - min_y + 1 <= max_span


func _update_cell_bounds() -> void:
	_min_cell = _cell_offsets[0]
	_max_cell = _cell_offsets[0]
	for cell in _cell_offsets:
		_min_cell.x = mini(_min_cell.x, cell.x)
		_min_cell.y = mini(_min_cell.y, cell.y)
		_max_cell.x = maxi(_max_cell.x, cell.x)
		_max_cell.y = maxi(_max_cell.y, cell.y)
	var radius_x := maxi(absi(_min_cell.x), absi(_max_cell.x))
	var radius_y := maxi(absi(_min_cell.y), absi(_max_cell.y))
	_min_cell = Vector2i(-radius_x, -radius_y)
	_max_cell = Vector2i(radius_x, radius_y)


func _build_electric_arc_sources() -> void:
	var seen_edges: Dictionary = {}
	for offset in _cell_offsets:
		var center := Vector2i(offset.x * 2, offset.y * 2)
		var bottom_left := center + Vector2i(-1, -1)
		var bottom_right := center + Vector2i(1, -1)
		var top_left := center + Vector2i(-1, 1)
		var top_right := center + Vector2i(1, 1)
		_append_arc_source(seen_edges, bottom_left, bottom_right)
		_append_arc_source(seen_edges, bottom_right, top_right)
		_append_arc_source(seen_edges, top_right, top_left)
		_append_arc_source(seen_edges, top_left, bottom_left)


func _append_arc_source(seen_edges: Dictionary, a: Vector2i, b: Vector2i) -> void:
	var first := a
	var second := b
	if first.x > second.x or (first.x == second.x and first.y > second.y):
		var swap := first
		first = second
		second = swap
	var edge_key := "%d:%d:%d:%d" % [first.x, first.y, second.x, second.y]
	if seen_edges.has(edge_key):
		return
	seen_edges[edge_key] = true
	var half_cell := _cell_size * 0.5
	var arc_z := -0.18
	_perimeter_edges.append({
		"a": Vector3(float(first.x) * half_cell, float(first.y) * half_cell, arc_z),
		"b": Vector3(float(second.x) * half_cell, float(second.y) * half_cell, arc_z),
	})


func _build_electric_arc_resources() -> void:
	_arc_core_mat = StandardMaterial3D.new()
	_arc_core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc_core_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_arc_core_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_arc_core_mat.albedo_color = Color(1.0, 0.08, 0.18, 1.0)
	_arc_core_mat.emission_enabled = true
	_arc_core_mat.emission = Color(1.0, 0.12, 0.24, 1.0)
	_arc_core_mat.emission_energy_multiplier = 9.0

	_arc_glow_mat = StandardMaterial3D.new()
	_arc_glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_arc_glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_arc_glow_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_arc_glow_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_arc_glow_mat.albedo_color = Color(1.0, 0.015, 0.08, 0.18)
	_arc_glow_mat.emission_enabled = true
	_arc_glow_mat.emission = Color(1.0, 0.01, 0.06, 1.0)
	_arc_glow_mat.emission_energy_multiplier = 4.5

	_arc_core_mesh = CylinderMesh.new()
	_arc_core_mesh.top_radius = 0.12
	_arc_core_mesh.bottom_radius = 0.12
	_arc_core_mesh.height = 1.0
	_arc_core_mesh.radial_segments = 6
	_arc_core_mesh.rings = 1
	_arc_core_mesh.material = _arc_core_mat

	_arc_glow_mesh = CylinderMesh.new()
	_arc_glow_mesh.top_radius = 0.36
	_arc_glow_mesh.bottom_radius = 0.36
	_arc_glow_mesh.height = 1.0
	_arc_glow_mesh.radial_segments = 6
	_arc_glow_mesh.rings = 1
	_arc_glow_mesh.material = _arc_glow_mat

	_arc_core_flash_mesh = SphereMesh.new()
	_arc_core_flash_mesh.radius = 0.34
	_arc_core_flash_mesh.height = 0.68
	_arc_core_flash_mesh.radial_segments = 8
	_arc_core_flash_mesh.rings = 4
	_arc_core_flash_mesh.material = _arc_core_mat

	_arc_glow_flash_mesh = SphereMesh.new()
	_arc_glow_flash_mesh.radius = 0.90
	_arc_glow_flash_mesh.height = 1.80
	_arc_glow_flash_mesh.radial_segments = 8
	_arc_glow_flash_mesh.rings = 4
	_arc_glow_flash_mesh.material = _arc_glow_mat


func _cleanup_electric_arcs() -> void:
	for i in range(_active_arc_chains.size() - 1, -1, -1):
		if not is_instance_valid(_active_arc_chains[i]):
			_active_arc_chains.remove_at(i)


func _get_arc_neighbors(vertex: Vector3) -> Array[Vector3]:
	var neighbors: Array[Vector3] = []
	for edge in _perimeter_edges:
		var a: Vector3 = edge.get("a", Vector3.ZERO)
		var b: Vector3 = edge.get("b", Vector3.ZERO)
		if a.is_equal_approx(vertex) and b not in neighbors:
			neighbors.append(b)
		elif b.is_equal_approx(vertex) and a not in neighbors:
			neighbors.append(a)
	return neighbors


func _build_random_arc_path() -> Array[Vector3]:
	var edge: Dictionary = _perimeter_edges.pick_random()
	var start: Vector3 = edge.get("a", Vector3.ZERO)
	var current: Vector3 = edge.get("b", Vector3.ZERO)
	if randf() < 0.5:
		var swap := start
		start = current
		current = swap

	var path: Array[Vector3] = [start, current]
	var previous := start
	var desired_vertices := randi_range(4, 10)
	while path.size() < desired_vertices:
		var neighbors := _get_arc_neighbors(current)
		var candidates: Array[Vector3] = []
		for neighbor in neighbors:
			if not neighbor.is_equal_approx(previous):
				candidates.append(neighbor)
		if candidates.is_empty():
			candidates = neighbors
		if candidates.is_empty():
			break

		var incoming_direction := (current - previous).normalized()
		var turning_candidates: Array[Vector3] = []
		for candidate in candidates:
			var outgoing_direction := (candidate - current).normalized()
			if absf(incoming_direction.dot(outgoing_direction)) < 0.5:
				turning_candidates.append(candidate)
		if not turning_candidates.is_empty() and randf() < 0.72:
			candidates = turning_candidates

		var next_vertex: Vector3 = candidates.pick_random()
		path.append(next_vertex)
		previous = current
		current = next_vertex
	return path


func _build_jagged_edge_points(start: Vector3, finish: Vector3) -> Array[Vector3]:
	var points: Array[Vector3] = []
	var edge_direction := (finish - start).normalized()
	var planar_jitter := Vector3(-edge_direction.y, edge_direction.x, 0.0)
	var point_count := randi_range(5, 8)
	for point_index in range(point_count):
		var t := float(point_index) / float(point_count - 1)
		var point := start.lerp(finish, t)
		if point_index > 0 and point_index < point_count - 1:
			point += planar_jitter * randf_range(-1.8, 1.8)
			point.z += randf_range(-2.6, 2.6)
		points.append(point)
	return points


func _spawn_electric_arc(final_discharge: bool = false) -> void:
	if _perimeter_edges.is_empty():
		return
	if not final_discharge and (_opened or _active_arc_chains.size() >= MAX_ACTIVE_ARC_CHAINS):
		return

	var path_vertices := _build_random_arc_path()
	if path_vertices.size() < 2:
		return

	SFX.play("electric_buzz", randf_range(-12.0, -4.0), 0.0)

	var arc_root := Node3D.new()
	add_child(arc_root)
	_active_arc_chains.append(arc_root)

	var sections: Array[Node3D] = []
	var section_materials: Array[Dictionary] = []
	for i in range(path_vertices.size() - 1):
		var section := Node3D.new()
		section.visible = false
		arc_root.add_child(section)
		var core_mat := _arc_core_mat.duplicate() as StandardMaterial3D
		var glow_mat := _arc_glow_mat.duplicate() as StandardMaterial3D
		var fire_color: Color = BLUE_ARC_COLORS.pick_random()
		_set_arc_material_color(core_mat, glow_mat, fire_color, randf_range(0.82, 1.0))
		_add_arc_polyline(
			section,
			_build_jagged_edge_points(path_vertices[i], path_vertices[i + 1]),
			core_mat,
			glow_mat
		)
		sections.append(section)
		section_materials.append({"core": core_mat, "glow": glow_mat, "color": fire_color})

	var head_core_mat := _arc_core_mat.duplicate() as StandardMaterial3D
	var head_glow_mat := _arc_glow_mat.duplicate() as StandardMaterial3D
	var head := Node3D.new()
	head.position = path_vertices[0]
	arc_root.add_child(head)
	_add_arc_flash(head, Vector3.ZERO, head_core_mat, head_glow_mat)

	var total_duration := randf_range(0.30, 1.50)
	var tail_length := mini(randi_range(2, 4), sections.size())
	_run_electric_arc(
		arc_root,
		head,
		path_vertices,
		sections,
		section_materials,
		total_duration,
		tail_length,
		head_core_mat,
		head_glow_mat
	)


func _run_electric_arc(
	arc_root: Node3D,
	head: Node3D,
	path_vertices: Array[Vector3],
	sections: Array[Node3D],
	section_materials: Array[Dictionary],
	total_duration: float,
	tail_length: int,
	head_core_mat: StandardMaterial3D,
	head_glow_mat: StandardMaterial3D
) -> void:
	var edge_duration := total_duration / float(maxi(sections.size(), 1))
	_spawn_arc_vertex_flash(arc_root, path_vertices[0], head_core_mat, head_glow_mat)

	for i in range(sections.size()):
		if not is_instance_valid(arc_root) or not is_instance_valid(head):
			return
		var mats: Dictionary = section_materials[i]
		var fire_color: Color = mats.get("color", BLUE_ARC_COLORS[1])
		_set_arc_material_color(head_core_mat, head_glow_mat, fire_color, 1.0)
		var movement := head.create_tween()
		movement.tween_property(head, "position", path_vertices[i + 1], edge_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		await movement.finished
		if not is_instance_valid(arc_root):
			return
		sections[i].visible = true
		_spawn_arc_vertex_flash(
			arc_root,
			path_vertices[i + 1],
			mats.get("core") as StandardMaterial3D,
			mats.get("glow") as StandardMaterial3D
		)
		var expired_section := i - tail_length
		if expired_section >= 0:
			sections[expired_section].visible = false
		var oldest_visible_section := maxi(0, i - tail_length + 1)
		_trim_arc_tail_section(sections[oldest_visible_section])

	if not is_instance_valid(arc_root):
		return
	await _fade_electric_arc(
		arc_root,
		head,
		section_materials,
		head_core_mat,
		head_glow_mat
	)


func _trim_arc_tail_section(section: Node3D) -> void:
	if not is_instance_valid(section) or section.has_meta("tail_trimmed"):
		return
	section.set_meta("tail_trimmed", true)
	var segment_count := int(section.get_child_count() / 2)
	if segment_count <= 1:
		return
	var hidden_segments := randi_range(1, maxi(1, ceili(float(segment_count) * randf_range(0.25, 0.55))))
	for segment_index in range(hidden_segments):
		var glow_index := segment_index * 2
		var core_index := glow_index + 1
		if glow_index < section.get_child_count():
			section.get_child(glow_index).visible = false
		if core_index < section.get_child_count():
			section.get_child(core_index).visible = false


func _fade_electric_arc(
	arc_root: Node3D,
	head: Node3D,
	section_materials: Array[Dictionary],
	head_core_mat: StandardMaterial3D,
	head_glow_mat: StandardMaterial3D
) -> void:
	var fade_entries: Array[Dictionary] = [
		{"mat": head_core_mat, "color": head_core_mat.albedo_color, "energy": head_core_mat.emission_energy_multiplier},
		{"mat": head_glow_mat, "color": head_glow_mat.albedo_color, "energy": head_glow_mat.emission_energy_multiplier},
	]
	for mats in section_materials:
		var core_mat := mats.get("core") as StandardMaterial3D
		var glow_mat := mats.get("glow") as StandardMaterial3D
		fade_entries.append({"mat": core_mat, "color": core_mat.albedo_color, "energy": core_mat.emission_energy_multiplier})
		fade_entries.append({"mat": glow_mat, "color": glow_mat.albedo_color, "energy": glow_mat.emission_energy_multiplier})

	var fade_duration := randf_range(0.30, 0.42)
	var fade := arc_root.create_tween().set_parallel(true)
	fade.tween_method(func(t: float) -> void:
		for entry in fade_entries:
			var mat := entry.get("mat") as StandardMaterial3D
			if not is_instance_valid(mat):
				continue
			var base_color: Color = entry.get("color", Color.WHITE)
			base_color.a *= 1.0 - t
			mat.albedo_color = base_color
			mat.emission_energy_multiplier = lerpf(float(entry.get("energy", 1.0)), 0.0, t)
	, 0.0, 1.0, fade_duration)
	fade.tween_property(head, "scale", Vector3.ZERO, fade_duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await fade.finished
	if is_instance_valid(arc_root):
		arc_root.queue_free()


func _set_arc_material_color(
	core_mat: StandardMaterial3D,
	glow_mat: StandardMaterial3D,
	fire_color: Color,
	pulse: float
) -> void:
	core_mat.albedo_color = fire_color
	core_mat.emission = fire_color
	core_mat.emission_energy_multiplier = lerpf(11.0, 19.0, pulse)
	glow_mat.albedo_color = Color(fire_color.r, fire_color.g * 0.72, fire_color.b * 0.48, 0.24)
	glow_mat.emission = fire_color
	glow_mat.emission_energy_multiplier = lerpf(5.0, 10.0, pulse)


func _add_arc_polyline(
	root: Node3D,
	points: Array[Vector3],
	core_mat: StandardMaterial3D,
	glow_mat: StandardMaterial3D
) -> void:
	for i in range(points.size() - 1):
		_add_arc_segment(root, points[i], points[i + 1], _arc_glow_mesh, glow_mat)
		_add_arc_segment(root, points[i], points[i + 1], _arc_core_mesh, core_mat)


func _add_arc_segment(
	root: Node3D,
	start: Vector3,
	finish: Vector3,
	segment_mesh: CylinderMesh,
	material: StandardMaterial3D
) -> void:
	var segment_vector := finish - start
	var segment_length := segment_vector.length()
	if segment_length <= 0.001:
		return
	var up := segment_vector / segment_length
	var reference := Vector3.FORWARD if absf(up.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var right := reference.cross(up).normalized()
	var forward := up.cross(right).normalized()
	var segment := MeshInstance3D.new()
	segment.mesh = segment_mesh
	segment.material_override = material
	segment.transform = Transform3D(
		Basis(right, up * segment_length, forward),
		(start + finish) * 0.5
	)
	root.add_child(segment)


func _add_arc_flash(
	root: Node3D,
	position: Vector3,
	core_mat: StandardMaterial3D,
	glow_mat: StandardMaterial3D
) -> void:
	var glow := MeshInstance3D.new()
	glow.mesh = _arc_glow_flash_mesh
	glow.material_override = glow_mat
	glow.position = position
	glow.scale = Vector3.ONE * randf_range(0.8, 1.20)
	root.add_child(glow)
	var core := MeshInstance3D.new()
	core.mesh = _arc_core_flash_mesh
	core.material_override = core_mat
	core.position = position
	core.scale = Vector3.ONE * randf_range(0.7, 1.05)
	root.add_child(core)


func _spawn_arc_vertex_flash(
	root: Node3D,
	position: Vector3,
	core_mat: StandardMaterial3D,
	glow_mat: StandardMaterial3D
) -> void:
	if not is_instance_valid(root):
		return
	var flash := Node3D.new()
	flash.position = position
	root.add_child(flash)
	_add_arc_flash(flash, Vector3.ZERO, core_mat, glow_mat)
	flash.scale = Vector3.ONE * 1.25
	var flash_tw := flash.create_tween()
	flash_tw.tween_property(flash, "scale", Vector3.ZERO, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	flash_tw.tween_callback(flash.queue_free)


func _build_tiles() -> void:
	var shader := Shader.new()
	shader.code = BREACH_SHADER_CODE
	var tile_size := _cell_size * 0.88

	for i in range(_cell_offsets.size()):
		var offset := _cell_offsets[i]
		var quad := QuadMesh.new()
		quad.size = Vector2(tile_size, tile_size)
		var mat := ShaderMaterial.new()
		mat.shader = shader
		quad.material = mat

		var tile := MeshInstance3D.new()
		tile.mesh = quad
		tile.position = Vector3(float(offset.x) * _cell_size, float(offset.y) * _cell_size, 0.0)
		add_child(tile)
		_tiles.append(tile)
		_tile_materials.append(mat)


func _build_portal(portal_color: Color) -> void:
	var shader := Shader.new()
	shader.code = PORTAL_SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("portal_color", portal_color)

	_portal = Node3D.new()
	_portal.visible = false
	add_child(_portal)
	for offset in _cell_offsets:
		var quad := QuadMesh.new()
		quad.size = Vector2(_cell_size * 0.96, _cell_size * 0.96)
		quad.material = mat
		var portal_tile := MeshInstance3D.new()
		portal_tile.mesh = quad
		portal_tile.position = Vector3(float(offset.x) * _cell_size, float(offset.y) * _cell_size, 0.12)
		_portal.add_child(portal_tile)


func _begin_opening() -> void:
	if _opening or _opened:
		return
	_opening = true
	remove_from_group("target")
	_cleanup_electric_arcs()
	if _active_arc_chains.is_empty():
		var emergency_runner_count := randi_range(1, 2)
		for i in range(emergency_runner_count):
			_spawn_electric_arc(true)

	var explosion_duration := randf_range(1.0, 1.4)
	_shatter_electric_runners(explosion_duration)
	await get_tree().create_timer(explosion_duration, false).timeout
	if is_instance_valid(self):
		_complete_opening()


func _collect_runner_meshes(node: Node, meshes: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			meshes.append(child as MeshInstance3D)
		_collect_runner_meshes(child, meshes)


func _shatter_electric_runners(duration: float) -> void:
	var source_meshes: Array[MeshInstance3D] = []
	for arc_root in _active_arc_chains:
		if is_instance_valid(arc_root):
			_collect_runner_meshes(arc_root, source_meshes)
	source_meshes.shuffle()
	var fragment_count := mini(source_meshes.size(), MAX_SHATTER_FRAGMENTS)

	for i in range(fragment_count):
		var source := source_meshes[i]
		if not is_instance_valid(source) or source.mesh == null:
			continue
		var fragment := MeshInstance3D.new()
		fragment.mesh = source.mesh
		fragment.material_override = source.material_override
		add_child(fragment)
		fragment.global_transform = source.global_transform
		fragment.visible = true

		var direction := Vector3(
			randf_range(-1.0, 1.0),
			randf_range(-1.0, 1.0),
			randf_range(-1.0, 1.0)
		).normalized()
		if direction.length_squared() < 0.01:
			direction = Vector3.FORWARD
		var target_position := fragment.position + direction * randf_range(16.0, 42.0)
		var target_rotation := fragment.rotation + Vector3(
			randf_range(-TAU * 2.0, TAU * 2.0),
			randf_range(-TAU * 2.0, TAU * 2.0),
			randf_range(-TAU * 2.0, TAU * 2.0)
		)
		var fragment_tw := fragment.create_tween().set_parallel(true)
		fragment_tw.tween_property(fragment, "position", target_position, duration).set_trans(Tween.TRANS_LINEAR)
		fragment_tw.tween_property(fragment, "rotation", target_rotation, duration).set_trans(Tween.TRANS_LINEAR)
		fragment_tw.tween_property(fragment, "scale", Vector3.ZERO, duration * 0.35).set_delay(duration * 0.65).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		fragment_tw.chain().tween_callback(fragment.queue_free)

	for arc_root in _active_arc_chains:
		if is_instance_valid(arc_root):
			arc_root.queue_free()
	_active_arc_chains.clear()


func _complete_opening() -> void:
	if _opened:
		return
	_opening = false
	_opened = true
	_portal.visible = true
	SFX.play("pillar_shatter", 1.5, 0.04)

	for tile in _tiles:
		if not is_instance_valid(tile):
			continue
		var direction := Vector3(
			randf_range(-0.35, 0.35),
			randf_range(-0.35, 0.35),
			randf_range(0.8, 1.4)
		).normalized()
		var tw := tile.create_tween().set_parallel(true)
		tw.tween_property(tile, "position", tile.position + direction * randf_range(8.0, 18.0), 0.32)
		tw.tween_property(tile, "scale", Vector3.ZERO, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.chain().tween_callback(tile.queue_free)

	breach_opened.emit()
