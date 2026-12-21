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
			GameData.VICTORY_SHIP_IDLE_DURATION,
			_scatter_remaining_octos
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


func _scatter_remaining_octos() -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene) or not scene.is_ancestor_of(self):
		return
	var remaining: Array[OctopusSwimmer] = []
	var flock_center := Vector3.ZERO
	for node in get_tree().get_nodes_in_group(OctopusSwimmer.FLOCK_GROUP):
		if node is OctopusSwimmer and node.can_take_enemy_fire():
			remaining.append(node)
			flock_center += node.global_position
	if remaining.is_empty():
		return
	flock_center /= remaining.size()

	var groups: Array[Array] = []
	var centers: Array[Vector3] = []
	while not remaining.is_empty():
		# Four survivors must split 2+2; otherwise sizes 2 and 3 never leave a singleton.
		var count := remaining.size()
		if count > 3:
			count = 2 if count == 4 else randi_range(2, 3)
		var members: Array[OctopusSwimmer] = [remaining.pop_back()]
		var center := members[0].global_position
		while members.size() < count:
			var nearest := 0
			var nearest_dist := INF
			for i in range(remaining.size()):
				var dist := remaining[i].global_position.distance_squared_to(center)
				if dist < nearest_dist:
					nearest = i
					nearest_dist = dist
			members.append(remaining.pop_at(nearest))
			center = center.lerp(members.back().global_position, 1.0 / members.size())
		groups.append(members)
		centers.append(center)

	var ship := scene.get_node_or_null("PlayerShip/player_ship") as Node3D
	var courses: Array[Vector3] = []
	var phase := randf() * TAU
	for i in range(groups.size()):
		var angle := phase + TAU * float(i) / float(groups.size())
		var rise := 0.42 if i % 2 == 0 else -0.34
		courses.append(Vector3(cos(angle), rise, sin(angle)).normalized())

	for i in range(groups.size()):
		var outward := (centers[i] - flock_center).normalized()
		var best := 0
		for j in range(1, courses.size()):
			if courses[j].dot(outward) > courses[best].dot(outward):
				best = j
		var course: Vector3 = courses.pop_at(best)
		if groups.size() == 1 and is_instance_valid(ship) and not centers[i].is_equal_approx(ship.global_position):
			course = (centers[i] - ship.global_position).normalized()
		for member: OctopusSwimmer in groups[i]:
			member.begin_victory_scatter(course, centers[i], ship)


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
