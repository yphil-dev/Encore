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

var hp: int = 1
var max_hp: int = 1
var hit_radius: float = 30.0

var _opened: bool = false
var _entered: bool = false
var _width: float = 60.0
var _tiles: Array[MeshInstance3D] = []
var _tile_materials: Array[ShaderMaterial] = []
var _portal: MeshInstance3D


func setup(
	world_center: Vector3,
	outward_normal: Vector3,
	up_hint: Vector3,
	grid_cells: int,
	cell_size: float,
	health: int,
	portal_color: Color
) -> void:
	var cells := maxi(grid_cells, 1)
	_width = float(cells) * cell_size
	hit_radius = _width * 0.72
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

	var shape := BoxShape3D.new()
	shape.size = Vector3(_width, _width, 8.0)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	add_child(collision)

	_build_tiles(cells, cell_size)
	_build_portal(portal_color)


func get_hit_radius() -> float:
	return hit_radius


func get_width() -> float:
	return _width


func allows_passage(world_position: Vector3) -> bool:
	if not _opened:
		return false
	var local_pos := to_local(world_position)
	var half := _width * 0.48
	return absf(local_pos.x) <= half and absf(local_pos.y) <= half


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
	var half := _width * 0.48
	if absf(local_pos.x) <= half and absf(local_pos.y) <= half and local_pos.z >= 0.0 and local_pos.z <= 24.0:
		_entered = true
		breach_entered.emit()


func _build_tiles(cells: int, cell_size: float) -> void:
	var shader := Shader.new()
	shader.code = BREACH_SHADER_CODE
	var tile_size := cell_size * 0.88
	var start := -float(cells - 1) * cell_size * 0.5

	for y in range(cells):
		for x in range(cells):
			var quad := QuadMesh.new()
			quad.size = Vector2(tile_size, tile_size)
			var mat := ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("phase_offset", float(x * 7 + y * 13) * 0.31)
			quad.material = mat

			var tile := MeshInstance3D.new()
			tile.mesh = quad
			tile.position = Vector3(start + float(x) * cell_size, start + float(y) * cell_size, 0.0)
			add_child(tile)
			_tiles.append(tile)
			_tile_materials.append(mat)


func _build_portal(portal_color: Color) -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(_width * 0.96, _width * 0.96)
	var shader := Shader.new()
	shader.code = PORTAL_SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("portal_color", portal_color)
	quad.material = mat

	_portal = MeshInstance3D.new()
	_portal.mesh = quad
	_portal.position.z = 0.12
	_portal.visible = false
	add_child(_portal)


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
