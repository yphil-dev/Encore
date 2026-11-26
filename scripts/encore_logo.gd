extends Node3D

@onready var hull: Node3D = $Hull
@onready var pillar: Node3D = $Pillar

var _time: float = 0.0
var _hull_base_rot: Vector3
var _pillar_base_rot: Vector3
var _hull_base_scale: Vector3 = Vector3.ONE
var _pillar_base_scale: Vector3 = Vector3.ONE
var _bases_captured: bool = false
var _speed_mult: float = 1.0
var _target_speed_mult: float = 1.0
var _ship_only_requested: bool = false

func _capture_nodes() -> void:
	if _bases_captured:
		return
	var h := find_child("Hull", true, false) as Node3D
	var p := find_child("Pillar", true, false) as Node3D
	if is_instance_valid(h):
		hull = h
		_hull_base_rot = h.rotation
		_hull_base_scale = h.scale
	if is_instance_valid(p):
		pillar = p
		_pillar_base_rot = p.rotation
		_pillar_base_scale = p.scale
	if is_instance_valid(h) or is_instance_valid(p):
		_bases_captured = true


func _ready() -> void:
	_capture_nodes()
	if _ship_only_requested:
		_apply_ship_only()


func show_ship_only() -> void:
	_ship_only_requested = true
	if is_inside_tree():
		_apply_ship_only()


func _apply_ship_only() -> void:
	_capture_nodes()
	if is_instance_valid(pillar):
		pillar.visible = false
	if is_instance_valid(hull):
		hull.visible = true
		hull.scale = _hull_base_scale * 0.05
		var tw := create_tween()
		tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_property(hull, "scale", _hull_base_scale, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func reveal_pillar() -> void:
	_ship_only_requested = false
	_capture_nodes()
	if not is_instance_valid(pillar):
		return
	pillar.visible = true
	pillar.scale = _pillar_base_scale * 1.32
	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(pillar, "scale", _pillar_base_scale, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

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
