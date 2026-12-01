extends Node

const PLANET_TEXTURE: Texture2D = preload("res://sprites/planet_map.jpg")
const ENEMY_SCRIPT_PATH := "res://scripts/enemy.gd"
const ENEMY_BOLT_SCRIPT_PATH := "res://scripts/enemy_bolt.gd"

var _started: bool = false
var _planet_sphere: MeshInstance3D = null
var _hostile_purge_remaining: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if _hostile_purge_remaining > 0.0:
		_hostile_purge_remaining = maxf(_hostile_purge_remaining - delta, 0.0)
		_purge_all_hostiles()
	if is_instance_valid(_planet_sphere):
		_planet_sphere.rotate_y(delta * 0.003)


func start(grid: Node) -> void:
	if _started:
		return
	_started = true
	_run_sequence.call_deferred(grid)


func _run_sequence(grid: Node) -> void:
	var scene := get_tree().current_scene
	var player := scene.get_node_or_null("PlayerShip")
	var hud := scene.get_node_or_null("GameHUD")
	var starfield := scene.get_node_or_null("Starfield")
	var spawner := scene.get_node_or_null("CourseSpawner")

	if is_instance_valid(hud) and hud.has_method("begin_victory_cinematic"):
		hud.call("begin_victory_cinematic")
	if is_instance_valid(player) and player.has_method("enter_victory_cinematic"):
		player.call("enter_victory_cinematic")

	_clear_group("player_missile")
	_clear_group("bonus")
	_free_group_immediately("enemy_projectile")
	_freeze_pillars()
	var frozen_enemies := _freeze_and_capture_enemies()
	if is_instance_valid(spawner):
		spawner.process_mode = Node.PROCESS_MODE_DISABLED

	await _explode_frozen_enemies(frozen_enemies, spawner)
	await get_tree().process_frame
	_hostile_purge_remaining = 6.5
	_purge_all_hostiles()

	if is_instance_valid(player) and player.has_method("victory_turn_to_profile"):
		player.call("victory_turn_to_profile", GameData.VICTORY_SHIP_TURN_DURATION)
	SFX.play_victory_music_crossfade(GameData.VICTORY_MUSIC_CROSSFADE_DURATION)
	SFX.play_final_explosion(GameData.VICTORY_EXPLOSION_STAGE_DURATION)
	if is_instance_valid(grid) and grid.has_method("fade_room_for_victory"):
		grid.call("fade_room_for_victory", GameData.VICTORY_ROOM_FADE_DURATION)
	if is_instance_valid(starfield) and starfield.has_method("victory_descend_and_fade"):
		starfield.call("victory_descend_and_fade", GameData.VICTORY_STARFIELD_DESCENT_DURATION)

	await get_tree().create_timer(GameData.VICTORY_STARFIELD_DESCENT_DURATION).timeout
	if is_instance_valid(hud) and hud.has_method("show_victory_title_and_ticker"):
		hud.call("show_victory_title_and_ticker", GameData.VICTORY_TITLE_FADE_DURATION)
	await _reveal_daylight_planet(scene, player, GameData.VICTORY_PLANET_REVEAL_DURATION)


func _freeze_and_capture_enemies() -> Array[Dictionary]:
	var captured: Array[Dictionary] = []
	var enemies := get_tree().get_nodes_in_group("enemies")
	enemies.shuffle()
	for enemy in enemies:
		if not is_instance_valid(enemy) or enemy.is_queued_for_deletion():
			continue
		captured.append({
			"enemy": enemy,
			"position": (enemy as Node3D).global_position,
			"is_drone": enemy.is_in_group("enemy_drone"),
		})
		enemy.set_process(false)
		enemy.set_physics_process(false)
		if enemy is CollisionObject3D:
			(enemy as CollisionObject3D).collision_layer = 0
			(enemy as CollisionObject3D).collision_mask = 0
		enemy.remove_from_group("target")
	return captured


func _purge_all_hostiles() -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return
	var hostiles: Dictionary = {}
	for group_name in [&"enemies", &"enemy_projectile"]:
		for node in get_tree().get_nodes_in_group(group_name):
			if is_instance_valid(node):
				hostiles[node.get_instance_id()] = node
	for node in scene.find_children("*", "", true, false):
		if not is_instance_valid(node):
			continue
		var node_script := node.get_script() as Script
		if node_script != null and node_script.resource_path in [ENEMY_SCRIPT_PATH, ENEMY_BOLT_SCRIPT_PATH]:
			hostiles[node.get_instance_id()] = node
	for hostile in hostiles.values():
		if not is_instance_valid(hostile):
			continue
		hostile.set_process(false)
		hostile.set_physics_process(false)
		if hostile is CollisionObject3D:
			(hostile as CollisionObject3D).collision_layer = 0
			(hostile as CollisionObject3D).collision_mask = 0
		hostile.free()


func _explode_frozen_enemies(captured: Array[Dictionary], spawner: Node) -> void:
	for i in range(captured.size()):
		var explosion_data: Dictionary = captured[i]
		var enemy := explosion_data.get("enemy") as Area3D
		if is_instance_valid(enemy):
			_stop_audio_recursive(enemy)
		if is_instance_valid(enemy) and is_instance_valid(spawner) and spawner.has_method("destroy_enemy_for_victory"):
			spawner.call("destroy_enemy_for_victory", enemy)
		elif is_instance_valid(enemy):
			enemy.free()
			SFX.play("explosion", 4.0, 0.06)
			if is_instance_valid(spawner) and spawner.has_method("spawn_victory_enemy_explosion"):
				spawner.call(
					"spawn_victory_enemy_explosion",
					explosion_data.get("position", Vector3.ZERO),
					bool(explosion_data.get("is_drone", true))
				)
		if i < captured.size() - 1:
			await get_tree().create_timer(GameData.VICTORY_ENEMY_EXPLOSION_INTERVAL).timeout


func _freeze_pillars() -> void:
	var scene := get_tree().current_scene
	for node in scene.find_children("*", "", true, false):
		if not is_instance_valid(node):
			continue
		if not node is GridPillar:
			continue
		var pillar := node as GridPillar
		pillar.set("_dying", true)
		pillar.set_process(false)
		pillar.set_physics_process(false)
		pillar.collision_layer = 0
		pillar.collision_mask = 0
		var warning_value: Variant = pillar.get("_warn")
		if is_instance_valid(warning_value):
			var warning := warning_value as Node
			warning.free()
		pillar.set("_warn", null)
		_stop_audio_recursive(pillar)


func _stop_audio_recursive(root: Node) -> void:
	for child in root.find_children("*", "", true, false):
		if child is AudioStreamPlayer or child is AudioStreamPlayer3D:
			child.stop()


func _free_group_immediately(group_name: StringName) -> void:
	for node in get_tree().get_nodes_in_group(group_name):
		if is_instance_valid(node):
			node.free()


func _clear_group(group_name: StringName) -> void:
	for node in get_tree().get_nodes_in_group(group_name):
		if is_instance_valid(node):
			node.queue_free()


func _reveal_daylight_planet(scene: Node, player: Node, duration: float) -> void:
	var world_environment := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if is_instance_valid(world_environment) and world_environment.environment != null:
		var environment := world_environment.environment.duplicate() as Environment
		world_environment.environment = environment
		environment.background_mode = Environment.BG_COLOR
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		var environment_tween := create_tween().set_parallel(true)
		environment_tween.tween_property(environment, "background_color", Color(0.58, 0.77, 0.96, 1.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(environment, "ambient_light_color", Color(0.84, 0.91, 1.0, 1.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(environment, "ambient_light_energy", 1.15, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var daylight := scene.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if is_instance_valid(daylight):
		var light_tween := create_tween().set_parallel(true)
		light_tween.tween_property(daylight, "light_color", Color(1.0, 0.96, 0.86, 1.0), duration)
		light_tween.tween_property(daylight, "light_energy", 2.5, duration)

	var camera: Camera3D = null
	if is_instance_valid(player):
		camera = player.get_node_or_null("Camera3D") as Camera3D
	if not is_instance_valid(camera):
		await get_tree().create_timer(duration).timeout
		return

	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 90.0
	sphere_mesh.height = 180.0
	sphere_mesh.radial_segments = 128
	sphere_mesh.rings = 64
	var planet_material := StandardMaterial3D.new()
	planet_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	planet_material.albedo_texture = PLANET_TEXTURE
	planet_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sphere_mesh.material = planet_material

	_planet_sphere = MeshInstance3D.new()
	_planet_sphere.name = "VictoryPlanet"
	_planet_sphere.mesh = sphere_mesh
	_planet_sphere.position = Vector3(0.0, -128.0, -75.0)
	_planet_sphere.rotation.y = PI
	_planet_sphere.transparency = 1.0
	camera.add_child(_planet_sphere)

	var reveal_tween := create_tween().set_parallel(true)
	reveal_tween.tween_property(_planet_sphere, "position:y", -112.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	reveal_tween.tween_property(_planet_sphere, "transparency", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await reveal_tween.finished
