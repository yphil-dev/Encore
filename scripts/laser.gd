extends Area3D

@export var speed: float = 175.0
@export var damage: int = 1
var _life: float = 1.6

func _ready() -> void:
	area_entered.connect(_on_area_entered)

func _physics_process(delta: float) -> void:
	var old_pos := global_position
	position -= global_transform.basis.z * speed * delta
	var new_pos := global_position

	# Pop any Bonus bubble hit along this frame's segment
	for b in get_tree().get_nodes_in_group("bonus"):
		if is_instance_valid(b) and b is Node3D:
			var b_pos := (b as Node3D).global_position
			var r: float = b.get("hit_radius") if b.get("hit_radius") != null else 14.0
			if Geometry3D.get_closest_point_to_segment(b_pos, old_pos, new_pos).distance_to(b_pos) <= r:
				if b.has_method("collect"):
					b.collect()
				queue_free()
				return

	_life -= delta
	if _life <= 0.0:
		queue_free()

func _on_area_entered(area: Area3D) -> void:
	if area.is_in_group("enemies") and area.has_method("take_damage"):
		area.take_damage(damage)
		queue_free()
