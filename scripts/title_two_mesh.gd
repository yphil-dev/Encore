@tool
extends Node3D

const LEVEL_1_PILLAR_COLOR := Color(0.15, 1.0, 0.42, 0.72)


func _ready() -> void:
	call_deferred("_build_wireframe")


func _build_wireframe() -> void:
	var source := find_child("Cube", true, false) as MeshInstance3D
	if not is_instance_valid(source) or source.mesh == null:
		return
	source.visible = false

	var model_root := source.get_parent()
	var wire := model_root.get_node_or_null("GeneratedWireframe") as MeshInstance3D
	if not is_instance_valid(wire):
		wire = MeshInstance3D.new()
		wire.name = "GeneratedWireframe"
		model_root.add_child(wire)
	wire.transform = source.transform
	wire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	wire.mesh = _build_line_mesh(source.mesh)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = LEVEL_1_PILLAR_COLOR
	wire.material_override = mat


func _build_line_mesh(source_mesh: Mesh) -> ArrayMesh:
	var line_vertices := PackedVector3Array()
	for surface_index in range(source_mesh.get_surface_count()):
		var arrays := source_mesh.surface_get_arrays(surface_index)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if not indices.is_empty():
			for i in range(0, indices.size() - 2, 3):
				_append_triangle_edges(line_vertices, vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]])
		else:
			for i in range(0, vertices.size() - 2, 3):
				_append_triangle_edges(line_vertices, vertices[i], vertices[i + 1], vertices[i + 2])

	var line_mesh := ArrayMesh.new()
	if line_vertices.is_empty():
		return line_mesh
	var line_arrays := []
	line_arrays.resize(Mesh.ARRAY_MAX)
	line_arrays[Mesh.ARRAY_VERTEX] = line_vertices
	line_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, line_arrays)
	return line_mesh


func _append_triangle_edges(out: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	out.append(a)
	out.append(b)
	out.append(b)
	out.append(c)
	out.append(c)
	out.append(a)
