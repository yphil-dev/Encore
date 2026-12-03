@tool
extends MeshInstance3D

signal victory_room_cells_launched

@export var grid_size: float = 320.0
@export var cell_size: float = 20.0
@export var wall_height: float = 160.0

@export var line_color: Color = Color(0.15, 0.78, 1.0, 1.0)
@export var wall_color: Color = Color(1.0, 0.2, 0.55, 1.0)

@export_group("Level 1 Lattice Loop")
@export_range(1, 40, 1) var max_total_pillars: int = 18
@export var initial_seed_interval: float = 9.0

const SPAWN_CHANCE: float = 0.45
const MAX_PILLARS: int = 4
const SAFE_RADIUS: float = 44.0

const ROOM_HALF := 140.0       # 280m x 280m playable floor
const ROOM_HEIGHT := 150.0     # 150m tall ceiling
const TILE_SIZE := 26.0
const PILLAR_WIDTH := 15.0
const PILLAR_HEIGHT := 76.0    # Tall skyscrapers (~35x ship height!) to weave between
const PILLAR_COUNT := 6
const ROOM_BREACH_SCRIPT := preload("res://scripts/room_breach.gd")
const ROOM_TUNNEL_SCRIPT := preload("res://scripts/room_tunnel.gd")
const WORLD_SPAWNER_SCRIPT := preload("res://scripts/world_spawner.gd")
const VICTORY_SEQUENCE_SCRIPT := preload("res://scripts/victory_sequence.gd")

var _lattice_collapsed: bool = false

var _enemy_scene: PackedScene
var _player: Node3D
var enemy_deploy_interval: float = 4.5
var pillar_spawn_interval: float = 7.5
var _timer: float = 2.5
var _occupied: Dictionary = {}

var _perf_timer: float = 0.0

var _pillars_destroyed: int = 0
var _level_cleared: bool = false

const SPHERE_RADIUS: float = 155.0

var _room_shape: String = "cube"
var _wobbly_wall_mats: Array[ShaderMaterial] = []

var _branch_rhythm_timer: float = 0.0
var _first_pillar_spawned: bool = false

var _level_completing: bool = false
var _pillar_spawning_enabled: bool = true
var _room_breach: Area3D = null
var _room_tunnel: Node3D = null
var _breach_surface: String = ""
var _breach_open: bool = false
var _surface_colliders: Dictionary = {}
var _surface_visual_panels: Dictionary = {}
var _victory_started: bool = false

func _ready() -> void:
	position = Vector3.ZERO
	grid_size = 320.0
	cell_size = 20.0
	wall_height = 160.0

	if not Engine.is_editor_hint():
		var lvl: Dictionary = GameData.get_level_data()
		_room_shape = str(lvl.get("room_shape", "cube"))
		var theme: Color = lvl.get("pillar_color", line_color)
		enemy_deploy_interval = maxf(float(lvl.get("enemy_deploy_interval", 4.5)), 0.1)
		pillar_spawn_interval = maxf(float(lvl.get("pillar_spawn_interval", 7.5)), 0.1)
		line_color = theme
		wall_color = Color.from_hsv(fmod(theme.h + 0.12, 1.0), clampf(theme.s * 1.05, 0.0, 1.0), theme.v)
		SFX.play_level_music(GameData.current_level)

	if _room_shape == "sphere":
		mesh = null
		_build_sphere_arena()
	else:
		_build_base_grid()
		_build_arena_colliders_and_walls()

	if not Engine.is_editor_hint():
		_player = get_parent().get_node_or_null("PlayerShip")
		if ResourceLoader.exists("res://scenes/enemy.tscn"):
			_enemy_scene = load("res://scenes/enemy.tscn")
		elif ResourceLoader.exists("res://enemy.tscn"):
			_enemy_scene = load("res://enemy.tscn")
		call_deferred("_try_spawn_vertical_pillar")


func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return

	if not is_instance_valid(_player):
		_player = get_parent().get_node_or_null("PlayerShip")

	var lvl: Dictionary = GameData.get_level_data()

	if _room_shape == "sphere":
		_enforce_sphere_bounds()

	if _lattice_collapsed or _level_completing:
		return

	var effective_delta := delta

	if _pillar_spawning_enabled:
		# 1. If the player cleared all pillars, seed a fresh vertical root pillar
		if _occupied.is_empty():
			_timer += effective_delta
			if _timer >= 2.0:
				_timer = 0.0
				_try_spawn_vertical_pillar()
		else:
			_timer = 0.0

		# 2. Steady per-level rhythm: pick 1 existing pillar to sprout 1 orthogonal branch
		_branch_rhythm_timer += effective_delta
		if _branch_rhythm_timer >= pillar_spawn_interval:
			_branch_rhythm_timer = 0.0
			var active_pillars := get_tree().get_nodes_in_group("pillar")
			if not active_pillars.is_empty():
				var parent_p := active_pillars.pick_random() as GridPillar
				if is_instance_valid(parent_p):
					_spawn_orthogonal_branch(parent_p)
			else:
				_try_spawn_vertical_pillar()

	var room_cap := _get_room_capacity()
	var active_count := _occupied.size()
	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
	if is_instance_valid(hud) and hud.has_method("update_lattice_density"):
		var exos_done: int = int(spawner.get("_exos_destroyed")) if is_instance_valid(spawner) else 0
		var exos_goal: int = int(spawner.get("_exos_total")) if is_instance_valid(spawner) else int(lvl.get("exo_density", 20))
		hud.update_lattice_density(active_count, room_cap, exos_done, exos_goal)

	if active_count >= room_cap and not _lattice_collapsed and not _level_completing:
		_trigger_structural_collapse()


# DEBUG
func _try_spawn_vertical_pillar() -> void:
	if _room_shape == "sphere":
		_try_spawn_sphere_pillar()
		return

	var p_pos := _player.global_position if is_instance_valid(_player) else Vector3.ZERO
	var half := grid_size * 0.5
	var max_cell_idx := int(half / cell_size) - 1

	for attempt in range(25):
		var cx := randi_range(-max_cell_idx - 1, max_cell_idx)
		var cz := randi_range(-max_cell_idx - 1, max_cell_idx)
		var key := "V_%d_%d" % [cx, cz]
		if _occupied.has(key):
			continue

		var center := Vector3((cx + 0.5) * cell_size, 0.0, (cz + 0.5) * cell_size)
		if Vector2(center.x - p_pos.x, center.z - p_pos.z).length() < SAFE_RADIUS:
			continue

		_spawn_lattice_beam(key, center, Vector3.UP, wall_height)
		return


func _try_spawn_sphere_pillar() -> void:
	var p_pos := _player.global_position if is_instance_valid(_player) else Vector3.ZERO
	for attempt in range(25):
		var outward := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
		if outward.length_squared() < 0.01:
			continue
		var shell_pos := outward * SPHERE_RADIUS
		# Point inward toward center with a wild angular twist so beams criss-cross
		var chaos_dir := (-outward + Vector3(randf_range(-0.35, 0.35), randf_range(-0.35, 0.35), randf_range(-0.35, 0.35))).normalized()
		var key := "SPH_%d" % randi()
		if _occupied.has(key):
			continue
		# Ensure the beam doesn't spawn right through the player
		var to_player := p_pos - shell_pos
		var proj := clampf(to_player.dot(chaos_dir), 0.0, SPHERE_RADIUS * 1.8)
		var closest := shell_pos + chaos_dir * proj
		if closest.distance_to(p_pos) < SAFE_RADIUS:
			continue
		_spawn_lattice_beam(key, shell_pos, chaos_dir, SPHERE_RADIUS * 1.85)
		return


func _spawn_orthogonal_branch(parent_pillar: GridPillar) -> void:
	if _room_shape == "sphere":
		# Sprout a crazy perpendicular/diagonal sub-pillar mid-air off the parent beam
		var along := randf_range(0.25, 0.75) * parent_pillar.pillar_length
		var joint_pos := parent_pillar.target_pos + parent_pillar.axis * along
		var perp := parent_pillar.axis.cross(Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0))).normalized()
		if perp.length_squared() < 0.01:
			return
		var key := "SPHB_%d" % randi()
		_spawn_lattice_beam(key, joint_pos - perp * 95.0, perp, 190.0)
		return

	var half := grid_size * 0.5
	var max_xz := int(half / cell_size) - 1
	var max_y := int(wall_height / cell_size) - 1

	for attempt in range(12):
		if parent_pillar.axis.is_equal_approx(Vector3.UP):
			var cy := randi_range(1, maxi(1, max_y - 1))
			var beam_y := (float(cy) + 0.5) * cell_size
			if randf() < 0.5:
				var cz := floori(parent_pillar.target_pos.z / cell_size)
				var key := "HX_%d_%d" % [cy, cz]
				if not _occupied.has(key):
					_spawn_lattice_beam(key, Vector3(-half, beam_y, (cz + 0.5) * cell_size), Vector3.RIGHT, grid_size)
					return
			else:
				var cx := floori(parent_pillar.target_pos.x / cell_size)
				var key := "HZ_%d_%d" % [cy, cx]
				if not _occupied.has(key):
					_spawn_lattice_beam(key, Vector3((cx + 0.5) * cell_size, beam_y, -half), Vector3.BACK, grid_size)
					return
		else:
			if parent_pillar.axis.is_equal_approx(Vector3.RIGHT):
				var cx := randi_range(-max_xz - 1, max_xz)
				var cz := floori(parent_pillar.target_pos.z / cell_size)
				var key := "V_%d_%d" % [cx, cz]
				if not _occupied.has(key):
					_spawn_lattice_beam(key, Vector3((cx + 0.5) * cell_size, 0.0, (cz + 0.5) * cell_size), Vector3.UP, wall_height)
					return
			else:
				var cx := floori(parent_pillar.target_pos.x / cell_size)
				var cz := randi_range(-max_xz - 1, max_xz)
				var key := "V_%d_%d" % [cx, cz]
				if not _occupied.has(key):
					_spawn_lattice_beam(key, Vector3((cx + 0.5) * cell_size, 0.0, (cz + 0.5) * cell_size), Vector3.UP, wall_height)
					return


func _spawn_lattice_beam(key: String, start_pos: Vector3, beam_axis: Vector3, beam_len: float) -> void:
	if not is_instance_valid(_player):
		_player = get_parent().get_node_or_null("PlayerShip")

	_occupied[key] = true
	var pillar := GridPillar.new()
	add_child(pillar)

	var is_first := not _first_pillar_spawned
	_first_pillar_spawned = true

	pillar.setup_beam(
		key,
		start_pos,
		beam_axis,
		beam_len,
		cell_size,
		_player,
		_enemy_scene,
		enemy_deploy_interval,
		func(k: String) -> void: _occupied.erase(k),
		_room_shape == "wobbly_cube",
		is_first
	)


func _get_room_capacity() -> int:
	if _room_shape == "sphere":
		return int(GameData.get_level_data().get("max_pillars", 80))
	var horizontal_cells := maxi(int(grid_size / cell_size), 1)
	return horizontal_cells * horizontal_cells


func _make_wobble_material(col: Color) -> ShaderMaterial:
	var smat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;
uniform vec4 tint : source_color = vec4(0.68, 0.25, 1.0, 0.8);
uniform float wobble_amount : hint_range(0.0, 1.0) = 1.0;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = wp.x * 0.022 + wp.y * 0.028 + wp.z * 0.022;
	vec3 wobble = vec3(
		sin(TIME * 1.35 + phase) * 9.5,
		cos(TIME * 1.10 + phase * 1.2) * 7.5,
		sin(TIME * 1.25 + phase * 0.9 + 1.1) * 9.5
	);
	wp += wobble * wobble_amount;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
"""
	smat.shader = sh
	smat.set_shader_parameter("tint", col)
	_wobbly_wall_mats.append(smat)
	return smat


func _add_subdivided_line(imm: ImmediateMesh, a: Vector3, b: Vector3, segs: int) -> void:
	for s in range(segs):
		var u0 := float(s) / float(segs)
		var u1 := float(s + 1) / float(segs)
		imm.surface_add_vertex(a.lerp(b, u0))
		imm.surface_add_vertex(a.lerp(b, u1))


func _build_base_grid() -> void:
	if _room_shape == "wobbly_cube":
		material_override = _make_wobble_material(line_color)
	else:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = line_color
		material_override = mat

	var imm := ImmediateMesh.new()
	mesh = imm
	imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var half := grid_size * 0.5
	var steps := int(grid_size / cell_size)
	var segs := 16 if _room_shape == "wobbly_cube" else 1
	for i in range(-steps / 2, steps / 2 + 1):
		var p := i * cell_size
		_add_subdivided_line(imm, Vector3(p, 0.0, -half), Vector3(p, 0.0, half), segs)
		_add_subdivided_line(imm, Vector3(-half, 0.0, p), Vector3(half, 0.0, p), segs)

	imm.surface_end()


func _build_arena_colliders_and_walls() -> void:
	var old := get_node_or_null("ArenaBounds")
	if old:
		old.queue_free()

	var bounds := StaticBody3D.new()
	bounds.name = "ArenaBounds"
	add_child(bounds)
	_surface_colliders.clear()
	_surface_visual_panels.clear()

	var half := grid_size * 0.5
	var thickness := 16.0

	# Floor & ceiling solid colliders
	_surface_colliders["floor"] = _add_wall_collider(bounds, "floor", Vector3(0.0, -thickness * 0.5, 0.0), Vector3(grid_size + thickness * 2.0, thickness, grid_size + thickness * 2.0))
	_surface_colliders["ceiling"] = _add_wall_collider(bounds, "ceiling", Vector3(0.0, wall_height + thickness * 0.5, 0.0), Vector3(grid_size + thickness * 2.0, thickness, grid_size + thickness * 2.0))

	# 4 perimeter wall colliders
	_surface_colliders["north"] = _add_wall_collider(bounds, "north", Vector3(0.0, wall_height * 0.5, -half - thickness * 0.5), Vector3(grid_size + thickness * 2.0, wall_height, thickness))
	_surface_colliders["south"] = _add_wall_collider(bounds, "south", Vector3(0.0, wall_height * 0.5, half + thickness * 0.5), Vector3(grid_size + thickness * 2.0, wall_height, thickness))
	_surface_colliders["west"] = _add_wall_collider(bounds, "west", Vector3(-half - thickness * 0.5, wall_height * 0.5, 0.0), Vector3(thickness, wall_height, grid_size))
	_surface_colliders["east"] = _add_wall_collider(bounds, "east", Vector3(half + thickness * 0.5, wall_height * 0.5, 0.0), Vector3(thickness, wall_height, grid_size))

	# Semi-transparent wall panels (alpha = 0.35)
	var wall_panel_mat := StandardMaterial3D.new()
	wall_panel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wall_panel_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wall_panel_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wall_panel_mat.albedo_color = Color(wall_color.r, wall_color.g, wall_color.b, 0.35)

	_surface_visual_panels["north"] = _add_visual_quad(bounds, Vector3(0.0, wall_height * 0.5, -half), Vector3(0.0, 0.0, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)
	_surface_visual_panels["south"] = _add_visual_quad(bounds, Vector3(0.0, wall_height * 0.5, half), Vector3(0.0, PI, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)
	_surface_visual_panels["west"] = _add_visual_quad(bounds, Vector3(-half, wall_height * 0.5, 0.0), Vector3(0.0, PI * 0.5, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)
	_surface_visual_panels["east"] = _add_visual_quad(bounds, Vector3(half, wall_height * 0.5, 0.0), Vector3(0.0, -PI * 0.5, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)

	# 80% transparent ceiling panel (alpha = 0.20)
	var ceil_panel_mat := StandardMaterial3D.new()
	ceil_panel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ceil_panel_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ceil_panel_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ceil_panel_mat.albedo_color = Color(line_color.r, line_color.g, line_color.b, 0.20)

	_surface_visual_panels["ceiling"] = _add_visual_quad(bounds, Vector3(0.0, wall_height, 0.0), Vector3(PI * 0.5, 0.0, 0.0), Vector2(grid_size, grid_size), ceil_panel_mat)

	# Grid lines on walls & ceiling
	var wall_mesh := MeshInstance3D.new()
	var line_tint := Color(wall_color.r, wall_color.g, wall_color.b, 0.78)
	if _room_shape == "wobbly_cube":
		wall_mesh.material_override = _make_wobble_material(line_tint)
	else:
		var w_mat := StandardMaterial3D.new()
		w_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		w_mat.albedo_color = line_tint
		wall_mesh.material_override = w_mat

	var imm := ImmediateMesh.new()
	wall_mesh.mesh = imm
	imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var steps := int(grid_size / cell_size)
	var v_steps := int(wall_height / cell_size)
	var segs := 16 if _room_shape == "wobbly_cube" else 1

	for i in range(-steps / 2, steps / 2 + 1):
		var p := i * cell_size
		_add_subdivided_line(imm, Vector3(p, 0.0, -half), Vector3(p, wall_height, -half), segs)
		_add_subdivided_line(imm, Vector3(p, 0.0, half), Vector3(p, wall_height, half), segs)
		_add_subdivided_line(imm, Vector3(-half, 0.0, p), Vector3(-half, wall_height, p), segs)
		_add_subdivided_line(imm, Vector3(half, 0.0, p), Vector3(half, wall_height, p), segs)
		_add_subdivided_line(imm, Vector3(p, wall_height, -half), Vector3(p, wall_height, half), segs)
		_add_subdivided_line(imm, Vector3(-half, wall_height, p), Vector3(half, wall_height, p), segs)

	for j in range(1, v_steps + 1):
		var y := j * cell_size
		_add_subdivided_line(imm, Vector3(-half, y, -half), Vector3(half, y, -half), segs)
		_add_subdivided_line(imm, Vector3(half, y, -half), Vector3(half, y, half), segs)
		_add_subdivided_line(imm, Vector3(half, y, half), Vector3(-half, y, half), segs)
		_add_subdivided_line(imm, Vector3(-half, y, half), Vector3(-half, y, -half), segs)

	imm.surface_end()
	bounds.add_child(wall_mesh)


func _build_sphere_arena() -> void:
	var old := get_node_or_null("ArenaBounds")
	if old:
		old.queue_free()

	var bounds := Node3D.new()
	bounds.name = "ArenaBounds"
	add_child(bounds)

	# 1. Translucent inner shell
	var shell_mi := MeshInstance3D.new()
	shell_mi.name = "SphereShell"
	var sphere := SphereMesh.new()
	sphere.radius = SPHERE_RADIUS
	sphere.height = SPHERE_RADIUS * 2.0
	sphere.radial_segments = 32
	sphere.rings = 16
	var shell_mat := StandardMaterial3D.new()
	shell_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shell_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shell_mat.cull_mode = BaseMaterial3D.CULL_FRONT
	shell_mat.albedo_color = Color(wall_color.r, wall_color.g, wall_color.b, 0.22)
	sphere.material = shell_mat
	shell_mi.mesh = sphere
	bounds.add_child(shell_mi)

	# 2. 360-degree Latitude & Longitude wireframe rings (no floor, pure zero-G orientation)
	var wire_mi := MeshInstance3D.new()
	wire_mi.name = "SphereWire"
	var w_mat := StandardMaterial3D.new()
	w_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	w_mat.albedo_color = Color(line_color.r, line_color.g, line_color.b, 0.78)
	wire_mi.material_override = w_mat

	var imm := ImmediateMesh.new()
	wire_mi.mesh = imm
	imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var lat_steps := 12
	var lon_steps := 24
	for i in range(1, lat_steps):
		var theta := PI * float(i) / float(lat_steps)
		var y := cos(theta) * SPHERE_RADIUS
		var r := sin(theta) * SPHERE_RADIUS
		for j in range(lon_steps):
			var a0 := TAU * float(j) / float(lon_steps)
			var a1 := TAU * float(j + 1) / float(lon_steps)
			imm.surface_add_vertex(Vector3(cos(a0) * r, y, sin(a0) * r))
			imm.surface_add_vertex(Vector3(cos(a1) * r, y, sin(a1) * r))

	for j in range(lon_steps):
		var phi := TAU * float(j) / float(lon_steps)
		var dir := Vector3(cos(phi), 0.0, sin(phi))
		for i in range(lat_steps * 2):
			var t0 := PI * float(i) / float(lat_steps * 2)
			var t1 := PI * float(i + 1) / float(lat_steps * 2)
			imm.surface_add_vertex(dir * (sin(t0) * SPHERE_RADIUS) + Vector3(0.0, cos(t0) * SPHERE_RADIUS, 0.0))
			imm.surface_add_vertex(dir * (sin(t1) * SPHERE_RADIUS) + Vector3(0.0, cos(t1) * SPHERE_RADIUS, 0.0))

	imm.surface_end()
	bounds.add_child(wire_mi)


func _enforce_sphere_bounds() -> void:
	var max_r := SPHERE_RADIUS - 8.0
	if is_instance_valid(_player):
		var d := _player.global_position.length()
		var can_exit := allows_breach_passage(_player.global_position)
		if d > max_r and not can_exit:
			var n := _player.global_position / d
			_player.global_position = n * max_r
			if "velocity" in _player:
				var vel: Vector3 = _player.get("velocity")
				var outward_spd := vel.dot(n)
				if outward_spd > 0.0:
					_player.set("velocity", vel - n * (outward_spd * 1.35))

	for grp in [&"enemy_drone", &"asteroid"]:
		for node in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(node) and node is Node3D:
				var n3 := node as Node3D
				var d := n3.global_position.length()
				if d > max_r:
					n3.global_position = (n3.global_position / d) * max_r


func _add_visual_quad(parent: Node, pos: Vector3, rot_rad: Vector3, quad_size: Vector2, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = quad_size
	if _room_shape == "wobbly_cube" and mat is StandardMaterial3D:
		quad.subdivide_width = 16
		quad.subdivide_depth = 16
		quad.material = _make_wobble_material((mat as StandardMaterial3D).albedo_color)
	else:
		quad.material = mat
	mi.mesh = quad
	mi.position = pos
	mi.rotation = rot_rad
	parent.add_child(mi)
	return mi


func _add_wall_collider(parent: Node, collider_name: String, pos: Vector3, box_size: Vector3) -> CollisionShape3D:
	var col := CollisionShape3D.new()
	col.name = collider_name
	var box := BoxShape3D.new()
	box.size = box_size
	col.shape = box
	col.position = pos
	parent.add_child(col)
	return col

func _try_spawn_pillar() -> void:
	var p_pos := _player.global_position if is_instance_valid(_player) else Vector3.ZERO
	var half := grid_size * 0.5
	var max_cell_idx := int(half / cell_size) - 1

	for attempt in range(20):
		var cx := randi_range(-max_cell_idx - 1, max_cell_idx)
		var cz := randi_range(-max_cell_idx - 1, max_cell_idx)
		var key := Vector2i(cx, cz)
		if _occupied.has(key):
			continue

		var center := Vector3((cx + 0.5) * cell_size, global_position.y, (cz + 0.5) * cell_size)
		if Vector2(center.x - p_pos.x, center.z - p_pos.z).length() < SAFE_RADIUS:
			continue

		if not is_instance_valid(_player):
			_player = get_parent().get_node_or_null("PlayerShip")

		_occupied[key] = true
		var pillar := GridPillar.new()
		get_parent().add_child(pillar)
		pillar.setup(key, center, cell_size, _player, _enemy_scene, func(k: Vector2i) -> void: _occupied.erase(k))
		return


func damage_pillar_body(body_node: Node, hit_pos: Vector3) -> void:
	if body_node and body_node.has_method("take_laser_hit"):
		body_node.take_laser_hit(hit_pos)

func on_pillar_destroyed() -> void:
	_pillars_destroyed += 1


func allows_breach_passage(world_position: Vector3) -> bool:
	var scene := get_tree().current_scene
	if is_instance_valid(scene):
		var tunnel := scene.get_node_or_null("RoomTunnel")
		if is_instance_valid(tunnel) and tunnel.has_method("allows_passage") and bool(tunnel.call("allows_passage", world_position)):
			return true
	return (
		_breach_open
		and is_instance_valid(_room_breach)
		and bool(_room_breach.call("allows_passage", world_position))
	)


func on_exo_destroyed(destroyed_count: int, total_count: int) -> void:
	if destroyed_count < total_count or is_instance_valid(_room_breach) or _victory_started:
		return
	_pillar_spawning_enabled = false
	if GameData.current_level >= GameData.LEVELS.size():
		_start_victory_sequence()
	else:
		_activate_room_breach()


func _start_victory_sequence() -> void:
	_victory_started = true
	_level_completing = true
	var sequence := VICTORY_SEQUENCE_SCRIPT.new()
	sequence.name = "VictorySequence"
	get_tree().current_scene.add_child(sequence)
	sequence.call("start", self)


func fade_room_for_victory(duration: float) -> void:
	_level_completing = true
	_pillar_spawning_enabled = false
	var scene := get_tree().current_scene
	var pillars: Array[GridPillar] = []
	var fade_targets: Dictionary = {}

	fade_targets[get_instance_id()] = self
	for node in find_children("*", "", true, false):
		if node is GeometryInstance3D:
			fade_targets[node.get_instance_id()] = node
		if node is CollisionShape3D:
			(node as CollisionShape3D).set_deferred("disabled", true)
		if node is CollisionObject3D:
			(node as CollisionObject3D).set_deferred("collision_layer", 0)
			(node as CollisionObject3D).set_deferred("collision_mask", 0)

	for node in scene.find_children("*", "", true, false):
		if not node is GridPillar:
			continue
		var pillar := node as GridPillar
		pillars.append(pillar)
		pillar.set("_dying", true)
		pillar.set_process(false)
		pillar.set_physics_process(false)
		pillar.set_deferred("collision_layer", 0)
		pillar.set_deferred("collision_mask", 0)
		for child in pillar.find_children("*", "", true, false):
			if child is GeometryInstance3D:
				fade_targets[child.get_instance_id()] = child
			elif child is CollisionShape3D:
				(child as CollisionShape3D).set_deferred("disabled", true)

	var tween := create_tween().set_parallel(true)
	for target in fade_targets.values():
		if is_instance_valid(target):
			tween.tween_property(target, "transparency", 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	for light in scene.find_children("*", "Light3D", true, false):
		if is_ancestor_of(light) or light.get_parent() is GridPillar:
			tween.tween_property(light, "light_energy", 0.0, duration)

	get_tree().create_timer(duration).timeout.connect(func() -> void:
		visible = false
		var bounds := get_node_or_null("ArenaBounds")
		if is_instance_valid(bounds):
			bounds.visible = false
		for pillar in pillars:
			if is_instance_valid(pillar):
				pillar.queue_free()
	)


func destroy_room_for_victory(
	wobble_duration: float,
	flicker_duration: float,
	oscillation_duration: float,
	recovery_duration: float,
	explosion_duration: float,
	shatter_sound_count: int
) -> void:
	_level_completing = true
	_pillar_spawning_enabled = false
	_disable_room_collisions_for_victory()

	if not _wobbly_wall_mats.is_empty():
		var stop_tween := create_tween().set_parallel(true)
		for material in _wobbly_wall_mats:
			if is_instance_valid(material):
				stop_tween.tween_method(_set_victory_wobble_amount.bind(material), 1.0, 0.0, wobble_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		await stop_tween.finished
	else:
		await get_tree().create_timer(wobble_duration).timeout

	var flicker_steps := 8
	var flicker_interval := flicker_duration / float(flicker_steps)
	for step in range(flicker_steps):
		_set_room_visual_transparency(0.0 if step % 2 == 0 else 0.82)
		await get_tree().create_timer(flicker_interval).timeout
	_set_room_visual_transparency(1.0)
	_hide_room_geometry_for_victory()

	await _burst_room_cells(oscillation_duration, recovery_duration, explosion_duration, shatter_sound_count)
	var bounds := get_node_or_null("ArenaBounds")
	if is_instance_valid(bounds):
		bounds.visible = false


func _set_victory_wobble_amount(value: float, material: ShaderMaterial) -> void:
	if is_instance_valid(material):
		material.set_shader_parameter("wobble_amount", value)


func _disable_room_collisions_for_victory() -> void:
	for node in find_children("*", "", true, false):
		if node is CollisionShape3D:
			(node as CollisionShape3D).set_deferred("disabled", true)
		elif node is CollisionObject3D:
			(node as CollisionObject3D).set_deferred("collision_layer", 0)
			(node as CollisionObject3D).set_deferred("collision_mask", 0)


func _set_room_visual_transparency(amount: float) -> void:
	transparency = amount
	var bounds := get_node_or_null("ArenaBounds")
	if not is_instance_valid(bounds):
		return
	for node in bounds.find_children("*", "", true, false):
		if node is GeometryInstance3D:
			(node as GeometryInstance3D).transparency = amount


func _hide_room_geometry_for_victory() -> void:
	mesh = null
	var bounds := get_node_or_null("ArenaBounds")
	if not is_instance_valid(bounds):
		return
	for node in bounds.find_children("*", "", true, false):
		if node is GeometryInstance3D:
			(node as GeometryInstance3D).visible = false


func _burst_room_cells(
	oscillation_duration: float,
	recovery_duration: float,
	explosion_duration: float,
	shatter_sound_count: int
) -> void:
	var positions: Array[Vector3] = []
	var normals: Array[Vector3] = []
	var axes_x: Array[Vector3] = []
	var axes_y: Array[Vector3] = []
	var half := grid_size * 0.5
	var horizontal_steps := int(grid_size / cell_size)
	var vertical_steps := int(wall_height / cell_size)

	for ix in range(horizontal_steps):
		for iz in range(horizontal_steps):
			var x := -half + (float(ix) + 0.5) * cell_size
			var z := -half + (float(iz) + 0.5) * cell_size
			_append_victory_cell(positions, normals, axes_x, axes_y, Vector3(x, 0.0, z), Vector3.DOWN, Vector3.RIGHT, Vector3.BACK)
			_append_victory_cell(positions, normals, axes_x, axes_y, Vector3(x, wall_height, z), Vector3.UP, Vector3.RIGHT, Vector3.FORWARD)

	for ix in range(horizontal_steps):
		for iy in range(vertical_steps):
			var x := -half + (float(ix) + 0.5) * cell_size
			var y := (float(iy) + 0.5) * cell_size
			_append_victory_cell(positions, normals, axes_x, axes_y, Vector3(x, y, -half), Vector3.BACK, Vector3.RIGHT, Vector3.UP)
			_append_victory_cell(positions, normals, axes_x, axes_y, Vector3(x, y, half), Vector3.FORWARD, Vector3.LEFT, Vector3.UP)

	for iz in range(horizontal_steps):
		for iy in range(vertical_steps):
			var z := -half + (float(iz) + 0.5) * cell_size
			var y := (float(iy) + 0.5) * cell_size
			_append_victory_cell(positions, normals, axes_x, axes_y, Vector3(-half, y, z), Vector3.LEFT, Vector3.FORWARD, Vector3.UP)
			_append_victory_cell(positions, normals, axes_x, axes_y, Vector3(half, y, z), Vector3.RIGHT, Vector3.BACK, Vector3.UP)

	var cell_mesh := _make_victory_cell_outline_mesh()
	var cell_material := StandardMaterial3D.new()
	cell_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cell_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cell_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	cell_material.albedo_color = Color(0.68, 0.90, 1.0, 0.42)
	cell_material.emission_enabled = true
	cell_material.emission = Color(0.12, 0.72, 1.0)
	cell_material.emission_energy_multiplier = 6.5
	cell_mesh.surface_set_material(0, cell_material)

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = cell_mesh
	multimesh.instance_count = positions.size()
	var burst := MultiMeshInstance3D.new()
	burst.name = "VictoryRoomCells"
	burst.multimesh = multimesh
	get_tree().current_scene.add_child(burst)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20661224
	var shrink_scales: Array[float] = []
	var oscillation_delays: Array[float] = []
	var pulse_cycles: Array[float] = []
	var pulse_phases: Array[float] = []
	var recovery_delays: Array[float] = []
	var launch_delays: Array[float] = []
	var velocities: Array[Vector3] = []
	var spin_axes: Array[Vector3] = []
	var spin_rates: Array[float] = []
	for index in range(positions.size()):
		shrink_scales.append(rng.randf_range(0.88, 0.92))
		oscillation_delays.append(rng.randf_range(0.0, oscillation_duration * 0.28))
		pulse_cycles.append(2.5 + 6.5 * float(index) / float(maxi(positions.size() - 1, 1)))
		pulse_phases.append(rng.randf_range(0.0, TAU))
		recovery_delays.append(rng.randf_range(0.0, recovery_duration * 0.38))
		launch_delays.append(rng.randf_range(0.0, 0.32))
		velocities.append(
			normals[index] * rng.randf_range(52.0, 88.0)
			+ axes_x[index] * rng.randf_range(-32.0, 32.0)
			+ axes_y[index] * rng.randf_range(-32.0, 32.0)
		)
		var spin_axis := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
		spin_axes.append(spin_axis if spin_axis.length_squared() > 0.01 else Vector3.UP)
		var spin_direction := -1.0 if rng.randi() % 2 == 0 else 1.0
		spin_rates.append(spin_direction * rng.randf_range(0.65, 4.5))

	var set_cell_transform := func(index: int, position_value: Vector3, size_scale: float, spin_angle: float) -> void:
		var face_basis := Basis(axes_x[index], axes_y[index], normals[index])
		var spun_basis := Basis(spin_axes[index], spin_angle) * face_basis
		var face_size := cell_size * 0.9 * size_scale
		var basis := Basis(
			spun_basis.x * face_size,
			spun_basis.y * face_size,
			spun_basis.z * 0.32
		)
		multimesh.set_instance_transform(index, Transform3D(basis, position_value))

	var update_oscillation := func(progress: float) -> void:
		var elapsed := progress * oscillation_duration
		for index in range(positions.size()):
			var available := maxf(oscillation_duration - oscillation_delays[index], 0.001)
			var local_progress := clampf((elapsed - oscillation_delays[index]) / available, 0.0, 1.0)
			var chaotic_pulse := absf(sin(local_progress * PI * pulse_cycles[index] + pulse_phases[index]))
			var settle := smoothstep(0.86, 1.0, local_progress)
			var pulse := lerpf(chaotic_pulse, 1.0, settle)
			var size_scale := lerpf(1.0, shrink_scales[index], pulse)
			set_cell_transform.call(index, positions[index], size_scale, 0.0)

	update_oscillation.call(0.0)
	var oscillation_tween := create_tween()
	oscillation_tween.tween_method(update_oscillation, 0.0, 1.0, oscillation_duration)
	await oscillation_tween.finished

	var update_recovery := func(progress: float) -> void:
		var elapsed := progress * recovery_duration
		for index in range(positions.size()):
			var available := maxf(recovery_duration - recovery_delays[index], 0.001)
			var local_progress := clampf((elapsed - recovery_delays[index]) / available, 0.0, 1.0)
			var eased := sin(local_progress * PI * 0.5)
			var size_scale := lerpf(shrink_scales[index], 1.0, eased)
			set_cell_transform.call(index, positions[index], size_scale, 0.0)

	var recovery_tween := create_tween()
	recovery_tween.tween_method(update_recovery, 0.0, 1.0, recovery_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await recovery_tween.finished

	victory_room_cells_launched.emit()
	_schedule_victory_cell_shatter_sounds(positions, shatter_sound_count, 0.42)

	var update_explosion := func(progress: float) -> void:
		var movement_progress := 1.0 - pow(1.0 - progress, 2.0)
		var elapsed := movement_progress * explosion_duration
		var fade_progress := smoothstep(0.625, 1.0, progress)
		cell_material.albedo_color = Color(0.68, 0.90, 1.0, 0.42 * (1.0 - fade_progress))
		cell_material.emission_energy_multiplier = 6.5 * (1.0 - fade_progress)
		for index in range(positions.size()):
			var flight_time := maxf(elapsed - launch_delays[index], 0.0)
			var flight_progress := clampf(flight_time / maxf(explosion_duration - launch_delays[index], 0.001), 0.0, 1.0)
			var position_value := positions[index] + velocities[index] * flight_time
			var size_scale := lerpf(1.0, 0.72, flight_progress)
			set_cell_transform.call(index, position_value, size_scale, spin_rates[index] * flight_time)

	var explosion_tween := create_tween()
	explosion_tween.tween_method(update_explosion, 0.0, 1.0, explosion_duration)
	await explosion_tween.finished
	burst.queue_free()


func _schedule_victory_cell_shatter_sounds(positions: Array[Vector3], max_count: int, delay_span: float) -> void:
	var stream := SFX._sounds.get("pillar_shatter", null) as AudioStream
	if stream == null or positions.is_empty():
		return
	var count := mini(maxi(max_count, 0), positions.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 20661225
	for sound_index in range(count):
		var cell_index := clampi(int((float(sound_index) + rng.randf()) * float(positions.size()) / float(count)), 0, positions.size() - 1)
		var delay := rng.randf_range(0.0, delay_span)
		get_tree().create_timer(delay).timeout.connect(_play_victory_cell_shatter.bind(stream, to_global(positions[cell_index]), rng.randf_range(0.88, 1.12)))


func _play_victory_cell_shatter(stream: AudioStream, world_position: Vector3, pitch: float) -> void:
	var player := AudioStreamPlayer3D.new()
	player.bus = &"SFX"
	player.stream = stream
	player.volume_db = 2.5
	player.pitch_scale = pitch
	player.unit_size = 90.0
	player.max_distance = 650.0
	get_tree().current_scene.add_child(player)
	player.global_position = world_position
	player.finished.connect(player.queue_free)
	player.play()


func _make_victory_cell_outline_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var bar_width := 0.02
	var side_length := 1.0 - bar_width * 2.0
	_append_victory_outline_bar(vertices, indices, Vector3(0.0, 0.5 - bar_width * 0.5, 0.0), Vector3(1.0, bar_width, 1.0))
	_append_victory_outline_bar(vertices, indices, Vector3(0.0, -0.5 + bar_width * 0.5, 0.0), Vector3(1.0, bar_width, 1.0))
	_append_victory_outline_bar(vertices, indices, Vector3(-0.5 + bar_width * 0.5, 0.0, 0.0), Vector3(bar_width, side_length, 1.0))
	_append_victory_outline_bar(vertices, indices, Vector3(0.5 - bar_width * 0.5, 0.0, 0.0), Vector3(bar_width, side_length, 1.0))

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var outline_mesh := ArrayMesh.new()
	outline_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return outline_mesh


func _append_victory_outline_bar(
	vertices: PackedVector3Array,
	indices: PackedInt32Array,
	center: Vector3,
	size: Vector3
) -> void:
	var start := vertices.size()
	var half := size * 0.5
	vertices.append_array(PackedVector3Array([
		center + Vector3(-half.x, -half.y, -half.z),
		center + Vector3(half.x, -half.y, -half.z),
		center + Vector3(half.x, half.y, -half.z),
		center + Vector3(-half.x, half.y, -half.z),
		center + Vector3(-half.x, -half.y, half.z),
		center + Vector3(half.x, -half.y, half.z),
		center + Vector3(half.x, half.y, half.z),
		center + Vector3(-half.x, half.y, half.z),
	]))
	var box_indices := [
		0, 2, 1, 0, 3, 2,
		4, 5, 6, 4, 6, 7,
		0, 1, 5, 0, 5, 4,
		3, 7, 6, 3, 6, 2,
		0, 4, 7, 0, 7, 3,
		1, 2, 6, 1, 6, 5,
	]
	for index in box_indices:
		indices.append(start + index)


func _append_victory_cell(
	positions: Array[Vector3],
	normals: Array[Vector3],
	axes_x: Array[Vector3],
	axes_y: Array[Vector3],
	position_value: Vector3,
	normal_value: Vector3,
	axis_x_value: Vector3,
	axis_y_value: Vector3
) -> void:
	positions.append(position_value)
	normals.append(normal_value)
	axes_x.append(axis_x_value)
	axes_y.append(axis_y_value)


func _activate_room_breach() -> void:
	var cell_count := maxi(GameData.ROOM_BREACH_CELL_COUNT, 1)
	var max_span := maxi(GameData.ROOM_BREACH_MAX_SPAN, 1)
	var max_wall_span := maxi(int(wall_height / cell_size), 1)
	max_span = mini(max_span, max_wall_span)
	var placement := _choose_breach_placement(max_span)
	if placement.is_empty():
		return

	_breach_surface = str(placement.get("surface", ""))
	var portal_color: Color = GameData.get_level_data().get("pillar_color", line_color)
	if GameData.current_level < GameData.LEVELS.size():
		var next_level: Dictionary = GameData.LEVELS.get(GameData.current_level)
		portal_color = next_level.get("pillar_color", portal_color)

	_room_breach = ROOM_BREACH_SCRIPT.new() as Area3D
	add_child(_room_breach)
	_room_breach.call(
		"setup",
		placement.get("center", Vector3.ZERO),
		placement.get("normal", Vector3.FORWARD),
		placement.get("up", Vector3.UP),
		cell_count,
		max_span,
		cell_size,
		int(GameData.get_level_data().get("breach_hp", 8)),
		portal_color
	)
	_room_breach.connect("breach_opened", Callable(self, "_on_room_breach_opened"))
	_room_breach.connect("breach_entered", Callable(self, "_on_room_breach_entered"))

	SFX.play("room_compromised", 1.5, 0.0)
	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if is_instance_valid(hud) and hud.has_method("show_banner"):
		hud.show_banner("ROOM COMPROMISED — BREACH NODE EXPOSED", Color(0.20, 1.0, 0.48), true)


func _choose_breach_placement(max_span: int) -> Dictionary:
	if _room_shape == "sphere":
		var normal := Vector3(randfn(0.0, 1.0), randfn(0.0, 1.0), randfn(0.0, 1.0)).normalized()
		if normal.length_squared() < 0.01:
			normal = Vector3.FORWARD
		var up_hint := Vector3.UP if absf(normal.dot(Vector3.UP)) < 0.92 else Vector3.FORWARD
		return {
			"surface": "sphere",
			"center": normal * (SPHERE_RADIUS - 0.25),
			"normal": normal,
			"up": up_hint,
		}

	var surfaces: Array[String] = ["north", "south", "west", "east"]
	if GameData.current_level >= 2:
		surfaces.append("floor")
		surfaces.append("ceiling")
	var surface: String = surfaces.pick_random()
	var margin := floori(float(max_span) * 0.5)
	var horizontal_steps := int(grid_size / cell_size)
	var horizontal_half := floori(float(horizontal_steps) * 0.5)
	var u_idx := randi_range(-horizontal_half + margin, horizontal_half - margin - 1)
	var u := (float(u_idx) + 0.5) * cell_size
	var half := grid_size * 0.5

	if surface in ["north", "south", "west", "east"]:
		var vertical_steps := int(wall_height / cell_size)
		var row := randi_range(margin, vertical_steps - margin - 1)
		var y := (float(row) + 0.5) * cell_size
		match surface:
			"north": return {"surface": surface, "center": Vector3(u, y, -half + 0.25), "normal": Vector3.FORWARD, "up": Vector3.UP}
			"south": return {"surface": surface, "center": Vector3(u, y, half - 0.25), "normal": Vector3.BACK, "up": Vector3.UP}
			"west": return {"surface": surface, "center": Vector3(-half + 0.25, y, u), "normal": Vector3.LEFT, "up": Vector3.UP}
			"east": return {"surface": surface, "center": Vector3(half - 0.25, y, u), "normal": Vector3.RIGHT, "up": Vector3.UP}

	var v_idx := randi_range(-horizontal_half + margin, horizontal_half - margin - 1)
	var v := (float(v_idx) + 0.5) * cell_size
	if surface == "floor":
		return {"surface": surface, "center": Vector3(u, 0.25, v), "normal": Vector3.DOWN, "up": Vector3.FORWARD}
	return {"surface": surface, "center": Vector3(u, wall_height - 0.25, v), "normal": Vector3.UP, "up": Vector3.FORWARD}


func _on_room_breach_opened() -> void:
	_breach_open = true
	if _room_shape != "sphere":
		_open_cube_breach_collision()
	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if GameData.current_level < GameData.LEVELS.size() and is_instance_valid(_room_breach):
		var scene := get_tree().current_scene
		_room_tunnel = ROOM_TUNNEL_SCRIPT.new() as Node3D
		_room_tunnel.name = "RoomTunnel"
		scene.add_child(_room_tunnel)
		var tunnel_length: Vector3 = GameData.get_level_data().get("tunnel_length", Vector3(10, 10, 10))
		var tunnel_curved_turns := int(GameData.get_level_data().get("tunnel_curved_turns", 0))
		var next_level_data: Dictionary = GameData.LEVELS.get(GameData.current_level)
		var tunnel_vertex_color: Color = next_level_data.get("pillar_color", line_color)
		_room_tunnel.call(
			"setup",
			_room_breach.global_transform,
			_room_breach.call("get_cell_offsets"),
			cell_size,
			tunnel_length,
			tunnel_vertex_color,
			tunnel_curved_turns,
			_player,
			SPHERE_RADIUS if _room_shape == "sphere" else 0.0
		)
		var cells: Array[Vector2i] = _room_breach.call("get_cell_offsets")
		if _room_shape == "sphere":
			_set_sphere_aperture(_room_breach.global_transform, cells, cell_size, true)
		else:
			_set_cube_aperture(_breach_surface, _room_breach.global_transform, cells, cell_size)
		if is_instance_valid(hud):
			if hud.has_method("prepare_next_level_from_tunnel"):
				_room_tunnel.connect("prepare_next_room", Callable(hud, "prepare_next_level_from_tunnel"))
			if hud.has_method("finish_tunnel_transition"):
				_room_tunnel.connect("tunnel_exited", Callable(hud, "finish_tunnel_transition"))
	if is_instance_valid(hud) and hud.has_method("show_banner"):
		hud.show_banner("BREACH OPEN — ENTER EXIT", Color(0.28, 1.0, 0.58), true)


func _open_cube_breach_collision() -> void:
	if not is_instance_valid(_room_breach):
		return
	var old_collider_value = _surface_colliders.get(_breach_surface)
	if is_instance_valid(old_collider_value):
		var old_collider := old_collider_value as CollisionShape3D
		old_collider.queue_free()
	_surface_colliders.erase(_breach_surface)

	var bounds := get_node_or_null("ArenaBounds") as StaticBody3D
	if not is_instance_valid(bounds):
		return
	# The incoming tunnel may have previously cut this same wall.
	var frame_prefix := "breach_frame_%s_" % _breach_surface
	for child in bounds.get_children():
		if child is CollisionShape3D and String(child.name).begins_with(frame_prefix):
			child.queue_free()
	var thickness := 16.0
	var min_u := -(grid_size + thickness * 2.0) * 0.5
	var max_u := -min_u
	var min_v := 0.0
	var max_v := wall_height
	if _breach_surface in ["west", "east"]:
		min_u = -grid_size * 0.5
		max_u = grid_size * 0.5
	elif _breach_surface in ["floor", "ceiling"]:
		min_v = min_u
		max_v = max_u

	var breach_cell_size := float(_room_breach.call("get_cell_size"))
	var aperture_min_u := INF
	var aperture_max_u := -INF
	var aperture_min_v := INF
	var aperture_max_v := -INF
	var cell_offsets: Array = _room_breach.call("get_cell_offsets")
	for offset_value in cell_offsets:
		var offset: Vector2i = offset_value
		var cell_world := _room_breach.to_global(Vector3(float(offset.x) * breach_cell_size, float(offset.y) * breach_cell_size, 0.0))
		var cell_u := cell_world.x
		var cell_v := cell_world.y
		if _breach_surface in ["west", "east"]:
			cell_u = cell_world.z
		elif _breach_surface in ["floor", "ceiling"]:
			cell_v = cell_world.z
		aperture_min_u = minf(aperture_min_u, cell_u - breach_cell_size * 0.5)
		aperture_max_u = maxf(aperture_max_u, cell_u + breach_cell_size * 0.5)
		aperture_min_v = minf(aperture_min_v, cell_v - breach_cell_size * 0.5)
		aperture_max_v = maxf(aperture_max_v, cell_v + breach_cell_size * 0.5)

	if aperture_min_u == INF or aperture_min_v == INF:
		return
	_add_breach_frame_colliders(
		bounds,
		_breach_surface,
		(aperture_min_u + aperture_max_u) * 0.5,
		(aperture_min_v + aperture_max_v) * 0.5,
		aperture_max_u - aperture_min_u,
		aperture_max_v - aperture_min_v,
		min_u,
		max_u,
		min_v,
		max_v,
		thickness
	)

	var blocker_centers: Array = _room_breach.call("get_blocker_world_centers")
	var blocker_size := float(_room_breach.call("get_cell_size"))
	for blocker_value in blocker_centers:
		var blocker_world: Vector3 = blocker_value
		var blocker_u := blocker_world.x
		var blocker_v := blocker_world.y
		if _breach_surface in ["west", "east"]:
			blocker_u = blocker_world.z
		elif _breach_surface in ["floor", "ceiling"]:
			blocker_v = blocker_world.z
		_add_breach_frame_piece(
			bounds, _breach_surface, blocker_u, blocker_v,
			blocker_size, blocker_size, thickness
		)


func _add_breach_frame_colliders(
	bounds: StaticBody3D,
	surface: String,
	u: float,
	v: float,
	size_u: float,
	size_v: float,
	min_u: float,
	max_u: float,
	min_v: float,
	max_v: float,
	thickness: float
) -> void:
	var half_u := size_u * 0.5
	var half_v := size_v * 0.5
	var u0 := clampf(u - half_u, min_u, max_u)
	var u1 := clampf(u + half_u, min_u, max_u)
	var v0 := clampf(v - half_v, min_v, max_v)
	var v1 := clampf(v + half_v, min_v, max_v)

	if u0 > min_u:
		_add_breach_frame_piece(bounds, surface, (min_u + u0) * 0.5, (min_v + max_v) * 0.5, u0 - min_u, max_v - min_v, thickness)
	if u1 < max_u:
		_add_breach_frame_piece(bounds, surface, (u1 + max_u) * 0.5, (min_v + max_v) * 0.5, max_u - u1, max_v - min_v, thickness)
	if v0 > min_v:
		_add_breach_frame_piece(bounds, surface, (u0 + u1) * 0.5, (min_v + v0) * 0.5, u1 - u0, v0 - min_v, thickness)
	if v1 < max_v:
		_add_breach_frame_piece(bounds, surface, (u0 + u1) * 0.5, (v1 + max_v) * 0.5, u1 - u0, max_v - v1, thickness)


func _add_breach_frame_piece(bounds: StaticBody3D, surface: String, u: float, v: float, size_u: float, size_v: float, thickness: float) -> void:
	if size_u <= 0.01 or size_v <= 0.01:
		return
	var half := grid_size * 0.5
	var pos := Vector3.ZERO
	var size := Vector3.ONE
	match surface:
		"north":
			pos = Vector3(u, v, -half - thickness * 0.5)
			size = Vector3(size_u, size_v, thickness)
		"south":
			pos = Vector3(u, v, half + thickness * 0.5)
			size = Vector3(size_u, size_v, thickness)
		"west":
			pos = Vector3(-half - thickness * 0.5, v, u)
			size = Vector3(thickness, size_v, size_u)
		"east":
			pos = Vector3(half + thickness * 0.5, v, u)
			size = Vector3(thickness, size_v, size_u)
		"floor":
			pos = Vector3(u, -thickness * 0.5, v)
			size = Vector3(size_u, thickness, size_v)
		"ceiling":
			pos = Vector3(u, wall_height + thickness * 0.5, v)
			size = Vector3(size_u, thickness, size_v)
		_:
			return
	_add_wall_collider(bounds, "breach_frame_%s_%d" % [surface, bounds.get_child_count()], pos, size)


func open_tunnel_entry(cell_offsets: Array[Vector2i], tunnel_cell_size: float) -> void:
	if cell_offsets.is_empty():
		return
	var tunnel := get_parent().get_node_or_null("RoomTunnel") as RoomTunnel
	if not is_instance_valid(tunnel):
		return
	var aperture := tunnel.get_exit_transform()
	if _room_shape == "sphere":
		_set_sphere_aperture(aperture, cell_offsets, tunnel_cell_size, false)
		return
	_set_cube_aperture("north", aperture, cell_offsets, tunnel_cell_size)
	var old_collider_value = _surface_colliders.get("north")
	if is_instance_valid(old_collider_value):
		var old_collider := old_collider_value as CollisionShape3D
		old_collider.queue_free()
	_surface_colliders.erase("north")
	var bounds := get_node_or_null("ArenaBounds") as StaticBody3D
	if not is_instance_valid(bounds):
		return

	var min_cell := cell_offsets[0]
	var max_cell := cell_offsets[0]
	for cell in cell_offsets:
		min_cell.x = mini(min_cell.x, cell.x)
		min_cell.y = mini(min_cell.y, cell.y)
		max_cell.x = maxi(max_cell.x, cell.x)
		max_cell.y = maxi(max_cell.y, cell.y)

	var opening_center_u := float(min_cell.x + max_cell.x) * 0.5 * tunnel_cell_size
	var opening_center_v := 80.0 + float(min_cell.y + max_cell.y) * 0.5 * tunnel_cell_size
	var opening_size_u := float(max_cell.x - min_cell.x + 1) * tunnel_cell_size
	var opening_size_v := float(max_cell.y - min_cell.y + 1) * tunnel_cell_size
	var thickness := 16.0
	var min_u := -(grid_size + thickness * 2.0) * 0.5
	var max_u := -min_u
	_add_breach_frame_colliders(
		bounds,
		"north",
		opening_center_u,
		opening_center_v,
		opening_size_u,
		opening_size_v,
		min_u,
		max_u,
		0.0,
		wall_height,
		thickness
	)

	for y in range(min_cell.y, max_cell.y + 1):
		for x in range(min_cell.x, max_cell.x + 1):
			var offset := Vector2i(x, y)
			if offset in cell_offsets:
				continue
			_add_breach_frame_piece(
				bounds,
				"north",
				float(x) * tunnel_cell_size,
				80.0 + float(y) * tunnel_cell_size,
				tunnel_cell_size,
				tunnel_cell_size,
				thickness
			)


func _set_cube_aperture(surface: String, aperture: Transform3D, cells: Array[Vector2i], size: float) -> void:
	var panel := _surface_visual_panels.get(surface) as MeshInstance3D
	if not is_instance_valid(panel):
		return
	var tint := Color(wall_color.r, wall_color.g, wall_color.b, 0.35)
	if surface == "ceiling":
		tint = Color(line_color.r, line_color.g, line_color.b, 0.20)
	panel.material_override = _make_aperture_material(aperture, cells, size, tint, 0.0, false, _room_shape == "wobbly_cube")


func _set_sphere_aperture(aperture: Transform3D, cells: Array[Vector2i], size: float, outgoing: bool) -> void:
	var hemisphere := 1.0 if outgoing else -1.0
	var shell := get_node("ArenaBounds/SphereShell") as MeshInstance3D
	var wire := get_node("ArenaBounds/SphereWire") as MeshInstance3D
	var shell_tint := Color(wall_color.r, wall_color.g, wall_color.b, 0.22)
	var wire_tint := Color(line_color.r, line_color.g, line_color.b, 0.78)
	shell.material_override = _make_aperture_material(aperture, cells, size, shell_tint, hemisphere, true, false)
	wire.material_override = _make_aperture_material(aperture, cells, size, wire_tint, hemisphere, false, false)


func _make_aperture_material(aperture: Transform3D, cells: Array[Vector2i], size: float, tint: Color, hemisphere: float, cull_front: bool, wobble: bool) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = "shader_type spatial;\nrender_mode unshaded, blend_mix, %s;\n" % ("cull_front" if cull_front else "cull_disabled")
	shader.code += """
uniform vec4 tint : source_color;
uniform mat4 world_to_aperture;
uniform vec2 cells[%d];
uniform float cell_size;
uniform float hemisphere;
uniform vec3 aperture_axis;
uniform bool wobble;
varying vec3 aperture_position;
varying float side;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	aperture_position = (world_to_aperture * vec4(wp, 1.0)).xyz;
	side = dot(wp, aperture_axis);
	if (wobble) {
		float phase = wp.x * 0.022 + wp.y * 0.028 + wp.z * 0.022;
		wp += vec3(sin(TIME * 1.35 + phase) * 9.5,
			cos(TIME * 1.10 + phase * 1.2) * 7.5,
			sin(TIME * 1.25 + phase + 1.1) * 9.5);
		VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
	}
}
void fragment() {
	if (hemisphere == 0.0 || side * hemisphere > 0.0) {
		for (int i = 0; i < %d; i++) {
			vec2 offset = abs(aperture_position.xy / cell_size - cells[i]);
			if (max(offset.x, offset.y) < 0.5001) {
				discard;
			}
		}
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
""" % [cells.size(), cells.size()]
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("tint", tint)
	mat.set_shader_parameter("world_to_aperture", aperture.affine_inverse())
	var shader_cells := PackedVector2Array()
	for cell in cells:
		shader_cells.append(Vector2(cell))
	mat.set_shader_parameter("cells", shader_cells)
	mat.set_shader_parameter("cell_size", size)
	mat.set_shader_parameter("hemisphere", hemisphere)
	mat.set_shader_parameter("aperture_axis", aperture.basis.z)
	mat.set_shader_parameter("wobble", wobble)
	return mat


func _on_room_breach_entered() -> void:
	if GameData.current_level < GameData.LEVELS.size() or _level_completing:
		return
	_level_completing = true
	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if is_instance_valid(hud) and hud.has_method("show_level_clear"):
		hud.show_level_clear(GameData.current_level, "")


func replace_with_next_level() -> Array[Node]:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return []

	var old_spawner := scene.get_node_or_null("CourseSpawner")
	name = "GridFloorOutgoing"
	if is_instance_valid(old_spawner):
		old_spawner.name = "CourseSpawnerOutgoing"

	for bonus in get_tree().get_nodes_in_group("bonus"):
		if is_instance_valid(bonus):
			bonus.queue_free()
	for warning in get_tree().get_nodes_in_group("pillar_spawn_warning"):
		if is_instance_valid(warning):
			warning.queue_free()

	GameData.current_level += 1

	var new_grid := get_script().new() as MeshInstance3D
	new_grid.name = "GridFloor"
	scene.add_child(new_grid)

	var new_spawner := Node3D.new()
	new_spawner.name = "CourseSpawner"
	new_spawner.set_script(WORLD_SPAWNER_SCRIPT)
	scene.add_child(new_spawner)

	# SFX.play("ship_intro", -14.0, 0.02)
	if is_instance_valid(old_spawner):
		old_spawner.queue_free()
	queue_free()
	return [new_grid, new_spawner]


func _trigger_structural_collapse() -> void:
	_lattice_collapsed = true
	SFX.stop_all_sfx()

	# Tint arena grid lines & walls warning red
	var collapse_col := Color(1.0, 0.12, 0.12)
	for child in get_children():
		if child is MeshInstance3D and child.material_override is StandardMaterial3D:
			(child.material_override as StandardMaterial3D).albedo_color = collapse_col

	var ship := get_tree().current_scene.get_node_or_null("PlayerShip")
	if is_instance_valid(ship) and ship.has_method("trigger_collapse_death"):
		await ship.trigger_collapse_death()

	if not is_instance_valid(self):
		return

	var collapse_hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if is_instance_valid(collapse_hud) and collapse_hud.has_method("show_structural_collapse"):
		collapse_hud.show_structural_collapse()
