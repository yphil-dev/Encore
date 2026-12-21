class_name Missile
extends Node3D

var vel: Vector3 = Vector3.ZERO
var target: Node3D = null
var owner_side: String = "player" # "player" or "enemy"
var shooter: Node = null
var max_speed: float = 82.0
var turn_rate: float = 3.2
var damage: int = 2
var trail_color: Color = Color(0.2, 0.72, 1.0, 1.0)
var life: float = 9.0

var _age: float = 0.0
var _puff_timer: float = 0.0

static var _missile_mesh: CapsuleMesh
static var _ring_mesh: TorusMesh


static func spawn(
	parent: Node,
	spawn_pos: Vector3,
	launch_dir: Vector3,
	init_speed: float,
	p_max_speed: float,
	p_turn_rate: float,
	p_damage: int,
	p_color: Color,
	p_owner_side: String,
	p_target: Node3D = null,
	p_shooter: Node = null
) -> Missile:
	var m := Missile.new()
	m.owner_side = p_owner_side
	m.shooter = p_shooter
	m.target = p_target
	m.max_speed = p_max_speed
	m.turn_rate = p_turn_rate
	m.damage = p_damage
	m.trail_color = p_color
	m.vel = launch_dir.normalized() * init_speed
	if p_owner_side == "enemy":
		m.add_to_group("enemy_projectile")
	else:
		m.add_to_group("player_missile")
	parent.add_child(m)
	m.global_position = spawn_pos
	if launch_dir.length_squared() > 0.01:
		var up_ref := Vector3.UP if absf(launch_dir.normalized().y) < 0.95 else Vector3.RIGHT
		m.look_at(spawn_pos + launch_dir.normalized(), up_ref)
	return m


func _ready() -> void:
	if _missile_mesh == null:
		_missile_mesh = CapsuleMesh.new()
		_missile_mesh.radius = 0.24
		_missile_mesh.height = 1.9
		_missile_mesh.radial_segments = 10
		_missile_mesh.rings = 4

	var body_mat := StandardMaterial3D.new()
	body_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	body_mat.albedo_color = trail_color

	var body := MeshInstance3D.new()
	body.mesh = _missile_mesh
	body.material_override = body_mat
	body.rotation_degrees.x = 90.0
	if owner_side == "enemy":
		body.scale = Vector3.ONE * 1.45 # Bigger heavy warhead for enemy cannons
	add_child(body)


func _physics_process(delta: float) -> void:
	var old_pos := global_position
	_age += delta
	life -= delta
	_puff_timer += delta

	if _age > 0.16:
		var spd := move_toward(vel.length(), max_speed, 95.0 * delta)
		var dir := vel.normalized()
		if is_instance_valid(target):
			var valid_tgt := (owner_side == "enemy") or target.is_in_group("target")
			if valid_tgt:
				var to_t := target.global_position - old_pos
				var dist := to_t.length()
				if dist > 0.01:
					var rate := turn_rate * (2.5 if dist < 18.0 else 1.0)
					dir = dir.slerp(to_t / dist, clampf(rate * delta, 0.0, 1.0)).normalized()
		vel = dir * spd

	var new_pos := old_pos + vel * delta
	global_position = new_pos
	if vel.length_squared() > 0.01:
		var dir := vel.normalized()
		var up_ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		look_at(new_pos + dir, up_ref)

	if _puff_timer >= 0.032:
		_puff_timer = 0.0
		var tail_pos := old_pos - (vel.normalized() * 0.95)
		_spawn_puff(tail_pos, vel, trail_color)

	if owner_side == "player":
		if _check_player_hits(old_pos, new_pos):
			queue_free()
			return
	else:
		if _check_enemy_hits(old_pos, new_pos):
			queue_free()
			return

	if life <= 0.0:
		queue_free()


func _check_player_hits(old_pos: Vector3, new_pos: Vector3) -> bool:
	var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
	for t in get_tree().get_nodes_in_group("target"):
		if not is_instance_valid(t) or not (t is Area3D):
			continue
		var area := t as Area3D
		var r := 10.5 if area.is_in_group("enemy_drone") else 4.8
		if area.has_method("get_hit_radius"):
			r = float(area.call("get_hit_radius"))
		if area.is_in_group("enemy_drone") and area.has_method("get_hitbox_scale"):
			r *= float(area.call("get_hitbox_scale"))
		if Geometry3D.get_closest_point_to_segment(area.global_position, old_pos, new_pos).distance_to(area.global_position) <= r:
			if area.has_method("register_hit"):
				area.register_hit(old_pos, damage)
			elif spawner and spawner.has_method("destroy_target"):
				spawner.destroy_target(area)
			return true

	for b in get_tree().get_nodes_in_group("bonus"):
		if is_instance_valid(b) and b is Node3D:
			var b_pos := (b as Node3D).global_position
			var r: float = b.get("hit_radius") if b.get("hit_radius") != null else 15.0
			if Geometry3D.get_closest_point_to_segment(b_pos, old_pos, new_pos).distance_to(b_pos) <= r:
				if b.has_method("collect"):
					b.collect()
				return true

	for p in get_tree().get_nodes_in_group("pillar"):
		if is_instance_valid(p) and p.has_method("check_segment_hit"):
			var res = p.check_segment_hit(old_pos, new_pos)
			if res != null:
				p.take_missile_hit(res)
				return true

	return false


func _check_enemy_hits(old_pos: Vector3, new_pos: Vector3) -> bool:
	# 1. Hit PlayerShip (handles both homing and unguided enemy missiles)
	var player_node: Node3D = target if is_instance_valid(target) else (get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D)
	if is_instance_valid(player_node):
		var hit_pt := Geometry3D.get_closest_point_to_segment(player_node.global_position, old_pos, new_pos)
		if hit_pt.distance_to(player_node.global_position) <= 2.8:
			if player_node.has_method("take_damage"):
				player_node.take_damage(damage, hit_pt)
			SFX.play("explosion", 0.5, 0.1)
			return true

	# 2. Hit GridPillars (blocks heavy enemy missiles cleanly)
	for p in get_tree().get_nodes_in_group("pillar"):
		if is_instance_valid(p) and p.has_method("check_segment_hit"):
			var res = p.check_segment_hit(old_pos, new_pos)
			if res != null:
				var hit_pos: Vector3 = res if res is Vector3 else new_pos
				_spawn_wall_sparks(hit_pos, -vel.normalized())
				SFX.play_spatial_one_shot("hull_hit", hit_pos, -2.0, 90.0, 650.0, randf_range(0.90, 1.10))
				return true

	# 3. Block on RoomTunnel walls, ArenaBounds walls/floor/ceiling, or sphere shell
	if str(GameData.get_level_data().get("room_shape", "cube")) == "sphere" and new_pos.length() >= 155.0:
		var hit_pos := new_pos.normalized() * 155.0
		_spawn_wall_sparks(hit_pos, -new_pos.normalized())
		SFX.play_spatial_one_shot("hull_hit", hit_pos, -3.0, 90.0, 650.0, randf_range(0.90, 1.10))
		return true

	var space_state := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(old_pos, new_pos)
	ray.collide_with_bodies = true
	ray.collide_with_areas = false
	if is_instance_valid(shooter) and shooter is CollisionObject3D:
		ray.exclude = [(shooter as CollisionObject3D).get_rid()]
	var wall_hit := space_state.intersect_ray(ray)
	if not wall_hit.is_empty():
		var hit_pos: Vector3 = wall_hit.get("position", new_pos)
		_spawn_wall_sparks(hit_pos, wall_hit.get("normal", -vel.normalized()))
		SFX.play_spatial_one_shot("hull_hit", hit_pos, -3.0, 90.0, 650.0, randf_range(0.90, 1.10))
		return true

	return false


func _spawn_wall_sparks(pos: Vector3, normal: Vector3) -> void:
	var root := get_tree().current_scene
	if root == null:
		return
	var dir := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP
	var particles := GPUParticles3D.new()
	particles.amount = 22
	particles.lifetime = 0.34
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.emitting = true

	var p_mat := ParticleProcessMaterial.new()
	p_mat.direction = dir
	p_mat.spread = 65.0
	p_mat.initial_velocity_min = 16.0
	p_mat.initial_velocity_max = 36.0
	p_mat.gravity = Vector3(0.0, -14.0, 0.0)
	p_mat.color = Color(trail_color.r * 1.6, trail_color.g * 1.6, trail_color.b * 1.6, 1.0)
	particles.process_material = p_mat

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.16, 0.16, 0.7)
	var mesh_mat := StandardMaterial3D.new()
	mesh_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh_mat.albedo_color = Color(trail_color.r * 1.8, trail_color.g * 1.8, trail_color.b * 1.8, 1.0)
	spark_mesh.material = mesh_mat
	particles.draw_pass_1 = spark_mesh

	root.add_child(particles)
	particles.global_position = pos + dir * 0.2
	particles.finished.connect(particles.queue_free)


func _spawn_puff(pos: Vector3, vel_vec: Vector3, col: Color) -> void:
	if _ring_mesh == null:
		_ring_mesh = TorusMesh.new()
		_ring_mesh.inner_radius = 0.36
		_ring_mesh.outer_radius = 0.48
		_ring_mesh.rings = 16
		_ring_mesh.ring_segments = 4

	var holder := Node3D.new()
	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh
	ring.rotation_degrees.x = 90.0

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r * 1.6, col.g * 1.6, col.b * 1.6, 0.9)
	ring.material_override = mat

	holder.add_child(ring)
	if owner_side == "enemy":
		holder.add_to_group("enemy_projectile_trail")
	get_tree().current_scene.add_child(holder)
	holder.global_position = pos
	if vel_vec.length_squared() > 0.01:
		var dir := vel_vec.normalized()
		var up_ref := Vector3.UP if absf(dir.y) < 0.95 else Vector3.RIGHT
		holder.look_at(pos + dir, up_ref)

	var base_scale := randf_range(0.45, 1.35) * (1.3 if owner_side == "enemy" else 1.0)
	holder.scale = Vector3.ONE * base_scale

	var tw := holder.create_tween().set_parallel(true)
	tw.tween_property(holder, "scale", Vector3.ONE * (base_scale * 2.1), 0.36)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.36)
	tw.chain().tween_callback(holder.queue_free)
