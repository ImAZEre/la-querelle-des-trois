extends SceneTree
## Client de test LAN : godot --headless --path . -s res://scripts/lan_client_test.gd -- --name Nom [--peers 8]


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	var pname := "Client"
	var want := int(args[args.find("--peers") + 1]) if args.has("--peers") else 3
	var i := 0
	while i < args.size():
		if args[i] == "--name" and i + 1 < args.size():
			pname = args[i + 1]
			i += 2
			continue
		i += 1
	root.get_node("GameState").local_player_name = pname
	var err: Error = root.get_node("NetworkManager").join_game("127.0.0.1", 7971)
	if err != OK:
		printerr("CLIENT FAIL join ", err)
		quit(1)
		return
	print("CLIENT joining as ", pname)
	var deadline := Time.get_ticks_msec() + 20000
	var ok := false
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
		var players: Array = get_nodes_in_group("players")
		if players.size() >= want:
			await create_timer(2.5).timeout
			var gs: Node = root.get_node("GameState")
			var me: Node = players.filter(func(p): return p.is_multiplayer_authority())[0]
			print("CLIENT OK ", pname, " players=", players.size(), " mode=", gs.match_mode, " carte=", gs.map_id,
				" au sol=", me.is_on_floor(), " chrono=", snappedf(root.get_node("MatchManager").time_left, 0.1))
			ok = true
			break
	if not ok:
		printerr("CLIENT FAIL ", pname, " players=", get_nodes_in_group("players").size())
		quit(1)
		return
	# Reste connecté pour laisser l'hôte valider avant la déconnexion.
	await create_timer(6.0).timeout
	quit(0)
