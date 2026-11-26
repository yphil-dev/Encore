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

const KBD_LABEL_TO_MARKERS := {
	"Flight": ["W", "A", "S", "D", "Up", "Down", "Left", "Right"],
	"Laser": ["LCtrl", "RCtrl"],
	"Lock": ["LShift", "RShift"],
	"FireMissile": ["Space"],
	"Blast": ["B"],
	"Pause": ["Esc"],
}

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
var _rebinding_original_text: String = ""

var _arc_burst_timer: float = 4.2
var _arc_active_timer: float = 0.0
var _arc_flicker_timer: float = 0.0

@onready var _callout_roots: Array[Control] = [
	$OptionsView/Panel/Margin/VBox/DiagramCanvas/PadCol/PadHolder/Pad/Callouts,
	$OptionsView/Panel/Margin/VBox/DiagramCanvas/KeyboardCol/KeyboardIcon/Callouts,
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

	if Engine.is_editor_hint():
		_sync_callout_markers()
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

	_apply_fixed_keyboard_bindings()
	_load_custom_pad_bindings()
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

	if event is InputEventJoypadButton and event.pressed:
		_apply_new_binding(event)
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion and absf(event.axis_value) > 0.6:
		var clean_motion := InputEventJoypadMotion.new()
		clean_motion.axis = event.axis
		clean_motion.axis_value = signf(event.axis_value)
		_apply_new_binding(clean_motion)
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
	_sync_callout_markers()


func _apply_fixed_keyboard_bindings() -> void:
	var fixed_keys := {
		&"thrust": [KEY_W, KEY_UP],
		&"airbrake": [KEY_S, KEY_DOWN],
		&"fire_laser": [KEY_CTRL],
		&"target_lock": [KEY_SHIFT],
		&"fire_missile": [KEY_SPACE],
		&"nova_blast": [KEY_B],
		&"pause_menu": [KEY_ESCAPE],
	}
	for action: StringName in fixed_keys:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for ev in InputMap.action_get_events(action):
			if ev is InputEventKey:
				InputMap.action_erase_event(action, ev)
		for k: Key in fixed_keys[action]:
			var kev := InputEventKey.new()
			kev.physical_keycode = k
			InputMap.action_add_event(action, kev)


func _setup_rebindable_labels() -> void:
	for root in _callout_roots:
		if not is_instance_valid(root) or root.get_parent().name != "Pad":
			continue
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
			lbl.gui_input.connect(_on_callout_label_gui_input.bind(lbl, action_name))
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


func _on_callout_label_gui_input(event: InputEvent, lbl: Label, action: StringName) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		_cancel_rebind()
		_rebinding_label = lbl
		_rebinding_action = action
		_rebinding_original_text = lbl.text
		lbl.text = "[ PRESS BUTTON ]"
		lbl.modulate = Color(1.0, 0.85, 0.2)
		SFX.play("lock_on", 2.0, 0.0)
		get_viewport().set_input_as_handled()


func _apply_new_binding(new_event: InputEvent) -> void:
	for existing in InputMap.action_get_events(_rebinding_action):
		if (existing is InputEventJoypadButton) or (existing is InputEventJoypadMotion):
			InputMap.action_erase_event(_rebinding_action, existing)

	InputMap.action_add_event(_rebinding_action, new_event)
	_save_custom_pad_bindings()

	_rebinding_label.text = _rebinding_original_text
	_rebinding_label.modulate = Color.WHITE
	_rebinding_label.add_theme_font_override("font", FONT_TOGGLE_OFF)
	_rebinding_label = null
	SFX.play("lock_on", 2.5, 0.0)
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
		if diagram_node.name != "Pad":
			root.queue_redraw()
			continue
		var targets_node := diagram_node.get_node_or_null("ButtonTargets")
		if not is_instance_valid(targets_node):
			continue

		var controls_box := root.get_node_or_null("Controls") as Control
		var label_parent: Node = controls_box if is_instance_valid(controls_box) else root
		var box_offset: Vector2 = controls_box.position if is_instance_valid(controls_box) else Vector2.ZERO

		for lbl in label_parent.get_children():
			if not (lbl is Label):
				continue

			var action_name: StringName = LABEL_TO_ACTION.get(lbl.name, StringName(lbl.name.to_snake_case()))
			if not InputMap.has_action(action_name):
				continue
			var target_markers := _get_action_target_markers(action_name, targets_node)
			if target_markers.is_empty():
				continue

			for child in lbl.get_children():
				if child is Marker2D:
					lbl.remove_child(child)
					child.free()

			var lbl_origin_in_diagram: Vector2 = root.position + box_offset + lbl.position
			for tm in target_markers:
				var m := Marker2D.new()
				m.position = (targets_node.position + tm.position) - lbl_origin_in_diagram
				m.self_modulate = tm.self_modulate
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


func _save_custom_pad_bindings() -> void:
	var cfg := ConfigFile.new()
	for action in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		var pad_events: Array[InputEvent] = []
		for ev in InputMap.action_get_events(action):
			if (ev is InputEventJoypadButton) or (ev is InputEventJoypadMotion):
				pad_events.append(ev)
		cfg.set_value("pad_bindings", str(action), pad_events)
	cfg.save(CONTROLS_SAVE_PATH)


func _load_custom_pad_bindings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONTROLS_SAVE_PATH) != OK or not cfg.has_section("pad_bindings"):
		return
	for action_str: String in cfg.get_section_keys("pad_bindings"):
		var action := StringName(action_str)
		if not InputMap.has_action(action):
			continue
		for existing in InputMap.action_get_events(action):
			if (existing is InputEventJoypadButton) or (existing is InputEventJoypadMotion):
				InputMap.action_erase_event(action, existing)
		for ev: InputEvent in cfg.get_value("pad_bindings", action_str, []):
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

			var is_side_list := controls_box is VBoxContainer
			var pts := PackedVector2Array()

			if is_side_list:
				var exit_right: bool = (lbl as Label).horizontal_alignment != HORIZONTAL_ALIGNMENT_RIGHT
				var dir_sign := 1.0 if exit_right else -1.0
				var anchor_x := (lbl_rect.end.x + 6.0 * scale_comp) if exit_right else (lbl_rect.position.x - 6.0 * scale_comp)
				var anchor_y := lbl_rect.get_center().y + (float(i) - float(markers.size() - 1) * 0.5) * 3.0 * scale_comp
				var label_anchor := Vector2(anchor_x, anchor_y)

				# Stagger horizontal elbow by row index so parallel vertical drops never overlap
				var row_idx := lbl.get_index()
				var step_out := (14.0 + float(row_idx) * 10.0) * scale_comp
				var elbow_x := anchor_x + dir_sign * step_out
				var c1 := Vector2(elbow_x, anchor_y)
				var c2 := Vector2(elbow_x, target_pt.y)
				pts = PackedVector2Array([label_anchor, c1, c2, target_pt])
			else:
				var text_below := lbl_rect.get_center().y > target_pt.y
				var anchor_y := lbl_rect.position.y - 4.0 if text_below else lbl_rect.end.y + 4.0
				var anchor_x := lbl_rect.get_center().x
				if markers.size() > 1:
					anchor_x += (float(i) - float(markers.size() - 1) * 0.5) * 14.0
				var label_anchor := Vector2(anchor_x, anchor_y)
				var mid_y := lerpf(label_anchor.y, target_pt.y, 0.5)
				pts = PackedVector2Array([label_anchor, Vector2(label_anchor.x, mid_y), Vector2(target_pt.x, mid_y), target_pt])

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
