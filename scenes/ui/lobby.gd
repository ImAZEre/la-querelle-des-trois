extends Control

@onready var status_label: Label = %StatusLabel
@onready var players_list: ItemList = %PlayersList
@onready var servers_list: ItemList = %ServersList
@onready var ip_edit: LineEdit = %IpEdit
@onready var port_edit: LineEdit = %PortEdit
@onready var host_button: Button = %HostButton
@onready var join_button: Button = %JoinButton
@onready var join_selected_button: Button = %JoinSelectedButton
@onready var ready_button: Button = %ReadyButton
@onready var config_button: Button = %ConfigButton
@onready var start_button: Button = %StartButton
@onready var back_button: Button = %BackButton
@onready var manual_box: Control = %ManualBox
@onready var servers_title: Label = %ServersTitle

const SERVERS_TITLE := "Salons découverts sur le réseau"

## Liste affichée dans ServersList, alignée sur les indices de l'ItemList.
var _server_rows: Array = []
## Connexion en cours : la liste des salons reste figée à l'écran.
var _joining: bool = false
var _join_target: String = ""
## Dialogue Accepter / Refuser la mise à jour proposée par l'hôte.
var _update_layer: CanvasLayer
var _update_label: Label
var _accept_btn: Button
var _refuse_btn: Button
var _update_bar: ProgressBar
var _update_pct: Label
var _update_buttons: HBoxContainer
## Choix du mode et de la carte, offert à l'hôte dès l'ouverture du Salon.
var _match_box: VBoxContainer
var _mode_pick: OptionButton
var _map_pick: OptionButton
var _mode_hint: Label


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	ip_edit.text = "127.0.0.1"
	port_edit.text = str(NetworkManager.DEFAULT_PORT)
	NetworkManager.peer_list_changed.connect(_refresh_players)
	NetworkManager.connection_failed.connect(_on_connection_failed)
	NetworkManager.connection_succeeded.connect(_on_connection_succeeded)
	NetworkManager.join_refused.connect(_on_join_refused)
	NetworkManager.host_notice.connect(_on_host_notice)
	NetworkManager.discovered_servers_changed.connect(_on_servers_changed)
	Updater.update_offered.connect(_on_update_offered)
	Updater.progress.connect(_on_update_progress)
	Updater.update_ready.connect(_on_update_ready)
	GameState.rules_changed.connect(_on_rules_changed)
	start_button.disabled = true
	ready_button.disabled = true
	config_button.visible = false
	join_selected_button.disabled = true
	servers_list.item_selected.connect(_on_server_selected)
	servers_list.item_activated.connect(_on_server_activated)
	_build_update_dialog()
	_build_match_choice()

	var intent := str(GameState.get_meta("lobby_intent", ""))
	GameState.remove_meta("lobby_intent")
	if intent == "host":
		_on_host_pressed()
	elif intent == "rejoin":
		var address := str(GameState.get_meta("rejoin_address", "127.0.0.1"))
		var port := int(GameState.get_meta("rejoin_port", NetworkManager.DEFAULT_PORT))
		GameState.remove_meta("rejoin_address")
		GameState.remove_meta("rejoin_port")
		status_label.text = "On regagne le Salon après la mise à jour…"
		NetworkManager.start_browsing()
		_try_join(address, port)
	else:
		status_label.text = "Choisissez un Salon ci-dessous, ou indiquez l'adresse de l'hôte. (%s)" % Updater.label()
		NetworkManager.start_browsing()
		_on_servers_changed(NetworkManager.get_discovered_servers())


func _exit_tree() -> void:
	if NetworkManager.peer_list_changed.is_connected(_refresh_players):
		NetworkManager.peer_list_changed.disconnect(_refresh_players)
	if NetworkManager.discovered_servers_changed.is_connected(_on_servers_changed):
		NetworkManager.discovered_servers_changed.disconnect(_on_servers_changed)
	# Si l'on quitte le salon sans héberger ni rejoindre, on cesse d'écouter.
	if not NetworkManager.hosting and not multiplayer.has_multiplayer_peer():
		NetworkManager.stop_browsing()


func _build_match_choice() -> void:
	_match_box = VBoxContainer.new()
	_match_box.add_theme_constant_override("separation", 6)
	_match_box.visible = false
	status_label.add_sibling(_match_box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_match_box.add_child(row)
	_mode_pick = UIStyle.choice(row, "Mode de jeu", GameState.MODES)
	_map_pick = UIStyle.choice(row, "Carte", GameState.MAPS)
	_mode_hint = Label.new()
	_mode_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mode_hint.add_theme_font_size_override("font_size", 14)
	_match_box.add_child(_mode_hint)
	_mode_pick.item_selected.connect(_on_match_picked)
	_map_pick.item_selected.connect(_on_match_picked)


func _on_match_picked(_index: int) -> void:
	GameState.set_host_match(_mode_pick.get_selected_metadata(), _map_pick.get_selected_metadata())
	NetworkManager.push_weapon_rules()


func _refresh_match_choice() -> void:
	_match_box.visible = NetworkManager.hosting
	UIStyle.select(_mode_pick, GameState.match_mode)
	UIStyle.select(_map_pick, GameState.map_id)
	_map_pick.disabled = GameState.is_coop()
	_mode_hint.text = GameState.MODE_HINTS[GameState.match_mode]


func _build_update_dialog() -> void:
	_update_layer = CanvasLayer.new()
	_update_layer.layer = 80
	_update_layer.visible = false
	add_child(_update_layer)
	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.01, 0.0, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_update_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_update_layer.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)
	box.add_child(UIStyle.title("Mise à jour", 28))
	_update_label = Label.new()
	_update_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_update_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_update_label)
	_update_bar = ProgressBar.new()
	_update_bar.min_value = 0.0
	_update_bar.max_value = 1.0
	_update_bar.value = 0.0
	_update_bar.show_percentage = false
	_update_bar.custom_minimum_size = Vector2(0, 22)
	_update_bar.visible = false
	_update_bar.add_theme_stylebox_override("background", UIStyle.box(Color(0.1, 0.05, 0.05, 0.85), UIStyle.GOLD_DIM, 1, 0))
	_update_bar.add_theme_stylebox_override("fill", UIStyle.box(Color(0.72, 0.55, 0.18), UIStyle.GOLD, 1, 0))
	box.add_child(_update_bar)
	_update_pct = Label.new()
	_update_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_update_pct.add_theme_font_size_override("font_size", 16)
	_update_pct.add_theme_color_override("font_color", UIStyle.GOLD)
	_update_pct.visible = false
	box.add_child(_update_pct)
	var note := Label.new()
	note.text = "Entre amis seulement : vous recevez et exécutez le jeu que vous envoie l'hôte.\nLe jeu reste ouvert pendant le téléchargement, puis se relance tout seul."
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color(0.7, 0.65, 0.55))
	box.add_child(note)
	_update_buttons = HBoxContainer.new()
	_update_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_update_buttons.add_theme_constant_override("separation", 16)
	box.add_child(_update_buttons)
	_accept_btn = UIStyle.button("Accepter")
	_accept_btn.pressed.connect(_on_accept_update)
	_update_buttons.add_child(_accept_btn)
	_refuse_btn = UIStyle.button("Refuser")
	_refuse_btn.pressed.connect(_on_refuse_update)
	_update_buttons.add_child(_refuse_btn)


func _on_host_pressed() -> void:
	var port := int(port_edit.text)
	var err := NetworkManager.host_game(port)
	if err != OK:
		status_label.text = "Échec de l'ouverture du Salon (port %d)." % port
		return
	status_label.text = "Salon ouvert sur le port %d — annoncé sur le réseau local (%s)." % [port, Updater.label()]
	_set_entry_locked(true)
	ready_button.disabled = false
	config_button.visible = true
	start_button.disabled = false
	_hide_entry()
	_refresh_players()


func _on_join_pressed() -> void:
	_try_join(ip_edit.text.strip_edges(), int(port_edit.text))


func _on_join_selected_pressed() -> void:
	var idxs := servers_list.get_selected_items()
	if idxs.is_empty() or idxs[0] >= _server_rows.size():
		return
	var s: Dictionary = _server_rows[idxs[0]]
	_try_join(str(s["address"]), int(s["port"]))


func _on_server_selected(_index: int) -> void:
	join_selected_button.disabled = servers_list.get_selected_items().is_empty()


func _on_server_activated(index: int) -> void:
	if index < 0 or index >= _server_rows.size():
		return
	var s: Dictionary = _server_rows[index]
	_try_join(str(s["address"]), int(s["port"]))


func _try_join(address: String, port: int) -> void:
	if address.is_empty() or port <= 0:
		status_label.text = "Adresse ou port invalide."
		return
	_joining = true
	_join_target = "%s:%d" % [address, port]
	var err := NetworkManager.join_game(address, port)
	if err != OK:
		_joining = false
		status_label.text = "Impossible de joindre l'hôte (%s)." % _join_target
		NetworkManager.start_browsing()
		return
	status_label.text = "On frappe à la porte du Salon (%s)…" % _join_target
	_set_entry_locked(true)


## Une fois dans un salon, la recherche et la saisie d'adresse n'ont plus lieu d'être.
func _hide_entry() -> void:
	servers_title.visible = false
	servers_list.visible = false
	join_selected_button.visible = false
	manual_box.visible = false


func _set_entry_locked(locked: bool) -> void:
	host_button.disabled = locked
	join_button.disabled = locked
	join_selected_button.disabled = locked or servers_list.get_selected_items().is_empty()
	ip_edit.editable = not locked
	port_edit.editable = not locked
	servers_list.mouse_filter = Control.MOUSE_FILTER_IGNORE if locked else Control.MOUSE_FILTER_STOP


func _on_connection_succeeded() -> void:
	_joining = false
	_hide_update_dialog()
	status_label.text = "Vous êtes admis au Salon."
	ready_button.disabled = false
	_hide_entry()
	_refresh_players()


func _on_connection_failed() -> void:
	_joining = false
	_hide_update_dialog()
	# Le salon s'annonce mais ne répond pas : presque toujours le pare-feu de l'hôte.
	status_label.text = "Le Salon ne répond point (%s). Le pare-feu de l'hôte doit laisser entrer le port UDP %s." % [
		_join_target, _join_target.get_slice(":", 1),
	]
	_set_entry_locked(false)
	NetworkManager.start_browsing()


func _on_join_refused(message: String) -> void:
	_joining = false
	_hide_update_dialog()
	# Refus explicite de la mise à jour : retour au menu d'accueil.
	if message.contains("décliné"):
		NetworkManager.stop_browsing()
		get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
		return
	status_label.text = message
	_set_entry_locked(false)
	NetworkManager.start_browsing()


func _on_host_notice(message: String) -> void:
	if NetworkManager.hosting:
		status_label.text = message


func _on_update_offered(host_version: String, size: int) -> void:
	_joining = true  # garde la liste figée pendant la décision
	_update_label.text = "L'hôte vous propose la V%s (%s).\nVotre version : %s.\n\nAccepter pour la recevoir et regagner ce Salon, ou refuser pour regagner le menu d'accueil." % [
		host_version, String.humanize_size(size), Updater.label(),
	]
	_update_bar.visible = false
	_update_pct.visible = false
	_update_bar.value = 0.0
	_update_buttons.visible = true
	_accept_btn.disabled = false
	_refuse_btn.disabled = false
	_update_layer.visible = true


func _on_accept_update() -> void:
	_accept_btn.disabled = true
	_refuse_btn.disabled = true
	_update_buttons.visible = false
	_update_bar.visible = true
	_update_pct.visible = true
	_update_bar.value = 0.0
	_update_pct.text = "0 %"
	_update_label.text = "Téléchargement en cours — le jeu reste ouvert…"
	Updater.accept_update()


func _on_refuse_update() -> void:
	_accept_btn.disabled = true
	_refuse_btn.disabled = true
	Updater.refuse_update()


func _on_update_progress(message: String, ratio: float = -1.0) -> void:
	if _update_layer.visible:
		_update_label.text = message
		if ratio >= 0.0:
			_update_bar.visible = true
			_update_pct.visible = true
			_update_bar.value = ratio
			_update_pct.text = "%d %%" % int(round(ratio * 100.0))
	else:
		status_label.text = message


func _on_update_ready(version: String) -> void:
	# Toujours ouvert : barre pleine, puis Updater ferme et relance tout seul.
	_update_buttons.visible = false
	_update_bar.visible = true
	_update_pct.visible = true
	_update_bar.value = 1.0
	_update_pct.text = "100 %"
	_update_label.text = "V%s reçue. Fermeture et relance automatiques…\nVous regagnerez ce Salon." % version
	_update_layer.visible = true


func _hide_update_dialog() -> void:
	if is_instance_valid(_update_layer):
		_update_layer.visible = false


func _on_ready_pressed() -> void:
	NetworkManager.set_local_ready(true)
	ready_button.disabled = true
	status_label.text = "Vous êtes prêt à en découdre."


func _on_config_pressed() -> void:
	if not NetworkManager.hosting:
		return
	if get_node_or_null("WeaponRulesPanel") != null:
		return
	var panel: Control = load("res://scenes/ui/weapon_rules_panel.gd").new()
	panel.name = "WeaponRulesPanel"
	add_child(panel)
	panel.closed.connect(func(): _refresh_players())


func _on_rules_changed() -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_refresh_players()
	elif multiplayer.has_multiplayer_peer():
		status_label.text = "L'hôte a choisi : %s%s.\n%s" % [
			GameState.match_label(), " — arsenal personnalisé" if GameState.rules_customized else "",
			GameState.MODE_HINTS[GameState.match_mode]]


func _on_start_pressed() -> void:
	if multiplayer.is_server():
		NetworkManager.request_start_match()


func _on_back_pressed() -> void:
	NetworkManager.disconnect_game()
	NetworkManager.stop_browsing()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


## Ne touche qu'à la liste et à son titre : le message d'état (connexion en cours,
## échec) appartient aux actions du joueur et ne doit pas être écrasé par la recherche.
func _on_servers_changed(servers: Array) -> void:
	if _joining:
		return
	var selected_key := ""
	var idxs := servers_list.get_selected_items()
	if not idxs.is_empty() and idxs[0] < servers_list.item_count:
		selected_key = str(servers_list.get_item_metadata(idxs[0]))

	_server_rows = servers.duplicate()
	servers_list.clear()
	var reselect := -1
	for i in _server_rows.size():
		var s: Dictionary = _server_rows[i]
		var key := "%s:%d" % [s["address"], s["port"]]
		var full: bool = int(s["players"]) >= int(s["max_players"])
		var ver: String = str(s.get("version", ""))
		var ver_mark := " — V%s" % ver if not ver.is_empty() else ""
		var label := "Salon de %s — %d/%d%s — %s:%d%s" % [
			s.get("host_name", "Hôte"),
			s["players"],
			s["max_players"],
			ver_mark,
			s["address"],
			s["port"],
			" (complet)" if full else "",
		]
		servers_list.add_item(label)
		servers_list.set_item_metadata(i, key)
		servers_list.set_item_disabled(i, full)
		if key == selected_key:
			reselect = i
	if reselect >= 0:
		servers_list.select(reselect)
	join_selected_button.disabled = servers_list.get_selected_items().is_empty() \
			or host_button.disabled
	if _server_rows.is_empty():
		servers_title.text = SERVERS_TITLE + " — recherche en cours…"
	else:
		servers_title.text = "%s — %d" % [SERVERS_TITLE, _server_rows.size()]


func _refresh_players() -> void:
	players_list.clear()
	for pid in NetworkManager.get_player_ids():
		var pname: String = NetworkManager.player_names.get(pid, "Duelliste")
		var ready: bool = NetworkManager.is_ready_map.get(pid, false)
		var mark := " — prêt" if ready else " — en attente"
		var host_mark := " (Hôte)" if pid == 1 else ""
		players_list.add_item("%s%s%s" % [pname, host_mark, mark])
	var count := NetworkManager.get_player_count()
	config_button.visible = NetworkManager.hosting
	_refresh_match_choice()
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		start_button.disabled = count < 1
		# Ne pas écraser un avis de mise à jour en cours.
		if not status_label.text.contains("reçoit votre version") \
				and not status_label.text.contains("version plus récente"):
			var rules_note := " — arsenal personnalisé" if GameState.rules_customized else ""
			status_label.text = "Duellistes présents : %d / %d — %s%s\nLe Salon est annoncé sur le LAN (%s)." % [
				count, NetworkManager.MAX_PLAYERS, GameState.match_label(), rules_note, Updater.label(),
			]
