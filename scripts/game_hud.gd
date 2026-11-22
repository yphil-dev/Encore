extends CanvasLayer

var _lives_label: Label
var _hull_label: Label
var _score_label: Label

var _heat_bar: ColorRect
var _heat_bg: ColorRect
var _overheat_label: Label
var _game_over_panel: CenterContainer
var _final_score_label: Label
var _flash_rect: ColorRect
var _pitch_label: Label
var score: int = 0

const COLOR_REG_MISSILE := Color(0.2, 0.72, 1.0, 1.0)
const COLOR_HOMING_MISSILE := Color(1.0, 0.48, 0.10, 1.0)

var _reg_mag_holder: Control
var _reg_mag_row: HBoxContainer
var _reg_mag_pips: Array[ColorRect] = []
var _reg_mag_revealed: bool = false

var _homing_mag_holder: Control
var _homing_mag_row: HBoxContainer
var _homing_mag_pips: Array[ColorRect] = []
var _homing_mag_revealed: bool = false

var _radar: TacticalRadar

var _pause_panel: CenterContainer

var _lattice_label: Label
var _danger_label: Label

var _splash_panel: Control
var _level_clear_panel: CenterContainer

var _warn_pulse: float = 0.0

var _briefing_panel: CenterContainer
var _briefing_title_lbl: Label

var font_big: Font = preload("res://fonts/MeromSans-Medium.ttf")
var font_small: Font = preload("res://fonts/MeromSans-Italic.ttf")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_bind_joypad_ui_actions()
	_ensure_built()


func _restart_level() -> void:
	Engine.time_scale = 1.0
	SFX.voice_muted = false
	SFX.stop_all_sfx()
	get_tree().paused = false
	get_tree().reload_current_scene()


func _bind_joypad_ui_actions() -> void:
	var accept_ev := InputEventJoypadButton.new()
	accept_ev.button_index = JOY_BUTTON_A
	if not InputMap.action_has_event("ui_accept", accept_ev):
		InputMap.action_add_event("ui_accept", accept_ev)

	var up_ev := InputEventJoypadButton.new()
	up_ev.button_index = JOY_BUTTON_DPAD_UP
	if not InputMap.action_has_event("ui_up", up_ev):
		InputMap.action_add_event("ui_up", up_ev)

	var down_ev := InputEventJoypadButton.new()
	down_ev.button_index = JOY_BUTTON_DPAD_DOWN
	if not InputMap.action_has_event("ui_down", down_ev):
		InputMap.action_add_event("ui_down", down_ev)


func _ensure_built() -> void:
	if _lives_label != null:
		return
	_build_hud()

func _build_hud() -> void:
	_radar = TacticalRadar.new()
	_radar.visible = not GameData.show_splash
	add_child(_radar)

	var lock_hud := preload("res://scripts/lock_on_hud.gd").new()
	lock_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	lock_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(lock_hud)


	# Damage / Death screen flash overlay
	_flash_rect = ColorRect.new()
	_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash_rect.color = Color(1.0, 0.15, 0.25, 0.0)
	_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_flash_rect)

	# TOP-LEFT: Score, Lives & Hull
	var top_left := VBoxContainer.new()
	top_left.position = Vector2(24, 20)
	top_left.add_theme_constant_override("separation", 6)
	add_child(top_left)

	_score_label = Label.new()
	_score_label.text = "SCORE: 000000"
	_score_label.add_theme_font_override("font", font_big)
	_score_label.add_theme_color_override("font_color", Color(1.0, 0.3, 0.7))
	top_left.add_child(_score_label)

	_lives_label = Label.new()
	_lives_label.text = "LIVES: ▲ ▲ ▲"
	_lives_label.add_theme_font_override("font", font_big)
	_lives_label.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
	top_left.add_child(_lives_label)

	_hull_label = Label.new()
	_hull_label.text = "HULL: ■ ■ ■ ■ ■ ■ ■ ■"
	_hull_label.add_theme_font_override("font", font_big)
	_hull_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	top_left.add_child(_hull_label)

	# BOTTOM-LEFT: Laser Heat / Cooldown Gauge + Aligned Missile Magazines
	var bot_left := VBoxContainer.new()
	bot_left.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	bot_left.position = Vector2(24, -124)
	bot_left.add_theme_constant_override("separation", 6)
	add_child(bot_left)

	_overheat_label = Label.new()
	_overheat_label.text = "LASER HEAT: 0%"
	_overheat_label.add_theme_font_override("font", font_small)
	_overheat_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	bot_left.add_child(_overheat_label)

	_heat_bg = ColorRect.new()
	_heat_bg.custom_minimum_size = Vector2(280, 14)
	_heat_bg.color = Color(0.05, 0.12, 0.18, 0.85)
	bot_left.add_child(_heat_bg)

	_heat_bar = ColorRect.new()
	_heat_bar.size = Vector2(0, 14)
	_heat_bar.color = Color(0.2, 0.95, 1.0)
	_heat_bg.add_child(_heat_bar)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 4)
	bot_left.add_child(spacer)

	# Regular Missile Row (aligned label + 6 ColorRect pips)
	_reg_mag_holder = Control.new()
	_reg_mag_holder.custom_minimum_size = Vector2(280, 18)
	_reg_mag_holder.visible = false
	bot_left.add_child(_reg_mag_holder)

	_reg_mag_row = _build_aligned_mag_row("MISSILES", COLOR_REG_MISSILE, font_small, _reg_mag_pips)
	_reg_mag_holder.add_child(_reg_mag_row)

	# Homing Missile Row (aligned label + 6 ColorRect pips)
	_homing_mag_holder = Control.new()
	_homing_mag_holder.custom_minimum_size = Vector2(280, 18)
	_homing_mag_holder.visible = false
	bot_left.add_child(_homing_mag_holder)

	_homing_mag_row = _build_aligned_mag_row("HOMING", COLOR_HOMING_MISSILE, font_small, _homing_mag_pips)
	_homing_mag_holder.add_child(_homing_mag_row)

	# TOP-RIGHT: Pitch Mode Indicator
	_pitch_label = Label.new()
	_pitch_label.anchor_left = 1.0
	_pitch_label.anchor_right = 1.0
	_pitch_label.offset_left = -280
	_pitch_label.offset_right = -24
	_pitch_label.offset_top = 20
	_pitch_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pitch_label.text = "PITCH [I]: INVERTED"
	_pitch_label.add_theme_font_override("font", font_small)

	_pitch_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	add_child(_pitch_label)

	# TOP-CENTER: Lattice Density Counter + Danger Warning
	var top_center := VBoxContainer.new()
	top_center.anchor_left = 0.5
	top_center.anchor_right = 0.5
	top_center.offset_left = -220
	top_center.offset_right = 220
	top_center.offset_top = 20
	top_center.add_theme_constant_override("separation", 4)
	add_child(top_center)

	_lattice_label = Label.new()
	_lattice_label.text = "LATTICE: 0 / 18 (0%)"
	_lattice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lattice_label.add_theme_font_override("font", font_big)
	_lattice_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	top_center.add_child(_lattice_label)

	_danger_label = Label.new()
	_danger_label.text = "WARNING: LATTICE AT 80% CAPACITY"
	_danger_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_danger_label.add_theme_font_override("font", font_big)
	_danger_label.add_theme_color_override("font_color", Color(1.0, 0.16, 0.16))
	_danger_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	_danger_label.add_theme_constant_override("outline_size", 4)
	_danger_label.visible = false
	top_center.add_child(_danger_label)

	# CENTER: Game Over Overlay (hidden until lives == 0)
	_game_over_panel = CenterContainer.new()
	_game_over_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_game_over_panel.visible = false

	var title := Label.new()
	title.name = "Title"
	title.add_theme_font_override("font", font_big)
	title.text = "SYSTEM FAILURE // SHIP DESTROYED"

	add_child(_game_over_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	_game_over_panel.add_child(box)

	var sys_fail_title := Label.new()
	sys_fail_title.name = "Sys_Fail_Title"
	sys_fail_title.text = "SYSTEM FAILURE // SHIP DESTROYED"
	sys_fail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sys_fail_title.add_theme_font_override("font", font_big)
	sys_fail_title.add_theme_color_override("font_color", Color(1.0, 0.2, 0.35))
	box.add_child(sys_fail_title)

	_final_score_label = Label.new()
	_final_score_label.text = "FINAL SCORE: 000000"
	_final_score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_final_score_label.add_theme_font_override("font", font_big)

	_final_score_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	box.add_child(_final_score_label)

	var restart_hint := Label.new()
	restart_hint.text = "PRESS [R] TO RELAUNCH   |   [ESC / START / B / CIRCLE] MAIN MENU"
	restart_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	restart_hint.add_theme_font_override("font", font_small)
	restart_hint.add_theme_color_override("font_color", Color(1.0, 0.85, 0.2))
	box.add_child(restart_hint)

	# CENTER: Pause Menu Overlay
	_pause_panel = CenterContainer.new()
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.visible = false
	add_child(_pause_panel)

	var p_bg := ColorRect.new()
	p_bg.custom_minimum_size = Vector2(420, 260)
	p_bg.color = Color(0.03, 0.08, 0.14, 0.92)
	_pause_panel.add_child(p_bg)

	var p_box := VBoxContainer.new()
	p_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	p_box.alignment = BoxContainer.ALIGNMENT_CENTER
	p_box.add_theme_constant_override("separation", 16)
	p_bg.add_child(p_box)

	var p_title := Label.new()
	p_title.text = "SYSTEM PAUSED"
	p_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_title.add_theme_font_override("font", font_big)
	p_title.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	p_box.add_child(p_title)

	var resume_btn := Button.new()
	resume_btn.name = "ResumeBtn"
	resume_btn.text = "RESUME"
	resume_btn.add_theme_font_override("font", font_big)
	resume_btn.pressed.connect(_toggle_pause)
	p_box.add_child(resume_btn)

	var invert_btn := Button.new()
	invert_btn.text = "TOGGLE INVERT Y-AXIS [I]"
	invert_btn.add_theme_font_override("font", font_big)
	invert_btn.pressed.connect(func() -> void:
		var ship := get_tree().current_scene.get_node_or_null("PlayerShip")
		if is_instance_valid(ship):
			ship.invert_y = not ship.invert_y
			if has_method("update_invert_y"):
				update_invert_y(ship.invert_y)
	)
	p_box.add_child(invert_btn)

	var restart_btn := Button.new()
	restart_btn.text = "RESTART LEVEL [R]"
	restart_btn.add_theme_font_override("font", font_big)
	restart_btn.pressed.connect(_restart_level)
	p_box.add_child(restart_btn)


	var menu_btn := Button.new()
	menu_btn.text = "MAIN MENU"
	menu_btn.add_theme_font_override("font", font_big)
	menu_btn.pressed.connect(_return_to_main_menu)
	p_box.add_child(menu_btn)

	if OS.get_name() != "Web":
		var quit_btn := Button.new()
		quit_btn.text = "QUIT GAME"
		quit_btn.add_theme_font_override("font", font_big)
		quit_btn.pressed.connect(func() -> void:
			get_tree().quit()
		)
		p_box.add_child(quit_btn)


	# SPLASH SCREEN OVERLAY (Electric Vector Wireframe Title & Credits)
	_splash_panel = TitleScreenOverlay.new()
	_splash_panel.visible = GameData.show_splash
	add_child(_splash_panel)

	# SECTOR BRIEFING OVERLAY (Harmonized Electric Cyan / Ice-Mint Vector Style)
	_briefing_panel = CenterContainer.new()
	_briefing_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_briefing_panel.visible = false
	add_child(_briefing_panel)

	var b_bg := PanelContainer.new()
	b_bg.custom_minimum_size = Vector2(660, 290)
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = Color(0.02, 0.06, 0.11, 0.92)
	b_style.border_color = Color(0.2, 0.95, 1.0, 0.65)
	b_style.set_border_width_all(2)
	b_bg.add_theme_stylebox_override("panel", b_style)
	_briefing_panel.add_child(b_bg)

	var b_box := VBoxContainer.new()
	b_box.alignment = BoxContainer.ALIGNMENT_CENTER
	b_box.add_theme_constant_override("separation", 16)
	b_bg.add_child(b_box)

	var lvl_data: Dictionary = GameData.get_level_data()
	_briefing_title_lbl = Label.new()
	_briefing_title_lbl.text = str(lvl_data.get("name", "SECTOR 01 // EMERALD GRID"))
	_briefing_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_briefing_title_lbl.add_theme_font_override("font", font_big)
	_briefing_title_lbl.add_theme_font_size_override("font_size", 32)
	_briefing_title_lbl.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	b_box.add_child(_briefing_title_lbl)

	var b_hints := Label.new()
	b_hints.text = "SHATTER %d PILLARS BEFORE CRITICAL OVERLOAD\n\n[R2 / R1 / SPACE] THRUST   |   [L2 / L1] BRAKE\n[X / CTRL] LASERS   |   [SQUARE / B] MISSILES   |   [TRIANGLE] LOCK" % int(lvl_data.get("goal", 6))
	b_hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b_hints.add_theme_font_override("font", font_small)
	b_hints.add_theme_font_size_override("font_size", 17)
	b_hints.add_theme_color_override("font_color", Color(0.75, 0.91, 0.98))
	b_box.add_child(b_hints)

	var b_prompt := Label.new()
	b_prompt.text = "PRESS [X / RETURN] TO ENTER LEVEL %d" % GameData.current_level
	b_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b_prompt.add_theme_font_override("font", font_big)
	b_prompt.add_theme_font_size_override("font_size", 22)
	b_prompt.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
	b_box.add_child(b_prompt)

	if GameData.show_splash:
		get_tree().paused = true
		SFX.play("encore", 2.0, 0.0)


	# LEVEL CLEAR OVERLAY
	_level_clear_panel = CenterContainer.new()
	_level_clear_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_level_clear_panel.visible = false
	add_child(_level_clear_panel)

	var lc_bg := ColorRect.new()
	lc_bg.custom_minimum_size = Vector2(480, 220)
	lc_bg.color = Color(0.02, 0.08, 0.14, 0.92)
	_level_clear_panel.add_child(lc_bg)

	var lc_box := VBoxContainer.new()
	lc_box.name = "Box"
	lc_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	lc_box.alignment = BoxContainer.ALIGNMENT_CENTER
	lc_box.add_theme_constant_override("separation", 16)
	lc_bg.add_child(lc_box)

	var lc_title := Label.new()
	lc_title.name = "Title"
	lc_title.text = "SECTOR CLEARED!"
	lc_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lc_title.add_theme_font_override("font", font_big)
	lc_title.add_theme_color_override("font_color", Color(0.2, 1.0, 0.55))
	lc_box.add_child(lc_title)

	var lc_next := Label.new()
	lc_next.name = "NextHint"
	lc_next.text = "PRESS [X / ENTER] FOR NEXT SECTOR"
	lc_next.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lc_next.add_theme_font_override("font", font_small)
	lc_next.add_theme_color_override("font_color", Color(0.8, 0.95, 1.0))
	lc_box.add_child(lc_next)


func _unhandled_input(event: InputEvent) -> void:
	# ESC Behavior:
	# - Already on Title Screen -> ignore
	# - On Pause Menu, Briefing, Level Clear, or Game Over -> return to Main Menu
	# - During active gameplay -> open Pause Menu
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if is_instance_valid(_splash_panel) and _splash_panel.visible:
			return
		var in_overlay: bool = (
			(is_instance_valid(_pause_panel) and _pause_panel.visible)
			or (is_instance_valid(_briefing_panel) and _briefing_panel.visible)
			or (is_instance_valid(_level_clear_panel) and _level_clear_panel.visible)
			or (is_instance_valid(_game_over_panel) and _game_over_panel.visible)
		)
		if in_overlay:
			_return_to_main_menu()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
		return

	# Step 1: Dismiss Electric Title Screen -> Open Level Presentation / Briefing Screen
	if is_instance_valid(_splash_panel) and _splash_panel.visible:
		if event.is_action_pressed("ui_accept"):
			GameData.show_splash = false
			_splash_panel.visible = false
			if is_instance_valid(_briefing_panel):
				_briefing_panel.visible = true
			SFX.stop_all_sfx()
			SFX.play("lock_on", 0.0, 0.0)
			get_viewport().set_input_as_handled()
		return

	# Step 2: Dismiss Level Presentation / Briefing Screen -> Unpause & Fly Ship In!
	if is_instance_valid(_briefing_panel) and _briefing_panel.visible:
		if event.is_action_pressed("ui_accept"):
			_briefing_panel.visible = false
			if is_instance_valid(_radar):
				_radar.visible = true
			get_tree().paused = false
			SFX.play("lock_on", 2.0, 0.0)
			var ship := get_tree().current_scene.get_node_or_null("PlayerShip")
			if is_instance_valid(ship) and ship.has_method("play_level_intro"):
				ship.play_level_intro()
			get_viewport().set_input_as_handled()
		return

	# Step 3: Advance to Next Sector when Level Clear screen is showing
	if is_instance_valid(_level_clear_panel) and _level_clear_panel.visible:
		if event.is_action_pressed("ui_accept"):
			get_viewport().set_input_as_handled()
			GameData.current_level = (GameData.current_level % GameData.LEVELS.size()) + 1
			SFX.stop_all_sfx()
			get_tree().paused = false
			get_tree().reload_current_scene()
		return

	# Step 4: Restart on [R] (available anytime during gameplay or Game Over)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			get_viewport().set_input_as_handled()
			SFX.stop_all_sfx()
			get_tree().paused = false
			get_tree().reload_current_scene()
			return
		elif event.keycode == KEY_L:
			get_viewport().set_input_as_handled()
			GameData.current_level = (GameData.current_level % GameData.LEVELS.size()) + 1
			SFX.stop_all_sfx()
			get_tree().paused = false
			get_tree().reload_current_scene()
			return

	# Step 5: Game Over active — ESC / Start / B / Circle returns to Main Menu (and blocks Pause Menu)
	if is_instance_valid(_game_over_panel) and _game_over_panel.visible:
		var back_key: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
		var back_joy: bool = event is InputEventJoypadButton and event.pressed and (event.button_index == JOY_BUTTON_START or event.button_index == JOY_BUTTON_B)
		if back_key or back_joy or event.is_action_pressed("ui_cancel"):
			_return_to_main_menu()
			get_viewport().set_input_as_handled()
		return

	# Step 6: Toggle Pause Menu on ESC or Gamepad START
	var is_esc: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE
	var is_start: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START
	if is_esc or is_start:
		_toggle_pause()
		get_viewport().set_input_as_handled()
		return


func _toggle_pause() -> void:
	if not is_instance_valid(_pause_panel):
		return
	var will_pause := not _pause_panel.visible
	_pause_panel.visible = will_pause
	get_tree().paused = will_pause
	SFX.play("lock_on", -2.0 if will_pause else 0.0, 0.0)
	if will_pause:
		var first_btn := _pause_panel.find_child("ResumeBtn", true, false) as Button
		if is_instance_valid(first_btn):
			first_btn.grab_focus()


func update_lives(lives: int) -> void:
	_ensure_built()
	var icons := ""
	for i in range(maxi(lives, 0)):
		icons += "▲ "
	_lives_label.text = "LIVES: " + (icons if lives > 0 else "0")
	_lives_label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.3) if lives <= 1 else Color(0.25, 1.0, 0.78))


func update_hull(current_hull: int, max_hull_val: int) -> void:
	_ensure_built()
	if not is_instance_valid(_hull_label):
		return
	var bars := ""
	for i in range(maxi(max_hull_val, 0)):
		bars += "■ " if i < current_hull else "□ "
	_hull_label.text = "HULL: " + bars
	var ratio := float(current_hull) / float(maxi(max_hull_val, 1))
	if ratio <= 0.25:
		_hull_label.add_theme_color_override("font_color", Color(1.0, 0.2, 0.3))
	elif ratio <= 0.5:
		_hull_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.12))
	else:
		_hull_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))


func update_lattice_density(active_count: int, max_count: int, destroyed_count: int, goal_count: int) -> void:
	_ensure_built()
	var pct := int(roundf((float(active_count) / float(maxi(max_count, 1))) * 100.0))
	if is_instance_valid(_lattice_label):
		_lattice_label.text = "SECTOR 0%d  |  PILLARS: %d / %d  |  ARENA: %d / %d (%d%%)" % [
			GameData.current_level, destroyed_count, goal_count, active_count, max_count, pct
		]
		_lattice_label.add_theme_color_override("font_color", Color(1.0, 0.22, 0.22) if pct >= 80 else Color(0.2, 0.95, 1.0))

	if is_instance_valid(_danger_label):
		if pct >= 80 and not get_tree().paused:
			var prev_sin := sin(_warn_pulse)
			_warn_pulse += get_process_delta_time() * 9.0
			var cur_sin := sin(_warn_pulse)
			_danger_label.visible = true
			_danger_label.text = "WARNING: LATTICE AT %d%% CAPACITY (%d / %d)" % [pct, active_count, max_count]
			_danger_label.modulate.a = 0.45 + 0.55 * (0.5 + 0.5 * cur_sin)
			if prev_sin < 0.0 and cur_sin >= 0.0:
				SFX.play("pillar_warn", -6.0, 0.0)
		else:
			_danger_label.visible = false
			_warn_pulse = 0.0



func show_level_clear(completed_level: int, next_level_name: String) -> void:
	_ensure_built()
	if not is_instance_valid(_level_clear_panel):
		return
	var title := _level_clear_panel.find_child("Title", true, false) as Label
	var hint := _level_clear_panel.find_child("NextHint", true, false) as Label
	if is_instance_valid(title):
		title.text = "SECTOR 0%d CLEARED!" % completed_level
	if is_instance_valid(hint):
		hint.text = "NEXT: %s\n\nPRESS ENTER / SPACE OR CROSS TO LAUNCH" % next_level_name
	_level_clear_panel.modulate.a = 0.0
	_level_clear_panel.visible = true
	SFX.stop_all_sfx()
	get_tree().paused = true

	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_level_clear_panel, "modulate:a", 1.0, 0.35)


func _build_aligned_mag_row(title: String, col: Color, font_res: Font, out_pips: Array[ColorRect]) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lbl := Label.new()
	lbl.text = title
	lbl.custom_minimum_size = Vector2(88, 16) # Fixed width aligns both pip columns
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", font_res)
	lbl.add_theme_color_override("font_color", col)
	row.add_child(lbl)

	var pips_box := HBoxContainer.new()
	pips_box.add_theme_constant_override("separation", 4)
	row.add_child(pips_box)

	out_pips.clear()
	for i in range(6):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(27, 12)
		pip.color = col
		pips_box.add_child(pip)
		out_pips.append(pip)

	return row


func update_missile_magazines(
	reg_count: int, reg_max: int, reg_unlocked: bool,
	homing_count: int, homing_max: int, homing_unlocked: bool,
	just_collected: bool = false
) -> void:
	_ensure_built()

	if reg_unlocked and is_instance_valid(_reg_mag_holder):
		_refresh_mag_pips(_reg_mag_pips, reg_count, COLOR_REG_MISSILE)
		if not _reg_mag_revealed:
			_reg_mag_revealed = true
			_animate_mag_slide_in(_reg_mag_holder, _reg_mag_row)
		elif just_collected and reg_count == reg_max:
			_animate_mag_reload(_reg_mag_row)

	if homing_unlocked and is_instance_valid(_homing_mag_holder):
		_refresh_mag_pips(_homing_mag_pips, homing_count, COLOR_HOMING_MISSILE)
		if not _homing_mag_revealed:
			_homing_mag_revealed = true
			_animate_mag_slide_in(_homing_mag_holder, _homing_mag_row)
		elif just_collected and homing_count == homing_max:
			_animate_mag_reload(_homing_mag_row)


func _refresh_mag_pips(pips: Array[ColorRect], current: int, active_col: Color) -> void:
	var empty_col := Color(active_col.r * 0.22, active_col.g * 0.22, active_col.b * 0.22, 0.45)
	for i in range(pips.size()):
		pips[i].color = active_col if i < current else empty_col


func _animate_mag_slide_in(holder: Control, row: Control) -> void:
	holder.visible = true
	row.position = Vector2(-180.0, 0.0)
	row.modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(row, "position:x", 0.0, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(row, "modulate:a", 1.0, 0.25)


func _animate_mag_reload(row: Control) -> void:
	row.pivot_offset = row.size * 0.5
	var tw := create_tween()
	tw.tween_property(row, "scale", Vector2(1.08, 1.15), 0.1)
	tw.tween_property(row, "scale", Vector2.ONE, 0.16)


func _format_mag_pips(title: String, current: int, capacity: int) -> String:
	var pips := ""
	for i in range(capacity):
		pips += "▮ " if i < current else "▯ "
	return "%s: %s" % [title, pips.strip_edges()]


func update_laser_heat(heat_ratio: float, overheated: bool) -> void:
	_ensure_built()
	var pct := clampf(heat_ratio, 0.0, 1.0)
	_heat_bar.size.x = 280.0 * pct


func add_score(points: int) -> void:
	score += points
	_score_label.text = "SCORE: %06d" % score


func trigger_flash(col: Color = Color(1.0, 0.15, 0.25, 0.55)) -> void:
	_flash_rect.color = col
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 0.0, 0.35)


func show_game_over() -> void:
	var is_new_record: bool = GameData.try_update_high_score(score)
	if is_instance_valid(_final_score_label):
		if is_new_record and score > 0:
			_final_score_label.text = "NEW HIGH SCORE!   %06d" % score
			_final_score_label.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
		else:
			_final_score_label.text = "FINAL SCORE: %06d   |   BEST: %06d" % [score, GameData.high_score]
			_final_score_label.add_theme_color_override("font_color", Color(0.75, 0.91, 0.98))
	_game_over_panel.visible = true


func update_invert_y(inverted: bool) -> void:
	_ensure_built()
	if is_instance_valid(_pitch_label):
		_pitch_label.text = "PITCH [I]: " + ("INVERTED" if inverted else "NORMAL")
		_pitch_label.add_theme_color_override(
			"font_color",
			Color(0.2, 0.95, 1.0) if inverted else Color(1.0, 0.85, 0.2)
		)

func show_structural_collapse() -> void:
	_ensure_built()
	show_game_over()
	if is_instance_valid(_game_over_panel):
		var title := _game_over_panel.find_child("Title", true, false) as Label
		if is_instance_valid(title):
			title.text = "STRUCTURAL COLLAPSE\nLATTICE OVERLOAD"

func flash_whiteout(duration: float = 1.3) -> void:
	_ensure_built()
	if not is_instance_valid(_flash_rect):
		return
	_flash_rect.color = Color(1.0, 0.98, 0.95, 0.0)
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 1.0, duration * 0.75).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(_flash_rect, "color:a", 0.25, duration * 0.25)


class TitleScreenOverlay extends Control:
	var font_big: Font = preload("res://fonts/MeromSans-Medium.ttf")
	var font_small: Font = preload("res://fonts/MeromSans-Italic.ttf")
	var font_studio: Font = preload("res://fonts/Analecta.ttf")

	var _t: float = 0.0
	var _link_btn: Button

	func _init() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		process_mode = Node.PROCESS_MODE_ALWAYS

		var link_center := CenterContainer.new()
		link_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		link_center.offset_top = -134.0
		link_center.offset_bottom = -98.0
		add_child(link_center)

		_link_btn = Button.new()
		_link_btn.text = "https://itch.io"
		_link_btn.flat = true
		_link_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_link_btn.add_theme_font_override("font", font_small)
		_link_btn.add_theme_font_size_override("font_size", 18)
		_link_btn.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
		_link_btn.add_theme_color_override("font_hover_color", Color(0.25, 1.0, 0.78))
		_link_btn.pressed.connect(func() -> void:
			OS.shell_open("https://itch.io")
		)
		link_center.add_child(_link_btn)

	func _process(delta: float) -> void:
		if not visible:
			return
		_t += delta
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		var cx := w * 0.5

		# High Score readout below Launch Prompt
		if GameData.high_score > 0:
			var hs_text := "HIGH SCORE  %07d" % GameData.high_score
			var hsw := font_big.get_string_size(hs_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			draw_string(font_big, Vector2(cx - hsw * 0.5, h * 0.68 + 38.0), hs_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.68, 0.88, 0.96, 0.95))

		# 1. Dark translucent vector CRT vignette over the live 3D arena
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.03, 0.06, 0.76), true)

		# Subtle horizontal scanlines + outer wireframe frame
		var frame_col := Color(0.15, 0.95, 0.55, 0.45)
		var margin := 28.0
		draw_rect(Rect2(margin, margin, w - margin * 2.0, h - margin * 2.0), frame_col, false, 2.0)
		draw_rect(Rect2(margin + 8.0, margin + 8.0, w - (margin + 8.0) * 2.0, h - (margin + 8.0) * 2.0), Color(0.2, 0.9, 1.0, 0.22), false, 1.0)

		for y in range(int(margin), int(h - margin), 6):
			draw_line(Vector2(margin, float(y)), Vector2(w - margin, float(y)), Color(0.0, 0.0, 0.0, 0.22), 1.0)

		# 2. Electric & Fizzy Wireframe "ENCORE AGAIN" Title
		var font := ThemeDB.fallback_font
		var title_text := "ENCORE AGAIN"
		var title_size := 72
		var text_sz := font.get_string_size(title_text, HORIZONTAL_ALIGNMENT_CENTER, -1, title_size)
		var base_pos := Vector2(cx - text_sz.x * 0.5, h * 0.27)

		# Draw 3 fizzy jittering wireframe passes (Magenta, Cyan, Hot White-Green)
		var pass_colors := [
			Color(0.05, 0.65, 0.95, 0.65),
			Color(0.1, 0.95, 1.0, 0.75),
			Color(0.85, 1.0, 0.92, 0.95),
		]

		for p in range(3):
			var fizz_amp := 3.8 if p < 2 else 1.3
			var jitter := Vector2(randf_range(-fizz_amp, fizz_amp), randf_range(-fizz_amp, fizz_amp))
			draw_string_outline(font, base_pos + jitter, title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, 4 if p < 2 else 2, pass_colors[p])

		# Crisp inner dark cut-out so letters read as hollow neon vector wireframes
		draw_string(font, base_pos, title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Color(0.02, 0.05, 0.09, 0.92))

		# Electric spark arcs crackling across the title bounding box
		for s in range(5):
			if randf() < 0.65:
				var sx := base_pos.x + randf_range(-16.0, text_sz.x + 16.0)
				var sy := base_pos.y - text_sz.y * 0.35 + randf_range(-26.0, 22.0)
				var p0 := Vector2(sx, sy)
				var p1 := p0 + Vector2(randf_range(-28.0, 28.0), randf_range(-14.0, 14.0))
				var p2 := p1 + Vector2(randf_range(-28.0, 28.0), randf_range(-14.0, 14.0))
				var arc_col := Color(0.4, 1.0, 0.85, 0.85) if s % 2 == 0 else Color(0.2, 0.95, 1.0, 0.85)
				draw_line(p0, p1, arc_col, 1.8)
				draw_line(p1, p2, arc_col, 1.4)

		var box_w := 680.0
		var box_h := 130.0
		var box_rect := Rect2(cx - box_w * 0.5, h * 0.42, box_w, box_h)
		draw_rect(box_rect, Color(0.02, 0.07, 0.12, 0.72), true)
		draw_rect(box_rect, Color(0.2, 0.95, 1.0, 0.55), false, 1.5)

		var lines := [
			"[R2 / R1 / SPACE] THRUST     |     [L2 / L1] AIRBRAKE",
			"[X / CTRL] TWIN LASERS      |     [SQUARE / B] HOMING MISSILES",
			"[TRIANGLE / SHIFT] TARGET LOCK   |   [LEFT STICK / ARROWS] FLIGHT"
		]
		for i in range(lines.size()):
			var lw := font_small.get_string_size(lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			draw_string(font_small, Vector2(cx - lw * 0.5, box_rect.position.y + 38.0 + float(i) * 32.0), lines[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.82, 0.95, 1.0, 0.95))

		# 4. Blinking Launch Prompt (Sleek Electric Mint-Cyan instead of yellow)
		var blink := 0.45 + 0.55 * (0.5 + 0.5 * sin(_t * 6.5))
		var prompt := "PRESS ENTER / SPACE OR CROSS TO LAUNCH"
		var pw := font_big.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		draw_string(font_big, Vector2(cx - pw * 0.5, h * 0.68), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.25, 1.0, 0.78, blink))

		# 5. Author & Studio Credits
		var part_a := "A Game by yPhil / "
		var part_b := "Potato ROCK"
		var part_c := " Studio"

		var sz_main := 17
		var sz_studio := 21

		var wa := font_big.get_string_size(part_a, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main).x
		var wb := font_studio.get_string_size(part_b, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio).x
		var wc := font_big.get_string_size(part_c, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main).x

		var start_x := cx - (wa + wb + wc) * 0.5
		var cred_y := h - 148.0
		var cred_col := Color(0.68, 0.88, 0.96, 0.92)
		var studio_pos := Vector2(start_x + wa, cred_y)

		draw_string(font_big, Vector2(start_x, cred_y), part_a, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main, cred_col)

		# Deep drop shadow + crisp dark outline + bright ice-white fill for "Potato ROCK"
		draw_string(font_studio, studio_pos + Vector2(3.0, 3.0), part_b, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio, Color(0.0, 0.02, 0.05, 0.95))
		draw_string_outline(font_studio, studio_pos, part_b, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio, 3, Color(0.05, 0.25, 0.35, 0.9))
		draw_string(font_studio, studio_pos, part_b, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio, Color(0.95, 0.99, 1.0, 1.0))

		draw_string(font_big, Vector2(start_x + wa + wb, cred_y), part_c, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main, cred_col)


func _return_to_main_menu() -> void:
	GameData.current_level = 1
	GameData.show_splash = true
	Engine.time_scale = 1.0
	SFX.voice_muted = false
	SFX.stop_all_sfx()
	get_tree().paused = false
	get_tree().reload_current_scene()
