class_name ExhaustVisual
extends Node3D

@export_group("Exhaust Color")
@export var idle_color: Color = Color(0.0, 0.85, 1.0, 0.72)
@export var boost_color: Color = Color(1.0, 0.45, 0.0, 0.92)
@export var idle_emission: float = 1.8
@export var boost_emission: float = 5.5

@export_group("Exhaust Response")
@export var active_speed: float = 3.5
@export var full_speed: float = 17.5
@export var response: float = 10.0
@export var idle_length_scale: float = 0.65
@export var boost_length_scale: float = 1.55
@export var idle_width_scale: float = 0.82
@export var boost_width_scale: float = 1.08

@onready var _flame: MeshInstance3D = get_node_or_null("Flame") as MeshInstance3D

var current_speed: float = 0.0
var intensity: float = 0.0
var external_boost: float = 0.0
var use_manual_speed: bool = false

var _material: StandardMaterial3D = null
var _fade_texture: GradientTexture2D = null
var _base_flame_position: Vector3 = Vector3.ZERO
var _base_flame_scale: Vector3 = Vector3.ONE

var _previous_position: Vector3 = Vector3.ZERO
var _has_previous_position: bool = false


func _ready() -> void:
	if not is_instance_valid(_flame):
		return
	_base_flame_position = _flame.position
	_base_flame_scale = _flame.scale
	var source_material := _flame.get_active_material(0)
	if source_material is StandardMaterial3D:
		_material = source_material.duplicate() as StandardMaterial3D
	else:
		_material = StandardMaterial3D.new()

	_fade_texture = _build_fade_texture()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.albedo_texture = _fade_texture
	_material.emission_enabled = true
	_material.emission_texture = _fade_texture
	_flame.material_override = _material
	_update_visual()


func _process(delta: float) -> void:
	if delta <= 0.0:
		return
	if use_manual_speed:
		var speed_range: float = maxf(full_speed - active_speed, 0.001)
		var target_intensity: float = clampf(((current_speed - active_speed) / speed_range) + external_boost, 0.0, 1.35)
		intensity = lerpf(intensity, target_intensity, clampf(delta * response, 0.0, 1.0))
	elif _has_previous_position:
		var scale_x: float = maxf(global_transform.basis.get_scale().x, 0.001)
		current_speed = (global_position.distance_to(_previous_position) / delta) / scale_x
		var speed_range: float = maxf(full_speed - active_speed, 0.001)
		var target_intensity: float = clampf(((current_speed - active_speed) / speed_range) + external_boost, 0.0, 1.35)
		intensity = lerpf(intensity, target_intensity, clampf(delta * response, 0.0, 1.0))
	_previous_position = global_position
	_has_previous_position = true
	_update_visual()


func set_manual_thrust_speed(speed_value: float) -> void:
	use_manual_speed = true
	current_speed = maxf(speed_value, 0.0)


func set_thruster_boost(boost: float) -> void:
	external_boost = clampf(boost, -0.5, 1.0)


func _update_visual() -> void:
	if not is_instance_valid(_flame) or not is_instance_valid(_material):
		return
	var color_t := clampf(intensity, 0.0, 1.0)
	var color: Color = idle_color.lerp(boost_color, color_t)
	_material.albedo_color = color
	_material.emission = Color(color.r, color.g, color.b, 1.0)
	_material.emission_energy_multiplier = lerpf(idle_emission, boost_emission, intensity)

	var length_scale: float = lerpf(idle_length_scale, boost_length_scale, intensity)
	var width_scale: float = lerpf(idle_width_scale, boost_width_scale, intensity)
	_flame.scale = Vector3(
		_base_flame_scale.x * width_scale,
		_base_flame_scale.y * length_scale,
		_base_flame_scale.z * width_scale
	)
	_flame.position = Vector3(
		_base_flame_position.x,
		_base_flame_position.y,
		_base_flame_position.z * length_scale
	)


func _build_fade_texture() -> GradientTexture2D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([
		Color(0.0, 0.0, 0.0, 0.0),
		Color(0.65, 0.65, 0.65, 0.65),
		Color(1.0, 1.0, 1.0, 1.0),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 16
	tex.height = 128
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(0.0, 1.0)
	return tex
