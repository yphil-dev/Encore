@tool
extends MeshInstance3D

@export var grid_size: float = 320.0
@export var cell_size: float = 20.0
@export var wall_height: float = 160.0

@export var line_color: Color = Color(0.15, 0.78, 1.0, 1.0)
@export var wall_color: Color = Color(1.0, 0.2, 0.55, 1.0)

@export_group("Level 1 Lattice Loop")
@export_range(0.5, 15.0, 0.25) var enemy_spit_interval: float = 3.5
@export_range(2.0, 30.0, 0.5) var pillar_branch_interval: float = 13.0
@export_range(1, 40, 1) var max_total_pillars: int = 18
@export var initial_seed_interval: float = 9.0

const SPAWN_INTERVAL: float = 5.5
const SPAWN_CHANCE: float = 0.45
const MAX_PILLARS: int = 4
const SAFE_RADIUS: float = 44.0

const ROOM_HALF := 140.0       # 280m x 280m playable floor
const ROOM_HEIGHT := 150.0     # 150m tall ceiling
const TILE_SIZE := 26.0
const PILLAR_WIDTH := 15.0
const PILLAR_HEIGHT := 76.0    # Tall skyscrapers (~35x ship height!) to weave between
const PILLAR_COUNT := 6

var _lattice_collapsed: bool = false

var _enemy_scene: PackedScene
var _player: Node3D
var _timer: float = 2.5
var _occupied: Dictionary = {}

var _perf_timer: float = 0.0

var _pillars_destroyed: int = 0
var _level_cleared: bool = false

var _branch_rhythm_timer: float = 0.0

var _level_completing: bool = false

func _ready() -> void:
	position = Vector3.ZERO
	grid_size = 320.0
	cell_size = 20.0
	wall_height = 160.0

	if not Engine.is_editor_hint():
		var lvl: Dictionary = GameData.get_level_data()
		var theme: Color = lvl.get("pillar_color", line_color)
		# Floor grid lines match the sector's signature color
		line_color = theme
		# Perimeter walls get a richer complementary/shifted hue for clear depth contrast
		wall_color = Color.from_hsv(fmod(theme.h + 0.12, 1.0), clampf(theme.s * 1.05, 0.0, 1.0), theme.v)

	SFX.play_level_music(GameData.current_level)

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

	if _lattice_collapsed or _level_completing:
		return

	var time_scale := 15.0 if (GameData.DEBUG_MODE and Input.is_key_pressed(KEY_F)) else 1.0
	var effective_delta := delta * time_scale
	var level_rhythm: float = maxf(lvl.get("branch_interval", 7.5), 1.0)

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
	if _branch_rhythm_timer >= level_rhythm:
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


func _unhandled_input(event: InputEvent) -> void:
	if not GameData.DEBUG_MODE:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_G:
			for i in range(10):
				var active_pillars := get_tree().get_nodes_in_group("pillar")
				if active_pillars.is_empty():
					_try_spawn_vertical_pillar()
				else:
					var parent_p := active_pillars.pick_random() as GridPillar
					if is_instance_valid(parent_p):
						_spawn_orthogonal_branch(parent_p)


# DEBUG
func _try_spawn_vertical_pillar() -> void:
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

func _spawn_orthogonal_branch(parent_pillar: GridPillar) -> void:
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
	pillar.setup_beam(
		key,
		start_pos,
		beam_axis,
		beam_len,
		cell_size,
		_player,
		_enemy_scene,
		enemy_spit_interval,
		pillar_branch_interval,
		func(k: String) -> void: _occupied.erase(k),
		_spawn_orthogonal_branch
	)


func _get_room_capacity() -> int:
	var lvl := GameData.get_level_data()
	var goal := int(lvl.get("goal", 6))
	# Scales from ~60 beams (Sector 1) to ~120 beams (Sector 6) so overload is a real threat
	return clampi(24 + (goal * 6), 45, 130)


func _build_base_grid() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = line_color
	material_override = mat

	var imm := ImmediateMesh.new()
	mesh = imm
	imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var half := grid_size * 0.5
	var steps := int(grid_size / cell_size)
	for i in range(-steps / 2, steps / 2 + 1):
		var p := i * cell_size
		imm.surface_add_vertex(Vector3(p, 0.0, -half))
		imm.surface_add_vertex(Vector3(p, 0.0, half))
		imm.surface_add_vertex(Vector3(-half, 0.0, p))
		imm.surface_add_vertex(Vector3(half, 0.0, p))

	imm.surface_end()


func _build_arena_colliders_and_walls() -> void:
	var old := get_node_or_null("ArenaBounds")
	if old:
		old.queue_free()

	var bounds := StaticBody3D.new()
	bounds.name = "ArenaBounds"
	add_child(bounds)

	var half := grid_size * 0.5
	var thickness := 16.0

	# Floor & ceiling solid colliders
	_add_wall_collider(bounds, Vector3(0.0, -thickness * 0.5, 0.0), Vector3(grid_size + thickness * 2.0, thickness, grid_size + thickness * 2.0))
	_add_wall_collider(bounds, Vector3(0.0, wall_height + thickness * 0.5, 0.0), Vector3(grid_size + thickness * 2.0, thickness, grid_size + thickness * 2.0))

	# 4 perimeter wall colliders
	_add_wall_collider(bounds, Vector3(0.0, wall_height * 0.5, -half - thickness * 0.5), Vector3(grid_size + thickness * 2.0, wall_height, thickness))
	_add_wall_collider(bounds, Vector3(0.0, wall_height * 0.5, half + thickness * 0.5), Vector3(grid_size + thickness * 2.0, wall_height, thickness))
	_add_wall_collider(bounds, Vector3(-half - thickness * 0.5, wall_height * 0.5, 0.0), Vector3(thickness, wall_height, grid_size))
	_add_wall_collider(bounds, Vector3(half + thickness * 0.5, wall_height * 0.5, 0.0), Vector3(thickness, wall_height, grid_size))

	# Semi-transparent wall panels (alpha = 0.35)
	var wall_panel_mat := StandardMaterial3D.new()
	wall_panel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wall_panel_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wall_panel_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	wall_panel_mat.albedo_color = Color(wall_color.r, wall_color.g, wall_color.b, 0.35)

	_add_visual_quad(bounds, Vector3(0.0, wall_height * 0.5, -half), Vector3(0.0, 0.0, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)
	_add_visual_quad(bounds, Vector3(0.0, wall_height * 0.5, half), Vector3(0.0, PI, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)
	_add_visual_quad(bounds, Vector3(-half, wall_height * 0.5, 0.0), Vector3(0.0, PI * 0.5, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)
	_add_visual_quad(bounds, Vector3(half, wall_height * 0.5, 0.0), Vector3(0.0, -PI * 0.5, 0.0), Vector2(grid_size, wall_height), wall_panel_mat)

	# 80% transparent ceiling panel (alpha = 0.20)
	var ceil_panel_mat := StandardMaterial3D.new()
	ceil_panel_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ceil_panel_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ceil_panel_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ceil_panel_mat.albedo_color = Color(line_color.r, line_color.g, line_color.b, 0.20)

	_add_visual_quad(bounds, Vector3(0.0, wall_height, 0.0), Vector3(PI * 0.5, 0.0, 0.0), Vector2(grid_size, grid_size), ceil_panel_mat)

	# Grid lines on walls & ceiling
	var wall_mesh := MeshInstance3D.new()
	var w_mat := StandardMaterial3D.new()
	w_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	w_mat.albedo_color = Color(wall_color.r, wall_color.g, wall_color.b, 0.75)
	wall_mesh.material_override = w_mat

	var imm := ImmediateMesh.new()
	wall_mesh.mesh = imm
	imm.surface_begin(Mesh.PRIMITIVE_LINES)

	var steps := int(grid_size / cell_size)
	var v_steps := int(wall_height / cell_size)

	for i in range(-steps / 2, steps / 2 + 1):
		var p := i * cell_size
		imm.surface_add_vertex(Vector3(p, 0.0, -half))
		imm.surface_add_vertex(Vector3(p, wall_height, -half))
		imm.surface_add_vertex(Vector3(p, 0.0, half))
		imm.surface_add_vertex(Vector3(p, wall_height, half))
		imm.surface_add_vertex(Vector3(-half, 0.0, p))
		imm.surface_add_vertex(Vector3(-half, wall_height, p))
		imm.surface_add_vertex(Vector3(half, 0.0, p))
		imm.surface_add_vertex(Vector3(half, wall_height, p))
		imm.surface_add_vertex(Vector3(p, wall_height, -half))
		imm.surface_add_vertex(Vector3(p, wall_height, half))
		imm.surface_add_vertex(Vector3(-half, wall_height, p))
		imm.surface_add_vertex(Vector3(half, wall_height, p))

	for j in range(1, v_steps + 1):
		var y := j * cell_size
		imm.surface_add_vertex(Vector3(-half, y, -half))
		imm.surface_add_vertex(Vector3(half, y, -half))
		imm.surface_add_vertex(Vector3(half, y, -half))
		imm.surface_add_vertex(Vector3(half, y, half))
		imm.surface_add_vertex(Vector3(half, y, half))
		imm.surface_add_vertex(Vector3(-half, y, half))
		imm.surface_add_vertex(Vector3(-half, y, half))
		imm.surface_add_vertex(Vector3(-half, y, -half))

	imm.surface_end()
	bounds.add_child(wall_mesh)

func _add_visual_quad(parent: Node, pos: Vector3, rot_rad: Vector3, quad_size: Vector2, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = quad_size
	quad.material = mat
	mi.mesh = quad
	mi.position = pos
	mi.rotation = rot_rad
	parent.add_child(mi)

func _add_wall_collider(parent: Node, pos: Vector3, box_size: Vector3) -> void:
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = box_size
	col.shape = box
	col.position = pos
	parent.add_child(col)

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

func on_exo_destroyed(destroyed_count: int, total_count: int) -> void:
	if destroyed_count >= total_count and not _level_completing:
		_level_completing = true
		var next_idx := GameData.current_level % GameData.LEVELS.size()
		var next_name: String = GameData.LEVELS.get(next_idx).get("name", "NEXT SECTOR")

		# Brief cinematic slow-motion beat so the final Exo burst finishes smoothly
		Engine.time_scale = 0.45
		await get_tree().create_timer(1.5, true, false, true).timeout
		Engine.time_scale = 1.0

		if not is_instance_valid(self):
			return

		SFX.stop_all_sfx()
		SFX.play("ring", 2.0, 0.0)
		var hud := get_tree().current_scene.get_node_or_null("GameHUD")
		if is_instance_valid(hud) and hud.has_method("show_level_clear"):
			hud.show_level_clear(GameData.current_level, next_name)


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
