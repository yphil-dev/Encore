extends Node3D

@export var asteroid_count: int = 35
@export var area_radius: float = 125.0

var _rng := RandomNumberGenerator.new()
var _asteroids: Array[Dictionary] = []

var _bonus_interval: float = 10.0
var _bonus_duration: float = 10.0
var _bonus_timer: float = 10.0
var _active_bonus: Bonus = null

func _ready() -> void:
	_rng.seed = 1337
	_spawn_asteroids()
	var lvl: Dictionary = GameData.get_level_data()
	_bonus_interval = float(lvl.get("bonus_interval", 10.0))
	_bonus_duration = float(lvl.get("bonus_duration", 10.0))
	_bonus_timer = 3.0
	get_tree().create_timer(2.2, false).timeout.connect(func() -> void:
		spawn_squadron_by_name("QUAD ONE")
	)


func _process(delta: float) -> void:
	for i in range(_asteroids.size() - 1, -1, -1):
		var a: Dictionary = _asteroids[i]
		if not is_instance_valid(a["node"]):
			_asteroids.remove_at(i)
			continue
		var node: Area3D = a["node"]
		node.rotation += a["spin"] * delta
	if is_instance_valid(_active_bonus):
		return
	_bonus_timer -= delta

	if _bonus_timer <= 0.0:
		var player := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
		var chosen_type := Bonus.pick_bonus_for_level(GameData.current_level, player)

		if chosen_type.is_empty():
			_bonus_timer = _bonus_interval
			return

		var spawn_pos := Vector3(randf_range(-135.0, 135.0), 55.0, randf_range(-135.0, 135.0))
		if is_instance_valid(player):
			var fwd := -player.global_transform.basis.z.normalized()
			var right := player.global_transform.basis.x.normalized()
			spawn_pos = player.global_position + fwd * randf_range(55.0, 95.0) + right * randf_range(-38.0, 38.0)
			spawn_pos.x = clampf(spawn_pos.x, -145.0, 145.0)
			spawn_pos.y = clampf(spawn_pos.y, 18.0, 145.0)
			spawn_pos.z = clampf(spawn_pos.z, -145.0, 145.0)

		spawn_bonus(chosen_type, spawn_pos)
		_bonus_timer = _bonus_interval


func spawn_bonus(chosen_type: String, spawn_pos: Vector3) -> void:
	if is_instance_valid(_active_bonus):
		_active_bonus.queue_free()
	_active_bonus = Bonus.new()
	_active_bonus.bonus_type = chosen_type
	_active_bonus.lifetime = _bonus_duration
	_active_bonus.position = spawn_pos
	get_tree().current_scene.add_child(_active_bonus)
	# SFX.play(chosen_type, 2.0, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if not GameData.DEBUG_MODE: return
	var player := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
	if event is InputEventKey and event.pressed and not event.echo and is_instance_valid(player):
		var forward := -player.global_transform.basis.z.normalized()
		var spawn_pos := player.global_position + forward * 45.0
		if event.keycode == KEY_1:
			spawn_bonus("life", spawn_pos)
		elif event.keycode == KEY_2:
			spawn_bonus("repair", spawn_pos)
		elif event.keycode == KEY_3:
			spawn_bonus("shield", spawn_pos)
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Y:
		spawn_squadron_by_name("WING ONE")
		get_viewport().set_input_as_handled()
		return


func spawn_squadron_by_name(target_name: String) -> void:
	var enemy_script: GDScript = load("res://scripts/enemy.gd")
	var enemy_scene: PackedScene = load("res://scenes/enemy.tscn")
	var cat_idx := -1
	var entry: Dictionary = {}
	for i in range(enemy_script.ENEMY_CATALOG.size()):
		if str(enemy_script.ENEMY_CATALOG[i].get("name", "")) == target_name:
			cat_idx = i
			entry = enemy_script.ENEMY_CATALOG[i]
			break
	if cat_idx < 0:
		return

	var player := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
	var center_pos := Vector3(0.0, 42.0, -75.0)
	var right_vec := Vector3.RIGHT
	var fwd_vec := Vector3.FORWARD
	if is_instance_valid(player):
		fwd_vec = -player.global_transform.basis.z.normalized()
		right_vec = player.global_transform.basis.x.normalized()
		center_pos = player.global_position + fwd_vec * 85.0

	var count: int = enemy_script.get_squad_count(entry)
	var offsets := [
		Vector2(-8.0, 2.5),
		Vector2(8.0, -2.5),
		Vector2(-16.0, -3.5),
		Vector2(16.0, 3.5),
		Vector2(0.0, 7.0),
	]
	for i in range(count):
		var drone := enemy_scene.instantiate() as Node3D
		drone.set("debug_catalog_index", cat_idx)
		get_tree().current_scene.add_child(drone)
		var off: Vector2 = offsets[i % offsets.size()]
		var trail := float(i / 2) * -8.0
		var pos := center_pos + (right_vec * off.x) + (Vector3.UP * off.y) + (fwd_vec * trail)
		drone.global_position = Vector3(
			clampf(pos.x, -128.0, 128.0),
			clampf(pos.y, 14.0, 138.0),
			clampf(pos.z, -128.0, 128.0)
		)


func _random_air_pos(min_y: float = 8.0, max_y: float = 65.0) -> Vector3:
	return Vector3(
		_rng.randf_range(-area_radius, area_radius),
		_rng.randf_range(min_y, max_y),
		_rng.randf_range(-area_radius, area_radius)
	)


func _spawn_asteroids() -> void:
	for i in range(asteroid_count):
		var rock := Area3D.new()
		rock.add_to_group("target")
		rock.add_to_group("asteroid")

		rock.position = _random_air_pos(6.0, 70.0)
		var size := _rng.randf_range(2.2, 6.0)

		var mi := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = size
		mesh.height = size * _rng.randf_range(1.4, 2.2)
		mesh.radial_segments = 6
		mesh.rings = 3
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.32, 0.35, 0.42, 1.0)
		mat.roughness = 0.85
		mesh.material = mat
		mi.mesh = mesh
		rock.add_child(mi)

		var col := CollisionShape3D.new()
		var shape := SphereShape3D.new()
		shape.radius = size * 0.95
		col.shape = shape
		rock.add_child(col)

		add_child(rock)
		_asteroids.append({
			"node": rock,
			"spin": Vector3(_rng.randf_range(-0.6, 0.6), _rng.randf_range(-0.6, 0.6), 0.0)
		})

func _spawn_pop(pos: Vector3, col: Color, radius: float) -> void:
	var burst := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	sphere.material = mat
	burst.mesh = sphere
	get_tree().current_scene.add_child(burst)
	burst.global_position = pos

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(burst, "scale", Vector3.ONE * 2.4, 0.25)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.25)
	tw.chain().tween_callback(burst.queue_free)

func _spawn_explosion(pos: Vector3, col: Color) -> void:
	_spawn_explosion_shards(pos, col, 3.0)

func destroy_target(target: Area3D) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	var pos := target.global_position
	var is_drone := target.is_in_group("enemy_drone")
	var burst_col := Color(2.6, 0.2, 0.35, 1.0) if is_drone else Color(2.2, 1.1, 0.2, 1.0)
	var burst_size := 2.6 if is_drone else 3.2

	SFX.play("explosion", -1.0, 0.15)

	target.remove_from_group("target")
	target.queue_free()
	_spawn_explosion_shards(pos, burst_col, burst_size)

func _spawn_explosion_shards(pos: Vector3, col: Color, radius: float) -> void:
	_spawn_pop(pos, col, radius)

	for i in range(8):
		var shard := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(0.55, 0.55, 0.55)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		prism.material = mat
		shard.mesh = prism
		get_tree().current_scene.add_child(shard)
		shard.global_position = pos
		shard.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)

		var dir := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var target_pos := pos + dir * _rng.randf_range(6.0, 14.0)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(shard, "global_position", target_pos, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(shard, "scale", Vector3.ZERO, 0.45)
		tw.tween_property(shard, "rotation", shard.rotation + dir * 6.0, 0.45)
		tw.chain().tween_callback(shard.queue_free)
