extends SceneTree
## Captures de la V1.5. Usage :
## godot --path . --resolution 1280x720 -s res://scripts/visual_v15.gd -- --out /tmp/v15 [--coop]

var _out := "/tmp/v15"
var _cam: Camera3D
var _me: CharacterBody3D


func _init() -> void:
	call_deferred("_go")


func _shot(shot_name: String, wait: float = 0.5) -> void:
	await create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_%s.png" % [_out, shot_name])
	print("CAPTURE ", shot_name, " fps=", Engine.get_frames_per_second())


func _free_cam(from: Vector3, target: Vector3) -> void:
	_cam.look_at_from_position(from, target)
	_cam.current = true


func _place(pos: Vector3, yaw: float) -> void:
	_me.global_position = pos
	_me.velocity = Vector3.ZERO
	_me._yaw = yaw
	_me.rotation.y = yaw
	_me.camera.current = true


func _go() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	if args.has("--out"):
		_out = args[args.find("--out") + 1]
	var coop := args.has("--coop")
	var gs: Node = root.get_node("GameState")
	var net: Node = root.get_node("NetworkManager")
	gs.local_player_name = "Edouard"

	if not coop:
		change_scene_to_file("res://scenes/ui/lobby.tscn")
		await create_timer(0.8).timeout
		current_scene._on_host_pressed()
		gs.set_host_match("ffa", "cargaison")
		await _shot("salon")
		current_scene._on_config_pressed()
		await _shot("config")
	else:
		net.host_game(7989)
		gs.set_host_match("coop", "voxel")
	net.request_start_match()
	await create_timer(3.0).timeout
	var world: Node = root.get_node("GameWorld")
	_me = get_nodes_in_group("players")[0]
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.far = 400.0
	world.add_child(_cam)
	for i in range(1, 8):
		gs.ensure_player(40 + i)
		world._spawn_player_local(40 + i, i)
		gs.player_stats[40 + i]["name"] = ["Marquise", "Chevalier", "Vicomte", "Baronne", "Abbé", "Duchesse", "Mousquetaire"][i - 1]
	root.get_node("MatchManager").scores_updated.emit()

	if not coop:
		_free_cam(Vector3(-34, 46, 40), Vector3(0, 0, 2))
		await _shot("carte")
		_place(Vector3(-12, 0.1, 3), -PI * 0.5)
		_me.equip("grenade")
		await _shot("hud8")
		# La touche W, comme au clavier.
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_Z
		ev.pressed = true
		var before := _me.global_position
		Input.parse_input_event(ev)
		await create_timer(0.7).timeout
		ev = ev.duplicate()
		ev.pressed = false
		Input.parse_input_event(ev)
		print("TOUCHE W mines=", get_nodes_in_group("mines").size(), " deplacement=", snappedf(_me.global_position.distance_to(before), 0.01),
			" libelle=", root.get_node("Controls").binding_text("mine"))
		_me._pitch = -0.7
		_me.head.rotation.x = -0.7
		_me._net_kill_reward()
		await _shot("mine", 0.9)
		_me.head.rotation.x = 0.0
		_me._pitch = 0.0
		_place(Vector3(0, 0.1, 13.5), PI * 0.5)
		await _shot("allee")
		var eight: Array = get_nodes_in_group("players")
		for i in eight.size():
			eight[i].global_position = Vector3(-24 + i * 1.9, 0.1, 0)
			eight[i].rotation.y = PI
		_me._yaw = PI
		_free_cam(Vector3(-17, 3.2, 8.5), Vector3(-17, 1.2, 0))
		await _shot("huit")
		world.get_node("PauseMenu")._set_open(true)
		world.get_node("PauseMenu")._show_binds()
		await _shot("touches")
	else:
		var dir: Node = world.coop
		await _shot("etape1", 1.0)
		_free_cam(Vector3(34, 30, -20), Vector3(0, 4, -70))
		await _shot("etape1_vue")
		dir._rpc_enter_stage(2)
		_free_cam(Vector3(36, 36, -20), Vector3(0, 8, -80))
		await _shot("etape2_vue", 1.0)
		_free_cam(Vector3(9, 19, -70), Vector3(0, 14, -90))
		await _shot("barres")
		dir._rpc_enter_stage(3)
		await create_timer(1.0).timeout
		var boss: Node = dir.boss
		_me.camera.current = true
		await _shot("boss")
		_free_cam(Vector3(11, 4, 6), boss.global_position + Vector3.UP * 4.0)
		await _shot("boss_pres")
		boss._enter(boss.WAVE, 0.05)
		_free_cam(Vector3(20, 16, 20), Vector3(0, 2, -4))
		await _shot("onde", 0.8)
		boss.server_hit(99999.0)
		_me.camera.current = true
		await _shot("bouclier")
		root.get_node("MatchManager").finish_coop()
		await _shot("bilan")
	quit(0)
