extends Node3D

@onready var hull: Node3D = $Hull
@onready var pillar: Node3D = $Pillar

var _time: float = 0.0
var _hull_base_rot: Vector3
var _pillar_base_rot: Vector3

func _ready() -> void:
	if is_instance_valid(hull):
		_hull_base_rot = hull.rotation
	if is_instance_valid(pillar):
		_pillar_base_rot = pillar.rotation

func _process(delta: float) -> void:
	_time += delta

	# Slow, gentle hero-angle sway (never a full 360)
	if is_instance_valid(hull):
		hull.rotation.y = _hull_base_rot.y + sin(_time * 0.45) * 0.35   # ~20° yaw sway
		hull.rotation.z = _hull_base_rot.z + sin(_time * 0.65) * 0.14   # ~8° wing bank
		hull.rotation.x = _hull_base_rot.x + cos(_time * 0.50) * 0.08   # ~4.5° pitch

	# Subtle counter-sway on the outer L-shaped cage
	if is_instance_valid(pillar):
		pillar.rotation.y = _pillar_base_rot.y - sin(_time * 0.30) * 0.18
		pillar.rotation.x = _pillar_base_rot.x + cos(_time * 0.35) * 0.08

	# Soft zero-G hover bob
	position.y = sin(_time * 1.1) * 0.03
