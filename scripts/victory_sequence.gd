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

	# AUDIO CUE: final Exo is gone; room decompression and wobble settling begin.
	SFX.play("room_depression", 1.0, 0.0)
	SFX.play("uh_oh", 1.0, 0.0)

	if is_instance_valid(spawner):
		spawner.process_mode = Node.PROCESS_MODE_DISABLED
	for bonus in get_tree().get_nodes_in_group("bonus").duplicate():
		if is_instance_valid(bonus):
			bonus.queue_free()

	if is_instance_valid(player) and player.has_method("enter_victory_free_flight"):
		SFX.play("get_out", 1.0, 0.0)
		player.call("enter_victory_free_flight")

	if is_instance_valid(grid_floor) and grid_floor.has_method("stop_victory_wobble"):
		await grid_floor.call("stop_victory_wobble", GameData.VICTORY_WOBBLE_STOP_DURATION)
	else:
		await get_tree().create_timer(GameData.VICTORY_WOBBLE_STOP_DURATION).timeout

	if not is_instance_valid(scene):
		return

	# AUDIO CUE: wobble ends; enemies vanish and full-room breach activation begins.
	_destroy_all_enemies_and_projectiles()
	var activation_state = null
	if is_instance_valid(grid_floor) and grid_floor.has_method("run_full_room_breach_activation"):
		activation_state = grid_floor.call(
			"run_full_room_breach_activation",
			GameData.VICTORY_ACTIVATION_GROW_DURATION,
			GameData.VICTORY_ACTIVATION_RECESS_DURATION
		)

	if is_instance_valid(player) and player.has_method("start_victory_showcase_flight"):
		await player.call(
			"start_victory_showcase_flight",
			GameData.VICTORY_SHIP_APPROACH_DURATION,
			GameData.VICTORY_SHIP_IDLE_DURATION
		)
	else:
		await get_tree().create_timer(
			GameData.VICTORY_SHIP_APPROACH_DURATION + GameData.VICTORY_SHIP_IDLE_DURATION
		).timeout

	if not is_instance_valid(scene):
		return

	# AUDIO CUE: ship escape boost begins while room activation is still running.
	if is_instance_valid(player) and player.has_method("start_victory_escape_boost"):
		player.call("start_victory_escape_boost", GameData.VICTORY_SHIP_ESCAPE_DURATION)
		if player.has_signal("victory_ship_left_screen"):
			await player.victory_ship_left_screen
		else:
			await get_tree().create_timer(GameData.VICTORY_SHIP_ESCAPE_DURATION).timeout
	else:
		await get_tree().create_timer(GameData.VICTORY_SHIP_ESCAPE_DURATION).timeout

	# The activation coroutine remains referenced in this scope while the ship escapes.

	# AUDIO CUE: ship has left frame; begin the slow white-out.
	if is_instance_valid(hud) and hud.has_method("roll_credits"):
		await hud.call("roll_credits", GameData.VICTORY_WHITE_FADE_DURATION)
	else:
		await get_tree().create_timer(GameData.VICTORY_WHITE_FADE_DURATION).timeout

	# AUDIO CUE: white-out is complete; reveal the final victory menu.
	if is_instance_valid(hud) and hud.has_method("begin_victory_cinematic"):
		hud.call("begin_victory_cinematic")
	if is_instance_valid(hud) and hud.has_method("show_final_victory_menu"):
		hud.call("show_final_victory_menu")


func _destroy_all_enemies_and_projectiles() -> void:
	var enemies: Dictionary = {}
	for group_name in [&"enemy_drone", &"enemies"]:
		for enemy in get_tree().get_nodes_in_group(group_name):
			if is_instance_valid(enemy):
				enemies[enemy.get_instance_id()] = enemy
	for enemy in enemies.values():
		if is_instance_valid(enemy):
			if enemy.has_method("_cancel_hit_flash"):
				enemy.call("_cancel_hit_flash")
			enemy.queue_free()

	for group_name in [&"enemy_projectile", &"enemy_projectile_trail"]:
		for projectile in get_tree().get_nodes_in_group(group_name).duplicate():
			if is_instance_valid(projectile):
				projectile.queue_free()
