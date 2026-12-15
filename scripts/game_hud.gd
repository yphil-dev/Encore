extends CanvasLayer

const VICTORY_TICKER_SCRIPT := preload("res://scripts/victory_ticker.gd")

class TrianglePip:
	extends Control
	var fill_color: Color = Color.WHITE

	func set_fill_color(value: Color) -> void:
		fill_color = value
		queue_redraw()

	func _draw() -> void:
		draw_colored_polygon(PackedVector2Array([
			Vector2(size.x * 0.5, 0.0),
			Vector2(size.x, size.y),
			Vector2(0.0, size.y),
		]), fill_color)


var _life_pips: Array[TrianglePip] = []
var _life_bar_bg: ColorRect
var _life_bar_fill: ColorRect
var _life_bar_sheen: TextureRect
var _life_bar_sheen_tween: Tween

var _heat_bar: ColorRect
var _heat_bg: ColorRect
var _overheat_label: Label

var _weapons_stack: VBoxContainer

var _laser_card: PanelContainer

var _game_over_panel: CenterContainer
var _game_over_restart_btn: Button
var _game_over_menu_btn: Button

var _pause_invert_btn: Button
var _pause_voice_btn: Button

var _pause_music_slider: HSlider
var _pause_music_val_lbl: Label
var _pause_sfx_slider: HSlider
var _pause_sfx_val_lbl: Label

var _final_score_label: Label
var _flash_rect: ColorRect
var score: int = 0

const COLOR_REG_MISSILE := Color(0.2, 0.72, 1.0, 1.0)
const COLOR_HOMING_MISSILE := Color(1.0, 0.48, 0.10, 1.0)
const HUD_PIP_WIDTH := 28.0
const HUD_PIP_HEIGHT := 12.0
const HUD_PIP_GAP := 4.0
const HUD_GAUGE_SLOTS := 8
const HUD_GAUGE_WIDTH := HUD_PIP_WIDTH * HUD_GAUGE_SLOTS + HUD_PIP_GAP * (HUD_GAUGE_SLOTS - 1)

var _blast_mag_holder: Control
var _blast_mag_row: HBoxContainer
var _blast_mag_pips: Array[ColorRect] = []
var _blast_mag_revealed: bool = false

const COLOR_TURRET := Color(0.35, 1.0, 0.55, 1.0)
var _turret_holder: Control
var _turret_bar: ColorRect
var _turret_bg: ColorRect
var _turret_label: Label
var _turret_revealed: bool = false

var _reg_mag_holder: Control
var _reg_mag_row: HBoxContainer
var _reg_mag_pips: Array[ColorRect] = []
var _reg_mag_revealed: bool = false

var _homing_mag_holder: Control
var _homing_mag_row: HBoxContainer
var _homing_mag_pips: Array[ColorRect] = []
var _homing_mag_revealed: bool = false

const COLOR_BLAST := Color(1.0, 0.14, 0.36, 1.0)

var _radar: TacticalRadar

var _pause_panel: CenterContainer

var _top_left_bar: Control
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
var _victory_cinematic: bool = false
var _victory_ticker: Control = null
var _final_victory_panel: CenterContainer = null

var font_big: Font = preload("res://fonts/MeromSans-Medium.ttf")
var font_reg: Font = preload("res://fonts/MeromSans-Regular.ttf")
var font_small: Font = preload("res://fonts/MeromSans-Italic.ttf")

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	_bind_joypad_ui_actions()
	_ensure_built()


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
	if _top_left_bar != null:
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

	# TOP-LEFT: lives and the ship's health.
	var top_left := VBoxContainer.new()
	top_left.add_theme_constant_override("separation", 6)
	top_left.position = Vector2(24, 20)
	top_left.visible = not GameData.show_splash
	_top_left_bar = top_left
	add_child(top_left)

	var lives_col := Color(0.25, 1.0, 0.78)
	var lives_row := _build_lives_row(lives_col, font_small, _life_pips)
	top_left.add_child(_wrap_weapon_card(lives_row, lives_col))

	var life_col := Color(0.2, 0.95, 1.0)
	top_left.add_child(_wrap_weapon_card(_build_life_bar_row(life_col, font_small), life_col))

	# TOP-RIGHT: newly unlocked magazines expand above the laser.
	_weapons_stack = VBoxContainer.new()
	_weapons_stack.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_weapons_stack.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_weapons_stack.offset_left = -24.0
	_weapons_stack.offset_right = -24.0
	_weapons_stack.offset_top = 20.0
	_weapons_stack.offset_bottom = 20.0
	_weapons_stack.add_theme_constant_override("separation", 6)
	add_child(_weapons_stack)

	var laser_row := HBoxContainer.new()
	laser_row.add_theme_constant_override("separation", 6)
	_heat_bg = ColorRect.new()
	_heat_bg.custom_minimum_size = Vector2(HUD_GAUGE_WIDTH, HUD_PIP_HEIGHT)
	_heat_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_heat_bg.color = Color(0.05, 0.12, 0.18, 0.9)
	laser_row.add_child(_heat_bg)
	_heat_bar = ColorRect.new()
	_heat_bar.anchor_left = 1.0
	_heat_bar.anchor_right = 1.0
	_heat_bar.anchor_bottom = 1.0
	_heat_bar.offset_left = 0.0
	_heat_bar.offset_right = 0.0
	_heat_bar.offset_bottom = 0.0
	_heat_bar.color = Color(0.2, 0.95, 1.0)
	_heat_bg.add_child(_heat_bar)
	_overheat_label = Label.new()
	_overheat_label.text = "LASER"
	_overheat_label.custom_minimum_size = Vector2(82, 0)
	_overheat_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_overheat_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overheat_label.add_theme_font_override("font", font_small)
	_overheat_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))
	laser_row.add_child(_overheat_label)
	_laser_card = _wrap_weapon_card(laser_row, Color(0.2, 0.95, 1.0))
	_laser_card.visible = "laser" in GameData.unlocked_weapons
	_weapons_stack.add_child(_laser_card)

	var player_ship := get_tree().current_scene.get_node_or_null("PlayerShip")
	var missile_capacity := maxi(int(player_ship.get("missile_mag_capacity")), 1) if is_instance_valid(player_ship) else 8
	var blast_capacity := maxi(int(player_ship.get("blast_capacity")), 1) if is_instance_valid(player_ship) else 4

	_reg_mag_row = _build_aligned_mag_row("MISSILES", COLOR_REG_MISSILE, font_small, _reg_mag_pips, missile_capacity)
	_reg_mag_holder = _make_mag_holder(_reg_mag_row, COLOR_REG_MISSILE)
	_weapons_stack.add_child(_reg_mag_holder)

	_homing_mag_row = _build_aligned_mag_row("HOMING", COLOR_HOMING_MISSILE, font_small, _homing_mag_pips, missile_capacity)
	_homing_mag_holder = _make_mag_holder(_homing_mag_row, COLOR_HOMING_MISSILE)
	_weapons_stack.add_child(_homing_mag_holder)

	_blast_mag_row = _build_aligned_mag_row("BLAST", COLOR_BLAST, font_small, _blast_mag_pips, blast_capacity)
	_blast_mag_holder = _make_mag_holder(_blast_mag_row, COLOR_BLAST)
	_weapons_stack.add_child(_blast_mag_holder)

	var turret_row := HBoxContainer.new()
	turret_row.add_theme_constant_override("separation", 6)
	_turret_bg = ColorRect.new()
	_turret_bg.custom_minimum_size = Vector2(HUD_GAUGE_WIDTH, HUD_PIP_HEIGHT)
	_turret_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_turret_bg.color = Color(0.05, 0.14, 0.10, 0.9)
	turret_row.add_child(_turret_bg)
	_turret_bar = ColorRect.new()
	_turret_bar.anchor_left = 1.0
	_turret_bar.anchor_right = 1.0
	_turret_bar.anchor_bottom = 1.0
	_turret_bar.offset_left = -HUD_GAUGE_WIDTH
	_turret_bar.offset_right = 0.0
	_turret_bar.offset_bottom = 0.0
	_turret_bar.color = COLOR_TURRET
	_turret_bg.add_child(_turret_bar)
	_turret_label = Label.new()
	_turret_label.text = "TURRET"
	_turret_label.custom_minimum_size = Vector2(82, 0)
	_turret_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_turret_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_turret_label.add_theme_font_override("font", font_small)
	_turret_label.add_theme_color_override("font_color", COLOR_TURRET)
	turret_row.add_child(_turret_label)
	_turret_holder = _make_mag_holder(turret_row, COLOR_TURRET)
	_weapons_stack.add_child(_turret_holder)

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
	_lattice_label.text = "SECTOR %02d  |  OCTOS: 0 / %d  |  ROOM: 0%%" % [GameData.current_level, GameData.get_level_data()["octo_quota"]]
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
	p_style.content_margin_bottom = 0
	p_style.content_margin_left = 0
	p_style.content_margin_right = 0
	p_bg.add_theme_stylebox_override("panel", p_style)
	_pause_panel.add_child(p_bg)

	var p_vbox := VBoxContainer.new()
	p_vbox.alignment = BoxContainer.ALIGNMENT_BEGIN
	p_vbox.add_theme_constant_override("separation", 12)
	p_bg.add_child(p_vbox)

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

	# SPLASH SCREEN OVERLAY (Electric Vector Wireframe Title & Credits)
	_splash_panel = preload("res://scenes/title_screen.tscn").instantiate()
	_splash_panel.visible = GameData.show_splash
	_splash_panel.play_pressed.connect(_on_splash_play_pressed)
	add_child(_splash_panel)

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
	if _victory_cinematic:
		var exit_requested: bool = (
			(event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE)
			or (event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_START)
		)
		if exit_requested:
			get_viewport().set_input_as_handled()
			_return_to_main_menu()
		return

	# Advance to Next Sector when Level Clear screen is showing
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
	if _victory_cinematic:
		return

	# ESC Behavior:
	# - Already on Title Screen -> ignore
	# - On Pause Menu, Level Clear, or Game Over -> return to Main Menu
	# - During active gameplay -> open Pause Menu
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if is_instance_valid(_splash_panel) and _splash_panel.visible:
			return
		var in_overlay: bool = (
			(is_instance_valid(_pause_panel) and _pause_panel.visible)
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
		elif event.keycode == KEY_L and not OS.has_feature("release"):
			get_viewport().set_input_as_handled()
			get_tree().paused = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if GameData.current_level >= GameData.LEVELS.size():
				_start_final_victory_sequence()
				return
			var scene := get_tree().current_scene
			var tunnel := scene.get_node_or_null("RoomTunnel")
			if is_instance_valid(tunnel):
				tunnel.queue_free()
			var grid := scene.get_node_or_null("GridFloor")
			if is_instance_valid(grid) and grid.has_method("replace_with_next_level"):
				grid.call("replace_with_next_level")
				_room_transitioning = false
				_room_warned = false
				var level_name := str(GameData.get_level_data().get("name", "NEXT SECTOR"))
				show_banner("DEBUG SKIP // " + level_name, Color(1.0, 0.85, 0.2), true)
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
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if will_pause else Input.MOUSE_MODE_CAPTURED
	SFX.play("ui_beep", -2.0 if will_pause else 0.0, 0.0)
	if will_pause:
		var first_btn := _pause_panel.find_child("ResumeBtn", true, false) as Button
		if is_instance_valid(first_btn):
			first_btn.grab_focus()


func update_lives(lives: int) -> void:
	_ensure_built()
	var active_col := Color(1.0, 0.2, 0.3) if lives <= 1 else Color(0.25, 1.0, 0.78)
	var empty_col := Color(active_col.r * 0.22, active_col.g * 0.22, active_col.b * 0.22, 0.45)
	for i in range(_life_pips.size()):
		_life_pips[i].set_fill_color(active_col if i < lives else empty_col)


func update_hull(current_hull: int, max_hull_val: int) -> void:
	_ensure_built()
	var ratio := clampf(float(current_hull) / float(maxi(max_hull_val, 1)), 0.0, 1.0)
	var active_col := Color(0.2, 0.95, 1.0)
	if ratio <= 0.25:
		active_col = Color(1.0, 0.2, 0.3)
	elif ratio <= 0.5:
		active_col = Color(1.0, 0.72, 0.12)
	_life_bar_bg.color = Color(active_col.r * 0.22, active_col.g * 0.22, active_col.b * 0.22, 0.45)
	_life_bar_fill.color = active_col
	_life_bar_fill.anchor_right = ratio
	_life_bar_fill.offset_right = 0.0


func flash_life_bar() -> void:
	_ensure_built()
	if is_instance_valid(_life_bar_sheen_tween):
		_life_bar_sheen_tween.kill()
	_life_bar_sheen.position.x = -_life_bar_sheen.size.x
	_life_bar_sheen.show()
	_life_bar_sheen_tween = create_tween()
	_life_bar_sheen_tween.tween_property(_life_bar_sheen, "position:x", HUD_GAUGE_WIDTH * _life_bar_fill.anchor_right, 0.36)
	_life_bar_sheen_tween.tween_callback(_life_bar_sheen.hide)


func update_lattice_density(active_count: int, max_count: int) -> void:
	_ensure_built()
	var ratio := clampf(float(active_count) / float(maxi(max_count, 1)), 0.0, 1.0)
	var pct := clampi(int(roundf(ratio * 100.0)), 0, 100)
	var critical_ratio := clampf(GameData.ROOM_CRITICAL_RATIO, 0.01, 1.0)
	if not is_instance_valid(_lattice_label):
		return

	var sector := GameData.current_level
	var octos_alive := get_tree().get_node_count_in_group(OctopusSwimmer.FLOCK_GROUP)
	var tunnel := get_tree().current_scene.get_node_or_null("RoomTunnel") as RoomTunnel
	if is_instance_valid(tunnel) and tunnel.is_octo_rescue_active():
		sector = tunnel.get_rescue_sector()
		octos_alive = tunnel.get_living_rescue_count()
	var quota: int = GameData.LEVELS[sector - 1]["octo_quota"]
	_lattice_label.text = "SECTOR %02d  |  OCTOS: %d / %d  |  ROOM: %d%%" % [sector, octos_alive, quota, pct]

	if ratio >= critical_ratio:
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
		if ratio < maxf(critical_ratio - 0.05, 0.0):
			_room_warned = false

		_lattice_label.scale = Vector2.ONE
		if ratio >= maxf(critical_ratio - 0.10, 0.0):
			_lattice_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.12))
		else:
			_lattice_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))



func prepare_next_level_from_tunnel(tunnel: Node) -> void:
	if _room_transitioning or not is_instance_valid(tunnel):
		return
	var outgoing_grid := get_tree().current_scene.get_node_or_null("GridFloor")
	if not is_instance_valid(outgoing_grid) or not outgoing_grid.has_method("replace_with_next_level"):
		return

	_room_transitioning = true
	_room_warned = false
	var next_data: Dictionary = GameData.LEVELS.get(GameData.current_level)
	var next_room_shape := str(next_data.get("room_shape", "cube"))
	if tunnel.has_method("align_exit_to_next_room"):
		tunnel.call("align_exit_to_next_room", next_room_shape)

	var replacement_nodes: Array = outgoing_grid.call("replace_with_next_level")
	for replacement_node in replacement_nodes:
		if replacement_node is Node and replacement_node.name == "GridFloor" and replacement_node.has_method("open_tunnel_entry"):
			replacement_node.call("open_tunnel_entry", tunnel.call("get_entry_cells"), tunnel.call("get_cell_size"))
			break

	var level_name := str(GameData.get_level_data().get("name", "NEXT SECTOR"))
	show_banner(level_name, Color(0.24, 1.0, 0.58), true)


func finish_tunnel_transition(tunnel: Node) -> void:
	if is_instance_valid(tunnel):
		if tunnel.has_method("retire_after_flock"):
			tunnel.call("retire_after_flock")
		else:
			tunnel.queue_free()
	_room_transitioning = false


func roll_credits(duration: float = 0.8) -> void:
	_ensure_built()
	if not is_instance_valid(_flash_rect):
		return
	# AUDIO CUE: slow white-out begins after the ship leaves frame.
	_flash_rect.visible = true
	_flash_rect.color = Color(1.0, 1.0, 1.0, 0.0)
	var tw := create_tween()
	tw.tween_property(_flash_rect, "color:a", 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished


func begin_victory_cinematic() -> void:
	_ensure_built()
	_victory_cinematic = true
	GameData.try_update_high_score(score)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	for child in get_children():
		if child == _flash_rect or child == _splash_panel:
			continue
		if child is CanvasItem:
			(child as CanvasItem).visible = false
	if is_instance_valid(_splash_panel):
		_splash_panel.visible = false


func show_final_victory_menu() -> void:
	if is_instance_valid(_final_victory_panel):
		_final_victory_panel.visible = true
		get_tree().paused = true
		return

	_final_victory_panel = CenterContainer.new()
	_final_victory_panel.name = "FinalVictoryPanel"
	_final_victory_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_final_victory_panel.offset_top = 160.0
	_final_victory_panel.offset_bottom = 160.0
	_final_victory_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_final_victory_panel)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(440.0, 0.0)
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.01, 0.02, 0.04, 0.76)
	panel_style.border_color = Color(0.2, 0.95, 1.0, 0.72)
	panel_style.set_border_width_all(2)
	panel_style.content_margin_left = 32.0
	panel_style.content_margin_right = 32.0
	panel_style.content_margin_top = 24.0
	panel_style.content_margin_bottom = 24.0
	panel.add_theme_stylebox_override("panel", panel_style)
	_final_victory_panel.add_child(panel)

	var content := VBoxContainer.new()
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	var title := Label.new()
	title.text = "VICTORY"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", font_big)
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_color", Color(0.2, 1.0, 0.72))
	content.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "YOU DID IT"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_override("font", font_reg)
	subtitle.add_theme_font_size_override("font_size", 22)
	subtitle.add_theme_color_override("font_color", Color(0.78, 0.92, 1.0))
	content.add_child(subtitle)

	var menu_button := _create_menu_button("MENU", font_small)
	menu_button.pressed.connect(_return_to_main_menu)
	content.add_child(menu_button)
	menu_button.call_deferred("grab_focus")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true


func show_victory_title_and_ticker(fade_duration: float) -> void:
	if not is_instance_valid(_splash_panel):
		return
	_splash_panel.process_mode = Node.PROCESS_MODE_DISABLED
	_splash_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splash_panel.visible = true
	_splash_panel.modulate = Color.WHITE
	_set_exos_visible(false)

	var backdrop := _splash_panel.get_node_or_null("Backdrop") as CanvasItem
	var main_view := _splash_panel.get_node_or_null("MainView") as CanvasItem
	var options_view := _splash_panel.get_node_or_null("OptionsView") as CanvasItem
	if is_instance_valid(backdrop):
		backdrop.visible = false
	if is_instance_valid(options_view):
		options_view.visible = false
	if is_instance_valid(main_view):
		main_view.visible = true

	var title_label := _splash_panel.get_node_or_null("MainView/Title/TitleLabel") as Label
	var title_root := _splash_panel.get_node_or_null("MainView/Title") as Control
	if is_instance_valid(title_root):
		title_root.visible = true
		for child in title_root.get_children():
			if child is CanvasItem:
				(child as CanvasItem).visible = child == title_label
	var two_label := _splash_panel.get_node_or_null("MainView/TWO") as CanvasItem
	if is_instance_valid(two_label):
		two_label.visible = false

	var menu_box := _splash_panel.get_node_or_null("MainView/MenuBox") as Control
	var buttons := _splash_panel.get_node_or_null("MainView/MenuBox/HBoxContainer") as CanvasItem
	var high_score := _splash_panel.get_node_or_null("MainView/MenuBox/HighScoreLabel") as CanvasItem
	var credits_row := _splash_panel.get_node_or_null("MainView/MenuBox/CreditsRow") as Control
	if is_instance_valid(menu_box):
		menu_box.visible = true
	if is_instance_valid(buttons):
		buttons.visible = true
		buttons.modulate.a = 0.0
	if is_instance_valid(high_score):
		high_score.visible = true
		high_score.modulate.a = 0.0
	if is_instance_valid(credits_row):
		credits_row.visible = true

	if is_instance_valid(title_label):
		title_label.modulate.a = 0.0
	if is_instance_valid(credits_row):
		credits_row.modulate.a = 0.0

	_victory_ticker = VICTORY_TICKER_SCRIPT.new() as Control
	_victory_ticker.name = "VictoryTicker"
	_victory_ticker.set_anchors_preset(Control.PRESET_CENTER)
	_victory_ticker.position = Vector2(-185.0, 105.0)
	_victory_ticker.size = Vector2(370.0, 40.0)
	_victory_ticker.modulate.a = 0.0
	add_child(_victory_ticker)
	_victory_ticker.call("setup", GameData.VICTORY_TICKER_TEXT, font_reg)

	var tween := create_tween().set_parallel(true)
	if is_instance_valid(title_label):
		tween.tween_property(title_label, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if is_instance_valid(credits_row):
		tween.tween_property(credits_row, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(_victory_ticker, "modulate:a", 1.0, fade_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _start_final_victory_sequence() -> void:
	var scene := get_tree().current_scene
	if not is_instance_valid(scene):
		return
	for exo in get_tree().get_nodes_in_group("exo"):
		if not is_instance_valid(exo):
			continue
		exo.remove_from_group("target")
		exo.remove_from_group("exo")
		exo.queue_free()
	var spawner := scene.get_node_or_null("CourseSpawner")
	if is_instance_valid(spawner):
		spawner.set("_exos_destroyed", spawner.get("_exos_total"))
	var grid := scene.get_node_or_null("GridFloor")
	if is_instance_valid(grid) and grid.has_method("on_exo_destroyed"):
		grid.call("on_exo_destroyed", 1, 1)


func show_level_clear(completed_level: int, next_level_name: String) -> void:
	_ensure_built()
	if completed_level >= GameData.LEVELS.size():
		get_tree().paused = false
		_start_final_victory_sequence()
		return
	SFX.stop_all_sfx()
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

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


func _make_mag_holder(row: HBoxContainer, col: Color) -> Control:
	var holder := Control.new()
	holder.clip_contents = true
	holder.visible = false
	var card := _wrap_weapon_card(row, col)
	holder.add_child(card)
	holder.custom_minimum_size.x = card.get_combined_minimum_size().x
	return holder


func _build_lives_row(col: Color, font_res: Font, out_pips: Array[TrianglePip]) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var pips_box := HBoxContainer.new()
	pips_box.custom_minimum_size.x = HUD_GAUGE_WIDTH
	pips_box.add_theme_constant_override("separation", int(HUD_PIP_GAP))
	row.add_child(pips_box)

	out_pips.clear()
	for i in range(GameData.PLAYER_MAX_LIVES):
		var pip := TrianglePip.new()
		pip.custom_minimum_size = Vector2(HUD_PIP_WIDTH, HUD_PIP_HEIGHT)
		pip.fill_color = col
		pips_box.add_child(pip)
		out_pips.append(pip)

	var lbl := Label.new()
	lbl.text = "LIVES"
	lbl.custom_minimum_size = Vector2(82, 0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", font_res)
	lbl.add_theme_color_override("font_color", col)
	row.add_child(lbl)

	return row


func _build_life_bar_row(col: Color, font_res: Font) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	_life_bar_bg = ColorRect.new()
	_life_bar_bg.custom_minimum_size = Vector2(HUD_GAUGE_WIDTH, HUD_PIP_HEIGHT)
	_life_bar_bg.color = Color(0.04, 0.16, 0.18, 0.75)
	_life_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_life_bar_bg)

	_life_bar_fill = ColorRect.new()
	_life_bar_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_life_bar_fill.color = col
	_life_bar_fill.clip_contents = true
	_life_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_life_bar_bg.add_child(_life_bar_fill)

	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.95), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.width = 48
	texture.height = 1
	texture.gradient = gradient
	_life_bar_sheen = TextureRect.new()
	_life_bar_sheen.texture = texture
	_life_bar_sheen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_life_bar_sheen.size = Vector2(48, HUD_PIP_HEIGHT)
	_life_bar_sheen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_life_bar_sheen.hide()
	_life_bar_fill.add_child(_life_bar_sheen)

	var label := Label.new()
	label.text = "LIFE"
	label.custom_minimum_size = Vector2(82, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_override("font", font_res)
	label.add_theme_color_override("font_color", col)
	row.add_child(label)
	return row


func _build_aligned_mag_row(title: String, col: Color, font_res: Font, out_pips: Array[ColorRect], pip_count: int = HUD_GAUGE_SLOTS) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)

	var pips_box := HBoxContainer.new()
	pips_box.custom_minimum_size.x = HUD_GAUGE_WIDTH
	pips_box.add_theme_constant_override("separation", int(HUD_PIP_GAP))
	row.add_child(pips_box)

	var pip_w := (HUD_GAUGE_WIDTH - float(pip_count - 1) * HUD_PIP_GAP) / float(maxi(pip_count, 1))
	out_pips.clear()
	for i in range(pip_count):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(pip_w, HUD_PIP_HEIGHT)
		pip.color = col
		pips_box.add_child(pip)
		out_pips.append(pip)

	var lbl := Label.new()
	lbl.text = title
	lbl.custom_minimum_size = Vector2(82, 0)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.add_theme_font_override("font", font_res)
	lbl.add_theme_color_override("font_color", col)
	row.add_child(lbl)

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

	if reg_unlocked and is_instance_valid(_reg_mag_holder):
		_refresh_mag_pips(_reg_mag_pips, reg_count, COLOR_REG_MISSILE)
		if not _reg_mag_revealed:
			_reg_mag_revealed = true
			_animate_mag_slide_in(_reg_mag_holder, _reg_mag_pips, COLOR_REG_MISSILE)
		elif just_collected and reg_count == reg_max:
			_animate_mag_reload(_reg_mag_row, _reg_mag_pips, COLOR_REG_MISSILE)

	if homing_unlocked and is_instance_valid(_homing_mag_holder):
		_refresh_mag_pips(_homing_mag_pips, homing_count, COLOR_HOMING_MISSILE)
		if not _homing_mag_revealed:
			_homing_mag_revealed = true
			_animate_mag_slide_in(_homing_mag_holder, _homing_mag_pips, COLOR_HOMING_MISSILE)
		elif just_collected and homing_count == homing_max:
			_animate_mag_reload(_homing_mag_row, _homing_mag_pips, COLOR_HOMING_MISSILE)

func _animate_mag_slide_in(holder: Control, pips: Array[ColorRect], _base_col: Color) -> void:
	_weapons_stack.move_child(holder, 0)
	holder.custom_minimum_size.y = 0.0
	holder.visible = true
	var card := holder.get_child(0) as PanelContainer
	card.position.x = -180.0
	card.modulate.a = 0.0

	var tw := create_tween().set_parallel(true)
	tw.tween_property(holder, "custom_minimum_size:y", 32.0, 0.36).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "position:x", 0.0, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.22)
	for pip in pips:
		var target_color := pip.color
		pip.color = Color(0.25, 1.0, 0.45, 1.0)
		tw.tween_property(pip, "color", target_color, 0.55).set_delay(0.12).set_trans(Tween.TRANS_SINE)


func _animate_mag_reload(row: Control, pips: Array[ColorRect], base_col: Color) -> void:
	row.pivot_offset = row.size * 0.5
	var tw := create_tween().set_parallel(true)
	tw.tween_property(row, "scale", Vector2(1.08, 1.15), 0.1)
	tw.tween_property(row, "scale", Vector2.ONE, 0.16).set_delay(0.1)
	for pip in pips:
		var target_color := pip.color
		pip.color = Color(0.25, 1.0, 0.45, 1.0)
		tw.tween_property(pip, "color", target_color, 0.45).set_trans(Tween.TRANS_SINE)


func _refresh_mag_pips(pips: Array[ColorRect], current: int, active_col: Color) -> void:
	var empty_col := Color(active_col.r * 0.22, active_col.g * 0.22, active_col.b * 0.22, 0.45)
	for i in range(pips.size()):
		pips[i].color = active_col if i >= pips.size() - current else empty_col

func _format_mag_pips(title: String, current: int, capacity: int) -> String:
	var pips := ""
	for i in range(capacity):
		pips += "▮ " if i < current else "▯ "
	return "%s: %s" % [title, pips.strip_edges()]


func update_laser_heat(heat_ratio: float, overheated: bool) -> void:
	_ensure_built()
	var pct := clampf(heat_ratio, 0.0, 1.0)
	_heat_bar.offset_left = -HUD_GAUGE_WIDTH * pct

	if overheated:
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.02)
		var warn_col := Color(1.0, 0.15, 0.25).lerp(Color(1.0, 0.85, 0.85), pulse * 0.5)
		_heat_bar.color = warn_col
		_overheat_label.text = "OVERHEAT"
		_overheat_label.add_theme_color_override("font_color", warn_col)
	else:
		var bar_col := Color(0.2, 0.95, 1.0).lerp(Color(1.0, 0.45, 0.1), pow(pct, 2.0))
		_heat_bar.color = bar_col
		_overheat_label.text = "LASER"
		_overheat_label.add_theme_color_override("font_color", Color(0.2, 0.95, 1.0))


func add_score(points: int) -> void:
	score += points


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
	for node in get_tree().get_nodes_in_group("exo"):
		if is_instance_valid(node) and node is Node3D:
			(node as Node3D).visible = vis


func _return_to_main_menu() -> void:
	SFX.stop_all_sfx()
	GameData.reset_run()
	GameData.current_level = 1
	GameData.show_splash = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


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
	var was_selected := false
	var update_row_style := func() -> void:
		var selected: bool = slider.has_focus() or row_hovered
		if selected and not was_selected and slider.is_visible_in_tree():
			_play_ui_hover_tick()
		was_selected = selected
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
	SFX.play("ui_beep", 2.0, 0.0)


var _last_hud_hover_tick_msec: int = 0


func _play_ui_hover_tick() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_hud_hover_tick_msec < 65:
		return
	_last_hud_hover_tick_msec = now
	SFX.play("ui_beep", -11.0, 0.04)


func _create_menu_button(label_text: String, _font_res: Font) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_override("font", font_reg)
	btn.add_theme_color_override("font_color", Color(0.75, 0.95, 1.0))
	btn.add_theme_color_override("font_focus_color", Color(0.25, 1.0, 0.78))
	btn.add_theme_color_override("font_hover_color", Color(0.25, 1.0, 0.78))

	var was_selected := false
	var update_btn_font := func() -> void:
		var selected := btn.has_focus() or btn.is_hovered()
		if selected and not was_selected and btn.is_visible_in_tree():
			_play_ui_hover_tick()
		was_selected = selected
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
	SFX.play("ui_beep", 2.0, 0.0)


func _get_voice_mute_label() -> String:
	return "RADIO VOICE: MUTED" if SFX.voice_muted else "RADIO VOICE: ON"


func _on_toggle_voice_mute() -> void:
	SFX.voice_muted = not SFX.voice_muted
	GameData.save_prefs()
	if is_instance_valid(_pause_voice_btn):
		_pause_voice_btn.text = _get_voice_mute_label()
	SFX.play("ui_beep", 2.0, 0.0)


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
		_animate_mag_slide_in(_blast_mag_holder, _blast_mag_pips, COLOR_BLAST)
	elif just_unlocked or count > 0:
		_animate_mag_reload(_blast_mag_row, _blast_mag_pips, COLOR_BLAST)


func update_turret_ammo(current: int, max_val: int, is_active: bool, just_collected: bool = false) -> void:
	_ensure_built()
	if not is_instance_valid(_turret_holder) or not is_instance_valid(_turret_bar):
		return
	var ratio := clampf(float(current) / float(maxi(max_val, 1)), 0.0, 1.0)
	_turret_bar.offset_left = -HUD_GAUGE_WIDTH * ratio
	var bar_col := COLOR_TURRET if ratio > 0.2 else Color(1.0, 0.25, 0.25).lerp(COLOR_TURRET, ratio / 0.2)
	_turret_bar.color = bar_col
	if is_instance_valid(_turret_label):
		_turret_label.add_theme_color_override("font_color", bar_col)

	if is_active and current > 0:
		if not _turret_revealed:
			_turret_revealed = true
			_animate_mag_slide_in(_turret_holder, [], COLOR_TURRET)
		elif just_collected:
			var card := _turret_holder.get_child(0) as Control
			if is_instance_valid(card):
				_animate_mag_reload(card, [], COLOR_TURRET)
	else:
		_turret_holder.visible = false
		_turret_revealed = false


func _on_splash_play_pressed() -> void:
	GameData.show_splash = false
	_set_exos_visible(true)
	if is_instance_valid(_radar):
		_radar.visible = true
	if is_instance_valid(_top_left_bar):
		_top_left_bar.visible = true
	if is_instance_valid(_top_center_bar):
		_top_center_bar.visible = true

	if is_instance_valid(_splash_panel):
		var focused := get_viewport().gui_get_focus_owner()
		if focused:
			focused.release_focus()
		_splash_panel.visible = false
		_splash_panel.modulate.a = 1.0

	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# SFX.play("lock_on", 2.5, 0.0)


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
