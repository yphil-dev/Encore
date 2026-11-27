@tool
extends Control

signal play_pressed

@onready var _main_view: Control = $MainView
@onready var _options_view: Control = $OptionsView

@onready var _title_lbl: Label = $MainView/TitleLabel
@onready var _play_btn: Button = $MainView/MenuBox/PlayBtn
@onready var _options_btn: Button = $MainView/MenuBox/OptionsBtn
@onready var _high_score_lbl: Label = $MainView/HighScoreLabel

@onready var _back_btn: Button = $OptionsView/Panel/Margin/VBox/HeaderRow/BackBtn
@onready var _music_slider: HSlider = $OptionsView/Panel/Margin/VBox/AudioGrid/MusicSlider
@onready var _music_val_lbl: Label = $OptionsView/Panel/Margin/VBox/AudioGrid/MusicVal
@onready var _sfx_slider: HSlider = $OptionsView/Panel/Margin/VBox/AudioGrid/SfxSlider
@onready var _sfx_val_lbl: Label = $OptionsView/Panel/Margin/VBox/AudioGrid/SfxVal

@onready var _invert_btn: Button = $OptionsView/Panel/Margin/VBox/TogglesRow/InvertPitchBtn
@onready var _voice_btn: Button = $OptionsView/Panel/Margin/VBox/TogglesRow/VoiceMuteBtn
@onready var _stabilize_btn: Button = $OptionsView/Panel/Margin/VBox/TogglesRow/AutoStabilizeBtn

@onready var _diagram_canvas: Control = $OptionsView/Panel/Margin/VBox/DiagramCanvas
@onready var _center_actions: VBoxContainer = $OptionsView/Panel/Margin/VBox/DiagramCanvas/MouseCol/CenterActions
@onready var _kb_markers_root: Control = $OptionsView/Panel/Margin/VBox/DiagramCanvas/KeyboardCol/KeyboardIcon/KBMarkers
@onready var _pad_markers_root: Control = $OptionsView/Panel/Margin/VBox/DiagramCanvas/PadCol/PadHolder/Pad/PadMarkers

const FONT_TOGGLE_ON: Font = preload("res://fonts/MeromSans-Italic.ttf")
const FONT_TOGGLE_OFF: Font = preload("res://fonts/MeromSans-Regular.ttf")

const CONTROLS_SAVE_PATH := "user://controls.cfg"

var _rebinding_btn: Button = null
var _rebinding_action: StringName = &""
var _rebinding_original_text: String = ""
var _hovered_btn: Button = null
var _center_hovered: bool = false

var _arc_burst_timer: float = 4.2
var _arc_active_timer: float = 0.0
var _arc_flicker_timer: float = 0.0

@export_range(0.5, 10.0, 0.5) var callout_line_width: float = 2.0:
	set(value):
		callout_line_width = value
		if is_instance_valid(_diagram_canvas):
			_diagram_canvas.queue_redraw()

var _t: float = 0.0


func _ready() -> void:
	if is_instance_valid(_title_lbl):
		_title_lbl.draw.connect(_on_title_arcs_draw)
	if is_instance_valid(_diagram_canvas):
		_diagram_canvas.draw.connect(_on_diagram_draw)
		_diagram_canvas.sort_children.connect(_diagram_canvas.queue_redraw)
	if is_instance_valid(_center_actions):
		_center_actions.sort_children.connect(_diagram_canvas.queue_redraw)

	if Engine.is_editor_hint():
		return

	process_mode = Node.PROCESS_MODE_ALWAYS

	# Single-line huge "ENCORE AGAIN" banner at the top, leaving center clear for the 3D ship
	if is_instance_valid(_title_lbl):
		_title_lbl.text = "ENCORE AGAIN"
		_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# _title_lbl.add_theme_font_size_override("font_size", 112)
		_title_lbl.offset_left = -560.0
		_title_lbl.offset_right = 560.0
		_title_lbl.offset_top = 0.0
		_title_lbl.offset_bottom = 178.0

	var menu_box := get_node_or_null("MainView/MenuBox") as Control
	if is_instance_valid(menu_box):
		menu_box.offset_top = 188.0
		menu_box.offset_bottom = 306.0

	if is_instance_valid(_high_score_lbl):
		_high_score_lbl.offset_top = 322.0
		_high_score_lbl.offset_bottom = 354.0

	var credits_row := get_node_or_null("MainView/CreditsRow") as Control
	if is_instance_valid(credits_row):
		credits_row.offset_top = -54.0
		credits_row.offset_bottom = -18.0

	for btn in [_play_btn, _options_btn, _back_btn, _invert_btn, _stabilize_btn, _voice_btn]:
		if is_instance_valid(btn):
			btn.add_theme_font_override("font", FONT_TOGGLE_OFF)
			var update_btn_font := func() -> void:
				var selected: bool = btn.has_focus() or btn.is_hovered()
				btn.add_theme_font_override("font", FONT_TOGGLE_ON if selected else FONT_TOGGLE_OFF)
			btn.focus_entered.connect(update_btn_font)
			btn.focus_exited.connect(update_btn_font)
			btn.mouse_entered.connect(update_btn_font)
			btn.mouse_exited.connect(update_btn_font)

	_bind_slider_selection_font(_music_slider, _music_val_lbl)
	_bind_slider_selection_font(_sfx_slider, _sfx_val_lbl)

	_ensure_default_bindings()
	_load_custom_bindings()
	_setup_center_action_buttons()
	_show_main_view()

	# Sync UI with GameData / SFX
	if GameData.high_score > 0:
		_high_score_lbl.text = "HIGH SCORE  %07d" % GameData.high_score
		_high_score_lbl.visible = true
	else:
		_high_score_lbl.visible = false

	_music_slider.value = GameData.music_volume
	_music_val_lbl.text = "%d%%" % int(roundf(GameData.music_volume * 100.0))

	_sfx_slider.value = GameData.sfx_volume
	_sfx_val_lbl.text = "%d%%" % int(roundf(GameData.sfx_volume * 100.0))

	_refresh_toggle_labels()

	# Connect signals
	_play_btn.pressed.connect(func() -> void:
		_arc_active_timer = 0.35
		_arc_flicker_timer = 0.0
		if is_instance_valid(_title_lbl):
			_title_lbl.queue_redraw()
		SFX.play("electric_buzz", -11.0, 0.10)
		GameData.show_splash = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		play_pressed.emit()
	)
	_options_btn.pressed.connect(_show_options_view)
	_back_btn.pressed.connect(_show_main_view)

	_music_slider.value_changed.connect(_on_music_changed)
	_sfx_slider.value_changed.connect(_on_sfx_changed)

	_invert_btn.pressed.connect(_on_invert_pressed)
	_stabilize_btn.pressed.connect(_on_stabilize_pressed)
	_voice_btn.pressed.connect(_on_voice_pressed)

	$MainView/CreditsRow/YPhilBtn.pressed.connect(func() -> void:
		OS.shell_open("https://gitlab.io")
	)
	$MainView/CreditsRow/StudioBtn.pressed.connect(func() -> void:
		OS.shell_open("https://itch.io")
	)


func _process(delta: float) -> void:
	_t += delta
	if Engine.is_editor_hint():
		if is_instance_valid(_title_lbl) and _title_lbl.is_visible_in_tree():
			_title_lbl.queue_redraw()
		if is_instance_valid(_diagram_canvas) and _diagram_canvas.is_visible_in_tree():
			_diagram_canvas.queue_redraw()
		return

	if is_instance_valid(_title_lbl) and _title_lbl.is_visible_in_tree():
		if _arc_active_timer > 0.0:
			_arc_active_timer -= delta
			_arc_flicker_timer -= delta
			if _arc_flicker_timer <= 0.0:
				_arc_flicker_timer = randf_range(0.02, 0.06)
				_title_lbl.queue_redraw()
			if _arc_active_timer <= 0.0:
				_arc_burst_timer = randf_range(2.2, 5.2)
				_title_lbl.queue_redraw()
		else:
			_arc_burst_timer -= delta
			if _arc_burst_timer <= 0.0:
				_arc_active_timer = randf_range(0.90, 1.15)
				_arc_flicker_timer = 0.0
				SFX.play("electric_buzz", -14.0, 0.14)
				_title_lbl.queue_redraw()

	if is_instance_valid(_diagram_canvas) and _diagram_canvas.is_visible_in_tree():
		_diagram_canvas.queue_redraw()


func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or _rebinding_btn == null:
		return

	if event is InputEventKey and event.pressed and not event.echo:
		var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if not _get_kb_markers_for_key(code, event.location).is_empty():
			var clean_key := InputEventKey.new()
			clean_key.physical_keycode = code
			clean_key.keycode = code
			clean_key.location = event.location
			_apply_device_binding(clean_key, "kb")
			get_viewport().set_input_as_handled()
		elif code == KEY_ESCAPE:
			_cancel_rebind()
			get_viewport().set_input_as_handled()

	elif event is InputEventJoypadButton and event.pressed:
		if is_instance_valid(_pad_markers_root.get_node_or_null(_joy_button_to_marker_name(event.button_index))):
			_apply_device_binding(event, "pad")
			get_viewport().set_input_as_handled()

	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
		if is_instance_valid(_pad_markers_root.get_node_or_null(_joy_axis_to_marker_name(event.axis))):
			var clean_motion := InputEventJoypadMotion.new()
			clean_motion.axis = event.axis
			clean_motion.axis_value = signf(event.axis_value)
			_apply_device_binding(clean_motion, "pad")
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not visible or _rebinding_btn != null:
		return

	# Allow ESC or Circle/B in Options to return to Main Title view
	if _options_view.visible:
		var esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
		var joy_back: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
		if esc or joy_back or event.is_action_pressed("ui_cancel"):
			_show_main_view()
			get_viewport().set_input_as_handled()


func _show_main_view() -> void:
	if GameData.show_splash:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_cancel_rebind()
	_arc_burst_timer = 4.2
	_arc_active_timer = 0.0
	_main_view.visible = true
	_options_view.visible = false
	var hud := get_parent()
	if is_instance_valid(hud) and hud.has_method("set_shared_logo_visible"):
		hud.set_shared_logo_visible(false)
	if not Engine.is_editor_hint() and is_instance_valid(_play_btn):
		_play_btn.grab_focus()


func _show_options_view() -> void:
	_main_view.visible = false
	_options_view.visible = true
	var hud := get_parent()
	if is_instance_valid(hud) and hud.has_method("set_shared_logo_visible"):
		hud.set_shared_logo_visible(false)
	if not Engine.is_editor_hint() and is_instance_valid(_back_btn):
		_back_btn.grab_focus()
	await get_tree().process_frame
	_diagram_canvas.queue_redraw()


func _on_diagram_draw() -> void:
	if not is_instance_valid(_center_actions) or not is_instance_valid(_kb_markers_root) or not is_instance_valid(_pad_markers_root):
		return

	var canvas_inv := _diagram_canvas.get_global_transform().affine_inverse()
	var buttons := _center_actions.get_children()

	var max_kb_marker_x := -INF
	for m in _kb_markers_root.get_children():
		if m is Marker2D:
			max_kb_marker_x = maxf(max_kb_marker_x, _get_kb_marker_canvas_pos(m, canvas_inv).x)
	var kb_gutter_left := (max_kb_marker_x + 22.0) if max_kb_marker_x > -INF else 260.0

	var active_btn: Button = _rebinding_btn if is_instance_valid(_rebinding_btn) else _hovered_btn
	var has_focus_highlight := is_instance_valid(active_btn) or _center_hovered

	# Draw normal/dimmed rows first, then draw the hovered/rebinding row last so it sits on top
	var draw_order: Array[int] = []
	var active_idx := -1
	for idx in range(buttons.size()):
		if buttons[idx] == active_btn:
			active_idx = idx
		else:
			draw_order.append(idx)
	if active_idx != -1:
		draw_order.append(active_idx)

	for row_idx in draw_order:
		var btn := buttons[row_idx] as Button
		if not is_instance_valid(btn) or not btn.visible:
			continue

		var action_name := StringName(btn.name)
		if btn.name == "pause":
			action_name = &"pause_menu"
		if not InputMap.has_action(action_name):
			continue

		var is_highlighted := (btn == active_btn)
		var alpha_mult := 1.0 if (not has_focus_highlight or is_highlighted) else 0.22
		var width_mult := 1.65 if is_highlighted else 1.0

		var btn_global := btn.get_global_rect()
		var font := btn.get_theme_font("font")
		var font_size := btn.get_theme_font_size("font_size")
		var text_half_w := font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_CENTER, -1, font_size).x * 0.5
		var center_global := btn_global.get_center()

		var left_anchor := canvas_inv * Vector2(center_global.x - text_half_w - 8.0, center_global.y)
		var right_anchor := canvas_inv * Vector2(center_global.x + text_half_w + 8.0, center_global.y)

		var kb_targets: Array[Marker2D] = []
		var pad_targets: Array[Marker2D] = []

		for ev in InputMap.action_get_events(action_name):
			if ev is InputEventKey:
				var code: Key = ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode
				for m in _get_kb_markers_for_key(code, ev.location):
					if not kb_targets.has(m):
						kb_targets.append(m)
			elif ev is InputEventJoypadButton:
				var m := _pad_markers_root.get_node_or_null(_joy_button_to_marker_name(ev.button_index)) as Marker2D
				if is_instance_valid(m) and not pad_targets.has(m):
					pad_targets.append(m)
			elif ev is InputEventJoypadMotion:
				var m := _pad_markers_root.get_node_or_null(_joy_axis_to_marker_name(ev.axis)) as Marker2D
				if is_instance_valid(m) and not pad_targets.has(m):
					pad_targets.append(m)

		# LEFT (Vertical Keyboard) - single trunk that forks cleanly if an action targets 2 keys (e.g. Left & Right Shift/Ctrl)
		var lane_step := clampf((left_anchor.x - kb_gutter_left - 12.0) / maxf(float(buttons.size()), 1.0), 4.0, 9.0)
		if not kb_targets.is_empty():
			var lane_x := kb_gutter_left + float(row_idx) * lane_step
			var col := _marker_color(kb_targets[0])
			if is_highlighted:
				col = col.lightened(0.35)
			col.a *= alpha_mult

			var min_y := left_anchor.y
			var max_y := left_anchor.y
			for m in kb_targets:
				var ty := _get_kb_marker_canvas_pos(m, canvas_inv).y
				min_y = minf(min_y, ty)
				max_y = maxf(max_y, ty)

			# Horizontal entry from label + vertical trunk spanning all targets
			_draw_segment(left_anchor, Vector2(lane_x, left_anchor.y), col, width_mult, is_highlighted)
			_draw_segment(Vector2(lane_x, min_y), Vector2(lane_x, max_y), col, width_mult, is_highlighted)

			# Junction dot if split into multiple targets
			if kb_targets.size() > 1:
				_diagram_canvas.draw_circle(Vector2(lane_x, left_anchor.y), 3.0 if is_highlighted else 2.2, col)

			# Horizontal branch + arrowhead into each target key
			for m in kb_targets:
				var target_pt := _get_kb_marker_canvas_pos(m, canvas_inv)
				_draw_polyline_arrow(PackedVector2Array([
					Vector2(lane_x, target_pt.y),
					target_pt
				]), col, width_mult, is_highlighted)

		# RIGHT (Gamepad)
		for i in range(pad_targets.size()):
			var target_pt := canvas_inv * pad_targets[i].global_position
			var col := _marker_color(pad_targets[i])
			if is_highlighted:
				col = col.lightened(0.35)
			col.a *= alpha_mult
			var y_off := (float(i) - float(pad_targets.size() - 1) * 0.5) * 3.0
			var start := right_anchor + Vector2(0.0, y_off)
			_draw_polyline_arrow(PackedVector2Array([
				start,
				Vector2(target_pt.x, start.y),
				target_pt
			]), col, width_mult, is_highlighted)


func _draw_segment(a: Vector2, b: Vector2, col: Color, width_mult: float = 1.0, highlighted: bool = false) -> void:
	if a.distance_squared_to(b) < 0.25:
		return
	var w := callout_line_width * width_mult
	if highlighted:
		var glow := col
		glow.a = 0.28
		_diagram_canvas.draw_line(a, b, glow, w * 2.6, true)
	_diagram_canvas.draw_line(a, b, col, w, true)


func _draw_polyline_arrow(pts: PackedVector2Array, col: Color, width_mult: float = 1.0, highlighted: bool = false) -> void:
	if pts.size() < 2:
		return
	var w := callout_line_width * width_mult
	if highlighted:
		var glow := col
		glow.a = 0.28
		_diagram_canvas.draw_polyline(pts, glow, w * 2.6, true)
	_diagram_canvas.draw_polyline(pts, col, w, true)

	var target_pt := pts[pts.size() - 1]
	var prev_pt := pts[pts.size() - 2]
	var dir := (target_pt - prev_pt).normalized()
	if dir.length_squared() < 0.01:
		dir = Vector2.DOWN
	var perp := Vector2(-dir.y, dir.x)
	var head_len := 8.5 if highlighted else 7.0
	var head_half_w := 5.0 if highlighted else 4.0
	var wing_a := target_pt - dir * head_len + perp * head_half_w
	var wing_b := target_pt - dir * head_len - perp * head_half_w
	_diagram_canvas.draw_colored_polygon(PackedVector2Array([target_pt, wing_a, wing_b]), col)
	if highlighted:
		_diagram_canvas.draw_circle(target_pt, 4.0, col)



func _marker_color(m: Marker2D) -> Color:
	if m.self_modulate.is_equal_approx(Color.WHITE):
		return Color(0.2, 0.95, 1.0, 0.9)
	return m.self_modulate


func _on_title_arcs_draw() -> void:
	if not Engine.is_editor_hint():
		if _arc_active_timer <= 0.0 or randf() < 0.24:
			return
	var w := _title_lbl.size.x
	var h := _title_lbl.size.y
	var cx := w * 0.5
	var top_y := h * 0.18
	var bot_y := h * 0.82

	# Deterministic stepped random seed (~24 fps crackle) so bolts snap sharply like real electricity
	var rng := RandomNumberGenerator.new()
	rng.seed = int(floor(_t * 24.0)) * 7919 + 1337

	var half_span := 420.0
	var anchors: Array[Vector2] = [
		Vector2(cx - half_span, top_y),
		Vector2(cx - half_span * 0.55, top_y - 6.0),
		Vector2(cx - half_span * 0.08, top_y),
		Vector2(cx + half_span * 0.48, top_y - 5.0),
		Vector2(cx + half_span, top_y + 3.0),
		Vector2(cx - half_span * 0.85, bot_y),
		Vector2(cx - half_span * 0.18, bot_y + 4.0),
		Vector2(cx + half_span * 0.62, bot_y),
	]

	for b in range(3):
		if rng.randf() < 0.25:
			continue
		var i0 := rng.randi_range(0, anchors.size() - 1)
		var i1 := (i0 + rng.randi_range(1, 3)) % anchors.size()
		var p0 := anchors[i0]
		var p1 := anchors[i1]
		var alpha := rng.randf_range(0.55, 1.0)
		_draw_jagged_bolt(_title_lbl, p0, p1, rng, 18.0, alpha, true)


func _draw_jagged_bolt(canvas: Control, p0: Vector2, p1: Vector2, rng: RandomNumberGenerator, jag: float, alpha: float, allow_branch: bool) -> void:
	var segs := 8
	var delta := p1 - p0
	var perp := Vector2(-delta.y, delta.x).normalized()
	var pts := PackedVector2Array([p0])

	for s in range(1, segs):
		var u := float(s) / float(segs)
		var env := sin(u * PI)
		var offset := rng.randf_range(-jag, jag) * env
		var pt := p0.lerp(p1, u) + perp * offset
		pts.append(pt)

		# Occasional sharp sub-branch fork
		if allow_branch and s == 3 and rng.randf() < 0.55:
			var fork_end := pt + (delta.normalized() * rng.randf_range(18.0, 38.0)) + perp * rng.randf_range(-24.0, 24.0)
			_draw_jagged_bolt(canvas, pt, fork_end, rng, jag * 0.55, alpha * 0.7, false)

	pts.append(p1)

	var col_glow := Color(0.15, 0.95, 1.0, 0.32 * alpha)
	var col_core := Color(0.85, 1.0, 0.98, 0.92 * alpha)
	canvas.draw_polyline(pts, col_glow, 4.0, true)
	canvas.draw_polyline(pts, col_core, 1.3, true)


func _setup_center_action_buttons() -> void:
	if not is_instance_valid(_center_actions):
		return
	_center_actions.mouse_filter = Control.MOUSE_FILTER_PASS
	_center_actions.mouse_entered.connect(func() -> void:
		_center_hovered = true
		_diagram_canvas.queue_redraw()
	)
	_center_actions.mouse_exited.connect(func() -> void:
		_center_hovered = false
		_hovered_btn = null
		_diagram_canvas.queue_redraw()
	)
	for child in _center_actions.get_children():
		if not (child is Button):
			continue
		var btn := child as Button
		var action_name := StringName(btn.name)
		if btn.name == "pause":
			action_name = &"pause_menu"

		btn.flat = true
		btn.alignment = HORIZONTAL_ALIGNMENT_CENTER
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		btn.add_theme_font_override("font", FONT_TOGGLE_OFF)
		btn.add_theme_font_size_override("font_size", 14)
		btn.add_theme_color_override("font_color", Color(0.85, 0.96, 1.0, 0.95))
		btn.add_theme_color_override("font_hover_color", Color(0.25, 1.0, 0.78, 1.0))

		btn.pressed.connect(_on_center_action_pressed.bind(btn, action_name))
		var on_select := func() -> void:
			_hovered_btn = btn
			if _rebinding_btn != btn:
				btn.add_theme_font_override("font", FONT_TOGGLE_ON)
			_diagram_canvas.queue_redraw()

		var on_deselect := func() -> void:
			if _hovered_btn == btn and not btn.has_focus() and not btn.is_hovered():
				_hovered_btn = null
			if _rebinding_btn != btn and not btn.has_focus() and not btn.is_hovered():
				btn.add_theme_font_override("font", FONT_TOGGLE_OFF)
			_diagram_canvas.queue_redraw()

		btn.focus_mode = Control.FOCUS_ALL
		btn.mouse_entered.connect(on_select)
		btn.mouse_exited.connect(on_deselect)
		btn.focus_entered.connect(on_select)
		btn.focus_exited.connect(on_deselect)


func _on_center_action_pressed(btn: Button, action: StringName) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	_cancel_rebind()
	_rebinding_btn = btn
	_rebinding_action = action
	_rebinding_original_text = btn.text
	btn.text = "[ PRESS KEY / PAD ]"
	btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2, 1.0))
	SFX.play("lock_on", 2.0, 0.0)


func _apply_device_binding(new_event: InputEvent, device_type: String) -> void:
	if not InputMap.has_action(_rebinding_action):
		InputMap.add_action(_rebinding_action)

	for existing in InputMap.action_get_events(_rebinding_action):
		if device_type == "kb" and existing is InputEventKey:
			InputMap.action_erase_event(_rebinding_action, existing)
		elif device_type == "pad" and (existing is InputEventJoypadButton or existing is InputEventJoypadMotion):
			InputMap.action_erase_event(_rebinding_action, existing)

	InputMap.action_add_event(_rebinding_action, new_event)
	_save_custom_bindings()

	_rebinding_btn.text = _rebinding_original_text
	_rebinding_btn.add_theme_color_override("font_color", Color(0.85, 0.96, 1.0, 0.95))
	_rebinding_btn.add_theme_font_override("font", FONT_TOGGLE_OFF)
	_rebinding_btn = null
	SFX.play("lock_on", 2.5, 0.0)
	_diagram_canvas.queue_redraw()


func _cancel_rebind() -> void:
	if is_instance_valid(_rebinding_btn):
		_rebinding_btn.text = _rebinding_original_text
		_rebinding_btn.add_theme_color_override("font_color", Color(0.85, 0.96, 1.0, 0.95))
		_rebinding_btn.add_theme_font_override("font", FONT_TOGGLE_OFF)
	_rebinding_btn = null


func _get_kb_marker_canvas_pos(m: Marker2D, canvas_inv: Transform2D) -> Vector2:
	var tex_rect := _kb_markers_root.get_parent() as TextureRect
	if not is_instance_valid(tex_rect) or tex_rect.texture == null:
		return canvas_inv * m.global_position
	var rect := tex_rect.get_global_rect()
	var tex_size := tex_rect.texture.get_size()
	var author_size := Vector2(320.0, 512.0)
	var ed_scale := minf(author_size.x / tex_size.x, author_size.y / tex_size.y)
	var ed_offset := (author_size - tex_size * ed_scale) * 0.5
	var uv := (m.position - ed_offset) / (tex_size * ed_scale)
	var rt_scale := minf(rect.size.x / tex_size.x, rect.size.y / tex_size.y)
	var rt_offset := rect.position + (rect.size - tex_size * rt_scale) * 0.5
	return canvas_inv * (rt_offset + uv * (tex_size * rt_scale))


func _get_kb_markers_for_key(code: Key, _location: KeyLocation = KEY_LOCATION_UNSPECIFIED) -> Array[Marker2D]:
	var out: Array[Marker2D] = []
	if not is_instance_valid(_kb_markers_root):
		return out

	var key_str := OS.get_keycode_string(code).to_upper()
	var m := _kb_markers_root.find_child("KEY_" + key_str, true, false) as Marker2D
	if is_instance_valid(m):
		out.append(m)
	return out


func _joy_button_to_marker_name(btn: JoyButton) -> String:
	match btn:
		JOY_BUTTON_A: return "JOY_BUTTON_A"
		JOY_BUTTON_B: return "JOY_BUTTON_B"
		JOY_BUTTON_X: return "JOY_BUTTON_X"
		JOY_BUTTON_Y: return "JOY_BUTTON_Y"
		JOY_BUTTON_BACK: return "JOY_BUTTON_BACK"
		JOY_BUTTON_START: return "JOY_BUTTON_START"
		JOY_BUTTON_LEFT_SHOULDER: return "JOY_BUTTON_LEFT_SHOULDER"
		JOY_BUTTON_RIGHT_SHOULDER: return "JOY_BUTTON_RIGHT_SHOULDER"
		JOY_BUTTON_DPAD_UP: return "JOY_BUTTON_DPAD_UP"
		JOY_BUTTON_DPAD_DOWN: return "JOY_BUTTON_DPAD_DOWN"
		JOY_BUTTON_DPAD_LEFT: return "JOY_BUTTON_DPAD_LEFT"
		JOY_BUTTON_DPAD_RIGHT: return "JOY_BUTTON_DPAD_RIGHT"
		_: return ""


func _joy_axis_to_marker_name(axis: JoyAxis) -> String:
	match axis:
		JOY_AXIS_TRIGGER_LEFT: return "JOY_AXIS_TRIGGER_LEFT"
		JOY_AXIS_TRIGGER_RIGHT: return "JOY_AXIS_TRIGGER_RIGHT"
		JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y: return "JOY_AXIS_LEFT"
		JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y: return "JOY_AXIS_RIGHT"
		_: return ""


func _ensure_default_bindings() -> void:
	var defaults := {
		&"thrust": [[KEY_W, KEY_LOCATION_UNSPECIFIED]],
		&"airbrake": [[KEY_S, KEY_LOCATION_UNSPECIFIED]],
		&"bank_left": [[KEY_A, KEY_LOCATION_UNSPECIFIED]],
		&"bank_right": [[KEY_D, KEY_LOCATION_UNSPECIFIED]],
		&"fire_laser": [[KEY_CTRL, KEY_LOCATION_LEFT]],
		&"target_lock": [[KEY_SHIFT, KEY_LOCATION_LEFT]],
		&"fire_missile": [[KEY_SPACE, KEY_LOCATION_UNSPECIFIED]],
		&"nova_blast": [[KEY_B, KEY_LOCATION_UNSPECIFIED]],
		&"pause_menu": [[KEY_ESCAPE, KEY_LOCATION_UNSPECIFIED]],
	}
	for action: StringName in defaults:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var has_kb := false
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				has_kb = true
				break
		if not has_kb:
			for pair in defaults[action]:
				var kev := InputEventKey.new()
				kev.physical_keycode = pair[0]
				kev.keycode = pair[0]
				kev.location = pair[1]
				InputMap.action_add_event(action, kev)


func _save_custom_bindings() -> void:
	var cfg := ConfigFile.new()
	for action in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		var kb_events: Array[InputEvent] = []
		var pad_events: Array[InputEvent] = []
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				kb_events.append(ev)
			elif (ev is InputEventJoypadButton) or (ev is InputEventJoypadMotion):
				pad_events.append(ev)
		cfg.set_value("kb_bindings", str(action), kb_events)
		cfg.set_value("pad_bindings", str(action), pad_events)

	cfg.set_value("options", "music_volume", GameData.music_volume)
	cfg.set_value("options", "sfx_volume", GameData.sfx_volume)
	cfg.set_value("options", "invert_pitch", GameData.invert_pitch)
	cfg.set_value("options", "auto_stabilize", GameData.auto_stabilize)
	cfg.set_value("options", "voice_muted", GameData.voice_muted)
	cfg.save(CONTROLS_SAVE_PATH)


func _load_custom_bindings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONTROLS_SAVE_PATH) != OK:
		return
	if cfg.has_section("kb_bindings"):
		for action_str: String in cfg.get_section_keys("kb_bindings"):
			var action := StringName(action_str)
			if not InputMap.has_action(action):
				continue
			for existing in InputMap.action_get_events(action):
				if existing is InputEventKey:
					InputMap.action_erase_event(action, existing)
			for ev: InputEvent in cfg.get_value("pad_bindings", action_str, []):
				InputMap.action_add_event(action, ev)

	if cfg.has_section("options"):
		GameData.music_volume = clampf(float(cfg.get_value("options", "music_volume", GameData.music_volume)), 0.0, 1.0)
		GameData.sfx_volume = clampf(float(cfg.get_value("options", "sfx_volume", GameData.sfx_volume)), 0.0, 1.0)
		GameData.invert_pitch = bool(cfg.get_value("options", "invert_pitch", GameData.invert_pitch))
		GameData.auto_stabilize = bool(cfg.get_value("options", "auto_stabilize", GameData.auto_stabilize))
		GameData.voice_muted = bool(cfg.get_value("options", "voice_muted", GameData.voice_muted))


func _on_music_changed(val: float) -> void:
	GameData.music_volume = val
	_music_val_lbl.text = "%d%%" % int(roundf(val * 100.0))
	_save_custom_bindings()


func _on_sfx_changed(val: float) -> void:
	GameData.sfx_volume = val
	_sfx_val_lbl.text = "%d%%" % int(roundf(val * 100.0))
	_save_custom_bindings()


func _on_invert_pressed() -> void:
	GameData.invert_pitch = not GameData.invert_pitch
	_refresh_toggle_labels()
	_save_custom_bindings()
	SFX.play("lock_on", 0.0, 0.0)


func _on_stabilize_pressed() -> void:
	GameData.auto_stabilize = not GameData.auto_stabilize
	_refresh_toggle_labels()
	_save_custom_bindings()
	SFX.play("lock_on", 0.0, 0.0)


func _on_voice_pressed() -> void:
	GameData.voice_muted = not GameData.voice_muted
	_refresh_toggle_labels()
	_save_custom_bindings()
	SFX.play("lock_on", 0.0, 0.0)

func _refresh_toggle_labels() -> void:
	_invert_btn.text = "INVERT PITCH: %s" % ("ON" if GameData.invert_pitch else "OFF")
	_stabilize_btn.text = "AUTO-STABILIZE: %s" % ("ON" if GameData.auto_stabilize else "OFF")
	_voice_btn.text = "RADIO VOICE: %s" % ("MUTED" if GameData.voice_muted else "ON")
	_apply_toggle_style(_invert_btn, GameData.invert_pitch)
	_apply_toggle_style(_stabilize_btn, GameData.auto_stabilize)
	_apply_toggle_style(_voice_btn, not GameData.voice_muted)


func _apply_toggle_style(btn: Button, is_active: bool) -> void:
	var col := Color(0.25, 1.0, 0.78, 1.0) if is_active else Color(0.58, 0.70, 0.78, 0.85)
	btn.add_theme_color_override("font_color", col)
	btn.add_theme_color_override("font_hover_color", Color(0.85, 1.0, 0.96, 1.0))


func _bind_slider_selection_font(slider: HSlider, val_lbl: Label) -> void:
	if not is_instance_valid(slider) or not is_instance_valid(val_lbl):
		return
	val_lbl.add_theme_font_override("font", FONT_TOGGLE_OFF)
	var hovered := [false]
	var update_slider_font := func() -> void:
		var selected: bool = slider.has_focus() or hovered[0]
		val_lbl.add_theme_font_override("font", FONT_TOGGLE_ON if selected else FONT_TOGGLE_OFF)
	slider.focus_entered.connect(update_slider_font)
	slider.focus_exited.connect(update_slider_font)
	slider.mouse_entered.connect(func() -> void:
		hovered[0] = true
		update_slider_font.call()
	)
	slider.mouse_exited.connect(func() -> void:
		hovered[0] = false
		update_slider_font.call()
	)
