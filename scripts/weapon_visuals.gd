class_name WeaponVisuals
## Modèles low-poly des armes, bâtis en primitives. La poignée est à l'origine,
## l'arme pointe vers -Z. Sert à la fois en vue à la 1re personne et dans la patte du dinosaure.


static func build(id: String) -> Node3D:
	var root := Node3D.new()
	root.name = "Arme_" + id
	var metal: Material = Tex.mat("metal")
	var wood: Material = Tex.mat("bois")
	match id:
		"pan":
			_cyl(root, 0.03, 0.03, 0.5, Vector3(0, 0, -0.2), true, wood)
			_cyl(root, 0.24, 0.2, 0.07, Vector3(0, 0, -0.68), false, Tex.mat("metal", Color(0.55, 0.55, 0.6)))
		"bazooka":
			_cyl(root, 0.09, 0.09, 0.9, Vector3(0, 0.06, -0.3), true, metal)
			_cyl(root, 0.2, 0.09, 0.3, Vector3(0, 0.06, -0.88), true, Tex.mat("or"))  # gueule évasée
			_box(root, Vector3(0.07, 0.2, 0.1), Vector3(0, -0.08, -0.05), wood)
			_box(root, Vector3(0.1, 0.14, 0.3), Vector3(0, 0.03, 0.25), wood)
		"grenade":
			_sphere(root, 0.15, Vector3(0, 0, -0.25), Tex.mat("ecailles", Color(0.25, 0.45, 0.22)))
			_cyl(root, 0.05, 0.05, 0.08, Vector3(0, 0.16, -0.25), false, metal)
			_box(root, Vector3(0.03, 0.03, 0.12), Vector3(0.05, 0.2, -0.25), Tex.mat("or"))
		"firework":
			_cyl(root, 0.08, 0.08, 0.5, Vector3(0, 0.2, -0.3), false, Tex.mat("rayures", Color.WHITE, Vector3(2, 2, 1)))
			_cyl(root, 0.0, 0.1, 0.2, Vector3(0, 0.55, -0.3), false, Tex.mat("", Color(0.95, 0.75, 0.15)))
			_cyl(root, 0.012, 0.012, 0.6, Vector3(0, -0.2, -0.3), false, wood)
		"insectoglave":
			_glaive(root)
		"pickaxe":
			_cyl(root, 0.03, 0.03, 0.8, Vector3(0, 0.15, -0.3), false, wood)
			var cyan: Material = Tex.mat("metal", Color(0.5, 1.9, 1.8))
			# Le fer est dans l'axe du regard : une pointe en avant, l'autre en arrière.
			_box(root, Vector3(0.09, 0.09, 0.6), Vector3(0, 0.52, -0.3), cyan)
			_box(root, Vector3(0.09, 0.16, 0.1), Vector3(0, 0.46, -0.59), cyan)
			_box(root, Vector3(0.09, 0.16, 0.1), Vector3(0, 0.46, -0.01), cyan)
		"portal":
			_box(root, Vector3(0.16, 0.18, 0.42), Vector3(0, 0.02, -0.25), Tex.mat("ventre", Color(0.95, 0.95, 0.97)))
			_cyl(root, 0.05, 0.06, 0.3, Vector3(0, 0.02, -0.6), true, Tex.mat("", Color(0.1, 0.1, 0.12)))
			_sphere(root, 0.07, Vector3(0, 0.02, -0.76), Tex.mat("", Color(0.3, 0.7, 1.0), Vector3.ONE, false))
			_box(root, Vector3(0.05, 0.16, 0.08), Vector3(0, -0.12, -0.12), Tex.mat("", Color(0.1, 0.1, 0.12)))
		_:
			_box(root, Vector3(0.1, 0.1, 0.5), Vector3(0, 0, -0.25), metal)
	return root


## L'Insectoglaive : hampe laquée cerclée d'or, lame de taille à un seul tranchant,
## contre-lame au talon, et l'insecte posé sur la hampe.
static func _glaive(root: Node3D) -> void:
	var lacquer: Material = Tex.mat("bois", Color(0.42, 0.32, 0.6))
	var gold: Material = Tex.mat("or")
	var steel: Material = Tex.mat("metal", Color(1.5, 1.9, 2.1))
	var edge: Material = Tex.mat("", Color(0.75, 1.0, 1.0), Vector3.ONE, false)
	var chitin: Material = Tex.mat("ecailles", Color(0.5, 0.95, 0.25))
	var chitin_dark: Material = Tex.mat("ecailles", Color(0.2, 0.5, 0.15))

	# Hampe (de z = +0,8 à z = -1,2), poignée gainée, viroles d'or
	_cyl(root, 0.026, 0.026, 2.0, Vector3(0, 0, -0.2), true, lacquer)
	_cyl(root, 0.036, 0.036, 0.42, Vector3(0, 0, 0.0), true, Tex.mat("toile", Color(0.7, 0.18, 0.2), Vector3(1, 4, 1)))
	for z in [-0.26, 0.26, -0.8, 0.72]:
		_cyl(root, 0.044, 0.044, 0.05, Vector3(0, 0, z), true, gold)

	# Garde : douille d'or et deux mandibules qui enserrent le pied de la lame
	_cyl(root, 0.05, 0.06, 0.14, Vector3(0, 0, -1.16), true, gold)
	for side in [-1.0, 1.0]:
		var mandible := _prism(root, 0.07, 0.24, 0.04, Vector3(0, side * 0.12, -1.24), gold, 0.5)
		mandible.rotate_object_local(Vector3.FORWARD, side * 0.5)

	# Lame : dos droit, tranchant clair, pointe effilée
	_box(root, Vector3(0.03, 0.17, 0.62), Vector3(0, 0.03, -1.52), steel)
	_box(root, Vector3(0.034, 0.035, 0.62), Vector3(0, -0.06, -1.52), edge)
	_prism(root, 0.17, 0.36, 0.03, Vector3(0, 0.03, -2.01), steel, 1.0)
	_box(root, Vector3(0.034, 0.03, 0.4), Vector3(0, 0.03, -2.01), edge).rotation.x = 0.44  # le tranchant remonte vers la pointe
	# Ergot au dos de la lame
	var spur := _prism(root, 0.12, 0.2, 0.03, Vector3(0, 0.17, -1.34), steel, 1.0)
	spur.rotate_object_local(Vector3.FORWARD, 1.9)  # pointe vers le haut et l'arrière

	# Contre-lame au talon
	_cyl(root, 0.04, 0.05, 0.1, Vector3(0, 0, 0.85), true, gold)
	var butt := _prism(root, 0.11, 0.34, 0.028, Vector3(0, 0, 1.07), steel, 0.5)
	butt.rotate_object_local(Vector3.FORWARD, PI)  # pointe vers l'arrière

	# L'insecte, agrippé à la hampe devant la poignée
	var bug := Node3D.new()
	bug.position = Vector3(0, 0.06, -0.5)
	root.add_child(bug)
	_box(bug, Vector3(0.075, 0.07, 0.2), Vector3(0, 0.01, 0.13), chitin)            # abdomen
	_box(bug, Vector3(0.05, 0.05, 0.08), Vector3(0, 0.0, 0.26), chitin_dark)        # dard
	_box(bug, Vector3(0.095, 0.085, 0.11), Vector3(0, 0.02, -0.03), chitin_dark)    # thorax
	_sphere(bug, 0.05, Vector3(0, 0.02, -0.12), chitin)                             # tête
	var eye: Material = Tex.mat("", Color(1.0, 0.25, 0.15), Vector3.ONE, false)
	var wing: Material = Tex.mat("", Color(0.82, 1.0, 0.95), Vector3.ONE, false)
	for side in [-1.0, 1.0]:
		_box(bug, Vector3(0.022, 0.022, 0.022), Vector3(side * 0.035, 0.04, -0.15), eye)
		_box(bug, Vector3(0.012, 0.012, 0.1), Vector3(side * 0.02, 0.05, -0.2), chitin_dark).rotation.x = 0.5  # antenne
		var w := _box(bug, Vector3(0.24, 0.008, 0.09), Vector3(side * 0.14, 0.085, 0.05), wing)
		w.rotation = Vector3(0.0, side * 0.35, side * 0.45)
		for z in [-0.06, 0.02, 0.1]:
			_box(bug, Vector3(0.07, 0.012, 0.012), Vector3(side * 0.06, -0.035, z), chitin_dark).rotation.z = side * 0.6  # patte


## Prisme triangulaire couché : lame plate dans le plan vertical, pointe vers -Z.
## `skew` : 0,5 = pointe centrée ; 1 = pointe alignée sur le dos (haut) de la lame.
static func _prism(parent: Node3D, width: float, length: float, thickness: float, pos: Vector3, mat: Material, skew: float) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := PrismMesh.new()
	mesh.size = Vector3(width, length, thickness)
	mesh.left_to_right = skew
	m.mesh = mesh
	# Largeur du prisme → +Y, pointe → -Z, épaisseur → X.
	m.transform = Transform3D(Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT), pos)
	m.material_override = mat
	parent.add_child(m)
	return m


static func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
	return m


## Cylindre d'axe Y, ou couché le long de Z si `along_z`.
static func _cyl(parent: Node3D, top: float, bottom: float, height: float, pos: Vector3, along_z: bool, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 8
	mesh.rings = 1
	m.mesh = mesh
	m.position = pos
	if along_z:
		m.rotation.x = -PI / 2.0  # le « haut » du cylindre pointe vers -Z
	m.material_override = mat
	parent.add_child(m)
	return m


static func _sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
	return m
