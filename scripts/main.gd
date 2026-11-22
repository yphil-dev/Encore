extends Node3D

const ENEMY_SCENE: PackedScene = preload("res://scenes/enemy.tscn")

@export var cruise_speed: float = 32.0
@onready var rail_rig: Node3D = $RailRig
@onready var player_ship: Node3D = $RailRig/PlayerShip
@onready var shield_bar: ProgressBar = $HudLayer/ShieldBar

var _spawn_timer: float = 0.0

@onready var score_label: Label = $HudLayer/ScoreLabel
var score: int = 0

func _ready() -> void:
	_update_score_label()
	if shield_bar != null and player_ship.has_signal("shield_changed"):
		player_ship.shield_changed.connect(func(cur: int, max_v: int) -> void:
			shield_bar.max_value = max_v
			shield_bar.value = cur
		)


func add_score(points: int) -> void:
	score += points
	_update_score_label()
	score_label.scale = Vector2(1.2, 1.2)
	create_tween().tween_property(score_label, "scale", Vector2.ONE, 0.14)

func _update_score_label() -> void:
	if score_label != null:
		score_label.text = "SCORE  %06d" % score


func _physics_process(delta: float) -> void:
	rail_rig.position.z -= cruise_speed * delta

	_spawn_timer -= delta
	if _spawn_timer <= 0.0:
		_spawn_timer = 1.4
		_spawn_wave()

	var rig_z: float = rail_rig.global_position.z
	for node in get_tree().get_nodes_in_group("enemies"):
		var enemy := node as Node3D
		if enemy == null:
			continue
		# Clean up enemies that pass behind camera or fly far off to the sides
		if enemy.global_position.z > rig_z + 22.0 or absf(enemy.global_position.x) > 55.0:
			enemy.queue_free()

func _spawn_wave() -> void:
	var count := randi_range(3, 5)
	var rig_z: float = rail_rig.global_position.z

	for i in count:
		var enemy := ENEMY_SCENE.instantiate()
		add_child(enemy)

		var direction_pick: int = randi() % 4
		var is_interceptor: bool = randf() < 0.30
		var roll: float = randf()
		var behavior: int = 2 if roll < 0.25 else (3 if roll < 0.50 else (1 if direction_pick in [1, 2] else 0))
		match direction_pick:
			0: # Straight ahead on the horizon
				enemy.global_position = Vector3(
					randf_range(-13.0, 13.0),
					randf_range(2.0, 12.0),
					rig_z - randf_range(115.0, 145.0)
				)
				enemy.setup(behavior, Vector3(0.0, 0.0, randf_range(10.0, 18.0)), player_ship)

			1: # Sweeping in from the LEFT flank
				enemy.global_position = Vector3(
					-32.0,
					randf_range(2.5, 11.5),
					rig_z - randf_range(65.0, 110.0)
				)
				enemy.setup(behavior, Vector3(randf_range(14.0, 22.0), 0.0, -cruise_speed * 0.55), player_ship)

			2: # Sweeping in from the RIGHT flank
				enemy.global_position = Vector3(
					32.0,
					randf_range(2.5, 11.5),
					rig_z - randf_range(65.0, 110.0)
				)
				enemy.setup(behavior, Vector3(randf_range(-22.0, -14.0), 0.0, -cruise_speed * 0.55), player_ship)

			3: # Diving down from HIGH above
				enemy.global_position = Vector3(
					randf_range(-12.0, 12.0),
					26.0,
					rig_z - randf_range(85.0, 125.0)
				)
				enemy.setup(behavior, Vector3(0.0, randf_range(-8.0, -5.0), randf_range(6.0, 14.0)), player_ship)
