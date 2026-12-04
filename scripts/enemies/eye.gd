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
var _prev_spd: float = 0.0
var _heat: float = 0.0
var _blade_mat: StandardMaterial3D = null
var _hum_player: AudioStreamPlayer = null
var _whir_player: AudioStreamPlayer = null
var _was_moving: bool = false


func _ready() -> void:
	if is_instance_valid(_eye_gun):
		_gun_zero_rotation_z = _eye_gun.rotation.z
	_set_lens_angle(0.0)
	_init_eye_audio()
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
			_update_eye_motor_audio(spd, delta)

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

	var delta_angle := target_angle - _lens_angle
	var travel_frac := absf(delta_angle) / TAU
	# Duration scales naturally with how far the ring turns (small turn = fast, full 360° = ~0.68s)
	var duration := clampf(lerpf(0.14, 0.68, travel_frac) / maxf(speed_mult, 0.25), 0.10, 0.95)
	var start_angle := _lens_angle

	# Average angular speed (rad/s) determines initial motor RPM (no start/stop clicks on lens whir)
	var avg_ang_speed := absf(delta_angle) / maxf(duration, 0.01)
	if travel_frac > 0.02 and is_inside_tree():
		if is_instance_valid(_whir_player) and _whir_player.stream != null:
			var init_rpm := clampf((avg_ang_speed - 1.5) / 14.0, 0.0, 1.0)
			_whir_player.pitch_scale = lerpf(0.72, 1.45, init_rpm)
			_whir_player.volume_db = lerpf(-18.0, -9.0, init_rpm)
			_whir_player.play()

	_focus_tween = create_tween()
	_focus_tween.tween_method(func(t: float) -> void:
		var prev_angle := _lens_angle
		_set_lens_angle(lerpf(start_angle, target_angle, t))
		if is_instance_valid(_whir_player) and _whir_player.playing:
			var dt := maxf(get_process_delta_time(), 0.001)
			var inst_ang_speed := absf(_lens_angle - prev_angle) / dt
			var rpm := clampf((inst_ang_speed - 1.0) / 18.0, 0.0, 1.0)
			_whir_player.pitch_scale = lerpf(0.68, 1.55, rpm)
			_whir_player.volume_db = lerpf(-20.0, -8.5, rpm)
	, 0.0, 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_focus_tween.tween_callback(func() -> void:
		if is_instance_valid(_whir_player) and _whir_player.playing:
			_whir_player.stop()
	)


func _init_eye_audio() -> void:
	if not is_instance_valid(SFX):
		return
	var hum_stream := SFX.get_stream("eye_hum")
	if hum_stream != null:
		_hum_player = AudioStreamPlayer.new()
		_hum_player.bus = &"SFX"
		_hum_player.stream = hum_stream
		_hum_player.volume_db = -32.0
		add_child(_hum_player)
		_hum_player.play()

	var whir_stream := SFX.get_stream("eye_lens_whir")
	if whir_stream != null:
		_whir_player = AudioStreamPlayer.new()
		_whir_player.bus = &"SFX"
		_whir_player.stream = whir_stream
		_whir_player.volume_db = -14.0
		add_child(_whir_player)


func _update_eye_motor_audio(normalized_speed: float, delta: float) -> void:
	var is_moving := normalized_speed > 2.2
	if is_moving != _was_moving:
		_was_moving = is_moving
		if is_inside_tree():
			# Use the peak speed of the impulse (current speed on start, previous speed on stop)
			var ref_spd := normalized_speed if is_moving else _prev_spd
			var spd_t := clampf((ref_spd - 2.0) / 16.0, 0.0, 1.0)
			var click_vol := lerpf(-16.0, -6.5, spd_t)
			var click_stream := SFX.get_stream("eye_click")
			if click_stream != null:
				var p := AudioStreamPlayer.new()
				p.bus = &"SFX"
				p.stream = click_stream
				p.pitch_scale = lerpf(0.78, 1.38, spd_t)
				p.volume_db = click_vol
				add_child(p)
				p.play()
				p.finished.connect(p.queue_free)
	_prev_spd = normalized_speed

	if not is_instance_valid(_hum_player):
		return
	if not _hum_player.playing:
		_hum_player.play()
	var target_pitch := lerpf(0.85, 1.55, _heat)
	var target_vol := lerpf(-26.0, -11.0, _heat)
	_hum_player.pitch_scale = lerpf(_hum_player.pitch_scale, target_pitch, clampf(delta * 10.0, 0.0, 1.0))
	_hum_player.volume_db = lerpf(_hum_player.volume_db, target_vol, clampf(delta * 10.0, 0.0, 1.0))


func set_focused(enabled: bool) -> void:
	eye_focus(enabled)


func set_focus_target(target: Node3D) -> void:
	_focus_target = target
