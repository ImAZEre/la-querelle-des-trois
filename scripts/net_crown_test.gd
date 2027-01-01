extends SceneTree
## La Couronne sur deux postes réels. Usage : lancer deux fois, `-- --host` puis `-- --join`.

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
	var who := "hôte : " if host else "client : "
	var net: Node = root.get_node("NetworkManager")
	var gs: Node = root.get_node("GameState")
	gs.local_player_name = "Hôte" if host else "Rival"
	if host:
		net.host_game(7974)
		gs.set_host_match("couronne", "cargaison")
		await _until(func(): return net.get_player_count() >= 2, 15.0)
		await create_timer(0.8).timeout
		net.request_start_match()
	else:
		net.join_game("127.0.0.1", 7974)
	_check(await _until(func(): return get_nodes_in_group("players").size() == 2, 20.0), who + "deux joueurs")
	var world: Node = root.get_node("GameWorld")
	var me: CharacterBody3D = get_nodes_in_group("players").filter(func(p): return p.is_multiplayer_authority())[0]
	var other: CharacterBody3D = get_nodes_in_group("players").filter(func(p): return p != me)[0]
	var rival: int = other.peer_id if host else me.peer_id
	_check(await _until(func(): return world.crown != null, 2.0) and gs.is_crown(), who + "mode couronne")
	var crown: Node3D = world.crown
	await create_timer(2.0).timeout
	if not host:
		me.global_position = crown.global_position + Vector3(0.3, 0.1, 0)
	_check(await _until(func(): return crown.holder_id == rival, 5.0), who + "le client s'en empare")
	_check(crown._aura.visible == host, who + "l'aura se voit chez l'autre, pas chez le porteur")
	var wearer: CharacterBody3D = me if me.peer_id == rival else other
	_check(await _until(func(): return wearer.health <= 50.0, 2.0), who + "le porteur n'a que 50 de vitalité", str(wearer.health))
	await create_timer(3.2).timeout
	_check(gs.crown_points(rival) >= 2 and gs.crown_points(rival) <= 4, who + "points reçus", str(gs.player_stats[rival]["crown"]))
	if host:
		me.global_position = other.global_position + Vector3(6, 0.1, 0)
		await create_timer(0.3).timeout
		other.server_damage(500.0, 1)
		await create_timer(0.2).timeout
		_check(crown.holder_id == 0, who + "elle tombe")
		me.global_position = crown.global_position + Vector3(0.3, 0.1, 0)
	_check(await _until(func(): return crown.holder_id == 1, 6.0), who + "l'hôte la reprend")
	_check(crown._aura.visible == not host, who + "l'aura a changé de camp")
	_check(await _until(func(): return me.health <= 50.0 if host else other.health <= 50.0, 2.0), who + "l'hôte porteur n'a que 50", str(me.health if host else other.health))
	await create_timer(2.5).timeout
	_check(gs.crown_points(1) >= 1, who + "l'hôte marque", str(gs.player_stats[1]["crown"]))
	if host:
		await create_timer(1.0).timeout
	print("NET CROWN ", "ECHEC" if _failed else "OK")
	quit(1 if _failed else 0)
