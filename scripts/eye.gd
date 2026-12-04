class_name EyeVisual
extends Node3D

@export_group("Eye Focus")
@export var auto_focus: bool = true
@export var focus_distance: float = 35.0
@export var release_distance: float = 50.0
@export var gun_focus_rotation_degrees: float = -28.0
@export var pupil_rest_z: float = -1.6
@export var pupil_focus_z: float = -1.4
@export var focus_duration: float = 0.62
@export var release_duration: float = 0.78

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
		_animate_focus(true)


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
		eye_focus(true)
	elif _is_focused and distance >= maxf(release_distance, focus_distance):
		eye_focus(false)


## Public trigger for gameplay, title-screen, or scripted use.
## Call eye_focus() to focus and eye_focus(false) to release.
func eye_focus(enabled: bool = true) -> void:
	_is_focused = enabled
	if not is_node_ready():
		return
	_animate_focus(enabled)


func set_focused(enabled: bool) -> void:
	eye_focus(enabled)


func set_focus_target(target: Node3D) -> void:
	_focus_target = target


func _resolve_player_target() -> void:
	var scene := get_tree().current_scene
	if is_instance_valid(scene):
		_focus_target = scene.get_node_or_null("PlayerShip") as Node3D


func _animate_focus(enabled: bool) -> void:
	if not is_instance_valid(_eye_gun) or not is_instance_valid(_pupil):
		return
	if is_instance_valid(_focus_tween):
		_focus_tween.kill()

	var target_rotation_z := _gun_rest_rotation_z
	var target_pupil_z := pupil_rest_z
	var duration := release_duration
	if enabled:
		target_rotation_z += deg_to_rad(gun_focus_rotation_degrees)
		target_pupil_z = pupil_focus_z
		duration = focus_duration

	_focus_tween = create_tween().set_parallel(true)
	_focus_tween.tween_property(_eye_gun, "rotation:z", target_rotation_z, duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if enabled else Tween.EASE_IN_OUT)
	_focus_tween.tween_property(_pupil, "position:z", target_pupil_z, duration) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if enabled else Tween.EASE_IN_OUT)
