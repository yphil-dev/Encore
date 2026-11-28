extends CanvasLayer

var _lives_label: Label
var _hull_label: Label
var _score_label: Label

var _heat_bar: ColorRect
var _heat_bg: ColorRect
var _overheat_label: Label

var _bot_left: VBoxContainer
const BOT_LEFT_BASE_Y := -62.0 # Flush at the real bottom-left when only Laser Heat is shown

var _laser_card: PanelContainer

var _game_over_panel: CenterContainer
var _game_over_restart_btn: Button
var _game_over_menu_btn: Button

var _victory_panel: CenterContainer
var _victory_score_lbl: Label
var _victory_best_lbl: Label
var _victory_replay_btn: Button
var _victory_menu_btn: Button

var _pause_invert_btn: Button
var _pause_voice_btn: Button

var _pause_music_slider: HSlider
var _pause_music_val_lbl: Label
var _pause_sfx_slider: HSlider
var _pause_sfx_val_lbl: Label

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

const COLOR_BLAST := Color(1.0, 0.14, 0.36, 1.0)

var _blast_mag_holder: Control
var _blast_mag_row: HBoxContainer
var _blast_mag_pips: Array[ColorRect] = []
var _blast_mag_revealed: bool = false

var _radar: TacticalRadar

var _pause_panel: CenterContainer

var _top_left_bar: VBoxContainer
var _top_center_bar: VBoxContainer
var _lattice_label: Label
var _danger_label: Label

var _splash_panel: Control
var _level_clear_panel: CenterContainer

var _warn_pulse: float = 0.0
var _room_warned: bool = false

var _active_banner: Label
var _active_banner_tween: Tween
var _active_banner_is_priority: bool = false
var _room_transitioning: bool = false

const ROOM_FADE_IN_TIME: float = 1.35
var _room_fade_roots: Array[Node] = []
var _room_fade_nodes: Dictionary = {}
var _room_fade_base_transparency: Dictionary = {}

var _briefing_panel: CenterContainer
var _briefing_title_lbl: Label
var _briefing_hints_lbl: Label

var _shared_logo_holder: CenterContainer
var _shared_logo: Node3D

const LOGO_3D_SCENE := preload("res://scenes/logo.tscn")

var font_big: Font = preload("res://fonts/MeromSans-Medium.ttf")
var font_reg: Font = preload("res://fonts/MeromSans-Regular.ttf")
var font_small: Font = preload("res://fonts/MeromSans-Italic.ttf")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_bind_joypad_ui_actions()
	_ensure_built()


func _process(_delta: float) -> void:
	if GameData.show_splash and is_instance_valid(_splash_panel) and _splash_panel.visible:
		_set_exos_visible(false)


func _restart_level() -> void:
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

	var left_ev := InputEventJoypadButton.new()
	left_ev.button_index = JOY_BUTTON_DPAD_LEFT
	if not InputMap.action_has_event("ui_left", left_ev):
		InputMap.action_add_event("ui_left", left_ev)

	var right_ev := InputEventJoypadButton.new()
	right_ev.button_index = JOY_BUTTON_DPAD_RIGHT
	if not InputMap.action_has_event("ui_right", right_ev):
		InputMap.action_add_event("ui_right", right_ev)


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
	top_left.visible = not GameData.show_splash
	_top_left_bar = top_left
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

	# BOTTOM-LEFT: Sleek Framed Weapons Rack (Laser + Regular Missiles + Homing + Nova Blast)
	_bot_left = VBoxContainer.new()
	_bot_left.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_bot_left.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_bot_left.offset_left = 24.0
	_bot_left.offset_right = 324.0
	_bot_left.offset_bottom = -24.0
	_bot_left.offset_top = -24.0
	_bot_left.add_theme_constant_override("separation", 6)
	add_child(_bot_left)

	# 1. Pulse Laser Card
	var laser_vbox := VBoxContainer.new()
	laser_vbox.add_theme_constant_override("separation", 4)

	_overheat_label = Label.new()
	_overheat_label.text = "PULSE LASER"
	_overheat_label.add_theme_font_override("font", font_small)
	_overheat_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	laser_vbox.add_child(_overheat_label)

	_heat_bg = ColorRect.new()
	_heat_bg.custom_minimum_size = Vector2(276, 10)
	_heat_bg.color = Color(0.05, 0.12, 0.18, 0.9)
	laser_vbox.add_child(_heat_bg)

	_heat_bar = ColorRect.new()
	_heat_bar.size = Vector2(0, 10)
	_heat_bar.color = Color(0.2, 0.95, 1.0)
	_heat_bg.add_child(_heat_bar)

	_laser_card = _wrap_weapon_card(laser_vbox, Color(0.2, 0.95, 1.0))
	_laser_card.visible = "laser" in GameData.unlocked_weapons
	_bot_left.add_child(_laser_card)

	# 2. Regular Missile Card
	_reg_mag_holder = Control.new()
	_reg_mag_holder.custom_minimum_size = Vector2(296, 28)
	_reg_mag_holder.visible = false
	_bot_left.add_child(_reg_mag_holder)

	_reg_mag_row = _build_aligned_mag_row("MISSILES", COLOR_REG_MISSILE, font_small, _reg_mag_pips, 6)
	_reg_mag_holder.add_child(_wrap_weapon_card(_reg_mag_row, COLOR_REG_MISSILE))

	# 3. Homing Missile Card
	_homing_mag_holder = Control.new()
	_homing_mag_holder.custom_minimum_size = Vector2(296, 28)
	_homing_mag_holder.visible = false
	_bot_left.add_child(_homing_mag_holder)

	_homing_mag_row = _build_aligned_mag_row("HOMING", COLOR_HOMING_MISSILE, font_small, _homing_mag_pips, 6)
	_homing_mag_holder.add_child(_wrap_weapon_card(_homing_mag_row, COLOR_HOMING_MISSILE))

	# 4. Nova Blast Card
	_blast_mag_holder = Control.new()
	_blast_mag_holder.custom_minimum_size = Vector2(296, 28)
	_blast_mag_holder.visible = false
	_bot_left.add_child(_blast_mag_holder)

	_blast_mag_row = _build_aligned_mag_row("BLAST", COLOR_BLAST, font_small, _blast_mag_pips, GameData.MAX_BLAST_CHARGES)
	_blast_mag_holder.add_child(_wrap_weapon_card(_blast_mag_row, COLOR_BLAST))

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
	_pitch_label.visible = not GameData.show_splash
	add_child(_pitch_label)

	# TOP-CENTER: Lattice Density Counter + Danger Warning
	var top_center := VBoxContainer.new()
	top_center.anchor_left = 0.5
	top_center.anchor_right = 0.5
	top_center.offset_left = -220
	top_center.offset_right = 220
	top_center.offset_top = 20
	top_center.add_theme_constant_override("separation", 4)
	top_center.visible = not GameData.show_splash
	_top_center_bar = top_center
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

	# CENTER: Pause Menu Overlay (hidden until ESC / START)
	_pause_panel = CenterContainer.new()
	_pause_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause_panel.visible = false
	_pause_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_panel)

	var p_bg := PanelContainer.new()
	p_bg.custom_minimum_size = Vector2(540, 0)

	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color(0.01, 0.02, 0.04, 0.56)
	p_style.border_color = Color(0.2, 0.95, 1.0, 0.65)
	p_style.set_border_width_all(2)
	p_style.content_margin_top = 12
	p_style.content_margin_bottom = 12
	p_style.content_margin_left = 0
	p_style.content_margin_right = 0
	p_bg.add_theme_stylebox_override("panel", p_style)
	_pause_panel.add_child(p_bg)

	var p_vbox := VBoxContainer.new()
	p_vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	p_vbox.add_theme_constant_override("separation", 12)
	p_bg.add_child(p_vbox)

	var pause_logo_spacer := Control.new()
	pause_logo_spacer.custom_minimum_size = Vector2(460, 240)
	pause_logo_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p_vbox.add_child(pause_logo_spacer)

	var p_title := Label.new()
	p_title.text = "SYSTEM PAUSED"
	p_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_title.add_theme_font_override("font", font_big)
	p_title.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	p_vbox.add_child(p_title)

	var resume_btn := _create_menu_button("RESUME", font_small)
	resume_btn.name = "ResumeBtn"
	resume_btn.pressed.connect(_toggle_pause)
	p_vbox.add_child(resume_btn)

	_pause_invert_btn = _create_menu_button(_get_pitch_invert_label(), font_small)
	_pause_invert_btn.pressed.connect(_on_toggle_pitch_invert)
	p_vbox.add_child(_pause_invert_btn)

	_pause_voice_btn = _create_menu_button(_get_voice_mute_label(), font_small)
	_pause_voice_btn.pressed.connect(_on_toggle_voice_mute)
	p_vbox.add_child(_pause_voice_btn)

	var music_row := _create_volume_slider_row("MUSIC", GameData.music_volume, font_small, true)
	p_vbox.add_child(music_row)

	var sfx_row := _create_volume_slider_row("SFX", GameData.sfx_volume, font_small, false)
	p_vbox.add_child(sfx_row)

	var p_restart_btn := _create_menu_button("RESTART LEVEL", font_small)
	p_restart_btn.pressed.connect(_on_game_over_restart_pressed)
	p_vbox.add_child(p_restart_btn)

	var p_menu_btn := _create_menu_button("BACK TO MENU", font_small)
	p_menu_btn.pressed.connect(_return_to_main_menu)
	p_vbox.add_child(p_menu_btn)

	for child in p_vbox.get_children():
		if child is Button:
			var btn := child as Button
			btn.mouse_entered.connect(func() -> void:
				if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
					_shared_logo.set_excited(true)
			)
			btn.focus_entered.connect(func() -> void:
				if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
					_shared_logo.set_excited(true)
			)
			btn.mouse_exited.connect(func() -> void:
				if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
					_shared_logo.set_excited(false)
			)
			btn.focus_exited.connect(func() -> void:
				if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
					_shared_logo.set_excited(false)
			)

	_bind_vertical_focus_loop([
		resume_btn,
		_pause_invert_btn,
		_pause_voice_btn,
		_pause_music_slider,
		_pause_sfx_slider,
		p_restart_btn,
		p_menu_btn,
	])

	# CENTER: Game Over Overlay (hidden until lives == 0)
	_game_over_panel = CenterContainer.new()
	_game_over_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_game_over_panel.visible = false
	_game_over_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_game_over_panel)

	var go_bg := PanelContainer.new()
	go_bg.custom_minimum_size = Vector2(440, 0)
	go_bg.add_theme_stylebox_override("panel", p_style)
	_game_over_panel.add_child(go_bg)

	var go_vbox := VBoxContainer.new()
	go_vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	go_vbox.add_theme_constant_override("separation", 16)
	go_bg.add_child(go_vbox)

	var go_title := Label.new()
	go_title.name = "Title"
	go_title.text = "SHIP DESTROYED — GAME OVER"
	go_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	go_title.add_theme_font_override("font", font_big)
	go_title.add_theme_color_override("font_color", Color(1.0, 0.2, 0.35))
	go_vbox.add_child(go_title)

	_game_over_restart_btn = _create_menu_button("RESTART LEVEL", font_small)
	_game_over_restart_btn.pressed.connect(_on_game_over_restart_pressed)
	go_vbox.add_child(_game_over_restart_btn)

	_game_over_menu_btn = _create_menu_button("BACK TO MENU", font_small)
	_game_over_menu_btn.pressed.connect(_on_game_over_main_menu_pressed)
	go_vbox.add_child(_game_over_menu_btn)

	_bind_vertical_focus_loop([_game_over_restart_btn, _game_over_menu_btn])

	# CENTER: Game Complete / Victory Overlay (shown after clearing final Sector 06)
	_victory_panel = CenterContainer.new()
	_victory_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_victory_panel.visible = false
	_victory_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_victory_panel)

	var v_bg := PanelContainer.new()
	v_bg.custom_minimum_size = Vector2(580, 0)

	var v_style := StyleBoxFlat.new()
	v_style.bg_color = Color(0.01, 0.02, 0.04, 0.96)
	v_style.border_color = Color(1.0, 0.82, 0.2, 0.85)
	v_style.set_border_width_all(2)
	v_style.content_margin_top = 14
	v_style.content_margin_bottom = 18
	v_style.content_margin_left = 24
	v_style.content_margin_right = 24
	v_bg.add_theme_stylebox_override("panel", v_style)
	_victory_panel.add_child(v_bg)

	var v_vbox := VBoxContainer.new()
	v_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	v_vbox.add_theme_constant_override("separation", 12)
	v_bg.add_child(v_vbox)

	var victory_logo_spacer := Control.new()
	victory_logo_spacer.custom_minimum_size = Vector2(460, 240)
	victory_logo_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v_vbox.add_child(victory_logo_spacer)

	var v_title := Label.new()
	v_title.text = "OMEGA SINGULARITY LIBERATED"
	v_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v_title.add_theme_font_override("font", font_big)
	v_title.add_theme_font_size_override("font_size", 24)
	v_title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.25))
	v_vbox.add_child(v_title)

	var v_sub := Label.new()
	v_sub.text = "ALL 6 SECTORS CLEARED — GRID RESTORED"
	v_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v_sub.add_theme_font_override("font", font_reg)
	v_sub.add_theme_font_size_override("font_size", 15)
	v_sub.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
	v_vbox.add_child(v_sub)

	_victory_score_lbl = Label.new()
	_victory_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_score_lbl.add_theme_font_override("font", font_big)
	_victory_score_lbl.add_theme_font_size_override("font_size", 20)
	_victory_score_lbl.add_theme_color_override("font_color", Color(0.85, 0.96, 1.0))
	v_vbox.add_child(_victory_score_lbl)

	_victory_best_lbl = Label.new()
	_victory_best_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_victory_best_lbl.add_theme_font_override("font", font_reg)
	_victory_best_lbl.add_theme_font_size_override("font_size", 15)
	_victory_best_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.2))
	v_vbox.add_child(_victory_best_lbl)

	_victory_replay_btn = _create_menu_button("NEW RUN (SECTOR 01)", font_small)
	_victory_replay_btn.pressed.connect(_on_victory_new_run_pressed)
	v_vbox.add_child(_victory_replay_btn)

	_victory_menu_btn = _create_menu_button("BACK TO MENU", font_small)
	_victory_menu_btn.pressed.connect(_return_to_main_menu)
	v_vbox.add_child(_victory_menu_btn)

	for btn in [_victory_replay_btn, _victory_menu_btn]:
		btn.mouse_entered.connect(func() -> void:
			if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
				_shared_logo.set_excited(true)
		)
		btn.focus_entered.connect(func() -> void:
			if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
				_shared_logo.set_excited(true)
		)
		btn.mouse_exited.connect(func() -> void:
			if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
				_shared_logo.set_excited(false)
		)
		btn.focus_exited.connect(func() -> void:
			if is_instance_valid(_shared_logo) and _shared_logo.has_method("set_excited"):
				_shared_logo.set_excited(false)
		)

	_bind_vertical_focus_loop([_victory_replay_btn, _victory_menu_btn])

	# SPLASH SCREEN OVERLAY (Electric Vector Wireframe Title & Credits)
	_splash_panel = preload("res://scenes/title_screen.tscn").instantiate()
	_splash_panel.visible = GameData.show_splash
	_splash_panel.play_pressed.connect(_on_splash_play_pressed)
	add_child(_splash_panel)

	# SECTOR BRIEFING OVERLAY (Harmonized Electric Cyan / Ice-Mint Vector Style)
	_briefing_panel = CenterContainer.new()
	_briefing_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_briefing_panel.visible = false
	add_child(_briefing_panel)

	var b_bg := PanelContainer.new()
	b_bg.custom_minimum_size = Vector2(660, 290)
	var b_style := StyleBoxFlat.new()
	b_style.bg_color = Color(0.02, 0.06, 0.11, 0.52)
	b_style.border_color = Color(0.2, 0.95, 1.0, 0.65)
	b_style.set_border_width_all(2)
	b_style.content_margin_top = 20
	b_style.content_margin_bottom = 24
	b_style.content_margin_left = 24
	b_style.content_margin_right = 24
	b_bg.add_theme_stylebox_override("panel", b_style)
	_briefing_panel.add_child(b_bg)

	var b_box := VBoxContainer.new()
	b_box.alignment = BoxContainer.ALIGNMENT_CENTER
	b_box.add_theme_constant_override("separation", 12)
	b_bg.add_child(b_box)

	var logo_vp_box := SubViewportContainer.new()
	logo_vp_box.custom_minimum_size = Vector2(620, 360)
	logo_vp_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	logo_vp_box.stretch = true
	logo_vp_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo_vp_box.process_mode = Node.PROCESS_MODE_ALWAYS
	b_box.add_child(logo_vp_box)

	var logo_vp := SubViewport.new()
	logo_vp.size = Vector2i(620, 360)
	logo_vp.transparent_bg = true
	logo_vp.own_world_3d = true
	logo_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	logo_vp.process_mode = Node.PROCESS_MODE_ALWAYS
	logo_vp_box.add_child(logo_vp)

	var logo_cam := Camera3D.new()
	logo_cam.position = Vector3(0.0, 0.55, 1.55)
	logo_cam.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	logo_cam.current = true
	logo_vp.add_child(logo_cam)

	_shared_logo = LOGO_3D_SCENE.instantiate()
	_shared_logo.rotation_degrees = Vector3(-15.3, -136.4, -7.6)
	_shared_logo.process_mode = Node.PROCESS_MODE_ALWAYS
	logo_vp.add_child(_shared_logo)

	var lvl_data: Dictionary = GameData.get_level_data()
	_briefing_title_lbl = Label.new()
	_briefing_title_lbl.text = str(lvl_data.get("name", "SECTOR 01 // EMERALD GRID"))
	_briefing_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_briefing_title_lbl.add_theme_font_override("font", font_big)
	_briefing_title_lbl.add_theme_font_size_override("font_size", 32)
	_briefing_title_lbl.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	b_box.add_child(_briefing_title_lbl)

	_briefing_hints_lbl = Label.new()
	_briefing_hints_lbl.text = _build_briefing_hints_text(int(lvl_data.get("exo_density", 20)))
	_briefing_hints_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_briefing_hints_lbl.add_theme_font_override("font", font_small)
	_briefing_hints_lbl.add_theme_font_size_override("font_size", 17)
	_briefing_hints_lbl.add_theme_color_override("font_color", Color(0.75, 0.91, 0.98))
	_briefing_hints_lbl.add_theme_color_override("font_outline_color", Color(0.01, 0.05, 0.08, 0.95))
	_briefing_hints_lbl.add_theme_constant_override("outline_size", 3)
	b_box.add_child(_briefing_hints_lbl)

	var b_prompt := Label.new()
	b_prompt.text = "ENTER %s" % str(lvl_data.get("name"))
	b_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b_prompt.add_theme_font_override("font", font_big)
	b_prompt.add_theme_font_size_override("font_size", 22)
	b_prompt.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
	b_box.add_child(b_prompt)

	_shared_logo_holder = CenterContainer.new()
	_shared_logo_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shared_logo_holder.visible = false
	add_child(_shared_logo_holder)

	if GameData.show_splash:
		get_tree().paused = true
		call_deferred("_set_exos_visible", false)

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


func _input(event: InputEvent) -> void:
	# Step 2: Dismiss the Pre-Mission Briefing Screen on any key confirm, joypad accept, or ANY mouse button
	if is_instance_valid(_briefing_panel) and _briefing_panel.visible:
		var key_enter: bool = event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER or event.keycode == KEY_SPACE)
		var joy_accept: bool = event is InputEventJoypadButton and event.pressed and (event.button_index == JOY_BUTTON_A or event.button_index == JOY_BUTTON_START)
		var any_mouse_btn: bool = event is InputEventMouseButton and event.pressed
		if key_enter or joy_accept or any_mouse_btn or event.is_action_pressed("ui_accept"):
			_briefing_panel.visible = false
			set_shared_logo_visible(false)
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			SFX.play("lock_on", 2.5, 0.0)
			if is_instance_valid(get_viewport()):
				get_viewport().set_input_as_handled()
		return

	# Step 3: Advance to Next Sector when Level Clear screen is showing
	if is_instance_valid(_level_clear_panel) and _level_clear_panel.visible:
		var any_mouse_btn: bool = event is InputEventMouseButton and event.pressed
		if any_mouse_btn or event.is_action_pressed("ui_accept"):
			get_viewport().set_input_as_handled()
			GameData.current_level = (GameData.current_level % GameData.LEVELS.size()) + 1
			SFX.stop_all_sfx()
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_tree().reload_current_scene()
		return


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
		var vp := get_viewport()
		if is_instance_valid(vp):
			vp.set_input_as_handled()
		if in_overlay:
			_return_to_main_menu()
		else:
			_toggle_pause()
		return

	# Step 1: Let TitleScreen scene handle its own Play / Options buttons
	if is_instance_valid(_splash_panel) and _splash_panel.visible:
		return

	# Step 4: Restart on [R] (available anytime during gameplay or Game Over)
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_R:
			# Step 4: Restart on [R] during active gameplay only
			if is_instance_valid(_game_over_panel) and _game_over_panel.visible:
				return

			get_viewport().set_input_as_handled()
			GameData.reset_run()
			SFX.stop_all_sfx()
			get_tree().paused = false
			get_tree().reload_current_scene()
			return
		elif event.keycode == KEY_L:
			get_viewport().set_input_as_handled()
			GameData.current_level = (GameData.current_level % GameData.LEVELS.size()) + 1
			SFX.stop_all_sfx()
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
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
	set_shared_logo_visible(will_pause)
	get_tree().paused = will_pause
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if will_pause else Input.MOUSE_MODE_CAPTURED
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
	var pct := clampi(int(roundf((float(active_count) / float(maxi(max_count, 1))) * 100.0)), 0, 100)
	if not is_instance_valid(_lattice_label):
		return

	_lattice_label.text = "SECTOR 0%d  |  EXOS: %d / %d  |  ROOM: %d%%" % [
		GameData.current_level, destroyed_count, goal_count, pct
	]

	if pct >= 85:
		if not _room_warned:
			_room_warned = true
			SFX.play("critical", 1.5, 0.0)
			trigger_flash(Color(1.0, 0.15, 0.25, 0.22))
			show_banner("WARNING: ROOM CAPACITY CRITICAL", Color(1.0, 0.18, 0.28, 1.0), true)

		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
		var warn_col := Color(1.0, 0.15, 0.25).lerp(Color(1.0, 0.85, 0.85), pulse * 0.45)
		_lattice_label.add_theme_color_override("font_color", warn_col)
		_lattice_label.scale = Vector2.ONE * (1.0 + pulse * 0.05)
	else:
		if pct < 80:
			_room_warned = false

		_lattice_label.scale = Vector2.ONE
		if pct >= 70:
			_lattice_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.12))
		else:
			_lattice_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))



func transition_to_next_level(_next_level_name: String) -> void:
	if _room_transitioning:
		return
	var outgoing_grid := get_tree().current_scene.get_node_or_null("GridFloor")
	if not is_instance_valid(outgoing_grid) or not outgoing_grid.has_method("replace_with_next_level"):
		return

	_room_transitioning = true
	_room_warned = false
	var replacement_nodes: Array = outgoing_grid.call("replace_with_next_level")
	var new_room_roots: Array[Node] = []
	for replacement_node in replacement_nodes:
		if replacement_node is Node:
			new_room_roots.append(replacement_node)
	if new_room_roots.is_empty():
		_room_transitioning = false
		return

	_begin_room_geometry_fade(new_room_roots)
	_set_room_geometry_fade(1.0)
	var tw := create_tween()
	tw.tween_method(Callable(self, "_set_room_geometry_fade"), 1.0, 0.0, ROOM_FADE_IN_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_callback(_finish_room_geometry_fade)
	var level_name := str(GameData.get_level_data().get("name", "NEXT SECTOR"))
	show_banner(level_name, Color(0.24, 1.0, 0.58), true)


func _begin_room_geometry_fade(roots: Array[Node]) -> void:
	_room_fade_roots = roots.duplicate()
	_room_fade_nodes.clear()
	_room_fade_base_transparency.clear()
	_capture_room_geometry()


func _capture_room_geometry() -> void:
	for root in _room_fade_roots:
		if is_instance_valid(root):
			_capture_room_geometry_recursive(root)


func _capture_room_geometry_recursive(node: Node) -> void:
	if node is GeometryInstance3D:
		var geometry := node as GeometryInstance3D
		var instance_id := geometry.get_instance_id()
		if not _room_fade_nodes.has(instance_id):
			_room_fade_nodes[instance_id] = geometry
			_room_fade_base_transparency[instance_id] = geometry.transparency
	for child in node.get_children():
		_capture_room_geometry_recursive(child)


func _set_room_geometry_fade(amount: float) -> void:
	_capture_room_geometry()
	for instance_id in _room_fade_nodes.keys():
		var geometry_value = _room_fade_nodes.get(instance_id)
		if not is_instance_valid(geometry_value):
			_room_fade_nodes.erase(instance_id)
			_room_fade_base_transparency.erase(instance_id)
			continue
		var geometry := geometry_value as GeometryInstance3D
		var base_transparency := float(_room_fade_base_transparency.get(instance_id, 0.0))
		geometry.transparency = lerpf(base_transparency, 1.0, clampf(amount, 0.0, 1.0))


func _finish_room_geometry_fade() -> void:
	_set_room_geometry_fade(0.0)
	_room_fade_roots.clear()
	_room_fade_nodes.clear()
	_room_fade_base_transparency.clear()
	_room_transitioning = false


func show_level_clear(completed_level: int, next_level_name: String) -> void:
	_ensure_built()
	SFX.stop_all_sfx()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if completed_level >= GameData.LEVELS.size() and is_instance_valid(_victory_panel):
		var is_new_best: bool = int(GameData.score) >= int(GameData.high_score) and int(GameData.score) > 0

		if GameData.score > GameData.high_score:
			GameData.high_score = GameData.score
		if GameData.has_method("save_prefs"):
			GameData.save_prefs()

		if is_instance_valid(_victory_score_lbl):
			_victory_score_lbl.text = "FINAL SCORE: %06d" % GameData.score
		if is_instance_valid(_victory_best_lbl):
			_victory_best_lbl.text = "NEW HIGH SCORE!  BEST: %06d" % GameData.high_score if is_new_best else "HIGH SCORE: %06d" % GameData.high_score

		set_shared_logo_visible(true)
		_victory_panel.modulate.a = 0.0
		_victory_panel.visible = true
		var v_tw := create_tween()
		v_tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		v_tw.tween_property(_victory_panel, "modulate:a", 1.0, 0.35)

		if is_instance_valid(_victory_replay_btn):
			_victory_replay_btn.grab_focus()
		return

	if not is_instance_valid(_level_clear_panel):
		return
	var title := _level_clear_panel.find_child("Title", true, false) as Label
	var hint := _level_clear_panel.find_child("NextHint", true, false) as Label
	if is_instance_valid(title):
		title.text = "SECTOR 0%d CLEARED!" % completed_level
	if is_instance_valid(hint):
		var accept_txt := _get_confirm_binding_text()
		hint.text = "NEXT: %s\n\nPRESS [%s] TO LAUNCH" % [next_level_name, accept_txt]
	_level_clear_panel.modulate.a = 0.0
	_level_clear_panel.visible = true

	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(_level_clear_panel, "modulate:a", 1.0, 0.35)


func _on_victory_new_run_pressed() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	GameData.show_splash = false
	if GameData.has_method("reset_run"):
		GameData.reset_run()
	else:
		GameData.current_level = 1
		GameData.score = 0
	get_tree().reload_current_scene()


func _wrap_weapon_card(inner: Control, accent_col: Color) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(296, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.06, 0.11, 0.88)
	sb.border_color = Color(accent_col.r, accent_col.g, accent_col.b, 0.55)
	sb.border_width_left = 4
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	card.add_theme_stylebox_override("panel", sb)
	card.add_child(inner)
	return card


func _build_aligned_mag_row(title: String, col: Color, font_res: Font, out_pips: Array[ColorRect], pip_count: int = 6) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var lbl := Label.new()
	lbl.text = title
	lbl.custom_minimum_size = Vector2(82, 0)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", font_res)
	lbl.add_theme_color_override("font_color", col)
	row.add_child(lbl)

	var pips_box := HBoxContainer.new()
	pips_box.add_theme_constant_override("separation", 4)
	row.add_child(pips_box)

	var pip_w := (184.0 - float(pip_count - 1) * 4.0) / float(maxi(pip_count, 1))
	out_pips.clear()
	for i in range(pip_count):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(pip_w, 12)
		pip.color = col
		pips_box.add_child(pip)
		out_pips.append(pip)

	return row


func flash_weapons_ready() -> void:
	_ensure_built()
	if not is_instance_valid(_heat_bg) or not is_instance_valid(_overheat_label):
		return

	if is_instance_valid(_laser_card) and not _laser_card.visible:
		_laser_card.visible = true
		_laser_card.position.x = -220.0
		_laser_card.modulate.a = 0.0
		var slide_tw := create_tween().set_parallel(true)
		slide_tw.tween_property(_laser_card, "position:x", 0.0, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		slide_tw.tween_property(_laser_card, "modulate:a", 1.0, 0.22)

	var base_bg_col := Color(0.05, 0.12, 0.18, 0.85)
	var base_lbl_col := Color(0.2, 0.95, 1.0)
	var green_flash := Color(0.25, 1.0, 0.45, 1.0)

	_heat_bg.color = green_flash
	_overheat_label.add_theme_color_override("font_color", green_flash)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(_heat_bg, "color", base_bg_col, 0.65).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(c: Color) -> void:
		if is_instance_valid(_overheat_label):
			_overheat_label.add_theme_color_override("font_color", c)
	, green_flash, base_lbl_col, 0.65)


func update_missile_magazines(
	reg_count: int, reg_max: int, reg_unlocked: bool,
	homing_count: int, homing_max: int, homing_unlocked: bool,
	just_collected: bool = false
) -> void:
	_ensure_built()

	var newly_revealed := false

	if reg_unlocked and is_instance_valid(_reg_mag_holder):
		_refresh_mag_pips(_reg_mag_pips, reg_count, COLOR_REG_MISSILE)
		if not _reg_mag_revealed:
			_reg_mag_revealed = true
			newly_revealed = true
			_animate_mag_slide_in(_reg_mag_holder, _reg_mag_row, _reg_mag_pips, COLOR_REG_MISSILE)
		elif just_collected and reg_count == reg_max:
			_animate_mag_reload(_reg_mag_row, _reg_mag_pips, COLOR_REG_MISSILE)

	if homing_unlocked and is_instance_valid(_homing_mag_holder):
		_refresh_mag_pips(_homing_mag_pips, homing_count, COLOR_HOMING_MISSILE)
		if not _homing_mag_revealed:
			_homing_mag_revealed = true
			newly_revealed = true
			_animate_mag_slide_in(_homing_mag_holder, _homing_mag_row, _homing_mag_pips, COLOR_HOMING_MISSILE)
		elif just_collected and homing_count == homing_max:
			_animate_mag_reload(_homing_mag_row, _homing_mag_pips, COLOR_HOMING_MISSILE)

	if newly_revealed:
		_reposition_weapons_stack()


func _reposition_weapons_stack() -> void:
	pass


func _animate_mag_slide_in(holder: Control, row: Control, pips: Array[ColorRect], base_col: Color) -> void:
	holder.visible = true
	row.position = Vector2(-180.0, 0.0)
	row.modulate.a = 0.0

	var green_flash := Color(0.25, 1.0, 0.45, 1.0)
	for pip in pips:
		pip.color = green_flash

	var tw := create_tween().set_parallel(true)
	tw.tween_property(row, "position:x", 0.0, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(row, "modulate:a", 1.0, 0.22)
	for pip in pips:
		tw.tween_property(pip, "color", base_col, 0.55).set_delay(0.12).set_trans(Tween.TRANS_SINE)


func _animate_mag_reload(row: Control, pips: Array[ColorRect], base_col: Color) -> void:
	row.pivot_offset = row.size * 0.5
	var green_flash := Color(0.25, 1.0, 0.45, 1.0)
	for pip in pips:
		pip.color = green_flash

	var tw := create_tween().set_parallel(true)
	tw.tween_property(row, "scale", Vector2(1.08, 1.15), 0.1)
	tw.tween_property(row, "scale", Vector2.ONE, 0.16).set_delay(0.1)
	for pip in pips:
		tw.tween_property(pip, "color", base_col, 0.45).set_trans(Tween.TRANS_SINE)


func _refresh_mag_pips(pips: Array[ColorRect], current: int, active_col: Color) -> void:
	var empty_col := Color(active_col.r * 0.22, active_col.g * 0.22, active_col.b * 0.22, 0.45)
	for i in range(pips.size()):
		pips[i].color = active_col if i < current else empty_col

func _format_mag_pips(title: String, current: int, capacity: int) -> String:
	var pips := ""
	for i in range(capacity):
		pips += "▮ " if i < current else "▯ "
	return "%s: %s" % [title, pips.strip_edges()]


func update_laser_heat(heat_ratio: float, overheated: bool) -> void:
	_ensure_built()
	var pct := clampf(heat_ratio, 0.0, 1.0)
	_heat_bar.size.x = 276.0 * pct

	if overheated:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.02)
		var warn_col := Color(1.0, 0.15, 0.25).lerp(Color(1.0, 0.85, 0.85), pulse * 0.5)
		_heat_bar.color = warn_col
		_overheat_label.text = "LASER OVERHEAT"
		_overheat_label.add_theme_color_override("font_color", warn_col)
	else:
		var bar_col := Color(0.2, 0.95, 1.0).lerp(Color(1.0, 0.45, 0.1), pow(pct, 2.0))
		_heat_bar.color = bar_col
		_overheat_label.text = "PULSE LASER"
		_overheat_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))


func add_score(points: int) -> void:
	score += points
	_score_label.text = "SCORE: %06d" % score


func trigger_flash(col: Color = Color(1.0, 0.15, 0.25, 0.55)) -> void:
	_flash_rect.color = col
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 0.0, 0.35)


func show_game_over() -> void:
	_ensure_built()
	if is_instance_valid(_game_over_panel):
		_game_over_panel.visible = true
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(_game_over_restart_btn):
		_game_over_restart_btn.grab_focus()


func _on_game_over_restart_pressed() -> void:
	GameData.reset_run()
	SFX.stop_all_sfx()
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	get_tree().reload_current_scene()


func _on_game_over_main_menu_pressed() -> void:
	_return_to_main_menu()

func _set_exos_visible(vis: bool) -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return
	for node in scene.find_children("*", "Node3D", true, false):
		var scr: Script = node.get_script()
		var scr_path := scr.resource_path.to_lower() if scr != null else ""
		var n := node.name.to_lower()
		if "logo" in n:
			continue
		if "exo" in n or "core" in n or "exo" in scr_path or (node is OmniLight3D and "room" not in n and "arena" not in n):
			node.visible = vis


func _return_to_main_menu() -> void:
	SFX.stop_all_sfx()
	GameData.reset_run()
	GameData.current_level = 1
	GameData.show_splash = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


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
			title.text = "STRUCTURAL COLLAPSE\nROOM CAPACITY OVERLOAD"
			title.add_theme_color_override("font_color", Color(1.0, 0.55, 0.12))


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
	var font_studio: Font = preload("res://fonts/koskobold-bold.ttf")

	var _t: float = 0.0
	var _yphil_btn: Button
	var _studio_btn: Button

	var tex_ps4: Texture2D = preload("res://sprites/ps4.svg")
	var tex_xbox: Texture2D = preload("res://sprites/xbox360.svg")
	var tex_kbd: Texture2D = preload("res://sprites/keyboard.svg")
	var _force_xbox: bool = false


	func _is_xbox_pad() -> bool:
		if _force_xbox:
			return true
		var pads := Input.get_connected_joypads()
		if pads.is_empty():
			return false
		var jname := Input.get_joy_name(pads[0]).to_lower()
		return ("xbox" in jname) or ("xinput" in jname) or ("microsoft" in jname)


	func _input(event: InputEvent) -> void:
		if not visible:
			return
		if event is InputEventKey and event.pressed and event.keycode == KEY_TAB:
			_force_xbox = not _force_xbox
			queue_redraw()
			get_viewport().set_input_as_handled()


	func _init() -> void:
		set_anchors_preset(Control.PRESET_FULL_RECT)
		process_mode = Node.PROCESS_MODE_ALWAYS

		_yphil_btn = _make_hotspot_button("https://yphil.gitlab.io/")
		add_child(_yphil_btn)

		_studio_btn = _make_hotspot_button("https://itch.io")
		add_child(_studio_btn)


	func _make_hotspot_button(url: String) -> Button:
		var btn := Button.new()
		btn.flat = true
		btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var empty_sb := StyleBoxEmpty.new()
		btn.add_theme_stylebox_override("normal", empty_sb)
		btn.add_theme_stylebox_override("hover", empty_sb)
		btn.add_theme_stylebox_override("pressed", empty_sb)
		btn.add_theme_stylebox_override("focus", empty_sb)
		btn.pressed.connect(func() -> void:
			OS.shell_open(url)
		)
		return btn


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

		var box_w := 880.0
		var box_h := 214.0
		var box_rect := Rect2(cx - box_w * 0.5, h * 0.355, box_w, box_h)
		draw_rect(box_rect, Color(0.02, 0.07, 0.12, 0.78), true)
		draw_rect(box_rect, Color(0.2, 0.95, 1.0, 0.55), false, 1.5)

		# Center divider between Gamepad (left) and Keyboard (right)
		draw_line(Vector2(cx, box_rect.position.y + 14.0), Vector2(cx, box_rect.end.y - 14.0), Color(0.2, 0.95, 1.0, 0.25), 1.0)

		var is_xbox := _is_xbox_pad()
		var pad_tex := tex_xbox if is_xbox else tex_ps4
		var pad_center := Vector2(box_rect.position.x + box_w * 0.25, box_rect.position.y + box_h * 0.53)
		var pad_sz := Vector2(154.0, 108.0)
		draw_texture_rect(pad_tex, Rect2(pad_center - pad_sz * 0.5, pad_sz), false)

		var pad_tag := "XBOX PAD  [TAB]" if is_xbox else "PS4 PAD  [TAB]"
		draw_string(font_small, Vector2(box_rect.position.x + 14.0, box_rect.position.y + 22.0), pad_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.45, 0.85, 0.95, 0.78))

		# Left-side Gamepad Callouts (adjusted for PS4 symmetrical sticks vs Xbox offset stick)
		var l_stick_anchor := Vector2(-42.0, -8.0) if is_xbox else Vector2(-24.0, 16.0)
		_draw_callout(pad_center + Vector2(-46.0, -38.0), pad_center + Vector2(-204.0, -62.0), "L1 / L2  AIRBRAKE", false)
		_draw_callout(pad_center + l_stick_anchor,        pad_center + Vector2(-204.0, 46.0),  "L-STICK  FLIGHT", false)

		# Right-side Gamepad Callouts
		_draw_callout(pad_center + Vector2(46.0, -38.0), pad_center + Vector2(82.0, -62.0), "R1 / R2  THRUST", true)
		_draw_callout(pad_center + Vector2(44.0, -10.0), pad_center + Vector2(82.0, -14.0), ("Y" if is_xbox else "TRI") + "  TARGET LOCK", true)
		_draw_callout(pad_center + Vector2(36.0, 2.0),   pad_center + Vector2(82.0, 24.0),  ("X" if is_xbox else "SQR") + "  MISSILES", true)
		_draw_callout(pad_center + Vector2(46.0, 14.0),  pad_center + Vector2(82.0, 62.0),  ("A" if is_xbox else "X")   + "  LASERS", true)

		# Right Half: Keyboard SVG + Keycap Callouts
		var kbd_center := Vector2(box_rect.position.x + box_w * 0.75, box_rect.position.y + box_h * 0.43)
		var kbd_sz := Vector2(204.0, 92.0)
		draw_texture_rect(tex_kbd, Rect2(kbd_center - kbd_sz * 0.5, kbd_sz), false)
		draw_string(font_small, Vector2(cx + 14.0, box_rect.position.y + 22.0), "KEYBOARD", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.45, 0.85, 0.95, 0.78))

		var kbd_line_1 := "[SPACE] THRUST   |   [ARROWS] FLIGHT"
		var kbd_line_2 := "[CTRL] LASERS   |   [B] MISSILES   |   [SHIFT] LOCK"
		var kw1 := font_small.get_string_size(kbd_line_1, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		var kw2 := font_small.get_string_size(kbd_line_2, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		draw_string(font_small, Vector2(kbd_center.x - kw1 * 0.5, box_rect.position.y + 162.0), kbd_line_1, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.86, 0.96, 1.0, 0.95))
		draw_string(font_small, Vector2(kbd_center.x - kw2 * 0.5, box_rect.position.y + 188.0), kbd_line_2, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.86, 0.96, 1.0, 0.95))


		# 4. Blinking Launch Prompt (Sleek Electric Mint-Cyan instead of yellow)
		var blink := 0.45 + 0.55 * (0.5 + 0.5 * sin(_t * 6.5))
		var prompt := "PRESS ENTER / SPACE OR CROSS TO LAUNCH"
		var pw := font_big.get_string_size(prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		draw_string(font_big, Vector2(cx - pw * 0.5, h * 0.68), prompt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.25, 1.0, 0.78, blink))

		# 5. Author & Studio Credits ("yPhil" -> gitlab.io, "Potato ROCK" -> itch.io)
		var part_pre := "A Game by "
		var part_yphil := "yPhil"
		var part_slash := " / "
		var part_studio := "Potato ROCK"
		var part_post := " Studio"

		var sz_main := 17
		var sz_studio := 21

		var w_pre := font_big.get_string_size(part_pre, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main).x
		var w_yphil := font_big.get_string_size(part_yphil, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main).x
		var w_slash := font_big.get_string_size(part_slash, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main).x
		var w_studio := font_studio.get_string_size(part_studio, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio).x
		var w_post := font_big.get_string_size(part_post, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main).x

		var total_w := w_pre + w_yphil + w_slash + w_studio + w_post
		var start_x := cx - total_w * 0.5
		var cred_y := h - 148.0
		var base_col := Color(0.68, 0.88, 0.96, 0.92)

		var x_yphil := start_x + w_pre
		var x_slash := x_yphil + w_yphil
		var x_studio := x_slash + w_slash
		var x_post := x_studio + w_studio

		var yphil_hovered := is_instance_valid(_yphil_btn) and (_yphil_btn.is_hovered() or _yphil_btn.has_focus())
		var studio_hovered := is_instance_valid(_studio_btn) and (_studio_btn.is_hovered() or _studio_btn.has_focus())

		if is_instance_valid(_yphil_btn):
			_yphil_btn.position = Vector2(x_yphil - 4.0, cred_y - 22.0)
			_yphil_btn.size = Vector2(w_yphil + 8.0, 30.0)

		if is_instance_valid(_studio_btn):
			_studio_btn.position = Vector2(x_studio - 6.0, cred_y - 24.0)
			_studio_btn.size = Vector2(w_studio + 12.0, 32.0)

		draw_string(font_big, Vector2(start_x, cred_y), part_pre, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main, base_col)

		var yphil_col := Color(0.25, 1.0, 0.78, 1.0) if yphil_hovered else Color(0.2, 0.95, 1.0, 1.0)
		draw_string(font_big, Vector2(x_yphil, cred_y), part_yphil, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main, yphil_col)
		if yphil_hovered:
			draw_line(Vector2(x_yphil, cred_y + 4.0), Vector2(x_yphil + w_yphil, cred_y + 4.0), yphil_col, 1.5)

		draw_string(font_big, Vector2(x_slash, cred_y), part_slash, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main, base_col)

		var studio_pos := Vector2(x_studio, cred_y)
		var outline_col := Color(0.15, 0.85, 0.75, 0.95) if studio_hovered else Color(0.05, 0.25, 0.35, 0.9)
		draw_string(font_studio, studio_pos + Vector2(3.0, 3.0), part_studio, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio, Color(0.0, 0.02, 0.05, 0.95))
		draw_string_outline(font_studio, studio_pos, part_studio, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio, 3, outline_col)
		draw_string(font_studio, studio_pos, part_studio, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_studio, Color(0.95, 0.99, 1.0, 1.0))
		if studio_hovered:
			draw_line(Vector2(x_studio, cred_y + 5.0), Vector2(x_studio + w_studio, cred_y + 5.0), Color(0.25, 1.0, 0.78, 0.9), 1.5)

		draw_string(font_big, Vector2(x_post, cred_y), part_post, HORIZONTAL_ALIGNMENT_LEFT, -1, sz_main, base_col)

	func _draw_callout(from_pos: Vector2, to_pos: Vector2, label_text: String, align_left: bool) -> void:
		var line_col := Color(0.2, 0.95, 1.0, 0.7)
		var text_col := Color(0.86, 0.96, 1.0, 0.95)
		var elbow_x := to_pos.x + (-10.0 if align_left else 10.0)
		var elbow := Vector2(elbow_x, to_pos.y)

		draw_circle(from_pos, 2.5, line_col)
		draw_line(from_pos, elbow, line_col, 1.2)
		draw_line(elbow, to_pos, line_col, 1.2)

		var font_size := 13
		var text_w := font_small.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var text_x := to_pos.x + 6.0 if align_left else to_pos.x - text_w - 6.0
		draw_string(font_small, Vector2(text_x, to_pos.y + 4.0), label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, text_col)


func flash_weapon_slot(weapon_id: String) -> void:
	_ensure_built()
	if weapon_id == "laser":
		flash_weapons_ready()
	elif weapon_id == "missiles" and is_instance_valid(_reg_mag_row):
		_animate_mag_reload(_reg_mag_row, _reg_mag_pips, COLOR_REG_MISSILE)
	elif weapon_id == "homing_missiles" and is_instance_valid(_homing_mag_row):
		_animate_mag_reload(_homing_mag_row, _homing_mag_pips, COLOR_HOMING_MISSILE)


func _bind_vertical_focus_loop(controls: Array[Control]) -> void:
	if controls.is_empty():
		return
	for i in range(controls.size()):
		var ctrl := controls[i]
		if not is_instance_valid(ctrl):
			continue
		ctrl.focus_mode = Control.FOCUS_ALL
		var prev_idx := (i - 1 + controls.size()) % controls.size()
		var next_idx := (i + 1) % controls.size()
		ctrl.focus_neighbor_top = ctrl.get_path_to(controls[prev_idx])
		ctrl.focus_neighbor_bottom = ctrl.get_path_to(controls[next_idx])


func _create_volume_slider_row(title: String, initial_val: float, font_res: Font, is_music: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)

	var name_lbl := Label.new()
	name_lbl.text = title
	name_lbl.custom_minimum_size = Vector2(76, 28)
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_override("font", font_res)
	name_lbl.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	row.add_child(name_lbl)

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = initial_val
	slider.custom_minimum_size = Vector2(180, 28)
	slider.focus_mode = Control.FOCUS_ALL
	row.add_child(slider)

	var pct_lbl := Label.new()
	pct_lbl.text = "%d%%" % int(roundf(initial_val * 100.0))
	pct_lbl.custom_minimum_size = Vector2(52, 28)
	pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pct_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pct_lbl.add_theme_font_override("font", font_res)
	pct_lbl.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78))
	row.add_child(pct_lbl)

	name_lbl.add_theme_font_override("font", font_reg)
	pct_lbl.add_theme_font_override("font", font_reg)

	var row_hovered := false
	var update_row_style := func() -> void:
		var selected: bool = slider.has_focus() or row_hovered
		var f: Font = font_small if selected else font_reg
		name_lbl.add_theme_font_override("font", f)
		pct_lbl.add_theme_font_override("font", f)
		name_lbl.add_theme_color_override("font_color", Color(0.25, 1.0, 0.78) if selected else Color(0.75, 0.95, 1.0))

	slider.focus_entered.connect(update_row_style)
	slider.focus_exited.connect(update_row_style)
	slider.mouse_entered.connect(func() -> void:
		row_hovered = true
		update_row_style.call()
	)
	slider.mouse_exited.connect(func() -> void:
		row_hovered = false
		update_row_style.call()
	)

	if is_music:
		_pause_music_slider = slider
		_pause_music_val_lbl = pct_lbl
		slider.value_changed.connect(_on_music_slider_changed)
	else:
		_pause_sfx_slider = slider
		_pause_sfx_val_lbl = pct_lbl
		slider.value_changed.connect(_on_sfx_slider_changed)

	return row


func _on_music_slider_changed(val: float) -> void:
	GameData.music_volume = val
	GameData.apply_audio_prefs()
	GameData.save_prefs()
	if is_instance_valid(_pause_music_val_lbl):
		_pause_music_val_lbl.text = "%d%%" % int(roundf(val * 100.0))


func _on_sfx_slider_changed(val: float) -> void:
	GameData.sfx_volume = val
	GameData.apply_audio_prefs()
	GameData.save_prefs()
	if is_instance_valid(_pause_sfx_val_lbl):
		_pause_sfx_val_lbl.text = "%d%%" % int(roundf(val * 100.0))
	SFX.play("lock_on", 2.0, 0.0)


func _create_menu_button(label_text: String, _font_res: Font) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_override("font", font_reg)
	btn.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	btn.add_theme_color_override("font_focus_color", Color(0.25, 1.0, 0.78))
	btn.add_theme_color_override("font_hover_color", Color(0.25, 1.0, 0.78))

	var update_btn_font := func() -> void:
		var selected := btn.has_focus() or btn.is_hovered()
		btn.add_theme_font_override("font", font_small if selected else font_reg)

	btn.focus_entered.connect(update_btn_font)
	btn.focus_exited.connect(update_btn_font)
	btn.mouse_entered.connect(update_btn_font)
	btn.mouse_exited.connect(update_btn_font)

	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	btn.add_theme_stylebox_override("normal", normal_sb)

	# Focus / Hover cursor: exact same border color as the menu box, top & bottom only
	var focus_sb := StyleBoxFlat.new()
	focus_sb.bg_color = Color(0.2, 0.95, 1.0, 0.08)
	focus_sb.border_color = Color(0.2, 0.95, 1.0, 0.65)
	focus_sb.border_width_top = 2
	focus_sb.border_width_bottom = 2
	focus_sb.border_width_left = 0
	focus_sb.border_width_right = 0
	btn.add_theme_stylebox_override("focus", focus_sb)
	btn.add_theme_stylebox_override("hover", focus_sb)
	btn.add_theme_stylebox_override("pressed", focus_sb)

	return btn


func _get_pitch_invert_label() -> String:
	return "INVERT PITCH: ON" if GameData.invert_pitch else "INVERT PITCH: OFF"


func _on_toggle_pitch_invert() -> void:
	GameData.invert_pitch = not GameData.invert_pitch
	GameData.save_prefs()
	if is_instance_valid(_pause_invert_btn):
		_pause_invert_btn.text = _get_pitch_invert_label()
	SFX.play("lock_on", 2.0, 0.0)


func _get_voice_mute_label() -> String:
	return "RADIO VOICE: MUTED" if SFX.voice_muted else "RADIO VOICE: ON"


func _on_toggle_voice_mute() -> void:
	SFX.voice_muted = not SFX.voice_muted
	GameData.save_prefs()
	if is_instance_valid(_pause_voice_btn):
		_pause_voice_btn.text = _get_voice_mute_label()
	SFX.play("lock_on", 2.0, 0.0)


func _show_critical_capacity_banner() -> void:
	var font_big: Font = preload("res://fonts/MeromSans-Medium.ttf")

	var banner := Label.new()
	banner.text = "WARNING: ROOM CAPACITY CRITICAL"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left = -360.0
	banner.offset_right = 360.0
	banner.offset_top = 92.0
	banner.offset_bottom = 136.0
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_theme_font_override("font", font_big)
	banner.add_theme_color_override("font_color", Color(1.0, 0.18, 0.28, 1.0))
	banner.modulate.a = 0.0
	add_child(banner)

	var tw := create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(1.1)
	tw.set_parallel(true)
	tw.tween_property(banner, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_property(banner, "offset_top", 76.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(banner.queue_free)


func show_banner(banner_text: String, accent_color: Color = Color(0.2, 0.95, 1.0, 1.0), priority: bool = false) -> void:
	_ensure_built()

	# Do not let non-priority banners overwrite an active high-priority warning
	if is_instance_valid(_active_banner) and _active_banner_is_priority and not priority:
		return

	# Cleanly replace any currently displayed banner so text never overlaps
	if is_instance_valid(_active_banner_tween):
		_active_banner_tween.kill()
		_active_banner_tween = null
	if is_instance_valid(_active_banner):
		_active_banner.queue_free()
		_active_banner = null

	var font_big: Font = preload("res://fonts/MeromSans-Medium.ttf")

	var banner := Label.new()
	banner.text = banner_text
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	banner.offset_left = -380.0
	banner.offset_right = 380.0
	banner.offset_top = 92.0
	banner.offset_bottom = 136.0
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_theme_font_override("font", font_big)
	banner.add_theme_color_override("font_color", accent_color)
	banner.modulate.a = 0.0
	add_child(banner)

	_active_banner = banner
	_active_banner_is_priority = priority

	var tw := create_tween()
	_active_banner_tween = tw
	tw.tween_property(banner, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_SINE)
	tw.tween_interval(1.1)
	tw.set_parallel(true)
	tw.tween_property(banner, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_property(banner, "offset_top", 76.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(banner):
			banner.queue_free()
		if _active_banner == banner:
			_active_banner = null
			_active_banner_is_priority = false
	)


func update_blast_magazine(count: int, max_charges: int, just_unlocked: bool = false) -> void:
	_ensure_built()
	if not is_instance_valid(_blast_mag_holder):
		return
	_refresh_mag_pips(_blast_mag_pips, count, COLOR_BLAST)
	if not _blast_mag_revealed:
		_blast_mag_revealed = true
		_animate_mag_slide_in(_blast_mag_holder, _blast_mag_row, _blast_mag_pips, COLOR_BLAST)
		_reposition_weapons_stack()
	elif just_unlocked or count > 0:
		_animate_mag_reload(_blast_mag_row, _blast_mag_pips, COLOR_BLAST)


func set_shared_logo_visible(vis: bool) -> void:
	if is_instance_valid(_shared_logo):
		_shared_logo.visible = vis


func _on_splash_play_pressed() -> void:
	GameData.show_splash = false
	_set_exos_visible(true)
	if is_instance_valid(_radar):
		_radar.visible = true
	if is_instance_valid(_top_left_bar):
		_top_left_bar.visible = true
	if is_instance_valid(_top_center_bar):
		_top_center_bar.visible = true
	if is_instance_valid(_pitch_label):
		_pitch_label.visible = true

	if is_instance_valid(_splash_panel):
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()

	if is_instance_valid(_briefing_hints_lbl):
		var lvl_data: Dictionary = GameData.get_level_data()
		_briefing_hints_lbl.text = _build_briefing_hints_text(int(lvl_data.get("exo_density", 20)))

	set_shared_logo_visible(true)

	if is_instance_valid(_briefing_panel):
		_briefing_panel.modulate.a = 0.0
		_briefing_panel.visible = true

	var tw := create_tween()
	tw.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if is_instance_valid(_splash_panel):
		tw.tween_property(_splash_panel, "modulate:a", 0.0, 0.22)
		tw.tween_callback(func() -> void:
			if is_instance_valid(_splash_panel):
				_splash_panel.visible = false
				_splash_panel.modulate.a = 1.0
		)
	if is_instance_valid(_briefing_panel):
		tw.tween_property(_briefing_panel, "modulate:a", 1.0, 0.26)
		tw.tween_interval(0.32)

	tw.tween_callback(func() -> void:
		if is_instance_valid(_shared_logo) and _shared_logo.has_method("reveal_pillar"):
			_shared_logo.reveal_pillar()
	)


func _build_briefing_hints_text(goal_count: int) -> String:
	var thrust_txt := _get_binding_text(&"thrust")
	var brake_txt := _get_binding_text(&"airbrake")
	var laser_txt := _get_binding_text(&"fire_laser")
	var missile_txt := _get_binding_text(&"fire_missile")
	var lock_txt := _get_binding_text(&"target_lock")
	var blast_txt := _get_binding_text(&"nova_blast")
	return (
		"DESTROY ALL %d EXO CORES TO CLEAR THE SECTOR\n\n" % goal_count
	)


func _get_binding_text(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"
	var parts: Array[String] = []
	const PAD_NAMES := {
		JOY_BUTTON_A: "X",
		JOY_BUTTON_B: "CIRCLE",
		JOY_BUTTON_X: "SQUARE",
		JOY_BUTTON_Y: "TRIANGLE",
		JOY_BUTTON_LEFT_SHOULDER: "L1",
		JOY_BUTTON_RIGHT_SHOULDER: "R1",
		JOY_BUTTON_BACK: "SELECT",
		JOY_BUTTON_START: "START",
		JOY_BUTTON_LEFT_STICK: "L3",
		JOY_BUTTON_RIGHT_STICK: "R3",
	}
	for ev in InputMap.action_get_events(action):
		var label := ""
		if ev is InputEventJoypadButton:
			label = PAD_NAMES.get(ev.button_index, "PAD %d" % ev.button_index)
		elif ev is InputEventJoypadMotion:
			if ev.axis == JOY_AXIS_TRIGGER_LEFT:
				label = "L2"
			elif ev.axis == JOY_AXIS_TRIGGER_RIGHT:
				label = "R2"
			elif ev.axis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
				label = "R-STICK"
			else:
				label = "L-STICK"
		elif ev is InputEventKey:
			var code: Key = ev.physical_keycode if ev.physical_keycode != KEY_NONE else ev.keycode
			if ev.physical_keycode != KEY_NONE:
				code = DisplayServer.keyboard_get_keycode_from_physical(ev.physical_keycode)
			label = OS.get_keycode_string(code).to_upper()
		elif ev is InputEventMouseButton:
			label = "LMB" if ev.button_index == MOUSE_BUTTON_LEFT else ("RMB" if ev.button_index == MOUSE_BUTTON_RIGHT else "MOUSE %d" % ev.button_index)

		if label != "" and not parts.has(label):
			parts.append(label)

	return " / ".join(parts) if not parts.is_empty() else "UNBOUND"


func _get_confirm_binding_text() -> String:
	var raw := _get_binding_text(&"ui_accept")
	var filtered: Array[String] = []
	for item in raw.split(" / "):
		if item not in ["SPACE", "KP ENTER"]:
			filtered.append(item)
	return " / ".join(filtered) if not filtered.is_empty() else raw
