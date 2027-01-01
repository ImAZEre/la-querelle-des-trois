extends Area3D
## Embouchure d'un tuyau vert. Le duelliste qui s'y pose ressort à l'instant par
## l'autre tuyau, projeté vers le haut. Arbitré par le serveur.

const EJECT_UP := 12.0       ## assez pour retomber à côté, sans dégât de chute
const EJECT_OUT := 6.0       ## poussée vers le centre de l'arène : on ne retombe pas dans le tuyau
const COOLDOWN := 0.8        ## entre deux passages d'un même duelliste
const LOCK_TIME := 3.0       ## durée maximale du verrou sur le tuyau d'arrivée

var other: Area3D
var top: float = 3.2         ## hauteur de l'embouchure au-dessus du sol


func _ready() -> void:
	collision_layer = 0
	collision_mask = 2
	monitoring = true
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 1.0
	shape.height = 1.2
	col.shape = shape
	col.position = Vector3(0, top + 0.6, 0)
	add_child(col)
	body_exited.connect(_on_body_exited)


## Où l'on ressort de ce tuyau.
func exit_position() -> Vector3:
	return global_position + Vector3.UP * (top + 0.15)


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or not is_instance_valid(other):
		return
	var now := Time.get_ticks_msec() / 1000.0
	for body in get_overlapping_bodies():
		if not body.is_in_group("players") or body.dead:
			continue
		if now < float(body.get_meta("pipe_cd", 0.0)):
			continue
		# Celui qui vient d'arriver par ce tuyau doit d'abord en sortir.
		if int(body.get_meta("pipe_lock", 0)) == get_instance_id() and now < float(body.get_meta("pipe_lock_until", 0.0)):
			continue
		body.set_meta("pipe_cd", now + COOLDOWN)
		body.set_meta("pipe_lock", other.get_instance_id())
		body.set_meta("pipe_lock_until", now + LOCK_TIME)
		var exit_pos: Vector3 = other.exit_position()
		var inward := Vector3(-exit_pos.x, 0.0, -exit_pos.z).normalized()
		body.server_teleport(exit_pos, Vector3.UP * EJECT_UP + inward * EJECT_OUT, true)


func _on_body_exited(body: Node) -> void:
	if int(body.get_meta("pipe_lock", 0)) == get_instance_id():
		body.set_meta("pipe_lock", 0)
