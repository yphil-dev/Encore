class_name RoomBreach
extends Area3D

signal breach_opened
signal breach_entered

const BREACH_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add;
uniform float phase_offset = 0.0;
uniform float integrity : hint_range(0.0, 1.0) = 1.0;
void fragment() {
	float pulse = 0.5 + 0.5 * sin(TIME * 4.6 + phase_offset);
	float edge = 1.0 - smoothstep(0.34, 0.49, max(abs(UV.x - 0.5), abs(UV.y - 0.5)));
	vec3 cold_green = vec3(0.08, 0.72, 0.34);
	vec3 hot_green = vec3(0.40, 1.0, 0.66);
	vec3 col = mix(cold_green, hot_green, pulse * 0.72 + (1.0 - integrity) * 0.22);
	ALBEDO = col;
	EMISSION = col * (1.8 + pulse * 2.8 + (1.0 - integrity) * 1.4);
	ALPHA = (0.32 + pulse * 0.34) * edge;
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

var hp: int = 1
var max_hp: int = 1
var hit_radius: float = 30.0

var _opened: bool = false
var _entered: bool = false
var _width: float = 60.0
var _cell_size: float = 20.0
var _cell_offsets: Array[Vector2i] = []
var _min_cell := Vector2i.ZERO
var _max_cell := Vector2i.ZERO
var _tiles: Array[MeshInstance3D] = []
var _tile_materials: Array[ShaderMaterial] = []
var _portal: Node3D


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
	if _opened or amount <= 0:
		return
	hp = maxi(hp - amount, 0)
	var integrity := float(hp) / float(maxi(max_hp, 1))
	for mat in _tile_materials:
		mat.set_shader_parameter("integrity", integrity)
	if hp <= 0:
		_open()


func apply_bomb_damage(amount: int) -> void:
	register_hit(global_position, amount)


func _physics_process(_delta: float) -> void:
	if not _opened or _entered:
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
		mat.set_shader_parameter("phase_offset", float(offset.x * 7 + offset.y * 13 + i * 5) * 0.31)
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


func _open() -> void:
	_opened = true
	remove_from_group("target")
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
