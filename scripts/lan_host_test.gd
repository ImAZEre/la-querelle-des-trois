extends SceneTree
## Hôte de test LAN : godot --headless --path . -s res://scripts/lan_host_test.gd -- [--peers 8] [--mode coop] [--map cargaison]


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var port := 7971
	var args := OS.get_cmdline_user_args()
	var want := int(args[args.find("--peers") + 1]) if args.has("--peers") else 3
	var mode: String = args[args.find("--mode") + 1] if args.has("--mode") else "ffa"
	var map: String = args[args.find("--map") + 1] if args.has("--map") else "voxel"
	root.get_node("GameState").local_player_name = "Hôte"
	var err: Error = root.get_node("NetworkManager").host_game(port)
	if err != OK:
		printerr("HOST FAIL ", err)
		quit(1)
		return
	root.get_node("GameState").set_host_match(mode, map)
	print("HOST READY port=", port)
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
		var count: int = root.get_node("NetworkManager").get_player_count()
		print("HOST peers=", count)
		if count >= want:
			break
	if root.get_node("NetworkManager").get_player_count() < want:
		printerr("HOST FAIL timeout peers=", root.get_node("NetworkManager").get_player_count())
		quit(1)
		return
	# Laisse ENet stabiliser les pairs avant le changement de scène.
	await create_timer(0.75).timeout
	root.get_node("NetworkManager").request_start_match()
	deadline = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		await create_timer(0.25).timeout
		var players: Array = get_nodes_in_group("players")
		print("HOST players_spawned=", players.size())
		if players.size() >= want:
			# Laisse vivre la partie : positions, étapes, synchronisations.
			await create_timer(5.0).timeout
			var spots := {}
			for p in players:
				spots[Vector3i(p.global_position.round())] = true
			print("HOST OK places distinctes=", spots.size())
			quit(0 if spots.size() == want else 1)
			return
	printerr("HOST FAIL spawn count")
	quit(1)
