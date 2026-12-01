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
		_free_group_immediately("pillar_spawn_warning")
	if is_instance_valid(_planet_sphere):
		_planet_sphere.rotate_y(delta * 0.01)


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
	_free_group_immediately("pillar_spawn_warning")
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

		var sky_material := ProceduralSkyMaterial.new()
		sky_material.sky_top_color = Color(0.015, 0.025, 0.055, 1.0)
		sky_material.sky_horizon_color = Color(0.025, 0.04, 0.075, 1.0)
		sky_material.ground_bottom_color = Color(0.012, 0.018, 0.025, 1.0)
		sky_material.ground_horizon_color = Color(0.025, 0.04, 0.075, 1.0)
		sky_material.sky_curve = 0.12
		sky_material.ground_curve = 0.08
		sky_material.sky_energy_multiplier = 0.18
		sky_material.ground_energy_multiplier = 0.22
		sky_material.sun_angle_max = 8.0
		sky_material.sun_curve = 0.08

		var daylight_sky := Sky.new()
		daylight_sky.sky_material = sky_material
		environment.background_mode = Environment.BG_SKY
		environment.sky = daylight_sky
		environment.background_energy_multiplier = 0.28
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		environment.ambient_light_color = Color(0.62, 0.72, 0.82, 1.0)
		environment.ambient_light_sky_contribution = 0.72
		environment.ambient_light_energy = 0.22
		environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		environment.tonemap_exposure = 0.88
		environment.tonemap_white = 1.35
		environment.fog_enabled = true
		environment.fog_light_color = Color(0.46, 0.57, 0.66, 1.0)
		environment.fog_light_energy = 0.55
		environment.fog_sun_scatter = 0.18
		environment.fog_density = 0.0
		environment.fog_aerial_perspective = 0.5
		environment.fog_sky_affect = 0.38

		var environment_tween := create_tween().set_parallel(true)
		var horizon_color := Color(0.62, 0.75, 0.86, 1.0)
		environment_tween.tween_property(sky_material, "sky_top_color", Color(0.12, 0.32, 0.62, 1.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(sky_material, "sky_horizon_color", horizon_color, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(sky_material, "ground_bottom_color", Color(0.055, 0.10, 0.16, 1.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(sky_material, "ground_horizon_color", horizon_color, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(sky_material, "sky_energy_multiplier", 0.88, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(sky_material, "ground_energy_multiplier", 0.72, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(environment, "background_energy_multiplier", 0.92, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(environment, "ambient_light_energy", 0.62, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		environment_tween.tween_property(environment, "fog_density", 0.0025, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var daylight := scene.get_node_or_null("DirectionalLight3D") as DirectionalLight3D
	if is_instance_valid(daylight):
		var light_tween := create_tween().set_parallel(true)
		light_tween.tween_property(daylight, "light_color", Color(1.0, 0.91, 0.78, 1.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		daylight.shadow_enabled = true
		light_tween.tween_property(daylight, "light_energy", 1.55, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	_spawn_crescent_moon(scene, duration)

	var camera: Camera3D = null
	if is_instance_valid(player):
		camera = player.get_node_or_null("Camera3D") as Camera3D
	if not is_instance_valid(camera):
		await get_tree().create_timer(duration).timeout
		return

	var sphere_mesh := SphereMesh.new()
	sphere_mesh.radius = 166.5
	sphere_mesh.height = 333.0
	sphere_mesh.radial_segments = 256
	sphere_mesh.rings = 128
	var planet_material := StandardMaterial3D.new()
	planet_material.albedo_texture = PLANET_TEXTURE
	planet_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	planet_material.roughness = 0.92
	sphere_mesh.material = planet_material

	_planet_sphere = MeshInstance3D.new()
	_planet_sphere.name = "VictoryPlanet"
	_planet_sphere.mesh = sphere_mesh
	_planet_sphere.position = Vector3(0.0, -245.0, -100.0)
	_planet_sphere.rotation = Vector3(deg_to_rad(90.0), PI, 0.0)
	_planet_sphere.scale = Vector3.ONE * GameData.VICTORY_PLANET_SCALE
	_planet_sphere.transparency = 1.0
	camera.add_child(_planet_sphere)
	_add_polygon_clouds(_planet_sphere, sphere_mesh.radius)

	var reveal_tween := create_tween().set_parallel(true)
	reveal_tween.tween_property(_planet_sphere, "position:y", -227.5, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	reveal_tween.tween_property(_planet_sphere, "transparency", 0.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await reveal_tween.finished


func _spawn_crescent_moon(scene: Node, duration: float) -> void:
	var moon_layer := CanvasLayer.new()
	moon_layer.name = "VictoryMoonLayer"
	moon_layer.layer = 8
	scene.add_child(moon_layer)

	var moon := Polygon2D.new()
	moon.name = "VictoryCrescentMoon"
	var radius := 48.0
	var inner_offset := radius * 0.45
	var points := PackedVector2Array()
	for i in range(29):
		var angle := lerpf(deg_to_rad(77.0), deg_to_rad(283.0), float(i) / 28.0)
		points.append(Vector2(cos(angle), sin(angle)) * radius)
	for i in range(23):
		var angle := lerpf(deg_to_rad(257.0), deg_to_rad(103.0), float(i) / 22.0)
		points.append(Vector2(inner_offset, 0.0) + Vector2(cos(angle), sin(angle)) * radius)
	moon.polygon = points
	moon.color = Color(0.90, 0.94, 1.0, 0.0)
	moon.position = get_viewport().get_visible_rect().size * Vector2(0.84, 0.19)
	moon.rotation = deg_to_rad(-12.0)
	moon_layer.add_child(moon)

	var tween := create_tween()
	tween.tween_property(moon, "color:a", 0.48, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _add_polygon_clouds(planet: Node3D, planet_radius: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261218

	var cloud_material := StandardMaterial3D.new()
	cloud_material.albedo_color = Color(0.82, 0.86, 0.88, 1.0)
	cloud_material.roughness = 1.0
	var cloud_meshes: Array[ArrayMesh] = []
	for variant_index in range(7):
		cloud_meshes.append(_make_flat_cloud_polygon(rng, cloud_material))

	for cluster_index in range(30):
		var latitude_y := rng.randf_range(-0.72, 0.72)
		var longitude := rng.randf_range(0.0, TAU)
		var horizontal := sqrt(maxf(1.0 - latitude_y * latitude_y, 0.0))
		var direction := Vector3(cos(longitude) * horizontal, latitude_y, sin(longitude) * horizontal)
		var tangent_x := Vector3.UP.cross(direction).normalized()
		if tangent_x.length_squared() < 0.01:
			tangent_x = Vector3.RIGHT.cross(direction).normalized()
		var tangent_y := direction.cross(tangent_x).normalized()

		var cluster := Node3D.new()
		cluster.name = "CloudCluster%02d" % cluster_index
		planet.add_child(cluster)
		cluster.position = direction * (planet_radius + 8.0)
		cluster.basis = Basis(tangent_x, tangent_y, direction)

		var blob_count := rng.randi_range(3, 6)
		for blob_index in range(blob_count):
			var blob := MeshInstance3D.new()
			blob.mesh = cloud_meshes[rng.randi_range(0, cloud_meshes.size() - 1)]
			blob.position = Vector3(
				rng.randf_range(-11.0, 11.0),
				rng.randf_range(-5.5, 5.5),
				rng.randf_range(-0.25, 0.25)
			)
			blob.scale = Vector3(
				rng.randf_range(7.0, 16.0),
				rng.randf_range(3.0, 7.5),
				1.0
			)
			blob.rotation.z = rng.randf_range(-0.55, 0.55)
			blob.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			cluster.add_child(blob)


func _make_flat_cloud_polygon(rng: RandomNumberGenerator, material: Material) -> ArrayMesh:
	var vertex_count := rng.randi_range(7, 11)
	var vertices := PackedVector3Array([Vector3.ZERO])
	var normals := PackedVector3Array([Vector3.FORWARD])
	var indices := PackedInt32Array()
	for i in range(vertex_count):
		var angle := TAU * float(i) / float(vertex_count)
		var radius := rng.randf_range(0.72, 1.18)
		vertices.append(Vector3(cos(angle) * radius, sin(angle) * radius, 0.0))
		normals.append(Vector3.FORWARD)
	for i in range(vertex_count):
		indices.append(0)
		indices.append(i + 1)
		indices.append(((i + 1) % vertex_count) + 1)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh
