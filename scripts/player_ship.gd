extends CharacterBody3D

signal victory_ship_left_screen

const FLIGHT_MESH_PITCH := deg_to_rad(36.0)

@export_group("Flight")
@export var max_speed: float = 82.0
@export var strafe_speed: float = 62.0
@export var strafe_acceleration: float = 84.0
@export var thrust_acceleration: float = 112.0
@export var space_drag: float = 2.4
@export var pitch_speed: float = 2.8
@export var yaw_speed: float = 2.6
@export var roll_speed: float = 3.2
@export var turn_inertia: float = 12.0
@export var mouse_sensitivity: float = 0.0028

var _mouse_look_delta := Vector2.ZERO

@export_group("Laser")
@export var laser_speed: float = 380.0
@export var laser_damage: int = 1
@export var laser_fire_cooldown: float = 0.14
@export var laser_lifetime: float = 3.5
@export var laser_enemy_hit_radius: float = 3.2
@export var laser_heat_per_shot: float = 0.09
@export var laser_cool_rate: float = 0.32
@export var laser_overheat_cool_rate: float = 0.24
@export var laser_core_size: Vector3 = Vector3(0.14, 0.14, 54.0)
@export var laser_glow_size: Vector3 = Vector3(0.42, 0.42, 58.0)
@export var laser_core_color: Color = Color(3.0, 2.2, 2.8, 1.0)
@export var laser_glow_color: Color = Color(3.0, 0.15, 1.8, 0.6)

@export_group("Regular Missile")
@export var missile_launch_speed: float = 162.0
@export var missile_speed: float = 800.0
@export var missile_acceleration: float = 600.0
@export var missile_acceleration_delay: float = 0.16
@export var missile_damage: int = 16
@export var missile_lifetime: float = 9.0

@export_group("Homing Missile")
@export var homing_launch_speed: float = 62.0
@export var homing_speed: float = 515.0
@export var homing_acceleration: float = 95.0
@export var homing_guidance_delay: float = 0.16
@export var homing_turn_rate: float = 3.2
@export var homing_damage: int = 16
@export var homing_lifetime: float = 9.0

@export_group("Ammunition")
@export var missile_mag_capacity: int = 8
@export var blast_capacity: int = 4

@export_group("Blast")
@export var blast_damage: int = 200

@onready var ship_mesh: Node3D = $player_ship
@onready var camera: Camera3D = $Camera3D
@onready var exhaust: Node3D = get_node_or_null("player_ship/Exhaust")
@onready var exhaust_center: ExhaustVisual = get_node_or_null("player_ship/Exhaust/Center") as ExhaustVisual
@onready var exhaust_left: ExhaustVisual = get_node_or_null("player_ship/Exhaust/Left") as ExhaustVisual
@onready var exhaust_right: ExhaustVisual = get_node_or_null("player_ship/Exhaust/Right") as ExhaustVisual

@onready var left_gun: Marker3D = $player_ship/LeftMarker
@onready var right_gun: Marker3D = $player_ship/RightMarker
@onready var wound_left: Marker3D = $player_ship/WoundL
@onready var wound_right: Marker3D = $player_ship/WoundR

@export_group("Ship")
var max_lives: int = GameData.PLAYER_MAX_LIVES
@export var max_hull: int = 8
var lives: int = GameData.PLAYER_STARTING_LIVES
var hull: int = 8
@onready var _hud := get_tree().current_scene.get_node_or_null("GameHUD")

var _exhaust_mat: StandardMaterial3D

var god_mode: bool = false

var _invuln_timer: float = 0.0
var _is_dead: bool = false
var _laser_heat: float = 0.0
var _laser_overheated: bool = false
var _laser_hand_materials: Dictionary[StandardMaterial3D, StandardMaterial3D] = {}

var _hit_burst: GPUParticles3D
var _wound_left_smoke: GPUParticles3D
var _wound_right_smoke: GPUParticles3D
var _left_gun_smoke: GPUParticles3D
var _right_gun_smoke: GPUParticles3D
var _hull_damage_stage: int = 0
var _wounded_side: int = 0 # -1 = left, 1 = right, 0 = healthy

var turn_velocity := Vector3.ZERO
var _visual_turn_vel := Vector2.ZERO
var _strafe_input: float = 0.0
var _visual_strafe: float = 0.0

var _fire_timer: float = 0.0
var _laser_was_pressed: bool = false
var _overheat_click_timer: float = 0.0

var _bolts: Array[Dictionary] = []
var _laser_core_mesh: BoxMesh
var _laser_glow_mesh: BoxMesh
var _laser_core_material: StandardMaterial3D
var _laser_glow_material: StandardMaterial3D

var _reticle_root: Node3D
var _reticle_mat: StandardMaterial3D
var _aim_candidate: Area3D = null
var _locked_target: Area3D = null
var _idle_timer: float = 2.0

var _lock_was_pressed: bool = false
var _hit_sound_timer: float = 0.0

var _exhaust_cut_timer: float = 0.0

var _base_cam_pos: Vector3

var _base_mesh_pos: Vector3 = Vector3.ZERO
var _base_mesh_scale: Vector3 = Vector3.ONE

var _base_cam_rot: Vector3
var _base_cam_fov: float

var _intro_timer: float = 1.2
var _intro_start_rotation := Quaternion.IDENTITY
var _intro_start_pitch: float = 0.0
var _intro_turn_start: float = -1.0

var _shield_timer: float = 0.0
var _shield_visual: Node3D

var _blast_was_pressed: bool = false
var _victory_cinematic: bool = false
var _victory_weapons_locked: bool = false
var _victory_profile_reached: bool = false
var _victory_rest_rotation := Vector3.ZERO
var _victory_sway_time: float = 0.0
var _victory_escape_active: bool = false
var _victory_ship_was_on_screen: bool = false
var _victory_ship_left_emitted: bool = false

var _turtle_skel: Skeleton3D = null
var _bone_idx: Dictionary = {}
var _bone_rest: Dictionary = {}
var _swim_phase: float = 0.0
var _swim_speed_blend: float = 0.0
var _swim_strafe_blend: float = 0.0


func _ready() -> void:
	lives = GameData.saved_lives if GameData.saved_lives > 0 else GameData.PLAYER_STARTING_LIVES
	hull = GameData.saved_hull if GameData.saved_hull > 0 else max_hull
	GameData.saved_lives = lives
	GameData.saved_hull = hull
	GameData.blast_charges = clampi(GameData.blast_charges, 0, blast_capacity)

	if is_instance_valid(_hud):
		_hud.update_lives(lives)
		if _hud.has_method("update_hull"):
			_hud.update_hull(hull, max_hull)

	if is_instance_valid(_hud) and _hud.has_method("update_blast_magazine") and "blast" in GameData.unlocked_weapons:
		_hud.update_blast_magazine(GameData.blast_charges, blast_capacity, false)

	# Keep "laser" locked on Level 1 until the post-intro grant_weapon_bonus("laser", true) triggers;
	# on later levels (2+), ensure it is already unlocked silently.
	if GameData.current_level > 1:
		grant_weapon_bonus("laser", false)

	if is_instance_valid(camera):
		_base_cam_pos = camera.position
		_base_cam_fov = camera.fov

	if is_instance_valid(ship_mesh):
		_base_mesh_pos = ship_mesh.position
		_base_mesh_scale = ship_mesh.scale
		_intro_start_rotation = ship_mesh.quaternion
		_intro_start_pitch = fposmod(atan2(ship_mesh.basis.y.z, ship_mesh.basis.y.y), TAU)
		ship_mesh.visible = false
		_intro_timer = 1.65

	if is_instance_valid(_hud):
		_hud.update_lives(lives)
		if _hud.has_method("update_hull"):
			_hud.update_hull(hull, max_hull)

	var hull_mi := get_node_or_null("player_ship/TurtleRig/Body/Skeleton3D/Turtle") as MeshInstance3D
	if not is_instance_valid(hull_mi):
		hull_mi = get_node_or_null("player_ship/Hull") as MeshInstance3D
	if is_instance_valid(hull_mi):
		var hull_mesh := hull_mi.mesh as ArrayMesh
		for surf_idx in range(hull_mi.get_surface_override_material_count()):
			var active_mat := hull_mi.get_active_material(surf_idx) as StandardMaterial3D
			if active_mat == null:
				continue
			var surf_name := hull_mesh.surface_get_name(surf_idx) if hull_mesh != null else ""
			if surf_name in ["HandLeft", "HandRight"] or active_mat.resource_name in ["HandLeft", "HandRight"]:
				var hand_mat := active_mat.duplicate() as StandardMaterial3D
				_laser_hand_materials[hand_mat] = active_mat
				hull_mi.set_surface_override_material(surf_idx, hand_mat)
			elif active_mat.resource_path.ends_with("Exhaust.tres"):
				_exhaust_mat = active_mat.duplicate()
				_exhaust_mat.emission_enabled = true
				hull_mi.set_surface_override_material(surf_idx, _exhaust_mat)

	_init_turtle_rig()
	_init_hit_burst()
	_init_shield_visual()
	_init_hull_damage_smoke()
	_update_hull_damage_state()

	_build_reticle()
	_init_laser_bolt_resources()
	var hurtbox := Area3D.new()
	var hurt_col := CollisionShape3D.new()
	var hurt_sphere := SphereShape3D.new()
	hurt_sphere.radius = 1.2
	hurt_col.shape = hurt_sphere
	hurtbox.add_child(hurt_col)
	add_child(hurtbox)
	hurtbox.area_entered.connect(_on_ship_area_entered)
	_base_cam_pos = camera.position
	_base_cam_rot = camera.rotation
	_base_cam_fov = camera.fov
	if not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		play_level_intro()


func _get_pad_stick_axes() -> Vector2:
	var use_right_stick := false
	for ev in InputMap.action_get_events(&"flight_control"):
		if ev is InputEventJoypadMotion and (ev.axis == JOY_AXIS_RIGHT_X or ev.axis == JOY_AXIS_RIGHT_Y):
			use_right_stick = true
		elif ev is InputEventJoypadButton and ev.button_index == JOY_BUTTON_RIGHT_STICK:
			use_right_stick = true

	var stick_x := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X if use_right_stick else JOY_AXIS_LEFT_X)
	var stick_y := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y if use_right_stick else JOY_AXIS_LEFT_Y)
	if absf(stick_x) < 0.15:
		stick_x = 0.0
	if absf(stick_y) < 0.15:
		stick_y = 0.0
	return Vector2(-stick_x, -stick_y)


func _physics_process(delta: float) -> void:
	if _is_dead:
		return
	if _victory_cinematic:
		velocity = Vector3.ZERO
		turn_velocity = Vector3.ZERO
		_mouse_look_delta = Vector2.ZERO
		if is_instance_valid(ship_mesh):
			ship_mesh.visible = true
			if _victory_profile_reached:
				_victory_sway_time += delta
				ship_mesh.rotation.x = _victory_rest_rotation.x + deg_to_rad(sin(_victory_sway_time * 1.3) * 1.2)
				ship_mesh.rotation.y = _victory_rest_rotation.y + deg_to_rad(sin(_victory_sway_time * 0.9) * 1.8)
				ship_mesh.rotation.z = _victory_rest_rotation.z + deg_to_rad(sin(_victory_sway_time * 1.6) * 3.2)
		_update_victory_escape_visibility()
		return

	if _intro_timer > 0.0:
		_mouse_look_delta = Vector2.ZERO
		_intro_timer = maxf(0.0, _intro_timer - delta)
		var raw_t := 1.0 - (_intro_timer / 1.65)
		var smooth_t := 1.0 - pow(1.0 - raw_t, 3.0)
		if is_instance_valid(camera):
			camera.position = _base_cam_pos
		if is_instance_valid(ship_mesh):
			ship_mesh.visible = true
			var start_pos := _base_cam_pos + Vector3(0.0, -4.5, 16.0)
			ship_mesh.position = start_pos.lerp(_base_mesh_pos, smooth_t)
			if _intro_turn_start < 0.0 and (not is_instance_valid(camera) or camera.is_position_in_frustum(ship_mesh.global_position)):
				_intro_turn_start = raw_t
			var turn_t := 0.0
			if _intro_timer <= 0.0:
				turn_t = 1.0
			elif _intro_turn_start >= 0.0:
				turn_t = smoothstep(_intro_turn_start, 1.0, raw_t)
			# Use the signed X turn, not the shortest quaternion arc.
			var pitch_delta := (FLIGHT_MESH_PITCH - _intro_start_pitch) * turn_t
			ship_mesh.quaternion = Quaternion(Vector3.RIGHT, pitch_delta) * _intro_start_rotation
		if is_instance_valid(exhaust):
			exhaust.visible = true
		if _intro_timer <= 0.0:
			_mouse_look_delta = Vector2.ZERO
			if GameData.current_level == 1:
				SFX.play_radio_sequence(["liberate_the_octos"])
				get_tree().create_timer(1.0).timeout.connect(func() -> void:
					if is_instance_valid(self) and not _is_dead:
						grant_weapon_bonus("laser", true)
				)
			elif not ("laser" in GameData.unlocked_weapons):
				grant_weapon_bonus("laser", false)
		return

	if not has_homing_missiles():
		_locked_target = null

	if _invuln_timer > 0.0:
		_invuln_timer -= delta
		ship_mesh.visible = int(_invuln_timer * 16.0) % 2 == 0
		if _invuln_timer <= 0.0:
			ship_mesh.visible = true

	if _shield_timer > 0.0:
		_shield_timer = maxf(0.0, _shield_timer - delta)
		_process_shield_ram_damage()
		if is_instance_valid(_shield_visual):
			# Subtle energy shimmer
			var pulse := 1.0 + sin(Time.get_ticks_msec() * 0.008) * 0.03
			_shield_visual.scale = Vector3.ONE * pulse
			_shield_visual.rotate_y(0.8 * delta)

			# Rapid flicker during the final 2 seconds as an expiry warning
			if _shield_timer < 2.0:
				_shield_visual.visible = int(Time.get_ticks_msec() / 65) % 2 == 0
			else:
				_shield_visual.visible = true

			# Pop the bubble when the timer runs out
			if _shield_timer <= 0.0:
				_shield_visual.visible = false
				_shield_visual.scale = Vector3.ONE
				_pop_shield_bubble()

	if is_instance_valid(ship_mesh) and not _is_dead:
		if _invuln_timer > 0.0:
			ship_mesh.visible = int(Time.get_ticks_msec() / 55) % 2 == 0
		else:
			ship_mesh.visible = true

	var pad_axes := _get_pad_stick_axes()

	var raw_pitch := pad_axes.y
	var use_invert := GameData.invert_pitch
	var target_pitch := (-raw_pitch if use_invert else raw_pitch) * pitch_speed
	var target_yaw := pad_axes.x * yaw_speed

	var net_strafe := clampf(Input.get_action_strength("strafe_right") - Input.get_action_strength("strafe_left"), -1.0, 1.0)
	_strafe_input = net_strafe

	_exhaust_cut_timer = maxf(0.0, _exhaust_cut_timer - delta)

	turn_velocity.x = lerpf(turn_velocity.x, target_pitch, turn_inertia * delta)
	turn_velocity.y = lerpf(turn_velocity.y, target_yaw, turn_inertia * delta)
	turn_velocity.z = lerpf(turn_velocity.z, 0.0, turn_inertia * delta)

	rotate_object_local(Vector3.RIGHT, turn_velocity.x * delta)
	rotate_object_local(Vector3.UP, turn_velocity.y * delta)

	# Always-on Mouse Look (pitch & yaw directly from relative mouse motion)
	var mouse_turn_rate := Vector2.ZERO
	if _mouse_look_delta.length_squared() > 0.0:
		var m_pitch := (-_mouse_look_delta.y if use_invert else _mouse_look_delta.y) * mouse_sensitivity
		var m_yaw := -_mouse_look_delta.x * mouse_sensitivity
		rotate_object_local(Vector3.RIGHT, m_pitch)
		rotate_object_local(Vector3.UP, m_yaw)
		if delta > 0.0:
			mouse_turn_rate = Vector2(
				clampf(m_pitch / delta, -pitch_speed, pitch_speed),
				clampf(m_yaw / delta, -yaw_speed, yaw_speed)
			)
		_mouse_look_delta = Vector2.ZERO

	# Auto-stabilize roll back upright when enabled in Options
	if GameData.auto_stabilize:
		var fwd := -global_transform.basis.z
		var world_up := Vector3.UP
		var target_up := (world_up - fwd * fwd.dot(world_up))
		if target_up.length_squared() > 0.001:
			target_up = target_up.normalized()
			var current_up := global_transform.basis.y
			var roll_error := current_up.signed_angle_to(target_up, fwd)
			rotate_object_local(Vector3.FORWARD, roll_error * 2.2 * delta)

	var forward_dir := -transform.basis.z
	var right_dir := transform.basis.x

	var forward_throttle := clampf(Input.get_action_strength("thrust"), 0.0, 1.0)
	var brake_throttle := clampf(Input.get_action_strength("airbrake"), 0.0, 1.0)

	var net_throttle := forward_throttle - brake_throttle
	var strafing := absf(net_strafe) > 0.08
	var thrusting := forward_throttle > 0.08 or strafing

	var fwd_speed := velocity.dot(forward_dir)
	var right_speed := velocity.dot(right_dir)
	var vertical_vel := velocity - (forward_dir * fwd_speed) - (right_dir * right_speed)

	if absf(net_throttle) > 0.08:
		var target_fwd := max_speed * net_throttle
		var accel := thrust_acceleration * (1.45 if brake_throttle > 0.08 and fwd_speed > 0.0 else 1.0)
		fwd_speed = move_toward(fwd_speed, target_fwd, accel * absf(net_throttle) * delta)
	else:
		fwd_speed = lerpf(fwd_speed, 0.0, clampf(space_drag * delta, 0.0, 1.0))

	if strafing:
		var target_strafe := strafe_speed * net_strafe
		right_speed = move_toward(right_speed, target_strafe, strafe_acceleration * absf(net_strafe) * delta)
	else:
		right_speed = lerpf(right_speed, 0.0, clampf(8.5 * delta, 0.0, 1.0))

	vertical_vel = vertical_vel.lerp(Vector3.ZERO, clampf(8.5 * delta, 0.0, 1.0))
	velocity = (forward_dir * fwd_speed) + (right_dir * right_speed) + vertical_vel

	var pre_move_speed := velocity.length()

	move_and_slide()

	var speed_ratio := clampf(velocity.length() / maxf(max_speed, 1.0), 0.0, 1.0)
	var is_accel := thrusting and (speed_ratio > 0.55)

	if SFX.has_method("update_music_intensity"):
		SFX.update_music_intensity(speed_ratio, is_accel, delta)

	if str(GameData.get_level_data().get("room_shape", "cube")) != "sphere":
		var grid := get_tree().current_scene.get_node_or_null("GridFloor")
		var can_cross_breach := (
			is_instance_valid(grid)
			and grid.has_method("allows_breach_passage")
			and bool(grid.allows_breach_passage(global_position))
		)
		if not can_cross_breach:
			global_position.x = clampf(global_position.x, -132.0, 132.0)
			global_position.z = clampf(global_position.z, -132.0, 132.0)
			global_position.y = clampf(global_position.y, 4.0, 144.0)

	_hit_sound_timer = maxf(0.0, _hit_sound_timer - delta)
	if get_slide_collision_count() > 0:
		var col := get_slide_collision(0)
		var collider := col.get_collider()
		var hit_pos := col.get_position()

		if _hit_sound_timer <= 0.0:
			_hit_sound_timer = 0.22
			SFX.play("hull_hit", 0.0, 0.12)

		# Hurt the pillar on impact (shield ramming shatters it outright; normal hull deals impact damage)
		if collider is GridPillar:
			if _shield_timer > 0.0:
				_spawn_shield_discharge(hit_pos, col.get_normal())
				collider.take_missile_hit(hit_pos)
			else:
				var impact_dmg := 2.0 if pre_move_speed > 26.0 else 1.0
				collider.take_laser_hit(hit_pos, impact_dmg)

		velocity = velocity.bounce(col.get_normal()) * 0.55
		# Heavy collision damages hull integrity!
		if pre_move_speed > 18.0:
			take_damage(1)

	var speed := velocity.length()
	if thrusting:
		_idle_timer = 0.0
	else:
		_idle_timer += delta

	var engine_active := _idle_timer < 1.5
	SFX.update_engine(speed_ratio, thrusting and speed > max_speed * 0.85, engine_active and (_exhaust_cut_timer <= 0.0))

	_handle_weapons(delta)

	var combined_pitch := clampf(turn_velocity.x + mouse_turn_rate.x, -pitch_speed, pitch_speed)
	var combined_yaw := clampf(turn_velocity.y + mouse_turn_rate.y, -yaw_speed, yaw_speed)
	_visual_turn_vel.x = lerpf(_visual_turn_vel.x, combined_pitch, turn_inertia * delta)
	_visual_turn_vel.y = lerpf(_visual_turn_vel.y, combined_yaw, turn_inertia * delta)
	_visual_strafe = lerpf(_visual_strafe, _strafe_input, clampf(10.0 * delta, 0.0, 1.0))

	var target_bank := (_visual_turn_vel.y / yaw_speed) * 0.14 - (_visual_strafe * 0.26)
	ship_mesh.rotation.z = lerpf(ship_mesh.rotation.z, target_bank, 8.0 * delta)
	var target_mesh_pitch := FLIGHT_MESH_PITCH + (_visual_turn_vel.x / pitch_speed) * 0.12
	ship_mesh.rotation.x = lerpf(ship_mesh.rotation.x, target_mesh_pitch, 8.0 * delta)

	_update_strafe_exhaust_visuals(forward_throttle, fwd_speed, right_speed)

	_update_turtle_swim_anim(delta, fwd_speed, _strafe_input)

	var sway_offset := Vector3((_visual_turn_vel.y / yaw_speed) * 0.25 + (_visual_strafe * 0.22), -(_visual_turn_vel.x / pitch_speed) * 0.18, 0.0)
	camera.position = camera.position.lerp(_base_cam_pos + sway_offset, 6.0 * delta)
	camera.rotation.x = _base_cam_rot.x
	camera.rotation.y = _base_cam_rot.y
	camera.rotation.z = lerpf(camera.rotation.z, _base_cam_rot.z - (_visual_turn_vel.y / yaw_speed) * 0.04, 6.0 * delta)

	var safe_base_fov := clampf(_base_cam_fov, 40.0, 110.0)
	var speed_t := clampf(velocity.length() / maxf(max_speed, 1.0), 0.0, 1.2)
	var target_fov := safe_base_fov + (speed_t * 14.0)
	camera.fov = clampf(lerpf(camera.fov, target_fov, 6.0 * delta), 30.0, 120.0)

	if is_instance_valid(_exhaust_mat):
		var constant_fire := Color(1.0, 0.55, 0.1)
		_exhaust_mat.albedo_color = constant_fire
		_exhaust_mat.emission = constant_fire
		_exhaust_mat.emission_energy_multiplier = 3.8

		var thruster_light := get_node_or_null("player_ship/OmniLight3D") as OmniLight3D
		if is_instance_valid(thruster_light):
			thruster_light.light_color = constant_fire
			thruster_light.light_energy = 2.6



func play_level_intro() -> void:
	_intro_timer = 1.65
	_intro_turn_start = -1.0
	SFX.play("ship_intro", -14.0, 0.02)
	if is_instance_valid(ship_mesh):
		ship_mesh.visible = true
		ship_mesh.position = _base_cam_pos + Vector3(0.0, -4.5, 16.0)
		ship_mesh.quaternion = _intro_start_rotation


func _unhandled_input(event: InputEvent) -> void:
	if _victory_cinematic:
		return
	if event is InputEventMouseMotion:
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and _intro_timer <= 0.0 and not get_tree().paused:
			_mouse_look_delta += event.relative
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if OS.has_feature("release"):
			return

		if event.keycode == KEY_G:
			god_mode = not god_mode
			if god_mode:
				_activate_god_mode_loadout()
			SFX.play("lock_on", -2.0, 0.0)
			if is_instance_valid(_hud) and _hud.has_method("show_banner"):
				_hud.show_banner(
					"DEBUG: GOD MODE ON" if god_mode else "DEBUG: GOD MODE OFF",
					Color(1.0, 0.85, 0.2)
				)
		elif event.keycode == KEY_O:
			_spawn_bonus_showcase()
			get_viewport().set_input_as_handled()


func enter_victory_free_flight() -> void:
	_victory_weapons_locked = true
	_locked_target = null
	_aim_candidate = null
	if is_instance_valid(_reticle_root):
		_reticle_root.visible = false


func enter_victory_cinematic() -> void:
	if _victory_cinematic:
		return
	_victory_cinematic = true
	_victory_profile_reached = false
	_victory_sway_time = 0.0
	velocity = Vector3.ZERO
	turn_velocity = Vector3.ZERO
	_mouse_look_delta = Vector2.ZERO
	collision_layer = 0
	collision_mask = 0
	if is_instance_valid(exhaust):
		exhaust.visible = true
	if is_instance_valid(_reticle_root):
		_reticle_root.visible = false
	if is_instance_valid(_shield_visual):
		_shield_visual.visible = false
	for bolt in _bolts:
		var bolt_node := bolt.get("node") as Node
		if is_instance_valid(bolt_node):
			bolt_node.queue_free()
	_bolts.clear()
	SFX.stop_engine()


func start_victory_showcase_flight(approach_duration: float = 2.4, idle_duration: float = 1.0) -> void:
	enter_victory_cinematic()
	if not is_instance_valid(ship_mesh):
		return
	_victory_profile_reached = false

	# Fly avionically into Euler (12.2, 220, -12.2) lower in the screen
	var target_rotation := Vector3(deg_to_rad(12.2), deg_to_rad(220.0), deg_to_rad(-12.2))
	var target_position := _base_cam_pos + Vector3(-0.6, -1.55, -7.2)

	# Mid-turn avionic bank roll before settling cleanly onto Z = -12.2 deg
	var bank_z := deg_to_rad(-36.0)
	var half_dur := approach_duration * 0.5

	# AUDIO CUE: automated showcase approach and avionic turn begin.
	var tween := create_tween().set_parallel(true)
	tween.tween_property(ship_mesh, "position", target_position, approach_duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(ship_mesh, "rotation:x", target_rotation.x, approach_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(ship_mesh, "rotation:y", target_rotation.y, approach_duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var roll_tw := create_tween()
	roll_tw.tween_property(ship_mesh, "rotation:z", bank_z, half_dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	roll_tw.tween_property(ship_mesh, "rotation:z", target_rotation.z, half_dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	await tween.finished
	if not is_instance_valid(self) or not _victory_cinematic:
		return
	_victory_rest_rotation = target_rotation
	_victory_sway_time = 0.0
	_victory_profile_reached = true
	# AUDIO CUE: ship reaches its camera pose and begins the idle hold.
	if idle_duration > 0.0:
		await get_tree().create_timer(idle_duration).timeout


func start_victory_escape_boost(duration: float = 2.6) -> void:
	if not is_instance_valid(ship_mesh):
		return
	_victory_profile_reached = false
	_victory_escape_active = true
	_victory_ship_was_on_screen = false
	_victory_ship_left_emitted = false

	# AUDIO CUE: escape boost ignition.
	if is_instance_valid(exhaust):
		exhaust.visible = true

	SFX.play("ship_intro", -4.0, 0.05)

	# Swing nose across from Y=220 deg to Y=142 deg (top-right +X, +Y, toward camera +Z)
	# and drive position directly along -ship_mesh.basis.z every frame so it flies 100% nose-first!
	var climb_rot := Vector3(deg_to_rad(24.0), deg_to_rad(142.0), deg_to_rad(-32.0))

	var rot_tw := create_tween()
	rot_tw.tween_property(ship_mesh, "rotation", climb_rot, duration * 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	var boost_tw := create_tween()
	boost_tw.tween_method(func(t: float) -> void:
		if not is_instance_valid(ship_mesh):
			return
		var dt := get_physics_process_delta_time()
		var speed := lerpf(4.0, 58.0, t * t)
		var nose_forward := -ship_mesh.basis.z.normalized()
		ship_mesh.position += nose_forward * speed * dt
	, 0.0, 1.0, duration)


func _update_victory_escape_visibility() -> void:
	if not _victory_escape_active or _victory_ship_left_emitted:
		return
	if not is_instance_valid(camera) or not is_instance_valid(ship_mesh):
		return
	var behind_camera := camera.is_position_behind(ship_mesh.global_position)
	var on_screen := false
	if not behind_camera:
		var screen_position := camera.unproject_position(ship_mesh.global_position)
		var screen_rect := Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).grow(96.0)
		on_screen = screen_rect.has_point(screen_position)
	if on_screen:
		_victory_ship_was_on_screen = true
	elif _victory_ship_was_on_screen:
		_victory_ship_left_emitted = true
		_victory_escape_active = false
		# AUDIO CUE: escaping ship has fully left the camera view.
		victory_ship_left_screen.emit()


func victory_turn_to_profile(duration: float) -> void:
	if not _victory_cinematic or not is_instance_valid(ship_mesh):
		return
	var target_rotation := ship_mesh.rotation
	target_rotation.x = deg_to_rad(-20.0)
	target_rotation.y = deg_to_rad(220.0)
	target_rotation.z = 0.0
	var target_position := _base_mesh_pos + Vector3(0.0, 2.0, 0.0)
	var tween := create_tween().set_parallel(true)
	tween.tween_property(ship_mesh, "rotation", target_rotation, duration).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(ship_mesh, "position", target_position, duration).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_IN_OUT)
	tween.finished.connect(func() -> void:
		_victory_rest_rotation = target_rotation
		_victory_sway_time = 0.0
		_victory_profile_reached = true
	)


func _activate_god_mode_loadout() -> void:
	grant_weapon_bonus("laser", false)
	_laser_heat = 0.0
	_laser_overheated = false
	_update_laser_hand_heat()
	if is_instance_valid(_hud) and _hud.has_method("update_laser_heat"):
		_hud.update_laser_heat(_laser_heat, _laser_overheated)

	for child in get_children():
		if child.has_method("fill_all_magazines"):
			child.fill_all_magazines()
			break

	var turret_node := get_node_or_null("player_ship/turret")
	if is_instance_valid(turret_node) and turret_node.has_method("reload_turret"):
		turret_node.reload_turret()

	var blast_was_locked := not ("blast" in GameData.unlocked_weapons)
	if blast_was_locked:
		GameData.unlocked_weapons.append("blast")
	GameData.blast_charges = blast_capacity
	if is_instance_valid(_hud) and _hud.has_method("update_blast_magazine"):
		_hud.update_blast_magazine(GameData.blast_charges, blast_capacity, blast_was_locked)


func _build_reticle() -> void:
	_reticle_root = Node3D.new()
	_reticle_root.position = Vector3(0.0, 0.0, -14.0)
	_reticle_root.scale = Vector3.ONE
	_reticle_root.visible = "laser" in GameData.unlocked_weapons
	camera.add_child(_reticle_root)

	_reticle_mat = StandardMaterial3D.new()
	_reticle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_reticle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_reticle_mat.albedo_color = Color(0.15, 1.0, 0.45, 0.78)
	_reticle_mat.no_depth_test = true
	_reticle_mat.render_priority = 20

	# Sleek outer ring + fine cardinal ticks + pinpoint center pip
	_make_reticle_ring(0.23, 0.265, 0.0)

	var tick_positions := [
		Vector3(0.0, 0.34, 0.0),
		Vector3(0.0, -0.34, 0.0),
		Vector3(-0.34, 0.0, 0.0),
		Vector3(0.34, 0.0, 0.0)
	]
	for i in range(tick_positions.size()):
		var tick := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.028, 0.11, 0.01) if i < 2 else Vector3(0.11, 0.028, 0.01)
		box.material = _reticle_mat
		tick.mesh = box
		tick.position = tick_positions[i]
		_reticle_root.add_child(tick)

	_make_reticle_ring(0.001, 0.032, -0.15)


func _make_reticle_ring(inner_r: float, outer_r: float, z_dist: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = inner_r
	torus.outer_radius = outer_r
	torus.rings = 24
	torus.ring_segments = 8
	torus.material = _reticle_mat
	mi.mesh = torus
	mi.rotation_degrees.x = 90.0
	mi.position = Vector3(0.0, 0.0, z_dist)
	_reticle_root.add_child(mi)
	return mi


func _update_reticle(delta: float) -> void:
	var has_laser := "laser" in GameData.unlocked_weapons
	_reticle_root.visible = has_laser
	if not has_laser:
		_aim_candidate = null
		_locked_target = null
		_lock_was_pressed = Input.is_action_pressed("target_lock") or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
		return

	var cam_pos := camera.global_position
	var cam_fwd := -camera.global_transform.basis.z
	_aim_candidate = null
	var best_angle := deg_to_rad(10.0)
	var prev_target := _locked_target

	for node in get_tree().get_nodes_in_group("target"):
		if not is_instance_valid(node) or not (node is Area3D):
			continue
		var target_area := node as Area3D
		var to_target := target_area.global_position - cam_pos
		var dist := to_target.length()
		if dist > 4.0 and dist < 260.0:
			var angle := cam_fwd.angle_to(to_target / dist)
			if angle < best_angle:
				best_angle = angle
				_aim_candidate = target_area

	var lock_pressed := Input.is_action_pressed("target_lock") or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)
	if has_homing_missiles():
		if lock_pressed and not _lock_was_pressed:
			if _aim_candidate != null:
				_locked_target = _aim_candidate
			else:
				_locked_target = null
		_lock_was_pressed = lock_pressed
	else:
		if lock_pressed and not _lock_was_pressed:
			SFX.play("dry_fire", -2.0, 0.0)
		_locked_target = null
		_lock_was_pressed = lock_pressed

	if not is_instance_valid(_locked_target) or not _locked_target.is_in_group("target"):
		_locked_target = null

	# Play lock chirp + "$w locked" voice once when acquiring a new target
	if _locked_target != prev_target and is_instance_valid(_locked_target):
		SFX.play("lock_on", -5.0, 0.0)
		var e_name := str(_locked_target.get("enemy_name"))
		if not e_name.is_empty():
			SFX.announce_enemy_locked(e_name)

	var active_target := _aim_candidate if is_instance_valid(_aim_candidate) else _locked_target
	var has_target := is_instance_valid(active_target)

	# Color reflects weapon state: cool mint-green -> warm amber as heat rises -> crisp target crimson -> dim grey on overheat
	var target_col := Color(0.45, 0.45, 0.5, 0.65)
	if not _laser_overheated:
		var ready_col := Color(0.15, 1.0, 0.45, 0.78).lerp(Color(1.0, 0.62, 0.12, 0.88), pow(_laser_heat, 1.5))
		target_col = Color(1.0, 0.16, 0.22, 0.95) if has_target else ready_col

	_reticle_mat.albedo_color = _reticle_mat.albedo_color.lerp(target_col, 18.0 * delta)
	# Tightens in on target lock instead of ballooning up
	var target_scale := 0.84 if has_target else 1.0
	_reticle_root.scale = _reticle_root.scale.lerp(Vector3.ONE * target_scale, 16.0 * delta)
	var target_rot_z := deg_to_rad(45.0) if has_target else 0.0
	_reticle_root.rotation.z = lerpf(_reticle_root.rotation.z, target_rot_z, 16.0 * delta)


func _handle_weapons(delta: float) -> void:
	if _victory_weapons_locked:
		_laser_was_pressed = false
		_lock_was_pressed = false
		_blast_was_pressed = false
		return
	_fire_timer = maxf(0.0, _fire_timer - delta)
	var firing := Input.is_action_pressed("fire_laser") or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var has_laser := "laser" in GameData.unlocked_weapons

	_update_reticle(delta)

	# Nova Blast Smart-Bomb Trigger
	var blast_pressed := Input.is_action_pressed("nova_blast")
	if blast_pressed and not _blast_was_pressed:
		if not has_laser:
			SFX.play("dry_fire", -2.0, 0.0)
		elif GameData.blast_charges > 0:
			GameData.blast_charges -= 1
			if is_instance_valid(_hud) and _hud.has_method("update_blast_magazine"):
				_hud.update_blast_magazine(GameData.blast_charges, blast_capacity, false)
			SFX.play("blast_boom", 3.5, 0.04)
			trigger_nova_blast()
		else:
			SFX.play("dry_fire", -2.0, 0.0)
	_blast_was_pressed = blast_pressed

	var previous_heat := _laser_heat
	var active_cool := laser_overheat_cool_rate if _laser_overheated else laser_cool_rate
	_laser_heat = maxf(0.0, _laser_heat - active_cool * delta)
	if _laser_overheated and _laser_heat <= 0.0:
		_laser_overheated = false

	if is_instance_valid(_hud) and _hud.has_method("update_laser_heat"):
		_hud.update_laser_heat(_laser_heat, _laser_overheated)

	_overheat_click_timer = maxf(0.0, _overheat_click_timer - delta)
	if firing and not has_laser:
		if not _laser_was_pressed:
			SFX.play("dry_fire", -2.0, 0.0)
	elif firing and _laser_overheated:
		if not _laser_was_pressed or _overheat_click_timer <= 0.0:
			SFX.play("dry_fire", -1.0, 0.0)
			_overheat_click_timer = 0.26
	_laser_was_pressed = firing

	if firing and _fire_timer <= 0.0 and not _laser_overheated and has_laser:
		_fire_timer = laser_fire_cooldown
		var left_laser_operational := not (_hull_damage_stage >= 3 and _wounded_side < 0)
		var right_laser_operational := not (_hull_damage_stage >= 3 and _wounded_side > 0)
		if left_laser_operational:
			_spawn_laser_bolt(left_gun.global_position)
			_flash_gun_muzzle(left_gun)
		if right_laser_operational:
			_spawn_laser_bolt(right_gun.global_position)
			_flash_gun_muzzle(right_gun)
		SFX.play("laser", -6.0, 0.1)

		_laser_heat += laser_heat_per_shot
		if _laser_heat >= 1.0:
			_laser_heat = 1.0
			_laser_overheated = true

	if _laser_heat != previous_heat:
		_update_laser_hand_heat()

	var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")

	for i in range(_bolts.size() - 1, -1, -1):
		var b: Dictionary = _bolts.get(i)
		if not is_instance_valid(b.get("node")):
			_bolts.remove_at(i)
			continue
		var node: Node3D = b.get("node")
		var old_pos: Vector3 = node.global_position
		var vel: Vector3 = b.get("vel")
		var new_pos: Vector3 = old_pos + vel * delta
		node.global_position = new_pos
		var bolt_dir := vel.normalized() if vel.length_squared() > 0.01 else -camera.global_transform.basis.z.normalized()
		var half_length := laser_core_size.z * 0.5
		var hit_segment_start: Vector3 = b.get("hit_segment_rear", old_pos - bolt_dir * half_length)
		var hit_segment_end := new_pos + bolt_dir * half_length
		b["hit_segment_rear"] = new_pos - bolt_dir * half_length
		b["life"] -= delta

		# 0. Check active Bonus bubbles (shooting pops & collects them)
		var hit_bonus := false
		for bonus_node in get_tree().get_nodes_in_group("bonus"):
			if is_instance_valid(bonus_node) and bonus_node is Node3D:
				var b_pos := (bonus_node as Node3D).global_position
				var r: float = bonus_node.get("hit_radius") if bonus_node.get("hit_radius") != null else 14.0
				var closest_b := Geometry3D.get_closest_point_to_segment(b_pos, hit_segment_start, hit_segment_end)
				if closest_b.distance_to(b_pos) <= r:
					_spawn_big_impact_flare(closest_b, Color(0.25, 1.0, 0.78, 1.0))
					if bonus_node.has_method("collect"):
						bonus_node.collect()
					hit_bonus = true
					break
		if hit_bonus:
			node.queue_free()
			_bolts.remove_at(i)
			continue

		# 1. Check enemy / target hits
		var hit_target: Area3D = null
		var hit_pos: Vector3 = new_pos
		for t in get_tree().get_nodes_in_group("target"):
			if not is_instance_valid(t) or not (t is Area3D):
				continue
			var target_area := t as Area3D
			var closest := Geometry3D.get_closest_point_to_segment(target_area.global_position, hit_segment_start, hit_segment_end)
			var hit_radius := laser_enemy_hit_radius if target_area.is_in_group("enemy_drone") else 4.8
			if target_area.has_method("get_hit_radius"):
				hit_radius = float(target_area.call("get_hit_radius"))
			if target_area.is_in_group("enemy_drone") and target_area.has_method("get_hitbox_scale"):
				hit_radius *= float(target_area.call("get_hitbox_scale"))
			if closest.distance_to(target_area.global_position) <= hit_radius:
				hit_pos = closest
				hit_target = target_area
				break

		if hit_target != null:
			_spawn_big_impact_flare(hit_pos, Color(0.3, 2.8, 3.0, 1.0))
			if hit_target.has_method("register_hit"):
				hit_target.register_hit(global_position, laser_damage)
			else:
				if spawner and spawner.has_method("destroy_target"):
					spawner.destroy_target(hit_target)
				else:
					hit_target.queue_free()
				if is_instance_valid(_hud):
					_hud.add_score(100)
			node.queue_free()
			_bolts.remove_at(i)
			continue

		# 2. Check active GridPillars
		var hit_pillar: Node = null
		var pillar_hit_pos: Vector3 = new_pos
		for p in get_tree().get_nodes_in_group("pillar"):
			if is_instance_valid(p) and p.has_method("check_segment_hit"):
				var res = p.check_segment_hit(hit_segment_start, hit_segment_end)
				if res != null:
					hit_pillar = p
					pillar_hit_pos = res
					break

		if hit_pillar != null:
			_spawn_big_impact_flare(pillar_hit_pos, Color(3.0, 3.0, 3.0, 1.0))
			var pillar_dmg := 0.5 if _hull_damage_stage >= 3 else 1.0
			hit_pillar.take_laser_hit(pillar_hit_pos, pillar_dmg)
			node.queue_free()
			_bolts.remove_at(i)
			continue

		# 3. Check RoomTunnel / Arena Walls / Floor / Ceiling (plus Sphere Shell on Sector 05)
		var space_state := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(hit_segment_start, hit_segment_end)
		query.exclude = Array([get_rid()], TYPE_RID, "", null)
		query.collide_with_bodies = true
		var ray_hit := space_state.intersect_ray(query)
		if not ray_hit.is_empty():
			var wall_pos: Vector3 = ray_hit.get("position")
			_spawn_big_impact_flare(wall_pos, Color(1.0, 0.3, 0.7, 1.0))
			node.queue_free()
			_bolts.remove_at(i)
			continue

		if str(GameData.get_level_data().get("room_shape", "cube")) == "sphere" and hit_segment_end.length() >= 155.0:
			_spawn_big_impact_flare(hit_segment_end.normalized() * 155.0, Color(1.0, 0.18, 0.65, 1.0))
			node.queue_free()
			_bolts.remove_at(i)
			continue

		if b["life"] <= 0.0:
			node.queue_free()
			_bolts.remove_at(i)


func _init_laser_bolt_resources() -> void:
	_laser_core_material = StandardMaterial3D.new()
	_laser_core_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_laser_core_material.albedo_color = laser_core_color
	_laser_core_material.emission_enabled = true
	_laser_core_material.emission = Color(1.0, 0.42, 0.92)
	_laser_core_material.emission_energy_multiplier = 4.0

	_laser_glow_material = StandardMaterial3D.new()
	_laser_glow_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_laser_glow_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_laser_glow_material.albedo_color = laser_glow_color
	_laser_glow_material.emission_enabled = true
	_laser_glow_material.emission = Color(1.0, 0.08, 0.58)
	_laser_glow_material.emission_energy_multiplier = 2.2

	_laser_core_mesh = BoxMesh.new()
	_laser_core_mesh.size = laser_core_size
	_laser_core_mesh.material = _laser_core_material
	_laser_glow_mesh = BoxMesh.new()
	_laser_glow_mesh.size = laser_glow_size
	_laser_glow_mesh.material = _laser_glow_material


func _spawn_laser_bolt(muzzle_pos: Vector3) -> void:
	var root := Node3D.new()
	var core_mi := MeshInstance3D.new()
	core_mi.mesh = _laser_core_mesh
	root.add_child(core_mi)
	var glow_mi := MeshInstance3D.new()
	glow_mi.mesh = _laser_glow_mesh
	root.add_child(glow_mi)

	get_tree().current_scene.add_child(root)

	# Match the camera/reticle sightline direction while starting cleanly at each wing gun marker
	var shoot_dir := -camera.global_transform.basis.z.normalized()
	root.global_position = muzzle_pos + (shoot_dir * (laser_core_size.z * 0.5))
	root.look_at(root.global_position + shoot_dir, camera.global_transform.basis.y)

	var bolt_vel := (shoot_dir * laser_speed) + (velocity * 0.25)
	_bolts.append({
		"node": root,
		"vel": bolt_vel,
		"life": laser_lifetime,
		"hit_segment_rear": muzzle_pos,
	})


func _spawn_big_impact_flare(pos: Vector3, flare_col: Color) -> void:
	# Big unmistakable 4.5-meter glowing flash sphere + sparks on impact!
	_spawn_hit_sparks(pos)
	var flare := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 2.4
	sph.height = 4.8
	sph.radial_segments = 10
	sph.rings = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = flare_col
	sph.material = mat
	flare.mesh = sph
	get_tree().current_scene.add_child(flare)
	flare.global_position = pos

	var tw := flare.create_tween().set_parallel(true)
	tw.tween_property(flare, "scale", Vector3.ONE * 2.2, 0.16)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.16)
	tw.chain().tween_callback(flare.queue_free)


func get_locked_target() -> Area3D:
	if not has_homing_missiles():
		return null
	return _locked_target

func take_damage(amount: int = 1, hit_pos: Vector3 = Vector3.INF) -> void:
	if _victory_cinematic or god_mode or _is_dead or _invuln_timer > 0.0 or _shield_timer > 0.0:
		return

	_play_hit_feedback(hit_pos)

	hull -= amount
	_invuln_timer = 1.6
	SFX.play("hull_hit", 2.0, 0.05)

	if hull <= 0:
		lives -= 1
		if lives > 0:
			hull = max_hull
		else:
			hull = 0

	_update_hull_damage_state()

	if is_instance_valid(_hud):
		_hud.update_lives(lives)
		if _hud.has_method("update_hull"):
			_hud.update_hull(hull, max_hull)
		_hud.trigger_flash(Color(1.0, 0.15, 0.25, 0.55))

	if lives <= 0:
		_die()

	GameData.saved_lives = lives
	GameData.saved_hull = hull


func _init_hull_damage_smoke() -> void:
	_wound_left_smoke = _create_damage_smoke(wound_left)
	_wound_right_smoke = _create_damage_smoke(wound_right)
	_left_gun_smoke = _create_damage_smoke(left_gun)
	_right_gun_smoke = _create_damage_smoke(right_gun)


func _create_damage_smoke(marker: Marker3D) -> GPUParticles3D:
	var smoke := GPUParticles3D.new()
	smoke.emitting = false
	smoke.amount = 12
	smoke.lifetime = 1.15
	smoke.local_coords = false
	smoke.visibility_aabb = AABB(Vector3(-12.0, -12.0, -12.0), Vector3(24.0, 24.0, 24.0))

	var process_mat := ParticleProcessMaterial.new()
	process_mat.direction = Vector3(0.0, 1.0, 0.25)
	process_mat.spread = 38.0
	process_mat.initial_velocity_min = 0.8
	process_mat.initial_velocity_max = 1.8
	process_mat.gravity = Vector3(0.0, 1.1, 0.0)
	process_mat.scale_min = 0.18
	process_mat.scale_max = 0.42
	process_mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process_mat.emission_sphere_radius = 0.12
	var smoke_gradient := Gradient.new()
	smoke_gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	smoke_gradient.colors = PackedColorArray([
		Color(0.92, 0.95, 1.0, 0.42),
		Color(0.72, 0.78, 0.84, 0.24),
		Color(0.62, 0.68, 0.74, 0.0),
	])
	var smoke_ramp := GradientTexture1D.new()
	smoke_ramp.gradient = smoke_gradient
	process_mat.color_ramp = smoke_ramp
	smoke.process_material = process_mat

	var puff_mesh := SphereMesh.new()
	puff_mesh.radius = 0.22
	puff_mesh.height = 0.44
	puff_mesh.radial_segments = 6
	puff_mesh.rings = 3
	var puff_mat := StandardMaterial3D.new()
	puff_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	puff_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	puff_mat.vertex_color_use_as_albedo = true
	puff_mat.albedo_color = Color.WHITE
	puff_mesh.material = puff_mat
	smoke.draw_pass_1 = puff_mesh
	marker.add_child(smoke)
	return smoke


func _set_damage_smoke_strength(smoke: GPUParticles3D, strength: int) -> void:
	if not is_instance_valid(smoke):
		return
	if strength <= 0:
		smoke.emitting = false
		return
	var process_mat := smoke.process_material as ParticleProcessMaterial
	if strength == 1:
		smoke.amount = 12
		smoke.lifetime = 1.15
		process_mat.initial_velocity_min = 0.8
		process_mat.initial_velocity_max = 1.8
		process_mat.scale_min = 0.18
		process_mat.scale_max = 0.42
	else:
		smoke.amount = 34
		smoke.lifetime = 1.75
		process_mat.initial_velocity_min = 1.0
		process_mat.initial_velocity_max = 2.8
		process_mat.scale_min = 0.32
		process_mat.scale_max = 0.78
	smoke.emitting = true


func _update_hull_damage_state() -> void:
	var next_stage := 0
	if hull < max_hull:
		var damage_span := maxi(max_hull - 1, 1)
		var missing_hull := clampi(max_hull - hull, 1, damage_span)
		next_stage = clampi(int(ceil(float(missing_hull) * 3.0 / float(damage_span))), 1, 3)
		if _wounded_side == 0:
			_wounded_side = -1 if randi() % 2 == 0 else 1

	_hull_damage_stage = next_stage
	_set_damage_smoke_strength(_wound_left_smoke, 0)
	_set_damage_smoke_strength(_wound_right_smoke, 0)
	_set_damage_smoke_strength(_left_gun_smoke, 0)
	_set_damage_smoke_strength(_right_gun_smoke, 0)

	if next_stage == 0:
		_wounded_side = 0
		return

	var primary_wound := _wound_left_smoke if _wounded_side < 0 else _wound_right_smoke
	var secondary_wound := _wound_right_smoke if _wounded_side < 0 else _wound_left_smoke
	var wounded_gun := _left_gun_smoke if _wounded_side < 0 else _right_gun_smoke
	if next_stage == 1:
		_set_damage_smoke_strength(primary_wound, 1)
	elif next_stage == 2:
		_set_damage_smoke_strength(primary_wound, 2)
		_set_damage_smoke_strength(secondary_wound, 1)
		_set_damage_smoke_strength(wounded_gun, 1)
	else:
		_set_damage_smoke_strength(primary_wound, 2)
		_set_damage_smoke_strength(secondary_wound, 2)
		_set_damage_smoke_strength(wounded_gun, 2)


func _init_hit_burst() -> void:
	_hit_burst = GPUParticles3D.new()
	_hit_burst.one_shot = true
	_hit_burst.explosiveness = 0.96
	_hit_burst.amount = 48
	_hit_burst.lifetime = 0.55
	_hit_burst.local_coords = false
	_hit_burst.emitting = false

	var p_mat := ParticleProcessMaterial.new()
	p_mat.direction = Vector3(0.0, 0.0, 1.0)
	p_mat.spread = 155.0
	p_mat.initial_velocity_min = 14.0
	p_mat.initial_velocity_max = 32.0
	p_mat.damping_min = 18.0
	p_mat.damping_max = 28.0
	p_mat.gravity = Vector3.ZERO
	p_mat.scale_min = 0.35
	p_mat.scale_max = 0.85

	var grad := Gradient.new()
	grad.set_color(0, Color(3.0, 2.6, 1.4, 1.0))
	grad.add_point(0.35, Color(2.4, 0.55, 0.1, 1.0))
	grad.set_color(1, Color(0.8, 0.1, 0.05, 0.0))
	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = grad
	p_mat.color_ramp = grad_tex
	_hit_burst.process_material = p_mat

	var draw_mesh := SphereMesh.new()
	draw_mesh.radius = 0.28
	draw_mesh.height = 0.56
	draw_mesh.radial_segments = 6
	draw_mesh.rings = 3
	var draw_mat := StandardMaterial3D.new()
	draw_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	draw_mat.vertex_color_use_as_albedo = true
	draw_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	draw_mesh.material = draw_mat
	_hit_burst.draw_pass_1 = draw_mesh

	get_tree().current_scene.call_deferred("add_child", _hit_burst)

func _die() -> void:
	_is_dead = true
	_set_damage_smoke_strength(_wound_left_smoke, 0)
	_set_damage_smoke_strength(_wound_right_smoke, 0)
	_set_damage_smoke_strength(_left_gun_smoke, 0)
	_set_damage_smoke_strength(_right_gun_smoke, 0)
	ship_mesh.visible = false
	if is_instance_valid(exhaust):
		exhaust.visible = false
	SFX.stop_engine()
	SFX.play("explosion", 3.0, 0.05)

	if is_instance_valid(_hud):
		_hud.trigger_flash(Color(1.0, 0.3, 0.1, 0.85))

	# Spawn dramatic multi-burst fireball explosion at the ship's position
	var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
	for burst in range(4):
		if spawner and spawner.has_method("_spawn_explosion"):
			var offset := Vector3(randf_range(-2.2, 2.2), randf_range(-1.5, 1.5), randf_range(-2.2, 2.2))
			spawner._spawn_explosion(global_position + offset, Color(1.0, 0.35, 0.1))
		await get_tree().create_timer(0.18).timeout

	if is_instance_valid(_hud):
		_hud.show_game_over()

func trigger_collapse_death() -> void:
	if _is_dead:
		return
	god_mode = false
	_is_dead = true
	lives = 0
	velocity = Vector3.ZERO
	if is_instance_valid(_hud):
		_hud.update_lives(0)

	SFX.stop_engine()
	SFX.play("critical", 3.0, 0.0)

	# Create an unshaded override material on the ship mesh to heat it from crimson -> white-hot
	var heat_mat := StandardMaterial3D.new()
	heat_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	heat_mat.albedo_color = Color(0.9, 0.08, 0.08, 1.0)
	if is_instance_valid(ship_mesh):
		_apply_heat_material_recursive(ship_mesh, heat_mat)

	var base_mesh_pos := ship_mesh.position if is_instance_valid(ship_mesh) else Vector3.ZERO
	var base_cam_pos := camera.position if is_instance_valid(camera) else Vector3.ZERO

	# 3.0s buildup: ship stays locked in place, trembles faster, heats red -> white-hot
	var elapsed := 0.0
	var duration := 3.0
	while elapsed < duration and is_instance_valid(self):
		var dt := get_process_delta_time()
		elapsed += dt
		var t := clampf(elapsed / duration, 0.0, 1.0)

		# Color progression: Deep Red (0.0) -> Bright Red-Orange (0.55) -> Blinding White-Hot (1.0)
		if t < 0.55:
			var st := t / 0.55
			heat_mat.albedo_color = Color(0.85, 0.05, 0.05).lerp(Color(2.4, 0.35, 0.08), st)
		else:
			var st := (t - 0.55) / 0.45
			heat_mat.albedo_color = Color(2.4, 0.35, 0.08).lerp(Color(4.5, 4.5, 4.5), st)

		# Escalating high-frequency hull tremble + subtle camera tremor
		var shake_amp := lerpf(0.03, 0.38, pow(t, 1.6))
		if is_instance_valid(ship_mesh):
			ship_mesh.position = base_mesh_pos + Vector3(
				randf_range(-shake_amp, shake_amp),
				randf_range(-shake_amp, shake_amp),
				randf_range(-shake_amp, shake_amp)
			)
		if is_instance_valid(camera):
			var cam_amp := shake_amp * 1.6
			camera.position = base_cam_pos + Vector3(
				randf_range(-cam_amp, cam_amp),
				randf_range(-cam_amp, cam_amp),
				0.0
			)
		await get_tree().process_frame

	if not is_instance_valid(self):
		return

	# Final Metallic Explosion + Violent Screen Shake + White-Out Flash!
	SFX.play("pillar_slam", 6.0, 0.0)
	SFX.play("pillar_shatter", 5.0, 0.0)
	SFX.play("explosion", 5.0, 0.0)

	if is_instance_valid(ship_mesh):
		ship_mesh.visible = false
	if is_instance_valid(_hud) and _hud.has_method("flash_whiteout"):
		_hud.flash_whiteout(0.85)

	# Heavy impact camera jolt for 0.45s before level ends
	for s in range(10):
		if not is_instance_valid(camera):
			break
		var jolt := lerpf(1.4, 0.0, float(s) / 10.0)
		camera.position = base_cam_pos + Vector3(randf_range(-jolt, jolt), randf_range(-jolt, jolt), 0.0)
		await get_tree().create_timer(0.045).timeout

	if is_instance_valid(camera):
		camera.position = base_cam_pos


func _update_strafe_exhaust_visuals(forward_throttle: float, fwd_speed: float, right_speed: float) -> void:
	var strafe_right_speed := maxf(right_speed, 0.0)
	var strafe_left_speed := maxf(-right_speed, 0.0)

	# Strafing right (+X) fires the Left thruster; strafing left (-X) fires the Right thruster
	var left_active := (_strafe_input > 0.08) or (strafe_right_speed > 2.5)
	var right_active := (_strafe_input < -0.08) or (strafe_left_speed > 2.5)

	if is_instance_valid(exhaust_left):
		exhaust_left.visible = left_active
		exhaust_left.full_speed = maxf(strafe_speed, 1.0)
		exhaust_left.set_manual_thrust_speed(strafe_right_speed)
		exhaust_left.set_thruster_boost(0.25 if _strafe_input > 0.08 else 0.0)

	if is_instance_valid(exhaust_right):
		exhaust_right.visible = right_active
		exhaust_right.full_speed = maxf(strafe_speed, 1.0)
		exhaust_right.set_manual_thrust_speed(strafe_left_speed)
		exhaust_right.set_thruster_boost(0.25 if _strafe_input < -0.08 else 0.0)

	if is_instance_valid(exhaust_center):
		exhaust_center.full_speed = maxf(max_speed, 1.0)
		exhaust_center.set_manual_thrust_speed(maxf(fwd_speed, 0.0))
		exhaust_center.set_thruster_boost(0.2 if forward_throttle > 0.08 else 0.0)


func _apply_heat_material_recursive(node: Node, mat: Material) -> void:
	if node == exhaust:
		return
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_apply_heat_material_recursive(child, mat)


func _spawn_hit_sparks(pos: Vector3) -> void:
	var spark_root := Node3D.new()
	get_tree().current_scene.add_child(spark_root)
	spark_root.global_position = pos

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(2.5, 2.2, 0.5, 1.0)

	var box := BoxMesh.new()
	box.size = Vector3(0.16, 0.16, 0.55)
	box.material = mat

	var dirs: Array[Vector3] = []
	var shards: Array[MeshInstance3D] = []
	for i in range(8):
		var mi := MeshInstance3D.new()
		mi.mesh = box
		spark_root.add_child(mi)
		var dir := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized()
		if dir.length_squared() < 0.01:
			dir = Vector3.UP
		mi.look_at(pos + dir, Vector3.UP)
		dirs.append(dir * randf_range(18.0, 34.0))
		shards.append(mi)

	var tw := spark_root.create_tween()
	tw.tween_method(func(t: float) -> void:
		for i in range(shards.size()):
			if is_instance_valid(shards[i]):
				shards[i].position = dirs[i] * t
				shards[i].scale = Vector3.ONE * (1.0 - t)
	, 0.0, 0.25, 0.25)
	tw.tween_callback(spark_root.queue_free)


func _on_ship_area_entered(area: Area3D) -> void:
	if _is_dead or not is_instance_valid(area):
		return
	if area.is_in_group("player_laser") or area.is_in_group("player_missile"):
		return
	if area.is_in_group("enemies") or area.is_in_group("target") or area.is_in_group("exo"):
		if _shield_timer > 0.0:
			_apply_shield_impact_to_target(area)
			return
		take_damage(1)
		var push := (global_position - area.global_position).normalized()
		if push.length_squared() > 0.01:
			velocity = push * 6.5
		if area.has_method("register_hit"):
			area.register_hit(global_position, 1)
		else:
			var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
			if spawner and spawner.has_method("destroy_target"):
				spawner.destroy_target(area)


func _process_shield_ram_damage() -> void:
	var shield_radius := 4.6
	for node in get_tree().get_nodes_in_group("target"):
		if not is_instance_valid(node) or not (node is Area3D):
			continue
		var target_area := node as Area3D
		var target_r := 3.2
		if target_area.has_method("get_hit_radius"):
			target_r = float(target_area.call("get_hit_radius"))
		elif target_area.is_in_group("enemy_drone") and target_area.has_method("get_hitbox_scale"):
			target_r *= float(target_area.call("get_hitbox_scale"))
		if global_position.distance_to(target_area.global_position) <= shield_radius + target_r:
			_apply_shield_impact_to_target(target_area)


func _apply_shield_impact_to_target(target_area: Area3D) -> void:
	if not is_instance_valid(target_area) or target_area.is_queued_for_deletion():
		return
	var now_ms := Time.get_ticks_msec()
	var last_hit_ms := int(target_area.get_meta(&"shield_ram_ms", 0))
	if now_ms - last_hit_ms < 220:
		return
	target_area.set_meta(&"shield_ram_ms", now_ms)

	var to_target := target_area.global_position - global_position
	var dir := to_target.normalized() if to_target.length_squared() > 0.001 else -global_transform.basis.z.normalized()
	var contact_pos := global_position + dir * 2.6

	_spawn_shield_discharge(contact_pos, dir)
	SFX.play("hull_hit", 3.5, 0.12)

	# Heavy shield ram deals 4 damage (shatters Exos and light/medium enemies visibly)
	if target_area.has_method("register_hit"):
		target_area.register_hit(global_position, 4)
	else:
		var spawner := get_tree().current_scene.get_node_or_null("CourseSpawner")
		if spawner and spawner.has_method("destroy_target"):
			spawner.destroy_target(target_area)

	# Knock surviving heavy enemies (like Tanks) away from the shield
	if is_instance_valid(target_area) and not target_area.is_queued_for_deletion():
		var enemy_vel = target_area.get("_vel")
		if enemy_vel is Vector3:
			target_area.set("_vel", (enemy_vel as Vector3) + dir * 32.0)


func _spawn_shield_discharge(contact_pos: Vector3, normal_dir: Vector3) -> void:
	var root := get_tree().current_scene
	if root == null:
		return

	# 1. Flare the player's shield bubble bright white-mint on impact
	if is_instance_valid(_shield_visual):
		var bubble := _shield_visual.get_node_or_null("BubbleMesh") as MeshInstance3D
		if is_instance_valid(bubble) and bubble.material_override is StandardMaterial3D:
			var b_mat := bubble.material_override as StandardMaterial3D
			b_mat.albedo_color = Color(1.4, 2.2, 2.0, 0.72)
			var flare_tw := create_tween()
			flare_tw.tween_property(b_mat, "albedo_color", Color(0.18, 0.95, 1.0, 0.22), 0.18)

	# 2. Bright cyan-white shock flash + expanding ring at the point of impact
	var flash := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 1.6
	sph.height = 3.2
	var f_mat := StandardMaterial3D.new()
	f_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	f_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	f_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	f_mat.albedo_color = Color(1.6, 2.8, 2.5, 0.95)
	sph.material = f_mat
	flash.mesh = sph
	root.add_child(flash)
	flash.global_position = contact_pos

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.1
	torus.outer_radius = 1.45
	torus.rings = 24
	torus.ring_segments = 6
	var r_mat := StandardMaterial3D.new()
	r_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	r_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	r_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	r_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	r_mat.albedo_color = Color(0.5, 2.6, 2.2, 0.95)
	torus.material = r_mat
	ring.mesh = torus
	root.add_child(ring)
	ring.global_position = contact_pos
	var look_up := Vector3.UP if absf(normal_dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	ring.look_at(contact_pos + normal_dir, look_up)
	ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)

	var tw := flash.create_tween().set_parallel(true)
	tw.tween_property(flash, "scale", Vector3.ONE * 2.5, 0.18)
	tw.tween_property(f_mat, "albedo_color:a", 0.0, 0.18)
	tw.tween_property(ring, "scale", Vector3.ONE * 3.4, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(r_mat, "albedo_color:a", 0.0, 0.24)
	tw.chain().tween_callback(func() -> void:
		if is_instance_valid(flash):
			flash.queue_free()
		if is_instance_valid(ring):
			ring.queue_free()
	)

	# 3. Electric mint-cyan spark streaks bursting off the shield
	var sparks := GPUParticles3D.new()
	sparks.amount = 18
	sparks.lifetime = 0.28
	sparks.one_shot = true
	sparks.explosiveness = 0.95
	sparks.emitting = true

	var p_mat := ParticleProcessMaterial.new()
	p_mat.direction = normal_dir
	p_mat.spread = 70.0
	p_mat.initial_velocity_min = 16.0
	p_mat.initial_velocity_max = 34.0
	p_mat.gravity = Vector3.ZERO
	p_mat.color = Color(0.6, 2.5, 2.2, 1.0)
	sparks.process_material = p_mat

	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.14, 0.14, 0.65)
	var s_mat := StandardMaterial3D.new()
	s_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s_mat.albedo_color = Color(0.8, 2.8, 2.5, 1.0)
	spark_mesh.material = s_mat
	sparks.draw_pass_1 = spark_mesh

	root.add_child(sparks)
	sparks.global_position = contact_pos
	sparks.finished.connect(sparks.queue_free)


func _spawn_enemy_showcase() -> void:
	var enemy_scene: PackedScene = null
	if ResourceLoader.exists("res://scenes/enemy.tscn"):
		enemy_scene = load("res://scenes/enemy.tscn")
	elif ResourceLoader.exists("res://enemy.tscn"):
		enemy_scene = load("res://enemy.tscn")
	if enemy_scene == null:
		return

	var cam: Node3D = camera if is_instance_valid(camera) else self
	var fwd: Vector3 = -cam.global_transform.basis.z.normalized()
	var right: Vector3 = cam.global_transform.basis.x.normalized()
	var base_center: Vector3 = cam.global_position + fwd * 145.0

	for i in range(7):
		var e := enemy_scene.instantiate()
		e.set("debug_catalog_index", i)
		get_tree().current_scene.add_child(e)
		var offset_x := (float(i) - 3.0) * 38.0
		e.global_position = base_center + right * offset_x
		var model := e.get("_model_root") as Node
		if is_instance_valid(model) and "_hover_timer" in model:
			model.set("_hover_timer", 1.0)
	SFX.play("lock_on", -2.0, 0.0)


func _spawn_bonus_showcase() -> void:
	var cam: Node3D = camera if is_instance_valid(camera) else self
	var fwd: Vector3 = -cam.global_transform.basis.z.normalized()
	var right: Vector3 = cam.global_transform.basis.x.normalized()
	var base_center: Vector3 = cam.global_position + fwd * 110.0

	# var types := ["life", "repair", "missiles", "homing_missiles", "shield", "blast", "turret"]

	var types := ["missiles", "homing_missiles"]


	for i in range(types.size()):
		var b := Bonus.new()
		b.bonus_type = types[i]
		b.lifetime = 60.0
		var offset_x := (float(i) - 1.0) * 34.0
		b.position = base_center + right * offset_x
		get_tree().current_scene.add_child(b)
	SFX.play("lock_on", -2.0, 0.0)


func _play_hit_feedback(hit_pos: Vector3 = Vector3.INF) -> void:
	# 1. Brief bright flash across all 6 custom surfaces, then restore them cleanly
	var hit_mat := StandardMaterial3D.new()
	hit_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hit_mat.albedo_color = Color(2.8, 0.45, 0.25, 1.0)
	if is_instance_valid(ship_mesh):
		_apply_heat_material_recursive(ship_mesh, hit_mat)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(hit_mat, "albedo_color", Color(1.0, 1.0, 1.0, 1.0), 0.14)

	var spark_pos := hit_pos
	if not spark_pos.is_finite():
		spark_pos = global_position + (-global_transform.basis.z * 1.2) + Vector3(randf_range(-1.2, 1.2), randf_range(-0.4, 0.6), 0.0)
	_spawn_hull_sparks(spark_pos)

	# 2. Sharp hull jolt & roll knockback on ship_mesh
	if is_instance_valid(ship_mesh):
		var base_pos := ship_mesh.position
		var knock_dir := Vector3(
			randf_range(-0.65, 0.65),
			randf_range(-0.45, 0.45),
			randf_range(0.35, 0.75)
		)
		var roll_kick := deg_to_rad(randf_range(-24.0, 24.0))
		ship_mesh.position = base_pos + knock_dir
		ship_mesh.rotation.z += roll_kick
		tw.tween_property(ship_mesh, "position", base_pos, 0.22).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	# 3. Punchy camera shake
	if is_instance_valid(camera):
		var cam_base := camera.position
		for s in range(5):
			var amp := lerpf(0.75, 0.0, float(s) / 5.0)
			var offset := Vector3(randf_range(-amp, amp), randf_range(-amp, amp), 0.0)
			tw.tween_property(camera, "position", cam_base + offset, 0.04).set_delay(float(s) * 0.04)
		tw.tween_property(camera, "position", cam_base, 0.04).set_delay(0.20)

	await tw.finished
	if is_instance_valid(ship_mesh) and not _is_dead:
		_apply_heat_material_recursive(ship_mesh, null) # Restores your 6 custom Surface Material Overrides!


func _spawn_hull_sparks(impact_pos: Vector3) -> void:
	var sparks := CPUParticles3D.new()
	sparks.one_shot = true
	sparks.explosiveness = 0.95
	sparks.amount = 28
	sparks.lifetime = 0.42
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.45
	sparks.spread = 180.0
	sparks.initial_velocity_min = 14.0
	sparks.initial_velocity_max = 32.0
	sparks.gravity = Vector3(0.0, -9.8, 0.0)
	sparks.scale_amount_min = 0.8
	sparks.scale_amount_max = 1.6

	# Bright hot-gold -> orange-red metallic spark gradient
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.95, 0.7, 1.0))
	grad.add_point(0.45, Color(1.0, 0.55, 0.12, 1.0))
	grad.set_color(1, Color(1.0, 0.15, 0.05, 0.0))
	sparks.color_ramp = grad

	var quad := QuadMesh.new()
	quad.size = Vector2(0.28, 0.28)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	sparks.mesh = quad

	get_tree().current_scene.add_child(sparks)
	sparks.global_position = impact_pos
	sparks.emitting = true

	get_tree().create_timer(0.55).timeout.connect(func() -> void:
		if is_instance_valid(sparks):
			sparks.queue_free()
	)

func _update_laser_hand_heat() -> void:
	var hot_color := Color(2.6, 0.12, 0.06) if _laser_overheated else Color(1.6, 0.12, 0.06)
	var hot_emission := 4.5 if _laser_overheated else 2.8
	for hand in _laser_hand_materials:
		var cold: StandardMaterial3D = _laser_hand_materials[hand]
		hand.albedo_color = cold.albedo_color.lerp(hot_color, _laser_heat)
		hand.emission_enabled = cold.emission_enabled or _laser_heat > 0.0
		hand.emission = cold.emission if _laser_heat == 0.0 else Color(1.0, 0.12, 0.04)
		var idle_emission := cold.emission_energy_multiplier if cold.emission_enabled or _laser_heat == 0.0 else 0.0
		hand.emission_energy_multiplier = lerpf(idle_emission, hot_emission, pow(_laser_heat, 1.4))


func _flash_gun_muzzle(gun_marker: Marker3D) -> void:
	if not is_instance_valid(gun_marker):
		return
	var flash := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.24
	sph.height = 0.48
	sph.radial_segments = 8
	sph.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_color = Color(1.0, 0.45, 0.85, 0.95)
	sph.material = mat
	flash.mesh = sph
	gun_marker.add_child(flash)

	var tw := flash.create_tween().set_parallel(true)
	tw.tween_property(flash, "scale", Vector3.ONE * 2.2, 0.09)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.09)
	tw.chain().tween_callback(flash.queue_free)


func heal_hull(amount: int = 4) -> void:
	if _is_dead:
		return
	hull = mini(max_hull, hull + amount)
	_update_hull_damage_state()
	_laser_heat = 0.0
	_laser_overheated = false
	_update_laser_hand_heat()
	if is_instance_valid(_hud):
		if _hud.has_method("update_hull"):
			_hud.update_hull(hull, max_hull)
		if _hud.has_method("update_laser_heat"):
			_hud.update_laser_heat(_laser_heat, _laser_overheated)
		_hud.trigger_flash(Color(1.0, 0.72, 0.12, 0.3))
	GameData.saved_hull = hull


func add_life(amount: int = 1) -> void:
	if _is_dead:
		return
	lives += amount
	if is_instance_valid(_hud):
		if _hud.has_method("update_lives"):
			_hud.update_lives(lives)
		_hud.trigger_flash(Color(0.18, 1.0, 0.42, 0.35))
	GameData.saved_lives = lives

func has_homing_missiles() -> bool:
	for child in get_children():
		if child.has_method("reload_missiles"):
			return int(child.get("homing_missiles")) > 0
	return false


func _has_any_missiles() -> bool:
	for child in get_children():
		if child.has_method("reload_missiles"):
			var h_cnt := int(child.get("homing_missiles")) if child.get("homing_missiles") != null else 0
			var r_cnt := int(child.get("missiles")) if child.get("missiles") != null else (int(child.get("regular_missiles")) if child.get("regular_missiles") != null else 0)
			return (h_cnt + r_cnt) > 0
	return false


func _init_shield_visual() -> void:
	_shield_visual = Node3D.new()
	_shield_visual.visible = false
	add_child(_shield_visual)

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "BubbleMesh"
	var sphere := SphereMesh.new()
	sphere.radius = 2.6
	sphere.height = 5.2
	sphere.radial_segments = 24
	sphere.rings = 16
	mesh_inst.mesh = sphere

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(0.18, 0.95, 1.0, 0.22)
	mat.rim_enabled = true
	mat.rim = 1.0
	mat.rim_tint = 0.85
	mesh_inst.material_override = mat

	_shield_visual.add_child(mesh_inst)


func activate_shield(duration: float = 10.0) -> void:
	if _is_dead:
		return
	_shield_timer = duration
	if is_instance_valid(_shield_visual):
		_shield_visual.visible = true
	if is_instance_valid(_hud):
		_hud.trigger_flash(Color(0.25, 1.0, 0.78, 0.35))

func _pop_shield_bubble() -> void:
	SFX.play("bonus_pop", 2.0, 0.85)
	if is_instance_valid(_hud):
		_hud.trigger_flash(Color(0.2, 0.95, 1.0, 0.2))

	# Spawn a temporary expanding shockwave bubble that fades out in 0.28s
	var pop_mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 2.6
	sphere.height = 5.2
	sphere.radial_segments = 20
	sphere.rings = 12
	pop_mesh.mesh = sphere

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.35, 1.0, 1.0, 0.65)
	pop_mesh.material_override = mat

	get_tree().current_scene.add_child(pop_mesh)
	pop_mesh.global_position = global_position

	var tween := get_tree().create_tween()
	tween.set_parallel(true)
	tween.tween_property(pop_mesh, "scale", Vector3.ONE * 1.85, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(mat, "albedo_color:a", 0.0, 0.28)
	tween.chain().tween_callback(pop_mesh.queue_free)


func grant_weapon_bonus(weapon_id: String, announce: bool = true) -> void:
	if not (weapon_id in GameData.unlocked_weapons):
		GameData.unlocked_weapons.append(weapon_id)
	if weapon_id == "laser" and is_instance_valid(_reticle_root):
		_reticle_root.visible = true
	var entry: Dictionary = Bonus.BONUS_CATALOG.get(weapon_id, {})
	if announce and not entry.is_empty():
		var audio_key: String = entry.get("audio", weapon_id)
		if SFX.has_method("play_new_weapon"):
			SFX.play_new_weapon(audio_key)
	if is_instance_valid(_hud):
		if _hud.has_method("flash_weapon_slot"):
			_hud.flash_weapon_slot(weapon_id)
		if announce and not entry.is_empty() and _hud.has_method("show_banner"):
			_hud.show_banner(
				"NEW WEAPON // " + entry.get("name", weapon_id.to_upper()),
				entry.get("radar_color", Color(0.2, 0.95, 1.0, 1.0))
			)


func reveal_weapon_attachment(attachment: Node3D, color: Color, animate: bool = true) -> void:
	if not is_instance_valid(attachment):
		return
	if not attachment.has_meta("reveal_base_scale"):
		attachment.set_meta("reveal_base_scale", attachment.scale)
	var base_scale: Vector3 = attachment.get_meta("reveal_base_scale")
	attachment.visible = true
	attachment.scale = base_scale
	if not animate:
		return

	attachment.scale = base_scale * 0.08
	var attachment_tween := create_tween()
	attachment_tween.tween_property(attachment, "scale", base_scale * 1.14, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	attachment_tween.tween_property(attachment, "scale", base_scale, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)

	var fx_root := Node3D.new()
	attachment.add_child(fx_root)

	for ring_index in range(3):
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.92 + (ring_index * 0.13)
		torus.outer_radius = torus.inner_radius + 0.055
		torus.rings = 32
		torus.ring_segments = 8
		ring.mesh = torus
		ring.rotation = Vector3(
			deg_to_rad(90.0 if ring_index == 1 else 0.0),
			deg_to_rad(90.0 if ring_index == 2 else 0.0),
			deg_to_rad(ring_index * 24.0)
		)
		var ring_mat := StandardMaterial3D.new()
		ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ring_mat.no_depth_test = true
		ring_mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
		ring.material_override = ring_mat
		ring.scale = Vector3.ONE * 0.16
		fx_root.add_child(ring)

		var ring_tween := create_tween().set_parallel(true)
		ring_tween.tween_property(ring, "scale", Vector3.ONE * (1.55 + ring_index * 0.24), 0.52 + ring_index * 0.04).set_trans(Tween.TRANS_QUINT).set_ease(Tween.EASE_OUT)
		ring_tween.tween_property(ring, "rotation:z", ring.rotation.z + deg_to_rad(110.0 + ring_index * 35.0), 0.58)
		ring_tween.tween_property(ring_mat, "albedo_color:a", 0.0, 0.58)

	var flash := OmniLight3D.new()
	flash.light_color = color
	flash.light_energy = 7.0
	flash.omni_range = 7.0
	fx_root.add_child(flash)
	var flash_tween := create_tween()
	flash_tween.tween_property(flash, "light_energy", 0.0, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	get_tree().create_timer(0.7).timeout.connect(fx_root.queue_free)


func add_blast_charge(amount: int = 1) -> void:
	var was_locked := not ("blast" in GameData.unlocked_weapons)
	if was_locked:
		GameData.unlocked_weapons.append("blast")
	GameData.blast_charges = clampi(GameData.blast_charges + amount, 0, blast_capacity)
	if is_instance_valid(_hud) and _hud.has_method("update_blast_magazine"):
		_hud.update_blast_magazine(GameData.blast_charges, blast_capacity, was_locked)



func trigger_nova_blast() -> void:
	if _is_dead:
		return

	# Clear active target lock before applying the global blast.
	if "_locked_target" in self:
		_locked_target = null

	if is_instance_valid(camera):
		var cam_base := _base_cam_pos
		var tw := create_tween()
		for s in range(8):
			var amp := lerpf(1.1, 0.0, float(s) / 8.0)
			var offset := Vector3(randf_range(-amp, amp), randf_range(-amp, amp), 0.0)
			tw.tween_property(camera, "position", cam_base + offset, 0.04)
		tw.tween_property(camera, "position", cam_base, 0.04)

	if is_instance_valid(_hud):
		_hud.trigger_flash(Color(1.0, 0.25, 0.45, 0.65))

	var total_blast_points := 0
	var damage_amount := maxi(blast_damage, 0)
	var enemies := get_tree().get_nodes_in_group("enemy_drone").duplicate()
	for enemy in enemies:
		if not is_instance_valid(enemy):
			continue
		var current_hp := maxi(int(enemy.get("hp")), 1)
		if damage_amount < current_hp:
			enemy.set("hp", current_hp - damage_amount)
			continue
		var pts := int(enemy.get("score_value"))
		total_blast_points += pts if pts > 0 else 100
		if enemy.has_method("_die"):
			enemy._die(true)
		elif enemy.has_method("take_damage"):
			enemy.take_damage(damage_amount)
		else:
			enemy.queue_free()

	if total_blast_points > 0 and is_instance_valid(_hud) and _hud.has_method("add_score"):
		_hud.add_score(total_blast_points)

	var projectiles := get_tree().get_nodes_in_group("enemy_projectile").duplicate()
	for proj in projectiles:
		if is_instance_valid(proj):
			proj.queue_free()


func _init_turtle_rig() -> void:
	if is_instance_valid(ship_mesh):
		var skels := ship_mesh.find_children("*", "Skeleton3D", true, false)
		if not skels.is_empty():
			_turtle_skel = skels[0] as Skeleton3D
	if not is_instance_valid(_turtle_skel):
		var all_skels := find_children("*", "Skeleton3D", true, false)
		if not all_skels.is_empty():
			_turtle_skel = all_skels[0] as Skeleton3D
	if not is_instance_valid(_turtle_skel):
		push_warning("Turtle Skeleton3D not found!")
		return
	print("Found Turtle Skeleton3D at: ", _turtle_skel.get_path(), " | Bones: ", _turtle_skel.get_bone_count())
	for b_idx in range(_turtle_skel.get_bone_count()):
		var b_name := _turtle_skel.get_bone_name(b_idx)
		if b_idx == 0 and b_name != "Body":
			_bone_idx["Body"] = 0
			_bone_rest["Body"] = _turtle_skel.get_bone_pose_rotation(0)
		_bone_idx[b_name] = b_idx
		_bone_rest[b_name] = _turtle_skel.get_bone_pose_rotation(b_idx)
	print("Matched turtle bones: ", _bone_idx.keys())


func _mirror_quat_x(q: Quaternion) -> Quaternion:
	# Exact mathematical mirror across the YZ plane (Left <-> Right)
	return Quaternion(q.x, -q.y, -q.z, q.w).normalized()


func _set_bone_pair_symmetrical(left_name: String, right_name: String, up_down_deg: float, fwd_back_deg: float) -> void:
	_set_bone_offset(left_name, Vector3(up_down_deg, 0.0, fwd_back_deg))
	_set_bone_offset(right_name, Vector3(up_down_deg, 0.0, -fwd_back_deg))


func _set_bone_offset(b_name: String, euler_deg: Vector3) -> void:
	if not _bone_idx.has(b_name):
		return
	var idx: int = _bone_idx[b_name]
	var rest: Quaternion = _bone_rest[b_name]
	var rot := Quaternion.from_euler(Vector3(
		deg_to_rad(euler_deg.x),
		deg_to_rad(euler_deg.y),
		deg_to_rad(euler_deg.z)
	))
	_turtle_skel.set_bone_pose_rotation(idx, rest * rot)


func _update_turtle_swim_anim(delta: float, forward_speed: float, strafe_dir: float) -> void:
	if not is_instance_valid(_turtle_skel):
		return

	var target_speed := clampf(forward_speed / maxf(max_speed * 0.72, 1.0), 0.0, 1.0)
	_swim_speed_blend = lerpf(_swim_speed_blend, target_speed, 1.0 - exp(-5.0 * delta))
	_swim_strafe_blend = lerpf(_swim_strafe_blend, clampf(strafe_dir, -1.0, 1.0), 1.0 - exp(-8.0 * delta))

	var cycle_hz := lerpf(0.35, 1.15, _swim_speed_blend)
	_swim_phase = fmod(_swim_phase + delta * cycle_hz, 1.0)
	var t := _swim_phase

	# 1. SWIMMING IDLE (100% Symmetrical):
	var idle_flap := sin(t * TAU) * 14.0
	var down_factor := clampf(-sin(t * TAU), 0.0, 1.0)
	var idle_sweep := lerpf(8.0, -16.0, down_factor)
	var idle_elbow_flap := sin((t - 0.10) * TAU) * 16.0
	var idle_elbow_sweep := lerpf(6.0, -14.0, down_factor)
	var idle_hand_flap := sin((t - 0.20) * TAU) * 20.0
	var idle_hand_sweep := lerpf(4.0, -18.0, down_factor)

	var idle_back := sin((t - 0.16) * TAU) * 7.0
	var idle_foot := sin((t - 0.26) * TAU) * 10.0
	var idle_body_pitch := cos(t * TAU) * 2.5
	var idle_head_nod := -cos(t * TAU) * 4.5

	# 2. SPEEDING (100% Symmetrical bird-flight wingbeat):
	var wing_wave := sin(t * TAU)
	var speed_flap := lerpf(-38.0, 34.0, (wing_wave + 1.0) * 0.5)
	var speed_sweep := cos(t * TAU) * 12.0
	var speed_elbow_flap := sin((t - 0.10) * TAU) * 26.0
	var speed_elbow_sweep := cos((t - 0.10) * TAU) * 10.0
	var speed_hand_flap := sin((t - 0.20) * TAU) * 32.0
	var speed_hand_sweep := cos((t - 0.20) * TAU) * 12.0

	var speed_back := sin((t - 0.15) * TAU) * 12.0
	var speed_foot := sin((t - 0.25) * TAU) * 16.0
	var speed_body_pitch := -wing_wave * 5.0
	var speed_head_nod := wing_wave * 6.0

	var flap := lerpf(idle_flap, speed_flap, _swim_speed_blend)
	var sweep := lerpf(idle_sweep, speed_sweep, _swim_speed_blend)
	var elbow_flap := lerpf(idle_elbow_flap, speed_elbow_flap, _swim_speed_blend)
	var elbow_sweep := lerpf(idle_elbow_sweep, speed_elbow_sweep, _swim_speed_blend)
	var hand_flap := lerpf(idle_hand_flap, speed_hand_flap, _swim_speed_blend)
	var hand_sweep := lerpf(idle_hand_sweep, speed_hand_sweep, _swim_speed_blend)
	var back := lerpf(idle_back, speed_back, _swim_speed_blend)
	var foot := lerpf(idle_foot, speed_foot, _swim_speed_blend)

	_set_bone_offset("Body", Vector3(lerpf(idle_body_pitch, speed_body_pitch, _swim_speed_blend), 0.0, 0.0))
	_set_bone_offset("Neck", Vector3(lerpf(idle_head_nod, speed_head_nod, _swim_speed_blend), 0.0, _swim_strafe_blend * -10.0))

	# 3 & 4. STRAFE OVERRIDE (only when pressing A or D; otherwise 100% symmetrical)
	var strafe_amt := absf(_swim_strafe_blend)
	if strafe_amt <= 0.01:
		_set_bone_pair_symmetrical("Flipper.L", "Flipper.R", flap, sweep)
		_set_bone_pair_symmetrical("Elbow.L", "Elbow.R", elbow_flap, elbow_sweep)
		_set_bone_pair_symmetrical("Hand.L", "Hand.R", hand_flap, hand_sweep)
		_set_bone_pair_symmetrical("BackFlipper.L", "BackFlipper.R", back, back * 0.75)
		_set_bone_pair_symmetrical("Foot.L", "Foot.R", foot, foot * 0.75)
		return

	# Asymmetrical Strafe pose (outer arm extends wide, inner arm tucks under body)
	var paddle_ripple := sin(t * TAU * 1.8) * 5.0
	var ext_sweep   := lerpf(sweep, 32.0 + paddle_ripple, strafe_amt)
	var ext_flap    := lerpf(flap, 12.0 + paddle_ripple, strafe_amt)
	var ext_elbow_s := lerpf(elbow_sweep, 24.0 + paddle_ripple, strafe_amt)
	var ext_elbow_f := lerpf(elbow_flap, 8.0, strafe_amt)
	var ext_hand_s  := lerpf(hand_sweep, 20.0 + paddle_ripple, strafe_amt)
	var ext_hand_f  := lerpf(hand_flap, 6.0, strafe_amt)
	var ext_back    := lerpf(back, 28.0 + paddle_ripple * 0.5, strafe_amt)
	var ext_foot    := lerpf(foot, 20.0, strafe_amt)

	var tuck_sweep   := lerpf(sweep, -28.0, strafe_amt)
	var tuck_flap    := lerpf(flap, -30.0, strafe_amt)
	var tuck_elbow_s := lerpf(elbow_sweep, -24.0, strafe_amt)
	var tuck_elbow_f := lerpf(elbow_flap, -22.0, strafe_amt)
	var tuck_hand_s  := lerpf(hand_sweep, -20.0, strafe_amt)
	var tuck_hand_f  := lerpf(hand_flap, -18.0, strafe_amt)
	var tuck_back    := lerpf(back, -24.0, strafe_amt)
	var tuck_foot    := lerpf(foot, -18.0, strafe_amt)

	var left_is_outer := _swim_strafe_blend > 0.0
	var r_flap        := tuck_flap if left_is_outer else ext_flap
	var r_elbow_f     := tuck_elbow_f if left_is_outer else ext_elbow_f
	var r_hand_f      := tuck_hand_f if left_is_outer else ext_hand_f
	var r_back        := tuck_back if left_is_outer else ext_back
	var r_foot        := tuck_foot if left_is_outer else ext_foot

	_set_bone_offset("Flipper.L", Vector3(ext_flap if left_is_outer else tuck_flap, 0.0, ext_sweep if left_is_outer else tuck_sweep))
	_set_bone_offset("Flipper.R", Vector3(-r_flap, 0.0, -(tuck_sweep if left_is_outer else ext_sweep)))
	_set_bone_offset("Elbow.L", Vector3(ext_elbow_f if left_is_outer else tuck_elbow_f, 0.0, ext_elbow_s if left_is_outer else tuck_elbow_s))
	_set_bone_offset("Elbow.R", Vector3(-r_elbow_f, 0.0, -(tuck_elbow_s if left_is_outer else ext_elbow_s)))
	_set_bone_offset("Hand.L", Vector3(ext_hand_f if left_is_outer else tuck_hand_f, 0.0, ext_hand_s if left_is_outer else tuck_hand_s))
	_set_bone_offset("Hand.R", Vector3(-r_hand_f, 0.0, -(tuck_hand_s if left_is_outer else ext_hand_s)))
	_set_bone_offset("BackFlipper.L", Vector3(ext_back if left_is_outer else tuck_back, 0.0, (ext_back if left_is_outer else tuck_back) * 0.75))
	_set_bone_offset("BackFlipper.R", Vector3(-r_back, 0.0, -((tuck_back if left_is_outer else ext_back) * 0.75)))
	_set_bone_offset("Foot.L", Vector3(ext_foot if left_is_outer else tuck_foot, 0.0, (ext_foot if left_is_outer else tuck_foot) * 0.75))
	_set_bone_offset("Foot.R", Vector3(-r_foot, 0.0, -((tuck_foot if left_is_outer else ext_foot) * 0.75)))
