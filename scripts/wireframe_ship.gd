@tool
extends Node3D

@export var line_color: Color = Color(0.0, 1.0, 0.7, 1.0)
@export var dark_hull_fill: bool = true

func _ready() -> void:
	var meshes: Array[MeshInstance3D] = []
	_collect_meshes(self, meshes)
	for mi in meshes:
		_apply_wireframe(mi)

func _collect_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	for child in node.get_children():
		if child is MeshInstance3D and child.mesh != null:
			out.append(child)
		_collect_meshes(child, out)

func _apply_wireframe(mi: MeshInstance3D) -> void:
	var mdt := MeshDataTool.new()
	if mdt.create_from_surface(mi.mesh, 0) != OK:
		return

	var imm := ImmediateMesh.new()
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.albedo_color = line_color

	imm.surface_begin(Mesh.PRIMITIVE_LINES, line_mat)
	for i in range(mdt.get_edge_count()):
		var v1 := mdt.get_vertex(mdt.get_edge_vertex(i, 0))
		var v2 := mdt.get_vertex(mdt.get_edge_vertex(i, 1))
		imm.surface_add_vertex(v1)
		imm.surface_add_vertex(v2)
	imm.surface_end()

	var wire_instance := MeshInstance3D.new()
	wire_instance.mesh = imm
	mi.add_child(wire_instance)

	if dark_hull_fill:
		var hull_mat := StandardMaterial3D.new()
		hull_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hull_mat.albedo_color = Color(0.02, 0.04, 0.08, 1.0)
		mi.material_override = hull_mat
	else:
		mi.visible = false
		wire_instance.reparent(mi.get_parent())
