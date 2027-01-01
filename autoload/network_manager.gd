extends Node

signal connection_succeeded
signal connection_failed
signal server_disconnected
signal peer_list_changed
signal match_start_requested
signal discovered_servers_changed(servers: Array)
## L'hôte a éconduit cet invité (version, mise à jour refusée, Salon fermé…).
signal join_refused(message: String)
## Notice destinée à l'hôte (un ami se met à jour, a une version plus récente…).
signal host_notice(message: String)

const DEFAULT_PORT := 7777
const MAX_PLAYERS := 8
const MAX_CLIENTS := MAX_PLAYERS - 1  # l'hôte joue aussi
## Port UDP des balises LAN (distinct du port ENet de la partie).
const DISCOVERY_PORT := 7778
## Port d'annonce utilisé ; les tests en prennent un autre pour ne pas paraître dans un vrai Salon.
var discovery_port: int = DISCOVERY_PORT
const DISCOVERY_MAGIC := "QUERELLE"
const DISCOVERY_VERSION := 1
const BEACON_INTERVAL := 1.0
const SERVER_STALE_SEC := 4.0
## Sur un réseau local, l'hôte répond en moins d'une seconde. Passé ce délai, on
## renonce : attendre les ~30 s d'ENet sans rien dire laisse croire à une panne.
const JOIN_TIMEOUT := 8.0

signal world_peers_ready(roster: Array)

var peer: ENetMultiplayerPeer
var player_names: Dictionary = {}  # peer_id -> nom
var is_ready_map: Dictionary = {}  # peer_id -> bool
var hosting: bool = false
## Peers ayant chargé GameWorld (handshake avant le spawn).
var world_ready_peers: Dictionary = {}
var _match_starting: bool = false
var _last_roster: Array = []
var _game_port: int = DEFAULT_PORT
var _join_left: float = 0.0  ## > 0 : connexion à un hôte en cours
var _join_address: String = ""
var _join_port: int = DEFAULT_PORT
## Vrai pendant la bascule de mise à jour : on ne renvoie pas au menu à la coupure.
var _relaunching: bool = false

var _beacon: PacketPeerUDP
var _host_token: String = ""  ## identifie ce salon, quelle que soit l'adresse par où arrive la balise
var _beacon_acc: float = 0.0
var _advertising: bool = false

var _browser: PacketPeerUDP
var _browsing: bool = false
## Clé "ip:port" -> {address, port, host_name, players, max_players, last_seen}
var discovered_servers: Dictionary = {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	Updater.admitted.connect(_on_version_admitted)
	Updater.refused.connect(_on_version_refused)
	Updater.peer_admitted.connect(_on_peer_version_admitted)
	Updater.peer_dismissed.connect(_on_peer_version_dismissed)
	Updater.host_notice.connect(func(msg: String): host_notice.emit(msg))
	Updater.update_ready.connect(_on_update_ready)


func _process(delta: float) -> void:
	if _advertising:
		_beacon_acc += delta
		if _beacon_acc >= BEACON_INTERVAL:
			_beacon_acc = 0.0
			_send_beacon()
	if _browsing:
		_poll_browser()
		_prune_stale_servers()
	if _join_left > 0.0:
		_join_left -= delta
		if _join_left <= 0.0:
			_on_connection_failed()


func host_game(port: int = DEFAULT_PORT) -> Error:
	stop_browsing()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	hosting = true
	_game_port = port
	_host_token = "%08x" % randi()
	Updater.reset()
	Updater.lobby_open = true
	GameState.reset_weapon_rules()
	var my_id := multiplayer.get_unique_id()
	player_names[my_id] = GameState.local_player_name
	is_ready_map[my_id] = false
	start_advertising()
	peer_list_changed.emit()
	return OK


func join_game(address: String, port: int = DEFAULT_PORT) -> Error:
	stop_browsing()
	stop_advertising()
	Updater.reset()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	hosting = false
	_join_address = address
	_join_port = port
	_join_left = JOIN_TIMEOUT
	set_process(true)
	return OK


func disconnect_game() -> void:
	MatchManager.stop()
	GameState.menu_open = false
	GameState.reset_weapon_rules()
	_match_starting = false
	world_ready_peers.clear()
	_last_roster.clear()
	_join_left = 0.0
	Updater.reset()
	stop_advertising()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	peer = null
	hosting = false
	player_names.clear()
	is_ready_map.clear()
	peer_list_changed.emit()


# --- Découverte LAN ----------------------------------------------------------

## L'hôte annonce son salon sur le réseau local (broadcast UDP).
func start_advertising() -> void:
	stop_advertising()
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	var err := _beacon.bind(0)
	if err != OK:
		_beacon = null
		push_warning("Balise LAN : échec de liaison (%s)." % error_string(err))
		return
	_advertising = true
	_beacon_acc = BEACON_INTERVAL
	set_process(true)


func stop_advertising() -> void:
	_advertising = false
	_beacon_acc = 0.0
	if _beacon:
		_beacon.close()
		_beacon = null
	_refresh_process()


## Écoute les balises des salons ouverts sur le LAN.
func start_browsing() -> void:
	if _browsing:
		return
	stop_advertising()
	_browser = PacketPeerUDP.new()
	var err := _browser.bind(discovery_port)
	if err != OK:
		_browser = null
		push_warning("Écoute LAN : le port %d est pris (%s)." % [discovery_port, error_string(err)])
		return
	_browsing = true
	discovered_servers.clear()
	discovered_servers_changed.emit([])
	set_process(true)


func stop_browsing() -> void:
	_browsing = false
	if _browser:
		_browser.close()
		_browser = null
	if not discovered_servers.is_empty():
		discovered_servers.clear()
		discovered_servers_changed.emit([])
	_refresh_process()


func get_discovered_servers() -> Array:
	var list: Array = discovered_servers.values()
	list.sort_custom(func(a, b): return str(a.get("host_name", "")) < str(b.get("host_name", "")))
	return list


func _refresh_process() -> void:
	set_process(_advertising or _browsing or _join_left > 0.0)


func _send_beacon() -> void:
	if _beacon == null or not hosting or _match_starting:
		return
	# Le jeton vient en dernier : une version antérieure du jeu l'ignore sans dommage.
	# Version du jeu en dernier champ utile : les anciennes versions l'ignorent.
	var payload := "%s|%d|%d|%d|%d|%s|%s|%s" % [
		DISCOVERY_MAGIC,
		DISCOVERY_VERSION,
		_game_port,
		get_player_count(),
		MAX_PLAYERS,
		GameState.local_player_name.replace("|", " "),
		_host_token,
		Updater.version.replace("|", ""),
	]
	var bytes := payload.to_utf8_buffer()
	for dest in _beacon_destinations():
		_beacon.set_dest_address(dest, discovery_port)
		_beacon.put_packet(bytes)


## Destinations UDP : broadcast global, localhost (même PC), et x.x.x.255 des IPv4 locales.
func _beacon_destinations() -> PackedStringArray:
	var dests: PackedStringArray = ["255.255.255.255", "127.0.0.1"]
	for addr in IP.get_local_addresses():
		if addr.find(":") >= 0 or addr.begins_with("127."):
			continue
		var bits := addr.split(".")
		if bits.size() != 4:
			continue
		var bcast := "%s.%s.%s.255" % [bits[0], bits[1], bits[2]]
		if not dests.has(bcast):
			dests.append(bcast)
		if not dests.has(addr):
			dests.append(addr)
	return dests


func _poll_browser() -> void:
	if _browser == null:
		return
	var changed := false
	while _browser.get_available_packet_count() > 0:
		var bytes := _browser.get_packet()
		var ip := _browser.get_packet_ip()
		if ip.is_empty() or ip == "0.0.0.0":
			continue
		var text := bytes.get_string_from_utf8()
		var parts := text.split("|")
		if parts.size() < 6 or parts[0] != DISCOVERY_MAGIC:
			continue
		if int(parts[1]) != DISCOVERY_VERSION:
			continue
		var port := int(parts[2])
		if port <= 0 or port > 65535:
			continue
		# Un même salon peut être entendu par plusieurs adresses (boucle locale, Wi-Fi,
		# VPN…) : on le reconnaît à son jeton et l'on garde la première adresse entendue.
		var token: String = parts[6].strip_edges() if parts.size() >= 7 else ""
		var key := token if not token.is_empty() else "%s:%d" % [ip, port]
		if discovered_servers.has(key):
			ip = discovered_servers[key]["address"]
		var entry := {
			"address": ip,
			"port": port,
			"players": clampi(int(parts[3]), 0, MAX_PLAYERS),
			"max_players": clampi(int(parts[4]), 1, MAX_PLAYERS),
			"host_name": parts[5].strip_edges(),
			"version": parts[7].strip_edges() if parts.size() >= 8 else "",
			"last_seen": Time.get_ticks_msec() / 1000.0,
		}
		var prev = discovered_servers.get(key)
		if prev == null \
				or prev["players"] != entry["players"] \
				or prev["host_name"] != entry["host_name"]:
			changed = true
		discovered_servers[key] = entry
	if changed:
		discovered_servers_changed.emit(get_discovered_servers())


func _prune_stale_servers() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var removed := false
	for key in discovered_servers.keys():
		if now - float(discovered_servers[key]["last_seen"]) > SERVER_STALE_SEC:
			discovered_servers.erase(key)
			removed = true
	if removed:
		discovered_servers_changed.emit(get_discovered_servers())


func get_player_ids() -> Array:
	var ids: Array = player_names.keys()
	ids.sort()
	return ids


func get_player_count() -> int:
	return player_names.size()


func set_local_ready(ready: bool) -> void:
	var id := multiplayer.get_unique_id()
	rpc_set_ready.rpc(id, ready)


func request_start_match() -> void:
	if not multiplayer.is_server():
		return
	if get_player_count() < 1:
		return
	# Le salon n'est plus joignable une fois la Querelle engagée.
	Updater.lobby_open = false
	stop_advertising()
	match_start_requested.emit()
	world_ready_peers.clear()
	_match_starting = true
	push_weapon_rules()  # tous partent avec les mêmes règles, le même mode et la même carte
	var seed_value := randi()
	GameState.arena_seed = seed_value
	_start_match.rpc(seed_value)


@rpc("authority", "call_local", "reliable")
func _start_match(seed_value: int) -> void:
	GameState.reset_match_stats()
	GameState.arena_seed = seed_value
	world_ready_peers.clear()
	# Différé : laisse le paquet RPC se propager avant le changement de scène.
	get_tree().change_scene_to_file.call_deferred("res://scenes/arena/game_world.tscn")


## Appelé par GameWorld une fois l'arène générée (via l'autoload : pas de course de chemins).
func notify_world_ready() -> void:
	var my_id := multiplayer.get_unique_id()
	if multiplayer.is_server():
		_mark_world_ready(my_id)
	else:
		_rpc_world_ready.rpc_id(1)


@rpc("any_peer", "reliable")
func _rpc_world_ready() -> void:
	if not multiplayer.is_server():
		return
	_mark_world_ready(multiplayer.get_remote_sender_id())


func _mark_world_ready(peer_id: int) -> void:
	world_ready_peers[peer_id] = true
	_try_deliver_roster(peer_id)


func _try_deliver_roster(peer_id: int) -> void:
	# Un poste arrivé après le premier envoi récupère quand même le roster.
	if not _last_roster.is_empty():
		_rpc_deliver_roster.rpc_id(peer_id, _last_roster)
		return
	var ids := get_player_ids()
	if ids.is_empty():
		ids = [multiplayer.get_unique_id()]
	for pid in ids:
		if not world_ready_peers.has(pid):
			return
	if not _match_starting:
		return
	_match_starting = false
	var roster: Array = []
	var i := 0
	for pid in ids:
		GameState.ensure_player(pid)
		roster.append({"peer_id": int(pid), "index": i})
		i += 1
	_last_roster = roster
	# Autoload = chemin stable pour le RPC, contrairement à GameWorld.
	_rpc_deliver_roster.rpc(roster)


@rpc("authority", "call_local", "reliable")
func _rpc_deliver_roster(roster: Array) -> void:
	world_peers_ready.emit(roster)


@rpc("any_peer", "call_local", "reliable")
func rpc_set_ready(peer_id: int, ready: bool) -> void:
	is_ready_map[peer_id] = ready
	peer_list_changed.emit()


@rpc("any_peer", "call_local", "reliable")
func rpc_register_name(peer_id: int, player_name: String) -> void:
	player_names[peer_id] = player_name
	if not is_ready_map.has(peer_id):
		is_ready_map[peer_id] = false
	peer_list_changed.emit()
	# Un nouveau venu ne connaît pas encore les autres clients au moment où il s'annonce :
	# l'hôte rediffuse donc la liste complète à tout le monde.
	if multiplayer.is_server() and multiplayer.get_remote_sender_id() != 1:
		_sync_roster.rpc(player_names, is_ready_map)


@rpc("authority", "call_remote", "reliable")
func _sync_roster(names: Dictionary, ready: Dictionary) -> void:
	player_names = names
	is_ready_map = ready
	peer_list_changed.emit()


func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		# D'abord la version : on n'inscrit le duelliste qu'une fois admis.
		Updater.host_track(id)


func _on_peer_disconnected(id: int) -> void:
	Updater.host_forget(id)
	player_names.erase(id)
	is_ready_map.erase(id)
	peer_list_changed.emit()
	# Parti pendant le chargement : les autres ne doivent pas l'attendre indéfiniment.
	if _match_starting and multiplayer.has_multiplayer_peer() and multiplayer.is_server() \
			and not world_ready_peers.is_empty():
		_try_deliver_roster(1)


func _on_connected_to_server() -> void:
	_join_left = 0.0
	_refresh_process()
	# Poignée de main de version avant toute inscription au Salon.
	Updater.begin_handshake({
		"name": GameState.local_player_name,
		"address": _join_address,
		"port": _join_port,
	})


## Même version : on s'inscrit enfin.
func _on_version_admitted() -> void:
	var my_id := multiplayer.get_unique_id()
	rpc_register_name.rpc(my_id, GameState.local_player_name)
	connection_succeeded.emit()
	peer_list_changed.emit()


## Éconduit (version, Salon fermé…) ou mise à jour refusée / impossible.
func _on_version_refused(message: String) -> void:
	disconnect_game()
	join_refused.emit(message)


## Hôte : ce visiteur a la bonne version — on lui envoie la liste, il s'annoncera.
func _on_peer_version_admitted(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	for pid in player_names:
		rpc_register_name.rpc_id(peer_id, pid, player_names[pid])
		rpc_set_ready.rpc_id(peer_id, pid, is_ready_map.get(pid, false))
	_rpc_sync_weapon_rules.rpc_id(peer_id, GameState.rules_to_dict())
	peer_list_changed.emit()


## Hôte : diffuse les règles d'armes (ban, cadence, prérequis) à tous les duellistes.
func push_weapon_rules() -> void:
	if not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_rpc_sync_weapon_rules.rpc(GameState.rules_to_dict())


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_weapon_rules(rules: Dictionary) -> void:
	GameState.apply_rules_dict(rules)


## Hôte : ce visiteur doit être déconnecté (trop vieux et muet, transmission morte…).
func _on_peer_version_dismissed(peer_id: int) -> void:
	if multiplayer.is_server() and peer:
		peer.disconnect_peer(peer_id)


## Appelé juste avant la relance : coupe ENet sans changer de scène.
func prepare_relaunch() -> void:
	_relaunching = true
	_join_left = 0.0
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	peer = null
	hosting = false
	Updater.reset()


## Ancien branchement : la fermeture se fait désormais dans prepare_relaunch().
func _on_update_ready(_version: String) -> void:
	pass


func _on_connection_failed() -> void:
	disconnect_game()
	connection_failed.emit()


func _on_server_disconnected() -> void:
	if _relaunching:
		return  # mise à jour : le jeu va se fermer et se relancer tout seul
	disconnect_game()
	server_disconnected.emit()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
