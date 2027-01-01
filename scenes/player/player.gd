extends CharacterBody3D
## Duelliste (dinosaure). Le poste propriétaire simule le déplacement ; le serveur
## arbitre dégâts, trépas et réapparitions, puis les annonce à tous.

const WALK_SPEED := 9.0
const SPRINT_MULT := 1.4
const JUMP_VELOCITY := 13.5     ## saute un bloc de 3 m avec un peu de marge
const GRAVITY := 26.0
const GROUND_ACCEL := 90.0
const AIR_ACCEL := 26.0
const AIR_DRAG := 4.0           ## frein en l'air sans commande : on garde son élan
const STAGGER_ACCEL := 5.0      ## contrôle réduit juste après un coup : le recul porte loin
const STAGGER_TIME := 0.55
const GLIDE_SINK := 2.2         ## vitesse de chute sous la paravoile
const GLIDE_SPEED := 12.0
const GLIDE_ACCEL := 30.0
const MOUSE_SENS := 0.0025
const PAD_LOOK_SENS := 2.8     ## rad/s à fond de stick (visée manette)
const PAD_DEADZONE := 0.22     ## zone morte du stick droit
const EYE_HEIGHT := 1.6
const TP_PIVOT_HEIGHT := 2.4    ## pivot rehaussé à la 3e personne : le viseur passe au-dessus du dinosaure
const TP_DISTANCE := 6.0
const VIEWMODEL_POS := Vector3(0.34, -0.3, -0.55)
const FALL_SAFE_HEIGHT := 9.0        ## 3 blocs : en deçà, la chute est sans conséquence
const FALL_TOLERANCE := 0.25         ## descendre d'exactement 3 blocs ne blesse pas
const FALL_DAMAGE_PER_METER := 4.0   ## par mètre au-delà des 3 blocs (12 par bloc)
const ATTACKER_MEMORY := 6.0         ## une chute ou la bordure profite au dernier agresseur, ce délai durant
const NAME_HEIGHT := 2.75
const DAMAGE_NUMBER_HEIGHT := 3.3    ## le chiffre des dégâts naît juste au-dessus de l'étiquette de nom
const NAME_OWN_SCALE := 0.7          ## la sienne (3e personne) : plus petite, plus haute, translucide,
const NAME_OWN_LIFT := 1.0           ## pour ne masquer ni le viseur ni les annonces
const NAME_NEAR := 10.0              ## au-delà, l'étiquette grossit pour rester lisible…
const NAME_MAX_SCALE := 4.0          ## …jusqu'à cette limite

const WEAPON_ORDER: Array[String] = ["pan", "bazooka", "grenade", "firework", "insectoglave", "pickaxe", "portal"]
const MELEE_WEAPONS: Array[String] = ["pan", "insectoglave", "pickaxe"]
const WEAPON_SCRIPTS := {
	"pan": preload("res://scripts/weapons/weapon_pan.gd"),
	"bazooka": preload("res://scripts/weapons/weapon_bazooka.gd"),
	"grenade": preload("res://scripts/weapons/weapon_grenade.gd"),
	"firework": preload("res://scripts/weapons/weapon_firework.gd"),
	"insectoglave": preload("res://scripts/weapons/weapon_insectoglave.gd"),
	"pickaxe": preload("res://scripts/weapons/weapon_pickaxe.gd"),
	"portal": preload("res://scripts/weapons/weapon_portal.gd"),
}
## Une teinte par duelliste, jusqu'à huit.
const COLORS: Array[Color] = [
	Color(0.85, 0.3, 0.22), Color(0.25, 0.55, 0.95), Color(0.35, 0.8, 0.3), Color(0.98, 0.8, 0.2),
	Color(0.68, 0.36, 0.9), Color(0.2, 0.85, 0.85), Color(1.0, 0.55, 0.75), Color(0.96, 0.52, 0.12),
]
const MINE_REACH := 1.1              ## la mine se pose juste devant soi
const MINE_DROP := 2.5               ## et au plus à cette profondeur sous les pieds
const PAN_BOSS_DAMAGE := 10.0        ## la poêle ne blesse pas un duelliste, mais elle entame le boss
## Bruit de chaque arme quand on s'en sert (la fusée a le sien à l'envol).
const WEAPON_SOUNDS := {
	"pan": "poele",
	"bazooka": "tromblon",
	"grenade": "orbe",
	"insectoglave": "glaive",
	"pickaxe": "pioche",
	"portal": "portail_tir",
}
const LAND_SOUND_HEIGHT := 2.0       ## on n'entend l'atterrissage qu'au-delà de cette chute

## Ce duelliste vient d'encaisser `amount` points de dégâts (émis sur tous les postes).
signal damaged(amount: float)

@export var peer_id: int = 1
var color_index: int = 0

var anim_state: int = 0  ## 0 = au sol, 1 = en l'air, 2 = en paravoile
var weapon_id: String = "pan": set = _set_weapon_id

var health: float = GameState.MAX_HEALTH
var dead: bool = false
var third_person: bool = false   ## préférence du joueur (touche « Changer de point de vue »)
var held_block_type: int = -1    ## serveur : dernier type de bloc miné à la pioche

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var model: DinoModel = $Model
@onready var name_label: Label3D = $NameLabel
@onready var collision: CollisionShape3D = $CollisionShape3D

var _local: bool = false
var _yaw: float = 0.0
var _pitch: float = 0.0
var _stagger: float = 0.0
var _coyote: float = 0.0
var _jump_buffer: float = 0.0
var _cam_dist: float = 0.0
var _dead_time: float = 0.0
var _respawn_token: int = 0
var _last_pos: Vector3
var _remote_speed: float = 0.0
var _weapons: Dictionary = {}
var _current_weapon: WeaponBase
var _viewmodel: Node3D
var _vm_kick: float = 0.0
var _vm_bob: float = 0.0
var _sync_acc: float = 0.0
var _vm_slash_dir: float = 1.0
var _airborne: bool = false
var _air_jump_ready: bool = false    ## second saut de la faveur « Ailes de Cour »
var _fall_peak_y: float = 0.0        ## plus haut point atteint depuis le dernier appui (ou la fin du vol plané)
var speed_boost_left: float = 0.0    ## élan gagné sur une querelle, en secondes restantes
var _rocket_flight: bool = false     ## propulsé par la fusée : pas de dégâts à l'atterrissage
var _last_attacker_id: int = 0       ## serveur
var _last_attacker_msec: int = 0     ## serveur


func _enter_tree() -> void:
	set_multiplayer_authority(peer_id)


func _ready() -> void:
	add_to_group("players")
	GameState.ensure_player(peer_id)
	var pname: String = NetworkManager.player_names.get(peer_id, "Duelliste")
	GameState.player_stats[peer_id]["name"] = pname

	_local = is_multiplayer_authority()
	var color := COLORS[color_index % COLORS.size()]
	model.build(color)
	name_label.text = pname
	name_label.modulate = color.lerp(Color.WHITE, 0.55)
	name_label.outline_modulate = Color(0.05, 0.04, 0.03)
	if _local:
		name_label.modulate.a = 0.75
		name_label.outline_modulate.a = 0.75
	name_label.position.y = NAME_HEIGHT

	var holder := Node.new()
	holder.name = "Weapons"
	add_child(holder)
	for id in WEAPON_ORDER:
		var w: WeaponBase = WEAPON_SCRIPTS[id].new()
		w.name = id
		holder.add_child(w)
		w.setup(self)
		_weapons[id] = w
	if not is_unlocked(weapon_id):
		for id in WEAPON_ORDER:
			if is_unlocked(id):
				weapon_id = id
				break
	_current_weapon = _weapons[weapon_id]

	camera.current = _local
	name_label.visible = not _local  # la sienne ne paraît qu'à la 3e personne (voir _update_camera)
	_fall_peak_y = global_position.y
	if _local:
		_viewmodel = Node3D.new()
		_viewmodel.position = VIEWMODEL_POS
		camera.add_child(_viewmodel)
		_yaw = rotation.y
		if not GameState.input_blocked():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_refresh_weapon_visuals()
	_last_pos = global_position


# --- Armes -------------------------------------------------------------------

func is_unlocked(id: String) -> bool:
	return GameState.is_weapon_unlocked_for(peer_id, id)


func equip(id: String) -> void:
	if not _weapons.has(id) or not is_unlocked(id):
		return
	if id != weapon_id and _local:
		Sfx.play_ui("arme", -8.0)
	weapon_id = id
	_current_weapon = _weapons[id]


func _cycle_weapon(step: int) -> void:
	var idx := WEAPON_ORDER.find(weapon_id)
	for _i in WEAPON_ORDER.size():
		idx = posmod(idx + step, WEAPON_ORDER.size())
		if is_unlocked(WEAPON_ORDER[idx]):
			equip(WEAPON_ORDER[idx])
			return


func _set_weapon_id(value: String) -> void:
	if value == weapon_id:
		return
	weapon_id = value
	if is_node_ready():
		_refresh_weapon_visuals()


func _refresh_weapon_visuals() -> void:
	model.set_weapon(weapon_id)
	if _viewmodel:
		for c in _viewmodel.get_children():
			c.queue_free()
		_viewmodel.add_child(WeaponVisuals.build(weapon_id))


func get_current_weapon_name() -> String:
	return GameState.WEAPON_NAMES.get(weapon_id, "—")


func get_weapon(id: String) -> WeaponBase:
	return _weapons.get(id) as WeaponBase


## Point de départ et direction des tirs : le pivot de caméra, donc le centre de l'écran,
## à la 1re comme à la 3e personne.
func get_aim_origin() -> Vector3:
	return head.global_position


func get_aim_direction() -> Vector3:
	return -head.global_transform.basis.z


# --- Entrées (poste propriétaire) --------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not _local or GameState.input_blocked():
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if event is InputEventMouseButton and event.pressed:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			return
		# Manette : on joue sans avoir à cliquer pour « capturer » la souris.
		if not (event is InputEventJoypadButton or event is InputEventJoypadMotion):
			return
	if event is InputEventMouseMotion:
		_yaw -= event.relative.x * MOUSE_SENS
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENS, deg_to_rad(-85.0), deg_to_rad(85.0))
		rotation.y = _yaw
		head.rotation.x = _pitch
		return
	if event.is_action_pressed("toggle_view"):
		third_person = not third_person
	elif event.is_action_pressed("weapon_next"):
		_cycle_weapon(1)
	elif event.is_action_pressed("weapon_prev"):
		_cycle_weapon(-1)
	else:
		for i in WEAPON_ORDER.size():
			if event.is_action_pressed("weapon_%d" % (i + 1)):
				equip(WEAPON_ORDER[i])
				return


func _physics_process(delta: float) -> void:
	if not _local or dead:
		return
	var blocked: bool = GameState.input_blocked()
	var on_floor := is_on_floor()
	_stagger = maxf(0.0, _stagger - delta)
	speed_boost_left = maxf(0.0, speed_boost_left - delta)
	_coyote = 0.12 if on_floor else maxf(0.0, _coyote - delta)
	_jump_buffer = maxf(0.0, _jump_buffer - delta)
	if on_floor:
		_air_jump_ready = true
	if not blocked and Input.is_action_just_pressed("jump"):
		_jump_buffer = 0.12

	var gliding := false
	if _jump_buffer > 0.0 and _coyote > 0.0:
		velocity.y = JUMP_VELOCITY
		_jump_buffer = 0.0
		_coyote = 0.0
		Sfx.play_at("saut", global_position, -6.0)
	elif _jump_buffer > 0.0 and not on_floor and _air_jump_ready and GameState.has_favor(peer_id, "ailes"):
		_air_jump_ready = false
		_jump_buffer = 0.0
		velocity.y = JUMP_VELOCITY
		_fall_peak_y = global_position.y  # la chute se compte à nouveau d'ici
		_net_air_jump_fx.rpc()
	elif not on_floor:
		gliding = not blocked and not GameState.in_course() and Input.is_action_pressed("glide") and velocity.y <= 0.0
		if gliding:
			velocity.y = move_toward(velocity.y, -GLIDE_SINK, 60.0 * delta)
		else:
			velocity.y -= GRAVITY * delta

	if not blocked:
		_apply_gamepad_look(delta)

	var input_dir := Vector2.ZERO
	if not blocked:
		input_dir = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (global_transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	var speed := WALK_SPEED
	if gliding:
		speed = GLIDE_SPEED
	elif not blocked and Input.is_action_pressed("sprint"):
		speed *= SPRINT_MULT
	if speed_boost_left > 0.0:
		speed *= GameState.KILL_SPEED_MULT
	if GameState.crown_holder == peer_id:
		speed *= GameState.CROWN_SPEED_MULT
	if GameState.has_favor(peer_id, "celerite"):
		speed *= GameState.FAVOR_SPEED_MULT

	var accel := GROUND_ACCEL
	if _stagger > 0.0:
		accel = STAGGER_ACCEL
	elif gliding:
		accel = GLIDE_ACCEL
	elif not on_floor:
		accel = AIR_ACCEL if direction != Vector3.ZERO else AIR_DRAG
	var hv := Vector2(velocity.x, velocity.z).move_toward(Vector2(direction.x, direction.z) * speed, accel * delta)
	velocity.x = hv.x
	velocity.z = hv.y

	move_and_slide()
	anim_state = 2 if gliding else (0 if is_on_floor() else 1)
	_track_fall(gliding)
	_sync_acc += delta
	if _sync_acc >= 0.05:
		_sync_acc = 0.0
		_net_state.rpc(global_position, rotation.y, head.rotation.x, anim_state, weapon_id)

	# Souris capturée, ou manette branchée : on peut faire feu.
	if not blocked and _current_weapon and _can_combat_input():
		var primary := Input.is_action_pressed("fire")
		if primary:
			_use_weapon(false)
		elif weapon_id == "grenade":
			# Une mine par appui : on n'en sème pas en gardant le doigt dessus.
			if Input.is_action_just_pressed("mine") or Input.is_action_just_pressed("alt_fire"):
				_use_weapon(true)
		elif Input.is_action_pressed("alt_fire"):
			_use_weapon(true)

	if global_position.y < (-14.0 if GameState.is_coop() else -40.0):
		call_server(&"request_suicide")


func _use_weapon(alt: bool) -> void:
	if is_unlocked(weapon_id) and _current_weapon.try_fire(alt):
		_vm_kick = 1.0
		_vm_slash_dir = -_vm_slash_dir
		_net_attack_anim.rpc()


## Change d'arme si celle en main vient d'être retirée (étapes de la co-op).
func drop_locked_weapon() -> void:
	if not _local or is_unlocked(weapon_id):
		return
	for id in WEAPON_ORDER:
		if is_unlocked(id):
			equip(id)
			return


## Point du sol où poser une mine ; Vector3.INF s'il n'y en a pas.
func find_mine_spot() -> Vector3:
	var space := get_world_3d().direct_space_state
	var chest := global_position + Vector3.UP
	var ahead := chest - global_transform.basis.z * MINE_REACH
	# Nez au mur : on la pose à ses pieds plutôt que de l'autre côté.
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(chest, ahead, 1)).is_empty():
		ahead = chest
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(ahead, ahead + Vector3.DOWN * (1.0 + MINE_DROP), 1))
	if hit.is_empty() or hit["normal"].y < 0.7 or hit["collider"] is AnimatableBody3D:
		return Vector3.INF
	return hit["position"]


## Visée au stick droit. Plusieurs manettes : on prend celle dont le stick bouge le plus.
func _apply_gamepad_look(delta: float) -> void:
	var look := Vector2.ZERO
	for device in Input.get_connected_joypads():
		var stick := Vector2(
			Input.get_joy_axis(device, JOY_AXIS_RIGHT_X),
			Input.get_joy_axis(device, JOY_AXIS_RIGHT_Y),
		)
		if stick.length() > look.length():
			look = stick
	var strength := look.length()
	if strength < PAD_DEADZONE:
		return
	# Zone morte radiale : au-delà du seuil, la course reprend de zéro.
	look *= (strength - PAD_DEADZONE) / ((1.0 - PAD_DEADZONE) * strength)
	_yaw -= look.x * PAD_LOOK_SENS * delta
	_pitch = clampf(_pitch - look.y * PAD_LOOK_SENS * delta, deg_to_rad(-85.0), deg_to_rad(85.0))
	rotation.y = _yaw
	head.rotation.x = _pitch


func _can_combat_input() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED or not Input.get_connected_joypads().is_empty()


## Dégâts de chute. On mesure la hauteur perdue depuis le plus haut point atteint
## en l'air ; la paravoile remet ce compte à zéro tant qu'elle est déployée, et
## un envol à la fusée dispense de tout dégât jusqu'au prochain atterrissage.
func _track_fall(gliding: bool) -> void:
	var y := global_position.y
	if is_on_floor():
		if _airborne and not _rocket_flight:
			var fall := _fall_peak_y - y
			if fall > FALL_SAFE_HEIGHT + FALL_TOLERANCE:
				call_server(&"request_fall_damage", [fall])
		if _airborne and _fall_peak_y - y > LAND_SOUND_HEIGHT:
			Sfx.play_at("chute", global_position, -4.0)
		_airborne = false
		_rocket_flight = false
		_fall_peak_y = y
	else:
		_airborne = true
		_fall_peak_y = y if gliding else maxf(_fall_peak_y, y)


## Propulsion verticale (Fusée-Festin).
func launch_up(speed: float) -> void:
	velocity.y = maxf(velocity.y, speed)
	_coyote = 0.0
	_rocket_flight = true
	_net_boost_fx.rpc()


## Élan directionnel (voltige de l'Insectoglaive).
func dash(impulse: Vector3) -> void:
	velocity.x += impulse.x
	velocity.z += impulse.z
	if impulse.y > 0.0:
		velocity.y = maxf(velocity.y, impulse.y)
	_coyote = 0.0


## Heurt d'un obstacle mobile (barres tournantes) : l'élan en cours est perdu.
func bump(impulse: Vector3) -> void:
	velocity = impulse
	_stagger = STAGGER_TIME
	_coyote = 0.0
	Sfx.play_at("poele_choc", global_position + Vector3.UP)


# --- Affichage (tous les postes) ---------------------------------------------

func _process(delta: float) -> void:
	var hspeed: float
	if _local:
		hspeed = Vector2(velocity.x, velocity.z).length()
	else:
		var moved := global_position - _last_pos
		moved.y = 0.0
		_remote_speed = lerpf(_remote_speed, moved.length() / maxf(delta, 0.0001), minf(1.0, delta * 10.0))
		hspeed = _remote_speed
	_last_pos = global_position

	if dead:
		_dead_time += delta
	var gone := dead and _dead_time > 1.3  # la dépouille s'efface après la chute
	model.set_look_pitch(head.rotation.x)
	model.animate(delta, hspeed, anim_state)

	if _local:
		_update_camera(delta, gone, hspeed)
	else:
		model.visible = not gone
	_update_name_label()


func _update_camera(delta: float, gone: bool, hspeed: float) -> void:
	# 3e personne sur demande, et d'office sous la paravoile ou au trépas.
	var want_third := third_person or anim_state == 2 or dead
	var target := TP_DISTANCE if want_third else 0.0
	_cam_dist = lerpf(_cam_dist, target, 1.0 - exp(-10.0 * delta))
	if absf(_cam_dist - target) < 0.01:
		_cam_dist = target
	head.position.y = lerpf(EYE_HEIGHT, TP_PIVOT_HEIGHT, _cam_dist / TP_DISTANCE)

	# La caméra recule jusqu'au premier obstacle, pas au travers.
	var dist := _cam_dist
	if dist > 0.05:
		var from := head.global_position
		var back := head.global_transform.basis.z
		var query := PhysicsRayQueryParameters3D.create(from, from + back * (dist + 0.4), 1)
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			dist = maxf(0.0, from.distance_to(hit["position"]) - 0.4)
	camera.position = Vector3(0, 0, dist)

	var first_person := dist < 0.9
	model.visible = not first_person and not gone
	_viewmodel.visible = first_person and not dead
	name_label.visible = not first_person and not dead

	# Arme en main à la 1re personne : balancement de marche et geste d'attaque.
	_vm_kick = maxf(0.0, _vm_kick - delta / 0.28)
	if is_on_floor():
		_vm_bob += hspeed * delta * 1.1
	var bob := Vector3(cos(_vm_bob) * 0.012, absf(sin(_vm_bob)) * 0.016, 0.0) * minf(hspeed / WALK_SPEED, 1.0)
	var swing := sin(_vm_kick * PI)
	if weapon_id == "insectoglave":
		# Lame un peu relevée, à droite du viseur ; la taille balaie l'écran d'un côté puis de l'autre.
		var sweep := sin(_vm_kick * TAU) * _vm_slash_dir
		_viewmodel.rotation = Vector3(0.1 + swing * 0.15, sweep * 0.95, sweep * 0.5)
		_viewmodel.position = VIEWMODEL_POS + bob + Vector3(-sweep * 0.2, 0.0, -swing * 0.12)
	elif weapon_id in MELEE_WEAPONS:
		_viewmodel.rotation = Vector3(-swing * 1.0, swing * 0.5, 0.0)
		_viewmodel.position = VIEWMODEL_POS + bob + Vector3(-swing * 0.15, 0.0, -swing * 0.15)
	else:
		_viewmodel.rotation = Vector3(_vm_kick * 0.3, 0.0, 0.0)
		_viewmodel.position = VIEWMODEL_POS + bob + Vector3(0.0, 0.0, _vm_kick * 0.12)


## L'étiquette de nom garde une taille lisible de loin et monte au-dessus de la paravoile.
func _update_name_label() -> void:
	if not name_label.visible:
		return
	var glide_lift := 1.0 if anim_state == 2 else 0.0
	if _local:
		name_label.scale = Vector3.ONE * NAME_OWN_SCALE
		name_label.position.y = NAME_HEIGHT + NAME_OWN_LIFT + glide_lift
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var grow := clampf(cam.global_position.distance_to(global_position) / NAME_NEAR, 1.0, NAME_MAX_SCALE)
	name_label.scale = Vector3.ONE * grow
	name_label.position.y = NAME_HEIGHT + 0.2 * (grow - 1.0) + glide_lift


@rpc("authority", "call_remote", "unreliable")
func _net_state(pos: Vector3, yaw: float, pitch: float, state: int, wid: String) -> void:
	if _local or dead:
		return
	global_position = pos
	rotation.y = yaw
	head.rotation.x = pitch
	anim_state = state
	if wid != weapon_id:
		weapon_id = wid


@rpc("authority", "call_local", "unreliable")
func _net_attack_anim() -> void:
	model.play_attack()
	if WEAPON_SOUNDS.has(weapon_id):
		Sfx.play_at(WEAPON_SOUNDS[weapon_id], global_position + Vector3.UP * 1.2)


@rpc("authority", "call_local", "unreliable")
func _net_boost_fx() -> void:
	Sfx.play_at("fusee", global_position)
	Fx.burst(get_parent(), global_position + Vector3.UP * 0.3, 2.2, Color(1.0, 0.75, 0.2, 0.8))
	Fx.burst(get_parent(), global_position + Vector3.UP * 0.3, 1.2, Color(1.0, 0.3, 0.6, 0.9), 0.5)


@rpc("authority", "call_local", "unreliable")
func _net_air_jump_fx() -> void:
	Sfx.play_at("saut", global_position, -3.0)
	Fx.burst(get_parent(), global_position, 1.0, Color(0.9, 0.95, 1.0, 0.7), 0.25)


# --- Requêtes du propriétaire vers le serveur --------------------------------

## Appelle une méthode « serveur » : directement si l'on est l'hôte, par RPC sinon.
func call_server(method: StringName, args: Array = []) -> void:
	if multiplayer.is_server():
		callv(method, args)
	else:
		callv(&"rpc_id", [1, method] + args)


func _sender_is_owner() -> bool:
	var sender := multiplayer.get_remote_sender_id()
	return sender == 0 or sender == peer_id


@rpc("any_peer", "reliable")
func request_suicide() -> void:
	if multiplayer.is_server() and _sender_is_owner():
		server_damage(maxf(health, 1.0), peer_id)  # juste ce qu'il lui restait


@rpc("any_peer", "reliable")
func request_fall_damage(distance: float) -> void:
	if not multiplayer.is_server() or dead or not _sender_is_owner():
		return
	var excess := minf(distance, 200.0) - FALL_SAFE_HEIGHT
	if excess > 0.0:
		server_hazard_damage(excess * FALL_DAMAGE_PER_METER)


@rpc("any_peer", "reliable")
func request_melee_hit(range_m: float, dmg: float, knock: float, weapon: String) -> void:
	if not multiplayer.is_server() or dead or not _sender_is_owner():
		return
	var origin := global_position
	var forward := -global_transform.basis.z
	for p in get_tree().get_nodes_in_group("players"):
		if p == self or p.dead:
			continue
		var to_p: Vector3 = p.global_position - origin
		if to_p.length() > range_m:
			continue
		var flat := Vector3(to_p.x, 0.0, to_p.z)
		if flat.length() > 0.6 and forward.dot(flat.normalized()) < 0.3:
			continue
		# En co-op, seule la poêle bouscule les alliés : de quoi les lancer par-dessus un gouffre.
		if GameState.is_coop() and weapon != "pan":
			continue
		p.server_damage(dmg, peer_id)
		# La poêle ne blesse pas : c'est son fracas qui apprend à chacun que le coup a porté.
		p.server_knock(forward * knock + Vector3.UP * knock * 0.35, peer_id, weapon == "pan")
	for boss in get_tree().get_nodes_in_group("bosses"):
		if boss.surface_distance(origin + Vector3.UP) <= range_m and boss.is_in_front(origin, forward):
			boss.server_hit(maxf(dmg, PAN_BOSS_DAMAGE), peer_id)


@rpc("any_peer", "reliable")
func request_place_mine(spot: Vector3) -> void:
	if not multiplayer.is_server() or dead or not _sender_is_owner() or not is_unlocked("grenade"):
		return
	if not spot.is_finite() or spot.distance_to(global_position) > MINE_REACH + MINE_DROP + 2.0:
		return
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.place_mine(peer_id, spot)


@rpc("any_peer", "reliable")
func request_spawn_projectile(kind: String, origin: Vector3, velocity_v: Vector3, params: Dictionary) -> void:
	if not multiplayer.is_server() or dead or not _sender_is_owner():
		return
	if kind == "grenade" and GameState.has_favor(peer_id, "artificier"):
		params = params.duplicate()
		params["damage"] = float(params.get("damage", 0.0)) * GameState.FAVOR_BLAST_MULT
		params["radius"] = float(params.get("radius", 0.0)) * 1.2
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.spawn_projectile(kind, origin, velocity_v, params, peer_id)


@rpc("any_peer", "reliable")
func request_voxel_action(place: bool, origin: Vector3, dir: Vector3, reach: float) -> void:
	if not multiplayer.is_server() or dead or not _sender_is_owner() or not is_unlocked("pickaxe"):
		return
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.voxel_action(self, place, origin, dir, reach)


@rpc("any_peer", "reliable")
func request_place_portal(slot: int, origin: Vector3, dir: Vector3, reach: float) -> void:
	if not multiplayer.is_server() or dead or not _sender_is_owner() or not is_unlocked("portal"):
		return
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.place_portal(peer_id, slot, origin, dir, reach)


# --- Arbitrage (serveur) -----------------------------------------------------

func server_damage(amount: float, attacker_id: int) -> void:
	if not multiplayer.is_server() or dead or amount <= 0.0:
		return
	if GameState.is_coop() and attacker_id != 0 and attacker_id != peer_id:
		return  # pas de tir ami
	if GameState.has_favor(peer_id, "egide") and attacker_id != peer_id:
		amount *= GameState.FAVOR_DAMAGE_TAKEN
	_note_attacker(attacker_id)
	health = maxf(0.0, health - amount)
	_net_health.rpc(health, amount)
	if health <= 0.0:
		_server_die(attacker_id)


func server_heal(amount: float) -> void:
	if not multiplayer.is_server() or dead:
		return
	health = minf(GameState.max_health_of(peer_id), health + amount)
	_net_health.rpc(health, 0.0)


## La couronne vient d'être prise : la vitalité ne dépasse plus son plafond.
func server_limit_health() -> void:
	if not multiplayer.is_server() or dead:
		return
	var cap := GameState.max_health_of(peer_id)
	if health > cap:
		health = cap
		_net_health.rpc(health, 0.0)


func server_knock(impulse: Vector3, attacker_id: int = 0, clang: bool = false) -> void:
	if multiplayer.is_server() and not dead:
		_note_attacker(attacker_id)
		_net_knock.rpc(impulse, clang)


## Dégâts sans auteur direct (chute, bordure du monde). Si un adversaire vient de
## frapper ou de projeter la victime, c'est à lui que revient le trépas éventuel.
func server_hazard_damage(amount: float) -> void:
	var recent := Time.get_ticks_msec() - _last_attacker_msec <= int(ATTACKER_MEMORY * 1000.0)
	server_damage(amount, _last_attacker_id if recent else 0)


func _note_attacker(attacker_id: int) -> void:
	if GameState.is_coop():
		return  # un allié qui bouscule n'est pas un agresseur
	if attacker_id != 0 and attacker_id != peer_id:
		_last_attacker_id = attacker_id
		_last_attacker_msec = Time.get_ticks_msec()


## `pipe` : passage par un tuyau vert (autre bruit qu'un portail).
func server_teleport(pos: Vector3, vel: Vector3, pipe: bool = false) -> void:
	if multiplayer.is_server() and not dead:
		_net_teleport.rpc(pos, vel, pipe)


## Co-op : un allié le relève là où il est tombé, à mi-vie.
func server_revive() -> void:
	if not multiplayer.is_server() or not dead:
		return
	_respawn_token += 1
	var from := global_position + Vector3.UP
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 30.0, 1))
	_net_respawn.rpc(hit.get("position", global_position) + Vector3.UP * 0.1)
	health = GameState.max_health_of(peer_id) * 0.5
	_net_health.rpc(health, 0.0)


## Réapparition au point le plus éloigné des autres duellistes.
func server_respawn() -> void:
	if not multiplayer.is_server():
		return
	_respawn_token += 1
	_last_attacker_id = 0
	var coop := get_tree().get_first_node_in_group("coop_director")
	if coop:
		_net_respawn.rpc(coop.respawn_point(peer_id))
		return
	var best := Vector3(0, 16.0, 0)
	var best_score := -1.0
	var border := get_tree().get_first_node_in_group("world_border")
	for sp in get_tree().get_nodes_in_group("spawn_points"):
		# Jamais hors de la bordure, ni si près qu'elle rattrape le revenant aussitôt.
		if border and maxf(absf(sp.global_position.x), absf(sp.global_position.z)) > border.current_half() - 3.0:
			continue
		var nearest := 1e9
		for p in get_tree().get_nodes_in_group("players"):
			if p != self and not p.dead:
				nearest = minf(nearest, p.global_position.distance_to(sp.global_position))
		if nearest > best_score:
			best_score = nearest
			best = sp.global_position
	_net_respawn.rpc(best)


func _server_die(killer_id: int) -> void:
	dead = true
	MatchManager.report_kill(killer_id, peer_id)
	if killer_id != 0 and killer_id != peer_id:
		_reward_killer(killer_id)
	_net_dead.rpc()
	_respawn_token += 1
	var token := _respawn_token
	await get_tree().create_timer(GameState.respawn_delay()).timeout
	if token == _respawn_token and dead:
		server_respawn()


## Une querelle gagnée rend 25 points de vie et donne un léger élan pendant 5 secondes.
func _reward_killer(killer_id: int) -> void:
	for p in get_tree().get_nodes_in_group("players"):
		if p.peer_id == killer_id and not p.dead:
			p.server_heal(GameState.KILL_HEAL)
			p._net_kill_reward.rpc()


# --- Annonces du serveur à tous les postes -----------------------------------

func _from_server() -> bool:
	var sender := multiplayer.get_remote_sender_id()
	return sender == 0 or sender == 1


@rpc("any_peer", "call_local", "reliable")
## `damage` : dégâts du coup qui vient de porter (0 pour un soin).
func _net_health(value: float, damage: float) -> void:
	if not _from_server():
		return
	health = value
	if damage > 0.0:
		model.play_hurt()  # éclair rouge : chacun voit que le coup a porté
		Sfx.play_at("blessure", global_position + Vector3.UP)
		# Le montant du coup : au-dessus de l'adversaire touché ; pour soi-même,
		# c'est le HUD qui l'affiche près de la vitalité (signal `damaged`).
		if not _local:
			Fx.damage_number(get_parent(), global_position + Vector3.UP * DAMAGE_NUMBER_HEIGHT, damage, Tex.tex("degat"))
		damaged.emit(damage)


@rpc("any_peer", "call_local", "reliable")
func _net_kill_reward() -> void:
	if not _from_server():
		return
	speed_boost_left = GameState.KILL_SPEED_TIME
	Fx.burst(get_parent(), global_position + Vector3.UP, 1.7, Color(0.4, 1.0, 0.45, 0.6), 0.45)


@rpc("any_peer", "call_local", "reliable")
func _net_knock(impulse: Vector3, clang: bool) -> void:
	if not _from_server():
		return
	if clang:
		Sfx.play_at("poele_choc", global_position + Vector3.UP)
	if _local and not dead:
		velocity += impulse
		_stagger = STAGGER_TIME
		_coyote = 0.0


@rpc("any_peer", "call_local", "reliable")
func _net_teleport(pos: Vector3, vel: Vector3, pipe: bool) -> void:
	if not _from_server():
		return
	var sound := "tuyau" if pipe else "teleport"
	var tint := Color(0.3, 0.9, 0.3, 0.7) if pipe else Color(0.7, 0.8, 1.0, 0.7)
	Sfx.play_at(sound, global_position)
	Sfx.play_at(sound, pos)
	Fx.burst(get_parent(), pos + Vector3.UP, 1.6, tint, 0.3)
	if _local:
		global_position = pos
		velocity = vel
		_coyote = 0.0
		_fall_peak_y = pos.y  # la chute se compte à nouveau depuis la sortie


@rpc("any_peer", "call_local", "reliable")
func _net_dead() -> void:
	if not _from_server():
		return
	dead = true
	_dead_time = 0.0
	Sfx.play_at("trepas", global_position + Vector3.UP)
	velocity = Vector3.ZERO
	anim_state = 0
	model.play_death()
	name_label.visible = false
	collision.set_deferred("disabled", true)


@rpc("any_peer", "call_local", "reliable")
func _net_respawn(pos: Vector3) -> void:
	if not _from_server():
		return
	dead = false
	health = GameState.max_health_of(peer_id)
	model.reset_pose()
	model.visible = true
	name_label.visible = not _local
	collision.set_deferred("disabled", false)
	global_position = pos
	_last_pos = pos
	speed_boost_left = 0.0
	Sfx.play_at("retour", pos, -6.0)
	if _local:
		velocity = Vector3.ZERO
		_stagger = 0.0
		_airborne = false
		_rocket_flight = false
		_fall_peak_y = pos.y
		_yaw = 0.0 if GameState.is_coop() else atan2(pos.x, pos.z)  # face au parcours, ou au centre de l'arène
		_pitch = 0.0
		rotation.y = _yaw
		head.rotation.x = 0.0
