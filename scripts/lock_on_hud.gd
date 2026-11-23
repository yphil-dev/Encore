extends Control

@export var lock_color: Color = Color(1.0, 0.28, 0.22, 0.95)
@export var text_color: Color = Color(1.0, 0.92, 0.88, 1.0)

var player_ship: Node3D
var camera: Camera3D

var _locked_targets: Array[Node3D] = []
var _pulse: float = 0.0

func _process(delta: float) -> void:
	_pulse += delta * 7.0
	if not is_instance_valid(player_ship) and get_tree().current_scene:
		player_ship = get_tree().current_scene.get_node_or_null("PlayerShip")
	if not is_instance_valid(camera) and is_instance_valid(player_ship):
		camera = player_ship.get_node_or_null("Camera3D")

	_locked_targets.clear()
	if is_instance_valid(player_ship):
		var single_lock = player_ship.get("_locked_target")
		if is_instance_valid(single_lock) and single_lock is Node3D:
			_locked_targets.append(single_lock as Node3D)

	queue_redraw()

func _draw() -> void:
	if not is_instance_valid(player_ship) or not player_ship.has_method("has_homing_missiles") or not player_ship.has_homing_missiles():
		return

	if not is_instance_valid(camera):
		return

	var font := ThemeDB.fallback_font
	var font_size := 15

	for i in _locked_targets.size():
		var enemy := _locked_targets[i]
		if not is_instance_valid(enemy) or camera.is_position_behind(enemy.global_position):
			continue

		var pos: Vector2 = camera.unproject_position(enemy.global_position)
		var half: float = 28.0 + sin(_pulse + float(i)) * 2.5
		var corner: float = 11.0

		# 1. Tactical Target Corner Brackets
		draw_line(pos + Vector2(-half, -half), pos + Vector2(-half + corner, -half), lock_color, 2.5)
		draw_line(pos + Vector2(-half, -half), pos + Vector2(-half, -half + corner), lock_color, 2.5)

		draw_line(pos + Vector2(half, -half), pos + Vector2(half - corner, -half), lock_color, 2.5)
		draw_line(pos + Vector2(half, -half), pos + Vector2(half, -half + corner), lock_color, 2.5)

		draw_line(pos + Vector2(-half, half), pos + Vector2(-half + corner, half), lock_color, 2.5)
		draw_line(pos + Vector2(-half, half), pos + Vector2(-half, half - corner), lock_color, 2.5)

		draw_line(pos + Vector2(half, half), pos + Vector2(half - corner, half), lock_color, 2.5)
		draw_line(pos + Vector2(half, half), pos + Vector2(half, half - corner), lock_color, 2.5)

		# 2. Modern Fighter HUD Callout Leader Line + "$W LOCKED" + HP Pips + Distance
		var raw_name = enemy.get("enemy_name")
		var e_name := str(raw_name).to_upper() if raw_name != null else "ROCK"

		if e_name.is_empty() or e_name == "NULL":
			e_name = "TARGET"
		var label_text := "%s" % e_name

		var dist_m := int(roundf(camera.global_position.distance_to(enemy.global_position)))

		var raw_hp = enemy.get("hp")
		var cur_hp := maxi(1, int(raw_hp)) if raw_hp != null else 1

		var flip_left := pos.x > (size.x - 220.0)
		var sx := -1.0 if flip_left else 1.0

		var anchor := pos + Vector2(half * sx, -half * 0.55)
		var elbow := anchor + Vector2(26.0 * sx, -24.0)
		var text_width := font.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var pips_width := float(cur_hp) * 11.0 + 48.0
		var shelf_len := maxf(text_width + 12.0, pips_width)
		var shelf_end := elbow + Vector2(shelf_len * sx, 0.0)

		draw_circle(anchor, 3.0, lock_color)
		draw_line(anchor, elbow, lock_color, 2.0)
		draw_line(elbow, shelf_end, lock_color, 2.0)

		var shelf_left := minf(elbow.x, shelf_end.x) + 6.0
		var text_pos := Vector2(shelf_left, elbow.y - 6.0)
		draw_string(font, text_pos, label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_color)

		# 3. Remaining HP Pips + Distance in Meters directly beneath the leader shelf
		var pip_y := elbow.y + 6.0
		for p_idx in range(cur_hp):
			var pip_rect := Rect2(shelf_left + float(p_idx) * 11.0, pip_y, 8.0, 5.0)
			draw_rect(pip_rect, lock_color, true)

		var dist_x := shelf_left + float(cur_hp) * 11.0 + 6.0
		draw_string(font, Vector2(dist_x, pip_y + 8.0), "%dM" % dist_m, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.75, 0.92, 1.0, 0.9))
