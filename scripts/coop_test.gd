extends SceneTree
## L'Expédition de bout en bout : un robot joue les deux parcours aux commandes, puis
## on éprouve les règles à deux (dalles, points de reprise, arrivée) et le boss.
## Usage : godot --headless --path . -s res://scripts/coop_test.gd

var _failed := false
var _gs: Node
var _world: Node
var _dir: Node
var _me: CharacterBody3D
var _deaths := 0


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String, detail: String = "") -> void:
	print("ok    " if ok else "ECHEC ", label, "  ", detail)
	if not ok:
		_failed = true


func _frames(n: int) -> void:
	for _i in n:
		await physics_frame


func _until(cond: Callable, seconds: float) -> bool:
	for _i in int(seconds * 60.0):
		if cond.call():
			return true
		await physics_frame
	return cond.call()


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _ground(at: Vector3, depth: float) -> bool:
	var q := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.6, at + Vector3.DOWN * depth, 1)
	return not _me.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Court vers un point (fixe ou mobile) et saute quand le sol manque ou monte.
func _go(target: Callable, label: String, half: float = 1.2, hop_bars: bool = false) -> bool:
	var done := false
	for _i in 600:
		var to: Vector3 = target.call()
		var gap := _flat(to, _me.global_position)
		if gap < half and _me.is_on_floor() and absf(_me.global_position.y - to.y) < 0.8:
			done = true
			break
		if _me.dead:
			break
		var dir := (to - _me.global_position) * Vector3(1, 0, 1)
		_me._yaw = atan2(-dir.x, -dir.z)
		_me.rotation.y = _me._yaw
		Input.action_press("move_forward", clampf(gap, 0.3, 1.0))
		var ahead := _me.global_position + dir.normalized() * 0.9
		var jump := _me.is_on_floor() and (not _ground(ahead, 1.0) or (to.y - _me.global_position.y > 0.6 and gap < 5.5))
		if hop_bars and _me.is_on_floor() and _bar_near():
			jump = true
		if jump:
			Input.action_press("jump")
		else:
			Input.action_release("jump")
		await physics_frame
	Input.action_release("move_forward")
	Input.action_release("jump")
	if not done:
		_deaths += 1
		_check(false, "robot : " + label, "position=%s visée=%s mort=%s" % [_me.global_position, target.call(), _me.dead])
	await _frames(6)
	return done


func _bar_near() -> bool:
	for s in _dir._spinners:
		var local: Vector3 = s["node"].to_local(_me.global_position)
		var way := signf(local.x) * signf(s["speed"])
		# La barre balaie vers nous : on saute quand elle est à portée de deux mètres.
		if absf(local.x) < s["half"] + 1.0 and absf(local.z) < 2.3:
			return true
	return false


func _fixed(x: float, y: float, z: float) -> Callable:
	return func(): return Vector3(x, y, z)


func _top(body: Node3D, thickness: float) -> Callable:
	return func(): return body.global_position + Vector3.UP * thickness * 0.5


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	_gs = root.get_node("GameState")
	var net: Node = root.get_node("NetworkManager")
	_gs.local_player_name = "Robot"
	if net.host_game(7968) != OK:
		quit(1)
		return
	_gs.set_host_match("coop", "voxel")
	net.request_start_match()
	await create_timer(2.5).timeout
	_world = root.get_node("GameWorld")
	_dir = _world.coop
	_me = get_nodes_in_group("players")[0]
	_check(_dir.stage == 1 and _gs.in_course(), "départ : étape 1")
	_check(_me.is_on_floor() and not _me.dead, "on part du sol", str(_me.global_position))
	_check(not _me.is_unlocked("firework") and not _me.is_unlocked("insectoglave") and not _me.is_unlocked("portal")
		and _me.is_unlocked("grenade") and _me.is_unlocked("pan"), "parcours : armes volantes scellées")

	# --- Étape 1, au robot
	for p in [[1.0, -12], [2.5, -18], [4.0, -24], [4.0, -33]]:
		await _go(_fixed(0, p[0], p[1]), "îlot z=%d" % p[1])
	await _go(_fixed(0, 4, -35.5), "bord du vide", 0.6)
	var ferry: Dictionary = _dir._movers[0]
	await _until(func(): return fposmod(_dir.clock / 7.0, 1.0) < 0.05, 8.0)
	await _go(_top(ferry["body"], 0.6), "plateforme mobile", 1.0)
	var before := _me.global_position
	await _frames(60)
	_check(_me.is_on_floor() and before.z - _me.global_position.z > 2.5, "la plateforme emporte son passager",
		"%.1f m en 1 s" % (before.z - _me.global_position.z))
	await _until(func(): return ferry["body"].global_position.z < -49.5, 8.0)
	await _go(_fixed(0, 4, -58), "deuxième île")
	_check(await _until(func(): return _dir.checkpoint == 1, 1.0), "premier point de reprise")
	await _go(_fixed(-4, 4, -61), "première dalle", 0.8)
	_check(await _until(func(): return _dir._gates[0]["amount"] >= 1.0, 3.0), "la dalle fait paraître le pont (seul : elle reste enfoncée)")
	await _go(_fixed(0, 4, -65), "entrée du pont", 0.8)
	await _go(_fixed(0, 4, -80), "sur le pont")
	await _go(_fixed(0, 4, -91), "troisième île")
	_check(_dir.checkpoint == 2, "deuxième point de reprise")
	await _go(_fixed(-3, 4, -95), "bord", 0.7)
	for i in 4:
		await _go(_fixed(-4.0 if i % 2 == 0 else 4.0, 5.5 + i * 1.5, -101.0 - i * 5.0), "marche %d" % (i + 1), 1.0)
	var a: Dictionary = _dir._movers[1]
	await _until(func(): return a["body"].global_position.x > 3.0 and a["body"].global_position.x < 5.0, 8.0)
	await _go(_top(a["body"], 0.6), "navette latérale A", 1.0)
	var b: Dictionary = _dir._movers[2]
	await _until(func(): return absf(a["body"].global_position.x - b["body"].global_position.x) < 2.5, 8.0)
	await _go(_top(b["body"], 0.6), "navette latérale B", 1.0)
	await _until(func(): return absf(b["body"].global_position.x) < 3.0, 8.0)
	await _go(_fixed(0, 10, -143), "arrivée", 2.5)
	# Le choix d'une faveur, à la touche 2, entre les deux étapes.
	_check(await _until(func(): return not _dir.offer.is_empty(), 5.0), "arrivée : trois faveurs proposées", str(_dir.offer))
	await _frames(5)
	var offer: Array = _dir.offer.duplicate()
	_check(offer.size() == 3 and not offer.has("secours"), "seul : pas de faveur de secours")
	_check(is_instance_valid(_world.get_node("HUD")._favor_panel) and _gs.input_blocked(), "cartes affichées, commandes suspendues")
	await create_timer(3.0).timeout
	_check(_dir.stage == 1, "l'étape attend le choix")
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_2
	ev.pressed = true
	var held: String = _me.get_current_weapon_name()
	Input.parse_input_event(ev)
	await _frames(10)
	_check(_gs.favors.get(1, []) == [offer[1]] and _dir.offer.is_empty() and not _gs.input_blocked(), "touche 2 : la deuxième carte", str(_gs.favors))
	_check(_me.get_current_weapon_name() == held, "la touche ne change pas d'arme au passage")
	_gs.favors = {}  # le robot est réglé pour courir sans faveur
	_check(await _until(func(): return _dir.stage == 2, 6.0), "étape 2 après le choix")
	_check(_deaths == 0, "étape 1 franchie d'une traite", "échecs=%d" % _deaths)

	# --- Étape 2
	await _frames(60)
	_check(_me.global_position.distance_to(_dir.respawn_point(1)) < 1.0 and _me.is_on_floor(), "chacun au départ de l'étape 2")
	await _go(_fixed(0, 0, -5.5), "bord", 0.6)
	for i in 6:
		var k: Dictionary = _dir._blinkers[i]
		await _until(func():
			var t := fposmod(_dir.clock / k["period"] + k["phase"], 1.0)
			return t < 0.06, 5.0)
		await _go(_fixed(0, 0, -11.0 - i * 6.0), "dalle fugitive %d" % (i + 1), 1.6)
	await _go(_fixed(0, 0, -50), "île de l'ascenseur")
	await _go(_fixed(0, 0, -55), "devant l'ascenseur", 0.6)
	var lift: Dictionary = _dir._gates[0]
	await _until(func(): return lift["amount"] < 0.01 and fmod(_dir.clock, 14.0) > 11.5, 16.0)
	await _go(_top(lift["body"], 0.6), "dans l'ascenseur", 1.0)
	_check(await _until(func(): return _me.global_position.y > 13.8, 12.0), "l'ascenseur monte à 14 m", "%.1f" % _me.global_position.y)
	await _go(_fixed(0, 14, -67), "île haute")
	await _go(_fixed(0, 14, -73), "entrée du couloir")
	await _go(_fixed(0.0, 14, -108), "barres tournantes", 1.5, true)
	_check(_dir.checkpoint == 3, "troisième point de reprise", str(_dir.checkpoint))
	await _go(_fixed(4, 14, -111), "dalle", 0.8)
	await _until(func(): return _dir._gates[1]["amount"] >= 1.0, 3.0)
	await _go(_fixed(0, 14, -115), "entrée du pont", 0.8)
	await _go(_fixed(0, 14, -139), "après le pont")
	await _go(_fixed(0, 14, -143), "bord", 0.6)
	var up: Dictionary = _dir._movers[0]
	await _until(func(): return fposmod(_dir.clock / 8.0, 1.0) < 0.05, 9.0)
	await _go(_top(up["body"], 0.6), "navette montante", 1.0)
	await _until(func(): return up["body"].global_position.z < -157.0, 9.0)

	# --- À deux : l'arrivée attend le second
	_world._spawn_player_local(42, 1)
	var pal: CharacterBody3D = _world.players_root.get_node("42")
	pal.global_position = Vector3(0, 14.1, -139)
	await _go(_fixed(0, 18, -167), "arrivée", 2.5)
	await _frames(30)
	_check(_dir.stage == 2 and _dir.arrived == 1 and _dir.countdown > 50.0, "seul arrivé : la porte attend l'allié", _dir.objective())
	pal.global_position = Vector3(1, 18.1, -168)
	_dir.favor_time = 3.0
	_check(await _until(func(): return not _dir.offer.is_empty(), 5.0), "à deux : faveurs proposées")
	_dir._rpc_choose("nimporte")
	_dir.choose_favor("nimporte")
	_check(_gs.favors.is_empty(), "une faveur non proposée est refusée")
	_dir.choose_favor(_dir.offer[0])
	_check(_gs.favors[1].size() == 1 and _dir.objective().contains("1 allié"), "on attend l'allié", _dir.objective())
	_check(await _until(func(): return _dir.stage == 3, 8.0), "troupe réunie : place au boss")
	_check(_gs.favors.get(42, []).size() == 1, "délai passé : le sort choisit pour l'indécis", str(_gs.favors))
	_gs.favors = {}
	_check(_deaths == 0, "étape 2 franchie d'une traite", "échecs=%d" % _deaths)

	# --- Règles à deux, sur l'étape 1 rebâtie
	_dir._rpc_enter_stage(1)
	await _frames(120)
	_me.global_position = Vector3(-4, 4.1, -61)
	pal.global_position = Vector3(0, 4.1, -33)
	await _frames(20)
	_check(_dir.checkpoint == 0, "point de reprise refusé tant qu'un allié traîne")
	_check(_dir._gates[0]["active"], "dalle tenue : pont")
	_me.global_position = Vector3(2, 4.1, -58)
	await _frames(10)
	_check(not _dir._gates[0]["active"], "à deux, lâcher la dalle replie le pont")
	pal.global_position = Vector3(1, 4.1, -60)
	await _frames(10)
	_check(_dir.checkpoint == 1, "point de reprise : toute la troupe est passée")
	_me.server_damage(30, 42)
	_check(_me.health == 100.0, "pas de tir ami", str(_me.health))
	_me.global_position = Vector3(30, 0, -60)
	_check(await _until(func(): return _me.dead, 4.0), "tomber dans le vide : trépas")
	_check(await _until(func(): return not _me.dead and _me.global_position.z < -50.0, 4.0), "retour au point de reprise")

	# --- Boss
	_dir._rpc_enter_stage(3)
	await _frames(10)
	var boss: CharacterBody3D = _dir.boss
	_check(boss != null and is_equal_approx(boss.max_health, 3800.0), "boss : vie selon l'effectif", str(boss.max_health))
	_check(_me.is_unlocked("firework") and _me.is_unlocked("portal") and not _me.is_unlocked("pickaxe"), "boss : arsenal rendu")
	_me.global_position = Vector3(3, 0.1, 22)
	pal.global_position = Vector3(-3, 0.1, 24)

	boss._enter(boss.WAVE, 0.05)
	_me.global_position = Vector3(boss.global_position.x + 12, 0.05, boss.global_position.z)
	pal.global_position = Vector3(boss.global_position.x - 12, 3.0, boss.global_position.z)
	for _i in 70:
		pal.global_position.y = 3.0
		await physics_frame
	_check(_me.health < 100.0, "onde de choc : touche qui reste au sol", str(_me.health))
	_check(pal.health == 100.0, "onde de choc : passe sous qui saute", str(pal.health))

	boss.global_position = Vector3(0, 0.1, 0)
	boss.rotation.y = 0.0
	_me.global_position = Vector3(0, 0.1, -10)
	pal.global_position = Vector3(23, 0.1, 23)
	_me.health = 100.0
	boss._enter(boss.CHARGE_AIM, 0.1)
	_check(await _until(func(): return boss.state == boss.STUN, 4.0), "charge : il s'assomme contre le mur", str(boss.global_position))
	_check(_me.health <= 65.0, "charge : renverse qui est sur son chemin", str(_me.health))
	var hp: float = boss.health
	boss.server_hit(100.0)
	_check(is_equal_approx(hp - boss.health, 200.0), "assommé : dégâts doublés")

	# Colère Royale et Main Secourable
	_gs.favors = {1: ["colere", "secours"]}
	boss._enter(boss.WAIT, 20.0)
	hp = boss.health
	boss.server_hit(100.0, 1)
	boss.server_hit(100.0, 42)
	_check(is_equal_approx(hp - boss.health, 100.0 * _gs.FAVOR_BOSS_MULT + 100.0), "Colère Royale : n'aide que son porteur", "%.0f" % (hp - boss.health))
	pal.global_position = Vector3(20, 0.1, 20)
	_me.global_position = Vector3(10, 0.1, 20)
	await _frames(5)
	pal.server_damage(500.0, 0)
	await _frames(150)
	_check(pal.dead, "loin de lui, on ne relève personne")
	_me.global_position = Vector3(18.5, 0.1, 20)
	_check(await _until(func(): return not pal.dead, 2.6), "Main Secourable : l'allié se relève")
	_check(pal.global_position.distance_to(Vector3(20, 0.1, 20)) < 1.0 and is_equal_approx(pal.health, 50.0), "là où il est tombé, à mi-vie", "%s %.0f" % [pal.global_position, pal.health])
	await _frames(300)
	_check(pal.global_position.distance_to(Vector3(20, 0.1, 20)) < 1.0, "l'ancienne réapparition est bien annulée")
	_gs.favors = {}
	_me.health = 100.0
	boss._enter(boss.VOLLEY, 0.05)
	boss._volley_left = 1
	_check(await _until(func(): return get_nodes_in_group("projectiles").size() >= 2, 1.0), "volée : une boule de feu par joueur")
	await _frames(120)

	_world.place_mine(1, boss.global_position + Vector3(boss.BODY_RADIUS + 0.5, 0, 0))
	hp = boss.health
	boss._enter(boss.WAIT, 5.0)
	_check(await _until(func(): return boss.health < hp, 3.0), "les mines blessent le boss", "%.0f" % (hp - boss.health))

	boss.server_hit(5000.0)
	_check(boss.is_shielded() and is_equal_approx(boss.health, 3800.0 * 0.66), "palier : le bouclier se lève", str(boss.health))
	boss.server_hit(500.0)
	_check(is_equal_approx(boss.health, 3800.0 * 0.66), "bouclier : invulnérable")
	_me.health = 100.0
	pal.health = 100.0
	_me.global_position = Vector3(-19, 0.1, 3)
	await _frames(60)
	_check(boss.shield_charge == 0.0, "à deux, une seule dalle ne suffit pas")
	for _i in 200:
		_me.global_position = Vector3(-19, 0.1, 3)
		pal.global_position = Vector3(19, 0.1, 3)
		_me.health = 100.0
		pal.health = 100.0
		await physics_frame
		if not boss.is_shielded():
			break
	_check(boss.state == boss.STUN, "deux dalles tenues : le bouclier cède")

	boss.server_hit(300.0)
	_me.server_damage(500.0, 0)
	pal.server_damage(500.0, 0)
	await _frames(5)
	_check(is_equal_approx(boss.health, 3800.0 * 0.66), "troupe à terre : il se refait jusqu'au palier", str(boss.health))
	_check(await _until(func(): return not _me.dead and not pal.dead, 8.0), "la troupe se relève")
	boss.server_hit(5000.0)
	_check(boss.is_shielded(), "second bouclier")
	boss._enter(boss.STUN, 1.0)
	var finished := [false]
	root.get_node("MatchManager").coop_finished.connect(func(_s): finished[0] = true)
	boss.server_hit(5000.0)
	_check(boss.state == boss.DEAD, "le boss tombe")
	_check(await _until(func(): return finished[0], 5.0), "l'Expédition s'achève")
	_check(_world.get_node("HUD").end_panel.visible, "bilan affiché", _world.get_node("HUD").end_label.text.replace("\n", " | "))
	print("COOP ECHEC" if _failed else "COOP OK")
	quit(1 if _failed else 0)
