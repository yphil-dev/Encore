extends Node3D

const EXO_TARGET_SCRIPT := preload("res://scripts/exo_target.gd")
const EXO_METABALL_SHADER := preload("res://shaders/exo_metaballs.gdshader")

const EXO_GLBS := [
	preload("res://models/exos/Exo1.glb"),
	preload("res://models/exos/Exo2.glb"),
	preload("res://models/exos/Exo3.glb"),
	preload("res://models/exos/Exo4.glb"),
	preload("res://models/exos/Exo5.glb"),
	preload("res://models/exos/Exo6.glb"),
]

const EXO_WIRE_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform vec4 base_wire_color : source_color = vec4(0.03, 0.28, 0.42, 1.0);
uniform vec4 pulse_color : source_color = vec4(0.28, 0.85, 1.0, 1.0);
uniform vec4 void_fog_color : source_color = vec4(0.01, 0.04, 0.06, 1.0);
uniform float base_energy : hint_range(0.1, 3.0) = 0.35;
uniform float pulse_energy : hint_range(0.5, 8.0) = 2.4;
uniform float pulse_speed : hint_range(0.5, 8.0) = 1.9;
uniform float wave_frequency : hint_range(1.0, 15.0) = 3.5;
uniform float fog_near : hint_range(5.0, 80.0) = 45.0;
uniform float fog_far : hint_range(60.0, 360.0) = 260.0;
uniform float phase_offset = 0.0;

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
	ALBEDO = mix(wire_col, void_fog_color.rgb, fog_factor * 0.45);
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
uniform float phase_offset = 0.0;

varying float cam_dist;

void vertex() {
	cam_dist = distance(CAMERA_POSITION_WORLD, NODE_POSITION_WORLD);

	// Pure camera-aligned billboard ignoring parent rock spin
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
	ALBEDO = mix(halo_color.rgb, core_color.rgb, hot_core) * glow_intensity * depth_dim;
	ALPHA = halo * mix(1.0, 0.78, smoothstep(fog_near, fog_far, cam_dist));
}
"""

@export var asteroid_count: int = 35
@export var area_radius: float = 125.0

var _rng := RandomNumberGenerator.new()
var _asteroids: Array[Dictionary] = []

var _bonus_interval: float = 10.0
var _bonus_duration: float = 10.0
var _bonus_timer: float = 10.0
var _active_bonus: Bonus = null

var _exos_total: int = 20
var _exos_destroyed: int = 0

func _ready() -> void:
	var lvl: Dictionary = GameData.get_level_data()
	_rng.randomize()
	asteroid_count = int(lvl.get("exo_density", asteroid_count))
	_exos_total = asteroid_count
	_exos_destroyed = 0
	_spawn_asteroids()

	_bonus_interval = float(lvl.get("bonus_interval", 10.0))
	_bonus_duration = float(lvl.get("bonus_duration", 10.0))
	_bonus_timer = 3.0

	# All enemy squadrons now launch exclusively from GridPillar glowing ports in formation


func _process(delta: float) -> void:
	for i in range(_asteroids.size() - 1, -1, -1):
		var a: Dictionary = _asteroids[i]
		if not is_instance_valid(a["node"]):
			_asteroids.remove_at(i)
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
		spawn_squadron_by_name("wing")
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
	for i in range(count):
		var drone := enemy_scene.instantiate() as Node3D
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



func _spawn_asteroids() -> void:
	var wire_shader := Shader.new()
	wire_shader.code = EXO_WIRE_SHADER_CODE

	var orb_shader := Shader.new()
	orb_shader.code = CORE_ORB_SHADER_CODE

	var lvl_data: Dictionary = GameData.get_level_data()
	var exo_profile: Dictionary = GameData.get_exo_profile()
	var exo_scene: PackedScene = EXO_GLBS[clampi(GameData.current_level - 1, 0, EXO_GLBS.size() - 1)]
	var exo_hit_points := int(exo_profile.get("hit_points", 1))
	var total_to_spawn: int = int(lvl_data.get("exo_density", asteroid_count))
	_exos_total = total_to_spawn
	_exos_destroyed = 0

	var player_node := get_tree().current_scene.get_node_or_null("PlayerShip") as Node3D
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
		var rock := EXO_TARGET_SCRIPT.new() as Area3D
		rock.call("setup", self, exo_hit_points)
		rock.add_to_group("target")
		rock.add_to_group("asteroid")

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
		rock.position = chosen_pos

		var size := _rng.randf_range(2.2, 6.0)
		var phase := _rng.randf_range(0.0, TAU)

		# 1. Level-specific outer Exo visual.
		var visual_type := str(exo_profile.get("visual_type", "model"))
		if visual_type == "metaballs_cube":
			rock.add_child(_create_metaballs_cube(size, phase, exo_profile))
		else:
			var exo_inst := exo_scene.instantiate() as Node3D
			exo_inst.position = Vector3.ZERO
			exo_inst.scale = Vector3.ONE * size
			var wire_mat := ShaderMaterial.new()
			wire_mat.shader = wire_shader
			wire_mat.set_shader_parameter("base_wire_color", exo_profile.get("base_wire_color", Color(0.03, 0.28, 0.42, 1.0)))
			wire_mat.set_shader_parameter("pulse_color", exo_profile.get("pulse_color", Color(0.28, 0.85, 1.0, 1.0)))
			wire_mat.set_shader_parameter("void_fog_color", exo_profile.get("void_fog_color", Color(0.01, 0.04, 0.06, 1.0)))
			wire_mat.set_shader_parameter("phase_offset", phase)
			for child in exo_inst.find_children("*", "MeshInstance3D", true, false):
				(child as MeshInstance3D).material_override = wire_mat
			rock.add_child(exo_inst)

		# 2. Inner "Ball of Light" (2-triangle camera-facing procedural glow quad)
		var core_mi := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE * (size * 1.65)
		var orb_mat := ShaderMaterial.new()
		orb_mat.shader = orb_shader
		orb_mat.set_shader_parameter("core_color", exo_profile.get("core_color", Color(1.0, 0.94, 0.82, 1.0)))
		orb_mat.set_shader_parameter("halo_color", exo_profile.get("halo_color", Color(1.0, 0.24, 0.05, 1.0)))
		orb_mat.set_shader_parameter("phase_offset", phase)
		core_mi.mesh = quad
		core_mi.material_override = orb_mat
		core_mi.position = Vector3.ZERO
		rock.add_child(core_mi)

		var col := CollisionShape3D.new()
		var shape := SphereShape3D.new()
		shape.radius = size * 0.95
		col.shape = shape
		rock.add_child(col)

		add_child(rock)
		_asteroids.append({
			"node": rock,
			"spin": Vector3(_rng.randf_range(-0.5, 0.5), _rng.randf_range(-0.5, 0.5), 0.0)
		})


func _create_metaballs_cube(size: float, phase: float, exo_profile: Dictionary) -> MeshInstance3D:
	var cube := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	cube.mesh = box
	var visual_scale := float(exo_profile.get("visual_scale", 1.0))
	cube.scale = Vector3.ONE * size * visual_scale

	var base_color: Color = exo_profile.get("base_wire_color", Color(0.03, 0.28, 0.42, 1.0))
	var fresnel_color: Color = exo_profile.get("pulse_color", Color(0.28, 0.85, 1.0, 1.0))
	var material := ShaderMaterial.new()
	material.shader = EXO_METABALL_SHADER
	material.set_shader_parameter("base_color", Vector3(base_color.r, base_color.g, base_color.b))
	material.set_shader_parameter("fresnel_color", Vector3(fresnel_color.r, fresnel_color.g, fresnel_color.b))
	material.set_shader_parameter("phase_offset", phase)
	material.set_shader_parameter("ball_pos", PackedVector3Array([
		Vector3.ZERO,
		Vector3(0.20, 0.02, 0.00),
		Vector3(-0.20, -0.02, 0.00),
		Vector3(0.00, 0.19, 0.04),
		Vector3(0.00, -0.19, -0.04),
		Vector3(0.03, 0.00, 0.20),
		Vector3(-0.03, 0.00, -0.20),
		Vector3(0.14, -0.12, 0.13),
	]))
	material.set_shader_parameter("radi", PackedFloat32Array([0.18, 0.15, 0.15, 0.14, 0.14, 0.15, 0.15, 0.13]))
	cube.material_override = material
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

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(burst, "scale", Vector3.ONE * 2.4, 0.25)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.25)
	tw.chain().tween_callback(burst.queue_free)

func _spawn_explosion(pos: Vector3, col: Color) -> void:
	_spawn_explosion_shards(pos, col, 3.0)

func destroy_target(target: Area3D) -> void:
	if not is_instance_valid(target) or target.is_queued_for_deletion():
		return
	var pos := target.global_position
	var is_drone := target.is_in_group("enemy_drone")
	var is_exo := target.is_in_group("asteroid")

	target.remove_from_group("target")
	target.remove_from_group("asteroid")
	target.queue_free()

	if is_exo:
		SFX.play("exo_shatter", -1.5, 0.12)
		_spawn_exo_vertex_shatter(pos)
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
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(shard, "global_position", target_pos, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(shard, "scale", Vector3.ZERO, 0.45)
		tw.tween_property(shard, "rotation", shard.rotation + dir * 6.0, 0.45)
		tw.chain().tween_callback(shard.queue_free)
