extends Node3D

@onready var hull: Node3D = $Hull
@onready var pillar: Node3D = $Pillar

var _time: float = 0.0
var _hull_base_rot: Vector3
var _pillar_base_rot: Vector3
var _speed_mult: float = 1.0
var _target_speed_mult: float = 1.0

func _ready() -> void:
	if is_instance_valid(hull):
		_hull_base_rot = hull.rotation
	if is_instance_valid(pillar):
		_pillar_base_rot = pillar.rotation

func set_excited(active: bool) -> void:
	_target_speed_mult = 2.6 if active else 1.0

func _process(delta: float) -> void:
	_speed_mult = lerpf(_speed_mult, _target_speed_mult, clampf(delta * 8.0, 0.0, 1.0))
	_time += delta * _speed_mult

	var amp := lerpf(1.0, 1.35, (_speed_mult - 1.0) / 1.6)

	# Slow, gentle hero-angle sway (never a full 360)
	if is_instance_valid(hull):
		hull.rotation.y = _hull_base_rot.y + sin(_time * 0.45) * (0.35 * amp)
		hull.rotation.z = _hull_base_rot.z + sin(_time * 0.65) * (0.14 * amp)
		hull.rotation.x = _hull_base_rot.x + cos(_time * 0.50) * (0.08 * amp)

	# Subtle counter-sway on the outer L-shaped cage
	if is_instance_valid(pillar):
		pillar.rotation.y = _pillar_base_rot.y - sin(_time * 0.30) * (0.18 * amp)
		pillar.rotation.x = _pillar_base_rot.x + cos(_time * 0.35) * (0.08 * amp)

	# Soft zero-G hover bob
	position.y = sin(_time * 1.1) * 0.03
