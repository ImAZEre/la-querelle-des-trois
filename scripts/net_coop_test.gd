extends SceneTree
## Co-op sur deux postes réels : ce que l'hôte décide, le client le voit-il ?
## Usage : lancer deux fois, `-- --host` puis `-- --join`.

var _failed := false


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String, detail: String = "") -> void:
	print("ok    " if ok else "ECHEC ", label, "  ", detail)
	if not ok:
		_failed = true


func _until(cond: Callable, seconds: float) -> bool:
	for _i in int(seconds * 60.0):
		if cond.call():
			return true
		await physics_frame
	return cond.call()


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var host := OS.get_cmdline_user_args().has("--host")
	var net: Node = root.get_node("NetworkManager")
	var gs: Node = root.get_node("GameState")
	var mm: Node = root.get_node("MatchManager")
	gs.local_player_name = "Hôte" if host else "Allié"
	if host:
		net.host_game(7973)
		gs.set_host_match("coop", "voxel")
		await _until(func(): return net.get_player_count() >= 2, 15.0)
		await create_timer(0.8).timeout
		net.request_start_match()
	else:
		net.join_game("127.0.0.1", 7973)
	_check(await _until(func(): return get_nodes_in_group("players").size() == 2, 20.0), "deux joueurs en scène")
	var world: Node = root.get_node("GameWorld")
	var dir: Node = world.coop
	var me: CharacterBody3D = get_nodes_in_group("players").filter(func(p): return p.is_multiplayer_authority())[0]
	await create_timer(2.0).timeout
	_check(dir.stage == 1 and me.is_on_floor(), "étape 1, debout", str(me.global_position))

	if host:
		# L'hôte tient la dalle : le client doit voir le pont, et pouvoir y marcher.
		me.global_position = Vector3(-4, 4.1, -61)
		await create_timer(4.0).timeout
		_check(dir.checkpoint == 1, "point de reprise, client compris")
		await create_timer(3.0).timeout
		_check(get_nodes_in_group("players").all(func(p): return p.global_position.y > 3.0), "le client tient sur le pont")
		dir._advance()
		_check(await _until(func(): return dir.offer.size() == 3, 5.0), "faveurs proposées")
		dir.choose_favor(dir.offer[0])
		_check(await _until(func(): return dir.stage == 2, 8.0) and gs.favors.size() == 2, "les deux choix reçus", str(gs.favors))
		await create_timer(1.5).timeout
		dir._rpc_enter_stage.rpc(3)
		await create_timer(2.0).timeout
		var boss: Node = dir.boss
		boss._enter(boss.WAIT, 60.0)
		gs.favors = {1: ["secours"]}
		var pal: CharacterBody3D = get_nodes_in_group("players").filter(func(p): return p != me)[0]
		pal.server_damage(500.0, 0)
		me.global_position = pal.global_position + Vector3(1.5, 0, 0)
		_check(await _until(func(): return not pal.dead, 4.0), "l'hôte relève le client")
		await create_timer(1.0).timeout
		boss.server_hit(400.0)
		await create_timer(3.0).timeout
		_check(boss.health < boss.max_health - 401.0, "la grenade du client blesse le boss", "%d / %d" % [boss.health, boss.max_health])
		boss._phase = 2
		boss.server_hit(9000.0)
		await create_timer(6.5).timeout
	else:
		me.global_position = Vector3(1, 4.1, -59)
		_check(await _until(func(): return dir._gates[0]["amount"] > 0.95, 4.0), "client : le pont paraît")
		_check(await _until(func(): return dir.checkpoint == 1, 3.0), "client : point de reprise")
		await create_timer(1.0).timeout
		me.global_position = Vector3(0, 4.2, -75)
		await create_timer(1.5).timeout
		_check(me.is_on_floor() and me.global_position.y > 3.5, "client : debout sur le pont", str(me.global_position))
		_check(await _until(func(): return dir.offer.size() == 3, 8.0), "client : faveurs proposées", str(dir.offer))
		await create_timer(1.0).timeout
		var wanted: String = dir.offer[2]
		var panel: Node = world.get_node("HUD")._favor_panel
		panel.find_children("*", "Button", true, false)[2].pressed.emit()
		_check(await _until(func(): return gs.favors.get(me.peer_id, []) == [wanted], 2.0), "client : la carte cliquée est acquise", str(gs.favors))
		_check(await _until(func(): return dir.stage == 2, 5.0), "client : étape 2")
		_check(is_equal_approx(me.health, gs.max_health_of(me.peer_id)), "client : vitalité pleine", str(me.health))
		_check(await _until(func(): return dir.stage == 3 and dir.boss != null, 8.0), "client : étape du boss")
		gs.favors = {1: ["secours"]}
		_check(await _until(func(): return dir.boss.max_health > 3000.0, 3.0), "client : vie du boss", str(dir.boss.max_health))
		await create_timer(1.0).timeout
		_check(me.global_position.distance_to(Vector3(0, 0, 21)) < 5.0, "client : placé à l'entrée de l'antre")
		_check(await _until(func(): return me.dead, 4.0), "client : à terre")
		var fell := me.global_position
		_check(await _until(func(): return not me.dead, 4.0) and me.global_position.distance_to(fell) < 1.0, "client : relevé sur place", str(me.global_position))
		await create_timer(0.3).timeout
		_check(me.health < 80.0 and me.health > 40.0, "client : à mi-vie", str(me.health))
		_check(await _until(func(): return dir.boss.health < dir.boss.max_health - 300.0, 4.0), "client : voit les dégâts")
		me.global_position = dir.boss.global_position + Vector3(3.4, 0.1, 0)
		await create_timer(0.3).timeout
		me.equip("grenade")
		await create_timer(0.2).timeout
		me._use_weapon(true)
		_check(await _until(func(): return get_nodes_in_group("mines").size() == 1, 1.0), "client : sa mine est posée")
		_check(await _until(func(): return dir.boss.state == dir.boss.DEAD, 6.0), "client : voit tomber le boss")
		_check(await _until(func(): return world.get_node("HUD").end_panel.visible, 5.0), "client : bilan")
	print("NET COOP ", "ECHEC" if _failed else "OK")
	quit(1 if _failed else 0)
