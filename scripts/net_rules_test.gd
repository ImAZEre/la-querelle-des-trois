extends SceneTree
## Vérifie, entre deux postes : dégâts de chute d'un client arbitrés par le serveur,
## étiquettes de nom, éclair rouge vu chez l'adversaire, tuyau emprunté par un
## client, scores de round transmis puis remis à zéro.
## Hôte   : godot --headless --path . -s res://scripts/net_rules_test.gd -- --role host
## Client : godot --headless --path . -s res://scripts/net_rules_test.gd -- --role client

const PORT := 7944


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	var role := "host"
	var at := args.find("--role")
	if at >= 0 and at + 1 < args.size():
		role = args[at + 1]
	if role == "host":
		await _host()
	else:
		await _client()


func _wait_players(count: int, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
		if get_nodes_in_group("players").size() >= count:
			return true
	return false


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await create_timer(0.05).timeout
	return condition.call()


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _host() -> void:
	var net: Node = root.get_node("NetworkManager")
	root.get_node("GameState").local_player_name = "Hôte"
	if net.host_game(PORT) != OK:
		printerr("NET HOST FAIL ouverture")
		quit(1)
		return
	var deadline := Time.get_ticks_msec() + 15000
	while net.get_player_count() < 2 and Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
	await create_timer(0.75).timeout
	net.request_start_match()
	if not await _wait_players(2, 10.0):
		printerr("NET HOST FAIL joueurs")
		quit(1)
		return
	var remote: Node = null
	var mine: Node = null
	for p in get_nodes_in_group("players"):
		if p.peer_id != 1:
			remote = p
		else:
			mine = p
	var gs: Node = root.get_node("GameState")
	var mm: Node = root.get_node("MatchManager")
	var arena: Node = root.get_node("GameWorld/ArenaGenerator")
	# Le client se laisse tomber de 20 m : le serveur doit lui retirer 44 points.
	deadline = Time.get_ticks_msec() + 9000
	while Time.get_ticks_msec() < deadline and remote.health > 99.0:
		await create_timer(0.1).timeout
	var label: Label3D = remote.get_node("NameLabel")
	var ok: bool = absf(remote.health - 56.0) < 3.0 and label.visible and label.text == "Invité"
	print("NET HOST %s  santé du client vue par le serveur=%.1f  étiquette=%s visible=%s" % ["OK" if ok else "FAIL", remote.health, label.text, label.visible])

	# L'hôte encaisse un coup : le client doit voir son dinosaure rougir.
	await create_timer(3.0).timeout
	mine.server_damage(7.0, 0)

	# Le client grimpe sur un tuyau : le serveur l'envoie à l'autre.
	var pipe_b: Vector3 = arena.pipes[1].global_position
	var piped := await _until(func(): return _flat_dist(remote.global_position, pipe_b) < 9.0, 12.0)
	print("NET HOST %s  client passé par le tuyau (à %.1f m de la sortie)" % ["OK" if piped else "FAIL", _flat_dist(remote.global_position, pipe_b)])
	ok = ok and piped

	# Une querelle, puis la fin du round : scores transmis, puis remis à zéro.
	await create_timer(1.0).timeout
	mm.report_kill(1, remote.peer_id)
	mm.time_left = 0.2
	await _until(func(): return mm.current_round == 2 and not mm.between_rounds, 10.0)
	var reset: bool = gs.player_stats[1]["kills"] == 0 and gs.round_history.size() == 1 and gs.get_round_score(1, 0)["kills"] == 1
	print("NET HOST %s  round 2 : comptes à zéro, round 1 en mémoire" % ("OK" if reset else "FAIL"))
	ok = ok and reset
	await create_timer(2.5).timeout
	quit(0 if ok else 1)


func _client() -> void:
	root.get_node("GameState").local_player_name = "Invité"
	if root.get_node("NetworkManager").join_game("127.0.0.1", PORT) != OK:
		printerr("NET CLIENT FAIL connexion")
		quit(1)
		return
	if not await _wait_players(2, 20.0):
		printerr("NET CLIENT FAIL joueurs")
		quit(1)
		return
	await create_timer(1.0).timeout
	var me: CharacterBody3D = null
	var other: Node = null
	for p in get_nodes_in_group("players"):
		if p.is_multiplayer_authority():
			me = p
		else:
			other = p
	me.global_position += Vector3.UP * 20.0
	await create_timer(2.5).timeout
	var label: Label3D = other.get_node("NameLabel")
	var ok: bool = absf(me.health - 56.0) < 3.0 and label.visible and label.text == "Hôte" and not me.get_node("NameLabel").visible
	print("NET CLIENT %s  santé=%.1f  étiquette adverse=%s visible=%s" % ["OK" if ok else "FAIL", me.health, label.text, label.visible])

	var gs: Node = root.get_node("GameState")
	var mm: Node = root.get_node("MatchManager")
	var sfx: Node = root.get_node("Sfx")
	var arena: Node = root.get_node("GameWorld/ArenaGenerator")

	# L'hôte est touché : son dinosaure rougit sur cet écran.
	var flashed := await _until(func(): return other.model.is_flashing(), 8.0)
	print("NET CLIENT %s  l'adversaire touché rougit (sa santé vue d'ici=%.1f)" % ["OK" if flashed and other.health < 99.0 else "FAIL", other.health])
	ok = ok and flashed and other.health < 99.0
	# … et le montant du coup s'affiche au-dessus de lui.
	var numbers: Array = get_nodes_in_group("damage_numbers")
	var shown: String = numbers[0].get_child(1).text if numbers.size() == 1 else "rien"
	var above: bool = numbers.size() == 1 and numbers[0].global_position.distance_to(other.global_position + Vector3.UP * 3.3) < 1.5
	print("NET CLIENT %s  chiffre de dégâts au-dessus de l'adversaire : %s" % ["OK" if shown == "-7" and above else "FAIL", shown])
	ok = ok and shown == "-7" and above

	# Tuyau : d'un bout à l'autre de la carte en un instant.
	var pipe_a: Vector3 = arena.pipes[0].global_position
	var pipe_b: Vector3 = arena.pipes[1].global_position
	me.velocity = Vector3.ZERO
	me.global_position = pipe_a + Vector3.UP * 3.25
	var piped := await _until(func(): return _flat_dist(me.global_position, pipe_b) < 4.0, 3.0)
	await create_timer(2.0).timeout
	var settled: bool = _flat_dist(me.global_position, pipe_b) < 14.0 and absf(me.health - 56.0) < 3.0
	print("NET CLIENT %s  tuyau : téléporté=%s, posé à %.1f m de la sortie, santé=%.1f, son joué=%s" % [
		"OK" if piped and settled else "FAIL", piped, _flat_dist(me.global_position, pipe_b), me.health, sfx.play_counts.get("tuyau", 0)])
	ok = ok and piped and settled and int(sfx.play_counts.get("tuyau", 0)) >= 1

	# Scores : le round 1 arrive par le réseau, puis les comptes repartent de zéro.
	var archived := await _until(func(): return gs.round_history.size() == 1, 12.0)
	var mine_r1: Dictionary = gs.get_round_score(me.peer_id, 0)
	var host_r1: Dictionary = gs.get_round_score(1, 0)
	var history_ok: bool = archived and mine_r1 == {"kills": 0, "deaths": 1} and host_r1 == {"kills": 1, "deaths": 0}
	await _until(func(): return mm.current_round == 2 and not mm.between_rounds, 10.0)
	var reset: bool = gs.player_stats[1]["kills"] == 0 and gs.player_stats[me.peer_id]["deaths"] == 0 \
			and is_equal_approx(gs.get_average_kd(1), 1.0) and gs.round_history.size() == 1
	print("NET CLIENT %s  round 1 reçu=%s (moi %s, hôte %s), round 2 à zéro=%s" % ["OK" if history_ok and reset else "FAIL", archived, mine_r1, host_r1, reset])
	ok = ok and history_ok and reset
	await create_timer(1.0).timeout
	quit(0 if ok else 1)
