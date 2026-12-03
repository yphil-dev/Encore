extends Node

var _started: bool = false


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

	var player := scene.get_node_or_null("PlayerShip")
	var spawner := scene.get_node_or_null("CourseSpawner")
	var hud := scene.get_node_or_null("GameHUD")

	# 1. Immediately halt all bonus/wave spawning & clear active bonus bubbles during the 2.6s wobble settling
	if is_instance_valid(spawner):
		spawner.process_mode = Node.PROCESS_MODE_DISABLED
	for b in get_tree().get_nodes_in_group("bonus").duplicate():
		if is_instance_valid(b):
			b.queue_free()

	if is_instance_valid(player) and player.has_method("enter_victory_free_flight"):
		player.call("enter_victory_free_flight")

	if is_instance_valid(grid_floor) and grid_floor.has_method("stop_victory_wobble"):
		await grid_floor.call("stop_victory_wobble", GameData.VICTORY_WOBBLE_STOP_DURATION)
	else:
		await get_tree().create_timer(GameData.VICTORY_WOBBLE_STOP_DURATION).timeout

	if not is_instance_valid(scene):
		return

	# 2. Exact end of wobble: take ship control, wipe enemies & projectiles, run full-room breach activation

	_destroy_all_enemies_and_projectiles(spawner)

	# Start slower full-room breach activation (6.8s grow + 0.7s recess = 7.5s) in parallel
	var activation_done := false
	if is_instance_valid(grid_floor) and grid_floor.has_method("run_full_room_breach_activation"):
		grid_floor.call("run_full_room_breach_activation", 6.8, 0.7)

	# Ship flies into showcase pose (2.4s approach + 1.8s idle = 4.2s)
	if is_instance_valid(player) and player.has_method("start_victory_showcase_flight"):
		player.call("start_victory_showcase_flight", 2.4, 1.8)

	await get_tree().create_timer(4.2).timeout
	if not is_instance_valid(scene):
		return

	# 3. Ship begins escaping top-right (+Z toward camera) while room is still saturating
	if is_instance_valid(player) and player.has_method("start_victory_escape_boost"):
		player.call("start_victory_escape_boost", 2.6)

	# Wait for the remaining breach saturation/recess (~3.3s) to complete
	await get_tree().create_timer(3.3).timeout
	if not is_instance_valid(scene):
		return

	# 4. Fade to black, then show existing VICTORY / YOU DID IT / MENU panel
	if is_instance_valid(hud) and hud.has_method("fade_to_black_for_victory"):
		await hud.call("fade_to_black_for_victory", 0.8)
	else:
		await get_tree().create_timer(0.8).timeout

	if is_instance_valid(hud) and hud.has_method("begin_victory_cinematic"):
		hud.call("begin_victory_cinematic")
	if is_instance_valid(hud) and hud.has_method("show_final_victory_menu"):
		hud.call("show_final_victory_menu")


func _destroy_all_enemies_and_projectiles(spawner: Node) -> void:
	var enemies := get_tree().get_nodes_in_group("enemy_drone").duplicate()
	if enemies.is_empty():
		enemies = get_tree().get_nodes_in_group("enemies").duplicate()

	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		if enemy.has_method("_die"):
			enemy.call("_die", true)
		elif is_instance_valid(spawner) and spawner.has_method("destroy_enemy_for_victory"):
			spawner.call("destroy_enemy_for_victory", enemy)
		else:
			enemy.queue_free()

	for group_name in [&"enemy_projectile", &"enemy_projectile_trail"]:
		for proj in get_tree().get_nodes_in_group(group_name).duplicate():
			if is_instance_valid(proj):
				proj.queue_free()
