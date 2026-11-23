@tool
extends EditorScript

func _run() -> void:
	var palette := {
		"Body":   Color("#1a1d2e"), # Deep stealth carbon-obsidian hull
		"Belly":  Color("#2b1224"), # Dark armored crimson-slate underside
		"Mouth":  Color("#ff1e42"), # Aggressive glowing red intake grille
		"Face":   Color("#ff2a55"), # Menacing crimson optic sensor visor
		"Arm":    Color("#2d324a"), # Gunmetal tactical struts
		"Motor":  Color("#11131f"), # Matte black turbine hubs
		"Ring":   Color("#ff5500"), # Hot plasma-orange rotor wash / energy rings
		"Barrel": Color("#383d54"), # Heavy steel cannon barrel
		"Muzzle": Color("#ffaa00"), # Overheated amber-gold muzzle tip
	}

	DirAccess.make_dir_recursive_absolute("res://materials/quad_one")

	for mat_name in palette.keys():
		var path := "res://materials/quad_one/%s.tres" % mat_name
		var mat: StandardMaterial3D = load(path) if ResourceLoader.exists(path) else StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = palette[mat_name]
		ResourceSaver.save(mat, path)

	print("Applied Stealth Crimson Gunship palette to QuadOne!")
