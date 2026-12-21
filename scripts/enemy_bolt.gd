class_name EnemyBolt
extends Node3D

static var _shared_mesh: BoxMesh
static var _shared_mat: StandardMaterial3D

var vel: Vector3 = Vector3.ZERO
var shooter: Node3D = null
var player: Node3D = null
var _bolt_color: Color = Color(2.4, 0.35, 0.85, 1.0)
var _life: float = 4.0

func setup(start_pos: Vector3, velocity: Vector3, bolt_color: Color, p_shooter: Node3D, p_player: Node3D) -> void:
	global_position = start_pos
	vel = velocity
	shooter = p_shooter
	player = p_player
	_bolt_color = bolt_color
	if vel.length_squared() > 0.01:
		look_at(start_pos + vel.normalized(), Vector3.UP)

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
	_life -= delta
	if _life <= 0.0:
		queue_free()
		return

	var old_pos := global_position
	var new_pos := old_pos + vel * delta
	global_position = new_pos

	var step := new_pos - old_pos
	var step_length := step.length()
	var direction := step.normalized()
	var octo_hit: OctopusSwimmer
	var octo_distance := INF
	for target in get_tree().get_nodes_in_group(OctopusSwimmer.FLOCK_GROUP):
		var octo := target as OctopusSwimmer
		if octo == null or not octo.can_take_enemy_fire():
			continue
		var radius := octo.get_enemy_hit_radius()
		var to_octo := octo.global_position - old_pos
		var along := direction.dot(to_octo)
		var half_chord_sq := radius * radius - (to_octo.length_squared() - along * along)
		if half_chord_sq < 0.0:
			continue
		var half_chord := sqrt(half_chord_sq)
		var hit_distance := maxf(0.0, along - half_chord)
		if along + half_chord >= 0.0 and hit_distance <= step_length and hit_distance < octo_distance:
			octo_hit = octo
			octo_distance = hit_distance

	# Keep the player hit behavior unless a freed octopus intercepts the shot first.
	if is_instance_valid(player) and player != shooter:
		var closest_p := Geometry3D.get_closest_point_to_segment(player.global_position, old_pos, new_pos)
		if closest_p.distance_to(player.global_position) <= 2.6 and old_pos.distance_to(closest_p) <= octo_distance:
			if player.has_method("take_damage"):
				player.take_damage(1)
			queue_free()
			return

	# Only geometry in front of an octopus can block the hit.
	var collision_end := old_pos + direction * octo_distance if octo_hit != null else new_pos
	for p in get_tree().get_nodes_in_group("pillar"):
		if is_instance_valid(p) and p.has_method("check_segment_hit"):
			var pillar_hit = p.check_segment_hit(old_pos, collision_end)
			if pillar_hit != null:
				var hit_pos: Vector3 = pillar_hit if pillar_hit is Vector3 else collision_end
				_spawn_wall_sparks(hit_pos, -vel.normalized())
				queue_free()
				return

	# Block on RoomTunnel walls, ArenaBounds walls/floor/ceiling, or sphere shell.
	if str(GameData.get_level_data().get("room_shape", "cube")) == "sphere" and collision_end.length() >= 155.0:
		_spawn_wall_sparks(collision_end.normalized() * 155.0, -vel.normalized())
		queue_free()
		return

	var space_state := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(old_pos, collision_end)
	ray.collide_with_bodies = true
	ray.collide_with_areas = false
	if is_instance_valid(shooter) and shooter is CollisionObject3D:
		ray.exclude = [(shooter as CollisionObject3D).get_rid()]
	var wall_hit := space_state.intersect_ray(ray)
	if not wall_hit.is_empty():
		_spawn_wall_sparks(wall_hit.get("position", collision_end), wall_hit.get("normal", -vel.normalized()))
		queue_free()
		return

	if octo_hit != null:
		octo_hit.take_enemy_bolt_hit()
		queue_free()


func _spawn_wall_sparks(pos: Vector3, normal: Vector3) -> void:
	var root := get_tree().current_scene
	if root == null:
		return

	if SFX.has_method("play_spatial_one_shot"):
		SFX.play_spatial_one_shot("hull_hit", pos, -11.0, 90.0, 650.0, randf_range(0.75, 1.25))

	var spark_color := Color(_bolt_color.r * 1.8, _bolt_color.g * 1.8, _bolt_color.b * 1.8, 1.0)
	var dir := normal.normalized() if normal.length_squared() > 0.001 else Vector3.UP

	# 1. Core impact flash sphere
	var flash := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.45
	sphere.height = 0.9
	flash.mesh = sphere
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.albedo_color = spark_color
	flash.material_override = flash_mat
	root.add_child(flash)
	flash.global_position = pos + dir * 0.1

	var tw := flash.create_tween()
	tw.set_parallel(true)
	tw.tween_property(flash, "scale", Vector3.ONE * 2.4, 0.16)
	tw.tween_property(flash_mat, "albedo_color:a", 0.0, 0.16)
	tw.chain().tween_callback(flash.queue_free)

	# 2. Directional ricochet spark streaks
	var particles := GPUParticles3D.new()
	particles.amount = 14
	particles.lifetime = 0.28
	particles.one_shot = true
	particles.explosiveness = 0.95
	particles.emitting = true

	var p_mat := ParticleProcessMaterial.new()
	p_mat.direction = dir
	p_mat.spread = 58.0
	p_mat.initial_velocity_min = 12.0
	p_mat.initial_velocity_max = 28.0
	p_mat.gravity = Vector3(0.0, -14.0, 0.0)
	p_mat.damping_min = 6.0
	p_mat.damping_max = 12.0
	p_mat.scale_min = 0.8
	p_mat.scale_max = 1.5
	p_mat.color = spark_color
	particles.process_material = p_mat

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.12, 0.12, 0.55)
	var mesh_mat := StandardMaterial3D.new()
	mesh_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh_mat.albedo_color = spark_color
	spark_mesh.material = mesh_mat
	particles.draw_pass_1 = spark_mesh

	root.add_child(particles)
	particles.global_position = pos + dir * 0.15
	particles.finished.connect(particles.queue_free)
