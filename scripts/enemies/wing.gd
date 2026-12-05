class_name WingVisual
extends Node3D

@export_group("Wing Thrusters & Bank")
@export var idle_exhaust_color: Color = Color("#661124")
@export var boost_exhaust_color: Color = Color("#ff2a55")

@export var max_roll_bank_deg: float = 34.0
@export var max_pitch_tilt_deg: float = 12.0
@export var max_turn_rate_deg: float = 65.0

var _exhaust_mats: Array[StandardMaterial3D] = []
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _smooth_fwd: Vector3 = Vector3.ZERO
var _throttle: float = 0.0
var align_to_velocity: bool = false
var _bank_roll: float = 0.0
var _pitch_tilt: float = 0.0
var _roll_override: float = 0.0
var _hum_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0
var _bank_boost: float = 0.0


func _ready() -> void:
	_collect_exhaust_materials(self)
	if is_instance_valid(SFX):
		var stream := SFX.get_stream("wing_hum")
		if stream != null:
			_base_pitch = randf_range(0.96, 1.04)
			_hum_player = AudioStreamPlayer.new()
			_hum_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
			_hum_player.stream = stream
			_hum_player.pitch_scale = _base_pitch
			_hum_player.volume_db = -13.0
			add_child(_hum_player)
			_hum_player.play(randf())


func _collect_exhaust_materials(node: Node) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		for s in range(mi.mesh.get_surface_count() if mi.mesh != null else 0):
			var orig := mi.mesh.surface_get_material(s)
			var mat_name := orig.resource_name.to_lower() if orig != null else ""
			if "exhaust" in mat_name or "thruster" in mat_name:
				var base := orig if orig is StandardMaterial3D else StandardMaterial3D.new()
				var dup := base.duplicate() as StandardMaterial3D
				dup.albedo_color = idle_exhaust_color
				dup.emission_enabled = true
				dup.emission = boost_exhaust_color
				dup.emission_energy_multiplier = 0.6
				mi.set_surface_override_material(s, dup)
				_exhaust_mats.append(dup)
	for child in node.get_children():
		_collect_exhaust_materials(child)


func _process(delta: float) -> void:
	if delta <= 0.0:
		return

	var local_vel := Vector3.ZERO
	var speed_norm := 0.0
	if _has_prev_pos:
		var scale_x := maxf(global_transform.basis.get_scale().x, 0.001)
		var world_vel := (global_position - _prev_pos) / delta
		speed_norm = world_vel.length() / scale_x
		if align_to_velocity and world_vel.length_squared() > 0.0004:
			var raw_fwd := world_vel.normalized()
			if absf(raw_fwd.dot(Vector3.UP)) < 0.995:
				var target_basis := Transform3D().looking_at(raw_fwd, Vector3.UP).basis
				var cur_rot := global_transform.basis.orthonormalized()
				var angle_diff := cur_rot.get_rotation_quaternion().angle_to(target_basis.get_rotation_quaternion())
				var max_step := deg_to_rad(max_turn_rate_deg) * delta
				var weight := 1.0 if angle_diff <= 0.0001 else minf(1.0, max_step / angle_diff)
				var s := scale
				global_transform.basis = cur_rot.slerp(target_basis, weight)
				scale = s
		local_vel = (global_transform.basis.orthonormalized().inverse() * world_vel) / scale_x
	_prev_pos = global_position
	_has_prev_pos = true

	var target_throttle := clampf((speed_norm - 2.0) / 18.0, 0.0, 1.0)
	_throttle = lerpf(_throttle, target_throttle, clampf(delta * 9.0, 0.0, 1.0))

	for mat in _exhaust_mats:
		if is_instance_valid(mat):
			mat.albedo_color = idle_exhaust_color.lerp(boost_exhaust_color, _throttle)
			mat.emission_energy_multiplier = lerpf(0.6, 3.6, _throttle)

	var target_roll := clampf(-local_vel.x * 0.028, -1.0, 1.0) * deg_to_rad(max_roll_bank_deg)
	var target_pitch := clampf(local_vel.y * 0.015, -1.0, 1.0) * deg_to_rad(max_pitch_tilt_deg)
	_bank_roll = lerpf(_bank_roll, target_roll, clampf(delta * 8.5, 0.0, 1.0))
	_pitch_tilt = lerpf(_pitch_tilt, target_pitch, clampf(delta * 8.5, 0.0, 1.0))

	for child in get_children():
		if child is Node3D and child.name != "Muzzle":
			var c3d := child as Node3D
			c3d.rotation.x = _pitch_tilt
			c3d.rotation.z = _bank_roll + _roll_override

	_bank_boost = move_toward(_bank_boost, 0.0, delta * 2.0)
	if is_instance_valid(_hum_player):
		if not _hum_player.playing:
			_hum_player.play(randf())
		var energy := clampf(_throttle + _bank_boost * 0.4, 0.0, 1.3)
		var target_audio_pitch := _base_pitch * lerpf(0.90, 1.24, energy)
		var target_vol := lerpf(-13.0, -6.5, energy)
		_hum_player.pitch_scale = lerpf(_hum_player.pitch_scale, target_audio_pitch, clampf(delta * 7.0, 0.0, 1.0))
		_hum_player.volume_db = lerpf(_hum_player.volume_db, target_vol, clampf(delta * 7.0, 0.0, 1.0))


## Agile swept-wing bank / snap-roll gesture for intro & evasion
func wing_bank(roll_sign: float = 1.0, full_barrel: bool = false) -> void:
	_throttle = 1.0
	_bank_boost = 1.0
	var tw := create_tween()
	if full_barrel:
		tw.tween_property(self, "_roll_override", TAU * roll_sign, 0.55).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tw.tween_callback(func() -> void: _roll_override = 0.0)
	else:
		tw.tween_property(self, "_roll_override", deg_to_rad(max_roll_bank_deg * 1.2 * roll_sign), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(self, "_roll_override", 0.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
