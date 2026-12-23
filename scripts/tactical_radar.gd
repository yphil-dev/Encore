class_name TacticalRadar
extends Control

@export var show_pillars: bool = false

const RADAR_RADIUS: float = 82.0
const RADAR_RANGE: float = 320.0 # World meters covered by scanner disc

var _player: Node3D
var _camera: Camera3D

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(_delta: float) -> void:
	if not is_instance_valid(_player):
		_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	if not is_instance_valid(_camera):
		_camera = get_viewport().get_camera_3d()
	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(_player):
		return

	var vp_size := get_viewport_rect().size
	var center := Vector2(vp_size.x * 0.5, vp_size.y - RADAR_RADIUS - 22.0)

	# 1. Draw Elite-style tilted 3D scanner disc background & rings
	_draw_scanner_grid(center)

	var ship_pos := _player.global_position
	var inv_basis := _player.global_transform.basis.inverse()

	# 2b. Plot Exo cores (warm amber-orange dots with vertical elevation stalks)
	var exo_nodes := get_tree().get_nodes_in_group("exo")
	var valid_exos: Array[Node3D] = []
	for a in exo_nodes:
		if is_instance_valid(a) and (a is Node3D) and not a.is_queued_for_deletion():
			valid_exos.append(a as Node3D)

	# Exos remain hidden until only the final target is left.
	if valid_exos.size() == 1:
		var exo_node := valid_exos[0]
		var blink_index := int(float(Time.get_ticks_msec()) / 120.0) % 2
		if blink_index == 0:
			var exo_col := Color(1.0, 0.12, 0.04, 1.0)
			var local_exo := inv_basis * (exo_node.global_position - ship_pos)
			var blip := _project_to_radar(center, local_exo)
			var urgent_pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.045)

			if absf(blip.stalk_dy) > 1.5:
				draw_line(blip.base, blip.pos, Color(exo_col.r, exo_col.g, exo_col.b, 0.8), 2.0)
				draw_circle(blip.base, 2.0, Color(exo_col.r, exo_col.g, exo_col.b, 0.55))

			draw_circle(blip.pos, 4.0 + urgent_pulse * 2.5, Color(exo_col.r, exo_col.g, exo_col.b, 0.98))
			draw_arc(blip.pos, 8.0 + urgent_pulse * 3.0, 0.0, TAU, 20, Color(1.0, 0.52, 0.08, 0.9), 2.0)
			_draw_edge_arrow(vp_size, exo_node.global_position, exo_col, false)

	# 3. Plot enemies on 3D vertical-stalk scanner AND draw off-screen edge arrows using each enemy's real color
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or not (e is Node3D):
			continue
		var enemy_node := e as Node3D
		var raw_col = enemy_node.get("_color")
		var col: Color = raw_col if raw_col is Color else Color(1.0, 0.9, 0.2)
		# Keep radar blips crisp & saturated even if _color uses HDR values > 1.0
		col = Color(clampf(col.r, 0.0, 1.0), clampf(col.g, 0.0, 1.0), clampf(col.b, 0.0, 1.0), 1.0)

		var local_pos := inv_basis * (enemy_node.global_position - ship_pos)
		var blip := _project_to_radar(center, local_pos)

		# Vertical elevation stalk (shows whether enemy is above or below ship nose)
		if absf(blip.stalk_dy) > 1.5:
			draw_line(blip.base, blip.pos, Color(col.r, col.g, col.b, 0.65), 1.5)
			draw_circle(blip.base, 1.8, Color(col.r, col.g, col.b, 0.4))

		var dot_r := float(enemy_node.get("radar_blip_radius"))
		draw_circle(blip.pos, dot_r, col)

		# 4. Every enemy receives an off-screen directional edge arrow.
		_draw_edge_arrow(vp_size, enemy_node.global_position, col, true)

	# Draw distinct diamond + crosshair markers for each active Bonus
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
	for b in get_tree().get_nodes_in_group("bonus"):
		if not is_instance_valid(b) or not (b is Node3D):
			continue
		var b_node := b as Node3D
		var blip: Dictionary = _project_to_radar(center, b_node.global_position)
		var pos: Vector2 = blip.pos

		var col := Color(1.0, 0.18, 0.28, 1.0)
		if b_node.has_method("get_radar_color"):
			col = b_node.get_radar_color()

		var r := 5.5 + pulse * 2.0
		var diamond := PackedVector2Array([
			pos + Vector2(0.0, -r),
			pos + Vector2(r, 0.0),
			pos + Vector2(0.0, r),
			pos + Vector2(-r, 0.0),
			pos + Vector2(0.0, -r),
		])
		draw_colored_polygon(PackedVector2Array([diamond[0], diamond[1], diamond[2], diamond[3]]), Color(col.r, col.g, col.b, 0.35))
		draw_polyline(diamond, Color(col.r, col.g, col.b, 0.95), 1.8)

		var poly := PackedVector2Array([
			pos + Vector2(0.0, -r),
			pos + Vector2(r, 0.0),
			pos + Vector2(0.0, r),
			pos + Vector2(-r, 0.0),
		])

		draw_colored_polygon(poly, Color(col.r, col.g, col.b, 0.35))
		draw_polyline(diamond, Color(col.r, col.g, col.b, 0.95), 1.8)

		# Inner '+' cross so it reads unmistakably as a pickup rather than a ship
		var c := 2.8
		draw_line(pos + Vector2(-c, 0.0), pos + Vector2(c, 0.0), Color(1.0, 1.0, 1.0, 0.95), 1.4)
		draw_line(pos + Vector2(0.0, -c), pos + Vector2(0.0, c), Color(1.0, 1.0, 1.0, 0.95), 1.4)


func _draw_scanner_grid(center: Vector2) -> void:
	# Squashed vertical scale (0.52) creates the classic angled 3D perspective disc
	var squash := 0.52
	var pts := PackedVector2Array()
	var segs := 48
	for i in range(segs + 1):
		var a := (float(i) / segs) * TAU
		pts.append(center + Vector2(cos(a) * RADAR_RADIUS, sin(a) * RADAR_RADIUS * squash))

	draw_colored_polygon(pts, Color(0.02, 0.08, 0.14, 0.72))
	draw_polyline(pts, Color(0.2, 0.95, 1.0, 0.75), 1.8)

	# Inner range ring (50% range)
	var inner_pts := PackedVector2Array()
	for i in range(segs + 1):
		var a := (float(i) / segs) * TAU
		inner_pts.append(center + Vector2(cos(a) * RADAR_RADIUS * 0.5, sin(a) * RADAR_RADIUS * 0.5 * squash))
	draw_polyline(inner_pts, Color(0.2, 0.95, 1.0, 0.28), 1.0)

	# Forward sight-cone lines & crosshairs
	draw_line(center + Vector2(-RADAR_RADIUS, 0.0), center + Vector2(RADAR_RADIUS, 0.0), Color(0.2, 0.95, 1.0, 0.25), 1.0)
	draw_line(center + Vector2(0.0, -RADAR_RADIUS * squash), center + Vector2(0.0, RADAR_RADIUS * squash), Color(0.2, 0.95, 1.0, 0.25), 1.0)
	# Forward V-wedge indicating ship nose direction (up on radar)
	draw_line(center, center + Vector2(-24.0, -RADAR_RADIUS * squash * 0.92), Color(0.2, 0.95, 1.0, 0.45), 1.2)
	draw_line(center, center + Vector2(24.0, -RADAR_RADIUS * squash * 0.92), Color(0.2, 0.95, 1.0, 0.45), 1.2)

func _project_to_radar(center: Vector2, local_pos: Vector3) -> Dictionary:
	# In local ship space: +X is right, -Z is forward (up on radar), +Y is above ship
	var planar := Vector2(local_pos.x, local_pos.z) / RADAR_RANGE
	if planar.length() > 1.0:
		planar = planar.normalized()

	var squash := 0.52
	var base := center + Vector2(planar.x * RADAR_RADIUS, planar.y * RADAR_RADIUS * squash)
	var stalk_dy := clampf(local_pos.y / RADAR_RANGE, -1.0, 1.0) * 28.0
	var pos := base - Vector2(0.0, stalk_dy)
	return { "base": base, "pos": pos, "stalk_dy": stalk_dy }

func _draw_edge_arrow(vp_size: Vector2, world_pos: Vector3, col: Color, is_shooter: bool) -> void:
	if not is_instance_valid(_camera):
		return

	var cam_to_target := world_pos - _camera.global_position
	var cam_fwd := -_camera.global_transform.basis.z
	var is_behind := cam_fwd.dot(cam_to_target) < 0.0

	var screen_pos := _camera.unproject_position(world_pos)
	if is_behind:
		# Mirror screen projection when target is behind camera so arrow points toward turn direction
		screen_pos = vp_size - screen_pos

	var margin := 34.0
	var inside_screen := (
		not is_behind
		and screen_pos.x >= margin and screen_pos.x <= vp_size.x - margin
		and screen_pos.y >= margin and screen_pos.y <= vp_size.y - margin
	)
	if inside_screen:
		return

	var screen_center := vp_size * 0.5
	var dir := (screen_pos - screen_center).normalized()
	if dir.length_squared() < 0.001:
		dir = Vector2.UP

	# Intersect ray from screen center with screen border rectangle
	var half_bounds := screen_center - Vector2(margin, margin)
	var tx := absf(half_bounds.x / dir.x) if absf(dir.x) > 0.0001 else 99999.0
	var ty := absf(half_bounds.y / dir.y) if absf(dir.y) > 0.0001 else 99999.0
	var edge_pos := screen_center + dir * minf(tx, ty)

	# Draw sleek directional chevron triangle pointing toward the threat
	var arrow_size := 11.0 if is_shooter else 8.0
	var perp := Vector2(-dir.y, dir.x)
	var tip := edge_pos + dir * arrow_size
	var left_wing := edge_pos - dir * (arrow_size * 0.65) + perp * (arrow_size * 0.65)
	var right_wing := edge_pos - dir * (arrow_size * 0.65) - perp * (arrow_size * 0.65)

	var tri := PackedVector2Array([tip, left_wing, right_wing])
	draw_colored_polygon(tri, Color(col.r, col.g, col.b, 0.9))
