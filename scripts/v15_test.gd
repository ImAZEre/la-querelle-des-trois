extends SceneTree
## Mines, bonus de querelle, carte « Le Quai des Cargaisons ».
## Usage : godot --headless --path . -s res://scripts/v15_test.gd

var _failed := false
var _world: Node
var _me: CharacterBody3D
var _foe: CharacterBody3D


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String, detail: String = "") -> void:
	print("ok    " if ok else "ECHEC ", label, "  ", detail)
	if not ok:
		_failed = true


func _frames(n: int) -> void:
	for _i in n:
		await physics_frame


func _key(pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_Z
	ev.pressed = pressed
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _mines() -> Array:
	return get_nodes_in_group("mines").filter(func(m): return not m.is_queued_for_deletion())


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var gs: Node = root.get_node("GameState")
	var net: Node = root.get_node("NetworkManager")
	gs.local_player_name = "Hôte"
	if net.host_game(7967) != OK:
		quit(1)
		return
	gs.set_host_match("ffa", "cargaison")
	_check(gs.match_label().contains("Cargaisons"), "salon : carte annoncée", gs.match_label())
	var copy: Dictionary = gs.rules_to_dict()
	gs.set_host_match("ffa", "voxel")
	gs.apply_rules_dict(copy)
	_check(gs.map_id == "cargaison", "la carte voyage avec les règles du Salon")
	net.request_start_match()
	await create_timer(2.5).timeout
	_world = root.get_node("GameWorld")
	_me = get_nodes_in_group("players")[0]
	var arena: Node = _world.get_node("ArenaGenerator")

	# --- Carte
	_check(is_equal_approx(arena.half_extent(), 31.5), "carte : 63 m de côté", str(arena.half_extent()))
	for seed_value in [1, 2, 3, 4, 5, 6]:
		arena.generate(seed_value, "cargaison")
		await _frames(3)
		var report: Array = _survey(arena)
		_check(report[0] == 12 and report[1] == 12, "graine %d : 12 apparitions dégagées et reliées" % seed_value,
			"dégagées=%d reliées=%d surface libre=%d m²" % [report[0], report[1], report[2]])

	# --- Mines
	_world._spawn_player_local(42, 1)
	await _frames(2)
	_foe = _world.players_root.get_node("42")
	_me.server_respawn()
	_foe.global_position = Vector3(24, 0.1, 24)
	_me.global_position = Vector3(-24, 0.1, 0)
	_me.velocity = Vector3.ZERO
	_me.equip("grenade")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Sans écran, la souris ne se capture pas : une manette fictive tient lieu d'autorisation de tir.
	await _frames(10)
	var can: bool = _me._can_combat_input()
	var start := _me.global_position
	if can:
		_key(true)
		await _frames(150)
		_key(false)
		_check(_mines().size() == 1, "touche W : une seule mine par appui", str(_mines().size()))
	else:
		_check(InputMap.action_has_event("mine", _z_event()), "touche W (physique Z) liée à la mine")
		_me._use_weapon(true)
		await _frames(5)
		_check(_mines().size() == 1, "l'Orbe en main pose une mine", str(_mines().size()))
	_check(_me.global_position.distance_to(start) < 0.3, "poser une mine ne fait pas avancer")
	await _frames(80)
	_check(_mines().size() == 1, "le poseur ne déclenche pas sa mine")
	_me.global_position = Vector3(-24, 0.1, 14)
	_me.health = 50.0
	_foe.health = 60.0
	var spot: Vector3 = _mines()[0].global_position
	_foe.global_position = spot + Vector3(0.6, 0, 0)
	await _frames(6)
	_check(_mines().is_empty(), "un adversaire la fait sauter")
	_check(_foe.dead, "la mine terrasse", str(_foe.health))

	# --- Bonus de querelle
	_check(is_equal_approx(_me.health, 75.0), "querelle : +25 de vitalité", str(_me.health))
	_check(_me.speed_boost_left > 4.5, "querelle : élan de 5 s", "%.1f" % _me.speed_boost_left)
	await _frames(20)
	_me.global_position = Vector3(-24, 0.1, 6)
	_me._yaw = 0.0
	_me.rotation.y = 0.0
	Input.action_press("move_forward")
	await _frames(25)
	var fast := Vector2(_me.velocity.x, _me.velocity.z).length()
	_me.global_position = Vector3(-24, 0.1, 6)
	_me.speed_boost_left = 0.0
	await _frames(25)
	var slow := Vector2(_me.velocity.x, _me.velocity.z).length()
	Input.action_release("move_forward")
	_check(absf(fast / slow - 1.2) < 0.03, "élan : 20 % plus vite", "%.1f contre %.1f m/s" % [fast, slow])
	_me.health = 90.0
	_me._reward_killer(1)
	_check(is_equal_approx(_me.health, 100.0), "le bonus ne dépasse pas 100")

	# --- Plafond de mines, et réaction en chaîne
	for i in 5:
		_world.place_mine(1, Vector3(-24 + i * 1.5, 0.0, -12))
	await _frames(3)
	_check(_mines().size() == 3, "trois mines au plus par duelliste", str(_mines().size()))
	_mines()[0].detonate()
	await _frames(6)
	_check(_mines().is_empty(), "mines voisines : réaction en chaîne", str(_mines().size()))
	_world.place_mine(1, Vector3(-24, 0.0, -12))
	await _frames(2)
	_world._on_round_started(2)
	await _frames(2)
	_check(_mines().is_empty(), "nouveau round : champ déminé")
	print("V15 ECHEC" if _failed else "V15 OK")
	quit(1 if _failed else 0)


func _z_event() -> InputEventKey:
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_Z
	return ev


## Sonde la carte au mètre près avec le gabarit du joueur : [apparitions dégagées, reliées, surface].
func _survey(arena: Node) -> Array:
	var space: PhysicsDirectSpaceState3D = _me.get_world_3d().direct_space_state
	var shape := CapsuleShape3D.new()
	shape.radius = 0.5
	shape.height = 1.9
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = 1
	var half := int(arena.half_extent())
	var free := {}
	for x in range(-half, half + 1):
		for z in range(-half, half + 1):
			q.transform = Transform3D(Basis(), Vector3(x, 1.05, z))
			if space.intersect_shape(q, 1).is_empty():
				free[Vector2i(x, z)] = true
	var spawns: Array = []
	for m in arena.get_children():
		if m is Marker3D and not m.is_queued_for_deletion():
			spawns.append(Vector2i(roundi(m.position.x), roundi(m.position.z)))
	var clear := 0
	for s in spawns:
		if free.has(s):
			clear += 1
	var seen := {spawns[0]: true}
	var queue: Array = [spawns[0]]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if free.has(c + d) and not seen.has(c + d):
				seen[c + d] = true
				queue.append(c + d)
	var linked := 0
	for s in spawns:
		if seen.has(s):
			linked += 1
	return [clear, linked, seen.size()]
