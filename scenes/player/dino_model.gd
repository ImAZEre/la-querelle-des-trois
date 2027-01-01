class_name DinoModel
extends Node3D
## Dinosaure bipède low-poly, bâti en boîtes, animé par le code (aucun squelette) :
## repos, marche/course, saut, paravoile, attaque, coup reçu, trépas.
## Le modèle regarde vers -Z ; son origine est au niveau des pattes.

const HIP_Y := 0.95
const ARM_REST := 0.9   ## bras tendus vers l'avant-bas
const ARM_UP := 2.75    ## bras levés (suspentes de la paravoile)
const FLASH_TIME := 0.3 ## durée de l'éclair rouge quand un coup porte

## Voile rouge posé sur tout le dinosaure le temps de l'éclair. Un seul matériau
## pour tous, et rien du tout hors de l'éclair : coût nul le reste du temps.
static var _flash_mat: StandardMaterial3D

var _hips: Node3D
var _head: Node3D
var _jaw: Node3D
var _arm_l: Node3D
var _arm_r: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _tail: Array[Node3D] = []
var _hand: Node3D
var _glider: Node3D
var _weapon: Node3D
var _weapon_id := ""
var _slash_dir := 1.0  ## sens de la taille de l'Insectoglaive, alterné à chaque coup

var _time := 0.0
var _phase := 0.0
var _air_w := 0.0
var _glide_w := 0.0
var _attack_t := 0.0   ## 1 → 0 pendant l'attaque
var _hurt_t := 0.0
var _flash_t := 0.0    ## temps d'éclair rouge restant
var _death_t := -1.0   ## < 0 : vivant ; sinon progression de la chute
var _look_pitch := 0.0


func build(color: Color) -> void:
	var skin: Material = Tex.mat("ecailles", color, Tex.BOX_UV)
	var dark: Material = Tex.mat("ecailles", color.darkened(0.4), Tex.BOX_UV)
	var belly: Material = Tex.mat("ventre", color.lerp(Color(1.0, 0.95, 0.8), 0.7), Tex.BOX_UV)
	var bone: Material = Tex.mat("", Color(0.97, 0.95, 0.88))
	var black: Material = Tex.mat("", Color(0.05, 0.05, 0.06))
	var eye: Material = Tex.mat("", Color(1.0, 0.85, 0.2), Vector3.ONE, false)

	_hips = _pivot(self, Vector3(0, HIP_Y, 0.1))

	# Tronc, ventre et crête dorsale
	var torso := _pivot(_hips, Vector3(0, 0.1, -0.15))
	torso.rotation.x = 0.22
	_box(torso, Vector3(0.7, 0.75, 1.2), Vector3.ZERO, skin)
	_box(torso, Vector3(0.5, 0.2, 1.0), Vector3(0, -0.36, -0.02), belly)
	for i in 4:
		_box(torso, Vector3(0.1, 0.16, 0.18), Vector3(0, 0.44, -0.42 + i * 0.28), dark)

	# Cou et tête
	_box(_hips, Vector3(0.42, 0.6, 0.42), Vector3(0, 0.55, -0.72), skin).rotation.x = -0.35
	_head = _pivot(_hips, Vector3(0, 0.85, -0.85))
	_box(_head, Vector3(0.52, 0.42, 0.85), Vector3(0, 0.06, -0.3), skin)
	_box(_head, Vector3(0.54, 0.1, 0.3), Vector3(0, 0.3, -0.05), dark)        # arcade
	_box(_head, Vector3(0.46, 0.07, 0.6), Vector3(0, -0.17, -0.4), bone)      # dents du haut
	for side in [-1.0, 1.0]:
		_box(_head, Vector3(0.05, 0.13, 0.14), Vector3(side * 0.26, 0.14, -0.22), eye)
		_box(_head, Vector3(0.06, 0.09, 0.06), Vector3(side * 0.265, 0.14, -0.25), black)
		_box(_head, Vector3(0.06, 0.05, 0.06), Vector3(side * 0.14, 0.2, -0.7), black)  # naseau
	_jaw = _pivot(_head, Vector3(0, -0.16, 0.0))
	_box(_jaw, Vector3(0.44, 0.13, 0.72), Vector3(0, -0.09, -0.34), belly)
	_box(_jaw, Vector3(0.38, 0.06, 0.5), Vector3(0, 0.0, -0.4), bone)         # dents du bas

	# Petits bras ; la patte droite tient l'arme
	_arm_l = _pivot(_hips, Vector3(-0.4, 0.2, -0.6))
	_arm_r = _pivot(_hips, Vector3(0.4, 0.2, -0.6))
	for arm in [_arm_l, _arm_r]:
		_box(arm, Vector3(0.13, 0.42, 0.13), Vector3(0, -0.2, 0), skin)
		_box(arm, Vector3(0.16, 0.1, 0.16), Vector3(0, -0.42, 0), dark)
		arm.rotation.x = ARM_REST
	_hand = _pivot(_arm_r, Vector3(0.08, -0.42, 0))
	_hand.rotation.x = -ARM_REST  # annule l'inclinaison du bras : l'arme pointe droit devant

	# Queue en trois tronçons articulés
	var sizes := [Vector3(0.5, 0.5, 0.75), Vector3(0.36, 0.36, 0.7), Vector3(0.22, 0.22, 0.65)]
	var parent: Node3D = _hips
	var at := Vector3(0, 0.05, 0.4)
	for i in 3:
		var seg := _pivot(parent, at)
		_box(seg, sizes[i], Vector3(0, 0, sizes[i].z * 0.5), skin)
		_box(seg, Vector3(0.08, 0.12, 0.16), Vector3(0, sizes[i].y * 0.5 + 0.05, sizes[i].z * 0.5), dark)
		_tail.append(seg)
		parent = seg
		at = Vector3(0, 0, sizes[i].z - 0.04)

	# Pattes
	_leg_l = _pivot(self, Vector3(-0.3, HIP_Y, 0.1))
	_leg_r = _pivot(self, Vector3(0.3, HIP_Y, 0.1))
	for leg in [_leg_l, _leg_r]:
		_box(leg, Vector3(0.3, 0.6, 0.42), Vector3(0, -0.28, 0), skin)
		_box(leg, Vector3(0.2, 0.42, 0.2), Vector3(0, -0.68, 0.06), skin)
		_box(leg, Vector3(0.32, 0.12, 0.55), Vector3(0, -0.89, -0.12), dark)
		for toe in [-0.1, 0.0, 0.1]:
			_box(leg, Vector3(0.06, 0.07, 0.1), Vector3(toe, -0.915, -0.43), bone)

	# Paravoile, cachée tant qu'on ne plane pas
	_glider = _pivot(self, Vector3(0, 2.9, -0.1))
	var cloth: Material = Tex.mat("toile", color.lerp(Color.WHITE, 0.25), Tex.BOX_UV)
	_box(_glider, Vector3(1.5, 0.07, 1.3), Vector3.ZERO, cloth)
	for side in [-1.0, 1.0]:
		var wing := _box(_glider, Vector3(1.1, 0.07, 1.3), Vector3(side * 1.22, -0.2, 0), cloth)
		wing.rotation.z = -side * 0.4
		var line := _box(_glider, Vector3(0.025, 1.25, 0.025), Vector3(side * 0.5, -0.62, -0.2), bone)
		line.rotation.z = side * 0.12
	_glider.visible = false


## Place le visuel de l'arme dans la patte droite.
func set_weapon(id: String) -> void:
	if _weapon:
		_weapon.queue_free()
	_weapon_id = id
	_weapon = WeaponVisuals.build(id)
	_hand.add_child(_weapon)


func set_look_pitch(pitch: float) -> void:
	_look_pitch = pitch


func play_attack() -> void:
	_attack_t = 1.0
	_slash_dir = -_slash_dir


func play_hurt() -> void:
	_hurt_t = 1.0
	_flash_t = FLASH_TIME
	_set_flash(true)


func is_flashing() -> bool:
	return _flash_t > 0.0


func _set_flash(on: bool) -> void:
	if on and _flash_mat == null:
		_flash_mat = StandardMaterial3D.new()
		_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flash_mat.albedo_color = Color(1.0, 0.08, 0.05, 0.62)
	for m in find_children("*", "MeshInstance3D", true, false):
		m.material_overlay = _flash_mat if on else null


func play_death() -> void:
	if _death_t < 0.0:
		_death_t = 0.0


func reset_pose() -> void:
	_death_t = -1.0
	_attack_t = 0.0
	_hurt_t = 0.0
	if _flash_t > 0.0:
		_flash_t = 0.0
		_set_flash(false)
	rotation = Vector3.ZERO
	position = Vector3.ZERO
	scale = Vector3.ONE


## `state` : 0 = au sol, 1 = en l'air, 2 = en paravoile. `hspeed` en m/s.
func animate(delta: float, hspeed: float, state: int) -> void:
	_time += delta
	_attack_t = maxf(0.0, _attack_t - delta / 0.3)
	_hurt_t = maxf(0.0, _hurt_t - delta / 0.25)
	if _flash_t > 0.0:
		_flash_t -= delta
		if _flash_t <= 0.0:
			_set_flash(false)

	if _death_t >= 0.0:
		_death_t = minf(1.0, _death_t + delta / 0.45)
		var fall := ease(_death_t, 0.4)
		rotation.z = fall * PI * 0.5
		position.y = fall * 0.35
		_jaw.rotation.x = -0.5 * fall
		_glider.visible = false
		return

	_air_w = move_toward(_air_w, 0.0 if state == 0 else 1.0, delta * 7.0)
	_glide_w = move_toward(_glide_w, 1.0 if state == 2 else 0.0, delta * 5.0)
	var ground := 1.0 - _air_w
	var run := clampf(hspeed / 9.0, 0.0, 1.4)
	if state == 0:
		_phase += hspeed * delta * 1.15
	var stride := sin(_phase)
	var breath := sin(_time * 2.0)
	var atk := sin(_attack_t * PI)

	# Pattes : foulée au sol, repliées en saut, traînantes en paravoile
	var swing := stride * 0.8 * minf(run, 1.2) * ground
	var air_leg := lerpf(0.45, -0.75, _glide_w) * _air_w
	_leg_l.rotation.x = swing + air_leg
	_leg_r.rotation.x = -swing + air_leg * 0.75

	# Tronc : rebond de course, inclinaison, fente d'attaque
	var lean := -0.1 * minf(run, 1.0) * ground + 0.12 * _air_w * (1.0 - _glide_w) - 0.6 * _glide_w - 0.35 * atk
	_hips.position.y = HIP_Y + absf(stride) * 0.07 * minf(run, 1.0) * ground + breath * 0.015
	_hips.rotation.x = lean
	_hips.rotation.z = stride * 0.05 * run * ground

	# Tête : suit le regard, compense l'inclinaison du tronc ; gueule ouverte à l'attaque
	_head.rotation.x = clampf(_look_pitch, -0.6, 0.6) - lean * 0.7 + breath * 0.02
	_jaw.rotation.x = -0.55 * atk - 0.3 * _hurt_t

	# Bras : balancier, levés sous la voile, coup porté de la patte droite
	_arm_l.rotation.x = lerpf(ARM_REST + stride * 0.3 * ground, ARM_UP, _glide_w)
	if _weapon_id == "insectoglave":
		# Glaive tenu lame haute ; la taille balaie d'un flanc à l'autre, tout le corps suit.
		var sweep := sin(_attack_t * TAU) * _slash_dir
		_arm_r.rotation.x = lerpf(ARM_REST - stride * 0.15 * ground, ARM_UP, _glide_w) + atk * 0.5
		# La patte annule l'inclinaison du bras : le balayage reste à l'horizontale.
		_hand.basis = Basis(Vector3.RIGHT, -_arm_r.rotation.x) \
				* Basis.from_euler(Vector3(0.45 * (1.0 - atk), sweep * 1.25, sweep * 0.4))
		_hips.rotation.y = sweep * 0.45
	else:
		_arm_r.rotation.x = lerpf(ARM_REST - stride * 0.3 * ground, ARM_UP, _glide_w) + atk * 1.1
		_hand.rotation = Vector3(-ARM_REST, 0.0, 0.0)
		_hips.rotation.y = 0.0

	# Queue : ondule avec la foulée, se relève en l'air
	for i in _tail.size():
		_tail[i].rotation.y = sin(_phase - i * 0.7) * 0.22 * minf(run, 1.0) * ground + sin(_time * 1.3 - i * 0.8) * 0.07
		_tail[i].rotation.x = 0.12 * _air_w + breath * 0.02

	_glider.visible = _glide_w > 0.02
	_glider.scale = Vector3.ONE * maxf(_glide_w, 0.02)
	scale = Vector3.ONE * (1.0 + 0.1 * sin(_hurt_t * PI))


func _pivot(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


func _box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
	return m
