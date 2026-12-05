class_name QuadVisual
extends Node3D

@export_group("Quadcopters & Rotors")
@export var idle_rotor_rpm: float = 20.0
@export var boost_rotor_rpm: float = 48.0
@export var max_pitch_tilt_deg: float = 16.0
@export var max_roll_tilt_deg: float = 20.0
@export var hover_bob_amplitude: float = 0.06
@export var hover_bob_speed: float = 3.6
@export var lock_yaw_in_intro: bool = false

var _rotors: Array[Node3D] = []
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _throttle: float = 0.0
var _bob_phase: float = 0.0
var _tilt_pitch: float = 0.0
var _tilt_roll: float = 0.0
var _scan_roll: float = 0.0
var _wind_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0
var _swoosh_boost: float = 0.0


func _ready() -> void:
	_collect_rotors(self)
	_bob_phase = randf() * TAU
	_init_quad_audio()


func _init_quad_audio() -> void:
	if not is_instance_valid(SFX):
		push_warning("QuadVisual: SFX autoload not found")
		return
	var stream := SFX.get_stream("quad_wind")
	if stream == null:
		push_warning("QuadVisual: 'quad_wind' stream missing in SFX")
		return

	_base_pitch = randf_range(0.92, 1.08)
	_wind_player = AudioStreamPlayer.new()
	# Fallback to Master if SFX bus isn't configured in default_bus_layout.tres
	_wind_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
	_wind_player.stream = stream
	_wind_player.pitch_scale = _base_pitch
	_wind_player.volume_db = -12.0
	add_child(_wind_player)
	_wind_player.play(randf())


func _collect_rotors(node: Node) -> void:
	if node != self and node is Node3D:
		var lower := node.name.to_lower()
		if "prop" in lower or "rotor" in lower or "blade" in lower or "fan" in lower:
			_rotors.append(node as Node3D)
			return
	for child in node.get_children():
		_collect_rotors(child)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	if lock_yaw_in_intro:
		global_rotation = Vector3.ZERO

	var local_vel := Vector3.ZERO
	var speed_norm := 0.0
	if _has_prev_pos:
		var scale_x := maxf(global_transform.basis.get_scale().x, 0.001)
		var world_vel := (global_position - _prev_pos) / delta
		speed_norm = world_vel.length() / scale_x
		local_vel = (global_transform.basis.orthonormalized().inverse() * world_vel) / scale_x
	_prev_pos = global_position
	_has_prev_pos = true

	var target_throttle := clampf((speed_norm - 1.5) / 16.0, 0.0, 1.0)
	_throttle = lerpf(_throttle, target_throttle, clampf(delta * 8.0, 0.0, 1.0))

	# Quadcopter aerodynamic tilt: pitch nose down into forward motion, roll into strafe
	var target_pitch := clampf(local_vel.z * 0.018, -1.0, 1.0) * deg_to_rad(max_pitch_tilt_deg)
	var target_roll := clampf(-local_vel.x * 0.022, -1.0, 1.0) * deg_to_rad(max_roll_tilt_deg)
	_tilt_pitch = lerpf(_tilt_pitch, target_pitch, clampf(delta * 9.0, 0.0, 1.0))
	_tilt_roll = lerpf(_tilt_roll, target_roll, clampf(delta * 9.0, 0.0, 1.0))

	_bob_phase = fmod(_bob_phase + delta * hover_bob_speed, TAU)
	var bob_offset := sin(_bob_phase) * hover_bob_amplitude * (1.0 - _throttle * 0.7)

	for child in get_children():
		if child is Node3D and child.name != "Muzzle":
			var c3d := child as Node3D
			c3d.rotation.x = _tilt_pitch
			c3d.rotation.z = _tilt_roll + _scan_roll
			c3d.position.y = bob_offset

	_swoosh_boost = move_toward(_swoosh_boost, 0.0, delta * 2.4)
	if is_instance_valid(_wind_player):
		if not _wind_player.playing:
			_wind_player.play(randf())
		var energy := clampf(_throttle + _swoosh_boost * 0.45, 0.0, 1.3)
		var target_audio_pitch := _base_pitch * lerpf(0.84, 1.28, energy)
		var target_vol := lerpf(-12.0, -4.0, energy)
		_wind_player.pitch_scale = lerpf(_wind_player.pitch_scale, target_audio_pitch, clampf(delta * 8.0, 0.0, 1.0))
		_wind_player.volume_db = lerpf(_wind_player.volume_db, target_vol, clampf(delta * 8.0, 0.0, 1.0))


func quad_scan(bank_sign: float = 1.0) -> void:
	_throttle = maxf(_throttle, 0.65)
	_swoosh_boost = 1.0
	var tw := create_tween()
	tw.tween_property(self, "_scan_roll", deg_to_rad(max_roll_tilt_deg * 1.15 * bank_sign), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "_scan_roll", 0.0, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
