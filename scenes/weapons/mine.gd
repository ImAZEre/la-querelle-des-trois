extends Node3D
## Mine posée avec l'Orbe en main. Elle s'arme au bout d'une seconde, puis saute dès
## qu'un adversaire (ou le boss) s'en approche. Son poseur ne la déclenche pas, mais
## reste à portée du souffle. Seul le serveur décide de la détonation.

const Blast := preload("res://scripts/blast.gd")
const ARM_TIME := 1.0
const TRIGGER_RADIUS := 1.9
const TRIGGER_HEIGHT := 1.8
const DAMAGE := 110.0
const RADIUS := 5.0

var mine_id: int = 0
var owner_id: int = 0
var _age: float = 0.0
var _alive: bool = true
var _light: MeshInstance3D


func _ready() -> void:
	add_to_group("mines")
	_disc(0.42, 0.14, 0.07, Tex.mat("ecailles", Color(0.25, 0.42, 0.2)))
	_disc(0.24, 0.1, 0.18, Tex.mat("metal"))
	_light = _disc(0.09, 0.08, 0.26, Tex.mat("", Color(1.0, 0.15, 0.1), Vector3.ONE, false))


func _disc(disc_radius: float, height: float, y: float, mat: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = disc_radius * 0.85
	mesh.bottom_radius = disc_radius
	mesh.height = height
	mesh.radial_segments = 10
	mesh.rings = 1
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position.y = y
	m.material_override = mat
	add_child(m)
	return m


func radius() -> float:
	return RADIUS * (1.2 if GameState.has_favor(owner_id, "artificier") else 1.0)


func is_live() -> bool:
	return _alive


func is_armed() -> bool:
	return _age >= ARM_TIME


func _process(_delta: float) -> void:
	# Voyant fixe pendant l'armement, puis bref éclat régulier.
	_light.visible = not is_armed() or fmod(_age, 0.9) < 0.15


func _physics_process(delta: float) -> void:
	_age += delta
	if not _alive or not is_armed() or not multiplayer.is_server():
		return
	if not GameState.is_coop():
		for p in get_tree().get_nodes_in_group("players"):
			if p.dead or p.peer_id == owner_id:
				continue
			var d: Vector3 = p.global_position - global_position
			if absf(d.y) < TRIGGER_HEIGHT and Vector2(d.x, d.z).length() < TRIGGER_RADIUS:
				detonate()
				return
	for boss in get_tree().get_nodes_in_group("bosses"):
		if boss.surface_distance(global_position) < TRIGGER_RADIUS:
			detonate()
			return


func detonate() -> void:
	if not _alive or not multiplayer.is_server():
		return
	_alive = false
	var power := GameState.FAVOR_BLAST_MULT if GameState.has_favor(owner_id, "artificier") else 1.0
	Blast.apply(self, radius(), DAMAGE * power, owner_id)
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.explode_mine(mine_id)
