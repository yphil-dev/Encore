extends CPUParticles3D

static func spawn(parent: Node, world_pos: Vector3, color: Color) -> void:
	var burst := CPUParticles3D.new()
	parent.add_child(burst)
	burst.global_position = world_pos

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.45, 0.45, 0.45)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mesh.material = mat

	burst.mesh = mesh
	burst.amount = 18
	burst.lifetime = 0.55
	burst.one_shot = true
	burst.explosiveness = 1.0
	burst.direction = Vector3.ZERO
	burst.spread = 180.0
	burst.gravity = Vector3(0.0, -9.8, 0.0)
	burst.initial_velocity_min = 12.0
	burst.initial_velocity_max = 26.0
	burst.angular_velocity_min = -360.0
	burst.angular_velocity_max = 360.0
	burst.scale_amount_min = 0.6
	burst.scale_amount_max = 1.4
	burst.emitting = true

	burst.finished.connect(burst.queue_free)
