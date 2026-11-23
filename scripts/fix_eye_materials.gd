@tool
extends EditorScript

func _run() -> void:
	var palette := {
		"Sphere": Color("#1c2237"), # Dark stealth slate-blue armored shell
		"Eye":    Color("#e6f4ff"), # Bright icy sclera / optic housing
		"Iris":   Color("#00bbf9"), # Glowing electric-cyan iris ring
		"Pupil":  Color("#ff1e42"), # Intense crimson targeting core
		"Barrel": Color("#383d54"), # Heavy gunmetal twin barrels
		"Muzzle": Color("#ffaa00"), # Warm muzzle tip (flashes red on shot)
	}

	DirAccess.make_dir_recursive_absolute("res://materials/eye_one")

	for mat_name in palette.keys():
		var path := "res://materials/eye_one/%s.tres" % mat_name
		var mat: StandardMaterial3D = load(path) if ResourceLoader.exists(path) else StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = palette[mat_name]
		ResourceSaver.save(mat, path)

	print("Saved all 6 unshaded EyeOne materials to res://materials/eye_one/!")
