class_name TankVisual
extends Node3D

@export_group("Tank Thruster & Cannon")
@export var idle_glow_color: Color = Color("#3a0d14")
@export var charge_glow_color: Color = Color("#ff4400")

var _center_muzzle_mat: StandardMaterial3D = null
var _charge_tween: Tween = null
var _is_charging: bool = false


func _ready() -> void:
	_find_center_muzzle_material(self)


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


## Heavy hydraulic/capacitor charge-up pulse on the center missile cannon (used in intro & combat)
func charge_cannon(duration: float = 1.2) -> void:
	if is_instance_valid(_charge_tween):
		_charge_tween.kill()
	_is_charging = true
	if is_inside_tree() and is_instance_valid(SFX):
		SFX.play("hull_hit", -12.0, -0.35)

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
