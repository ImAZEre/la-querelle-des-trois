extends Node3D
## Scène de jeu. Le serveur attend que chaque poste ait chargé l'arène avant de
## faire apparaître les duellistes et de lancer la partie.

const BananaScene := preload("res://scenes/pickups/banana.tscn")
const PlayerScene := preload("res://scenes/player/player.tscn")
const ProjectileScript := preload("res://scenes/weapons/projectile.gd")
const PortalPairScript := preload("res://scenes/weapons/portal_pair.gd")
const PauseMenuScript := preload("res://scenes/ui/pause_menu.gd")
const WorldBorderScript := preload("res://scenes/arena/world_border.gd")
const MineScript := preload("res://scenes/weapons/mine.gd")
const CrownScript := preload("res://scenes/arena/crown.gd")
const CoopDirectorScript := preload("res://scenes/coop/coop_director.gd")

const BANANA_INTERVAL := 12.0
const MAX_BANANAS := 6
const MAX_MINES_FAVOR := 5  ## avec la faveur du Maître Artificier
const MAX_MINES := 3      ## par duelliste : la plus ancienne cède la place

@onready var arena: Node3D = $ArenaGenerator
@onready var players_root: Node3D = $Players
@onready var projectiles_root: Node3D = $Projectiles
@onready var pickups_root: Node3D = $Pickups
@onready var portals_root: Node3D = $Portals

var border: Node3D        ## absente en co-op
var crown: Node3D         ## enjeu du mode La Couronne
var coop: Node3D          ## directeur de l'Expédition, en co-op seulement
var _started: bool = false
var _banana_id_seq: int = 0
var _bananas: Dictionary = {}
var _portal_pairs: Dictionary = {}  # peer_id -> paire de portails
var _projectile_seq: int = 0
var _mine_seq: int = 0
var _mines: Dictionary = {}  # identifiant -> mine, dans l'ordre de pose


func _ready() -> void:
	add_to_group("game_world")
	$DirectionalLight3D.rotation_degrees = Vector3(-52, 38, 0)
	# Retire le MultiplayerSpawner s'il est encore dans la scène (source de courses LAN).
	var old_spawner := get_node_or_null("MultiplayerSpawner")
	if old_spawner:
		old_spawner.queue_free()

	if GameState.arena_seed == 0:
		GameState.arena_seed = randi()
	_set_mood("coop" if GameState.is_coop() else GameState.map_id)
	if GameState.is_coop():
		coop = Node3D.new()
		coop.set_script(CoopDirectorScript)
		coop.name = "CoopDirector"
		add_child(coop)
	else:
		arena.generate(GameState.arena_seed, GameState.map_id)
		border = Node3D.new()
		border.set_script(WorldBorderScript)
		border.name = "WorldBorder"
		border.setup(arena.half_extent(), arena.BLOCK_SIZE)
		add_child(border)
		if GameState.is_crown():
			crown = Node3D.new()
			crown.set_script(CrownScript)
			crown.name = "Crown"
			crown.setup(arena)
			add_child(crown)

	var pause := CanvasLayer.new()
	pause.set_script(PauseMenuScript)
	pause.name = "PauseMenu"
	add_child(pause)

	MatchManager.match_ended.connect(_on_match_ended)
	MatchManager.coop_finished.connect(func(_seconds: float): _leave_after_end())
	MatchManager.round_started.connect(_on_round_started)
	NetworkManager.world_peers_ready.connect(_on_world_peers_ready)

	if multiplayer.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_left)
		var timer := Timer.new()
		timer.wait_time = BANANA_INTERVAL
		timer.timeout.connect(_on_banana_timer)
		add_child(timer)
		timer.start()

	# Handshake via l'autoload, après que la scène soit bien dans l'arbre.
	NetworkManager.notify_world_ready.call_deferred()


## Ciel et lumière propres à chaque décor.
func _set_mood(mood: String) -> void:
	# Copie : l'environnement de la scène est partagé d'une partie à l'autre.
	var env: Environment = $WorldEnvironment.environment.duplicate()
	$WorldEnvironment.environment = env
	match mood:
		"cargaison":
			env.background_color = Color(0.62, 0.64, 0.66)
			env.ambient_light_color = Color(0.74, 0.76, 0.8)
			$DirectionalLight3D.light_color = Color(1.0, 0.95, 0.86)
		"coop":
			env.background_color = Color(0.2, 0.15, 0.32)
			env.ambient_light_color = Color(0.76, 0.68, 0.86)
			env.ambient_light_energy = 0.65
			$DirectionalLight3D.light_color = Color(1.0, 0.86, 0.74)


# --- Démarrage ---------------------------------------------------------------

func _on_world_peers_ready(roster: Array) -> void:
	if _started:
		return
	_started = true
	for data in roster:
		_spawn_player_local(int(data["peer_id"]), int(data["index"]))
	if multiplayer.is_server():
		if coop:
			coop.start()
		else:
			MatchManager.start_match()


func _spawn_player_local(peer_id: int, index: int) -> void:
	if players_root.has_node(str(peer_id)):
		return
	var player: CharacterBody3D = PlayerScene.instantiate()
	player.name = str(peer_id)
	player.peer_id = peer_id
	player.color_index = index
	var spawns := get_tree().get_nodes_in_group("spawn_points")
	if spawns.size() > 0:
		var pos: Vector3 = spawns[index % spawns.size()].position
		player.position = pos
		player.rotation.y = 0.0 if coop else atan2(pos.x, pos.z)
	players_root.add_child(player, true)


func _on_peer_left(peer_id: int) -> void:
	var node := players_root.get_node_or_null(str(peer_id))
	if node:
		node.queue_free()


# --- Projectiles -------------------------------------------------------------

func spawn_projectile(kind: String, origin: Vector3, velocity_v: Vector3, params: Dictionary, attacker_id: int) -> void:
	if not multiplayer.is_server():
		return
	_projectile_seq += 1
	_rpc_spawn_projectile.rpc(kind, origin, velocity_v, params, attacker_id, _projectile_seq)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_projectile(kind: String, origin: Vector3, velocity_v: Vector3, params: Dictionary, attacker_id: int, pid: int) -> void:
	var body := RigidBody3D.new()
	body.set_script(ProjectileScript)
	body.name = "proj_%d" % pid
	body.setup(kind, velocity_v, params, attacker_id)
	body.position = origin
	projectiles_root.add_child(body)


## Le serveur a fait détoner un projectile : chacun l'efface et montre l'explosion.
func explode_projectile(proj_name: String, pos: Vector3, radius: float) -> void:
	if multiplayer.is_server():
		_rpc_explode_projectile.rpc(proj_name, pos, radius)


@rpc("authority", "call_local", "reliable")
func _rpc_explode_projectile(proj_name: String, pos: Vector3, radius: float) -> void:
	var n := projectiles_root.get_node_or_null(NodePath(proj_name))
	if n:
		n.queue_free()
	Sfx.play_at("explosion", pos, 3.0)
	Fx.burst(self, pos, radius, Color(1.0, 0.55, 0.1, 0.85))
	Fx.burst(self, pos, radius * 0.55, Color(1.0, 0.95, 0.6, 0.95), 0.22)


# --- Mines -------------------------------------------------------------------

func place_mine(peer_id: int, pos: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var own: Array = []
	for id in _mines:
		if _mines[id].owner_id == peer_id:
			own.append(id)
	if own.size() >= (MAX_MINES_FAVOR if GameState.has_favor(peer_id, "artificier") else MAX_MINES):
		_rpc_remove_mine.rpc(own[0])
	_mine_seq += 1
	_rpc_spawn_mine.rpc(_mine_seq, peer_id, pos)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_mine(id: int, peer_id: int, pos: Vector3) -> void:
	var mine := Node3D.new()
	mine.set_script(MineScript)
	mine.name = "mine_%d" % id
	mine.mine_id = id
	mine.owner_id = peer_id
	mine.position = pos
	projectiles_root.add_child(mine)
	_mines[id] = mine
	Sfx.play_at("mine", pos)


@rpc("authority", "call_local", "reliable")
func _rpc_remove_mine(id: int) -> void:
	if _mines.has(id):
		_mines[id].queue_free()
		_mines.erase(id)


func explode_mine(id: int) -> void:
	if multiplayer.is_server() and _mines.has(id):
		_rpc_explode_projectile.rpc(String(_mines[id].name), _mines[id].global_position, _mines[id].radius())
		_rpc_remove_mine.rpc(id)


## Un bloc disparaît : la mine posée dessus perd son appui et saute.
func _trigger_mines_on(cell: Vector3i) -> void:
	var top: Vector3 = arena.cell_center(cell) + Vector3.UP * arena.BLOCK_SIZE * 0.5
	for id in _mines:
		var d: Vector3 = _mines[id].global_position - top
		if absf(d.y) < 0.3 and maxf(absf(d.x), absf(d.z)) < arena.BLOCK_SIZE * 0.5:
			_mines[id].detonate.call_deferred()


func clear_field() -> void:
	for c in projectiles_root.get_children():
		c.queue_free()
	_mines.clear()
	for c in portals_root.get_children():
		c.queue_free()
	_portal_pairs.clear()


# --- Pioche ------------------------------------------------------------------

func voxel_action(player: CharacterBody3D, place: bool, origin: Vector3, dir: Vector3, reach: float) -> void:
	if not multiplayer.is_server():
		return
	dir = dir.normalized()
	var hit: Dictionary = arena.ray_voxel(origin, dir, reach)
	if not place:
		if hit.get("hit", false) and not hit["floor"]:
			var type: int = arena.remove_block_at_cell(hit["cell"])
			if type >= 0:
				player.held_block_type = type
				Sfx.play_at("bloc_casse", arena.cell_center(hit["cell"]))
				_rpc_voxel_remove.rpc(hit["cell"])
				_trigger_mines_on(hit["cell"])
		return
	# Pose : contre la surface visée, sinon en plein air à quelques pas.
	var cell: Vector3i = hit["prev"] if hit.get("hit", false) else arena.world_to_cell(origin + dir * 6.0)
	if _cell_occupied_by_player(cell):
		return
	var block_type: int = player.held_block_type if player.held_block_type >= 0 else arena.CAISSE
	if arena.place_block_at_cell(cell, block_type):
		Sfx.play_at("bloc_pose", arena.cell_center(cell))
		_rpc_voxel_place.rpc(cell, block_type)


func _cell_occupied_by_player(cell: Vector3i) -> bool:
	var center: Vector3 = arena.cell_center(cell)
	var half: float = arena.BLOCK_SIZE * 0.5 + 0.5
	for p in get_tree().get_nodes_in_group("players"):
		var d: Vector3 = p.global_position + Vector3.UP * 0.95 - center
		if absf(d.x) < half and absf(d.z) < half and absf(d.y) < half + 0.5:
			return true
	return false


@rpc("authority", "call_remote", "reliable")
func _rpc_voxel_place(cell: Vector3i, block_type: int) -> void:
	arena.place_block_at_cell(cell, block_type)
	Sfx.play_at("bloc_pose", arena.cell_center(cell))


@rpc("authority", "call_remote", "reliable")
func _rpc_voxel_remove(cell: Vector3i) -> void:
	arena.remove_block_at_cell(cell)
	Sfx.play_at("bloc_casse", arena.cell_center(cell))


# --- Portails ----------------------------------------------------------------

func place_portal(peer_id: int, slot: int, origin: Vector3, dir: Vector3, reach: float) -> void:
	if not multiplayer.is_server():
		return
	var query := PhysicsRayQueryParameters3D.create(origin, origin + dir.normalized() * reach, 1)
	var result := get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return
	_rpc_place_portal.rpc(peer_id, slot, result["position"], result["normal"])


@rpc("authority", "call_local", "reliable")
func _rpc_place_portal(peer_id: int, slot: int, pos: Vector3, normal: Vector3) -> void:
	if not _portal_pairs.has(peer_id):
		var pair := Node3D.new()
		pair.set_script(PortalPairScript)
		portals_root.add_child(pair)
		_portal_pairs[peer_id] = pair
	_portal_pairs[peer_id].place(slot, pos, normal)


# --- Bananes -----------------------------------------------------------------

func _on_banana_timer() -> void:
	if not MatchManager.match_active or MatchManager.between_rounds or _bananas.size() >= MAX_BANANAS:
		return
	var pos: Vector3 = coop.banana_position() if coop else arena.random_surface_position(border.current_half())
	if not pos.is_finite():
		return  # parcours de la co-op : on s'y soigne aux points de reprise
	_banana_id_seq += 1
	_rpc_spawn_banana.rpc(_banana_id_seq, pos)


@rpc("authority", "call_local", "reliable")
func _rpc_spawn_banana(id: int, pos: Vector3) -> void:
	var ban: Area3D = BananaScene.instantiate()
	ban.banana_id = id
	ban.position = pos
	pickups_root.add_child(ban)
	_bananas[id] = ban


func despawn_banana(id: int) -> void:
	if multiplayer.is_server() and _bananas.has(id):
		_rpc_despawn_banana.rpc(id)


@rpc("authority", "call_local", "reliable")
func _rpc_despawn_banana(id: int) -> void:
	if _bananas.has(id):
		var b: Node3D = _bananas[id]
		_bananas.erase(id)
		Fx.burst(self, b.global_position, 1.6, Color(1.0, 0.9, 0.2, 0.7), 0.3)
		Sfx.play_at("banane", b.global_position)
		b.queue_free()


# --- Rounds ------------------------------------------------------------------

func _on_round_started(_round_index: int) -> void:
	# Table rase entre les rounds : projectiles, portails, puis chacun regagne son coin.
	clear_field()
	if multiplayer.is_server():
		for p in get_tree().get_nodes_in_group("players"):
			p.server_respawn()
		if crown:
			crown.go_home()


func _on_match_ended(_winner_id: int) -> void:
	_leave_after_end()


func _leave_after_end() -> void:
	# Le HUD proclame le vainqueur ; puis chacun regagne le Salon.
	await get_tree().create_timer(9.0).timeout
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")
