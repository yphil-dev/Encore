extends RefCounted


static func spawn(parent: Node, impact_pos: Vector3, size_multiplier: float = 1.0) -> void:
	var mist := CPUParticles3D.new()
	mist.one_shot = true
	mist.explosiveness = 0.92
	mist.amount = roundi(28 * size_multiplier)
	mist.lifetime = 0.4
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	mist.emission_sphere_radius = 0.35 * size_multiplier
	mist.spread = 180.0
	mist.initial_velocity_min = 1.5 * size_multiplier
	mist.initial_velocity_max = 4.8 * size_multiplier
	mist.gravity = Vector3.ZERO
	mist.damping_min = 4.5
	mist.damping_max = 7.0
	mist.scale_amount_min = 0.55
	mist.scale_amount_max = 1.25

	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.35))
	scale_curve.add_point(Vector2(0.35, 1.0))
	scale_curve.add_point(Vector2(1.0, 1.5))
	mist.scale_amount_curve = scale_curve

	var grad := Gradient.new()
	grad.set_color(0, Color(0.95, 0.05, 0.08, 0.72))
	grad.add_point(0.38, Color(0.68, 0.02, 0.04, 0.32))
	grad.set_color(1, Color(0.4, 0.0, 0.02, 0.0))
	mist.color_ramp = grad

	var quad := QuadMesh.new()
	quad.size = Vector2(0.65, 0.65) * size_multiplier
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = create_soft_texture()
	quad.material = mat
	mist.mesh = quad

	parent.add_child(mist)
	mist.global_position = impact_pos
	mist.emitting = true
	parent.get_tree().create_timer(0.55).timeout.connect(mist.queue_free)


static func create_soft_texture() -> GradientTexture2D:
	var tex := GradientTexture2D.new()
	tex.width = 64
	tex.height = 64
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.45),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	tex.gradient = grad
	return tex
