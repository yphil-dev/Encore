@tool
extends EditorScript

func _run() -> void:
	var palette := {
		"Hull":    Color("#242936"), # Heavy dark slate armor plating
		"Wings":   Color("#384054"), # Reinforced gunmetal side sponsons
		"Rim":     Color("#ff5500"), # Hot plasma-orange armor trim
		"Eye.002": Color("#ffaa00"), # Glowing amber heavy sensor visor
		"Exhaust": Color("#00f5d4"), # Bright plasma-cyan thruster vents
		"Muzzle":  Color("#ffaa00"), # Warm muzzle tip (flashes red on shot)
	}

	DirAccess.make_dir_recursive_absolute("res://materials/tanker_one")

	for mat_name in palette.keys():
		var path := "res://materials/tanker_one/%s.tres" % mat_name
		var mat: StandardMaterial3D = load(path) if ResourceLoader.exists(path) else StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = palette[mat_name]
		ResourceSaver.save(mat, path)

	print("Saved all Tanker One materials to res://materials/tanker_one/!")
