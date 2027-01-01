extends SceneTree
## Découverte LAN de bout en bout, en pilotant le vrai écran de salon :
## le salon de l'hôte apparaît dans la liste ; un salon qui ne répond pas donne un
## message d'échec qui reste affiché ; puis « Rejoindre le Salon choisi » fait
## entrer l'invité, visible des deux côtés.
## Hôte   : godot --headless --path . -s res://scripts/lan_discovery_test.gd -- --role host
## Client : godot --headless --path . -s res://scripts/lan_discovery_test.gd -- --role client
## (Sur une seule machine : ne passe pas par le pare-feu, qui ne filtre pas la boucle locale.)

const PORT := 7791
const DEAD_PORT := 7793  ## personne n'écoute ici

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok:
		_failures += 1


## Attend qu'une condition devienne vraie ; renvoie faux si le délai expire.
func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await create_timer(0.1).timeout
	return condition.call()


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--role")
	var role: String = args[at + 1] if at >= 0 and at + 1 < args.size() else "host"
	if role == "host":
		await _host()
	else:
		await _client()


func _host() -> void:
	var net: Node = root.get_node("NetworkManager")
	root.get_node("GameState").local_player_name = "HôteBalise"
	if net.host_game(PORT) != OK:
		printerr("DISCOVERY HOST FAIL ouverture")
		quit(1)
		return
	var joined: bool = await _until(func(): return net.get_player_count() == 2, 30.0)
	var names: Array = net.player_names.values()
	print("DISCOVERY HOST %s  duellistes=%s" % ["OK" if joined and names.has("Chercheur") else "FAIL", names])
	await create_timer(2.0).timeout
	net.disconnect_game()
	quit(0 if joined and names.has("Chercheur") else 1)


func _client() -> void:
	var gs: Node = root.get_node("GameState")
	gs.local_player_name = "Chercheur"
	gs.set_meta("lobby_intent", "join")
	change_scene_to_file("res://scenes/ui/lobby.tscn")
	await process_frame
	await process_frame
	var lobby: Node = current_scene
	var servers: ItemList = lobby.servers_list
	var status: Label = lobby.status_label

	await _until(func(): return servers.item_count >= 1, 6.0)
	await create_timer(2.5).timeout  # plusieurs balises, arrivant par plusieurs adresses
	var rows: Array = []
	for i in servers.item_count:
		rows.append(servers.get_item_text(i))
	_check("le salon apparaît dans la liste, une seule fois", rows.size() == 1, str(rows))

	# Un salon muet (pare-feu, hôte parti) : échec annoncé vite, et le message reste.
	var started := Time.get_ticks_msec()
	lobby._try_join("127.0.0.1", DEAD_PORT)
	_check("pendant la connexion, la liste reste affichée", servers.item_count == 1 and status.text.contains("On frappe"), status.text)
	var failed: bool = await _until(func(): return status.text.contains("pare-feu"), 12.0)
	_check("échec annoncé en moins de 10 s", failed and Time.get_ticks_msec() - started < 10000,
		"%.1f s : %s" % [(Time.get_ticks_msec() - started) / 1000.0, status.text])
	await create_timer(3.0).timeout  # les balises reviennent : elles ne doivent pas effacer le message
	_check("le message d'échec reste affiché", status.text.contains("pare-feu") and status.text.contains(str(DEAD_PORT)), status.text)
	_check("la recherche a repris, on peut réessayer", servers.item_count == 1 and not lobby.host_button.disabled)

	# Le bon salon, par la liste.
	servers.select(0)
	lobby._on_server_selected(0)
	_check("bouton « Rejoindre le Salon choisi » actif", not lobby.join_selected_button.disabled)
	lobby._on_join_selected_pressed()
	var players: ItemList = lobby.players_list
	_check("admis : deux duellistes dans le salon", await _until(func(): return players.item_count == 2, 6.0),
		"état : %s" % status.text)
	_check("la recherche est masquée une fois admis", not servers.visible and not lobby.servers_title.visible)

	print("DISCOVERY CLIENT OK" if _failures == 0 else "DISCOVERY CLIENT FAIL (%d)" % _failures)
	await create_timer(1.0).timeout
	quit(0 if _failures == 0 else 1)
