@tool
extends MeshInstance3D

@export var outer_radius: float = 0.45:
	set(v):
		outer_radius = v
		_build_star()

@export var inner_radius: float = 0.11:
	set(v):
		inner_radius = v
		_build_star()

@export var glow_color: Color = Color(0.4, 0.9, 1.0, 1.0):
	set(v):
		glow_color = v
		_build_star()

@export var glow_energy: float = 1.4:
	set(v):
		glow_energy = v
		_build_star()

func _ready() -> void:
	_build_star()

func _build_star() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)

	var points := 4
	var total_verts := points * 2
	var center := Vector3.ZERO

	for i in range(total_verts):
		var angle_curr := (float(i) / float(total_verts)) * TAU
		var angle_next := (float(i + 1) / float(total_verts)) * TAU

		var r_curr := outer_radius if (i % 2 == 0) else inner_radius
		var r_next := outer_radius if ((i + 1) % 2 == 0) else inner_radius

		var p_curr := Vector3(cos(angle_curr) * r_curr, 0.0, sin(angle_curr) * r_curr)
		var p_next := Vector3(cos(angle_next) * r_next, 0.0, sin(angle_next) * r_next)

		# Counter-clockwise winding facing +Y (Top view)
		st.add_vertex(center)
		st.add_vertex(p_next)
		st.add_vertex(p_curr)

	mesh = st.commit()

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = glow_color
	mat.emission_enabled = true
	mat.emission = glow_color
	mat.emission_energy_multiplier = glow_energy
	material_override = mat
