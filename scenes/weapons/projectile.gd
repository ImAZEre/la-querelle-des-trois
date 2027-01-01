extends RigidBody3D
## Roquette ou grenade. Chaque poste simule sa copie ; seul le serveur décide
## de la détonation et des dégâts, puis l'annonce à tous.
## Les projectiles traversent les portails, et deux projectiles qui se heurtent
## détonent sur-le-champ : tirer sur une grenade la fait sauter avant sa mèche.

const LIFETIME := 6.0
const Blast := preload("res://scripts/blast.gd")

var kind: String = "rocket"
var damage: float = 40.0
var radius: float = 5.0
var fuse: float = 0.0
var attacker_id: int = 0
var bouncing: bool = false
var _alive: bool = true
var _age: float = 0.0
var _mesh: MeshInstance3D


func setup(p_kind: String, vel: Vector3, params: Dictionary, p_attacker: int) -> void:
	kind = p_kind
	linear_velocity = vel
	attacker_id = p_attacker
	damage = float(params.get("damage", 40.0))
	radius = float(params.get("radius", 5.0))
	fuse = float(params.get("fuse", 0.0))
	bouncing = bool(params.get("bounce", false))
	if bouncing:
		var mat := PhysicsMaterial.new()
		mat.bounce = 0.6
		physics_material_override = mat
	continuous_cd = true


func _ready() -> void:
	add_to_group("projectiles")
	collision_layer = 4
	collision_mask = 1 | 2 | 4  # décor, duellistes, autres projectiles
	gravity_scale = 1.6 if kind == "grenade" else 0.12
	contact_monitor = true
	max_contacts_reported = 4
	body_entered.connect(_on_body_entered)

	_mesh = MeshInstance3D.new()
	if kind == "grenade":
		var s := SphereMesh.new()
		s.radius = 0.3
		s.height = 0.6
		s.radial_segments = 8
		s.rings = 4
		_mesh.mesh = s
		_mesh.material_override = Tex.mat("ecailles", Color(0.25, 0.5, 0.22))
	elif kind == "fireball":
		var f := SphereMesh.new()
		f.radius = 0.55
		f.height = 1.1
		f.radial_segments = 8
		f.rings = 4
		_mesh.mesh = f
		_mesh.material_override = Tex.mat("", Color(1.0, 0.45, 0.1), Vector3.ONE, false)
	else:
		var b := BoxMesh.new()
		b.size = Vector3(0.3, 0.3, 0.9)
		_mesh.mesh = b
		_mesh.material_override = Tex.mat("rayures", Color.WHITE, Tex.BOX_UV, false)
		lock_rotation = true
		_aim_mesh()
	add_child(_mesh)

	var col := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = 0.3
	col.shape = shape
	add_child(col)


func _process(delta: float) -> void:
	_age += delta
	if kind == "grenade":
		# La mèche qui s'épuise : l'orbe palpite de plus en plus vite.
		var urgency := clampf(_age / maxf(fuse, 0.1), 0.0, 1.0)
		_mesh.scale = Vector3.ONE * (1.0 + 0.25 * absf(sin(_age * (6.0 + 22.0 * urgency))))
	if (fuse > 0.0 and _age >= fuse) or _age >= LIFETIME:
		_explode()


## La roquette pointe dans le sens de sa course.
func _aim_mesh() -> void:
	if kind != "rocket" or linear_velocity.length() < 0.1:
		return
	var dir := linear_velocity.normalized()
	_mesh.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.99 else Vector3.RIGHT)


## Passage par les portails : qui va toucher la paroi dans l'ovale d'un portail
## ressort par l'autre, avec son élan.
func _physics_process(delta: float) -> void:
	if not _alive:
		return
	for pair in get_tree().get_nodes_in_group("portal_pairs"):
		var out: Array = pair.warp(global_position, linear_velocity, delta)
		if out.is_empty():
			continue
		global_position = out[0]
		linear_velocity = out[1]
		_aim_mesh()
		return


## Détonation immédiate (serveur), mèche ou non.
func detonate() -> void:
	_explode()


func is_live() -> bool:
	return _alive


func _on_body_entered(body: Node) -> void:
	if not _alive:
		return
	if body.is_in_group("projectiles"):
		# Deux projectiles se heurtent : ils sautent ensemble. Le serveur seul en
		# décide ; ailleurs, les copies attendent son annonce.
		if multiplayer.is_server():
			body.detonate()
			_explode()
		return
	if kind == "grenade":
		return  # la grenade rebondit et attend sa mèche
	if body is CharacterBody3D and body.get("peer_id") == attacker_id and _age < 0.15:
		return
	if kind == "fireball" and body.is_in_group("bosses"):
		return  # le boss ne se brûle pas à son propre feu
	_explode()


func _explode() -> void:
	if not _alive:
		return
	_alive = false
	if not multiplayer.is_server():
		# Copie locale : on la cache, le serveur annoncera l'explosion.
		visible = false
		set_process(false)
		return
	Blast.apply(self, radius, damage, attacker_id)
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.explode_projectile(name, global_position, radius)
	else:
		queue_free()
