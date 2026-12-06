extends Node3D

var max_missiles: int = 8

var regular_missiles: int = 0
var homing_missiles: int = 0
var has_regular_mag: bool = false
var has_homing_mag: bool = false

var _missiles := Array()
var _next_left: bool = true
var _fire_was_pressed: bool = false

const MISSILE_SCENE: PackedScene = preload("res://scenes/missile.tscn")

@onready var _ship: CharacterBody3D = get_parent()
@onready var _left_pylon: Node3D = get_node_or_null("../player_ship/missileL")
@onready var _right_pylon: Node3D = get_node_or_null("../player_ship/missileR")

@onready var _left_gun_marker: Marker3D = get_node("../player_ship/LaserGuns/LeftMarker")
@onready var _right_gun_marker: Marker3D = get_node("../player_ship/LaserGuns/RightMarker")

@onready var _hud := get_tree().current_scene.get_node_or_null("GameHUD")

var _rearm_left_token: int = 0
var _rearm_right_token: int = 0


func _ready() -> void:
	max_missiles = maxi(int(_ship.get("missile_mag_capacity")), 1)
	has_regular_mag = "missiles" in GameData.unlocked_weapons
	has_homing_mag = "homing_missiles" in GameData.unlocked_weapons
	regular_missiles = clampi(GameData.regular_missiles, 0, max_missiles)
	homing_missiles = clampi(GameData.homing_missiles, 0, max_missiles)
	GameData.regular_missiles = regular_missiles
	GameData.homing_missiles = homing_missiles
	_sync_wing_pylons(false)
	_sync_hud(false)


func _total_missiles() -> int:
	return regular_missiles + homing_missiles


func _sync_wing_pylons(animate_reveal: bool = false) -> void:
	var total := _total_missiles()
	var left_has := total >= 2 or (total == 1 and _next_left)
	var right_has := total >= 2 or (total == 1 and not _next_left)

	if is_instance_valid(_left_pylon):
		if left_has and not _left_pylon.visible and animate_reveal and is_instance_valid(_ship) and _ship.has_method("reveal_weapon_attachment"):
			_ship.reveal_weapon_attachment(_left_pylon, Color(0.2, 0.85, 1.0), true)
		else:
			_left_pylon.visible = left_has

	if is_instance_valid(_right_pylon):
		if right_has and not _right_pylon.visible and animate_reveal and is_instance_valid(_ship) and _ship.has_method("reveal_weapon_attachment"):
			_ship.reveal_weapon_attachment(_right_pylon, Color(0.2, 0.85, 1.0), true)
		else:
			_right_pylon.visible = right_has


func _schedule_pylon_rearm(is_left: bool) -> void:
	var pylon := _left_pylon if is_left else _right_pylon
	if not is_instance_valid(pylon):
		return
	pylon.visible = false

	# Only re-arm if enough missiles remain in the magazine for this pylon
	var total := _total_missiles()
	var should_rearm := total >= 2 or (total == 1 and _next_left == is_left)
	if not should_rearm:
		return

	if is_left:
		_rearm_left_token += 1
	else:
		_rearm_right_token += 1
	var token := _rearm_left_token if is_left else _rearm_right_token

	get_tree().create_timer(0.32).timeout.connect(func() -> void:
		if not is_instance_valid(self) or not is_instance_valid(pylon):
			return
		var active_token := _rearm_left_token if is_left else _rearm_right_token
		if token != active_token:
			return
		var cur_total := _total_missiles()
		if cur_total <= 0 or (cur_total == 1 and _next_left != is_left):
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
	var fire_left := _next_left
	_next_left = not _next_left

	var pylon := _left_pylon if fire_left else _right_pylon
	var fallback_gun := _left_gun_marker if fire_left else _right_gun_marker
	var spawn_pos := pylon.global_position if is_instance_valid(pylon) else fallback_gun.global_position

	# Hide fired wing pylon & schedule re-arm from magazine
	_schedule_pylon_rearm(fire_left)

	var missile := MISSILE_SCENE.instantiate() as Node3D
	get_tree().current_scene.add_child(missile)
	missile.global_position = spawn_pos

	var cam := _ship.get_node_or_null("Camera3D") as Camera3D
	var aim_point := spawn_pos + (-_ship.global_transform.basis.z * 320.0)
	if is_instance_valid(cam):
		aim_point = cam.global_position + (-cam.global_transform.basis.z * 320.0)

	var forward := (aim_point - spawn_pos).normalized()
	if is_instance_valid(target):
		var wing_out := _ship.global_transform.basis.x * (-0.28 if fire_left else 0.28)
		var lift_up := _ship.global_transform.basis.y * 0.12
		forward = (forward + wing_out + lift_up).normalized()

	missile.look_at(spawn_pos + forward, Vector3.UP)

	# Eye-style ImmediateMesh propulsion ribbon trail (cyan-blue for regular, amber-blue for homing)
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
	var acceleration_delay := float(_ship.get("homing_guidance_delay" if is_homing else "missile_acceleration_delay"))
	var missile_turn_rate := float(_ship.get("homing_turn_rate")) if is_homing else 0.0
	var damage := int(_ship.get("homing_damage" if is_homing else "missile_damage"))
	var lifetime := float(_ship.get("homing_lifetime" if is_homing else "missile_lifetime"))
	var init_vel: Vector3 = (_ship.velocity * 0.25) + (forward * launch_speed)
	_missiles.append({
		"node": missile,
		"exhaust": exhaust_marker,
		"trail_mesh": trail_mesh,
		"trail_node": trail_node,
		"trail_points": trail_points,
		"trail_color": trail_col,
		"vel": init_vel,
		"target": target,
		"age": 0.0,
		"life": lifetime,
		"max_speed": max_speed,
		"acceleration": acceleration,
		"acceleration_delay": acceleration_delay,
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

		if m["age"] > float(m.get("acceleration_delay", 0.16)):
			var spd := move_toward(vel.length(), float(m.get("max_speed", 82.0)), float(m.get("acceleration", 95.0)) * delta)
			var dir := vel.normalized()
			var tgt = m.get("target")
			if is_instance_valid(tgt) and (tgt as Node).is_in_group("target"):
				var to_t := (tgt as Node3D).global_position - old_pos
				var dist := to_t.length()
				if dist > 0.01:
					var rate := float(m.get("turn_rate", 0.0)) * (2.5 if dist < 18.0 else 1.0)
					dir = dir.slerp(to_t / dist, clampf(rate * delta, 0.0, 1.0)).normalized()
			vel = dir * spd
			m["vel"] = vel

		var new_pos := old_pos + vel * delta
		node.global_position = new_pos
		if vel.length_squared() > 0.01:
			node.look_at(new_pos + vel.normalized(), Vector3.UP)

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
