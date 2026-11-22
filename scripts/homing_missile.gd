extends Area3D

@export var speed: float = 105.0
@export var turn_rate: float = 7.5
@export var damage: int = 3

var target: Node3D
var _life: float = 3.5

func _ready() -> void:
	area_entered.connect(_on_area_entered)
	# Initial outward burst spread so salvos arc dramatically
	rotate_object_local(Vector3.UP, randf_range(-0.35, 0.35))
	rotate_object_local(Vector3.RIGHT, randf_range(0.12, 0.35))

func _physics_process(delta: float) -> void:
	if is_instance_valid(target):
		var to_target: Vector3 = (target.global_position - global_position).normalized()
		var desired_basis := Basis.looking_at(to_target, Vector3.UP)
		global_transform.basis = global_transform.basis.orthonormalized().slerp(
			desired_basis,
			clampf(turn_rate * delta, 0.0, 1.0)
		)

	position -= global_transform.basis.z * speed * delta
	_life -= delta
	if _life <= 0.0:
		queue_free()

func _on_area_entered(area: Area3D) -> void:
	if area.is_in_group("enemies") and area.has_method("take_damage"):
		area.take_damage(damage)
		queue_free()
