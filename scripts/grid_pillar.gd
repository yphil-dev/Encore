class_name GridPillar
extends StaticBody3D

const PILLAR_MAX_HP: float = 4.0
const HIT_VOLLEY_COOLDOWN: float = 0.08
const COLOR_TRANSITION_TIME: float = 0.5

var _max_hp: float = PILLAR_MAX_HP
var _hp: float = PILLAR_MAX_HP
var _recover_time: float = 3.0
var _recover_timer: float = 0.0
var _hit_cooldown_timer: float = 0.0
var _flash_timer: float = 0.0
var _color_tween: Tween

const TELEGRAPH_TIME: float = 1.35
const RISE_TIME: float = 1.05
const PORT_OPEN_TIME: float = 1.4
const SPIT_CHARGE_TIME: float = 0.55
const MAX_ACTIVE_ENEMIES: int = 14

const SETTLED_BLUE := Color(0.15, 0.82, 1.0, 1.0)
var _settled_color: Color = SETTLED_BLUE
const BASE_CORE_COLOR := Color(0.02, 0.08, 0.14, 1.0)
const WHITE_LINE_COLOR := Color(3.0, 3.0, 3.0, 1.0)
const WHITE_CORE_COLOR := Color(0.85, 0.95, 1.0, 1.0)
const RED_LINE_COLOR := Color(2.8, 0.22, 0.28, 1.0)
const RED_CORE_COLOR := Color(0.65, 0.06, 0.08, 1.0)

var cell_size: float = 32.0
var pillar_length: float = 256.0
var axis: Vector3 = Vector3.UP
var cell_key: String = ""
var target_pos: Vector3 = Vector3.ZERO
var hidden_pos: Vector3 = Vector3.ZERO

var player: Node3D
var enemy_scene: PackedScene
var enemy_deploy_interval: float = 4.5
var on_freed: Callable

const WOBBLE_SEGMENTS: int = 8

var _warn: MeshInstance3D
var _line_mat: Material
var _core_mat: Material
var _wobble_colliders: Array[CollisionShape3D] = []
var _wobble_base_ys: Array[float] = []
var _wobble_ports: Array[Dictionary] = []
var _age: float = 0.0
var _hit_flash: float = 0.0

var _enemy_deploy_timer: float = 1.5

var _launched: bool = false
var _dying: bool = false
var _deploying_enemy: bool = false

var _enemies_spawned: int = 0
var max_enemies_per_pillar: int = 1
var wobble_enabled: bool = false
var _wobble_phase: float = 0.0

func setup_beam(p_key: String, p_target_pos: Vector3, p_axis: Vector3, p_length: float, p_cell: float, p_player: Node3D, p_enemy: PackedScene, p_enemy_deploy_interval: float, p_on_freed: Callable, p_wobble: bool = false, p_is_first: bool = false) -> void:
	cell_key = p_key
	target_pos = p_target_pos
	axis = p_axis.normalized()
	pillar_length = p_length
	cell_size = p_cell
	player = p_player
	enemy_scene = p_enemy

	enemy_deploy_interval = maxf(p_enemy_deploy_interval, 0.1)
	on_freed = p_on_freed

	_settled_color = GameData.get_level_data().get("pillar_color", _settled_color)

	var lvl: Dictionary = GameData.get_level_data()
	_settled_color = lvl.get("pillar_color", SETTLED_BLUE)
	_max_hp = PILLAR_MAX_HP
	_hp = _max_hp
	_recover_time = maxf(float(lvl.get("pillar_recover_time", 3.0)), 0.1)

	if p_is_first:
		_enemy_deploy_timer = 0.5
	elif GameData.current_level == 1:
		_enemy_deploy_timer = randf_range(enemy_deploy_interval, enemy_deploy_interval + 4.0)
	else:
		_enemy_deploy_timer = randf_range(minf(3.0, enemy_deploy_interval), enemy_deploy_interval)

	hidden_pos = target_pos - (axis * pillar_length)

	wobble_enabled = p_wobble
	_wobble_phase = (p_target_pos.x * 0.025) + (p_target_pos.y * 0.031) + (p_target_pos.z * 0.021)

	add_to_group("pillar")
	position = hidden_pos
	visible = false

	# Align local +Y axis along arbitrary 3D direction (supports orthogonal cube + radial sphere pillars)
	var up_dir := axis
	var ref := Vector3.FORWARD if absf(up_dir.dot(Vector3.UP)) > 0.99 else Vector3.UP
	var right_dir := ref.cross(up_dir).normalized()
	var fwd_dir := right_dir.cross(up_dir).normalized()
	transform.basis = Basis(right_dir, up_dir, fwd_dir).orthonormalized()

	_build_visuals_and_collider()
	_spawn_warning(bool(GameData.get_level_data().get("pillar_spawn_warning_visual", true)))


static var _cached_pillar_wobble_shader: Shader = null

func _make_pillar_wobble_mat(col: Color) -> ShaderMaterial:
	if _cached_pillar_wobble_shader == null:
		_cached_pillar_wobble_shader = Shader.new()
		_cached_pillar_wobble_shader.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, unshaded;
uniform vec4 tint : source_color = vec4(0.68, 0.25, 1.0, 1.0);
uniform float wobble_amount : hint_range(0.0, 1.0) = 1.0;
uniform float wobble_speed = 1.0;
void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = wp.x * 0.022 + wp.y * 0.028 + wp.z * 0.022;
	float t = TIME * wobble_speed;
	vec3 wobble = vec3(
		sin(t * 1.35 + phase) * 9.5,
		cos(t * 1.10 + phase * 1.2) * 7.5,
		sin(t * 1.25 + phase * 0.9 + 1.1) * 9.5
	);
	wp += wobble * wobble_amount;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(wp, 1.0)).xyz;
}
void fragment() {
	ALBEDO = tint.rgb;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = _cached_pillar_wobble_shader
	smat.set_shader_parameter(&"tint", col)
	smat.set_shader_parameter(&"wobble_amount", 1.0)
	smat.set_shader_parameter(&"wobble_speed", 1.0)
	return smat


func _set_mat_color(mat: Material, col: Color) -> void:
	if mat is StandardMaterial3D:
		(mat as StandardMaterial3D).albedo_color = col
	elif mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("tint", col)


func _get_mat_color(mat: Material) -> Color:
	if mat is StandardMaterial3D:
		return (mat as StandardMaterial3D).albedo_color
	elif mat is ShaderMaterial:
		var v = (mat as ShaderMaterial).get_shader_parameter("tint")
		if v is Color:
			return v
	return _settled_color


func _compute_wobble_offset(wp: Vector3, t_sec: float) -> Vector3:
	var phase := wp.x * 0.022 + wp.y * 0.028 + wp.z * 0.022
	return Vector3(
		sin(t_sec * 1.35 + phase) * 9.5,
		cos(t_sec * 1.10 + phase * 1.2) * 7.5,
		sin(t_sec * 1.25 + phase * 0.9 + 1.1) * 9.5
	)


func _build_visuals_and_collider() -> void:
	_wobble_colliders.clear()
	_wobble_base_ys.clear()

	if wobble_enabled:
		var seg_len := pillar_length / float(WOBBLE_SEGMENTS)
		for s in range(WOBBLE_SEGMENTS):
			var col := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(cell_size * 1.25, seg_len * 1.08, cell_size * 1.25)
			col.shape = box
			var base_y := (float(s) + 0.5) * seg_len
			col.position = Vector3(0.0, base_y, 0.0)
			add_child(col)
			_wobble_colliders.append(col)
			_wobble_base_ys.append(base_y)
	else:
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(cell_size * 1.35, pillar_length, cell_size * 1.35)
		col.shape = box
		col.position = Vector3(0.0, pillar_length * 0.5, 0.0)
		add_child(col)

	var init_core_col := Color(0.02, 0.08, 0.14, 1.0)
	var init_line_col := Color(0.2, 0.95, 1.0, 1.0)

	if wobble_enabled:
		_core_mat = _make_pillar_wobble_mat(init_core_col)
		_line_mat = _make_pillar_wobble_mat(init_line_col)
	else:
		var cm := StandardMaterial3D.new()
		cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cm.albedo_color = init_core_col
		_core_mat = cm

		var lm := StandardMaterial3D.new()
		lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lm.albedo_color = init_line_col
		_line_mat = lm

	var core := MeshInstance3D.new()
	var core_box := BoxMesh.new()
	core_box.size = Vector3(cell_size * 0.985, pillar_length, cell_size * 0.985)
	if wobble_enabled:
		core_box.subdivide_height = 24
	core.mesh = core_box
	core.material_override = _core_mat
	core.position = Vector3(0.0, pillar_length * 0.5, 0.0)
	add_child(core)

	var wire := MeshInstance3D.new()
	wire.mesh = _build_wireframe()
	wire.material_override = _line_mat
	add_child(wire)


func _spawn_warning(show_visual: bool) -> void:
	SFX.play("pillar_warn", -2.0, 0.05)
	if not show_visual:
		return

	var warn_mat := StandardMaterial3D.new()
	warn_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	warn_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	warn_mat.albedo_color = Color(1.0, 0.15, 0.35, 0.85)

	_warn = MeshInstance3D.new()
	_warn.name = "PillarSpawnWarning"
	_warn.add_to_group("pillar_spawn_warning")
	var plane := PlaneMesh.new()
	plane.size = Vector2(cell_size * 0.96, cell_size * 0.96)
	_warn.mesh = plane
	_warn.material_override = warn_mat
	Engine.get_main_loop().current_scene.call_deferred("add_child", _warn)
	_warn.position = target_pos + (axis * 0.08)
	_warn.rotation = rotation


func _process(delta: float) -> void:
	if _dying:
		return

	_age += delta

	if _age < TELEGRAPH_TIME:
		if is_instance_valid(_warn):
			var freq := lerpf(4.0, 14.0, _age / TELEGRAPH_TIME)
			var pulse := 1.0 + sin(_age * freq * PI) * 0.18
			_warn.scale = Vector3(pulse, 1.0, pulse)
		return

	if _age < TELEGRAPH_TIME + RISE_TIME:
		if not _launched:
			_launched = true
			if is_instance_valid(_warn):
				_warn.queue_free()
			visible = true
			SFX.play("pillar_slam", 3.5, 0.06)

		var t := (_age - TELEGRAPH_TIME) / RISE_TIME
		position = hidden_pos.lerp(target_pos, 1.0 - pow(1.0 - t, 4.0))
		_crush_enemies_in_rise_path()

		if t < 0.80:
			_set_mat_color(_line_mat, Color.from_hsv(fmod(_age * 3.5, 1.0), 0.85, 1.0))
		else:
			_set_mat_color(_line_mat, _get_mat_color(_line_mat).lerp(_settled_color, (t - 0.80) / 0.20))
		return

	position = target_pos
	if wobble_enabled:
		var t_sec := Time.get_ticks_msec() * 0.001
		var inv_xform := global_transform.affine_inverse()
		for s in range(_wobble_colliders.size()):
			var col := _wobble_colliders[s]
			if not is_instance_valid(col):
				continue
			var wp := global_transform * Vector3(0.0, _wobble_base_ys[s], 0.0)
			col.position = inv_xform * (wp + _compute_wobble_offset(wp, t_sec))
		_update_wobble_ports(t_sec)
	_update_active_state(delta)


func _update_wobble_ports(t_sec: float) -> void:
	var inverse_basis := global_transform.basis.inverse()
	for index in range(_wobble_ports.size() - 1, -1, -1):
		var entry: Dictionary = _wobble_ports[index]
		var raw_root = entry.get("root")
		if not is_instance_valid(raw_root):
			_wobble_ports.remove_at(index)
			continue
		var port_root := raw_root as Node3D
		var base_position: Vector3 = entry.get("base_position", Vector3.ZERO)
		var world_position := global_transform * base_position
		var local_offset := inverse_basis * _compute_wobble_offset(world_position, t_sec)
		port_root.position = base_position + local_offset


static var _last_deployed_enemy_type: String = ""

func _update_active_state(delta: float) -> void:
	if _hit_cooldown_timer > 0.0:
		_hit_cooldown_timer = maxf(0.0, _hit_cooldown_timer - delta)

	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		if _flash_timer <= 0.0:
			_transition_to_hp_state()

	if _hp < _max_hp:
		_recover_timer += delta
		if _recover_timer >= _recover_time:
			_recover_timer = 0.0
			_hp = minf(_max_hp, _hp + 1.0)
			if _flash_timer <= 0.0:
				_transition_to_hp_state()

	if not _deploying_enemy and _enemies_spawned < max_enemies_per_pillar:
		_enemy_deploy_timer -= delta
		if _enemy_deploy_timer <= 0.0:
			_enemy_deploy_timer = enemy_deploy_interval
			var level_cap := int(GameData.get_level_data().get("max_active_enemies", MAX_ACTIVE_ENEMIES))
			if get_tree().get_nodes_in_group("enemy_drone").size() < level_cap:
				_enemies_spawned += 1
				_deploy_enemy()


func _get_state_colors_for_hp(hp_value: float) -> Array[Color]:
	if hp_value <= 1.0:
		return [RED_LINE_COLOR, RED_CORE_COLOR]
	if hp_value <= 2.0:
		return [WHITE_LINE_COLOR, WHITE_CORE_COLOR]
	return [_settled_color, BASE_CORE_COLOR]


func _transition_to_hp_state() -> void:
	if _dying:
		return
	var targets := _get_state_colors_for_hp(_hp)
	var start_line := _get_mat_color(_line_mat)
	var start_core := _get_mat_color(_core_mat)
	if is_instance_valid(_color_tween):
		_color_tween.kill()
	_color_tween = create_tween()
	_color_tween.tween_method(func(t: float) -> void:
		if _dying:
			return
		_set_mat_color(_line_mat, start_line.lerp(targets[0], t))
		_set_mat_color(_core_mat, start_core.lerp(targets[1], t))
	, 0.0, 1.0, COLOR_TRANSITION_TIME)


func take_laser_hit(hit_pos: Vector3, damage: float = 1.0) -> void:
	if _dying or not _launched:
		return

	_spawn_hit_pulse_band(hit_pos)

	if _hit_cooldown_timer > 0.0:
		return
	_hit_cooldown_timer = HIT_VOLLEY_COOLDOWN

	_hp = maxf(_hp - damage, 0.0)
	_recover_timer = 0.0
	SFX.play("hull_hit", -1.0, 0.12)

	if _hp <= 0.0:
		if is_instance_valid(_color_tween):
			_color_tween.kill()
		_shatter_pillar(hit_pos)
		return

	var p_scale := lerpf(0.85, 1.25, 1.0 - (_hp / _max_hp))
	var gp := AudioStreamPlayer.new()
	gp.bus = &"SFX"
	gp.stream = SFX._sounds.get("pillar_growl")
	gp.pitch_scale = p_scale
	gp.volume_db = 1.0
	get_tree().current_scene.add_child(gp)
	gp.play()
	gp.finished.connect(gp.queue_free)

	if _hp > 2.0:
		if is_instance_valid(_color_tween):
			_color_tween.kill()
		_set_mat_color(_line_mat, WHITE_LINE_COLOR)
		_set_mat_color(_core_mat, WHITE_CORE_COLOR)
		_flash_timer = 0.16
	else:
		_flash_timer = 0.0
		_transition_to_hp_state()


func _spawn_hit_pulse_band(hit_pos: Vector3) -> void:
	# Spawns a bright white 34m collar around the pillar at the exact impact height!
	var band := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(cell_size * 1.08, 6.0, cell_size * 1.08)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(2.8, 2.8, 2.8, 0.95)
	box.material = mat
	band.mesh = box
	add_child(band)

	var local_hit := to_local(hit_pos)
	var clamped_y := clampf(local_hit.y, 4.0, pillar_length - 4.0)
	band.position = Vector3(0.0, clamped_y, 0.0)

	var tw := band.create_tween().set_parallel(true)
	tw.tween_property(band, "scale", Vector3(1.45, 2.4, 1.45), 0.24)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.24)
	tw.chain().tween_callback(band.queue_free)


func check_segment_hit(seg_a: Vector3, seg_b: Vector3) -> Variant:
	if _dying or not _launched:
		return null
	var inv := global_transform.affine_inverse()
	var local_a := inv * seg_a
	var local_b := inv * seg_b
	var half_w := (cell_size * 0.5) + 4.0

	if wobble_enabled:
		var seg_len := pillar_length / float(WOBBLE_SEGMENTS)
		for s in range(_wobble_colliders.size()):
			var col := _wobble_colliders[s]
			if not is_instance_valid(col):
				continue
			var c_pos := col.position
			var seg_aabb := AABB(
				c_pos - Vector3(half_w, seg_len * 0.55, half_w),
				Vector3(half_w * 2.0, seg_len * 1.1, half_w * 2.0)
			)
			var hit = seg_aabb.intersects_segment(local_a, local_b)
			if hit != null:
				return global_transform * (hit as Vector3)
		return null

	var aabb := AABB(Vector3(-half_w, -2.0, -half_w), Vector3(half_w * 2.0, pillar_length + 4.0, half_w * 2.0))
	var local_hit = aabb.intersects_segment(local_a, local_b)
	if local_hit != null:
		return global_transform * (local_hit as Vector3)
	return null


func take_missile_hit(hit_pos: Vector3) -> void:
	if _dying or not _launched:
		return
	_shatter_pillar(hit_pos)


func destroy_by_breach(hit_pos: Vector3) -> void:
	if _dying or not _launched:
		return
	_shatter_pillar(hit_pos, false)


func set_victory_wobble_amount(amount: float) -> void:
	if _core_mat is ShaderMaterial:
		(_core_mat as ShaderMaterial).set_shader_parameter("wobble_amount", amount)
	if _line_mat is ShaderMaterial:
		(_line_mat as ShaderMaterial).set_shader_parameter("wobble_amount", amount)
	if amount <= 0.001:
		wobble_enabled = false
		for s in range(_wobble_colliders.size()):
			var col := _wobble_colliders[s]
			if is_instance_valid(col):
				col.position = Vector3(0.0, _wobble_base_ys[s], 0.0)


func set_victory_wobble_speed(speed_val: float) -> void:
	if _core_mat is ShaderMaterial:
		(_core_mat as ShaderMaterial).set_shader_parameter("wobble_speed", speed_val)
	if _line_mat is ShaderMaterial:
		(_line_mat as ShaderMaterial).set_shader_parameter("wobble_speed", speed_val)


func destroy_for_victory() -> void:
	if _dying:
		return
	if not _launched:
		_dying = true
		_cleanup_and_free()
		return
	_shatter_pillar(global_position, false, false)


func _shatter_pillar(hit_pos: Vector3, award_score: bool = true, play_audio: bool = true) -> void:
	if _dying or not _launched:
		return
	_dying = true
	if play_audio:
		SFX.play("pillar_growl", 4.0, 0.02)

	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if award_score and is_instance_valid(hud) and hud.has_method("add_score"):
		hud.add_score(300)

	var grid := get_tree().current_scene.get_node_or_null("GridFloor")
	if is_instance_valid(grid) and grid.has_method("on_pillar_destroyed"):
		grid.on_pillar_destroyed()

	var tw := create_tween()
	tw.tween_interval(0.10)
	tw.tween_method(func(t: float) -> void:
		_set_mat_color(_line_mat, _get_mat_color(_line_mat).lerp(Color(2.4, 0.75, 0.1), t))
		_set_mat_color(_core_mat, _get_mat_color(_core_mat).lerp(Color(0.65, 0.2, 0.02), t))
	, 0.0, 1.0, 0.22)
	tw.tween_method(func(t: float) -> void:
		_set_mat_color(_line_mat, Color(2.4, 0.75, 0.1).lerp(Color(3.2, 3.2, 3.2), t))
		_set_mat_color(_core_mat, Color(0.65, 0.2, 0.02).lerp(Color(2.8, 2.8, 2.8), t))
	, 0.0, 1.0, 0.14)
	tw.tween_callback(func() -> void:
		if play_audio:
			SFX.play("pillar_shatter", 4.0, 0.06)
		_spawn_glass_shards(hit_pos)
		_cleanup_and_free()
	)


func _deploy_enemy() -> void:
	if _dying or enemy_scene == null:
		return

	if get_parent().get("_lattice_collapsed") == true:
		return

	_deploying_enemy = true
	var hw := cell_size * 0.5
	var max_cell := mini(6, int(pillar_length / cell_size) - 2)
	var cell_idx := randi_range(1, maxi(1, max_cell))
	var local_dist := (float(cell_idx) + 0.5) * cell_size

	if not is_instance_valid(player):
		player = get_tree().current_scene.get_node_or_null("PlayerShip")

	var face_normals := [Vector3.BACK, Vector3.FORWARD, Vector3.RIGHT, Vector3.LEFT]
	var face_rotations := [
		Vector3.ZERO,
		Vector3(0.0, PI, 0.0),
		Vector3(0.0, PI * 0.5, 0.0),
		Vector3(0.0, -PI * 0.5, 0.0),
	]
	var face_index := randi_range(0, face_normals.size() - 1)
	if is_instance_valid(player):
		var face_origin := global_position + axis * local_dist
		var player_direction := (player.global_position - face_origin).normalized()
		var best_alignment := -INF
		for i in range(face_normals.size()):
			var candidate_world_normal: Vector3 = (global_transform.basis * face_normals[i]).normalized()
			var alignment: float = candidate_world_normal.dot(player_direction)
			if alignment > best_alignment:
				best_alignment = alignment
				face_index = i
	var local_normal: Vector3 = face_normals[face_index]
	var local_rot: Vector3 = face_rotations[face_index]

	var port_root := Node3D.new()
	port_root.position = (local_normal * (hw + 0.08)) + Vector3(0.0, local_dist, 0.0)
	port_root.rotation = local_rot
	add_child(port_root)
	if wobble_enabled:
		_wobble_ports.append({
			"root": port_root,
			"base_position": port_root.position,
		})

	var port_mat := StandardMaterial3D.new()
	port_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	port_mat.albedo_color = _settled_color.darkened(0.65)
	var aperture := MeshInstance3D.new()
	var aperture_quad := QuadMesh.new()
	aperture_quad.size = Vector2(cell_size * 0.96, cell_size * 0.96)
	aperture_quad.material = port_mat
	aperture.mesh = aperture_quad
	aperture.position.z = -0.02
	port_root.add_child(aperture)

	var beam_length := 42.0
	var beam_mat := ShaderMaterial.new()
	var cache_owner := get_tree().current_scene
	if not is_instance_valid(cache_owner):
		cache_owner = self
	var beam_shader: Shader = cache_owner.get_meta(&"_cached_port_beam_shader") as Shader if cache_owner.has_meta(&"_cached_port_beam_shader") else null
	if beam_shader == null:
		beam_shader = Shader.new()
		beam_shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform vec4 beam_color : source_color;
uniform float beam_alpha = 0.0;
uniform float beam_length = 42.0;
varying float axial_fade;
void vertex() {
	float along_beam = clamp((VERTEX.z + beam_length * 0.5) / beam_length, 0.0, 1.0);
	axial_fade = 1.0 - smoothstep(0.12, 1.0, along_beam);
}
void fragment() {
	vec3 hdr_color = beam_color.rgb * 5.0;
	ALBEDO = hdr_color;
	EMISSION = hdr_color;
	ALPHA = beam_alpha * axial_fade;
}
"""
		cache_owner.set_meta(&"_cached_port_beam_shader", beam_shader)
	beam_mat.shader = beam_shader

	var beam_root := Node3D.new()
	beam_root.position.z = 0.08
	beam_root.scale = Vector3(1.0, 1.0, 0.01)
	port_root.add_child(beam_root)
	var beam_mesh := MeshInstance3D.new()
	var beam_box := BoxMesh.new()
	beam_box.size = Vector3(cell_size * 0.84, cell_size * 0.84, beam_length)
	beam_box.material = beam_mat
	beam_mesh.mesh = beam_box
	beam_mesh.position.z = beam_length * 0.5
	beam_root.add_child(beam_mesh)

	var port_light := SpotLight3D.new()
	port_light.position.z = 0.18
	port_light.rotation.y = PI
	port_light.light_color = _settled_color
	port_light.light_energy = 0.0
	port_light.spot_range = beam_length
	port_light.spot_angle = 18.0
	port_light.shadow_enabled = false
	port_root.add_child(port_light)

	var door_mat := StandardMaterial3D.new()
	door_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	door_mat.albedo_color = Color(0.005, 0.005, 0.008, 1.0)
	var door_left := MeshInstance3D.new()
	var door_right := MeshInstance3D.new()
	for door in [door_left, door_right]:
		var door_quad := QuadMesh.new()
		door_quad.size = Vector2(cell_size * 0.48, cell_size * 0.96)
		door_quad.material = door_mat
		door.mesh = door_quad
		door.position.z = 0.02
		port_root.add_child(door)
	var left_closed := Vector3(-cell_size * 0.24, 0.0, 0.02)
	var right_closed := Vector3(cell_size * 0.24, 0.0, 0.02)
	var left_open := Vector3(-cell_size * 0.76, 0.0, 0.02)
	var right_open := Vector3(cell_size * 0.76, 0.0, 0.02)
	door_left.position = left_closed
	door_right.position = right_closed
	SFX.play("port_open", 2.5, 0.06)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(door_left, "position", left_open, PORT_OPEN_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(door_right, "position", right_open, PORT_OPEN_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(beam_root, "scale", Vector3.ONE, PORT_OPEN_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(t: float) -> void:
		if is_instance_valid(port_mat):
			port_mat.albedo_color = _settled_color.darkened(0.65).lerp(Color(3.2, 3.2, 3.2), pow(t, 1.3))
		if is_instance_valid(beam_mat):
			beam_mat.set_shader_parameter("beam_alpha", lerpf(0.0, 0.34, pow(t, 1.2)))
		if is_instance_valid(port_light):
			port_light.light_energy = lerpf(0.0, 7.0, pow(t, 1.2))
	, 0.0, 1.0, PORT_OPEN_TIME)
	tw.chain().tween_interval(SPIT_CHARGE_TIME)
	tw.chain().tween_callback(func() -> void:
		_deploying_enemy = false
		var world_port_pos := port_root.global_position if is_instance_valid(port_root) else (global_position + axis * local_dist)
		var world_normal := (global_transform.basis * local_normal).normalized()
		if _dying:
			return

		SFX.play("pillar_spit", 2.0, 0.1)
		if not is_instance_valid(player):
			player = get_tree().current_scene.get_node_or_null("PlayerShip")

		# Pick a weighted wave from the sector's enemy_waves, avoiding repeating the last deployed type
		var enemy_script: GDScript = load("res://scripts/enemy.gd")
		var lvl_data := GameData.get_level_data()
		var waves: Array = lvl_data.get("enemy_waves", [])
		var chosen_wave: Dictionary = {}
		if not waves.is_empty():
			var pool: Array = []
			for w in waves:
				if str(w.get("type", "")) != _last_deployed_enemy_type or waves.size() == 1:
					for _k in range(maxi(1, int(w.get("weight", 1)))):
						pool.append(w)
			if pool.is_empty():
				pool = waves.duplicate()
			chosen_wave = pool.pick_random()

		var chosen_type := str(chosen_wave.get("type", "quad"))
		_last_deployed_enemy_type = chosen_type
		var chosen_entry: Dictionary = enemy_script.ENEMY_CATALOG[0]
		for item: Dictionary in enemy_script.ENEMY_CATALOG:
			if str(item.get("name", "")) == chosen_type:
				chosen_entry = item
				break
		var catalog_idx: int = enemy_script.ENEMY_CATALOG.find(chosen_entry)
		var level_cap := int(lvl_data.get("max_active_enemies", MAX_ACTIVE_ENEMIES))
		var remaining_slots := maxi(1, level_cap - get_tree().get_nodes_in_group("enemy_drone").size())
		var squad_count := mini(maxi(1, int(chosen_wave.get("count", 1))), remaining_slots)

		# Build a crisp V-formation basis aligned with the glowing port normal
		var port_right := world_normal.cross(Vector3.UP).normalized()
		if port_right.length_squared() < 0.01:
			port_right = Vector3.RIGHT
		var port_up := port_right.cross(world_normal).normalized()

		var chosen_scene_path := str(chosen_entry.get("scene_path", ""))
		var chosen_scene: PackedScene = (load(chosen_scene_path) as PackedScene) if chosen_scene_path != "" else enemy_scene
		for i in range(squad_count):
			if _dying or not is_instance_valid(self):
				break
			var enemy: Area3D = chosen_scene.instantiate()
			enemy.set("debug_catalog_index", catalog_idx)
			get_parent().add_child(enemy)

			# V-formation lateral & vertical offsets inside the glowing port aperture
			var side_dir := -1.0 if (i % 2 == 1) else 1.0
			var rank := float((i + 1) / 2)
			var lateral_off := port_right * (side_dir * rank * 5.2) if i > 0 else Vector3.ZERO
			var vert_off := port_up * ((rank * 2.2) - 1.0) if i > 0 else Vector3.ZERO
			var trail_off := -world_normal * (rank * 3.5)

			var spawn_pos := world_port_pos + world_normal * 2.8 + lateral_off + vert_off + trail_off
			enemy.global_position = spawn_pos

			if enemy.has_method("set_spit_velocity"):
				var target_p := player.global_position if is_instance_valid(player) else (spawn_pos + world_normal * 25.0)
				var launch_dir := (world_normal * 0.72 + (target_p - spawn_pos).normalized() * 0.35).normalized()
				enemy.set_spit_velocity(launch_dir * 10.0)

			# Let each squad member clear the aperture before deploying the next.
			if i < squad_count - 1:
				await get_tree().create_timer(0.35, false).timeout

		if is_instance_valid(port_root):
			var close_tw := port_root.create_tween().set_parallel(true)
			close_tw.tween_property(door_left, "position", left_closed, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			close_tw.tween_property(door_right, "position", right_closed, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			close_tw.tween_property(beam_root, "scale", Vector3(1.0, 1.0, 0.01), 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
			close_tw.tween_method(func(ct: float) -> void:
				if is_instance_valid(port_mat):
					port_mat.albedo_color = Color(3.2, 3.2, 3.2).lerp(_settled_color.darkened(0.65), ct)
				if is_instance_valid(beam_mat):
					beam_mat.set_shader_parameter("beam_alpha", lerpf(0.34, 0.0, ct))
				if is_instance_valid(port_light):
					port_light.light_energy = lerpf(7.0, 0.0, ct)
			, 0.0, 1.0, 0.65)
			close_tw.chain().tween_callback(port_root.queue_free)
	)


func _spawn_glass_shards(hit_pos: Vector3) -> void:
	const SHARD_COUNT := 30
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.75, 0.96, 1.0, 0.85)

	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = quad
	mm.instance_count = SHARD_COUNT

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	get_tree().current_scene.add_child(mmi)
	mmi.global_position = hit_pos

	var spread := cell_size * 0.45
	var positions: Array[Vector3] = []
	var velocities: Array[Vector3] = []
	var rotations: Array[Vector3] = []
	var spins: Array[Vector3] = []
	var sizes: Array[float] = []

	for i in range(SHARD_COUNT):
		var p := Vector3(randf_range(-spread, spread), randf_range(-spread, spread), randf_range(-spread, spread))
		var r := Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		var sz := randf_range(4.5, 10.0)
		positions.append(p)
		velocities.append(Vector3(randf_range(-1, 1), randf_range(-0.4, 0.9), randf_range(-1, 1)).normalized() * randf_range(28.0, 68.0))
		rotations.append(r)
		spins.append(Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8)))
		sizes.append(sz)
		mm.set_instance_transform(i, Transform3D(Basis.from_euler(r).scaled(Vector3.ONE * sz), p))

	var tw := mmi.create_tween()
	tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(mmi):
			return
		mat.albedo_color.a = lerpf(0.9, 0.0, pow(t, 1.4))
		var scale_mult := lerpf(1.0, 0.25, t)
		for i in range(SHARD_COUNT):
			var v := velocities[i]
			var p := positions[i] + v * 0.016
			v.y -= 24.0 * 0.016
			var r := rotations[i] + spins[i] * 0.016
			velocities[i] = v
			positions[i] = p
			rotations[i] = r
			mm.set_instance_transform(i, Transform3D(Basis.from_euler(r).scaled(Vector3.ONE * (sizes[i] * scale_mult)), p))
	, 0.0, 1.0, 1.25)
	tw.tween_callback(mmi.queue_free)


func _build_wireframe() -> ImmediateMesh:
	var imm := ImmediateMesh.new()
	imm.surface_begin(Mesh.PRIMITIVE_LINES)
	var hw := cell_size * 0.5
	var c0 := Vector3(-hw, 0.0, -hw)
	var c1 := Vector3(hw, 0.0, -hw)
	var c2 := Vector3(hw, 0.0, hw)
	var c3 := Vector3(-hw, 0.0, hw)

	var v_segs := 24 if wobble_enabled else 1
	for corner in [c0, c1, c2, c3]:
		var top_pt := Vector3(corner.x, pillar_length, corner.z)
		for s in range(v_segs):
			var u0 := float(s) / float(v_segs)
			var u1 := float(s + 1) / float(v_segs)
			imm.surface_add_vertex(corner.lerp(top_pt, u0))
			imm.surface_add_vertex(corner.lerp(top_pt, u1))

	for r in range(1, int(pillar_length / cell_size) + 1):
		var y := Vector3(0.0, r * cell_size, 0.0)
		imm.surface_add_vertex(c0 + y)
		imm.surface_add_vertex(c1 + y)
		imm.surface_add_vertex(c1 + y)
		imm.surface_add_vertex(c2 + y)
		imm.surface_add_vertex(c2 + y)
		imm.surface_add_vertex(c3 + y)
		imm.surface_add_vertex(c3 + y)
		imm.surface_add_vertex(c0 + y)
	imm.surface_end()
	return imm


func _crush_enemies_in_rise_path() -> void:
	var inv := global_transform.affine_inverse()
	var half_w := (cell_size * 0.5) + 2.5
	for enemy_node in get_tree().get_nodes_in_group("enemy_drone").duplicate():
		if not is_instance_valid(enemy_node) or enemy_node.is_queued_for_deletion():
			continue
		var enemy := enemy_node as Node3D
		var enemy_r := float(enemy.call("_get_enemy_body_radius")) if enemy.has_method("_get_enemy_body_radius") else 3.0
		var local_pos := inv * enemy.global_position
		if (
			absf(local_pos.x) <= half_w + enemy_r
			and absf(local_pos.z) <= half_w + enemy_r
			and local_pos.y >= -enemy_r
			and local_pos.y <= pillar_length + enemy_r
		):
			if enemy.has_method("_die"):
				enemy.call("_die")
			else:
				enemy.queue_free()


func _cleanup_and_free() -> void:
	if is_instance_valid(_warn):
		_warn.queue_free()
	if on_freed.is_valid():
		on_freed.call(cell_key)
	queue_free()
