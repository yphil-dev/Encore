class_name EyeVisual
extends Node3D

@export_group("Eye Exhaust")
@export var idle_trail_color: Color = Color(0.15, 1.45, 2.2, 0.95)
@export var boost_trail_color: Color = Color(2.4, 0.9, 0.1, 1.0)

@export_group("Eye Focus")
@export var auto_focus: bool = true
@export var focus_distance: float = 35.0
@export var release_distance: float = 50.0
@export var pupil_max_z: float = -1.6   # 0° rotation = pupil at max forward position
@export var pupil_min_z: float = -1.32  # 360° rotation = pupil at min retracted position

@onready var _eye_gun: Node3D = get_node_or_null("EyeGun")
@onready var _pupil: Node3D = get_node_or_null("EyeGun/Pupil")
@onready var _exhaust_blades: Node3D = get_node_or_null("ExhaustBlades")

var _focus_target: Node3D = null
var _focus_tween: Tween = null
var _gun_zero_rotation_z: float = 0.0
var _lens_angle: float = 0.0 # Strictly bounded [0.0 .. TAU] (0° to 360°)
var _is_focused: bool = false
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _heat: float = 0.0
var _blade_mat: StandardMaterial3D = null


func _ready() -> void:
	if is_instance_valid(_eye_gun):
		_gun_zero_rotation_z = _eye_gun.rotation.z
	_set_lens_angle(0.0)
	if is_instance_valid(_exhaust_blades):
		_blade_mat = StandardMaterial3D.new()
		_blade_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_blade_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_blade_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_blade_mat.albedo_color = Color(0.0, 0.85, 1.0, 1.0)

		var grad := Gradient.new()
		grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 1.0), Color(1.0, 1.0, 1.0, 0.0)])
		var grad_tex := GradientTexture2D.new()
		grad_tex.gradient = grad
		grad_tex.fill_from = Vector2(0.0, 0.0)
		grad_tex.fill_to = Vector2(1.0, 0.0)
		_blade_mat.albedo_texture = grad_tex

		for child in _exhaust_blades.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).material_override = _blade_mat

	if _is_focused:
		eye_focus(true)


func _process(delta: float) -> void:
	if is_instance_valid(_blade_mat) and delta > 0.0:
		if _has_prev_pos:
			var scale_x := maxf(global_transform.basis.get_scale().x, 0.001)
			var spd := (global_position.distance_to(_prev_pos) / delta) / scale_x
			var target_heat := clampf((spd - 3.5) / 14.0, 0.0, 1.0)
			_heat = lerpf(_heat, target_heat, clampf(delta * 10.0, 0.0, 1.0))
			var col_idle := Color(0.0, 0.85, 1.0, 1.0) if idle_trail_color == Color(0, 0, 0, 1) else idle_trail_color
			var col_boost := Color(1.0, 0.45, 0.0, 1.0) if boost_trail_color == Color(0, 0, 0, 1) else boost_trail_color
			_blade_mat.albedo_color = col_idle.lerp(col_boost, _heat)

		_prev_pos = global_position
		_has_prev_pos = true

	if not auto_focus:
		return
	if not is_instance_valid(_focus_target):
		var scene := get_tree().current_scene
		if is_instance_valid(scene):
			_focus_target = scene.get_node_or_null("PlayerShip") as Node3D
	if not is_instance_valid(_focus_target):
		if _is_focused:
			eye_focus(false)
		return

	var distance := global_position.distance_to(_focus_target.global_position)
	if not _is_focused and distance <= focus_distance:
		eye_focus(true, distance)
	elif _is_focused and distance >= maxf(release_distance, focus_distance):
		eye_focus(false, distance)


func _set_lens_angle(angle_rad: float) -> void:
	# Hard mechanical stops: 0° (0.0) = pupil max, 360° (TAU) = pupil min
	_lens_angle = clampf(angle_rad, 0.0, TAU)
	var ratio := _lens_angle / TAU
	if is_instance_valid(_eye_gun):
		_eye_gun.rotation.z = _gun_zero_rotation_z + _lens_angle
	if is_instance_valid(_pupil):
		_pupil.position.z = lerpf(pupil_max_z, pupil_min_z, ratio)


## Focuses the lens to a target angle inside [10°..360°] (or back to 0° when enabled=false).
## Supports small/big sweeps and fast/slow speeds while keeping pupil locked 1:1 to ring rotation.
func eye_focus(enabled: bool = true, target_distance: float = 65.0, custom_deg: float = -1.0, speed_mult: float = 1.0) -> void:
	_is_focused = enabled
	if not is_node_ready() or not is_instance_valid(_eye_gun) or not is_instance_valid(_pupil):
		return
	if is_instance_valid(_focus_tween):
		_focus_tween.kill()

	var target_angle := 0.0
	if enabled:
		if custom_deg >= 0.0:
			target_angle = deg_to_rad(clampf(custom_deg, 10.0, 360.0))
		else:
			# Close targets -> big focus near 360°; far targets -> smaller focus turn (at least 15°)
			var close_t := 1.0 - clampf((target_distance - 20.0) / 100.0, 0.0, 1.0)
			var deg := lerpf(25.0, 360.0, close_t)
			# Ensure at least a 12° micro-focus step if already near that angle
			if absf(deg_to_rad(deg) - _lens_angle) < deg_to_rad(12.0):
				deg = clampf(deg + (45.0 if deg < 300.0 else -65.0), 10.0, 360.0)
			target_angle = deg_to_rad(deg)

	var travel_frac := absf(target_angle - _lens_angle) / TAU
	# Duration scales naturally with how far the ring turns (small turn = fast, full 360° = ~0.65s)
	var duration := clampf(lerpf(0.14, 0.68, travel_frac) / maxf(speed_mult, 0.25), 0.10, 0.95)
	var start_angle := _lens_angle

	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		_set_lens_angle(lerpf(start_angle, target_angle, t))
	, 0.0, 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func set_focused(enabled: bool) -> void:
	eye_focus(enabled)


func set_focus_target(target: Node3D) -> void:
	_focus_target = target
