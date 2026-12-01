extends Area3D
class_name ExoTarget

var hit_points: int = 1
var _spawner: Node = null
var _destroyed: bool = false
var _ripple_visual: Node3D = null
var _ripple_material: ShaderMaterial = null
var _hit_ripples: Array[Vector4] = []
var _impact_visual: Node3D = null
var _impact_material: ShaderMaterial = null
var _impact_age: float = -1.0
var _pending_destruction: float = -1.0
var _hit_radius: float = 4.8
const IMPACT_DURATION: float = 0.48


func setup(spawner: Node, configured_hit_points: int) -> void:
	_spawner = spawner
	hit_points = maxi(1, configured_hit_points)
	set_process(false)


func configure_hit_ripples(visual: Node3D, material: ShaderMaterial) -> void:
	_ripple_visual = visual
	_ripple_material = material
	set_process(true)


func configure_impact_shader(visual: Node3D, material: ShaderMaterial) -> void:
	_impact_visual = visual
	_impact_material = material
	set_process(true)


func set_hit_radius(radius: float) -> void:
	_hit_radius = maxf(radius, 0.1)


func get_hit_radius() -> float:
	return _hit_radius


func _process(delta: float) -> void:
	if is_instance_valid(_ripple_visual) and is_instance_valid(_ripple_material):
		for i in range(4):
			if i < _hit_ripples.size():
				var hit := _hit_ripples[i]
				hit.w += delta
				_hit_ripples[i] = hit
				_ripple_material.set_shader_parameter("hit_%d" % i, hit)
			else:
				_ripple_material.set_shader_parameter("hit_%d" % i, Vector4(0.0, 0.0, 1.0, -1.0))

	if is_instance_valid(_impact_material) and _impact_age >= 0.0:
		_impact_age += delta
		var impact_t := clampf(_impact_age / IMPACT_DURATION, 0.0, 1.0)
		_impact_material.set_shader_parameter("_impact_anim", impact_t * TAU)
		_impact_material.set_shader_parameter("_impact_blend", impact_t * 1.1)
		_impact_material.set_shader_parameter("_shield_size", sin(impact_t * PI) * 0.11)
		if impact_t >= 1.0:
			_impact_age = -1.0
			_impact_material.set_shader_parameter("_impact_anim", 0.0)
			_impact_material.set_shader_parameter("_impact_blend", 0.0)
			_impact_material.set_shader_parameter("_shield_size", 0.0)

	if _pending_destruction >= 0.0:
		_pending_destruction -= delta
		if _pending_destruction <= 0.0:
			_pending_destruction = -1.0
			_destroy_now()


func register_hit(impact_from: Vector3, amount: int = 1) -> void:
	if _destroyed or amount <= 0:
		return
	if is_instance_valid(_ripple_visual) and is_instance_valid(_ripple_material):
		var local_hit := _ripple_visual.to_local(impact_from)
		if local_hit.length_squared() < 0.001:
			local_hit = Vector3.FORWARD
		_hit_ripples.push_front(Vector4(local_hit.x, local_hit.y, local_hit.z, 0.0))
		if _hit_ripples.size() > 4:
			_hit_ripples.resize(4)
	if is_instance_valid(_impact_visual) and is_instance_valid(_impact_material):
		var center := _impact_visual.global_position
		var source_direction := (impact_from - center).normalized()
		if source_direction.length_squared() < 0.001:
			source_direction = Vector3.FORWARD
		var visual_basis := _impact_visual.global_transform.basis
		var visual_radius := maxf(visual_basis.x.length(), maxf(visual_basis.y.length(), visual_basis.z.length()))
		_impact_material.set_shader_parameter("_impact_origin", center + source_direction * visual_radius)
		_impact_age = 0.0
	hit_points -= amount
	if hit_points > 0:
		return
	_destroyed = true
	if is_instance_valid(_impact_material):
		remove_from_group("target")
		_pending_destruction = IMPACT_DURATION
		set_process(true)
	else:
		_destroy_now()


func _destroy_now() -> void:
	if is_instance_valid(_spawner) and _spawner.has_method("destroy_target"):
		_spawner.destroy_target(self)
	else:
		queue_free()


func take_damage(amount: float) -> void:
	register_hit(global_position, int(ceilf(amount)))
