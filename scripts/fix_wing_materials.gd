@tool
extends EditorScript

func _run() -> void:
	var palette := {
		"Body":    Color("#1f2438"), # Deep stealth slate delta hull
		"TopBack": Color("#ff1e42"), # Aggressive crimson dorsal spine / tail accent
		"Eye":     Color("#00f5d4"), # Bright electric-cyan canopy sensor visor
		"Barrel":  Color("#3a405a"), # Gunmetal twin wing-pod barrels
		"Muzzle":  Color("#ffaa00"), # Warm muzzle tip (flashes red on shot)
	}

	DirAccess.make_dir_recursive_absolute("res://materials/wing_one")

	for mat_name in palette.keys():
		var path := "res://materials/wing_one/%s.tres" % mat_name
		var mat: StandardMaterial3D = load(path) if ResourceLoader.exists(path) else StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = palette[mat_name]
		ResourceSaver.save(mat, path)

	print("Saved all 5 unshaded WingOne materials to res://materials/wing_one/!")
