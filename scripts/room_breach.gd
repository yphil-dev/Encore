class_name RoomBreach
extends Area3D

signal breach_opened
signal breach_entered

const BREACH_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add;
uniform float integrity : hint_range(0.0, 1.0) = 1.0;
uniform vec4 breach_color : source_color = vec4(1.0, 0.12, 0.01, 1.0);
void fragment() {
	float damage_heat = (1.0 - integrity) * 0.42;
	vec3 color = mix(breach_color.rgb, vec3(1.0, 0.025, 0.005), damage_heat);
	ALBEDO = color;
	EMISSION = color * 4.2;
	ALPHA = 0.42;
}
"""

const RIM_FEEDBACK_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled;

uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float age = fract(TIME * 0.40 - UV.x + 0.022) - 0.022;
	float taper = pow(1.0 - clamp(age / 0.30, 0.0, 1.0), 1.4);
	float across = abs(UV.y * 2.0 - 1.0);
	float nose = smoothstep(-0.022, 0.006, age);
	float width = mix(0.10, 1.0, taper * nose);
	float comet = nose * taper * (1.0 - smoothstep(width * 0.45, width, across));
	float flash = hit_flash * (1.0 - smoothstep(0.08, 0.65, across)) * 0.8;
	vec3 amber = vec3(1.0, 0.46, 0.07);
	vec3 head = vec3(1.0, 0.91, 0.48);
	ALBEDO = mix(amber, head, smoothstep(0.45, 0.92, comet));
	EMISSION = ALBEDO * (0.42 + comet * 0.9);
	ALPHA = max(comet, flash);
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
const BREACH_EXPLOSION_DURATION: float = 2.769
const SPARK_DISCHARGE_DURATION: float = 0.175
const ACTIVATION_DURATION: float = 5.0
const ACTIVATION_GROW_DURATION: float = 4.5
const ACTIVATION_RECESS_DURATION: float = 0.5
const RIM_HIT_FLASH_DURATION: float = 0.16
const ACTIVATION_ORANGE := Color(1.0, 0.24, 0.008, 1.0)
const ACTIVATION_RED := Color(1.0, 0.025, 0.004, 1.0)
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

var _activated: bool = false
var _opened: bool = false
var _opening: bool = false
var _entered: bool = false
var _width: float = 60.0
var _cell_size: float = 20.0
var _activation_volume_color := Color(1.0, 0.24, 0.008, 1.0)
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
var _outline_root: Node3D = null
var _outline_enabled: bool = false
var _outline_entries: Array[Dictionary] = []
var _rim_feedback: MeshInstance3D
var _rim_feedback_material: ShaderMaterial
var _rim_hit_tween: Tween
var _activation_pillars_scheduled: Dictionary = {}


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
	_activation_volume_color = portal_color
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

	add_to_group("room_breach")
	monitoring = true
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
	_build_perimeter_edges()
	_build_activation_outline()
	_build_rim_feedback()
	call_deferred("_run_activation_sequence")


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


func get_cell_offsets() -> Array[Vector2i]:
	return _cell_offsets.duplicate()


func allows_passage(world_position: Vector3) -> bool:
	if not _opened:
		return false
	return _contains_local_position(to_local(world_position))


func register_hit(_impact_from: Vector3, amount: int = 1) -> void:
	if not _activated or _opened or _opening or amount <= 0:
		return
	hp = maxi(hp - amount, 0)
	var integrity := float(hp) / float(maxi(max_hp, 1))
	for mat in _tile_materials:
		mat.set_shader_parameter("integrity", integrity)
	if hp <= 0:
		_begin_opening()
	else:
		_flash_rim_hit()


func _physics_process(delta: float) -> void:
	if _outline_enabled and not _opening and not _opened:
		_update_activation_outline(delta)
	if _opening or not _activated:
		return
	if not _opened:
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


func _build_perimeter_edges() -> void:
	var unmatched_edges: Dictionary = {}
	for offset in _cell_offsets:
		var center := Vector2i(offset.x * 2, offset.y * 2)
		var bottom_left := center + Vector2i(-1, -1)
		var bottom_right := center + Vector2i(1, -1)
		var top_left := center + Vector2i(-1, 1)
		var top_right := center + Vector2i(1, 1)
		_toggle_perimeter_edge(unmatched_edges, bottom_left, bottom_right)
		_toggle_perimeter_edge(unmatched_edges, bottom_right, top_right)
		_toggle_perimeter_edge(unmatched_edges, top_right, top_left)
		_toggle_perimeter_edge(unmatched_edges, top_left, bottom_left)

	var half_cell := _cell_size * 0.5
	for edge_value in unmatched_edges.values():
		var edge: Dictionary = edge_value
		var first: Vector2i = edge.get("a", Vector2i.ZERO)
		var second: Vector2i = edge.get("b", Vector2i.ZERO)
		_perimeter_edges.append({
			"a": Vector3(float(first.x) * half_cell, float(first.y) * half_cell, 0.18),
			"b": Vector3(float(second.x) * half_cell, float(second.y) * half_cell, 0.18),
			"reversed": edge["reversed"],
		})


func _toggle_perimeter_edge(unmatched_edges: Dictionary, a: Vector2i, b: Vector2i) -> void:
	var first := a
	var second := b
	if first.x > second.x or (first.x == second.x and first.y > second.y):
		var swap := first
		first = second
		second = swap
	var edge_key := "%d:%d:%d:%d" % [first.x, first.y, second.x, second.y]
	if unmatched_edges.has(edge_key):
		unmatched_edges.erase(edge_key)
	else:
		unmatched_edges[edge_key] = {"a": first, "b": second, "reversed": first != a}


func _trace_outer_rim() -> PackedVector3Array:
	var outgoing := {}
	var start := Vector3(INF, INF, 0.0)
	for edge in _perimeter_edges:
		var a: Vector3 = edge["b"] if edge["reversed"] else edge["a"]
		var b: Vector3 = edge["a"] if edge["reversed"] else edge["b"]
		var neighbors: Array = outgoing.get_or_add(a, [])
		neighbors.append(b)
		if a.x < start.x or (a.x == start.x and a.y < start.y):
			start = a

	var path := PackedVector3Array()
	var point := start
	var incoming := Vector3.ZERO
	for i in range(_perimeter_edges.size()):
		path.append(point)
		var best_turn := INF
		var next := point
		# The filled cells are on the left. Take the rightmost turn at shared corners
		# to follow the outside rather than crossing onto the rim of a hole.
		for candidate: Vector3 in outgoing.get(point, []):
			var direction := candidate - point
			var turn := atan2(incoming.cross(direction).z, incoming.dot(direction)) if i > 0 else 0.0
			if turn < best_turn:
				best_turn = turn
				next = candidate
		if next == point:
			break
		incoming = next - point
		point = next
		if point == start:
			return path
	return PackedVector3Array()


func _build_rim_feedback() -> void:
	var path := _trace_outer_rim()
	var count := path.size()
	if count < 3:
		return

	var vertices := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var half_width := _cell_size * 0.065
	for i in range(count + 1):
		var center := path[i % count]
		var before := (center - path[posmod(i - 1, count)]).normalized()
		var after := (path[(i + 1) % count] - center).normalized()
		var miter := Vector3(-before.y - after.y, before.x + after.x, 0.0) / (1.0 + before.dot(after))
		center.z = -0.06
		vertices.append(center + miter * half_width)
		vertices.append(center - miter * half_width)
		var along := float(i) / float(count)
		uvs.append(Vector2(along, 0.0))
		uvs.append(Vector2(along, 1.0))
		if i < count:
			var j := i * 2
			indices.append_array(PackedInt32Array([j, j + 1, j + 2, j + 2, j + 1, j + 3]))

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shader := Shader.new()
	shader.code = RIM_FEEDBACK_SHADER_CODE
	_rim_feedback_material = ShaderMaterial.new()
	_rim_feedback_material.shader = shader
	_rim_feedback = MeshInstance3D.new()
	_rim_feedback.name = "BreachRimFeedback"
	_rim_feedback.mesh = mesh
	_rim_feedback.material_override = _rim_feedback_material
	_rim_feedback.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_rim_feedback.hide()
	add_child(_rim_feedback)


func _flash_rim_hit() -> void:
	if _rim_feedback_material == null:
		return
	if is_instance_valid(_rim_hit_tween):
		_rim_hit_tween.kill()
	_rim_feedback_material.set_shader_parameter(&"hit_flash", 1.0)
	_rim_hit_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_rim_hit_tween.tween_property(_rim_feedback_material, ^"shader_parameter/hit_flash", 0.0, RIM_HIT_FLASH_DURATION)


func _build_activation_outline() -> void:
	_outline_root = Node3D.new()
	_outline_root.visible = false
	add_child(_outline_root)
	for edge in _perimeter_edges:
		var edge_root := Node3D.new()
		_outline_root.add_child(edge_root)
		var core_mat := _make_activation_material(ACTIVATION_ORANGE, 0.92, 12.0)
		var glow_mat := _make_activation_material(ACTIVATION_RED, 0.24, 6.0)
		_add_activation_segment(edge_root, edge.get("a", Vector3.ZERO), edge.get("b", Vector3.ZERO), 0.16, core_mat)
		_add_activation_segment(edge_root, edge.get("a", Vector3.ZERO), edge.get("b", Vector3.ZERO), 0.52, glow_mat)
		_outline_entries.append({
			"root": edge_root,
			"core": core_mat,
			"glow": glow_mat,
			"timer": randf_range(0.02, 0.14),
		})


func _make_activation_material(color: Color, alpha: float, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	material.albedo_color = Color(color.r, color.g, color.b, alpha)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	return material


func _add_activation_segment(
	root: Node3D,
	start: Vector3,
	finish: Vector3,
	radius: float,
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
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 1
	var segment := MeshInstance3D.new()
	segment.mesh = mesh
	segment.material_override = material
	segment.transform = Transform3D(
		Basis(right, up * segment_length, forward),
		(start + finish) * 0.5
	)
	root.add_child(segment)


func _run_activation_sequence() -> void:
	_spawn_activation_volumes()
	await get_tree().create_timer(ACTIVATION_DURATION).timeout
	if not is_instance_valid(self) or _opened or _opening:
		return
	_outline_root.visible = true
	_outline_enabled = true
	_activated = true
	if is_instance_valid(_rim_feedback):
		_rim_feedback.show()
	add_to_group("target")


func _spawn_activation_volumes() -> void:
	for offset in _cell_offsets:
		var beam_length := randf_range(54.0, 156.0)
		var beam_mat := _make_activation_material(_activation_volume_color, 0.34, randf_range(5.5, 8.5))
		var beam_box := BoxMesh.new()
		beam_box.size = Vector3(_cell_size * 0.84, _cell_size * 0.84, beam_length)
		var beam_root := Node3D.new()
		beam_root.position = Vector3(float(offset.x) * _cell_size, float(offset.y) * _cell_size, -0.08)
		beam_root.scale = Vector3(1.0, 1.0, 0.01)
		add_child(beam_root)
		var beam := MeshInstance3D.new()
		beam.mesh = beam_box
		beam.material_override = beam_mat
		beam.position.z = -beam_length * 0.5
		beam_root.add_child(beam)
		_schedule_pillars_in_activation_volume(offset, beam_length)
		var beam_tween := beam_root.create_tween()
		beam_tween.tween_property(beam_root, "scale", Vector3.ONE, ACTIVATION_GROW_DURATION).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		beam_tween.tween_method(func(progress: float) -> void:
			if is_instance_valid(beam_root) and is_instance_valid(beam):
				beam_root.scale = Vector3(1.0, 1.0, lerpf(1.0, 0.01, progress))
				beam.transparency = progress
		, 0.0, 1.0, ACTIVATION_RECESS_DURATION).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		beam_tween.tween_callback(beam_root.queue_free)


func _schedule_pillars_in_activation_volume(offset: Vector2i, beam_length: float) -> void:
	var sample_radius := _cell_size * 0.40
	var sample_offsets: Array[Vector2] = [
		Vector2.ZERO,
		Vector2(sample_radius, 0.0), Vector2(-sample_radius, 0.0),
		Vector2(0.0, sample_radius), Vector2(0.0, -sample_radius),
		Vector2(sample_radius, sample_radius), Vector2(sample_radius, -sample_radius),
		Vector2(-sample_radius, sample_radius), Vector2(-sample_radius, -sample_radius),
	]
	var cell_center := Vector2(float(offset.x) * _cell_size, float(offset.y) * _cell_size)
	for pillar_value in get_tree().get_nodes_in_group("pillar"):
		var pillar := pillar_value as Node3D
		if not is_instance_valid(pillar) or not pillar.has_method("check_segment_hit"):
			continue
		var pillar_id := pillar.get_instance_id()
		if _activation_pillars_scheduled.has(pillar_id):
			continue
		for sample in sample_offsets:
			var ray_xy := cell_center + sample
			var ray_start := to_global(Vector3(ray_xy.x, ray_xy.y, -0.08))
			var ray_end := to_global(Vector3(ray_xy.x, ray_xy.y, -beam_length - 0.08))
			var hit_value = pillar.call("check_segment_hit", ray_start, ray_end)
			if hit_value == null:
				continue
			var hit_position := hit_value as Vector3
			var local_hit := to_local(hit_position)
			var distance_fraction := clampf((-local_hit.z - 0.08) / beam_length, 0.0, 1.0)
			var eased_time_fraction := acos(clampf(1.0 - distance_fraction * 2.0, -1.0, 1.0)) / PI
			_activation_pillars_scheduled[pillar_id] = true
			_destroy_pillar_after_activation_delay(pillar, hit_position, eased_time_fraction * ACTIVATION_GROW_DURATION)
			break


func _destroy_pillar_after_activation_delay(pillar: Node3D, hit_position: Vector3, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	if is_instance_valid(pillar) and pillar.has_method("destroy_by_breach"):
		pillar.call("destroy_by_breach", hit_position)


func _update_activation_outline(delta: float) -> void:
	for entry in _outline_entries:
		var timer := float(entry.get("timer", 0.0)) - delta
		if timer > 0.0:
			entry["timer"] = timer
			continue
		var edge_root := entry.get("root") as Node3D
		var core_mat := entry.get("core") as StandardMaterial3D
		var glow_mat := entry.get("glow") as StandardMaterial3D
		if not is_instance_valid(edge_root) or not is_instance_valid(core_mat) or not is_instance_valid(glow_mat):
			continue
		var visible_pulse := randf() > 0.16
		edge_root.visible = visible_pulse
		var fire_color := ACTIVATION_ORANGE if randf() > 0.48 else ACTIVATION_RED
		core_mat.albedo_color = Color(fire_color.r, fire_color.g, fire_color.b, randf_range(0.72, 1.0))
		core_mat.emission = fire_color
		core_mat.emission_energy_multiplier = randf_range(9.0, 17.0)
		glow_mat.albedo_color = Color(fire_color.r, fire_color.g * 0.62, fire_color.b, randf_range(0.12, 0.32))
		glow_mat.emission = fire_color
		glow_mat.emission_energy_multiplier = randf_range(3.5, 9.0)
		entry["timer"] = randf_range(0.035, 0.18)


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
		var tile_color := ACTIVATION_ORANGE.lerp(ACTIVATION_RED, randf_range(0.0, 0.55))
		mat.set_shader_parameter("breach_color", tile_color)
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
	SFX.play("breach_explosion", 6.0, 0.0)
	SFX.play("pillar_shatter", 1.5, 0.04)
	_opening = true
	remove_from_group("target")
	_outline_enabled = false
	if is_instance_valid(_outline_root):
		_outline_root.visible = false
	if is_instance_valid(_rim_feedback):
		_rim_feedback.hide()
	if is_instance_valid(_rim_hit_tween):
		_rim_hit_tween.kill()
	_eject_breach_tiles()
	_complete_opening()


func _collect_runner_meshes(node: Node, meshes: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D:
			meshes.append(child as MeshInstance3D)
		_collect_runner_meshes(child, meshes)


func _blink_and_fade_electric_runners() -> void:
	var runners := _active_arc_chains.duplicate()
	var meshes: Array[MeshInstance3D] = []
	for runner in runners:
		if is_instance_valid(runner):
			_collect_runner_meshes(runner, meshes)

	var blink := create_tween()
	for i in range(3):
		blink.tween_callback(func() -> void:
			for runner in runners:
				if is_instance_valid(runner):
					runner.visible = true
		)
		blink.tween_interval(0.03)
		blink.tween_callback(func() -> void:
			for runner in runners:
				if is_instance_valid(runner):
					runner.visible = false
		)
		blink.tween_interval(0.015)
	blink.tween_callback(func() -> void:
		for runner in runners:
			if is_instance_valid(runner):
				runner.visible = true
	)
	blink.tween_method(func(alpha: float) -> void:
		for mesh in meshes:
			if is_instance_valid(mesh):
				mesh.transparency = alpha
	, 0.0, 1.0, SPARK_DISCHARGE_DURATION - 0.135)
	await blink.finished
	for runner in runners:
		if is_instance_valid(runner):
			runner.queue_free()
	_active_arc_chains.clear()


func _eject_breach_tiles() -> void:
	for tile in _tiles:
		if not is_instance_valid(tile):
			continue
		var speed := randf_range(75.0, 110.0)
		var destination := tile.position + Vector3.FORWARD * speed * BREACH_EXPLOSION_DURATION
		var rotation_target := tile.rotation + Vector3(
			randf_range(-PI, PI),
			randf_range(-PI, PI),
			randf_range(-PI, PI)
		)
		var motion := tile.create_tween().set_parallel(true)
		motion.tween_property(tile, "position", destination, BREACH_EXPLOSION_DURATION).set_trans(Tween.TRANS_LINEAR)
		motion.tween_property(tile, "rotation", rotation_target, BREACH_EXPLOSION_DURATION).set_trans(Tween.TRANS_LINEAR)
		motion.chain().tween_callback(tile.queue_free)
	_tiles.clear()
	_tile_materials.clear()


func _complete_opening() -> void:
	if _opened:
		return
	_opening = false
	_opened = true
	_portal.visible = true
	breach_opened.emit()
