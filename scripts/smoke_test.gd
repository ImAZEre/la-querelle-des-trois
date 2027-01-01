extends SceneTree
## Usage : godot --headless --path . -s res://scripts/smoke_test.gd


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var port := 7966
	var host_gs: Node = root.get_node("GameState")
	var host_net: Node = root.get_node("NetworkManager")
	host_gs.local_player_name = "Hôte"
	var err: Error = host_net.host_game(port)
	if err != OK:
		printerr("SMOKE FAIL hôte ", err)
		quit(1)
		return

	host_net.request_start_match()
	await create_timer(2.8).timeout

	var players: Array = get_nodes_in_group("players")
	var spawns: Array = get_nodes_in_group("spawn_points")
	var world: Node = root.get_node_or_null("GameWorld")
	if world == null or players.size() != 1 or spawns.size() != 8:
		printerr("SMOKE FAIL scène players=", players.size(), " spawns=", spawns.size())
		quit(1)
		return

	var arena: Node = world.get_node("ArenaGenerator")
	if arena.blocks.size() < 20:
		printerr("SMOKE FAIL trop peu de blocs: ", arena.blocks.size())
		quit(1)
		return
	for cell in arena.blocks:
		for y in range(1, cell.y):
			if not arena.blocks.has(Vector3i(cell.x, y, cell.z)):
				printerr("SMOKE FAIL colonne trouée ", cell)
				quit(1)
				return

	var player: Node = players[0]
	if not player.is_unlocked("pan") or not player.is_unlocked("pickaxe") or player.is_unlocked("portal"):
		printerr("SMOKE FAIL déblocages armes")
		quit(1)
		return
	if player.get_node("Model").get_child_count() < 1:
		printerr("SMOKE FAIL modèle dinosaure vide")
		quit(1)
		return
	if world.get_node_or_null("PauseMenu") == null:
		printerr("SMOKE FAIL menu pause absent")
		quit(1)
		return

	# Vérifie que les actions d'armes et de vue existent
	for a in ["toggle_view", "weapon_1", "weapon_7", "glide", "pause"]:
		if not InputMap.has_action(a):
			printerr("SMOKE FAIL action manquante ", a)
			quit(1)
			return

	print("SMOKE OK  blocks=", arena.blocks.size(), "  dino_parts=", player.get_node("Model").get_child_count())
	quit(0)
