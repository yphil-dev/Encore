class_name Bonus
extends Node3D

var bonus_type: String = "life" # "life", "missiles", "homing_missiles"
var heal_amount: int = 4
var collect_radius: float = 12.0
var hit_radius: float = 14.0

var lifetime: float = 10.0

var _model_holder: Node3D
var _bubble_mesh: MeshInstance3D
var _ring_mesh: MeshInstance3D
var _player: Node3D
var _base_y: float = 0.0
var _t: float = 0.0
var _collected: bool = false

func _ready() -> void:
	add_to_group("bonus")
	_base_y = global_position.y
	_player = get_tree().current_scene.get_node_or_null("PlayerShip")

	var model_path := "res://models/missile.glb"
	match bonus_type:
		"life":
			model_path = "res://models/life.glb"
		"shield":
			model_path = "res://models/shield.glb"
	var icon_color := get_icon_color()
	var bubble_color := get_radar_color()

	var shield_mat := StandardMaterial3D.new()
	shield_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shield_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	shield_mat.albedo_color = icon_color

	# 1. Load, tint & spin 3D icon inside the bubble
	_model_holder = Node3D.new()
	add_child(_model_holder)
	if ResourceLoader.exists(model_path):
		var scene: PackedScene = load(model_path)
		if scene != null:
			var inst := scene.instantiate()
			inst.scale = Vector3.ONE * 3.5
			if bonus_type != "shield":
				var mat := StandardMaterial3D.new()
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				mat.albedo_color = icon_color
				_apply_material_recursive(inst, mat)
			_model_holder.add_child(inst)

	# 2. Translucent energy bubble
	_bubble_mesh = MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 5.4
	sph.height = 10.8
	sph.radial_segments = 20
	sph.rings = 12
	var b_mat := StandardMaterial3D.new()
	b_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	b_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	b_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	b_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	b_mat.albedo_color = Color(bubble_color.r, bubble_color.g, bubble_color.b, 0.22)
	sph.material = b_mat
	_bubble_mesh.mesh = sph
	add_child(_bubble_mesh)

	# 3. Crisp outer vector ring
	_ring_mesh = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 5.5
	torus.outer_radius = 5.85
	torus.rings = 24
	torus.ring_segments = 6
	var r_mat := StandardMaterial3D.new()
	r_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	r_mat.albedo_color = bubble_color
	torus.material = r_mat
	_ring_mesh.mesh = torus
	add_child(_ring_mesh)

func _apply_material_recursive(node: Node, mat: Material) -> void:
	if node is MeshInstance3D:
		(node as MeshInstance3D).material_override = mat
	for child in node.get_children():
		_apply_material_recursive(child, mat)

func get_icon_color() -> Color:
	match bonus_type:
		"life":
			return Color(1.0, 0.14, 0.22, 1.0) # Rescue Red
		"missiles":
			return Color(0.15, 0.58, 1.0, 1.0) # Cobalt / Electric Blue
		"homing_missiles":
			return Color(1.0, 0.12, 0.18, 1.0) # Crimson / Homing Red
		_:
			return Color(0.25, 1.0, 0.78, 1.0)

func get_radar_color() -> Color:
	match bonus_type:
		"life":
			return Color(1.0, 0.18, 0.28, 1.0) # Rescue Red
		"missiles":
			return Color(0.2, 0.72, 1.0, 1.0)  # Electric Blue
		"homing_missiles":
			return Color(1.0, 0.22, 0.15, 1.0) # Hot Red-Orange
		_:
			return Color(0.25, 1.0, 0.78, 1.0)

func _process(delta: float) -> void:
	if _collected:
		return

	_t += delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()
		return

	global_position.y = _base_y + sin(_t * 2.4) * 1.4
	if is_instance_valid(_model_holder):
		_model_holder.rotate_x(1.35 * delta)
		_model_holder.rotate_y(2.15 * delta)
		_model_holder.rotate_z(0.95 * delta)
	if is_instance_valid(_ring_mesh):
		_ring_mesh.rotate_x(1.1 * delta)
		_ring_mesh.rotate_z(0.8 * delta)

	if lifetime < 3.0:
		visible = int(_t * 10.0) % 2 == 0

	if not is_instance_valid(_player):
		_player = get_tree().current_scene.get_node_or_null("PlayerShip")
	if is_instance_valid(_player):
		if global_position.distance_to(_player.global_position) <= collect_radius:
			_pop_and_collect()


func collect() -> void:
	if not _collected:
		_pop_and_collect()


func _pop_and_collect() -> void:
	_collected = true
	SFX.play("bonus", 2.0, 0.0)

	if is_instance_valid(_player):
		var pod: Node = null
		for child in _player.get_children():
			if child.has_method("reload_missiles"):
				pod = child
				break
		match bonus_type:
			"life":
				if _player.has_method("heal_hull"):
					_player.heal_hull(heal_amount)
			"missiles":
				if is_instance_valid(pod):
					pod.reload_missiles(false)
			"homing_missiles":
				if is_instance_valid(pod):
					pod.reload_missiles(true)
			"shield":
				if _player.has_method("activate_shield"):
					_player.activate_shield(10.0)

	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "scale", Vector3.ONE * 2.1, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if is_instance_valid(_bubble_mesh) and _bubble_mesh.mesh != null:
		var mat := _bubble_mesh.mesh.surface_get_material(0) as StandardMaterial3D
		if mat != null:
			tw.tween_property(mat, "albedo_color:a", 0.0, 0.22)
	if is_instance_valid(_ring_mesh) and _ring_mesh.mesh != null:
		var rmat := _ring_mesh.mesh.surface_get_material(0) as StandardMaterial3D
		if rmat != null:
			rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			tw.tween_property(rmat, "albedo_color:a", 0.0, 0.22)
	tw.chain().tween_callback(queue_free)
