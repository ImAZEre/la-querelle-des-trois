extends SceneTree
## Transmission réelle d'un .pck entre deux postes.
## Hôte   : godot --headless --path . -s res://scripts/lan_update_test.gd -- --role host
## Client : godot --headless --path . -s res://scripts/lan_update_test.gd -- --role client

const PORT := 7923
const PACK_TEXT := "QUERELLE-MAJ-V1-PAYLOAD-"


func _init() -> void:
	call_deferred("_run")


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await create_timer(0.05).timeout
	return condition.call()


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--role")
	var role := args[at + 1] if at >= 0 and at + 1 < args.size() else "host"
	if role == "host":
		await _host()
	else:
		await _client()


func _pack_path(name: String) -> String:
	var dir := "user://maj_test"
	DirAccess.make_dir_recursive_absolute(dir)
	return ProjectSettings.globalize_path(dir.path_join(name))


func _host() -> void:
	var net: Node = root.get_node("NetworkManager")
	var updater: Node = root.get_node("Updater")
	var path := _pack_path("host.pck")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(PACK_TEXT + "X".repeat(80000))
	f.close()

	updater.version = "1.0"
	updater.stamp = 5000
	updater.build_id = "build-hote"
	updater.can_self_update = true
	updater.pack_path = path
	updater.allow_restart = false

	root.get_node("GameState").local_player_name = "HôteMaj"
	if net.host_game(PORT) != OK:
		printerr("LAN UPDATE HOST FAIL ouverture")
		quit(1)
		return

	var notices: Array = []
	updater.host_notice.connect(func(m): notices.append(m))
	# L'invité se met à jour puis se déconnecte : on ne le voit jamais dans le Salon.
	var transferred := await _until(func():
		for m in notices:
			if str(m).contains("reçoit votre version"):
				return true
		return false
	, 20.0)
	print("LAN UPDATE HOST %s  notices=%s" % ["OK" if transferred else "FAIL", notices])
	await create_timer(6.0).timeout
	quit(0 if transferred else 1)


func _client() -> void:
	var net: Node = root.get_node("NetworkManager")
	var updater: Node = root.get_node("Updater")
	updater.version = "0.9"
	updater.stamp = 100
	updater.build_id = "build-vieux"
	updater.can_self_update = true
	updater.pack_path = ""
	updater.allow_restart = false

	root.get_node("GameState").local_player_name = "InvitéMaj"
	var offered := [false]
	var ready := [false]
	updater.update_offered.connect(func(v, sz): offered[0] = v == "1.0" and sz > 1000)
	updater.update_ready.connect(func(v): ready[0] = v == "1.0")

	if net.join_game("127.0.0.1", PORT) != OK:
		printerr("LAN UPDATE CLIENT FAIL join")
		quit(1)
		return

	var got_offer := await _until(func(): return offered[0], 10.0)
	print("LAN UPDATE CLIENT offre=%s" % got_offer)
	if not got_offer:
		quit(1)
		return
	updater.accept_update()
	var got_ready := await _until(func(): return ready[0], 20.0)
	var rejoin: Dictionary = updater.take_rejoin()
	var ok: bool = got_ready and rejoin.get("address") == "127.0.0.1" and int(rejoin.get("port", 0)) == PORT
	print("LAN UPDATE CLIENT %s  ready=%s rejoin=%s" % ["OK" if ok else "FAIL", ready[0], rejoin])
	await create_timer(1.0).timeout
	quit(0 if ok else 1)
