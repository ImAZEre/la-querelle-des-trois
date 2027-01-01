extends Node3D
## La Couronne : qui la porte marque un point par seconde, mais il brille à travers les
## murs, court un peu moins vite, n'a que 50 de vitalité, et sa Fusée se recharge deux
## fois plus lentement. À son trépas, elle tombe là où il est mort.
## Le serveur seul décide du porteur, de la place de la couronne et des points.

const CrownVisual := preload("res://scripts/crown_visual.gd")
const REACH := 1.7
const REACH_HEIGHT := 2.6
const DROP_LOCK := 0.7          ## juste tombée, nul ne la ramasse : on voit où elle est
const RETURN_DELAY := 12.0      ## délaissée, elle regagne le centre
const SYNC_INTERVAL := 0.5
const MARK_NEAR := 10.0
const MARK_MAX_SCALE := 5.0

## Un nouveau porteur, ou 0 si la couronne est à terre.
signal seized(peer_id: int)

var holder_id: int = 0
var _arena: Node3D
var _at_home: bool = true
var _loose_time: float = 0.0
var _sync_acc: float = 0.0
var _time: float = 0.0
var _visual: Node3D
var _beam: MeshInstance3D
var _aura: MeshInstance3D
var _mark: Sprite3D
var _worn: Node3D               ## couronne posée sur la tête du porteur


func setup(arena: Node3D) -> void:
	_arena = arena


func _ready() -> void:
	add_to_group("crown")
	position = _arena.crown_spot()
	_visual = CrownVisual.build()
	_visual.scale = Vector3.ONE * 2.2
	add_child(_visual)

	var column := CylinderMesh.new()
	column.top_radius = 0.35
	column.bottom_radius = 0.35
	column.height = 40.0
	column.radial_segments = 8
	column.rings = 1
	column.cap_top = false
	column.cap_bottom = false
	_beam = _glow(column, 0.3, false)
	_beam.position.y = 20.0

	var body := CapsuleMesh.new()
	body.radius = 0.75
	body.height = 2.3
	body.radial_segments = 10
	body.rings = 3
	_aura = _glow(body, 0.38, true)
	_aura.position.y = 1.05

	_mark = Sprite3D.new()
	_mark.texture = Tex.tex("couronne")
	_mark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_mark.no_depth_test = true
	_mark.render_priority = 4
	_mark.pixel_size = 0.05
	add_child(_mark)


func _glow(mesh: Mesh, alpha: float, through_walls: bool) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.82, 0.25, alpha)
	mat.no_depth_test = through_walls
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)
	return m


func _player(peer_id: int) -> CharacterBody3D:
	for p in get_tree().get_nodes_in_group("players"):
		if p.peer_id == peer_id:
			return p
	return null


# --- Arbitrage (serveur) -----------------------------------------------------

## Début de round : la couronne attend au centre.
func go_home() -> void:
	if multiplayer.is_server():
		_at_home = true
		_loose_time = DROP_LOCK
		_rpc_state.rpc(0, _arena.crown_spot())


func _physics_process(delta: float) -> void:
	if not multiplayer.is_server() or not MatchManager.match_active or MatchManager.between_rounds:
		return
	if holder_id != 0:
		_watch_holder(delta)
	else:
		_watch_loose(delta)


func _watch_holder(delta: float) -> void:
	var p := _player(holder_id)
	if p == null:
		go_home()
		return
	if p.dead:
		_drop(p.global_position)
		return
	GameState.ensure_player(holder_id)
	var stats: Dictionary = GameState.player_stats[holder_id]
	stats["crown"] = float(stats.get("crown", 0.0)) + delta
	_sync_acc += delta
	if _sync_acc >= SYNC_INTERVAL:
		_sync_acc = 0.0
		_rpc_points.rpc(holder_id, stats["crown"])


func _watch_loose(delta: float) -> void:
	_loose_time += delta
	if not _at_home and (_loose_time > RETURN_DELAY or _out_of_bounds(global_position)):
		go_home()
		return
	# Un bloc posé dessus ne l'escamote pas : elle remonte au sommet.
	var cell: Vector3i = _arena.world_to_cell(global_position + Vector3.UP * 1.5)
	if _arena.blocks.has(cell):
		_rpc_state.rpc(0, Vector3(global_position.x, _arena.column_height(cell.x, cell.z) * _arena.BLOCK_SIZE, global_position.z))
		return
	if _loose_time < DROP_LOCK:
		return
	var best: CharacterBody3D = null
	var best_dist := REACH
	for p in get_tree().get_nodes_in_group("players"):
		if p.dead:
			continue
		var d: Vector3 = p.global_position - global_position
		var flat := Vector2(d.x, d.z).length()
		if absf(d.y) < REACH_HEIGHT and flat < best_dist:
			best = p
			best_dist = flat
	if best:
		_sync_acc = 0.0
		_rpc_state.rpc(best.peer_id, global_position)


func _drop(from: Vector3) -> void:
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP, from + Vector3.DOWN * 60.0, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or _out_of_bounds(from):
		go_home()
		return
	_at_home = false
	_loose_time = 0.0
	_rpc_state.rpc(0, hit["position"])


func _out_of_bounds(pos: Vector3) -> bool:
	var border := get_tree().get_first_node_in_group("world_border")
	return pos.y < -1.0 or (border != null and border.is_outside(pos))


# --- Annonces ----------------------------------------------------------------

@rpc("authority", "call_local", "reliable")
func _rpc_state(peer_id: int, pos: Vector3) -> void:
	var changed := peer_id != holder_id
	holder_id = peer_id
	GameState.crown_holder = peer_id
	if multiplayer.is_server() and peer_id != 0:
		var wearer := _player(peer_id)
		if wearer:
			wearer.server_limit_health()
	position = pos
	if is_instance_valid(_worn):
		_worn.queue_free()
	_worn = null
	if peer_id != 0:
		var p := _player(peer_id)
		if p:
			_worn = CrownVisual.build()
			_worn.position = Vector3(0, 0.38, -0.08)
			p.model._head.add_child(_worn)
		Sfx.play_at("couronne", pos, 4.0)
	if changed:
		seized.emit(peer_id)


@rpc("authority", "call_local", "unreliable_ordered")
func _rpc_points(peer_id: int, points: float) -> void:
	GameState.ensure_player(peer_id)
	GameState.player_stats[peer_id]["crown"] = points
	MatchManager.scores_updated.emit()


# --- Affichage ---------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	var p := _player(holder_id) if holder_id != 0 else null
	var held := p != null
	var mine := held and p.is_multiplayer_authority()
	if held:
		global_position = p.global_position
	_visual.visible = not held
	_visual.rotation.y = _time * 1.6
	_visual.position.y = 0.9 + sin(_time * 2.2) * 0.15
	_beam.visible = not held
	_aura.visible = held and not mine and not p.dead
	_mark.visible = not mine
	_mark.position.y = 4.1 if held else 2.6
	var cam := get_viewport().get_camera_3d()
	if cam:
		_mark.scale = Vector3.ONE * clampf(cam.global_position.distance_to(global_position) / MARK_NEAR, 1.0, MARK_MAX_SCALE)
