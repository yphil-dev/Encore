@tool
extends MultiMeshInstance3D

@export var star_count: int = 2500
@export var sky_radius: float = 450.0
@export var star_size: float = 0.65

var _star_mesh: SphereMesh = null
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
		motion_tween.tween_property(_star_mesh, "height", star_size * 12.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		motion_tween.tween_property(_star_mesh, "radius", star_size * 0.42, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var fade_tween := create_tween()
	fade_tween.tween_property(self, "transparency", 1.0, duration * 0.78).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fade_tween.tween_callback(func() -> void: visible = false)


func _build_stars() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.instance_count = star_count

	# Tiny unshaded octahedron/sphere for crisp stars from every angle
	var star_mesh := SphereMesh.new()
	star_mesh.radius = star_size
	star_mesh.height = star_size * 2.0
	star_mesh.radial_segments = 6
	star_mesh.rings = 3
	_star_mesh = star_mesh

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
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
