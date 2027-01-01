extends Node3D
## Bordure du monde : la limite de l'arène. Elle reste à la limite d'origine jusqu'aux
## deux dernières minutes du round ; elle se resserre alors d'un bloc toutes les
## vingt secondes, jusqu'à la fin du round, puis reprend sa place au round suivant.
##
## Sa position ne dépend que du sablier du round (MatchManager.time_left) : chaque
## poste la calcule de son côté, sans rien échanger de plus sur le réseau.
## Seul le serveur inflige les dégâts à qui s'attarde au-delà.

signal shrink_started

const SHRINK_DURATION := 120.0  ## le resserrement occupe les deux dernières minutes du round
const SHRINK_STEP := 20.0       ## secondes par bloc (6 blocs en tout)
const DAMAGE_PER_SECOND := 12.0
const DAMAGE_TICK := 0.5
const MARGIN := 0.4             ## tolérance : on ne brûle pas pour un orteil
const WALL_HEIGHT := 60.0
const SMALL_HALF := 40.0        ## en deçà, la carte est petite : voile plus bas, resserrement deux fois moindre
const SMALL_WALL_HEIGHT := 12.0
const TILE := 6.0               ## taille du motif de hachures, en mètres
const COLOR_IDLE := Color(0.35, 0.8, 1.0, 0.45)
const COLOR_SHRINK := Color(1.0, 0.3, 0.25, 0.75)

var full_half: float = 55.5     ## demi-côté d'origine, en mètres
var block_size: float = 3.0
var half: float = 55.5          ## demi-côté affiché

var _height: float = WALL_HEIGHT
var _pace: float = 1.0
var _walls: Array[MeshInstance3D] = []
var _mat: StandardMaterial3D
var _scroll: float = 0.0
var _tick: float = 0.0
var _shrinking: bool = false


func setup(p_full_half: float, p_block_size: float) -> void:
	full_half = p_full_half
	block_size = p_block_size
	half = full_half
	if full_half < SMALL_HALF:
		_height = SMALL_WALL_HEIGHT
		_pace = 0.5


func _ready() -> void:
	add_to_group("world_border")
	_mat = StandardMaterial3D.new()
	# Avec mipmaps : de loin, les hachures se fondent en un voile uni au lieu de scintiller.
	var img: Image = Tex.tex("bordure").get_image()
	img.generate_mipmaps()
	_mat.albedo_texture = ImageTexture.create_from_image(img)
	_mat.albedo_color = COLOR_IDLE
	_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	for i in 4:
		var wall := MeshInstance3D.new()
		wall.mesh = quad
		wall.material_override = _mat
		wall.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wall.rotation.y = i * PI * 0.5
		add_child(wall)
		_walls.append(wall)
	_layout()


## Demi-côté de la bordure pour un temps restant donné.
func half_at(time_left: float) -> float:
	var shrink := clampf(SHRINK_DURATION - time_left, 0.0, SHRINK_DURATION)
	return full_half - shrink / SHRINK_STEP * block_size * _pace


## Demi-côté en vigueur à l'instant.
func current_half() -> float:
	if not MatchManager.match_active:
		return full_half
	return half_at(MatchManager.time_left)


func is_outside(pos: Vector3) -> bool:
	return maxf(absf(pos.x), absf(pos.z)) > current_half() + MARGIN


func _process(delta: float) -> void:
	var target := current_half()
	var shrinking := target < full_half - 0.001 and not MatchManager.between_rounds
	if shrinking and not _shrinking:
		shrink_started.emit()
	_shrinking = shrinking

	# Le sablier n'arrive aux clients que quelques fois par seconde : on lisse.
	# Au round suivant, la bordure reprend sa place d'un coup.
	half = target if target > half else move_toward(half, target, delta * 2.0)
	_scroll = fposmod(_scroll + delta * 0.25, 1.0)
	_mat.albedo_color = _mat.albedo_color.lerp(COLOR_SHRINK if shrinking else COLOR_IDLE, minf(1.0, delta * 3.0))
	_layout()

	if multiplayer.is_server() and MatchManager.match_active and not MatchManager.between_rounds:
		_tick += delta
		if _tick >= DAMAGE_TICK:
			_tick -= DAMAGE_TICK
			for p in get_tree().get_nodes_in_group("players"):
				if not p.dead and is_outside(p.global_position):
					p.server_hazard_damage(DAMAGE_PER_SECOND * DAMAGE_TICK)


func _layout() -> void:
	var side := half * 2.0
	for i in _walls.size():
		var wall := _walls[i]
		var out := Vector3(sin(i * PI * 0.5), 0.0, cos(i * PI * 0.5))
		wall.position = out * half + Vector3.UP * (_height * 0.5)
		wall.scale = Vector3(side, _height, 1.0)
	_mat.uv1_scale = Vector3(side / TILE, _height / TILE, 1.0)
	_mat.uv1_offset = Vector3(0.0, _scroll, 0.0)
