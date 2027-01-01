extends RefCounted
## Couronne en boîtes, partagée par l'enjeu du mode La Couronne et par le Roi Dragon.


static func build() -> Node3D:
	var gold: Material = Tex.mat("or", Color.WHITE, Tex.BOX_UV)
	var gem: Material = Tex.mat("", Color(0.9, 0.15, 0.25), Vector3.ONE, false)
	var root := Node3D.new()
	_box(root, Vector3(0.5, 0.12, 0.5), Vector3.ZERO, gold)
	for x in [-0.2, 0.2]:
		for z in [-0.2, 0.2]:
			_box(root, Vector3(0.1, 0.24, 0.1), Vector3(x, 0.15, z), gold)
	for side in [-1.0, 1.0]:
		_box(root, Vector3(0.1, 0.08, 0.04), Vector3(0, 0.0, side * 0.26), gem)
	return root


static func _box(root: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	root.add_child(m)
