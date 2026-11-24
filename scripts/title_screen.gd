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
@onready var _kbd_rect: TextureRect = $OptionsView/Panel/Margin/VBox/DiagramCanvas/KeyboardRect
@onready var _pad_rect: TextureRect = $OptionsView/Panel/Margin/VBox/DiagramCanvas/Ps4Rect

var _t: float = 0.0


func _ready() -> void:
	if is_instance_valid(_diagram_canvas):
		_diagram_canvas.draw.connect(_on_diagram_draw)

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
	if is_instance_valid(_diagram_canvas):
		_diagram_canvas.queue_redraw()
	if not Engine.is_editor_hint() and is_instance_valid(_back_btn):
		_back_btn.grab_focus()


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
	_invert_btn.text = "INVERT PITCH: ON" if GameData.invert_pitch else "INVERT PITCH: OFF"
	_voice_btn.text = "RADIO VOICE: MUTED" if SFX.voice_muted else "RADIO VOICE: ON"


# Draws the divider, headers, and leader arrows pointing to Keyboard (left) & PS4 Pad (right)
func _on_diagram_draw() -> void:
	if not is_instance_valid(_kbd_rect) or not is_instance_valid(_pad_rect):
		return

	var font: Font = get_theme_default_font()
	var w := _diagram_canvas.size.x
	var h := _diagram_canvas.size.y
	var cx := w * 0.5

	# Center vertical divider
	_diagram_canvas.draw_line(Vector2(cx, 12.0), Vector2(cx, h - 12.0), Color(0.2, 0.95, 1.0, 0.25), 1.5)

	# Section Titles
	_diagram_canvas.draw_string(font, Vector2(20.0, 26.0), "KEYBOARD", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.45, 0.85, 0.95, 0.85))
	_diagram_canvas.draw_string(font, Vector2(cx + 20.0, 26.0), "CONTROLLER", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(0.45, 0.85, 0.95, 0.85))

	# --- LEFT: KEYBOARD CALLOUTS (Anchored relative to KeyboardRect) ---
	var kr := _kbd_rect.get_rect()
	var k_ctrl   := Vector2(kr.position.x + kr.size.x * 0.08, kr.position.y + kr.size.y * 0.84)
	var k_shift  := Vector2(kr.position.x + kr.size.x * 0.10, kr.position.y + kr.size.y * 0.66)
	var k_space  := Vector2(kr.position.x + kr.size.x * 0.42, kr.position.y + kr.size.y * 0.86)
	var k_b      := Vector2(kr.position.x + kr.size.x * 0.48, kr.position.y + kr.size.y * 0.68)
	var k_arrows := Vector2(kr.position.x + kr.size.x * 0.86, kr.position.y + kr.size.y * 0.80)

	_draw_arrow_callout(font, Vector2(kr.position.x - 16.0, kr.position.y + 18.0),  k_shift,  "SHIFT  LOCK", false)
	_draw_arrow_callout(font, Vector2(kr.position.x - 16.0, kr.end.y - 12.0),       k_ctrl,   "CTRL  LASERS", false)
	_draw_arrow_callout(font, Vector2(kr.position.x + kr.size.x * 0.42, kr.end.y + 34.0), k_space, "SPACE  THRUST", false)
	_draw_arrow_callout(font, Vector2(kr.end.x + 16.0, kr.position.y + 18.0),       k_b,      "B  MISSILES", true)
	_draw_arrow_callout(font, Vector2(kr.end.x + 16.0, kr.end.y - 12.0),            k_arrows, "ARROWS  FLIGHT", true)

	# --- RIGHT: PS4 CONTROLLER CALLOUTS (Anchored relative to Ps4Rect) ---
	var pr := _pad_rect.get_rect()
	var p_l12   := Vector2(pr.position.x + pr.size.x * 0.21, pr.position.y + pr.size.y * 0.14)
	var p_stick := Vector2(pr.position.x + pr.size.x * 0.34, pr.position.y + pr.size.y * 0.66)
	var p_r12   := Vector2(pr.position.x + pr.size.x * 0.79, pr.position.y + pr.size.y * 0.14)
	var p_tri   := Vector2(pr.position.x + pr.size.x * 0.78, pr.position.y + pr.size.y * 0.36)
	var p_sqr   := Vector2(pr.position.x + pr.size.x * 0.71, pr.position.y + pr.size.y * 0.47)
	var p_cross := Vector2(pr.position.x + pr.size.x * 0.78, pr.position.y + pr.size.y * 0.58)

	# Left of PS4 pad
	_draw_arrow_callout(font, Vector2(pr.position.x - 18.0, pr.position.y + 14.0), p_l12,   "L1 / L2  AIRBRAKE", false)
	_draw_arrow_callout(font, Vector2(pr.position.x - 18.0, pr.end.y - 16.0),      p_stick, "L-STICK  FLIGHT", false)

	# Right of PS4 pad
	_draw_arrow_callout(font, Vector2(pr.end.x + 18.0, pr.position.y + 4.0),       p_r12,   "R1 / R2  THRUST", true)
	_draw_arrow_callout(font, Vector2(pr.end.x + 18.0, pr.position.y + 38.0),      p_tri,   "TRI  TARGET LOCK", true)
	_draw_arrow_callout(font, Vector2(pr.end.x + 18.0, pr.position.y + 72.0),      p_sqr,   "SQR  MISSILES", true)
	_draw_arrow_callout(font, Vector2(pr.end.x + 18.0, pr.position.y + 106.0),     p_cross, "X  LASERS", true)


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
