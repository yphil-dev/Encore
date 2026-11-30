class_name EnemyBolt
extends Node3D

static var _shared_mesh: BoxMesh
static var _shared_mat: StandardMaterial3D

var vel: Vector3 = Vector3.ZERO
var life: float = 2.6
var shooter: Node3D
var player: Node3D

func setup(spawn_pos: Vector3, velocity_vec: Vector3, bolt_color: Color, p_shooter: Node3D, p_player: Node3D) -> void:
	global_position = spawn_pos
	vel = velocity_vec
	shooter = p_shooter
	player = p_player
	if vel.length_squared() > 0.01:
		look_at(spawn_pos + vel.normalized(), Vector3.UP)

	if _shared_mesh == null:
		_shared_mat = StandardMaterial3D.new()
		_shared_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_mat.albedo_color = Color(2.4, 0.35, 0.85, 1.0)
		_shared_mesh = BoxMesh.new()
		_shared_mesh.size = Vector3(0.22, 0.22, 2.2)
		_shared_mesh.material = _shared_mat

	var mi := MeshInstance3D.new()
	mi.mesh = _shared_mesh
	add_child(mi)

func _physics_process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return

	var old_pos := global_position
	var new_pos := old_pos + vel * delta
	global_position = new_pos

	# 1. Check hit against PlayerShip
	if is_instance_valid(player) and player != shooter:
		var closest_p := Geometry3D.get_closest_point_to_segment(player.global_position, old_pos, new_pos)
		if closest_p.distance_to(player.global_position) <= 2.6:
			if player.has_method("take_damage"):
				player.take_damage(1)
			queue_free()
			return

	# 2. Check profile-controlled friendly-fire vulnerability.
	for node in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(node) or node == shooter or not (node is Node3D):
			continue
		if not bool(node.get("friendly_fire_vulnerable")):
			continue
		var enemy_node := node as Node3D
		var closest_e := Geometry3D.get_closest_point_to_segment(enemy_node.global_position, old_pos, new_pos)
		if closest_e.distance_to(enemy_node.global_position) <= 3.2:
			if enemy_node.has_method("register_hit"):
				enemy_node.register_hit(old_pos, 1)
			queue_free()
			return
