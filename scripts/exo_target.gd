extends Area3D
class_name ExoTarget

var hit_points: int = 1
var _spawner: Node = null
var _destroyed: bool = false


func setup(spawner: Node, configured_hit_points: int) -> void:
	_spawner = spawner
	hit_points = maxi(1, configured_hit_points)


func register_hit(_impact_from: Vector3, amount: int = 1) -> void:
	if _destroyed or amount <= 0:
		return
	hit_points -= amount
	if hit_points > 0:
		return
	_destroyed = true
	if is_instance_valid(_spawner) and _spawner.has_method("destroy_target"):
		_spawner.destroy_target(self)
	else:
		queue_free()


func take_damage(amount: float) -> void:
	register_hit(global_position, int(ceilf(amount)))
