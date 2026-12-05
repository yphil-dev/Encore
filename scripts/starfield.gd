@tool
extends MultiMeshInstance3D

@export var star_count: int = 2500
@export var sky_radius: float = 450.0
@export var star_size: float = 0.65

var _star_mesh: QuadMesh = null
var _victory_transition: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_stars()

func _process(delta: float) -> void:
	# Keep the star sphere centered on the active camera so stars feel infinitely far away
	if not Engine.is_editor_hint() and not _victory_transition:
		rotate_y(delta * 0.005)
		rotate_x(delta * 0.002)


func victory_descend_and_fade(duration: float) -> void:
	if _victory_transition:
		return
	_victory_transition = true
	var motion_tween := create_tween().set_parallel(true)
	motion_tween.tween_property(self, "position:y", position.y + sky_radius * 0.28, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if is_instance_valid(_star_mesh):
		motion_tween.tween_property(_star_mesh, "size", Vector2(star_size * 0.84, star_size * 12.0), duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var fade_tween := create_tween()
	fade_tween.tween_property(self, "transparency", 1.0, duration * 0.78).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fade_tween.tween_callback(func() -> void: visible = false)


func _build_stars() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = star_count

	# Two-triangle billboard with a soft radial alpha dot.
	var star_mesh := QuadMesh.new()
	star_mesh.size = Vector2.ONE * (star_size * 2.0)
	_star_mesh = star_mesh

	var radial_gradient := Gradient.new()
	radial_gradient.offsets = PackedFloat32Array([0.0, 0.38, 1.0])
	radial_gradient.colors = PackedColorArray([
		Color(1.0, 1.0, 1.0, 1.0),
		Color(1.0, 1.0, 1.0, 0.95),
		Color(1.0, 1.0, 1.0, 0.0),
	])
	var dot_texture := GradientTexture2D.new()
	dot_texture.gradient = radial_gradient
	dot_texture.width = 32
	dot_texture.height = 32
	dot_texture.fill = GradientTexture2D.FILL_RADIAL
	dot_texture.fill_from = Vector2(0.5, 0.5)
	dot_texture.fill_to = Vector2(1.0, 0.5)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = dot_texture
	star_mesh.material = mat
	mm.mesh = star_mesh

	var rng := RandomNumberGenerator.new()
	rng.seed = 42

	var star_tints := [
		Color(1.0, 1.0, 1.0),    # Pure white
		Color(0.75, 0.88, 1.0),  # Cool blue-white
		Color(1.0, 0.92, 0.75),  # Warm gold-white
		Color(0.65, 0.95, 1.0)   # Faint cyan
	]

	for i in range(star_count):
		# Uniform random point on a sphere
		var dir := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		var pos := dir * sky_radius
		var scale_factor := rng.randf_range(0.4, 1.6)
		var xform := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale_factor), pos)
		mm.set_instance_transform(i, xform)

		# Vary brightness so some stars twinkle faintly and bright ones trigger Glow
		var brightness := rng.randf_range(0.35, 1.8)
		var tint: Color = star_tints[rng.randi() % star_tints.size()] * brightness
		tint.a = 1.0
		mm.set_instance_color(i, tint)

	multimesh = mm
