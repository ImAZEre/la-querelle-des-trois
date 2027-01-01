extends Node3D
## L'Expédition (co-op) : deux parcours de plateformes à franchir ensemble, puis le boss.
## Chaque poste bâtit l'étape en cours à l'identique et anime les pièces mobiles sur
## une horloge commune ; seul le serveur juge des dalles, des points de reprise et de
## l'arrivée, et diffuse ce qu'il décide.

const BossScript := preload("res://scenes/coop/coop_boss.gd")

const STAGE_NAMES := {
	1: "Étape 1 : les Jardins suspendus",
	2: "Étape 2 : les Grands Rouages",
	3: "Étape 3 : l'antre du Roi Dragon",
}
const PLATE_RADIUS := 1.6
const SYNC_INTERVAL := 0.1
const ENTRY_GRACE := 1.5         ## à l'entrée d'une étape, on ne juge de rien : les positions arrivent encore
const GOAL_COUNTDOWN := 60.0     ## une fois la moitié de la troupe arrivée, les retardataires ont ce délai
const NEXT_STAGE_DELAY := 3.0
const FAVOR_CHOICES := 3
const FAVOR_PAUSE := 1.5          ## de quoi lire son choix avant de repartir
const RESCUE_TIME := 2.0
const RESCUE_RANGE := 2.6
const LIFT_CYCLE := 14.0         ## seul, l'ascenseur va et vient sans qu'on tienne de dalle
const SPIN_KNOCK := 9.0
const BOSS_HALF := 27.0          ## demi-côté de l'antre

signal announced(text: String)

var stage: int = 0
var clock: float = 0.0
var checkpoint: int = 0          ## dernier point de reprise atteint par toute la troupe
var boss: CharacterBody3D
var arrived: int = 0
var countdown: float = -1.0      ## < 0 : pas encore lancé

## Faveurs : ce que l'on propose à ce poste (vide s'il n'y a rien à choisir).
var offer: Array = []
var offer_left: float = 0.0
var favor_time: float = 25.0     ## passé ce délai, le sort choisit
var waiting: int = 0             ## joueurs qui n'ont pas encore choisi

var _pending: Dictionary = {}    # serveur : peer_id -> faveurs proposées
var _rescues: Dictionary = {}    # peer_id d'un allié tombé -> {time, label}
var _root: Node3D
var _age: float = 0.0
var _sync_acc: float = 0.0
var _advancing: bool = false
var _movers: Array = []          # {body, base, offset, period, phase}
var _blinkers: Array = []        # {body, mesh, col, phase, period, on}
var _spinners: Array = []        # {node, half, speed, phase}
var _gates: Array = []           # {kind, body, base, travel, speed, plates, need, latch, amount, active}
var _plates: Array = []          # {pos, mesh, held, sticky}
var _checkpoints: Array = []     # {pos, z, flag}
var _hints: Array[String] = []   # consigne selon le point de reprise atteint
var _goal: Vector3 = Vector3.INF ## centre de l'île d'arrivée ; INF s'il n'y en a pas
var _bump_cooldown: float = 0.0


func _ready() -> void:
	add_to_group("coop_director")
	# Le sol doit exister avant que les joueurs paraissent.
	_build_stage(1)


func start() -> void:
	if multiplayer.is_server():
		MatchManager.start_coop()
		_rpc_enter_stage.rpc(1)


# --- Étapes ------------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_enter_stage(index: int) -> void:
	if stage != index:
		_build_stage(index)
	GameState.coop_stage = index
	_age = 0.0
	clock = 0.0
	_advancing = false
	_close_offer()
	waiting = 0
	var world := get_tree().get_first_node_in_group("game_world")
	if world:
		world.clear_field()
	for p in get_tree().get_nodes_in_group("players"):
		p.drop_locked_weapon()
	announced.emit(STAGE_NAMES[index])
	Sfx.play_ui("round")
	if multiplayer.is_server():
		for p in get_tree().get_nodes_in_group("players"):
			p.server_respawn()
		if boss:
			boss.begin(player_count())


func _build_stage(index: int) -> void:
	if _root:
		remove_child(_root)  # retire sur-le-champ les anciens sols de la physique
		_root.queue_free()
	_root = Node3D.new()
	_root.name = "Stage%d" % index
	add_child(_root)
	stage = index
	boss = null
	checkpoint = 0
	arrived = 0
	countdown = -1.0
	_goal = Vector3.INF
	for list in [_movers, _blinkers, _spinners, _gates, _plates, _checkpoints]:
		list.clear()
	_hints.clear()
	_rescues.clear()
	match index:
		1:
			_build_gardens()
		2:
			_build_gears()
		_:
			_build_lair()
	for i in NetworkManager.MAX_PLAYERS:
		var marker := Marker3D.new()
		marker.position = _slot_position(i)
		marker.add_to_group("spawn_points")
		_root.add_child(marker)


func _build_gardens() -> void:
	_start_island("herbe_dessus")
	_sign(Vector3(0, 4.2, -5), "Avancez ensemble : un point de reprise\nne compte que si toute la troupe le franchit.")
	_slab(Vector3(0, 1.0, -12), Vector3(4, 1, 4), "herbe_dessus")
	_slab(Vector3(0, 2.5, -18), Vector3(4, 1, 4), "herbe_dessus")
	_slab(Vector3(0, 4.0, -24), Vector3(4, 1, 4), "herbe_dessus")
	_slab(Vector3(0, 4.0, -33), Vector3(8, 1, 8), "herbe_dessus")
	_mover(Vector3(0, 4.0, -41), Vector3(5, 0.6, 5), Vector3(0, 0, -9), 7.0, 0.0)

	_slab(Vector3(0, 4.0, -60), Vector3(12, 1, 12), "herbe_dessus")
	_checkpoint(Vector3(0, 4.0, -57))
	_plate(Vector3(-4, 4.0, -61))
	_sign(Vector3(-4, 7.4, -61), "Tenez la dalle :\nle pont paraît.")
	_bridge(Vector3(0, 4.0, -75), Vector3(4, 0.6, 18), [0, 1], 1, false)
	_slab(Vector3(0, 4.0, -90), Vector3(12, 1, 12), "herbe_dessus")
	_checkpoint(Vector3(0, 4.0, -87))
	_plate(Vector3(4, 4.0, -89))
	_sign(Vector3(4, 7.4, -89), "Tenez celle-ci pour\nceux restés derrière.")

	for i in 4:
		_slab(Vector3(-4.0 if i % 2 == 0 else 4.0, 5.5 + i * 1.5, -101.0 - i * 5.0), Vector3(4, 1, 4), "brique")
	_mover(Vector3(-6, 10.0, -124), Vector3(5, 0.6, 5), Vector3(12, 0, 0), 6.5, 0.0)
	_mover(Vector3(-6, 10.0, -132), Vector3(5, 0.6, 5), Vector3(12, 0, 0), 6.5, 0.5)
	_goal_island(Vector3(0, 10.0, -144))
	_hints = [
		"Franchissez les îlots et la plateforme mobile",
		"L'un tient la dalle, les autres passent le pont",
		"Gravissez les marches, puis gagnez la porte dorée",
	]
	_scenery(-150.0)


func _build_gears() -> void:
	_start_island("pierre")
	_sign(Vector3(0, 4.2, -5), "Ces dalles s'effacent :\nattendez qu'elles reparaissent, puis courez.")
	for i in 6:
		_blinker(Vector3(0, 0, -11.0 - i * 6.0), Vector3(4.5, 0.6, 4.5), 4.0, 0.68, 0.5 * (i % 2))

	_slab(Vector3(0, 0, -50), Vector3(12, 1, 12), "pierre")
	_checkpoint(Vector3(0, 0, -47))
	_plate(Vector3(4.2, 0, -50))
	_sign(Vector3(4.2, 3.4, -50), "Tenez la dalle :\nl'ascenseur monte.")
	_lift(Vector3(0, 0, -59.0), Vector3(5, 0.6, 5), 14.0, [0, 1])
	_slab(Vector3(0, 14.0, -68), Vector3(12, 1, 12), "pierre")
	_checkpoint(Vector3(0, 14.0, -66))
	_plate(Vector3(4.2, 14.0, -66))
	_sign(Vector3(4.2, 17.4, -66), "Lâchez pour qu'il descende,\ntenez pour hisser les derniers.")

	_slab(Vector3(0, 14.0, -89), Vector3(9, 1, 30), "pierre")
	# Trois barres qui ne se chevauchent pas : on peut souffler entre deux.
	for i in 3:
		_spinner(Vector3(0, 14.0, -80.0 - i * 9.0), 3.9, 1.3 if i % 2 == 0 else -1.5)
	_sign(Vector3(0, 18.0, -75), "Sautez par-dessus les barres !")

	_slab(Vector3(0, 14.0, -110), Vector3(12, 1, 12), "pierre")
	_checkpoint(Vector3(0, 14.0, -107))
	_plate(Vector3(-4, 14.0, -111))
	_plate(Vector3(4, 14.0, -111))
	_sign(Vector3(0, 17.6, -112), "Deux dalles à la fois :\nle pont restera pour de bon.")
	_bridge(Vector3(0, 14.0, -125), Vector3(4, 0.6, 18), [2, 3], 2, true)
	_slab(Vector3(0, 14.0, -139), Vector3(10, 1, 10), "pierre")
	_mover(Vector3(0, 14.0, -147.5), Vector3(5, 0.6, 5), Vector3(0, 4, -10), 8.0, 0.0)
	_goal_island(Vector3(0, 18.0, -168))
	_hints = [
		"Traversez les dalles qui s'effacent",
		"L'un tient la dalle, les autres montent ; en haut, on hisse le dernier",
		"Franchissez les barres tournantes",
		"Deux dalles à tenir en même temps, puis la porte dorée",
	]
	_scenery(-175.0)


func _build_lair() -> void:
	var side := BOSS_HALF * 2.0
	_slab(Vector3.ZERO, Vector3(side, 2, side), "pierre", 4.0)
	for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var size := Vector3(2, 9, side + 4.0) if d.x != 0.0 else Vector3(side + 4.0, 9, 2)
		_slab(d * (BOSS_HALF + 1.0) + Vector3.UP * 9.0, size, "rempart", 4.0)
	for x in [-13.0, 13.0]:
		for z in [-13.0, 13.0]:
			_slab(Vector3(x, 8, z), Vector3(4, 8, 4), "brique", 2.0)
	for spot in [Vector3(-19, 0, 3), Vector3(19, 0, 3), Vector3(0, 0, -20)]:
		_plate(spot)
	boss = CharacterBody3D.new()
	boss.set_script(BossScript)
	boss.name = "Boss"
	boss.position = Vector3(0, 0.1, -10)
	boss.rotation.y = PI
	_root.add_child(boss)


# --- Briques de parcours -----------------------------------------------------

func _start_island(tile: String) -> void:
	_slab(Vector3.ZERO, Vector3(14, 1, 14), tile)


func _box_body(body: PhysicsBody3D, size: Vector3, mat: Material) -> MeshInstance3D:
	body.collision_layer = 1
	body.collision_mask = 0
	var mesh := BoxMesh.new()
	mesh.size = size
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	body.add_child(m)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	return m


## Toutes les pièces se placent par le centre de leur face supérieure.
func _slab(top: Vector3, size: Vector3, tile: String, tile_size: float = 2.0) -> void:
	var body := StaticBody3D.new()
	body.position = top + Vector3.DOWN * size.y * 0.5
	_box_body(body, size, Tex.world_mat(tile, tile_size))
	_root.add_child(body)


func _moving_body(top: Vector3, size: Vector3, mat: Material) -> AnimatableBody3D:
	var body := AnimatableBody3D.new()
	body.sync_to_physics = true
	body.position = top + Vector3.DOWN * size.y * 0.5
	_box_body(body, size, mat)
	_root.add_child(body)
	return body


func _mover(top: Vector3, size: Vector3, offset: Vector3, period: float, phase: float) -> void:
	var body := _moving_body(top, size, Tex.mat("or", Color.WHITE, Vector3(6, 4, 1)))
	_movers.append({"body": body, "base": body.position, "offset": offset, "period": period, "phase": phase})


func _blinker(top: Vector3, size: Vector3, period: float, on: float, phase: float) -> void:
	var body := StaticBody3D.new()
	body.position = top + Vector3.DOWN * size.y * 0.5
	var mesh := _box_body(body, size, Tex.mat("question_dessus", Color.WHITE, Vector3(6, 4, 1)))
	_root.add_child(body)
	_blinkers.append({"mesh": mesh, "col": body.get_child(1), "period": period, "on": on, "phase": phase})


## Barre tournante au ras du sol : on la saute. Chaque poste juge pour son propre joueur.
func _spinner(centre: Vector3, half: float, speed: float) -> void:
	var pivot := Node3D.new()
	pivot.position = centre
	_root.add_child(pivot)
	var bar := BoxMesh.new()
	bar.size = Vector3(half * 2.0, 0.5, 0.5)
	var m := MeshInstance3D.new()
	m.mesh = bar
	m.position.y = 0.6
	m.material_override = Tex.mat("danger", Color.WHITE, Vector3(12, 2, 1))
	pivot.add_child(m)
	var post := BoxMesh.new()
	post.size = Vector3(0.8, 1.1, 0.8)
	var pm := MeshInstance3D.new()
	pm.mesh = post
	pm.position.y = 0.55
	pm.material_override = Tex.mat("metal", Color.WHITE, Tex.BOX_UV)
	pivot.add_child(pm)
	_spinners.append({"node": pivot, "half": half, "speed": speed})


func _bridge(top: Vector3, size: Vector3, plates: Array, need: int, latch: bool) -> void:
	var body := _moving_body(top, size, Tex.mat("bois", Color(1.2, 1.1, 0.9), Vector3(6, 12, 1)))
	_gates.append({"kind": "pont", "body": body, "base": body.position, "travel": 8.0, "speed": 1.6,
		"plates": plates, "need": need, "latch": latch, "amount": 0.0, "active": false})
	_apply_gate(_gates.back())


func _lift(top: Vector3, size: Vector3, height: float, plates: Array) -> void:
	var body := _moving_body(top, size, Tex.mat("or", Color.WHITE, Vector3(6, 4, 1)))
	_gates.append({"kind": "ascenseur", "body": body, "base": body.position, "travel": height, "speed": 0.24,
		"plates": plates, "need": 1, "latch": false, "amount": 0.0, "active": false})


func _plate(pos: Vector3) -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = PLATE_RADIUS - 0.15
	mesh.bottom_radius = PLATE_RADIUS
	mesh.height = 0.16
	mesh.radial_segments = 16
	mesh.rings = 1
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos + Vector3.UP * 0.08
	m.material_override = _plate_mat(false)
	_root.add_child(m)
	_plates.append({"pos": pos, "mesh": m, "held": false, "sticky": false})


func _plate_mat(held: bool) -> Material:
	var tint := Color(0.3, 1.0, 0.4) if held else Color(1.0, 0.35, 0.2)
	return Tex.mat("", tint, Vector3.ONE, false)


func _checkpoint(pos: Vector3) -> void:
	var flag := _prop(Vector3(1.4, 0.8, 0.06), pos + Vector3(-4.7, 3.0, 0), _flag_mat(false))
	_prop(Vector3(0.14, 3.4, 0.14), pos + Vector3(-5.4, 1.7, 0), Tex.mat("bois"))
	_checkpoints.append({"pos": pos, "z": pos.z + 2.5, "flag": flag})


func _flag_mat(reached: bool) -> Material:
	return Tex.mat("toile", Color(0.35, 1.0, 0.45) if reached else Color(0.75, 0.75, 0.8))


## Île d'arrivée et sa porte dorée : toute la troupe doit s'y réunir.
func _goal_island(top: Vector3) -> void:
	_slab(top, Vector3(14, 1, 14), "or")
	var gold: Material = Tex.mat("or", Color.WHITE, Tex.BOX_UV)
	for side in [-1.0, 1.0]:
		_prop(Vector3(0.9, 6, 0.9), top + Vector3(side * 3.2, 3.0, -4), gold)
	_prop(Vector3(7.8, 0.9, 1.1), top + Vector3(0, 6.3, -4), gold)
	var veil := StandardMaterial3D.new()
	veil.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	veil.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	veil.albedo_color = Color(1.0, 0.85, 0.35, 0.45)
	_prop(Vector3(5.5, 5.8, 0.1), top + Vector3(0, 2.9, -4), veil)
	_sign(top + Vector3(0, 8.0, -4), "Réunissez toute la troupe ici")
	_goal = top


func _prop(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	_root.add_child(m)
	return m


func _sign(pos: Vector3, text: String) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.position = pos
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.pixel_size = 0.009
	l.font_size = 44
	l.outline_size = 12
	l.modulate = Color(1.0, 0.93, 0.7)
	l.outline_modulate = Color(0.1, 0.06, 0.04)
	_root.add_child(l)
	return l


## Îlots lointains, en un seul appel de dessin : de quoi sentir la hauteur et la vitesse.
func _scenery(end_z: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameState.arena_seed + stage
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * 3.0
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 70
	for i in mm.instance_count:
		var side := -1.0 if i % 2 == 0 else 1.0
		var pos := Vector3(side * rng.randf_range(16.0, 60.0), rng.randf_range(-16.0, 24.0), rng.randf_range(end_z - 20.0, 20.0))
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.6, 2.2)), pos))
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = Tex.block_mat("herbe" if stage == 1 else "pierre")
	_root.add_child(node)


# --- Animation et arbitrage --------------------------------------------------

func _physics_process(delta: float) -> void:
	clock += delta
	_age += delta
	offer_left -= delta
	for m in _movers:
		var k := 0.5 - 0.5 * cos(TAU * (clock / m["period"] + m["phase"]))
		m["body"].position = m["base"] + m["offset"] * k
	for b in _blinkers:
		_animate_blinker(b)
	for s in _spinners:
		s["node"].rotation.y = clock * s["speed"]
	for g in _gates:
		g["amount"] = move_toward(g["amount"], 1.0 if g["active"] else 0.0, g["speed"] * delta)
		_apply_gate(g)
	_bump_cooldown = maxf(0.0, _bump_cooldown - delta)
	if not _spinners.is_empty() and _bump_cooldown <= 0.0:
		_check_spinners()

	if boss:
		_watch_rescues(delta)
	if not multiplayer.is_server() or not MatchManager.match_active:
		return
	_judge_plates()
	if _age > ENTRY_GRACE and not _advancing:
		_judge_progress(delta)
	_sync_acc += delta
	if _sync_acc >= SYNC_INTERVAL:
		_sync_acc = 0.0
		_send_state()


func _animate_blinker(b: Dictionary) -> void:
	var t := fposmod(clock / b["period"] + b["phase"], 1.0)
	var solid: bool = t < b["on"]
	if b["col"].disabled == solid:
		b["col"].disabled = not solid
	# Elle tremblote avant de s'effacer : on est prévenu.
	var fading: bool = solid and t > b["on"] - 0.2
	b["mesh"].visible = solid and (not fading or fmod(clock, 0.16) < 0.1)


func _apply_gate(g: Dictionary) -> void:
	var body: AnimatableBody3D = g["body"]
	if g["kind"] == "ascenseur":
		body.position = g["base"] + Vector3.UP * g["travel"] * g["amount"]
		return
	# Le pont monte du vide ; replié, il n'existe plus (on ne reste pas coincé dessus).
	body.position = g["base"] + Vector3.DOWN * g["travel"] * (1.0 - g["amount"])
	var there: bool = g["amount"] > 0.35
	body.visible = there
	body.get_child(1).disabled = not there


func _check_spinners() -> void:
	for p in get_tree().get_nodes_in_group("players"):
		if not p.is_multiplayer_authority() or p.dead:
			continue
		for s in _spinners:
			var local: Vector3 = s["node"].to_local(p.global_position)
			if local.y > -0.5 and local.y < 0.8 and absf(local.x) < s["half"] + 0.3 and absf(local.z) < 0.75:
				var way := signf(local.x) * signf(s["speed"])
				var push: Vector3 = s["node"].global_transform.basis * Vector3(0, 0, -way)
				p.bump(push * SPIN_KNOCK + Vector3.UP * 7.0)
				_bump_cooldown = 0.5
				return


func player_count() -> int:
	return maxi(1, get_tree().get_nodes_in_group("players").size())


func held_plates() -> int:
	var n := 0
	for p in _plates:
		if p["held"]:
			n += 1
	return n


func _judge_plates() -> void:
	var players := get_tree().get_nodes_in_group("players")
	for plate in _plates:
		var on := false
		for p in players:
			if p.dead:
				continue
			var d: Vector3 = p.global_position - plate["pos"]
			if absf(d.y) < 1.2 and Vector2(d.x, d.z).length() < PLATE_RADIUS + 0.2:
				on = true
				break
		plate["sticky"] = plate["sticky"] or on
		_set_plate(plate, on)
	var alone := players.size() <= 1
	for g in _gates:
		if alone and g["kind"] == "ascenseur":
			g["active"] = fmod(clock, LIFT_CYCLE) < LIFT_CYCLE * 0.5
			continue
		var count := 0
		for i in g["plates"]:
			# Seul, personne ne peut tenir la dalle à sa place : elle reste enfoncée.
			if _plates[i]["held"] or (alone and _plates[i]["sticky"]):
				count += 1
		var on: bool = count >= mini(g["need"], players.size())
		g["active"] = on or (g["latch"] and g["active"])


func _set_plate(plate: Dictionary, on: bool) -> void:
	if plate["held"] == on:
		return
	plate["held"] = on
	plate["mesh"].material_override = _plate_mat(on)
	plate["mesh"].position.y = plate["pos"].y + (0.03 if on else 0.08)
	if on:
		Sfx.play_at("dalle", plate["pos"])


func _judge_progress(delta: float) -> void:
	if stage >= GameState.COOP_BOSS_STAGE:
		return
	var living: Array = get_tree().get_nodes_in_group("players").filter(func(p): return not p.dead)
	var total := player_count()

	# Un point de reprise n'est acquis que si toute la troupe debout l'a franchi.
	if checkpoint < _checkpoints.size() and not living.is_empty():
		var c: Dictionary = _checkpoints[checkpoint]
		if living.all(func(p): return p.global_position.z < c["z"] and p.global_position.y > c["pos"].y - 1.0):
			_rpc_checkpoint.rpc(checkpoint + 1)
			for p in living:
				p.server_heal(GameState.max_health_of(p.peer_id))

	arrived = 0
	for p in living:
		var d: Vector3 = p.global_position - _goal
		if absf(d.x) < 7.5 and absf(d.z) < 7.0 and d.y > -0.5:
			arrived += 1
	if arrived >= total:
		_advance()
		return
	if countdown < 0.0 and arrived * 2 >= total and arrived > 0:
		countdown = GOAL_COUNTDOWN
	elif countdown >= 0.0:
		countdown = maxf(0.0, countdown - delta)
		if countdown == 0.0 and arrived > 0:
			_advance()


func _advance() -> void:
	_advancing = true
	var next := stage + 1
	_rpc_stage_cleared.rpc()
	await get_tree().create_timer(NEXT_STAGE_DELAY).timeout
	if MatchManager.match_active and stage == next - 1:
		await _collect_favors()
	if MatchManager.match_active and stage == next - 1:
		_rpc_enter_stage.rpc(next)


# --- Les Faveurs du Roi ------------------------------------------------------

## Serveur : propose trois faveurs à chacun, et attend que tous aient choisi.
func _collect_favors() -> void:
	_pending.clear()
	for p in get_tree().get_nodes_in_group("players"):
		_pending[p.peer_id] = _draw_offer(p.peer_id)
	_rpc_offer.rpc(_pending, favor_time)
	var left := favor_time
	while left > 0.0 and not _pending.is_empty() and MatchManager.match_active:
		await get_tree().create_timer(0.1).timeout
		left -= 0.1
		for id in _pending.keys():
			if _player(id) == null:
				_pending.erase(id)  # parti : on ne l'attend pas
	for id in _pending.keys():
		_grant(id, _pending[id].pick_random())
	await get_tree().create_timer(FAVOR_PAUSE).timeout


func _draw_offer(peer_id: int) -> Array:
	var choices: Array = GameState.FAVORS.keys()
	for owned in GameState.favors.get(peer_id, []):
		choices.erase(owned)
	if player_count() < 2:
		choices.erase("secours")  # seul, nul allié à relever
	choices.shuffle()
	return choices.slice(0, FAVOR_CHOICES)


func _player(peer_id: int) -> CharacterBody3D:
	for p in get_tree().get_nodes_in_group("players"):
		if p.peer_id == peer_id:
			return p
	return null


@rpc("authority", "call_local", "reliable")
func _rpc_offer(offers: Dictionary, seconds: float) -> void:
	waiting = offers.size()
	offer = offers.get(multiplayer.get_unique_id(), []).duplicate()
	offer_left = seconds
	GameState.choosing = not offer.is_empty()
	Sfx.play_ui("octroi")


## Ce poste a choisi.
func choose_favor(id: String) -> void:
	if multiplayer.is_server():
		_take(multiplayer.get_unique_id(), id)
	else:
		_rpc_choose.rpc_id(1, id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_choose(id: String) -> void:
	if multiplayer.is_server():
		_take(multiplayer.get_remote_sender_id(), id)


func _take(peer_id: int, id: String) -> void:
	if _pending.get(peer_id, []).has(id):
		_grant(peer_id, id)


func _grant(peer_id: int, id: String) -> void:
	_pending.erase(peer_id)
	_rpc_favor_taken.rpc(peer_id, id, _pending.size())
	var p := _player(peer_id)
	if p:
		p.server_heal(GameState.max_health_of(peer_id))


@rpc("authority", "call_local", "reliable")
func _rpc_favor_taken(peer_id: int, id: String, still_waiting: int) -> void:
	if not GameState.favors.has(peer_id):
		GameState.favors[peer_id] = []
	GameState.favors[peer_id].append(id)
	waiting = still_waiting
	if peer_id == multiplayer.get_unique_id():
		_close_offer()
		announced.emit("Faveur acquise : %s" % GameState.FAVORS[id]["name"])
		Sfx.play_ui("octroi")
	MatchManager.scores_updated.emit()


func _close_offer() -> void:
	offer = []
	GameState.choosing = false


## Main Secourable : chaque poste suit le sauvetage pour l'afficher, le serveur relève.
func _watch_rescues(delta: float) -> void:
	var players := get_tree().get_nodes_in_group("players")
	for gone in _rescues.keys():
		if _player(gone) == null:
			_rescues[gone]["label"].queue_free()
			_rescues.erase(gone)
	for p in players:
		var id: int = p.peer_id
		if not p.dead:
			if _rescues.has(id):
				_rescues[id]["label"].queue_free()
				_rescues.erase(id)
			continue
		var savers: Array = players.filter(func(s): return not s.dead and GameState.has_favor(s.peer_id, "secours"))
		if savers.is_empty():
			if _rescues.has(id):
				_rescues[id]["label"].visible = false
			continue
		if not _rescues.has(id):
			_rescues[id] = {"time": 0.0, "label": _sign(p.global_position + Vector3.UP * 2.4, "")}
			_rescues[id]["label"].no_depth_test = true
		var r: Dictionary = _rescues[id]
		var near: bool = savers.any(func(s): return s.global_position.distance_to(p.global_position) < RESCUE_RANGE)
		r["time"] = r["time"] + delta if near else maxf(0.0, r["time"] - delta)
		r["label"].visible = true
		r["label"].text = "À relever" if r["time"] <= 0.0 else "On le relève… %d %%" % roundi(minf(r["time"] / RESCUE_TIME, 1.0) * 100.0)
		if multiplayer.is_server() and r["time"] >= RESCUE_TIME:
			p.server_revive()


@rpc("authority", "call_local", "reliable")
func _rpc_stage_cleared() -> void:
	announced.emit("Étape franchie ! La troupe poursuit sa route…")
	Sfx.play_ui("victoire")


@rpc("authority", "call_local", "reliable")
func _rpc_checkpoint(index: int) -> void:
	checkpoint = index
	_checkpoints[index - 1]["flag"].material_override = _flag_mat(true)
	announced.emit("Point de reprise atteint : la troupe est requinquée.")
	Sfx.play_ui("octroi")


## Annonce du boss, relayée à tous les postes.
@rpc("authority", "call_local", "reliable")
func announce(text: String) -> void:
	announced.emit(text)


func _send_state() -> void:
	var amounts := PackedFloat32Array()
	var mask := 0
	for i in _gates.size():
		amounts.append(_gates[i]["amount"])
		if _gates[i]["active"]:
			mask |= 1 << i
	var held := 0
	for i in _plates.size():
		if _plates[i]["held"]:
			held |= 1 << i
	_sync_state.rpc(stage, clock, mask, amounts, held, arrived, countdown)


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_state(for_stage: int, server_clock: float, mask: int, amounts: PackedFloat32Array, held: int, n_arrived: int, left: float) -> void:
	if for_stage != stage:
		return
	# Petit écart : on glisse vers l'horloge du serveur, sans à-coup sous les pieds.
	var gap := server_clock - clock
	clock = server_clock if absf(gap) > 0.5 else clock + gap * 0.1
	for i in mini(_gates.size(), amounts.size()):
		var g: Dictionary = _gates[i]
		g["active"] = (mask & (1 << i)) != 0
		g["amount"] = amounts[i] if absf(amounts[i] - g["amount"]) > 0.3 else lerpf(g["amount"], amounts[i], 0.15)
	for i in _plates.size():
		_set_plate(_plates[i], (held & (1 << i)) != 0)
	arrived = n_arrived
	countdown = left


# --- Services pour le monde, les joueurs et le HUD ---------------------------

func respawn_point(peer_id: int) -> Vector3:
	var ids: Array = []
	for p in get_tree().get_nodes_in_group("players"):
		ids.append(p.peer_id)
	ids.sort()
	return _slot_position(maxi(0, ids.find(peer_id)))


## Huit places autour du point de reprise, pour ne pas reparaître les uns dans les autres.
func _slot_position(slot: int) -> Vector3:
	var base := Vector3(0, 0, 3)
	if stage >= GameState.COOP_BOSS_STAGE:
		base = Vector3(0, 0, 21)
	elif checkpoint > 0:
		base = _checkpoints[checkpoint - 1]["pos"]
	return base + Vector3((slot % 4 - 1.5) * 1.7, 0.15, (floori(slot / 4.0) - 0.5) * 1.7)


## Où faire paraître une banane ; Vector3.INF pendant les parcours.
func banana_position() -> Vector3:
	if boss == null:
		return Vector3.INF
	for _i in 12:
		var pos := Vector3(randf_range(-23, 23), 0.0, randf_range(-23, 23))
		if absf(absf(pos.x) - 13.0) > 3.0 or absf(absf(pos.z) - 13.0) > 3.0:
			return pos
	return Vector3.ZERO


## Consigne du moment, affichée en haut de l'écran.
func objective() -> String:
	if not offer.is_empty():
		return ""
	if waiting > 0:
		return "En attente du choix de %d allié%s" % [waiting, "s" if waiting > 1 else ""]
	if stage >= GameState.COOP_BOSS_STAGE:
		return boss.objective() if boss else ""
	var text: String = _hints[mini(checkpoint, _hints.size() - 1)]
	if arrived > 0 and player_count() > 1:
		text = "À la porte dorée : %d / %d" % [arrived, player_count()]
		if countdown >= 0.0:
			text += " (départ dans %d s)" % ceili(countdown)
	return text
