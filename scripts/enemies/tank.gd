class_name TankVisual
extends Node3D

@export_group("Tank Thruster & Cannon")
@export var idle_glow_color: Color = Color("#3a0d14")
@export var charge_glow_color: Color = Color("#ff4400")

var _center_muzzle_mat: StandardMaterial3D = null
var _charge_tween: Tween = null
var _is_charging: bool = false
var _rumble_player: AudioStreamPlayer = null
var _base_pitch: float = 1.0
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos: bool = false
var _move_energy: float = 0.0


func _ready() -> void:
	_find_center_muzzle_material(self)
	if is_instance_valid(SFX):
		var stream := SFX.get_stream("tank_rumble")
		if stream != null:
			_base_pitch = randf_range(0.95, 1.05)
			_rumble_player = AudioStreamPlayer.new()
			_rumble_player.bus = &"SFX" if AudioServer.get_bus_index(&"SFX") != -1 else &"Master"
			_rumble_player.stream = stream
			_rumble_player.pitch_scale = _base_pitch
			_rumble_player.volume_db = -10.0
			add_child(_rumble_player)
			_rumble_player.play(randf())


func _process(delta: float) -> void:
	if delta <= 0.0 or not is_instance_valid(_rumble_player):
		return
	var speed := (global_position - _prev_pos).length() / delta if _has_prev_pos else 0.0
	_prev_pos = global_position
	_has_prev_pos = true

	var target_energy := clampf((speed - 0.5) / 14.0, 0.0, 1.0)
	_move_energy = lerpf(_move_energy, target_energy, clampf(delta * 5.0, 0.0, 1.0))

	if not _rumble_player.playing:
		_rumble_player.play(randf())
	var charge_spool := 0.18 if _is_charging else 0.0
	var target_pitch := _base_pitch * lerpf(0.92, 1.15, _move_energy + charge_spool)
	var target_vol := lerpf(-10.0, -4.5, _move_energy + charge_spool)
	_rumble_player.pitch_scale = lerpf(_rumble_player.pitch_scale, target_pitch, clampf(delta * 6.0, 0.0, 1.0))
	_rumble_player.volume_db = lerpf(_rumble_player.volume_db, target_vol, clampf(delta * 6.0, 0.0, 1.0))


func _find_center_muzzle_material(node: Node) -> void:
	if node is MeshInstance3D and node.name == "Cylinder_004":
		var mi := node as MeshInstance3D
		for s in range(mi.mesh.get_surface_count() if mi.mesh != null else 0):
			var orig := mi.mesh.surface_get_material(s)
			if orig != null and "muzzle" in orig.resource_name.to_lower():
				var dup := orig.duplicate() as StandardMaterial3D
				if dup != null:
					dup.albedo_color = idle_glow_color
					dup.emission_enabled = true
					dup.emission = charge_glow_color
					dup.emission_energy_multiplier = 0.0
					mi.set_surface_override_material(s, dup)
					_center_muzzle_mat = dup
				return
	for child in node.get_children():
		_find_center_muzzle_material(child)


## Heavy avionic spool-up & muzzle glow pulse on the center missile cannon
func charge_cannon(duration: float = 1.2) -> void:
	if is_instance_valid(_charge_tween):
		_charge_tween.kill()
	_is_charging = true

	_charge_tween = create_tween()
	_charge_tween.tween_method(func(t: float) -> void:
		if is_instance_valid(_center_muzzle_mat):
			var pulse := 0.5 + 0.5 * sin(t * TAU * 8.0)
			_center_muzzle_mat.albedo_color = idle_glow_color.lerp(charge_glow_color, t * (0.4 + 0.6 * pulse))
			_center_muzzle_mat.emission_energy_multiplier = t * (1.5 + 3.5 * pulse)
	, 0.0, 1.0, maxf(duration, 0.1))
	_charge_tween.tween_callback(func() -> void:
		_is_charging = false
		if is_instance_valid(_center_muzzle_mat):
			_center_muzzle_mat.albedo_color = idle_glow_color
			_center_muzzle_mat.emission_energy_multiplier = 0.0
	)
