extends Node3D

var max_missiles: int = 8

var regular_missiles: int = 0
var homing_missiles: int = 0
var has_regular_mag: bool = false
var has_homing_mag: bool = false

var _missiles := Array()
var _next_pylon_idx: int = 0
var _fire_was_pressed: bool = false

const MISSILE_SCENE: PackedScene = preload("res://scenes/missile.tscn")
const PYLON_PATHS: Array[NodePath] = [
	^"Left/L1", ^"Right/R1", ^"Left/L2", ^"Right/R2",
	^"Left/L3", ^"Right/R3", ^"Left/L4", ^"Right/R4",
]

@onready var _ship: CharacterBody3D = get_parent()
@onready var _missiles_root: Node3D = get_node_or_null("../player_ship/Missiles")

@onready var _left_gun_marker: Marker3D = get_node("../player_ship/LeftMarker")
@onready var _right_gun_marker: Marker3D = get_node("../player_ship/RightMarker")

@onready var _hud := get_tree().current_scene.get_node_or_null("GameHUD")

var _pylons: Array[Node3D] = []
var _rearm_tokens: Array[int] = []


func _ready() -> void:
	max_missiles = maxi(int(_ship.get("missile_mag_capacity")), 1)
	has_regular_mag = "missiles" in GameData.unlocked_weapons
	has_homing_mag = "homing_missiles" in GameData.unlocked_weapons
	regular_missiles = clampi(GameData.regular_missiles, 0, max_missiles)
	homing_missiles = clampi(GameData.homing_missiles, 0, max_missiles)
	GameData.regular_missiles = regular_missiles
	GameData.homing_missiles = homing_missiles
	_collect_wing_pylons()
	_sync_wing_pylons(false)
	_sync_hud(false)


func _collect_wing_pylons() -> void:
	_pylons.clear()
	_rearm_tokens.clear()
	if not is_instance_valid(_missiles_root):
		return
	for pylon_path in PYLON_PATHS:
		var node := _missiles_root.get_node_or_null(pylon_path) as Node3D
		if is_instance_valid(node):
			_pylons.append(node)
			_rearm_tokens.append(0)


func _total_missiles() -> int:
	return regular_missiles + homing_missiles


func _pylon_has_round(pylon_idx: int) -> bool:
	var count := _pylons.size()
	if count <= 0:
		return false
	var total := _total_missiles()
	if total >= count:
		return true
	var offset := posmod(pylon_idx - _next_pylon_idx, count)
	return offset < total


func _sync_wing_pylons(animate_reveal: bool = false) -> void:
	if is_instance_valid(_missiles_root):
		_missiles_root.visible = _total_missiles() > 0
	for i in range(_pylons.size()):
		var pylon := _pylons[i]
		if not is_instance_valid(pylon):
			continue
		var has_round := _pylon_has_round(i)
		if has_round and not pylon.visible and animate_reveal and is_instance_valid(_ship) and _ship.has_method("reveal_weapon_attachment"):
			_ship.reveal_weapon_attachment(pylon, Color(0.2, 0.85, 1.0), true)
		else:
			pylon.visible = has_round


func _schedule_pylon_rearm(pylon_idx: int) -> void:
	if pylon_idx < 0 or pylon_idx >= _pylons.size():
		return
	var pylon := _pylons[pylon_idx]
	if not is_instance_valid(pylon):
		return
	pylon.visible = false

	if not _pylon_has_round(pylon_idx):
		return

	_rearm_tokens[pylon_idx] += 1
	var token := _rearm_tokens[pylon_idx]

	get_tree().create_timer(0.32).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(pylon):
			return
		if token != _rearm_tokens[pylon_idx]:
			return
		if not _pylon_has_round(pylon_idx):
			return
		pylon.visible = true
		var base_scale := Vector3.ONE
		pylon.scale = Vector3.ONE * 0.08
		var tw := create_tween()
		tw.tween_property(pylon, "scale", base_scale * 1.15, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(pylon, "scale", base_scale, 0.08)
	)


func _physics_process(delta: float) -> void:
	var pressed := Input.is_action_pressed("fire_missile") or Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)

	# Ignore held fire input during the ship fly-in intro.
	if is_instance_valid(_ship) and _ship.get("_intro_timer") > 0.0:
		_fire_was_pressed = pressed
		_update_missiles(delta)
		return

	if pressed and not _fire_was_pressed:
		if not ("laser" in GameData.unlocked_weapons):
			SFX.play("dry_fire", -2.0, 0.0)
		else:
			var locked_target: Area3D = _ship.get_locked_target() if is_instance_valid(_ship) else null
			if is_instance_valid(locked_target) and homing_missiles > 0:
				homing_missiles -= 1
				GameData.homing_missiles = homing_missiles
				_sync_hud(false)
				_launch(locked_target, true)
			elif regular_missiles > 0:
				regular_missiles -= 1
				GameData.regular_missiles = regular_missiles
				_sync_hud(false)
				_launch(null, false)
			elif homing_missiles > 0:
				homing_missiles -= 1
				GameData.homing_missiles = homing_missiles
				_sync_hud(false)
				_launch(null, true)
			else:
				SFX.play("dry_fire", -2.0, 0.0)

	_fire_was_pressed = pressed
	_update_missiles(delta)


func _launch(target: Area3D, is_homing: bool) -> void:
	var pylon_count := _pylons.size()
	var pylon_idx := posmod(_next_pylon_idx, maxi(pylon_count, 1))
	if pylon_count > 0:
		_next_pylon_idx = posmod(_next_pylon_idx + 1, pylon_count)

	var pylon: Node3D = _pylons[pylon_idx] if pylon_count > 0 else null
	var is_left := (pylon_idx % 2) == 0
	var fallback_gun := _left_gun_marker if is_left else _right_gun_marker
	var spawn_pos := pylon.global_position if is_instance_valid(pylon) else fallback_gun.global_position

	# Hide fired wing pylon & schedule re-arm from magazine
	if pylon_count > 0:
		_schedule_pylon_rearm(pylon_idx)

	var missile := MISSILE_SCENE.instantiate() as Node3D
	get_tree().current_scene.add_child(missile)
	var spawn_scale := Vector3.ONE * 2.2
	missile.global_transform = pylon.global_transform if is_instance_valid(pylon) else Transform3D(Basis(), spawn_pos)
	missile.scale = spawn_scale
	_boost_missile_visibility(missile, Color("#ff6b35") if is_homing else Color("#00bbf9"))

	var ship_fwd := -_ship.global_transform.basis.z.normalized()
	var ship_right := _ship.global_transform.basis.x.normalized()
	var ship_up := _ship.global_transform.basis.y.normalized()

	var cam := _ship.get_node_or_null("Camera3D") as Camera3D
	var aim_point := spawn_pos + (ship_fwd * 320.0)
	if is_instance_valid(cam):
		aim_point = cam.global_position + (-cam.global_transform.basis.z * 320.0)

	var boost_dir := (aim_point - spawn_pos).normalized()
	if is_instance_valid(target):
		var side_sign := -1.0 if is_left else 1.0
		boost_dir = (boost_dir + ship_right * (0.18 * side_sign) + ship_up * 0.06).normalized()

	# Detach nearly level with a slight outward kick; gravity drops it a few meters below the wing
	var side_kick := (-1.0 if is_left else 1.0) * randf_range(0.06, 0.14)
	var drop_dir := (ship_fwd * 0.96 - ship_up * 0.16 + ship_right * side_kick).normalized()
	var roll_angle := 0.0
	var roll_rate := (1.0 if is_left else -1.0) * 3.2

	missile.look_at(spawn_pos + drop_dir, ship_up)
	missile.scale = spawn_scale

	# Eye-style ImmediateMesh propulsion ribbon trail (cyan-blue for regular, amber-orange for homing)
	var trail_col := Color("#00bbf9") if not is_homing else Color("#ff8822")
	var trail_mesh := ImmediateMesh.new()
	var trail_node := MeshInstance3D.new()
	trail_node.mesh = trail_mesh
	trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var trail_mat := StandardMaterial3D.new()
	trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	trail_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	trail_mat.vertex_color_use_as_albedo = true
	trail_mat.albedo_color = trail_col
	trail_node.material_override = trail_mat
	get_tree().current_scene.add_child(trail_node)

	var trail_points: Array[Vector3] = []
	var exhaust_marker := missile.get_node_or_null("Exhaust") as Marker3D

	var launch_speed := float(_ship.get("homing_launch_speed" if is_homing else "missile_launch_speed"))
	var max_speed := float(_ship.get("homing_speed" if is_homing else "missile_speed"))
	var acceleration := float(_ship.get("homing_acceleration" if is_homing else "missile_acceleration"))
	var drop_duration := maxf(float(_ship.get("homing_guidance_delay" if is_homing else "missile_acceleration_delay")), 0.34)
	var missile_turn_rate := float(_ship.get("homing_turn_rate")) if is_homing else 0.0
	var damage := int(_ship.get("homing_damage" if is_homing else "missile_damage"))
	var lifetime := float(_ship.get("homing_lifetime" if is_homing else "missile_lifetime"))

	# Hang slightly ahead of the camera while dropping ~3.5m below the wing before ignition
	var drop_vel: Vector3 = _ship.velocity + (ship_fwd * 14.0) - (ship_up * 11.0) + (ship_right * (side_kick * 10.0))
	_missiles.append({
		"node": missile,
		"exhaust": exhaust_marker,
		"trail_mesh": trail_mesh,
		"trail_node": trail_node,
		"trail_points": trail_points,
		"trail_color": trail_col,
		"vel": drop_vel,
		"flight_dir": drop_dir,
		"drop_up": ship_up,
		"spawn_scale": spawn_scale,
		"boost_dir": boost_dir,
		"boost_ignited": false,
		"launch_speed": launch_speed,
		"roll_angle": roll_angle,
		"roll_rate": roll_rate,
		"target": target,
		"age": 0.0,
		"life": lifetime,
		"max_speed": max_speed,
		"acceleration": acceleration,
		"acceleration_delay": drop_duration,
		"turn_rate": missile_turn_rate,
		"damage": damage,
	})


func reload_missiles(homing: bool) -> void:
	var was_empty := _total_missiles() <= 0
	if homing:
		if not ("homing_missiles" in GameData.unlocked_weapons):
			GameData.unlocked_weapons.append("homing_missiles")
		has_homing_mag = true
		homing_missiles = max_missiles
		GameData.homing_missiles = homing_missiles
	else:
		if not ("missiles" in GameData.unlocked_weapons):
			GameData.unlocked_weapons.append("missiles")
		has_regular_mag = true
		regular_missiles = max_missiles
		GameData.regular_missiles = regular_missiles
	_sync_wing_pylons(was_empty)
	_sync_hud(true)
	SFX.play("lock_on", 3.5 if homing else 2.0, 0.0)


func fill_all_magazines() -> void:
	var was_empty := _total_missiles() <= 0
	if not ("missiles" in GameData.unlocked_weapons):
		GameData.unlocked_weapons.append("missiles")
	if not ("homing_missiles" in GameData.unlocked_weapons):
		GameData.unlocked_weapons.append("homing_missiles")
	has_regular_mag = true
	has_homing_mag = true
	regular_missiles = max_missiles
	homing_missiles = max_missiles
	GameData.regular_missiles = regular_missiles
	GameData.homing_missiles = homing_missiles
	_sync_wing_pylons(was_empty)
	_sync_hud(true)


func _sync_hud(just_collected: bool) -> void:
	if is_instance_valid(_hud) and _hud.has_method("update_missile_magazines"):
		_hud.update_missile_magazines(
			regular_missiles, max_missiles, has_regular_mag,
			homing_missiles, max_missiles, has_homing_mag,
			just_collected
		)

func _update_missiles(delta: float) -> void:
	var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
	for i in range(_missiles.size() - 1, -1, -1):
		var m: Dictionary = _missiles.get(i)
		if not is_instance_valid(m.get("node")):
			_free_missile_entry(m)
			_missiles.remove_at(i)
			continue

		var node: Node3D = m.get("node")
		var old_pos := node.global_position
		var vel: Vector3 = m.get("vel")
		m["age"] += delta
		m["life"] -= delta

		var drop_delay := float(m.get("acceleration_delay", 0.22))
		var dir: Vector3 = (m.get("flight_dir", Vector3.FORWARD) as Vector3).normalized()
		if m["age"] <= drop_delay:
			# Phase 1: Drop along ship-local down so banked launches still clear the wing
			var drop_up: Vector3 = m.get("drop_up", Vector3.UP)
			vel -= drop_up * (18.0 * delta)
			m["vel"] = vel
		else:
			# Phase 2: Ignite, swing nose onto aim/target, then whoosh
			if not bool(m.get("boost_ignited", false)):
				m["boost_ignited"] = true
				var ex := m.get("exhaust") as Marker3D
				var puff_pos := ex.global_position if is_instance_valid(ex) else old_pos
				_spawn_booster_ignition_puff(puff_pos, -dir, m.get("trail_color", Color("#00bbf9")))
				SFX.play("missile", -4.0, 0.08)

			var goal_dir: Vector3 = (m.get("boost_dir", dir) as Vector3).normalized()
			var turn_rate := 12.0
			var tgt = m.get("target")
			if is_instance_valid(tgt) and (tgt as Node).is_in_group("target"):
				var to_t := (tgt as Node3D).global_position - old_pos
				var dist := to_t.length()
				if dist > 0.01:
					goal_dir = to_t / dist
					turn_rate = maxf(float(m.get("turn_rate", 0.0)), 4.5) * (2.5 if dist < 18.0 else 1.0)

			dir = dir.slerp(goal_dir, clampf(turn_rate * delta, 0.0, 1.0)).normalized()
			m["flight_dir"] = dir

			var target_spd := maxf(float(m.get("max_speed", 82.0)), float(m.get("launch_speed", 162.0)))
			var spd := move_toward(vel.length(), target_spd, float(m.get("acceleration", 95.0)) * 2.4 * delta)
			vel = dir * spd
			m["vel"] = vel

		var new_pos := old_pos + vel * delta
		node.global_position = new_pos
		var roll_angle := float(m.get("roll_angle", 0.0))
		if bool(m.get("boost_ignited", false)):
			roll_angle += float(m.get("roll_rate", 0.0)) * delta
			m["roll_angle"] = roll_angle
		var nose_dir := dir if not bool(m.get("boost_ignited", false)) else (vel.normalized() if vel.length_squared() > 0.01 else dir)
		var up_ref := Vector3.UP if absf(nose_dir.y) < 0.95 else Vector3.RIGHT
		node.look_at(new_pos + nose_dir, up_ref)
		node.rotate_object_local(Vector3.FORWARD, roll_angle)
		node.scale = m.get("spawn_scale", Vector3.ONE)

		if bool(m.get("boost_ignited", false)):
			_update_missile_ribbon_trail(m)

		# 0. Check active Bonus bubbles (shooting pops & collects them)
		var collected_bonus := false
		for b in get_tree().get_nodes_in_group("bonus"):
			if is_instance_valid(b) and b is Node3D:
				var b_pos := (b as Node3D).global_position
				var r: float = b.get("hit_radius") if b.get("hit_radius") != null else 15.0
				if Geometry3D.get_closest_point_to_segment(b_pos, old_pos, new_pos).distance_to(b_pos) <= r:
					if b.has_method("collect"):
						b.collect()
					collected_bonus = true
					break
		if collected_bonus:
			_free_missile_entry(m)
			_missiles.remove_at(i)
			continue

		# 1. Check enemy / target hits
		var hit := _check_hit(old_pos, new_pos)
		if hit != null:
			if hit.has_method("register_hit"):
				hit.register_hit(old_pos, int(m.get("damage", 16)))
			elif spawner and spawner.has_method("destroy_target"):
				spawner.destroy_target(hit)
			_free_missile_entry(m)
			_missiles.remove_at(i)
			continue

		# 2. Check active GridPillars (1-hit instant shatter)
		var hit_pillar: Node = null
		var pillar_hit_pos: Vector3 = new_pos
		for p in get_tree().get_nodes_in_group("pillar"):
			if is_instance_valid(p) and p.has_method("check_segment_hit"):
				var res = p.check_segment_hit(old_pos, new_pos)
				if res != null:
					hit_pillar = p
					pillar_hit_pos = res
					break

		if hit_pillar != null:
			hit_pillar.take_missile_hit(pillar_hit_pos)
			_free_missile_entry(m)
			_missiles.remove_at(i)
			continue

		if m["life"] <= 0.0:
			_free_missile_entry(m)
			_missiles.remove_at(i)


func _free_missile_entry(m: Dictionary) -> void:
	var node := m.get("node") as Node
	if is_instance_valid(node):
		node.queue_free()
	var trail_node := m.get("trail_node") as Node3D
	if is_instance_valid(trail_node):
		var tw := trail_node.create_tween()
		tw.tween_interval(0.18)
		tw.tween_callback(trail_node.queue_free)


func _update_missile_ribbon_trail(m: Dictionary) -> void:
	var trail_mesh := m.get("trail_mesh") as ImmediateMesh
	var trail_node := m.get("trail_node") as MeshInstance3D
	var node := m.get("node") as Node3D
	if trail_mesh == null or not is_instance_valid(trail_node) or not is_instance_valid(node):
		return

	var exhaust := m.get("exhaust") as Marker3D
	var exhaust_pos := exhaust.global_position if is_instance_valid(exhaust) else (node.global_position + node.global_transform.basis.z * 0.35)
	var points: Array[Vector3] = m.get("trail_points")
	if points.is_empty() or points[0].distance_squared_to(exhaust_pos) > 0.25:
		points.push_front(exhaust_pos)
		if points.size() > 16:
			points.pop_back()

	trail_mesh.clear_surfaces()
	if points.size() < 2:
		return

	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if is_instance_valid(cam) else exhaust_pos + Vector3.UP * 20.0
	var base_col: Color = m.get("trail_color", Color("#00bbf9"))

	trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var total := float(points.size() - 1)
	for idx in range(points.size()):
		var t := 1.0 - (float(idx) / total)
		var p := points[idx]
		var tangent := (points[maxi(0, idx - 1)] - points[mini(points.size() - 1, idx + 1)]).normalized()
		if tangent.length_squared() < 0.01:
			tangent = Vector3.FORWARD
		var to_cam := (cam_pos - p).normalized()
		var side := tangent.cross(to_cam).normalized() * (0.42 * t)
		var col := Color(base_col.r, base_col.g, base_col.b, t * 0.85)
		trail_mesh.surface_set_color(col)
		trail_mesh.surface_add_vertex(p - side)
		trail_mesh.surface_set_color(col)
		trail_mesh.surface_add_vertex(p + side)
	trail_mesh.surface_end()


func _boost_missile_visibility(root: Node, accent: Color) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		mi.visible = true
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("#e8eef5")
		mat.emission_enabled = true
		mat.emission = accent
		mat.emission_energy_multiplier = 1.15
		mat.roughness = 0.35
		mi.material_override = mat

func _spawn_booster_ignition_puff(pos: Vector3, back_dir: Vector3, color: Color) -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return

	# 1. Bright core ignition flash sphere
	var flash_sphere := SphereMesh.new()
	flash_sphere.radius = 0.55
	flash_sphere.height = 1.1
	flash_sphere.radial_segments = 10
	flash_sphere.rings = 6
	var flash_mat := StandardMaterial3D.new()
	flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flash_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	flash_mat.albedo_color = Color(color.r, color.g, color.b, 0.95)
	flash_sphere.material = flash_mat
	var flash_node := MeshInstance3D.new()
	flash_node.mesh = flash_sphere
	flash_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	scene.add_child(flash_node)
	flash_node.global_position = pos

	var f_tw := flash_node.create_tween().set_parallel(true)
	f_tw.tween_property(flash_node, "scale", Vector3.ONE * 2.2, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	f_tw.tween_property(flash_mat, "albedo_color:a", 0.0, 0.12)
	f_tw.chain().tween_callback(flash_node.queue_free)

	# 2. Expanding translucent exhaust smoke puffs kicked backward
	for i in range(3):
		var puff_sphere := SphereMesh.new()
		puff_sphere.radius = randf_range(0.45, 0.7)
		puff_sphere.height = puff_sphere.radius * 2.0
		puff_sphere.radial_segments = 8
		puff_sphere.rings = 5
		var puff_mat := StandardMaterial3D.new()
		puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		puff_mat.albedo_color = Color(0.78, 0.82, 0.88, 0.42)
		puff_sphere.material = puff_mat
		var puff_node := MeshInstance3D.new()
		puff_node.mesh = puff_sphere
		puff_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		scene.add_child(puff_node)

		var jitter := Vector3(randf_range(-0.35, 0.35), randf_range(-0.35, 0.35), randf_range(-0.35, 0.35))
		puff_node.global_position = pos + back_dir * (0.25 * float(i)) + jitter
		var drift_end := puff_node.global_position + (back_dir * randf_range(2.2, 4.0)) + jitter * 1.8
		var life := randf_range(0.24, 0.36)

		var p_tw := puff_node.create_tween().set_parallel(true)
		p_tw.tween_property(puff_node, "global_position", drift_end, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		p_tw.tween_property(puff_node, "scale", Vector3.ONE * randf_range(2.4, 3.2), life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		p_tw.tween_property(puff_mat, "albedo_color:a", 0.0, life)
		p_tw.chain().tween_callback(puff_node.queue_free)


func _check_hit(a: Vector3, b: Vector3) -> Area3D:
	for t in get_tree().get_nodes_in_group("target"):
		if not is_instance_valid(t) or not (t is Area3D):
			continue
		var area := t as Area3D
		var r := 10.5 if area.is_in_group("enemy_drone") else 4.8
		if area.has_method("get_hit_radius"):
			r = float(area.call("get_hit_radius"))
		if Geometry3D.get_closest_point_to_segment(area.global_position, a, b).distance_to(area.global_position) <= r:
			return area
	return null
