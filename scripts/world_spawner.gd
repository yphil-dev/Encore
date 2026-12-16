extends Node3D

signal octopus_liberated

const OCTOPUS_SCENE := preload("res://scenes/octopus.tscn")

const EXO_TARGET_SCRIPT := preload("res://scripts/exo_target.gd")
const EXO_METABALL_SHADER := preload("res://shaders/exo_metaballs.gdshader")
const EXO_CAGE_SCENE := preload("res://models/exos/Exo1.glb")
const EXO_CAGE_FACE_MATERIAL := preload("res://materials/exo_cage_faces.tres")

const EXO_WIRE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;

uniform vec4 base_wire_color : source_color = vec4(0.03, 0.28, 0.42, 1.0);
uniform vec4 pulse_color : source_color = vec4(0.28, 0.85, 1.0, 1.0);
uniform vec4 void_fog_color : source_color = vec4(0.01, 0.04, 0.06, 1.0);
uniform float base_energy : hint_range(0.1, 3.0) = 0.35;
uniform float pulse_energy : hint_range(0.5, 8.0) = 2.4;
uniform float pulse_speed : hint_range(0.5, 8.0) = 1.9;
uniform float wave_frequency : hint_range(1.0, 15.0) = 3.5;
uniform float fog_near : hint_range(5.0, 80.0) = 45.0;
uniform float fog_far : hint_range(60.0, 360.0) = 260.0;
instance uniform float phase_offset = 0.0;
instance uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;

varying vec3 local_pos;
varying float cam_dist;

void vertex() {
	local_pos = VERTEX;
	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	cam_dist = distance(CAMERA_POSITION_WORLD, world_pos);
}

void fragment() {
	float coord = local_pos.y * 0.7 + local_pos.x * 0.5 + local_pos.z * 0.4;
	float wave = sin(coord * wave_frequency - TIME * pulse_speed + phase_offset);
	float pulse = pow(max(0.0, wave), 9.0);

	vec3 wire_col = mix(base_wire_color.rgb * base_energy, pulse_color.rgb * pulse_energy, pulse);

	// Distance depth cue: far cages stay readable while close ones burn brightest
	float fog_factor = smoothstep(fog_near, fog_far, cam_dist);
	vec3 final_color = mix(wire_col, void_fog_color.rgb, fog_factor * 0.45);
	ALBEDO = mix(final_color, vec3(2.4, 2.8, 3.0), hit_flash);
	ALPHA = 1.0;
}
"""

const CORE_ORB_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;

uniform vec4 core_color : source_color = vec4(1.0, 0.94, 0.82, 1.0);
uniform vec4 halo_color : source_color = vec4(1.0, 0.24, 0.05, 1.0);
uniform float glow_intensity : hint_range(1.0, 12.0) = 3.8;
uniform float pulse_rate : hint_range(0.0, 8.0) = 2.4;
uniform float fog_near : hint_range(5.0, 80.0) = 45.0;
uniform float fog_far : hint_range(60.0, 360.0) = 260.0;
instance uniform float phase_offset = 0.0;
instance uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;

varying float cam_dist;

void vertex() {
	cam_dist = distance(CAMERA_POSITION_WORLD, NODE_POSITION_WORLD);

	// Pure camera-aligned billboard ignoring parent Exo spin
	vec3 world_center = NODE_POSITION_WORLD;
	float scale_x = length(MODEL_MATRIX[0].xyz);
	float scale_y = length(MODEL_MATRIX[1].xyz);
	vec3 cam_right = INV_VIEW_MATRIX[0].xyz;
	vec3 cam_up = INV_VIEW_MATRIX[1].xyz;
	vec3 world_pos = world_center + cam_right * VERTEX.x * scale_x + cam_up * VERTEX.y * scale_y;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world_pos, 1.0);
}

void fragment() {
	vec2 centered_uv = (UV - vec2(0.5)) * 2.0;
	float dist = length(centered_uv);
	if (dist > 1.0) {
		discard;
	}
	float breathe = 0.88 + 0.12 * sin(TIME * pulse_rate + phase_offset);
	float halo = pow(clamp(1.0 - dist, 0.0, 1.0), 1.8) * breathe;
	float hot_core = pow(clamp(1.0 - dist * 1.45, 0.0, 1.0), 2.4);

	// Close orbs burn bright; far orbs keep a strong beacon glow so distant Exos remain easy to spot
	float depth_dim = mix(1.0, 0.65, smoothstep(fog_near, fog_far, cam_dist));
	ALBEDO = mix(halo_color.rgb, core_color.rgb, hot_core) * glow_intensity * depth_dim + vec3(hit_flash * 1.2);
	ALPHA = halo * mix(1.0, 0.78, smoothstep(fog_near, fog_far, cam_dist)) * (1.0 + hit_flash * 0.18);
}
"""

@export var exo_count: int = 35
@export var area_radius: float = 125.0

var _rng := RandomNumberGenerator.new()
var _exos: Array[Dictionary] = []

var _bonus_interval: float = 10.0
var _bonus_duration: float = 10.0
var _bonus_timer: float = 10.0
var _active_bonus: Bonus = null

var _exos_total: int = 20
var _exos_destroyed: int = 0

func _ready() -> void:
	var lvl: Dictionary = GameData.get_level_data()
	_rng.randomize()
	exo_count = int(lvl.get("exo_density", exo_count))
	_exos_total = exo_count
	_exos_destroyed = 0
	_spawn_exos()

	_bonus_interval = float(lvl.get("bonus_interval", 10.0))
	_bonus_duration = float(lvl.get("bonus_duration", 10.0))
	_bonus_timer = 3.0

	# All enemy squadrons now launch exclusively from GridPillar glowing ports in formation


func _process(delta: float) -> void:
	for i in range(_exos.size() - 1, -1, -1):
		var a: Dictionary = _exos[i]
		if not is_instance_valid(a["node"]):
			_exos.remove_at(i)
			continue
		var node: Area3D = a["node"]
		node.rotation += a["spin"] * delta
	if is_instance_valid(_active_bonus):
		return
	_bonus_timer -= delta

	if _bonus_timer <= 0.0:
		var player := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
		var chosen_type := Bonus.pick_bonus_for_level(GameData.current_level, player)

		if chosen_type.is_empty():
			_bonus_timer = _bonus_interval
			return

		var spawn_pos := Vector3(randf_range(-135.0, 135.0), 55.0, randf_range(-135.0, 135.0))
		if is_instance_valid(player):
			var fwd := -player.global_transform.basis.z.normalized()
			var right := player.global_transform.basis.x.normalized()
			spawn_pos = player.global_position + fwd * randf_range(55.0, 95.0) + right * randf_range(-38.0, 38.0)
			spawn_pos.x = clampf(spawn_pos.x, -145.0, 145.0)
			spawn_pos.y = clampf(spawn_pos.y, 18.0, 145.0)
			spawn_pos.z = clampf(spawn_pos.z, -145.0, 145.0)

		spawn_bonus(chosen_type, spawn_pos)
		_bonus_timer = _bonus_interval


func spawn_bonus(chosen_type: String, spawn_pos: Vector3) -> void:
	if is_instance_valid(_active_bonus):
		_active_bonus.queue_free()
	_active_bonus = Bonus.new()
	_active_bonus.bonus_type = chosen_type
	_active_bonus.lifetime = _bonus_duration
	_active_bonus.position = spawn_pos
	get_tree().current_scene.add_child(_active_bonus)
	# SFX.play(chosen_type, 2.0, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if OS.has_feature("release"):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_Y:
		spawn_squadron_by_name("eye")
		get_viewport().set_input_as_handled()


func spawn_squadron_by_name(target_name: String) -> void:
	var enemy_script: GDScript = load("res://scripts/enemy.gd")
	var enemy_scene: PackedScene = load("res://scenes/enemy.tscn")
	var cat_idx := -1
	var entry: Dictionary = {}
	for i in range(enemy_script.ENEMY_CATALOG.size()):
		if str(enemy_script.ENEMY_CATALOG[i].get("name", "")) == target_name:
			cat_idx = i
			entry = enemy_script.ENEMY_CATALOG[i]
			break
	if cat_idx < 0:
		return

	var player := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
	var center_pos := Vector3(0.0, 42.0, -75.0)
	var right_vec := Vector3.RIGHT
	var fwd_vec := Vector3.FORWARD
	if is_instance_valid(player):
		fwd_vec = -player.global_transform.basis.z.normalized()
		right_vec = player.global_transform.basis.x.normalized()
		center_pos = player.global_position + fwd_vec * 85.0

	var count: int = enemy_script.get_squad_count(entry)
	var offsets := [
		Vector2(-8.0, 2.5),
		Vector2(8.0, -2.5),
		Vector2(-16.0, -3.5),
		Vector2(16.0, 3.5),
		Vector2(0.0, 7.0),
	]
	var scene_path := str(entry.get("scene_path", ""))
	var spawn_scene: PackedScene = (load(scene_path) as PackedScene) if scene_path != "" else enemy_scene
	for i in range(count):
		var drone := spawn_scene.instantiate() as Node3D
		drone.set("debug_catalog_index", cat_idx)
		get_tree().current_scene.add_child(drone)
		var off: Vector2 = offsets[i % offsets.size()]
		var trail := float(i / 2) * -8.0
		var pos := center_pos + (right_vec * off.x) + (Vector3.UP * off.y) + (fwd_vec * trail)
		drone.global_position = Vector3(
			clampf(pos.x, -128.0, 128.0),
			clampf(pos.y, 14.0, 138.0),
			clampf(pos.z, -128.0, 128.0)
		)


func _random_air_pos(min_y: float = 8.0, max_y: float = 65.0) -> Vector3:
	if str(GameData.get_level_data().get("room_shape", "cube")) == "sphere":
		var dir := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector3.FORWARD
		return dir * _rng.randf_range(28.0, 125.0)
	return Vector3(
		_rng.randf_range(-area_radius, area_radius),
		_rng.randf_range(min_y, max_y),
		_rng.randf_range(-area_radius, area_radius)
	)


func _spawn_exos() -> void:
	var scene := get_tree().current_scene
	var wire_shader: Shader = scene.get_meta(&"_cached_exo_wire_shader") as Shader if scene.has_meta(&"_cached_exo_wire_shader") else null
	if wire_shader == null:
		wire_shader = Shader.new()
		wire_shader.code = EXO_WIRE_SHADER_CODE
		scene.set_meta(&"_cached_exo_wire_shader", wire_shader)

	var orb_shader: Shader = scene.get_meta(&"_cached_exo_orb_shader") as Shader if scene.has_meta(&"_cached_exo_orb_shader") else null
	if orb_shader == null:
		orb_shader = Shader.new()
		orb_shader.code = CORE_ORB_SHADER_CODE
		scene.set_meta(&"_cached_exo_orb_shader", orb_shader)

	var lvl_data: Dictionary = GameData.get_level_data()
	var exo_profile: Dictionary = GameData.get_exo_profile()
	var shared_wire_material := ShaderMaterial.new()
	shared_wire_material.shader = wire_shader
	shared_wire_material.set_shader_parameter(&"base_wire_color", exo_profile.get("base_wire_color", Color(0.03, 0.28, 0.42, 1.0)))
	shared_wire_material.set_shader_parameter(&"pulse_color", exo_profile.get("pulse_color", Color(0.28, 0.85, 1.0, 1.0)))
	shared_wire_material.set_shader_parameter(&"void_fog_color", exo_profile.get("void_fog_color", Color(0.01, 0.04, 0.06, 1.0)))

	var shared_orb_material := ShaderMaterial.new()
	shared_orb_material.shader = orb_shader
	shared_orb_material.set_shader_parameter(&"core_color", exo_profile.get("core_color", Color(1.0, 0.94, 0.82, 1.0)))
	shared_orb_material.set_shader_parameter(&"halo_color", exo_profile.get("halo_color", Color(1.0, 0.24, 0.05, 1.0)))

	var exo_hit_points := int(exo_profile.get("hit_points", 1))
	var total_to_spawn: int = int(lvl_data.get("exo_density", exo_count))
	_exos_total = total_to_spawn
	_exos_destroyed = 0

	var player_node := scene.get_node_or_null("PlayerShip") as Node3D
	var start_pos := player_node.global_position if is_instance_valid(player_node) else Vector3(0.0, 22.0, 0.0)
	var start_fwd := (-player_node.global_transform.basis.z).normalized() if is_instance_valid(player_node) else Vector3.FORWARD
	var start_right := start_fwd.cross(Vector3.UP).normalized()
	if start_right.length_squared() < 0.01:
		start_right = Vector3.RIGHT
	var start_up := start_right.cross(start_fwd).normalized()

	var front_guaranteed := mini(4, total_to_spawn)
	var placed_positions: Array[Vector3] = []
	var min_player_dist := 52.0
	var min_exo_spacing := 16.0

	for i in range(total_to_spawn):
		var exo := EXO_TARGET_SCRIPT.new() as Area3D
		exo.call("setup", self, exo_hit_points)
		exo.add_to_group("target")
		exo.add_to_group("exo")

		var chosen_pos := Vector3.ZERO
		for attempt in range(25):
			var candidate := Vector3.ZERO
			if i < front_guaranteed:
				# Well ahead in the player's opening sightline, never point-blank
				var dist_ahead := _rng.randf_range(62.0, 122.0)
				var spread_x := _rng.randf_range(-34.0, 34.0)
				var spread_y := _rng.randf_range(-12.0, 22.0)
				candidate = start_pos + start_fwd * dist_ahead + start_right * spread_x + start_up * spread_y
				candidate.x = clampf(candidate.x, -area_radius + 12.0, area_radius - 12.0)
				candidate.y = clampf(candidate.y, 10.0, 68.0)
				candidate.z = clampf(candidate.z, -area_radius + 12.0, area_radius - 12.0)
			else:
				candidate = _random_air_pos(10.0, 70.0)

			chosen_pos = candidate
			if candidate.distance_to(start_pos) < min_player_dist:
				continue

			var too_close := false
			for prev in placed_positions:
				if candidate.distance_to(prev) < min_exo_spacing:
					too_close = true
					break
			if not too_close:
				break

		placed_positions.append(chosen_pos)
		exo.position = chosen_pos

		var size := _rng.randf_range(2.2, 6.0)
		var phase := _rng.randf_range(0.0, TAU)

		# 1. Level-specific outer Exo visual.
		var hit_flash_materials: Array[ShaderMaterial] = []
		var hit_flash_instances: Array[GeometryInstance3D] = []
		var damage_heat_materials: Array[ShaderMaterial] = []
		var visual_type := str(exo_profile.get("visual_type", "model"))
		var visual_scale := float(exo_profile.get("visual_scale", 1.0))
		exo.set_meta(&"exo_destruction_type", str(exo_profile.get("destruction_type", "wire_shatter")))
		exo.set_meta(&"exo_visual_size", size * visual_scale)
		var outer_cage_radius := size * visual_scale * 2.45
		if visual_type == "metaballs_cube":
			var metaballs := _create_metaballs_cube(size, phase, exo_profile)
			exo.add_child(metaballs)
			outer_cage_radius = size * visual_scale * 0.72
			var metaballs_material := metaballs.material_override as ShaderMaterial
			hit_flash_materials.append(metaballs_material)
			if bool(exo_profile.get("damage_heat_enabled", false)):
				damage_heat_materials.append(metaballs_material)
		else:
			var exo_inst := EXO_CAGE_SCENE.instantiate() as Node3D
			exo_inst.position = Vector3.ZERO
			exo_inst.scale = Vector3.ONE * size
			for child in exo_inst.find_children("*", "MeshInstance3D", true, false):
				var mesh_instance := child as MeshInstance3D
				if mesh_instance.name == &"CageFaces":
					mesh_instance.material_override = EXO_CAGE_FACE_MATERIAL
					mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					continue
				mesh_instance.material_override = shared_wire_material
				mesh_instance.set_instance_shader_parameter("phase_offset", phase)
				mesh_instance.set_instance_shader_parameter("hit_flash", 0.0)
				hit_flash_instances.append(mesh_instance)
			exo.add_child(exo_inst)
			outer_cage_radius = _compute_exo_visual_radius(exo_inst, size * 2.55)

		# 2. Inner "Ball of Light" (2-triangle camera-facing procedural glow quad)
		var core_mi := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * (size * 1.65)
		core_mi.mesh = quad
		core_mi.material_override = shared_orb_material
		core_mi.set_instance_shader_parameter("phase_offset", phase)
		core_mi.set_instance_shader_parameter("hit_flash", 0.0)
		core_mi.position = Vector3.ZERO
		exo.add_child(core_mi)

		var octo := OCTOPUS_SCENE.instantiate() as OctopusSwimmer
		octo.scale = Vector3.ONE * (size * 1.15)
		octo.cage_radius = size * 0.85
		octo.position = Vector3.ZERO
		exo.add_child(octo)
		exo.set_meta(&"trapped_octopus", octo)

		# Whole-cage 20% opaque glass flash shell sized to the true outer cage radius
		var cage_flash_shell := MeshInstance3D.new()
		var shell_sphere := SphereMesh.new()
		shell_sphere.radius = outer_cage_radius * 1.02
		shell_sphere.height = outer_cage_radius * 2.04
		shell_sphere.radial_segments = 24
		shell_sphere.rings = 14
		var shell_mat := StandardMaterial3D.new()
		shell_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shell_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		shell_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		shell_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		shell_mat.albedo_color = Color(0.75, 0.96, 1.0, 0.0)
		shell_sphere.material = shell_mat
		cage_flash_shell.mesh = shell_sphere
		cage_flash_shell.visible = false
		exo.add_child(cage_flash_shell)
		exo.call("configure_cage_flash_shell", cage_flash_shell, shell_mat)

		hit_flash_instances.append(core_mi)
		exo.call("configure_hit_flash", hit_flash_materials)
		exo.call("configure_instance_hit_flash", hit_flash_instances)
		if not damage_heat_materials.is_empty():
			exo.call("configure_damage_heat", damage_heat_materials)

		var col := CollisionShape3D.new()
		var box_shape := BoxShape3D.new()
		var collision_scale := float(exo_profile.get("collision_scale", 1.0))
		var full_cage_extent := outer_cage_radius * 2.0 * collision_scale
		box_shape.size = Vector3.ONE * full_cage_extent
		col.shape = box_shape
		exo.add_child(col)
		exo.call("set_hit_radius", outer_cage_radius * collision_scale)

		add_child(exo)
		_exos.append({
			"node": exo,
			"spin": Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.5, 0.5), 0.0)
		})


func _compute_exo_visual_radius(root: Node3D, fallback: float) -> float:
	var max_r := 0.0
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if not is_instance_valid(mi.mesh):
			continue
		var aabb := mi.mesh.get_aabb()
		var scale_factor := maxf(absf(root.scale.x), maxf(absf(root.scale.y), absf(root.scale.z)))
		var corner := Vector3(
			maxf(absf(aabb.position.x), absf(aabb.end.x)),
			maxf(absf(aabb.position.y), absf(aabb.end.y)),
			maxf(absf(aabb.position.z), absf(aabb.end.z))
		) * scale_factor
		max_r = maxf(max_r, corner.length() * 0.85)
	return maxf(max_r, fallback)


func _create_metaballs_cube(base_radius: float, phase: float, exo_profile: Dictionary) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = EXO_METABALL_SHADER
	var positions := PackedVector3Array()
	var radii := PackedFloat32Array()
	var base_yaw := _rng.randf_range(0.0, TAU)
	for i in range(3):
		var angle := base_yaw + (TAU / 3.0) * float(i) + _rng.randf_range(-0.18, 0.18)
		var elev := _rng.randf_range(-0.12, 0.12)
		var dist := _rng.randf_range(0.06, 0.13)
		positions.append(Vector3(cos(angle) * dist, elev, sin(angle) * dist))
		radii.append(_rng.randf_range(0.22, 0.27))
	mat.set_shader_parameter(&"ball_pos", positions)
	mat.set_shader_parameter(&"radi", radii)
	mat.set_shader_parameter(&"blend_r", 0.24)
	mat.set_shader_parameter(&"base_color", exo_profile.get("base_wire_color", Color(0.03, 0.28, 0.42, 1.0)))
	mat.set_shader_parameter(&"fresnel_color", exo_profile.get("pulse_color", Color(0.28, 0.85, 1.0, 1.0)))
	mat.set_shader_parameter(&"fresnel_strength", 2.4)
	mat.set_shader_parameter(&"fresnel_emission", 2.4)
	mat.set_shader_parameter(&"min_alpha", 0.16)
	mat.set_shader_parameter(&"max_alpha", 0.68)
	mat.set_shader_parameter(&"motion_radius", 0.045)
	mat.set_shader_parameter(&"motion_speed", _rng.randf_range(0.38, 0.55))
	mat.set_shader_parameter(&"phase_offset", phase)

	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var cube := MeshInstance3D.new()
	cube.name = "MetaballsCube"
	cube.mesh = box
	cube.material_override = mat
	cube.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var cube_extent := base_radius * 8.2
	cube.scale = Vector3.ONE * cube_extent
	return cube


func _spawn_pop(pos: Vector3, col: Color, radius: float) -> void:
	var burst := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = col
	sphere.material = mat
	burst.mesh = sphere
	get_tree().current_scene.add_child(burst)
	burst.global_position = pos

	var tw := burst.create_tween()
	tw.set_parallel(true)
	tw.tween_property(burst, "scale", Vector3.ONE * 2.4, 0.25)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.25)
	tw.chain().tween_callback(burst.queue_free)

func _spawn_explosion(pos: Vector3, col: Color) -> void:
	_spawn_explosion_shards(pos, col, 3.0)

func has_exos_remaining() -> bool:
	return _exos_destroyed < _exos_total


func destroy_target(target: Area3D) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	var pos := target.global_position
	var is_drone := target.is_in_group("enemy_drone")
	var is_exo := target.is_in_group("exo")
	var exo_destruction_type := str(target.get_meta(&"exo_destruction_type", "wire_shatter"))
	var exo_visual_size := float(target.get_meta(&"exo_visual_size", 4.0))

	if is_exo and target.has_meta(&"trapped_octopus"):
		var octo := target.get_meta(&"trapped_octopus") as OctopusSwimmer
		if is_instance_valid(octo) and octo.is_trapped:
			octo.liberate()
			octopus_liberated.emit()

	target.remove_from_group("target")
	target.remove_from_group("exo")
	target.queue_free()

	if is_exo:
		if exo_destruction_type == "blue_goo":
			SFX.play_exo_liquid_splash(0.5, 0.08)
			_spawn_blue_goo_splash(pos, exo_visual_size)
		elif exo_destruction_type == "polygon_inferno":
			SFX.play_exo_inferno(2.0, 0.06)
			_spawn_polygon_inferno(pos, exo_visual_size)
		else:
			var faces := target.find_child("CageFaces", true, false) as MeshInstance3D
			_spawn_exo_face_release(faces)
		_exos_destroyed += 1
		if _exos_destroyed >= _exos_total:
			_spawn_final_exo_shockwave(pos)
		var grid := get_tree().current_scene.get_node_or_null("GridFloor")
		if is_instance_valid(grid) and grid.has_method("on_exo_destroyed"):
			grid.on_exo_destroyed(_exos_destroyed, _exos_total)
	else:
		var burst_col := Color(2.6, 0.2, 0.35, 1.0) if is_drone else Color(2.2, 1.1, 0.2, 1.0)
		var burst_size := 2.6 if is_drone else 3.2
		SFX.play("explosion", -1.0, 0.15)
		_spawn_explosion_shards(pos, burst_col, burst_size)


func spawn_victory_enemy_explosion(pos: Vector3, is_drone: bool) -> void:
	var burst_col := Color(2.6, 0.2, 0.35, 1.0) if is_drone else Color(2.2, 1.1, 0.2, 1.0)
	var burst_size := 2.6 if is_drone else 3.2
	_spawn_explosion_shards(pos, burst_col, burst_size)


func destroy_enemy_for_victory(target: Area3D) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	var pos := target.global_position
	var is_drone := target.is_in_group("enemy_drone")
	target.remove_from_group("target")
	target.remove_from_group("enemies")
	target.remove_from_group("enemy_drone")
	target.collision_layer = 0
	target.collision_mask = 0
	target.queue_free()
	SFX.play("victory_power_down", 4.0, 0.0)
	spawn_victory_enemy_explosion(pos, is_drone)


func _spawn_blue_goo_splash(pos: Vector3, visual_size: float) -> void:
	var splash_radius := clampf(visual_size * 0.16, 2.2, 5.5)
	var root := Node3D.new()
	get_tree().current_scene.add_child(root)
	root.global_position = pos

	var droplet_mat := StandardMaterial3D.new()
	droplet_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	droplet_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	droplet_mat.albedo_color = Color(1.35, 1.75, 2.0, 1.0)
	droplet_mat.emission_enabled = true
	droplet_mat.emission = Color(0.45, 0.75, 1.0)
	droplet_mat.emission_energy_multiplier = 1.15

	var foam_mat := droplet_mat.duplicate() as StandardMaterial3D
	var foam := MeshInstance3D.new()
	var foam_mesh := SphereMesh.new()
	foam_mesh.radius = 1.0
	foam_mesh.height = 2.0
	foam_mesh.radial_segments = 14
	foam_mesh.rings = 8
	foam.mesh = foam_mesh
	foam.material_override = foam_mat
	foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	foam.scale = Vector3.ONE * splash_radius * 0.08
	root.add_child(foam)

	var droplet_mesh := SphereMesh.new()
	droplet_mesh.radius = 1.0
	droplet_mesh.height = 2.0
	droplet_mesh.radial_segments = 8
	droplet_mesh.rings = 5
	var droplets: Array[Dictionary] = []
	for i in range(46):
		var direction := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		if direction.length_squared() < 0.01:
			direction = Vector3.UP
		var droplet := MeshInstance3D.new()
		droplet.mesh = droplet_mesh
		droplet.material_override = droplet_mat
		droplet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var start := direction * _rng.randf_range(0.05, splash_radius * 0.18)
		droplet.position = start
		var radius := _rng.randf_range(0.10, 0.28) * clampf(visual_size / 20.0, 0.8, 1.35)
		var base_scale := Vector3.ONE * radius
		droplet.scale = base_scale
		root.add_child(droplet)
		droplets.append({
			"node": droplet,
			"start": start,
			"travel": direction * splash_radius * _rng.randf_range(0.7, 1.45),
			"scale": base_scale,
		})

	var duration := 0.42
	var tween := root.create_tween()
	tween.tween_method(func(t: float) -> void:
		var foam_scale := lerpf(0.08, 0.72, t / 0.22) if t < 0.22 else lerpf(0.72, 0.02, (t - 0.22) / 0.78)
		foam.scale = Vector3.ONE * splash_radius * foam_scale
		var white_foam := Color(1.7, 2.0, 2.1, 1.0)
		var pale_cyan := Color(0.65, 1.1, 1.35, 0.78)
		var clear := Color(0.45, 0.8, 1.0, 0.0)
		foam_mat.albedo_color = white_foam.lerp(clear, clampf(t * 2.8, 0.0, 1.0))
		droplet_mat.albedo_color = white_foam.lerp(pale_cyan, clampf(t * 1.8, 0.0, 1.0)).lerp(clear, clampf((t - 0.58) / 0.42, 0.0, 1.0))
		var travel_ease := 1.0 - pow(1.0 - t, 2.4)
		var shrink := 1.0 if t < 0.42 else lerpf(1.0, 0.02, (t - 0.42) / 0.58)
		for droplet_data in droplets:
			var droplet_node: Node3D = droplet_data["node"]
			if not is_instance_valid(droplet_node):
				continue
			var start: Vector3 = droplet_data["start"]
			var travel: Vector3 = droplet_data["travel"]
			var base_scale: Vector3 = droplet_data["scale"]
			droplet_node.position = start + travel * travel_ease
			droplet_node.scale = base_scale * shrink
	, 0.0, 1.0, duration)
	tween.tween_callback(root.queue_free)


func _spawn_polygon_inferno(pos: Vector3, visual_size: float) -> void:
	var effect_size := clampf(visual_size, 6.0, 24.0)
	var root := Node3D.new()
	get_tree().current_scene.add_child(root)
	root.global_position = pos

	var fire_mat := StandardMaterial3D.new()
	fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fire_mat.albedo_color = Color(3.5, 2.8, 1.6, 1.0)
	fire_mat.emission_enabled = true
	fire_mat.emission = Color(1.0, 0.16, 0.015)
	fire_mat.emission_energy_multiplier = 4.0

	var ring_mat := fire_mat.duplicate() as StandardMaterial3D
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = 1.0
	core_mesh.height = 2.0
	core_mesh.radial_segments = 8
	core_mesh.rings = 4
	core.mesh = core_mesh
	core.material_override = fire_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.scale = Vector3.ONE * effect_size * 0.04
	root.add_child(core)

	var rings: Array[MeshInstance3D] = []
	for i in range(3):
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.78
		torus.outer_radius = 1.0
		torus.rings = 12
		torus.ring_segments = 4
		ring.mesh = torus
		ring.material_override = ring_mat
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ring.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
		ring.scale = Vector3.ONE * effect_size * 0.03
		root.add_child(ring)
		rings.append(ring)

	var shard_mesh := PrismMesh.new()
	shard_mesh.size = Vector3(1.0, 1.4, 0.75)
	var shards: Array[Dictionary] = []
	for i in range(38):
		var direction := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		if direction.length_squared() < 0.01:
			direction = Vector3.UP
		var shard := MeshInstance3D.new()
		shard.mesh = shard_mesh
		shard.material_override = fire_mat
		shard.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shard.position = direction * effect_size * _rng.randf_range(0.02, 0.12)
		shard.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
		var shard_size := effect_size * _rng.randf_range(0.025, 0.075)
		var base_scale := Vector3.ONE * shard_size
		shard.scale = base_scale
		root.add_child(shard)
		shards.append({
			"node": shard,
			"start": shard.position,
			"rotation": shard.rotation,
			"velocity": direction * effect_size * _rng.randf_range(0.9, 1.9),
			"spin": Vector3(_rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0), _rng.randf_range(-9.0, 9.0)),
			"scale": base_scale,
		})

	var duration := 1.05
	var tween := root.create_tween()
	tween.tween_method(func(t: float) -> void:
		var hot_white := Color(4.0, 3.4, 2.2, 1.0)
		var fire_orange := Color(3.2, 0.65, 0.05, 0.95)
		var ember_red := Color(1.6, 0.06, 0.015, 0.72)
		var ash := Color(0.2, 0.01, 0.005, 0.0)
		if t < 0.18:
			fire_mat.albedo_color = hot_white.lerp(fire_orange, t / 0.18)
		elif t < 0.62:
			fire_mat.albedo_color = fire_orange.lerp(ember_red, (t - 0.18) / 0.44)
		else:
			fire_mat.albedo_color = ember_red.lerp(ash, (t - 0.62) / 0.38)
		ring_mat.albedo_color = hot_white.lerp(Color(2.5, 0.18, 0.02, 0.0), t)

		var core_scale := lerpf(0.04, 0.48, t / 0.24) if t < 0.24 else lerpf(0.48, 0.01, (t - 0.24) / 0.76)
		core.scale = Vector3.ONE * effect_size * core_scale
		for ring_index in range(rings.size()):
			var ring_delay := float(ring_index) * 0.08
			var ring_t := clampf((t - ring_delay) / (1.0 - ring_delay), 0.0, 1.0)
			rings[ring_index].scale = Vector3.ONE * lerpf(effect_size * 0.03, effect_size * (1.0 + float(ring_index) * 0.22), 1.0 - pow(1.0 - ring_t, 2.6))

		var elapsed := t * duration
		var drag := lerpf(1.0, 0.62, t)
		var shrink := 1.0 if t < 0.5 else lerpf(1.0, 0.02, (t - 0.5) / 0.5)
		for shard_data in shards:
			var shard_node: Node3D = shard_data["node"]
			if not is_instance_valid(shard_node):
				continue
			var start: Vector3 = shard_data["start"]
			var velocity: Vector3 = shard_data["velocity"]
			var start_rotation: Vector3 = shard_data["rotation"]
			var spin: Vector3 = shard_data["spin"]
			var base_scale: Vector3 = shard_data["scale"]
			shard_node.position = start + velocity * elapsed * drag
			shard_node.rotation = start_rotation + spin * elapsed
			shard_node.scale = base_scale * shrink
	, 0.0, 1.0, duration)
	tween.tween_callback(root.queue_free)


func _spawn_final_exo_shockwave(pos: Vector3) -> void:
	var ring_root := Node3D.new()
	get_tree().current_scene.add_child(ring_root)
	ring_root.global_position = pos

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(3.2, 2.8, 2.0, 1.0)

	# Dual perpendicular expanding rings so the shockwave reads dramatically from any flight angle
	var ring_meshes: Array[TorusMesh] = []
	for i in range(2):
		var mi := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 1.4
		torus.outer_radius = 2.0
		torus.rings = 40
		torus.ring_segments = 8
		mi.mesh = torus
		mi.material_override = mat
		if i == 1:
			mi.rotation_degrees = Vector3(68.0, 25.0, 0.0)
		ring_root.add_child(mi)
		ring_meshes.append(torus)

	var tw := ring_root.create_tween()
	tw.set_ignore_time_scale(true)
	tw.tween_method(func(t: float) -> void:
		var ease_t := 1.0 - pow(1.0 - t, 3.0)
		var radius := lerpf(2.0, 135.0, ease_t)
		var thickness := lerpf(0.75, 0.08, t)

		for torus in ring_meshes:
			torus.inner_radius = maxf(0.1, radius - thickness)
			torus.outer_radius = radius + thickness

		# White-Hot Gold -> Electric Cyan -> Transparent fade
		var col_hot := Color(3.2, 2.8, 2.0, 1.0)
		var col_cyan := Color(0.25, 1.8, 2.4, 0.85)
		var col_end := Color(0.1, 0.8, 1.4, 0.0)
		if t < 0.35:
			mat.albedo_color = col_hot.lerp(col_cyan, t / 0.35)
		else:
			mat.albedo_color = col_cyan.lerp(col_end, (t - 0.35) / 0.65)
	, 0.0, 1.0, 1.45)
	tw.tween_callback(ring_root.queue_free)


func _spawn_exo_vertex_shatter(pos: Vector3) -> void:
	var root := Node3D.new()
	get_tree().current_scene.add_child(root)
	root.global_position = pos

	# Shared unshaded material whose color shifts as the shattered lattice cools down
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(2.8, 2.6, 2.2, 1.0)

	# Thick 3D wireframe bar + vertex joint cap
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.14, 2.8, 0.14)

	var joint_mesh := BoxMesh.new()
	joint_mesh.size = Vector3(0.38, 0.22, 0.38)

	var pieces: Array[Dictionary] = []
	for i in range(22):
		var piece_root := Node3D.new()
		root.add_child(piece_root)

		var bar_mi := MeshInstance3D.new()
		bar_mi.mesh = bar_mesh
		bar_mi.material_override = mat
		piece_root.add_child(bar_mi)

		# Thick vertex cap at one end so broken cage corners pop visually
		var cap_mi := MeshInstance3D.new()
		cap_mi.mesh = joint_mesh
		cap_mi.material_override = mat
		cap_mi.position = Vector3(0.0, 1.4, 0.0)
		piece_root.add_child(cap_mi)

		# Start along the shell of the broken Exo sphere
		var dir := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector3.UP
		piece_root.position = dir * _rng.randf_range(0.8, 2.6)
		piece_root.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)
		var base_scale := _rng.randf_range(0.85, 1.55)
		piece_root.scale = Vector3.ONE * base_scale

		pieces.append({
			"node": piece_root,
			"vel": dir * _rng.randf_range(12.0, 32.0),
			"spin": Vector3(_rng.randf_range(-5.5, 5.5), _rng.randf_range(-5.5, 5.5), _rng.randf_range(-5.5, 5.5)),
			"base_scale": base_scale
		})

	var tw := root.create_tween()
	tw.tween_method(func(t: float) -> void:
		# Color cooling arc: White-Hot (0.0) -> Fiery Orange (0.3) -> Electric Cyan (0.7) -> Deep Void Blue (1.0)
		var col_hot := Color(2.8, 2.5, 2.0, 1.0)
		var col_orange := Color(2.2, 0.45, 0.08, 1.0)
		var col_cyan := Color(0.25, 1.35, 1.8, 0.9)
		var col_fade := Color(0.05, 0.35, 0.65, 0.0)

		if t < 0.3:
			mat.albedo_color = col_hot.lerp(col_orange, t / 0.3)
		elif t < 0.7:
			mat.albedo_color = col_orange.lerp(col_cyan, (t - 0.3) / 0.4)
		else:
			mat.albedo_color = col_cyan.lerp(col_fade, (t - 0.7) / 0.3)

		var drag := lerpf(1.0, 0.18, pow(t, 0.6))
		var shrink := lerpf(1.0, 0.05, pow(t, 1.5))

		for p in pieces:
			var n: Node3D = p["node"]
			if is_instance_valid(n):
				var v: Vector3 = p["vel"]
				n.position += v * drag * 0.016
				n.rotation += (p["spin"] as Vector3) * (0.4 + 0.6 * drag) * 0.016
				n.scale = Vector3.ONE * (float(p["base_scale"]) * shrink)
	, 0.0, 1.0, 1.45)
	tw.tween_callback(root.queue_free)


func _spawn_exo_face_release(source: MeshInstance3D) -> void:
	if not is_instance_valid(source) or source.mesh == null:
		return
	var vertices := source.mesh.get_faces()
	if vertices.is_empty():
		return

	var source_pose := source.global_transform
	var cage_center := source_pose * source.mesh.get_aabb().get_center()
	var effect := Node3D.new()
	effect.name = "ExoFaceRelease"
	get_tree().current_scene.add_child(effect)
	effect.global_position = cage_center

	var material := EXO_CAGE_FACE_MATERIAL.duplicate() as StandardMaterial3D
	var source_material := source.material_override as StandardMaterial3D
	var opacity := source_material.albedo_color.a if source_material else material.albedo_color.a
	var pale_green := Color(0.73, 1.0, 0.68, opacity)
	material.albedo_color = pale_green

	var faces: Array[MeshInstance3D] = []
	var centers := PackedVector3Array()
	var normals := PackedVector3Array()
	for i in range(0, vertices.size(), 3):
		var a := source_pose * vertices[i] - cage_center
		var b := source_pose * vertices[i + 1] - cage_center
		var c := source_pose * vertices[i + 2] - cage_center
		var center := (a + b + c) / 3.0
		var normal := (b - a).cross(c - a).normalized()
		if normal.dot(center) < 0.0:
			normal = -normal

		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([a - center, b - center, c - center])
		var triangle := ArrayMesh.new()
		triangle.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var face := MeshInstance3D.new()
		face.mesh = triangle
		face.material_override = material
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		face.position = center
		effect.add_child(face)
		faces.append(face)
		centers.append(center)
		normals.append(normal)

	SFX.play("cage_off", 0.0, 0.0)
	var tween := effect.create_tween()
	tween.tween_method(func(offset: float) -> void:
		for i in range(faces.size()):
			faces[i].position = centers[i] + normals[i] * offset
	, 0.0, 3.0, 0.25).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(func() -> void: SFX.play_exo_inferno(2.0, 0.06))
	tween.tween_method(func(progress: float) -> void:
		var face_scale := Vector3.ONE * lerpf(1.0, 1.5, progress)
		for face in faces:
			face.scale = face_scale
		material.albedo_color = Color(pale_green, opacity * (1.0 - progress))
	, 0.0, 1.0, 0.08)
	tween.tween_callback(effect.queue_free)


func _spawn_explosion_shards(pos: Vector3, col: Color, radius: float) -> void:
	_spawn_pop(pos, col, radius)

	for i in range(8):
		var shard := MeshInstance3D.new()
		var prism := PrismMesh.new()
		prism.size = Vector3(0.55, 0.55, 0.55)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		prism.material = mat
		shard.mesh = prism
		get_tree().current_scene.add_child(shard)
		shard.global_position = pos
		shard.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, _rng.randf() * TAU)

		var dir := Vector3(_rng.randfn(), _rng.randfn(), _rng.randfn()).normalized()
		var target_pos := pos + dir * _rng.randf_range(6.0, 14.0)
		var tw := shard.create_tween()
		tw.set_parallel(true)
		tw.tween_property(shard, "global_position", target_pos, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(shard, "scale", Vector3.ZERO, 0.45)
		tw.tween_property(shard, "rotation", shard.rotation + dir * 6.0, 0.45)
		tw.chain().tween_callback(shard.queue_free)
