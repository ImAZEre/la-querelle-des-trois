extends SceneTree
## Captures de la V1.6. Usage :
## godot --path . --resolution 1280x720 -s res://scripts/visual_v16.gd -- --out /tmp/v16 [--coop]

var _out := "/tmp/v16"
var _me: CharacterBody3D


func _init() -> void:
	call_deferred("_go")


func _shot(shot_name: String, wait: float = 0.5) -> void:
	await create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s_%s.png" % [_out, shot_name])
	print("CAPTURE ", shot_name, " fps=", Engine.get_frames_per_second())


func _place(pos: Vector3, target: Vector3) -> void:
	var d := target - pos
	_me.global_position = pos
	_me.velocity = Vector3.ZERO
	_me._yaw = atan2(-d.x, -d.z)
	_me.rotation.y = _me._yaw


## Un poste dégagé d'où l'on voit la cible : pas question de filmer depuis un bloc.
func _stand(target: Vector3, far: float) -> void:
	var space := _me.get_world_3d().direct_space_state
	for i in 32:
		var pos := target + Vector3(0, 0.1, far).rotated(Vector3.UP, TAU * i / 32.0)
		var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 1.6, target + Vector3.UP, 1)
		q.hit_from_inside = true
		if space.intersect_ray(q).is_empty():
			_place(pos, target)
			return
	print("AUCUNE VUE à ", far)


func _go() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	if args.has("--out"):
		_out = args[args.find("--out") + 1]
	var coop := args.has("--coop")
	var gs: Node = root.get_node("GameState")
	var net: Node = root.get_node("NetworkManager")
	gs.local_player_name = "Edouard"
	if coop:
		net.host_game(7989)
		gs.set_host_match("coop", "voxel")
	else:
		change_scene_to_file("res://scenes/ui/lobby.tscn")
		await create_timer(0.8).timeout
		current_scene._on_host_pressed()
		await _shot("salon_ratio")
		current_scene._mode_pick.select(1)
		current_scene._on_match_picked(1)
		await _shot("salon_couronne")
	net.request_start_match()
	await create_timer(3.0).timeout
	var world: Node = root.get_node("GameWorld")
	_me = get_nodes_in_group("players")[0]
	for i in range(1, 4):
		gs.ensure_player(40 + i)
		world._spawn_player_local(40 + i, i)
		gs.player_stats[40 + i]["name"] = ["Marquise", "Chevalier", "Vicomte"][i - 1]
	var pal: CharacterBody3D = world.players_root.get_node("41")
	if coop:
		var dir: Node = world.coop
		dir._advance()
		await _shot("faveurs", 4.0)
		dir.choose_favor(dir.offer[1])
		await _shot("attente", 0.5)
		gs.favors = {1: ["ailes", "secours"]}
		dir._rpc_enter_stage(3)
		dir.boss._enter(dir.boss.WAIT, 60.0)
		await create_timer(1.0).timeout
		_place(Vector3(-4, 0.1, 22), Vector3(4, 0, 17))
		pal.global_position = Vector3(0, 0.1, 19.5)
		await create_timer(0.3).timeout
		pal.server_damage(900.0, 0)
		await _shot("secours", 1.0)
	else:
		var crown: Node3D = world.crown
		_stand(crown.global_position, 7.0)
		await _shot("couronne_sol", 1.0)
		pal.global_position = crown.global_position + Vector3(0, 0.1, 0)
		await _shot("roi", 1.5)
		_stand(pal.global_position, 4.0)
		await _shot("roi_pres")
		# Un mur entre les deux : l'aura doit se voir au travers.
		_stand(pal.global_position, 7.0)
		var wall := MeshInstance3D.new()
		wall.mesh = BoxMesh.new()
		wall.mesh.size = Vector3(12, 6, 0.5)
		wall.material_override = root.get_node("Tex").world_mat("brique", 2.0)
		world.add_child(wall)
		wall.global_position = pal.global_position.lerp(_me.global_position, 0.4) + Vector3.UP
		wall.rotation.y = _me.rotation.y
		await _shot("roi_mur")
		gs.player_stats[1]["crown"] = 42.0
		gs.archive_round()
		world.get_node("HUD")._on_match_ended(1)
		await _shot("bilan_couronne")
	quit(0)
