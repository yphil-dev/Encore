class_name EyeVisual
extends Node3D

@export_group("Eye Focus")
@export var auto_focus: bool = true
@export var focus_distance: float = 35.0
@export var release_distance: float = 50.0
@export var pupil_rest_z: float = -1.6
@export var pupil_focus_z: float = -1.32

@onready var _eye_gun: Node3D = get_node_or_null("EyeGun")
@onready var _pupil: Node3D = get_node_or_null("EyeGun/Pupil")

var _focus_target: Node3D = null
var _focus_tween: Tween = null
var _gun_rest_rotation_z: float = 0.0
var _is_focused: bool = false


func _ready() -> void:
	if is_instance_valid(_eye_gun):
		_gun_rest_rotation_z = _eye_gun.rotation.z
	if is_instance_valid(_pupil):
		_pupil.position.z = pupil_rest_z
	if _is_focused:
		eye_focus(true)


func _process(_delta: float) -> void:
	if not auto_focus:
		return
	if not is_instance_valid(_focus_target):
		_resolve_player_target()
	if not is_instance_valid(_focus_target):
		if _is_focused:
			eye_focus(false)
		return

	var distance := global_position.distance_to(_focus_target.global_position)
	if not _is_focused and distance <= focus_distance:
		eye_focus(true, distance)
	elif _is_focused and distance >= maxf(release_distance, focus_distance):
		eye_focus(false, distance)


## Public trigger for gameplay, title-screen, or scripted use.
## 1 full gun rotation = 1 full pupil stroke, strictly <= 1.0s, scaled by distance.
func eye_focus(enabled: bool = true, target_distance: float = 65.0) -> void:
	_is_focused = enabled
	if not is_node_ready():
		return
	_animate_focus(enabled, target_distance)


func set_focused(enabled: bool) -> void:
	eye_focus(enabled)


func set_focus_target(target: Node3D) -> void:
	_focus_target = target


func _resolve_player_target() -> void:
	var scene := get_tree().current_scene
	if is_instance_valid(scene):
		_focus_target = scene.get_node_or_null("PlayerShip") as Node3D


func _animate_focus(enabled: bool, target_distance: float = 65.0) -> void:
	if not is_instance_valid(_eye_gun) or not is_instance_valid(_pupil):
		return
	if is_instance_valid(_focus_tween):
		_focus_tween.kill()

	# Normalize distance: 0.0 = point-blank (25m), 1.0 = long range (120m+)
	var dist_t := clampf((target_distance - 25.0) / 95.0, 0.0, 1.0)
	# Strictly <= 0.85s so a focus cycle NEVER exceeds 1.0 second
	var duration := lerpf(0.42, 0.82, dist_t)
	var start_rot := _gun_rest_rotation_z
	var start_pupil := _pupil.position.z

	if not enabled:
		# Release: 1 full unwind rotation synced 1:1 with pupil returning to rest
		var end_rot := _gun_rest_rotation_z - TAU
		_focus_tween = create_tween()
		_focus_tween.tween_method(func(t: float) -> void:
			if not is_instance_valid(_eye_gun) or not is_instance_valid(_pupil):
				return
			_eye_gun.rotation.z = lerpf(start_rot, end_rot, t)
			_pupil.position.z = lerpf(start_pupil, pupil_rest_z, t)
		, 0.0, 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_focus_tween.tween_callback(func() -> void:
			if is_instance_valid(_eye_gun):
				_eye_gun.rotation.z = _gun_rest_rotation_z
		)
		return

	# Engage: 1 full 360° rotation synced 1:1 with 1 full pupil stroke (deeper stroke when close)
	var target_pupil := lerpf(pupil_focus_z, lerpf(pupil_rest_z, pupil_focus_z, 0.55), dist_t)
	var end_rot := _gun_rest_rotation_z + TAU
	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		if not is_instance_valid(_eye_gun) or not is_instance_valid(_pupil):
			return
		# Single unified curve drives both gun Z-rotation and pupil Z-stroke together
		_eye_gun.rotation.z = lerpf(start_rot, end_rot, t)
		_pupil.position.z = lerpf(start_pupil, target_pupil, t)
	, 0.0, 1.0, duration).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_focus_tween.tween_callback(func() -> void:
		if is_instance_valid(_eye_gun):
			_eye_gun.rotation.z = _gun_rest_rotation_z
	)
