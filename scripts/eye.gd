class_name EyeVisual
extends Node3D

@export_group("Pupil Settings")
@export var auto_scale_by_distance: bool = true
## Distance where the pupil finishes shrinking to its tightest pinpoint
@export var focus_near_distance: float = 14.0
## Distance where the pupil STARTS shrinking (stays full size beyond this)
@export var focus_start_distance: float = 45.0
## Higher exponent = stays big longer, then snaps small rapidly as it closes in
@export_range(1.0, 6.0, 0.25) var shrink_ease_power: float = 3.0
@export var min_pupil_scale: float = 0.25
@export var max_pupil_scale: float = 1.6
@export_range(0.1, 3.0, 0.05) var manual_pupil_scale: float = 1.6

@export_group("Gun Rotation Settings")
@export var track_target: bool = true
@export var turn_speed: float = 5.0
@export var max_tilt_angle_deg: float = 35.0
@export var idle_scan: bool = false
@export var idle_scan_speed: float = 1.5
@export var idle_scan_angle_deg: float = 20.0

var target_node: Node3D = null

@onready var _eye_gun: Node3D = get_node_or_null("EyeGun")
@onready var _pupil: Node3D = get_node_or_null("EyeGun/Pupil")

var _pupil_base_scale: Vector3 = Vector3.ONE
var _gun_base_rotation: Vector3 = Vector3.ZERO
var _time: float = 0.0
var _focus_tween: Tween = null
var _is_focus_override: bool = false


func _ready() -> void:
	if is_instance_valid(_eye_gun):
		_gun_base_rotation = _eye_gun.rotation
	if is_instance_valid(_pupil):
		_pupil_base_scale = _pupil.scale
		# Start big naturally
		set_pupil_scale(max_pupil_scale)

	_apply_materials_recursive(self)


func _process(delta: float) -> void:
	_time += delta

	if not is_instance_valid(target_node) and (track_target or auto_scale_by_distance):
		target_node = get_tree().get_first_node_in_group("player") as Node3D

	if is_instance_valid(target_node):
		var dist := global_position.distance_to(target_node.global_position)

		if auto_scale_by_distance and not _is_focus_override:
			# 0.0 when close (<= focus_near_distance), 1.0 when far (>= focus_start_distance)
			var linear_t := clampf(inverse_lerp(focus_near_distance, focus_start_distance, dist), 0.0, 1.0)
			# Ease curve: stays near 1.0 (big) at medium range, then drops rapidly when close
			var eased_t := 1.0 - pow(1.0 - linear_t, shrink_ease_power)
			var mult := lerpf(min_pupil_scale, max_pupil_scale, eased_t)
			_smooth_pupil_scale(mult, delta)

		if track_target and dist > 0.001:
			_rotate_gun_toward(target_node.global_position, delta)
	else:
		if not auto_scale_by_distance and not _is_focus_override:
			_smooth_pupil_scale(manual_pupil_scale, delta)
		if idle_scan:
			_update_idle_scan(delta)


## Trigger a dramatic eased pupil contraction on demand.
## If hold_duration > 0.0, it holds focused and then eases back out automatically.
## Pass hold_duration = -1.0 to stay focused until release_focus() is called.
func focus(target_scale: float = -1.0, shrink_duration: float = 0.22, hold_duration: float = 0.6, release_duration: float = 0.45) -> void:
	if not is_instance_valid(_pupil):
		return

	var contracted := min_pupil_scale if target_scale < 0.0 else target_scale
	var end_vec := Vector3(
		_pupil_base_scale.x * contracted,
		_pupil_base_scale.y * contracted,
		_pupil_base_scale.z
	)

	if is_instance_valid(_focus_tween):
		_focus_tween.kill()

	_is_focus_override = true
	_focus_tween = create_tween()
	# Rapid eased snap into focus (overshoots slightly for an organic eye-lock feel)
	_focus_tween.tween_property(_pupil, "scale", end_vec, shrink_duration)\
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	if hold_duration >= 0.0:
		if hold_duration > 0.0:
			_focus_tween.tween_interval(hold_duration)
		var open_vec := Vector3(
			_pupil_base_scale.x * max_pupil_scale,
			_pupil_base_scale.y * max_pupil_scale,
			_pupil_base_scale.z
		)
		_focus_tween.tween_property(_pupil, "scale", open_vec, release_duration)\
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		_focus_tween.tween_callback(func(): _is_focus_override = false)


## Releases a permanent focus(-1.0, 0.22, -1.0) back to normal behavior
func release_focus(release_duration: float = 0.4) -> void:
	if not is_instance_valid(_pupil):
		_is_focus_override = false
		return

	if is_instance_valid(_focus_tween):
		_focus_tween.kill()

	var open_vec := Vector3(
		_pupil_base_scale.x * max_pupil_scale,
		_pupil_base_scale.y * max_pupil_scale,
		_pupil_base_scale.z
	)
	_focus_tween = create_tween()
	_focus_tween.tween_property(_pupil, "scale", open_vec, release_duration)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_focus_tween.tween_callback(func(): _is_focus_override = false)


func set_pupil_scale(multiplier: float) -> void:
	if not is_instance_valid(_pupil):
		return
	_pupil.scale = Vector3(
		_pupil_base_scale.x * multiplier,
		_pupil_base_scale.y * multiplier,
		_pupil_base_scale.z
	)


func _smooth_pupil_scale(multiplier: float, delta: float) -> void:
	if not is_instance_valid(_pupil):
		return
	var target := Vector3(
		_pupil_base_scale.x * multiplier,
		_pupil_base_scale.y * multiplier,
		_pupil_base_scale.z
	)
	_pupil.scale = _pupil.scale.lerp(target, clampf(14.0 * delta, 0.0, 1.0))


func _rotate_gun_toward(world_pos: Vector3, delta: float) -> void:
	if not is_instance_valid(_eye_gun):
		return

	var local_target := to_local(world_pos)
	var dir := (local_target - _eye_gun.position).normalized()
	if dir.length_squared() < 0.0001:
		return

	var target_yaw := atan2(-dir.x, -dir.z)
	var target_pitch := asin(clampf(dir.y, -1.0, 1.0))

	var max_rad := deg_to_rad(max_tilt_angle_deg)
	target_yaw = clampf(target_yaw, _gun_base_rotation.y - max_rad, _gun_base_rotation.y + max_rad)
	target_pitch = clampf(target_pitch, _gun_base_rotation.x - max_rad, _gun_base_rotation.x + max_rad)

	var weight := clampf(turn_speed * delta, 0.0, 1.0)
	_eye_gun.rotation.y = lerp_angle(_eye_gun.rotation.y, target_yaw, weight)
	_eye_gun.rotation.x = lerp_angle(_eye_gun.rotation.x, target_pitch, weight)


func _update_idle_scan(delta: float) -> void:
	if not is_instance_valid(_eye_gun):
		return
	var sweep := deg_to_rad(idle_scan_angle_deg)
	var target_yaw := _gun_base_rotation.y + sin(_time * idle_scan_speed) * sweep
	var target_pitch := _gun_base_rotation.x + cos(_time * idle_scan_speed * 0.7) * (sweep * 0.5)
	var weight := clampf(turn_speed * delta, 0.0, 1.0)
	_eye_gun.rotation.y = lerp_angle(_eye_gun.rotation.y, target_yaw, weight)
	_eye_gun.rotation.x = lerp_angle(_eye_gun.rotation.x, target_pitch, weight)


func _apply_materials_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_inst := node as MeshInstance3D
		if mesh_inst.mesh:
			for i in range(mesh_inst.mesh.get_surface_count()):
				var mat := mesh_inst.mesh.surface_get_material(i)
				var mat_name := mat.resource_name if mat else ""
				if mat_name.is_empty():
					continue
				for folder in ["eye", "eye_gun", "pupil"]:
					var tres_path := "res://materials/%s/%s.tres" % [folder, mat_name]
					if ResourceLoader.exists(tres_path):
						mesh_inst.set_surface_override_material(i, load(tres_path))
						break

	for child in node.get_children():
		_apply_materials_recursive(child)
