extends SceneTree
## Démarre une partie solo et enregistre quelques captures de contrôle, puis quitte.
## Usage : godot --path . --resolution 1280x720 -s res://scripts/visual_boot.gd -- --out /tmp/querelle
## Sans --out : reste ouvert, à la 3e personne (inspection à la main).

var _out := ""
var _player: CharacterBody3D
var _cam: Camera3D


func _init() -> void:
	call_deferred("_go")


func _shot(shot_name: String) -> void:
	await create_timer(0.6).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_%s.png" % [_out, shot_name])
	print("CAPTURE ", shot_name)


func _place(pos: Vector3, yaw: float, third: bool, weapon: String) -> void:
	_player.global_position = pos
	_player.velocity = Vector3.ZERO
	_player.rotation.y = yaw
	_player._yaw = yaw
	_player.third_person = third
	_player.equip(weapon)
	_player.camera.current = true


## Caméra libre, pour les vues que le joueur n'a pas.
func _free_cam(from: Vector3, target: Vector3) -> void:
	_cam.look_at_from_position(from, target)
	_cam.current = true


func _go() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--out")
	if at >= 0 and at + 1 < args.size():
		_out = args[at + 1]
	root.get_node("GameState").local_player_name = "Capture"
	root.get_node("NetworkManager").host_game(7988)
	root.get_node("NetworkManager").request_start_match()
	await create_timer(3.5).timeout
	var players: Array = get_nodes_in_group("players")
	if players.is_empty():
		printerr("VISUAL FAIL aucun joueur")
		quit(1)
		return
	_player = players[0]
	_place(Vector3(0, 0.1, 8), PI, true, "pan")
	if _out.is_empty():
		await create_timer(1.5).timeout
		print("VISUAL READY")
		return

	var mm: Node = root.get_node("MatchManager")
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.far = 400.0
	root.get_node("GameWorld").add_child(_cam)

	var world: Node = root.get_node("GameWorld")
	var arena: Node = world.get_node("ArenaGenerator")
	var gs: Node = root.get_node("GameState")

	# Trois cartes de caractères différents (une par thème rencontré).
	var seen := {}
	var seed_value := 0
	while seen.size() < 3 and seed_value < 60:
		seed_value += 1
		arena.generate(seed_value * 7919)
		if seen.has(arena.theme_name):
			continue
		seen[arena.theme_name] = true
		_free_cam(Vector3(-62, 80, 62), Vector3(0, 0, 0))
		await _shot("carte_%d_%s" % [seen.size(), arena.theme_name])

	# Un tuyau de près, à la 3e personne.
	var pipe: Vector3 = arena.pipes[0].global_position
	var toward := Vector3(-pipe.x, 0, -pipe.z).normalized()
	_place(pipe + toward * 7.0 + Vector3.UP * 0.1, atan2(toward.x, toward.z), true, "pan")
	await _shot("tuyau")
	_free_cam(pipe + toward * 5.0 + Vector3.UP * 7.0, pipe + Vector3.UP * 3.0)
	await _shot("tuyau_bouche")

	# L'éclair rouge d'un coup reçu, comparé au même dinosaure juste avant.
	var p := _player.global_position
	_free_cam(p + Vector3(-4.2, 2.6, -5.0), p + Vector3(0, 2.0, 0))
	await _shot("dino_normal")
	_player.model.play_hurt()
	# Le chiffre de dégâts tel qu'on le voit au-dessus d'un adversaire, et celui du HUD.
	Fx.damage_number(world, p + Vector3.UP * 3.3, 18.0, root.get_node("Tex").tex("degat"))
	_player.damaged.emit(18.0)
	await create_timer(0.2).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_dino_touche.png" % _out)
	print("CAPTURE dino_touche")

	# Tableau en cours de partie, puis bilan de fin (scores d'exemple).
	_place(Vector3(40.5, 0.1, 40.5), PI * 0.25, false, "pickaxe")
	gs.ensure_player(2)
	gs.player_stats[2]["name"] = "Marquise"
	gs.ensure_player(3)
	gs.player_stats[3]["name"] = "Chevalier"
	gs.round_history = [
		{1: {"kills": 4, "deaths": 2}, 2: {"kills": 3, "deaths": 3}, 3: {"kills": 1, "deaths": 3}},
		{1: {"kills": 2, "deaths": 4}, 2: {"kills": 5, "deaths": 1}, 3: {"kills": 2, "deaths": 4}},
	]
	gs.player_stats[1]["kills"] = 1
	gs.player_stats[2]["deaths"] = 1
	mm.current_round = 3
	mm.scores_updated.emit()
	await _shot("tableau")
	gs.round_history.append({1: {"kills": 3, "deaths": 1}, 2: {"kills": 2, "deaths": 2}, 3: {"kills": 0, "deaths": 2}})
	world.get_node("HUD")._on_match_ended(gs.get_winner_id())
	await _shot("bilan")

	# Menu d'Échap (volume) et panneau des touches.
	world.get_node("HUD").end_panel.visible = false
	var pause: Node = world.get_node("PauseMenu")
	pause._set_open(true)
	await _shot("menu")
	pause._show_binds()
	await _shot("touches")
	quit(0)
