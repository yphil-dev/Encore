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

@onready var _diagram_canvas: Control = $OptionsView/Panel/Margin/VBox/DiagramCanvas
@onready var _key_grid: GridContainer = $OptionsView/Panel/Margin/VBox/DiagramCanvas/KeyboardCol/KeyGrid
@onready var _pad_rect: TextureRect = $OptionsView/Panel/Margin/VBox/DiagramCanvas/PadCol/PadHolder/Pad

const FONT_TOGGLE_ON: Font = preload("res://fonts/MeromSans-Italic.ttf")
const FONT_TOGGLE_OFF: Font = preload("res://fonts/MeromSans-Regular.ttf")

const CONTROLS_SAVE_PATH := "user://controls.cfg"

const LABEL_TO_ACTION := {
	"Lock": &"target_lock",
	"Blast": &"nova_blast",
	"Laser": &"fire_laser",
	"FireMissile": &"fire_missile",
	"Airbrake": &"airbrake",
	"Thrust": &"thrust",
	"Flight": &"flight_control",
	"Pause Menu": &"pause_menu",
}

const KEYBOARD_ROWS := [
	{"title": "THRUST", "action": &"thrust"},
	{"title": "AIRBRAKE", "action": &"airbrake"},
	{"title": "LASER GUN", "action": &"fire_laser"},
	{"title": "TARGET LOCK", "action": &"target_lock"},
	{"title": "FIRE MISSILE", "action": &"fire_missile"},
	{"title": "BLAST BOMB", "action": &"nova_blast"},
	{"title": "FLIGHT CONTROL", "action": &"flight_control"},
	{"title": "PAUSE MENU", "action": &"pause_menu"},
]

const JOY_BUTTON_TO_NODE := {
	JOY_BUTTON_A: "Cross",
	JOY_BUTTON_B: "Circle",
	JOY_BUTTON_X: "Square",
	JOY_BUTTON_Y: "Triangle",
	JOY_BUTTON_LEFT_SHOULDER: "L1",
	JOY_BUTTON_RIGHT_SHOULDER: "R1",
	JOY_BUTTON_BACK: "Select",
	JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "StickL",
	JOY_BUTTON_RIGHT_STICK: "StickR",
}

const JOY_AXIS_TO_NODE := {
	JOY_AXIS_TRIGGER_LEFT: "L2",
	JOY_AXIS_TRIGGER_RIGHT: "R2",
	JOY_AXIS_LEFT_X: "StickL",
	JOY_AXIS_LEFT_Y: "StickL",
	JOY_AXIS_RIGHT_X: "StickR",
	JOY_AXIS_RIGHT_Y: "StickR",
}

var _rebinding_label: Label = null
var _rebinding_action: StringName = &""
var _rebinding_is_pad: bool = false
var _rebinding_original_text: String = ""

var _arc_burst_timer: float = 4.2
var _arc_active_timer: float = 0.0
var _arc_flicker_timer: float = 0.0

@onready var _callout_roots: Array[Control] = [
	$OptionsView/Panel/Margin/VBox/DiagramCanvas/PadCol/PadHolder/Pad/Callouts
]

@export_range(0.5, 10.0, 0.5) var callout_line_width: float = 2.0:
	set(value):
		callout_line_width = value
		for root in _callout_roots:
			if is_instance_valid(root):
				root.queue_redraw()

var _t: float = 0.0


func _ready() -> void:
	if is_instance_valid(_title_lbl):
		_title_lbl.draw.connect(_on_title_arcs_draw)
	if is_instance_valid(_diagram_canvas):
		_diagram_canvas.draw.connect(_on_diagram_draw)
	for root in _callout_roots:
		if is_instance_valid(root):
			if not root.draw.is_connected(_on_callouts_draw.bind(root)):
				root.draw.connect(_on_callouts_draw.bind(root))
			if not root.item_rect_changed.is_connected(root.queue_redraw):
				root.item_rect_changed.connect(root.queue_redraw)
			var controls_box := root.get_node_or_null("Controls") as Container
			if is_instance_valid(controls_box) and not controls_box.sort_children.is_connected(root.queue_redraw):
				controls_box.sort_children.connect(root.queue_redraw)

	_build_keyboard_grid()

	if Engine.is_editor_hint():
		return

	process_mode = Node.PROCESS_MODE_ALWAYS

	# Single-line huge "ENCORE AGAIN" banner at the top, leaving center clear for the 3D ship
	if is_instance_valid(_title_lbl):
		_title_lbl.text = "ENCORE AGAIN"
		_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_lbl.add_theme_font_size_override("font_size", 112)
		_title_lbl.offset_left = -560.0
		_title_lbl.offset_right = 560.0
		_title_lbl.offset_top = 42.0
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

	for btn in [_play_btn, _options_btn, _back_btn, _invert_btn, _voice_btn]:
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

	_load_custom_bindings()
	_refresh_keyboard_grid()
	_setup_rebindable_labels()
	_show_main_view()
	await get_tree().process_frame
	_sync_callout_markers()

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
		_sync_callout_markers()
		if is_instance_valid(_diagram_canvas):
			_diagram_canvas.queue_redraw()
		for root in _callout_roots:
			if is_instance_valid(root):
				root.queue_redraw()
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
		_sync_callout_markers()
		if is_instance_valid(_diagram_canvas):
			_diagram_canvas.queue_redraw()
		for root in _callout_roots:
			if is_instance_valid(root):
				root.queue_redraw()


func _input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or _rebinding_label == null:
		return

	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_cancel_rebind()
		get_viewport().set_input_as_handled()
		return

	if _rebinding_is_pad:
		if event is InputEventJoypadButton and event.pressed:
			_apply_new_binding(event)
			get_viewport().set_input_as_handled()
		elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
			var clean_motion := InputEventJoypadMotion.new()
			clean_motion.axis = event.axis
			clean_motion.axis_value = signf(event.axis_value)
			_apply_new_binding(clean_motion)
			get_viewport().set_input_as_handled()
	else:
		if event is InputEventKey and event.pressed and not event.echo:
			_apply_new_binding(event)
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not visible or _rebinding_label != null:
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
		hud.set_shared_logo_visible(GameData.show_splash)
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
	_sync_callout_markers()


var _key_badges: Dictionary = {}


func _build_keyboard_grid() -> void:
	if not is_instance_valid(_key_grid):
		return
	for child in _key_grid.get_children():
		_key_grid.remove_child(child)
		child.free()
	_key_badges.clear()

	var pill_style := StyleBoxFlat.new()
	pill_style.bg_color = Color(0.04, 0.12, 0.17, 0.8)
	pill_style.border_color = Color(0.25, 1.0, 0.78, 0.45)
	pill_style.set_border_width_all(1)
	pill_style.set_corner_radius_all(3)
	pill_style.content_margin_left = 8
	pill_style.content_margin_right = 8
	pill_style.content_margin_top = 2
	pill_style.content_margin_bottom = 2

	for row in KEYBOARD_ROWS:
		var title_text: String = row.title
		var action_name: StringName = row.action

		var name_lbl := Label.new()
		name_lbl.text = title_text
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_override("font", FONT_TOGGLE_OFF)
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", Color(0.82, 0.94, 0.96))
		_key_grid.add_child(name_lbl)

		var badge := Label.new()
		badge.custom_minimum_size = Vector2(104, 0)
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_font_override("font", FONT_TOGGLE_ON)
		badge.add_theme_font_size_override("font_size", 13)
		badge.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
		badge.add_theme_stylebox_override("normal", pill_style)
		badge.mouse_filter = Control.MOUSE_FILTER_STOP
		badge.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		badge.gui_input.connect(_on_callout_label_gui_input.bind(badge, action_name, false))
		badge.mouse_entered.connect(func() -> void:
			if _rebinding_label != badge:
				badge.modulate = Color(1.25, 1.25, 1.25)
		)
		badge.mouse_exited.connect(func() -> void:
			if _rebinding_label != badge:
				badge.modulate = Color.WHITE
		)
		_key_grid.add_child(badge)
		_key_badges[action_name] = badge

	_refresh_keyboard_grid()


func _refresh_keyboard_grid() -> void:
	for action_name: StringName in _key_badges:
		var badge: Label = _key_badges[action_name]
		if not is_instance_valid(badge) or not InputMap.has_action(action_name):
			continue
		var keys: Array[String] = []
		for ev in InputMap.action_get_events(action_name):
			if ev is InputEventKey:
				var code: Key = ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode
				if ev.physical_keycode != KEY_NONE:
					code = DisplayServer.keyboard_get_keycode_from_physical(ev.physical_keycode)
				var s := OS.get_keycode_string(code).to_upper()
				if s != "" and not keys.has(s):
					keys.append(s)
		if action_name == &"flight_control":
			if "Z" in keys or "Q" in keys:
				badge.text = "ZQSD"
			elif "W" in keys or "A" in keys:
				badge.text = "WASD"
			else:
				badge.text = "ARROW KEYS"
		else:
			badge.text = " / ".join(keys) if not keys.is_empty() else "---"


func _ensure_flight_action() -> void:
	if not InputMap.has_action(&"flight_control"):
		InputMap.add_action(&"flight_control")
		var stick_ev := InputEventJoypadMotion.new()
		stick_ev.axis = JOY_AXIS_LEFT_X
		stick_ev.axis_value = 1.0
		InputMap.action_add_event(&"flight_control", stick_ev)
		for k: Key in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
			var kev := InputEventKey.new()
			kev.physical_keycode = k
			InputMap.action_add_event(&"flight_control", kev)


func _setup_rebindable_labels() -> void:
	_ensure_flight_action()
	for root in _callout_roots:
		if not is_instance_valid(root):
			continue
		var is_pad := root.get_parent().name == "Pad"
		var controls_box := root.get_node_or_null("Controls")
		var label_parent: Node = controls_box if is_instance_valid(controls_box) else root

		for lbl in label_parent.get_children():
			if not (lbl is Label):
				continue
			var action_name: StringName = LABEL_TO_ACTION.get(lbl.name, StringName(lbl.name.to_snake_case()))
			if not InputMap.has_action(action_name):
				continue

			lbl.add_theme_font_override("font", FONT_TOGGLE_OFF)
			lbl.mouse_filter = Control.MOUSE_FILTER_STOP
			lbl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			lbl.gui_input.connect(_on_callout_label_gui_input.bind(lbl, action_name, is_pad))
			lbl.mouse_entered.connect(func() -> void:
				if _rebinding_label != lbl:
					lbl.modulate = Color(0.25, 1.0, 0.78)
					lbl.add_theme_font_override("font", FONT_TOGGLE_ON)
			)
			lbl.mouse_exited.connect(func() -> void:
				if _rebinding_label != lbl:
					lbl.modulate = Color.WHITE
					lbl.add_theme_font_override("font", FONT_TOGGLE_OFF)
			)


func _on_callout_label_gui_input(event: InputEvent, lbl: Label, action: StringName, is_pad: bool) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		_cancel_rebind()
		_rebinding_label = lbl
		_rebinding_action = action
		_rebinding_is_pad = is_pad
		_rebinding_original_text = lbl.text
		if action == &"flight_control" and not is_pad:
			lbl.text = "[ WASD / ARROWS ]"
		else:
			lbl.text = "[ PRESS BUTTON ]" if is_pad else "[ PRESS KEY ]"
		lbl.modulate = Color(1.0, 0.85, 0.2)
		SFX.play("lock_on", 2.0, 0.0)
		get_viewport().set_input_as_handled()


func _apply_new_binding(new_event: InputEvent) -> void:
	if _rebinding_action == &"flight_control" and not _rebinding_is_pad and new_event is InputEventKey:
		var phys: Key = new_event.physical_keycode
		var logical: Key = new_event.keycode
		var is_wasd := (phys in [KEY_W, KEY_A, KEY_S, KEY_D]) or (logical in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Z, KEY_Q])
		var is_arrows := (phys in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]) or (logical in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT])
		if not is_wasd and not is_arrows:
			return # Ignore any key other than WASD/ZQSD or Arrow keys

		for existing in InputMap.action_get_events(&"flight_control"):
			if existing is InputEventKey:
				InputMap.action_erase_event(&"flight_control", existing)

		var target_keys: Array = [KEY_W, KEY_A, KEY_S, KEY_D] if is_wasd else [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]
		for k: Key in target_keys:
			var kev := InputEventKey.new()
			kev.physical_keycode = k
			InputMap.action_add_event(&"flight_control", kev)
	else:
		for existing in InputMap.action_get_events(_rebinding_action):
			var existing_is_pad := (existing is InputEventJoypadButton) or (existing is InputEventJoypadMotion)
			if existing_is_pad == _rebinding_is_pad:
				InputMap.action_erase_event(_rebinding_action, existing)

		InputMap.action_add_event(_rebinding_action, new_event)

	_save_custom_bindings()

	var was_pad := _rebinding_is_pad
	_rebinding_label.text = _rebinding_original_text
	_rebinding_label.modulate = Color.WHITE
	if was_pad:
		_rebinding_label.add_theme_font_override("font", FONT_TOGGLE_OFF)
	_rebinding_label = null
	SFX.play("lock_on", 2.5, 0.0)

	_refresh_keyboard_grid()
	_sync_callout_markers()


func _cancel_rebind() -> void:
	if is_instance_valid(_rebinding_label):
		_rebinding_label.text = _rebinding_original_text
		_rebinding_label.modulate = Color.WHITE
		_rebinding_label.add_theme_font_override("font", FONT_TOGGLE_OFF)
	_rebinding_label = null


func _sync_callout_markers() -> void:
	for root in _callout_roots:
		if not is_instance_valid(root) or not root.is_visible_in_tree():
			continue
		var diagram_node := root.get_parent() as Control
		var is_pad := diagram_node.name == "Pad"
		var targets_node := diagram_node.get_node_or_null("ButtonTargets") if is_pad else null
		if is_pad and not is_instance_valid(targets_node):
			continue

		var controls_box := root.get_node_or_null("Controls")
		var label_parent: Node = controls_box if is_instance_valid(controls_box) else root

		for lbl in label_parent.get_children():
			if not (lbl is Label):
				continue
			var action_name: StringName = LABEL_TO_ACTION.get(lbl.name, StringName(lbl.name.to_snake_case()))
			if not InputMap.has_action(action_name):
				continue

			var target_points: Array[Vector2] = []
			var target_colors: Array[Color] = []

			if is_pad:
				for tm in _get_action_target_markers(action_name, targets_node):
					target_points.append(targets_node.position + tm.position)
					target_colors.append(tm.self_modulate)
			else:
				for pt in _get_action_kbd_positions(action_name):
					target_points.append(pt)
					target_colors.append(Color.WHITE)

			if target_points.is_empty():
				continue

			var existing_colors: Array[Color] = []
			for child in lbl.get_children():
				if child is Marker2D:
					existing_colors.append(child.self_modulate)
					lbl.remove_child(child)
					child.free()

			var parent_offset: Vector2 = (lbl.get_parent() as Control).position if lbl.get_parent() != root else Vector2.ZERO
			var lbl_origin_in_diagram: Vector2 = root.position + parent_offset + lbl.position

			for i in range(target_points.size()):
				var m := Marker2D.new()
				m.position = target_points[i] - lbl_origin_in_diagram
				var col := target_colors[i]
				if not col.is_equal_approx(Color.WHITE):
					m.self_modulate = col
				elif i < existing_colors.size():
					m.self_modulate = existing_colors[i]
				lbl.add_child(m)

		root.queue_redraw()


func _get_action_target_markers(action: StringName, targets_node: Node) -> Array[Marker2D]:
	var found: Array[Marker2D] = []
	for ev in InputMap.action_get_events(action):
		var marker_name := ""
		if ev is InputEventJoypadButton:
			marker_name = JOY_BUTTON_TO_NODE.get(ev.button_index, "")
		elif ev is InputEventJoypadMotion:
			marker_name = JOY_AXIS_TO_NODE.get(ev.axis, "")
		if marker_name != "":
			var target := targets_node.get_node_or_null(marker_name) as Marker2D
			if is_instance_valid(target) and not found.has(target):
				found.append(target)
	return found


func _get_action_kbd_positions(action: StringName) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey:
			var code: Key = ev.keycode if ev.keycode != KEY_NONE else ev.physical_keycode
			var pt := _get_kbd_key_pos(code)
			if pt != Vector2.ZERO:
				var duplicate := false
				for existing in pts:
					if existing.distance_to(pt) < 4.0:
						duplicate = true
						break
				if not duplicate:
					pts.append(pt)
	return pts


# Procedural QWERTY coordinate lookup in KB TextureRect space (460 x 210) — zero Marker2D nodes needed
func _get_kbd_key_pos(code: Key) -> Vector2:
	var u := 19.0
	var x0 := 16.0

	# Row 0: Esc & F1-F12
	if code == KEY_ESCAPE:
		return Vector2(x0 + 0.5 * u, 44.0)
	if code >= KEY_F1 and code <= KEY_F12:
		var fi := int(code - KEY_F1)
		var group_gap := (0.5 if fi >= 4 else 0.0) + (0.5 if fi >= 8 else 0.0)
		return Vector2(x0 + (2.0 + float(fi) + group_gap) * u, 44.0)

	# Row 1: ` 1 2 3 4 5 6 7 8 9 0 - = Backspace
	if code == KEY_BACKSPACE:
		return Vector2(x0 + 14.0 * u, 68.0)
	var row1 := "`1234567890-="
	var ch := char(int(code)).to_upper() if (code >= 32 and code <= 126) else ""
	if ch != "" and row1.find(ch) != -1:
		return Vector2(x0 + (0.5 + float(row1.find(ch))) * u, 68.0)

	# Row 2: Tab Q W E R T Y U I O P [ ] \
	if code == KEY_TAB:
		return Vector2(x0 + 0.75 * u, 90.0)
	var row2 := "QWERTYUIOP[]\\"
	if ch != "" and row2.find(ch) != -1:
		return Vector2(x0 + (2.0 + float(row2.find(ch))) * u, 90.0)

	# Row 3: Caps A S D F G H J K L ; ' Enter
	if code == KEY_CAPSLOCK:
		return Vector2(x0 + 0.9 * u, 112.0)
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		return Vector2(x0 + 13.8 * u, 112.0)
	var row3 := "ASDFGHJKL;'"
	if ch != "" and row3.find(ch) != -1:
		return Vector2(x0 + (2.25 + float(row3.find(ch))) * u, 112.0)

	# Row 4: Shift Z X C V B N M , . / RShift + Up Arrow
	if code == KEY_SHIFT:
		return Vector2(x0 + 1.1 * u, 134.0)
	if code == KEY_UP:
		return Vector2(340.0, 134.0)
	var row4 := "ZXCVBNM,./"
	if ch != "" and row4.find(ch) != -1:
		return Vector2(x0 + (2.75 + float(row4.find(ch))) * u, 134.0)

	# Row 5: Ctrl Alt Space + Left / Down / Right Arrows
	match code:
		KEY_CTRL:
			return Vector2(x0 + 0.75 * u, 155.0)
		KEY_ALT:
			return Vector2(x0 + 3.1 * u, 155.0)
		KEY_SPACE:
			return Vector2(x0 + 7.2 * u, 155.0)
		KEY_LEFT:
			return Vector2(321.0, 155.0)
		KEY_DOWN:
			return Vector2(340.0, 155.0)
		KEY_RIGHT:
			return Vector2(359.0, 155.0)

	return Vector2.ZERO


func _save_custom_bindings() -> void:
	var cfg := ConfigFile.new()
	for action in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		cfg.set_value("bindings", str(action), InputMap.action_get_events(action))
	cfg.save(CONTROLS_SAVE_PATH)


func _load_custom_bindings() -> void:
	_ensure_flight_action()
	var cfg := ConfigFile.new()
	if cfg.load(CONTROLS_SAVE_PATH) != OK:
		return
	for action_str: String in cfg.get_section_keys("bindings"):
		var action := StringName(action_str)
		if not InputMap.has_action(action):
			continue
		InputMap.action_erase_events(action)
		for ev: InputEvent in cfg.get_value("bindings", action_str, []):
			InputMap.action_add_event(action, ev)


func _on_music_changed(val: float) -> void:
	GameData.music_volume = val
	GameData.apply_audio_prefs()
	GameData.save_prefs()
	_music_val_lbl.text = "%d%%" % int(roundf(val * 100.0))


func _on_sfx_changed(val: float) -> void:
	GameData.sfx_volume = val
	GameData.apply_audio_prefs()
	GameData.save_prefs()
	_sfx_val_lbl.text = "%d%%" % int(roundf(val * 100.0))
	SFX.play("lock_on", 2.0, 0.0)


func _on_invert_pressed() -> void:
	GameData.invert_pitch = not GameData.invert_pitch
	GameData.save_prefs()
	_refresh_toggle_labels()
	SFX.play("lock_on", 2.0, 0.0)


func _on_voice_pressed() -> void:
	SFX.voice_muted = not SFX.voice_muted
	GameData.save_prefs()
	_refresh_toggle_labels()
	SFX.play("lock_on", 2.0, 0.0)


func _refresh_toggle_labels() -> void:
	_apply_toggle_style(_invert_btn, "INVERT PITCH: ON" if GameData.invert_pitch else "INVERT PITCH: OFF", GameData.invert_pitch)
	_apply_toggle_style(_voice_btn, "RADIO VOICE: MUTED" if SFX.voice_muted else "RADIO VOICE: ON", not SFX.voice_muted)


func _apply_toggle_style(btn: Button, label_text: String, _is_active: bool) -> void:
	if not is_instance_valid(btn):
		return
	btn.text = label_text
	var selected: bool = btn.has_focus() or btn.is_hovered()
	btn.add_theme_font_override("font", FONT_TOGGLE_ON if selected else FONT_TOGGLE_OFF)


func _bind_slider_selection_font(slider: HSlider, val_lbl: Label) -> void:
	if not is_instance_valid(slider):
		return
	var hovered := false
	var update_font := func() -> void:
		var selected: bool = slider.has_focus() or hovered
		var f: Font = FONT_TOGGLE_ON if selected else FONT_TOGGLE_OFF
		if is_instance_valid(val_lbl):
			val_lbl.add_theme_font_override("font", f)
	update_font.call()
	slider.focus_entered.connect(update_font)
	slider.focus_exited.connect(update_font)
	slider.mouse_entered.connect(func() -> void:
		hovered = true
		update_font.call()
	)
	slider.mouse_exited.connect(func() -> void:
		hovered = false
		update_font.call()
	)


func _get_fitted_tex_rect(tex_rect: TextureRect) -> Rect2:
	var box := tex_rect.get_rect()
	if tex_rect.texture == null:
		return box
	var tex_size := tex_rect.texture.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return box
	var scale := minf(box.size.x / tex_size.x, box.size.y / tex_size.y)
	var fitted_size := tex_size * scale
	var fitted_pos := box.position + (box.size - fitted_size) * 0.5
	return Rect2(fitted_pos, fitted_size)


# Draws the divider, headers, and leader arrows from scene Label/Marker2D nodes behind KbdRect and Ps4Rect
func _on_diagram_draw() -> void:
	var font: Font = get_theme_default_font()
	var w := _diagram_canvas.size.x
	var cx := w * 0.5

# Draws ON TOP of KbdRect and Ps4Rect
func _on_callouts_draw(root: Control) -> void:
	var controls_box := root.get_node_or_null("Controls")
	var label_parent: Node = controls_box if is_instance_valid(controls_box) else root

	# Compensate for parent scale (e.g., Pad scaled at 0.414) so line thickness matches across both diagrams
	var parent_ctrl := root.get_parent() as Control
	var root_scale := parent_ctrl.scale.x if is_instance_valid(parent_ctrl) else 1.0
	var scale_comp := 1.0 / root_scale if root_scale > 0.01 else 1.0
	var line_width := callout_line_width * scale_comp
	var box_offset: Vector2 = controls_box.position if is_instance_valid(controls_box) else Vector2.ZERO

	for lbl in label_parent.get_children():
		if not (lbl is Label) or not lbl.visible:
			continue

		var lbl_pos: Vector2 = box_offset + lbl.position
		var lbl_rect := Rect2(lbl_pos, lbl.size)

		var markers: Array[Marker2D] = []
		for child in lbl.get_children():
			if child is Marker2D:
				markers.append(child)

		markers.sort_custom(func(a: Marker2D, b: Marker2D) -> bool:
			return a.position.x < b.position.x
		)

		for i in range(markers.size()):
			var marker := markers[i]
			var target_pt: Vector2 = lbl_pos + marker.position

			# Custom color per line via Marker2D's Visibility > Self Modulate
			var line_col := marker.self_modulate
			if line_col.is_equal_approx(Color.WHITE):
				line_col = Color(0.2, 0.95, 1.0, 0.9)

			var text_below := lbl_rect.get_center().y > target_pt.y
			var anchor_y := lbl_rect.position.y - 4.0 if text_below else lbl_rect.end.y + 4.0
			var anchor_x := lbl_rect.get_center().x
			if markers.size() > 1:
				anchor_x += (float(i) - float(markers.size() - 1) * 0.5) * 14.0

			var label_anchor := Vector2(anchor_x, anchor_y)
			var mid_y := lerpf(label_anchor.y, target_pt.y, 0.5)
			var corner_1 := Vector2(label_anchor.x, mid_y)
			var corner_2 := Vector2(target_pt.x, mid_y)

			var pts := PackedVector2Array([label_anchor])
			if absf(corner_1.y - label_anchor.y) > 0.5:
				pts.append(corner_1)
			if absf(corner_2.x - corner_1.x) > 0.5:
				pts.append(corner_2)
			if (target_pt - corner_2).length_squared() > 0.5:
				pts.append(target_pt)

			if pts.size() >= 2:
				root.draw_polyline(pts, line_col, line_width, true)



func _draw_arrow_callout(font: Font, label_anchor: Vector2, target_pt: Vector2, text: String, text_on_right: bool) -> void:
	var line_col := Color(0.2, 0.95, 1.0, 0.82)
	var text_col := Color(0.88, 0.97, 1.0, 0.98)
	var font_size := 14

	var elbow_x := label_anchor.x + (12.0 if text_on_right else -12.0)
	var elbow := Vector2(elbow_x, label_anchor.y)

	# Leader line from label -> elbow -> button target
	_diagram_canvas.draw_line(label_anchor, elbow, line_col, 1.5)
	_diagram_canvas.draw_line(elbow, target_pt, line_col, 1.5)

	# Arrowhead pointing directly at the button
	var dir := (target_pt - elbow).normalized()
	var perp := Vector2(-dir.y, dir.x)
	var tip := target_pt
	var wing_a := tip - dir * 8.0 + perp * 4.5
	var wing_b := tip - dir * 8.0 - perp * 4.5
	_diagram_canvas.draw_colored_polygon(PackedVector2Array([tip, wing_a, wing_b]), line_col)

	# Label text
	var text_w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var tx := label_anchor.x + 6.0 if text_on_right else label_anchor.x - text_w - 6.0
	_diagram_canvas.draw_string(font, Vector2(tx, label_anchor.y + 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_col)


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
