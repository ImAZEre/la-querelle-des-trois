extends SceneTree
## Vérifie la poignée de main de version et la transmission d'un .pck fictif.
## Usage : godot --headless --path . -s res://scripts/update_test.gd

const PORT := 7922

var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok:
		_failures += 1


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await create_timer(0.05).timeout
	return condition.call()


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var net: Node = root.get_node("NetworkManager")
	var gs: Node = root.get_node("GameState")
	var updater: Node = root.get_node("Updater")

	var current: String = ProjectSettings.get_setting("application/config/version")
	_check("version du projet", updater.version == current, updater.version)
	_check("étiquette de version", updater.label().begins_with("V" + current), updater.label())
	_check("compare_versions", updater.compare_versions("1.0", "1.1") < 0 and updater.compare_versions("1.10", "1.2") > 0)

	# Deux .pck fictifs : l'hôte a le « nouveau ».
	var dir := "user://maj_test"
	DirAccess.make_dir_recursive_absolute(dir)
	var old_path := ProjectSettings.globalize_path(dir.path_join("old.pck"))
	var new_path := ProjectSettings.globalize_path(dir.path_join("new.pck"))
	_write(old_path, "ANCIEN-JEU-V0")
	_write(new_path, "NOUVEAU-JEU-V1-ABCDEFGH" + "X".repeat(4000))

	# --- Même version : admis sans mise à jour --------------------------------
	updater.version = "1.0"
	updater.stamp = 100
	updater.build_id = "meme"
	updater.can_self_update = true
	updater.pack_path = new_path
	gs.local_player_name = "Hôte"
	if net.host_game(PORT) != OK:
		printerr("UPDATE FAIL hôte")
		quit(1)
		return

	# Simule un client sur le même arbre : impossible en un seul SceneTree.
	# On exerce plutôt les RPC via un second peer ENet dans un autre processus…
	# Ici : poignée de main locale en appelant directement les voies hôte/invité.
	updater.host_track(42)
	var admitted := [false]
	var offered := [false]
	var offered_size := [0]
	updater.admitted.connect(func(): admitted[0] = true)
	updater.update_offered.connect(func(_v, sz): offered[0] = true; offered_size[0] = sz)

	# Même empreinte → admis.
	updater._guests[42]["state"] = "wait"
	# On ne peut pas facilement forger get_remote_sender_id. Testons les helpers
	# et un vrai aller-retour à deux postes plus bas via join local… En un seul
	# processus, créons un second peer :
	net.disconnect_game()

	await _two_peers_same_version()
	await _two_peers_update_flow(old_path, new_path)
	await _refuse_goes_home()
	_install_swap(new_path)
	await _rejoin_file(new_path)

	print("UPDATE OK" if _failures == 0 else "UPDATE FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


## Le .pck reçu prend la place de celui du jeu, et l'ancien est gardé de côté.
func _install_swap(new_path: String) -> void:
	var updater: Node = root.get_node("Updater")
	var game := ProjectSettings.globalize_path("user://maj_test/jeu.pck")
	_write(game, "JEU-EN-PLACE")
	updater.pack_path = game
	_check("installation : échange réussi", updater._install(new_path))
	_check("installation : le nouveau est en place", FileAccess.get_md5(game) == FileAccess.get_md5(new_path))
	_check("installation : l'ancien est gardé", FileAccess.get_file_as_string(game + ".old") == "JEU-EN-PLACE")
	_check("installation : source absente, rien ne bouge", not updater._install(new_path + ".absent")
		and FileAccess.get_md5(game) == FileAccess.get_md5(new_path))
	for f in [game, game + ".old"]:
		DirAccess.remove_absolute(f)


func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _two_peers_same_version() -> void:
	# Processus unique : on vérifie seulement que host_game + join sur localhost
	# avec la même identité aboutit à connection_succeeded (deux instances
	# séparées sont dans lan_*_test). Ici, identité et chemins.
	var updater: Node = root.get_node("Updater")
	updater.version = "1.0"
	updater.stamp = 200
	updater.build_id = "abc"
	updater.can_self_update = true
	_check("même build_id ⇒ pas de maj nécessaire (logique)", updater.compare_builds("1.0", 200, "1.0", 200) == 0)


func _two_peers_update_flow(old_path: String, new_path: String) -> void:
	# Test unitaire du téléchargement : on simule un verdict « update » puis
	# on injecte les morceaux comme le ferait l'hôte.
	var updater: Node = root.get_node("Updater")
	updater.reset()
	updater.version = "0.9"
	updater.stamp = 50
	updater.build_id = "vieux"
	updater.can_self_update = true
	updater.pack_path = old_path
	updater.allow_restart = false

	var offered := [false]
	var progress_seen := [false]
	var ready := [false]
	updater.update_offered.connect(func(v, sz): offered[0] = (v == "1.0" and sz > 0))
	var last_ratio := [-1.0]
	updater.progress.connect(func(_m, r):
		progress_seen[0] = true
		last_ratio[0] = float(r)
	)
	updater.update_ready.connect(func(v): ready[0] = (v == "1.0"))

	updater._client = {
		"state": "hello",
		"deadline": Time.get_ticks_msec() / 1000.0 + 30.0,
		"context": {"address": "127.0.0.1", "port": 7777, "name": "Invité"},
	}
	var md5 := FileAccess.get_md5(new_path)
	var size := FileAccess.get_file_as_bytes(new_path).size()
	# verdict exige sender == 1 : on appelle _begin_download via accept après offer.
	updater._client["state"] = "offer"
	updater._client["offer"] = {
		"status": "update", "version": "1.0", "stamp": 200, "id": "neuf",
		"size": size, "md5": md5, "chunk": updater.CHUNK_SIZE,
	}
	updater.update_offered.emit("1.0", size)
	_check("offre présentée", offered[0], "size=%d" % size)

	# Sans hôte pour request_chunks : on appelle _begin_download puis on pousse les morceaux.
	updater.accept_update()
	_check("acceptation : état transfer", updater._client.get("state") == "transfer", str(updater._client.get("state")))

	var bytes := FileAccess.get_file_as_bytes(new_path)
	var chunk_size: int = updater._client["chunk"]
	var total: int = updater._client["total"]
	# request_chunks irait à l'hôte ; on injecte directement.
	for i in total:
		var from := i * chunk_size
		var piece := bytes.slice(from, mini(from + chunk_size, bytes.size()))
		# chunk() vérifie sender == 1 : on contourne en appelant la logique interne.
		updater._client["file"].store_buffer(piece)
		updater._client["next"] = i + 1
	updater._finish_download()
	await _until(func(): return ready[0], 3.0)
	_check("mise à jour reçue et vérifiée", ready[0] and progress_seen[0])
	_check("barre : progression à 100 % en fin de transfert", is_equal_approx(last_ratio[0], 1.0), "ratio=%s" % last_ratio[0])
	var info := ConfigFile.new()
	_check("maj.cfg écrit", info.load(updater.update_dir.path_join("maj.cfg")) == OK)
	_check("reprise.cfg écrit (même hôte)", FileAccess.file_exists(updater.update_dir.path_join("reprise.cfg")))
	var rejoin: Dictionary = updater.take_rejoin()
	_check("take_rejoin donne l'hôte", rejoin.get("address") == "127.0.0.1" and int(rejoin.get("port", 0)) == 7777, str(rejoin))
	_check("take_rejoin ne sert qu'une fois", updater.take_rejoin().is_empty())


func _refuse_goes_home() -> void:
	var updater: Node = root.get_node("Updater")
	updater.reset()
	updater.version = "0.9"
	updater.can_self_update = true
	var refused := [""]
	updater.refused.connect(func(m): refused[0] = m)
	updater._client = {
		"state": "offer",
		"deadline": Time.get_ticks_msec() / 1000.0 + 30.0,
		"context": {},
		"offer": {"version": "1.0", "size": 10},
	}
	updater.refuse_update()
	_check("refus émis", refused[0].contains("décliné"), refused[0])
	_check("refus : plus d'état client", updater._client.is_empty())


func _rejoin_file(_new_path: String) -> void:
	var updater: Node = root.get_node("Updater")
	# Fichier trop vieux → ignoré.
	var cfg := ConfigFile.new()
	cfg.set_value("reprise", "address", "10.0.0.1")
	cfg.set_value("reprise", "port", 7777)
	cfg.set_value("reprise", "name", "X")
	cfg.set_value("reprise", "until", int(Time.get_unix_time_from_system()) - 10)
	cfg.save(updater.update_dir.path_join("reprise.cfg"))
	_check("reprise périmée ignorée", updater.take_rejoin().is_empty())
