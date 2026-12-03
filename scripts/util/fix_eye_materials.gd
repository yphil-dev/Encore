@tool
extends EditorScript

func _run() -> void:
	var palette := {
		"Hull": Color("#1c2237"), # Dark stealth slate-blue armored shell
		"Gun": Color("#383d54"), # Heavy gunmetal twin barrels
		"Muzzle": Color("#ffaa00"), # Warm muzzle tip (flashes red on shot)
		"Rim":   Color("#00bbf9"), # Glowing electric-cyan iris ring
	}

	DirAccess.make_dir_recursive_absolute("res://materials/turret")

	for mat_name in palette.keys():
		var path := "res://materials/turret/%s.tres" % mat_name
		var mat: StandardMaterial3D = load(path) if ResourceLoader.exists(path) else StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = palette[mat_name]
		ResourceSaver.save(mat, path)

	print("Saved all 6 unshaded EyeOne materials to res://materials/turret/!")
