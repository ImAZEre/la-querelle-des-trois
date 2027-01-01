extends Node3D
## Paire de portails d'un joueur : entrée (0, bleue) et sortie (1, orangée).
## Le passage des duellistes est arbitré par le serveur, qui ordonne la téléportation
## au poste concerné. Les projectiles, eux, traversent sur chaque poste (voir warp()).

const COLORS := [Color(0.2, 0.5, 1.0, 0.85), Color(1.0, 0.5, 0.1, 0.85)]
## Dans le repère d'un portail, l'axe -Z sort de la paroi et la paroi est à z = +0,6.
const SURFACE_Z := 0.6
const RADIUS_X := 1.1
const RADIUS_Y := 1.5
const MIN_EXIT_SPEED := 3.0

var portals: Array = [null, null]
var _rings: Array = [null, null]
var _time: float = 0.0


func _ready() -> void:
	add_to_group("portal_pairs")


func place(slot: int, pos: Vector3, normal: Vector3) -> void:
	slot = clampi(slot, 0, 1)
	if is_instance_valid(portals[slot]):
		portals[slot].queue_free()
	normal = normal.normalized()
	var area := Area3D.new()
	area.collision_layer = 0
	area.collision_mask = 2
	area.monitoring = true
	add_child(area)
	# L'axe -Z du portail sort de la paroi.
	var up := Vector3.UP if absf(normal.y) < 0.9 else Vector3.FORWARD
	area.look_at_from_position(pos + normal * SURFACE_Z, pos + normal * 2.0, up)

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(2.2, 3.0, 0.9)
	col.shape = shape
	area.add_child(col)

	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 0.06
	disc.radial_segments = 16
	disc.rings = 1
	var outer := MeshInstance3D.new()
	outer.mesh = disc
	outer.rotation.x = PI / 2.0
	outer.scale = Vector3(RADIUS_X, 1.0, RADIUS_Y)
	outer.position = Vector3(0, 0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = COLORS[slot]
	outer.material_override = mat
	area.add_child(outer)
	var inner := MeshInstance3D.new()
	inner.mesh = disc
	inner.rotation.x = PI / 2.0
	inner.position = Vector3(0, 0, 0.44)
	var inner_mat: StandardMaterial3D = mat.duplicate()
	inner_mat.albedo_color = COLORS[slot].lerp(Color(1, 1, 1, 0.9), 0.6)
	inner.material_override = inner_mat
	area.add_child(inner)

	area.body_entered.connect(_on_body_entered.bind(slot))
	portals[slot] = area
	_rings[slot] = inner
	Fx.burst(self, pos + normal * SURFACE_Z, 1.6, COLORS[slot], 0.3)
	Sfx.play_at("portail", pos)


func _process(delta: float) -> void:
	_time += delta
	for i in 2:
		if is_instance_valid(_rings[i]):
			var k := 0.62 + 0.1 * sin(_time * 4.0 + i * PI)
			_rings[i].scale = Vector3(RADIUS_X * k, 1.0, RADIUS_Y * k)


func _on_body_entered(body: Node, from_slot: int) -> void:
	if not multiplayer.is_server() or not body.is_in_group("players"):
		return
	var dest: Area3D = portals[1 - from_slot]
	if not is_instance_valid(dest):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if float(body.get_meta("portal_cd", 0.0)) > now:
		return
	body.set_meta("portal_cd", now + 0.6)
	var out := -dest.global_transform.basis.z
	var exit_pos := dest.global_position + out * 1.4 - Vector3.UP * 0.95 * (1.0 - absf(out.y))
	var speed: float = maxf(body.velocity.length(), 9.0)
	body.server_teleport(exit_pos, out * speed)


## Passage d'un projectile. S'il s'apprête à toucher la paroi dans l'ovale de l'un
## des deux portails, renvoie [position, vitesse] à la sortie de l'autre ; sinon [].
## Il ressort comme d'un miroir tourné d'un demi-tour : même écart au centre, même
## élan, et l'angle d'entrée devient l'angle de sortie.
func warp(pos: Vector3, vel: Vector3, delta: float) -> Array:
	if not is_instance_valid(portals[0]) or not is_instance_valid(portals[1]):
		return []
	for slot in 2:
		var src: Area3D = portals[slot]
		var dst: Area3D = portals[1 - slot]
		var lp := src.to_local(pos)
		var lv := src.global_transform.basis.inverse() * vel
		if lv.z <= 0.0:
			continue  # il s'éloigne de la paroi
		# Trop loin pour toucher d'ici un pas et demi, ou déjà derrière la paroi.
		if lp.z > SURFACE_Z + 0.1 or lp.z + lv.z * delta * 1.5 < SURFACE_Z - 0.4:
			continue
		# Point où il atteindra la paroi (au plus un pas et demi plus loin).
		var hit := lp + lv * clampf((SURFACE_Z - lp.z) / lv.z, 0.0, delta * 1.5)
		if (hit.x / RADIUS_X) ** 2 + (hit.y / RADIUS_Y) ** 2 > 1.0:
			continue
		var out_pos := dst.to_global(Vector3(-hit.x, hit.y, SURFACE_Z - 0.5))
		var out_vel := dst.global_transform.basis * Vector3(-lv.x, lv.y, -maxf(lv.z, MIN_EXIT_SPEED))
		Fx.burst(self, pos, 1.0, COLORS[slot], 0.25)
		Fx.burst(self, out_pos, 1.0, COLORS[1 - slot], 0.25)
		Sfx.play_at("teleport", out_pos)
		return [out_pos, out_vel]
	return []
