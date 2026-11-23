@tool
extends EditorScript

func _run() -> void:
	var palette := {
		"Body":   Color("#2ec4b6"), # Bright cyber-teal top hull
		"Belly":  Color("#ff9f1c"), # Warm amber underside
		"Mouth":  Color("#ff006e"), # Hot neon-magenta intake
		"Face":   Color("#ffbe0b"), # Bright sensor visor/eyes
		"Arm":    Color("#00bbf9"), # Electric cyan arms
		"Motor":  Color("#9b5de5"), # Violet motor hubs
		"Ring":   Color("#00f5d4"), # Glowing aqua rotor rings
		"Barrel": Color("#4a4e69"), # Gunmetal cannon barrel
		"Muzzle": Color("#ff2a55"), # Glowing red muzzle tip
	}

	DirAccess.make_dir_recursive_absolute("res://materials/quad_one")

	for mat_name in palette.keys():
		var path := "res://materials/quad_one/%s.tres" % mat_name
		var mat: StandardMaterial3D = load(path) if ResourceLoader.exists(path) else StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = palette[mat_name]
		ResourceSaver.save(mat, path)

	print("Saved all 9 unshaded QuadOne materials to res://materials/quad_one/!")
