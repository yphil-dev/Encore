extends Node

var _started: bool = false
var _frozen_enemies: Array[Node3D] = []
var _enemy_explosion_started: bool = false
var _enemy_explosion_finished: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func start(grid_floor: Node) -> void:
	if _started:
		return
	_started = true
	call_deferred("_run_sequence", grid_floor)


func _run_sequence(grid_floor: Node) -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		queue_free()
		return

	var room_center := Vector3.ZERO
	if is_instance_valid(grid_floor) and grid_floor is Node3D:
		var room_height := float(grid_floor.get("wall_height"))
		room_center = (grid_floor as Node3D).to_global(Vector3(0.0, room_height * 0.5, 0.0))
	SFX.play_isolated_stop_at(room_center)
	var player := scene.get_node_or_null("PlayerShip")
	if is_instance_valid(player) and player.has_method("enter_victory_free_flight"):
		player.call("enter_victory_free_flight")

	_destroy_all_pillars(scene)
	_frozen_enemies = _freeze_and_capture_enemies()
	_fade_hostile_projectiles(GameData.VICTORY_PROJECTILE_FADE_DURATION)

	var spawner := scene.get_node_or_null("CourseSpawner")
	if is_instance_valid(spawner):
		spawner.process_mode = Node.PROCESS_MODE_DISABLED

	if is_instance_valid(grid_floor) and grid_floor.has_method("destroy_room_for_victory"):
		if grid_floor.has_signal("victory_room_cells_launched"):
			grid_floor.connect("victory_room_cells_launched", _start_enemy_explosion_sequence.bind(spawner), CONNECT_ONE_SHOT)
		await grid_floor.call(
			"destroy_room_for_victory",
			GameData.VICTORY_WOBBLE_STOP_DURATION,
			GameData.VICTORY_GRID_FLICKER_DURATION,
			GameData.VICTORY_CELL_OSCILLATION_DURATION,
			GameData.VICTORY_CELL_RECOVERY_DURATION,
			GameData.VICTORY_CELL_EXPLOSION_DURATION,
			GameData.VICTORY_CELL_SHATTER_SOUND_COUNT
		)
	else:
		await get_tree().create_timer(
			GameData.VICTORY_WOBBLE_STOP_DURATION
			+ GameData.VICTORY_GRID_FLICKER_DURATION
			+ GameData.VICTORY_CELL_OSCILLATION_DURATION
			+ GameData.VICTORY_CELL_RECOVERY_DURATION
		).timeout
		_start_enemy_explosion_sequence(spawner)
		await get_tree().create_timer(GameData.VICTORY_CELL_EXPLOSION_DURATION).timeout

	if not _enemy_explosion_started:
		_start_enemy_explosion_sequence(spawner)
	while not _enemy_explosion_finished:
		await get_tree().process_frame

	var hud := scene.get_node_or_null("GameHUD")
	if is_instance_valid(hud) and hud.has_method("begin_victory_cinematic"):
		hud.call("begin_victory_cinematic")
	if is_instance_valid(player) and player.has_method("enter_victory_cinematic"):
		player.call("enter_victory_cinematic")
	if is_instance_valid(player) and player.has_method("victory_move_to_menu_pose"):
		player.call("victory_move_to_menu_pose", GameData.VICTORY_SHIP_MOVE_DURATION)

	await get_tree().create_timer(GameData.VICTORY_SHIP_MOVE_DURATION).timeout
	if is_instance_valid(hud) and hud.has_method("show_final_victory_menu"):
		hud.call("show_final_victory_menu")


func _destroy_all_pillars(scene: Node) -> void:
	for node in scene.find_children("*", "", true, false):
		if node is GridPillar:
			var pillar := node as GridPillar
			if pillar.has_method("destroy_for_victory"):
				pillar.call("destroy_for_victory")
	for warning in get_tree().get_nodes_in_group("pillar_spawn_warning"):
		if is_instance_valid(warning):
			warning.queue_free()


func _freeze_and_capture_enemies() -> Array[Node3D]:
	var enemies: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(node) or not node is Node3D:
			continue
		var enemy := node as Node3D
		enemy.remove_from_group("target")
		enemy.set_process(false)
		enemy.set_physics_process(false)
		if enemy is CollisionObject3D:
			(enemy as CollisionObject3D).set_deferred("collision_layer", 0)
			(enemy as CollisionObject3D).set_deferred("collision_mask", 0)
		for child in enemy.find_children("*", "", true, false):
			if child is CollisionShape3D:
				(child as CollisionShape3D).set_deferred("disabled", true)
		enemies.append(enemy)
	return enemies


func _fade_hostile_projectiles(duration: float) -> void:
	var projectiles: Dictionary = {}
	for group_name in [&"enemy_projectile", &"enemy_projectile_trail"]:
		for node in get_tree().get_nodes_in_group(group_name):
			if is_instance_valid(node):
				projectiles[node.get_instance_id()] = node

	var tween: Tween = null
	for node in projectiles.values():
		if not is_instance_valid(node):
			continue
		node.set_process(false)
		node.set_physics_process(false)
		if node is CollisionObject3D:
			(node as CollisionObject3D).set_deferred("collision_layer", 0)
			(node as CollisionObject3D).set_deferred("collision_mask", 0)
		if node is GeometryInstance3D:
			if tween == null:
				tween = create_tween().set_parallel(true)
			tween.tween_property(node, "transparency", 1.0, duration)
		for visual in node.find_children("*", "", true, false):
			if visual is GeometryInstance3D:
				if tween == null:
					tween = create_tween().set_parallel(true)
				tween.tween_property(visual, "transparency", 1.0, duration)

	get_tree().create_timer(duration).timeout.connect(func() -> void:
		for projectile in projectiles.values():
			if is_instance_valid(projectile):
				projectile.queue_free()
	)


func _start_enemy_explosion_sequence(spawner: Node) -> void:
	if _enemy_explosion_started:
		return
	_enemy_explosion_started = true
	_run_enemy_explosion_sequence(spawner)


func _run_enemy_explosion_sequence(spawner: Node) -> void:
	await _explode_frozen_enemies(spawner)
	_enemy_explosion_finished = true


func _explode_frozen_enemies(spawner: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20661226
	for enemy in _frozen_enemies:
		if not is_instance_valid(enemy):
			continue
		var delay := maxf(
			GameData.VICTORY_ENEMY_EXPLOSION_INTERVAL
			+ rng.randf_range(-GameData.VICTORY_ENEMY_EXPLOSION_JITTER, GameData.VICTORY_ENEMY_EXPLOSION_JITTER),
			0.04
		)
		await get_tree().create_timer(delay).timeout
		if not is_instance_valid(enemy):
			continue
		if is_instance_valid(spawner) and spawner.has_method("destroy_enemy_for_victory"):
			spawner.call("destroy_enemy_for_victory", enemy)
		else:
			enemy.queue_free()
	_frozen_enemies.clear()
