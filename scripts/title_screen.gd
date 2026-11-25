@tool
extends Control

signal play_pressed

@onready var _main_view: Control = $MainView
@onready var _options_view: Control = $OptionsView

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
@onready var _kbd_rect: TextureRect = $OptionsView/Panel/Margin/VBox/DiagramCanvas/KB
@onready var _pad_rect: TextureRect = $OptionsView/Panel/Margin/VBox/DiagramCanvas/Pad

const FONT_TOGGLE_ON: Font = preload("res://fonts/MeromSans-Italic.ttf")
const FONT_TOGGLE_OFF: Font = preload("res://fonts/MeromSans-Regular.ttf")

@onready var _callout_roots: Array[Control] = [
	$OptionsView/Panel/Margin/VBox/DiagramCanvas/KB/Callouts,
	$OptionsView/Panel/Margin/VBox/DiagramCanvas/Pad/Callouts
]

@export_range(0.5, 10.0, 0.5) var callout_line_width: float = 2.0:
	set(value):
		callout_line_width = value
		for root in _callout_roots:
			if is_instance_valid(root):
				root.queue_redraw()

var _t: float = 0.0


func _ready() -> void:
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
		return

	process_mode = Node.PROCESS_MODE_ALWAYS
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
	if Engine.is_editor_hint() and is_instance_valid(_diagram_canvas):
		_diagram_canvas.queue_redraw()
	if Engine.is_editor_hint():
		for root in _callout_roots:
			if is_instance_valid(root):
				root.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not visible:
		return

	# Allow ESC or Circle/B in Options to return to Main Title view
	if _options_view.visible:
		var esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
		var joy_back: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
		if esc or joy_back or event.is_action_pressed("ui_cancel"):
			_show_main_view()
			get_viewport().set_input_as_handled()


func _show_main_view() -> void:
	_main_view.visible = true
	_options_view.visible = false
	if not Engine.is_editor_hint() and is_instance_valid(_play_btn):
		_play_btn.grab_focus()


func _show_options_view() -> void:
	_main_view.visible = false
	_options_view.visible = true
	if not Engine.is_editor_hint() and is_instance_valid(_back_btn):
		_back_btn.grab_focus()
	await get_tree().process_frame
	if is_instance_valid(_diagram_canvas):
		_diagram_canvas.queue_redraw()
	for root in _callout_roots:
		if is_instance_valid(root):
			root.queue_redraw()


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


func _apply_toggle_style(btn: Button, label_text: String, is_active: bool) -> void:
	if not is_instance_valid(btn):
		return
	btn.text = label_text
	btn.add_theme_font_override("font", FONT_TOGGLE_ON if is_active else FONT_TOGGLE_OFF)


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

	var inv_xform := root.get_global_transform().affine_inverse()

	# Compensate for parent scale (e.g., Pad scaled at 0.414) so line thickness matches across both diagrams
	var root_scale := root.get_global_transform().get_scale().x
	var scale_comp := 1.0 / root_scale if root_scale > 0.01 else 1.0
	var line_width := callout_line_width * scale_comp

	for lbl in label_parent.get_children():
		if not (lbl is Label) or not lbl.visible:
			continue

		var lbl_pos: Vector2 = inv_xform * lbl.global_position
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
			var target_pt: Vector2 = inv_xform * (lbl.global_position + marker.position)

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
