extends Node3D
## Arène voxel : sol plat et structures éparses toujours posées au sol.
## Tout est tiré d'une graine partagée : chaque poste génère la même carte.
## La graine change à chaque partie et décide du caractère de la carte : thème de
## blocs, densité, alignement ou désordre, hauteur, pièce centrale, place des tuyaux.
## La limite visible de l'arène est la bordure du monde (world_border.gd) ;
## ici ne subsiste qu'une barrière invisible à la limite d'origine.

signal generation_done

const BLOCK_SIZE := 3.0
const PLOT := 5           ## l'arène est découpée en parcelles de 5×5 cellules
const PLOTS := 7          ## 7×7 parcelles
const PLOT_ORIGIN := -17  ## première cellule couverte par les parcelles : -(PLOTS × PLOT) / 2
const HALF := 18          ## cellules de -18 à +18 en x et z (111 m de côté)
const BUILD_LIMIT := 8    ## hauteur maximale (en blocs) pour la pioche
const PROP_CHANCE := 0.12
const STRUCTURE_KINDS := 9
const CENTRE_KINDS := 4
const MAX_GENERATED_HEIGHT := 6
const PIPE_TOP := 3.2     ## hauteur de l'embouchure des tuyaux, en mètres
const SPAWN_CELLS_OUTER := 15  ## centre des parcelles d'angle
const SPAWN_CELLS_INNER := 7   ## croisement d'allées, toujours dans la bordure même resserrée

enum { HERBE, TERRE, BRIQUE, QUESTION, PIERRE, CAISSE, COMPAGNON, GLITCH, CONT_ROUGE, CONT_BLEU, CONT_VERT, CONT_OCRE }
const TYPES: Array[String] = ["herbe", "terre", "brique", "question", "pierre", "caisse", "compagnon", "glitch",
	"conteneur_rouge", "conteneur_bleu", "conteneur_vert", "conteneur_ocre"]
const CARGO_HALF := 10         ## le Quai des Cargaisons : cellules de -10 à +10 (63 m de côté)
## Thèmes de carte : les blocs dont sont faites les structures, et la teinte du sol.
const THEMES := [
	{"name": "prairie", "types": [HERBE, HERBE, PIERRE], "floor": Color(0.82, 1.0, 0.8)},
	{"name": "citadelle", "types": [BRIQUE, PIERRE, PIERRE], "floor": Color(1.0, 0.93, 0.88)},
	{"name": "entrepôt", "types": [CAISSE, COMPAGNON, QUESTION], "floor": Color(1.0, 0.9, 0.72)},
	{"name": "pêle-mêle", "types": [HERBE, BRIQUE, QUESTION, PIERRE, CAISSE, COMPAGNON], "floor": Color.WHITE},
]
const WarpPipeScript := preload("res://scenes/arena/warp_pipe.gd")

## Caractère de la carte en cours (fixé par la graine dans generate()).
var theme_name: String = ""
var half_cells: int = HALF         ## demi-côté de la carte en cours, en cellules
var centre_kind: int = 0
var pipes: Array[Node3D] = []     ## les deux tuyaux verts, reliés l'un à l'autre

var blocks: Dictionary = {}       ## Vector3i -> type de bloc
var _bodies: Dictionary = {}      ## Vector3i -> StaticBody3D
var _mmi: Array[MultiMeshInstance3D] = []
var _prop_cells: Dictionary = {}  ## Vector2i -> true (cases au sol occupées par un décor)
var _reserved: Dictionary = {}    ## Vector2i -> true (cases gardées libres : points d'apparition)
var _glitch_rate: float = 0.08
var _tall: bool = false
var _spinners: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()
var _mesh: BoxMesh
var _shape: BoxShape3D


func _ready() -> void:
	_mesh = BoxMesh.new()
	_mesh.size = Vector3.ONE * BLOCK_SIZE
	_shape = BoxShape3D.new()
	_shape.size = Vector3.ONE * BLOCK_SIZE


func _process(delta: float) -> void:
	for s in _spinners:
		s.rotate_y(delta * 2.2)


# --- Coordonnées -------------------------------------------------------------

## Centre d'une cellule. La couche y = 1 repose sur le sol (de 0 à BLOCK_SIZE).
func cell_center(cell: Vector3i) -> Vector3:
	return Vector3(cell.x * BLOCK_SIZE, (cell.y - 0.5) * BLOCK_SIZE, cell.z * BLOCK_SIZE)


func world_to_cell(pos: Vector3) -> Vector3i:
	return Vector3i(roundi(pos.x / BLOCK_SIZE), floori(pos.y / BLOCK_SIZE) + 1, roundi(pos.z / BLOCK_SIZE))


func in_bounds(cell: Vector3i) -> bool:
	return absi(cell.x) <= half_cells and absi(cell.z) <= half_cells and cell.y >= 1 and cell.y <= BUILD_LIMIT


## Demi-côté de l'arène, en mètres.
func half_extent() -> float:
	return (half_cells + 0.5) * BLOCK_SIZE


func column_height(x: int, z: int) -> int:
	for y in range(BUILD_LIMIT, 0, -1):
		if blocks.has(Vector3i(x, y, z)):
			return y
	return 0


# --- Génération --------------------------------------------------------------

func generate(seed_value: int, map_id: String = "voxel") -> void:
	_clear()
	_rng.seed = seed_value
	if map_id == "cargaison":
		_generate_cargo()
		return
	half_cells = HALF

	# Le caractère de la carte, tiré une fois pour toutes.
	var theme: Dictionary = THEMES[_rng.randi() % THEMES.size()]
	theme_name = theme["name"]
	var types: Array = theme["types"]
	var density := _rng.randf_range(0.55, 0.85)
	var scattered := _rng.randi() % 2 == 0     # structures décalées dans leur parcelle, ou bien alignées
	var gradient := _rng.randi() % 3           # 0 uniforme, 1 cœur dense, 2 pourtour dense
	_tall = _rng.randi() % 3 == 0              # carte en hauteur
	_glitch_rate = _rng.randf_range(0.03, 0.14)
	centre_kind = _rng.randi() % CENTRE_KINDS
	# Les deux tuyaux : une parcelle de la couronne médiane, et son opposée par le centre.
	# Ils restent ainsi loin l'un de l'autre, et dans la bordure même resserrée.
	var mid := PLOTS / 2
	var ring: Array[Vector2i] = []
	for pz in PLOTS:
		for px in PLOTS:
			if maxi(absi(px - mid), absi(pz - mid)) == 2:
				ring.append(Vector2i(px, pz))
	var pipe_a: Vector2i = ring[_rng.randi() % ring.size()]
	var pipe_b := Vector2i(PLOTS - 1 - pipe_a.x, PLOTS - 1 - pipe_a.y)

	_build_floor(theme["floor"])
	_build_walls()
	_create_block_meshes()
	for cells in [SPAWN_CELLS_OUTER, SPAWN_CELLS_INNER]:
		for sx in [-cells, cells]:
			for sz in [-cells, cells]:
				for dx in range(-1, 2):
					for dz in range(-1, 2):
						_reserved[Vector2i(sx + dx, sz + dz)] = true

	for pz in PLOTS:
		for px in PLOTS:
			var plot := Vector2i(px, pz)
			var origin := Vector2i(PLOT_ORIGIN + px * PLOT, PLOT_ORIGIN + pz * PLOT)
			var corner := (px == 0 or px == PLOTS - 1) and (pz == 0 or pz == PLOTS - 1)
			if corner:
				continue  # parcelles d'apparition, laissées libres
			if plot == pipe_a or plot == pipe_b:
				pipes.append(_prop(0, origin + Vector2i(2, 2)))
				continue
			if px == mid and pz == mid:
				_stamp(origin + Vector2i.ONE, _centre_piece(centre_kind), PIERRE, 0)
				continue
			# Emprise 3×3 dans la parcelle de 5×5 : centrée (allées régulières) ou décalée.
			var offset := Vector2i.ONE
			if scattered:
				offset = Vector2i(_rng.randi() % 3, _rng.randi() % 3)
			var dist := maxi(absi(px - mid), absi(pz - mid))
			var chance := density
			if gradient == 1:
				chance += 0.15 - 0.1 * dist
			elif gradient == 2:
				chance += 0.1 * dist - 0.15
			var roll := _rng.randf()
			if roll < chance:
				var type: int = types[_rng.randi() % types.size()]
				_stamp(origin + offset, _structure(_rng.randi() % STRUCTURE_KINDS), type, _rng.randi() % 4)
			elif roll < chance + PROP_CHANCE:
				_prop(1 + _rng.randi() % 3, origin + Vector2i(2, 2))

	for t in TYPES.size():
		_rebuild_type(t)
	_link_pipes()
	_create_spawns()
	generation_done.emit()


func _create_block_meshes() -> void:
	for t in TYPES.size():
		var mmi := MultiMeshInstance3D.new()
		mmi.material_override = Tex.block_mat(TYPES[t])
		add_child(mmi)
		_mmi.append(mmi)


# --- Le Quai des Cargaisons --------------------------------------------------

## Petite cour de conteneurs, nerveuse et symétrique, dans l'esprit des cartes de
## tir rapproché : quatre îlots identiques tournés d'un quart de tour, des conteneurs
## ouverts à traverser, des toits à escalader, et des sacs de sable sur les axes.
## La graine choisit les couleurs, la hauteur du pourtour et les piles du centre.
func _generate_cargo() -> void:
	half_cells = CARGO_HALF
	theme_name = "cargaison"
	_build_floor(Color.WHITE, "asphalte")
	_build_walls()
	_create_block_meshes()

	var liveries: Array[int] = [CONT_ROUGE, CONT_BLEU, CONT_VERT, CONT_OCRE]
	for i in range(3, 0, -1):
		var j := _rng.randi() % (i + 1)
		var tmp := liveries[i]
		liveries[i] = liveries[j]
		liveries[j] = tmp

	# Pourtour : conteneurs de quatre cellules, sur deux ou trois hauteurs.
	for side in 4:
		for seg in 5:
			var height := 2 + _rng.randi() % 2
			var base := _rng.randi() % 4
			for k in 4:
				var c := _quarter(Vector2i(-CARGO_HALF + seg * 4 + k, -CARGO_HALF), side)
				for y in range(1, height + 1):
					_add_block(Vector3i(c.x, y, c.y), liveries[(base + y) % 4])

	for q in 4:
		var main: int = liveries[q]
		var second: int = liveries[(q + 1) % 4]
		for x in range(3, 6):
			_cargo_block(x, 1, 3, q, main)          # conteneur plein, face au centre
			_cargo_block(9, 1, x, q, second)        # conteneur rangé le long du pourtour
			if q % 2 == 0:
				_cargo_block(x, 2, 5, q, liveries[(q + 2) % 4])  # empilé sur le conteneur ouvert
		_cargo_block(6, 1, 3, q, CAISSE)            # caisses : on y prend appui pour gagner les toits
		_cargo_block(7, 1, 5, q, CAISSE)
		_open_container(Vector2i(4, 5), q, TYPES[second])
		_sandbags(Vector2(5.5, 0.0), q)
		_sandbags(Vector2(1.6, 4.6), q)

	# Centre : une caisse, et deux autres en diagonale.
	_add_block(Vector3i(0, 1, 0), CAISSE)
	var diag := 1 if _rng.randi() % 2 == 0 else -1
	_add_block(Vector3i(1, 1, diag), CAISSE)
	_add_block(Vector3i(-1, 1, -diag), CAISSE)
	if _rng.randi() % 2 == 0:
		_add_block(Vector3i(0, 2, 0), CAISSE)
	_build_gantry()

	for t in TYPES.size():
		_rebuild_type(t)
	_create_spawn_points([
		Vector2i(8, 8), Vector2i(-8, -8), Vector2i(-8, 8), Vector2i(8, -8),
		Vector2i(8, 0), Vector2i(-8, 0), Vector2i(0, 8), Vector2i(0, -8),
		Vector2i(3, 0), Vector2i(-3, 0), Vector2i(0, 3), Vector2i(0, -3),
	])
	generation_done.emit()


## Cellule tournée de `turns` quarts de tour autour du centre.
func _quarter(cell: Vector2i, turns: int) -> Vector2i:
	for _i in turns:
		cell = Vector2i(-cell.y, cell.x)
	return cell


func _cargo_block(x: int, y: int, z: int, turns: int, type: int) -> void:
	var c := _quarter(Vector2i(x, z), turns)
	_add_block(Vector3i(c.x, y, c.y), type)


## Conteneur de trois cellules ouvert aux deux bouts : on le traverse, ou on marche dessus.
func _open_container(centre: Vector2i, turns: int, tile: String) -> void:
	var c := _quarter(centre, turns)
	var root := StaticBody3D.new()
	root.collision_layer = 1
	root.collision_mask = 0
	root.position = Vector3(c.x, 0, c.y) * BLOCK_SIZE
	root.rotation.y = -turns * PI * 0.5
	add_child(root)
	for dx in range(-1, 2):
		_prop_cells[_quarter(centre + Vector2i(dx, 0), turns)] = true
	var length := BLOCK_SIZE * 3.0
	for side in [-1.0, 1.0]:
		_solid_box(root, Vector3(length, BLOCK_SIZE, 0.16), Vector3(0, BLOCK_SIZE * 0.5, side * (BLOCK_SIZE * 0.5 - 0.08)),
			Tex.mat(tile, Color.WHITE, Vector3(9, 2, 1)))
	_solid_box(root, Vector3(length, 0.16, BLOCK_SIZE), Vector3(0, BLOCK_SIZE - 0.08, 0), Tex.mat(tile, Color(0.8, 0.8, 0.8), Vector3(9, 6, 1)))


## Muret de sacs de sable : à hauteur de poitrine, on tire par-dessus.
func _sandbags(cell: Vector2, turns: int) -> void:
	for _i in turns:
		cell = Vector2(-cell.y, cell.x)
	var root := StaticBody3D.new()
	root.collision_layer = 1
	root.collision_mask = 0
	root.position = Vector3(cell.x, 0, cell.y) * BLOCK_SIZE
	root.rotation.y = -turns * PI * 0.5
	add_child(root)
	_prop_cells[Vector2i(floori(cell.x), floori(cell.y))] = true
	_prop_cells[Vector2i(ceili(cell.x), ceili(cell.y))] = true
	_solid_box(root, Vector3(0.9, 1.15, 3.4), Vector3(0, 0.575, 0), Tex.mat("sac", Color.WHITE, Vector3(6, 2, 1)))


## Grue portique, hors de la cour : un repère visible de partout.
func _build_gantry() -> void:
	var root := StaticBody3D.new()
	root.collision_layer = 1
	root.collision_mask = 0
	add_child(root)
	var yellow: Material = Tex.mat("metal", Color(2.1, 1.6, 0.35), Vector3(3, 8, 1))
	var x := half_extent() + 5.0
	for side in [-1.0, 1.0]:
		for z in [-15.0, -6.0]:
			_solid_box(root, Vector3(1.2, 24.0, 1.2), Vector3(side * x, 12.0, z), yellow)
		_solid_box(root, Vector3(1.0, 1.0, 9.0), Vector3(side * x, 14.0, -10.5), yellow)
	_solid_box(root, Vector3(x * 2.0 + 6.0, 1.6, 2.4), Vector3(0, 24.8, -10.5), yellow)
	_solid_box(root, Vector3(3.0, 1.2, 3.4), Vector3(9.0, 23.4, -10.5), Tex.mat("danger", Color.WHITE, Vector3(3, 2, 1)))


func _solid_box(parent: Node3D, size: Vector3, pos: Vector3, mat: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.material_override = mat
	parent.add_child(m)
	var shape := BoxShape3D.new()
	shape.size = size
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = pos
	parent.add_child(col)


func _clear() -> void:
	for child in get_children():
		child.queue_free()
	blocks.clear()
	_bodies.clear()
	_mmi.clear()
	_prop_cells.clear()
	_reserved.clear()
	_spinners.clear()
	pipes.clear()


## Colonnes [x, z, hauteur] dans une emprise 3×3. Chaque colonne est pleine
## du sol jusqu'à sa hauteur : rien ne flotte.
func _structure(kind: int) -> Array:
	match kind:
		0:  # pilier et sa marche
			return [[1, 1, _rng.randi_range(2, 4)], [1, 2, 1]]
		1:  # escalier
			return [[0, 1, 1], [1, 1, 2], [2, 1, 3]]
		2:  # butte
			var cols: Array = []
			for x in 3:
				for z in 3:
					cols.append([x, z, 2 if (x == 1 and z == 1) else 1])
			return cols
		3:  # tour avec ses marches
			return [[0, 0, 3], [1, 0, 3], [0, 1, 3], [1, 1, 3], [2, 0, 1], [2, 1, 2]]
		4:  # muraille
			return [[0, 1, 2], [1, 1, 2], [2, 1, 2], [1, 2, 1]]
		5:  # ruine
			var ruin: Array = []
			for x in 3:
				for z in 3:
					var r := _rng.randf()
					var h := 0 if r < 0.4 else (1 if r < 0.75 else 2)
					if h > 0:
						ruin.append([x, z, h])
			return ruin
		6:  # grand escalier en équerre
			return [[0, 0, 1], [1, 0, 2], [2, 0, 3], [2, 1, 4], [2, 2, 4], [1, 2, 4]]
		7:  # ziggourat
			return [
				[0, 0, 1], [1, 0, 1], [2, 0, 1],
				[0, 1, 1], [1, 1, 3], [2, 1, 2],
				[0, 2, 1], [1, 2, 2], [2, 2, 1],
			]
		_:  # tours jumelles : l'une se gravit, l'autre se gagne en planant
			return [[0, 0, 4], [1, 0, 1], [2, 0, 2], [2, 1, 3], [2, 2, 4]]


## Pièce centrale, dans une emprise de 5×5 (colonnes de -1 à 3). Toujours un bon
## tremplin de paravoile.
func _centre_piece(kind: int) -> Array:
	var cols: Array = []
	match kind:
		0:  # donjon : escalier en colimaçon jusqu'à une terrasse
			return [
				[0, 0, 1], [1, 0, 2], [2, 0, 3],
				[2, 1, 4], [2, 2, 5], [1, 2, 5],
				[0, 2, 5], [0, 1, 5], [1, 1, 5],
			]
		1:  # pyramide à degrés
			for x in range(-1, 4):
				for z in range(-1, 4):
					var ring := maxi(absi(x - 1), absi(z - 1))
					cols.append([x, z, [4, 2, 1][ring]])
			return cols
		2:  # lice close : enceinte basse percée de quatre portes, pilier au milieu
			for x in range(-1, 4):
				for z in range(-1, 4):
					var edge := x == -1 or x == 3 or z == -1 or z == 3
					var door := x == 1 or z == 1
					if edge and not door:
						cols.append([x, z, 2])
			cols.append([1, 1, 4])
			cols.append([1, 0, 1])
			return cols
		_:  # les quatre piliers, de plus en plus hauts : on monte de l'un à l'autre
			return [
				[-1, -1, 2], [0, -1, 1],
				[3, -1, 3], [3, 0, 2],
				[3, 3, 4], [2, 3, 3],
				[-1, 3, 5], [-1, 2, 4],
			]


func _stamp(base: Vector2i, columns: Array, type: int, quarter_turns: int) -> void:
	for col in columns:
		var lx: int = col[0]
		var lz: int = col[1]
		for _i in quarter_turns:
			var tmp := lx
			lx = 2 - lz
			lz = tmp
		var height: int = col[2]
		if _tall and height >= 2:
			height = mini(height + 1, MAX_GENERATED_HEIGHT)
		if _reserved.has(Vector2i(base.x + lx, base.y + lz)):
			continue  # on ne bâtit pas sur un point d'apparition
		for y in range(1, height + 1):
			var t := type
			if type == HERBE and y < height:
				t = TERRE
			if _rng.randf() < _glitch_rate:
				t = GLITCH  # la corruption gagne quelques blocs
			_add_block(Vector3i(base.x + lx, y, base.y + lz), t)


func _add_block(cell: Vector3i, type: int) -> void:
	blocks[cell] = type
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = cell_center(cell)
	var col := CollisionShape3D.new()
	col.shape = _shape
	body.add_child(col)
	add_child(body)
	_bodies[cell] = body


func _rebuild_type(type: int) -> void:
	var cells: Array[Vector3i] = []
	for cell in blocks:
		if blocks[cell] == type:
			cells.append(cell)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _mesh
	mm.instance_count = cells.size()
	for i in cells.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, cell_center(cells[i])))
	_mmi[type].multimesh = mm


# --- Pioche ------------------------------------------------------------------

## Retire un bloc ; renvoie son type, ou -1 s'il n'y avait rien.
func remove_block_at_cell(cell: Vector3i) -> int:
	if not blocks.has(cell):
		return -1
	var type: int = blocks[cell]
	blocks.erase(cell)
	if _bodies.has(cell):
		_bodies[cell].queue_free()
		_bodies.erase(cell)
	_rebuild_type(type)
	return type


func place_block_at_cell(cell: Vector3i, type: int) -> bool:
	if blocks.has(cell) or not in_bounds(cell):
		return false
	type = clampi(type, 0, TYPES.size() - 1)
	_add_block(cell, type)
	_rebuild_type(type)
	return true


## Avance le long du rayon jusqu'au premier bloc ou jusqu'au sol.
## `prev` est la dernière cellule vide traversée (là où poser un bloc).
func ray_voxel(origin: Vector3, dir: Vector3, reach: float) -> Dictionary:
	var prev := world_to_cell(origin)
	var dist := 0.0
	while dist <= reach:
		var p := origin + dir * dist
		if p.y <= 0.0:
			return {"hit": true, "floor": true, "prev": prev}
		var cell := world_to_cell(p)
		if blocks.has(cell):
			return {"hit": true, "floor": false, "cell": cell, "prev": prev}
		prev = cell
		dist += 0.15
	return {"hit": false}


# --- Décor fixe --------------------------------------------------------------

func _build_floor(tint: Color = Color.WHITE, tile: String = "dalle") -> void:
	var span := float(half_cells * 2 + 1) * BLOCK_SIZE
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(span + BLOCK_SIZE * 2.0, 4.0, span + BLOCK_SIZE * 2.0)
	col.shape = shape
	col.position = Vector3(0, -2.0, 0)
	body.add_child(col)
	var mesh_i := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(span, span)
	mesh_i.mesh = plane
	mesh_i.material_override = Tex.mat(tile, tint, Vector3(half_cells * 2 + 1, half_cells * 2 + 1, 1))
	body.add_child(mesh_i)
	add_child(body)


func _build_walls() -> void:
	# Barrière invisible à la limite d'origine : nul ne s'évade, même en fusée.
	# Ce que l'on voit, c'est la bordure du monde, qui peut se resserrer en deçà.
	var span := float(half_cells * 2 + 1) * BLOCK_SIZE
	var dist := span * 0.5 + BLOCK_SIZE * 0.5
	var barrier_h := 160.0
	var length := span + BLOCK_SIZE * 2.0
	for i in 4:
		var along_x := i < 2
		var sign_v := -1.0 if i % 2 == 0 else 1.0
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.position = Vector3(0, 0, sign_v * dist) if along_x else Vector3(sign_v * dist, 0, 0)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(length, barrier_h, BLOCK_SIZE) if along_x else Vector3(BLOCK_SIZE, barrier_h, length)
		col.shape = shape
		col.position = Vector3(0, barrier_h * 0.5, 0)
		body.add_child(col)
		add_child(body)


## Décors posés au sol, clins d'œil à d'autres jeux.
func _prop(kind: int, cell: Vector2i) -> Node3D:
	_prop_cells[cell] = true
	var root := StaticBody3D.new()
	root.collision_layer = 1
	root.collision_mask = 0
	root.position = Vector3(cell.x * BLOCK_SIZE, 0, cell.y * BLOCK_SIZE)
	add_child(root)
	match kind:
		0:  # tuyau vert (il y en a deux par carte, reliés : voir _link_pipes)
			var pipe_mat := Tex.mat("tuyau", Color.WHITE, Vector3(4, 1, 1))
			_cylinder(root, 1.2, 1.2, 2.6, 1.3, pipe_mat, true)
			_cylinder(root, 1.45, 1.45, 0.6, PIPE_TOP - 0.3, pipe_mat, true)
			_cylinder(root, 1.1, 1.1, 0.04, PIPE_TOP + 0.01, Tex.mat("", Color(0.02, 0.05, 0.03)), false)  # la bouche
		1:  # champignon géant
			_cylinder(root, 0.55, 0.7, 1.4, 0.7, Tex.mat("ventre", Color(0.95, 0.9, 0.78)), true)
			var cap := MeshInstance3D.new()
			var dome := SphereMesh.new()
			dome.radius = 1.5
			dome.height = 1.5
			dome.is_hemisphere = true
			dome.radial_segments = 12
			dome.rings = 5
			cap.mesh = dome
			cap.position = Vector3(0, 1.4, 0)
			cap.material_override = Tex.mat("champignon", Color.WHITE, Vector3(2, 1, 1))
			root.add_child(cap)
			_cylinder(root, 1.5, 1.5, 0.3, 1.5, null, true)  # collision seule : chapeau praticable
		2:  # anneaux dorés, sans collision
			for i in 3:
				var ring := MeshInstance3D.new()
				var torus := TorusMesh.new()
				torus.inner_radius = 0.38
				torus.outer_radius = 0.6
				torus.rings = 12
				torus.ring_segments = 6
				ring.mesh = torus
				ring.rotation_degrees = Vector3(90, 0, 0)
				ring.material_override = Tex.mat("or", Color.WHITE, Vector3(4, 1, 1), false)
				var pivot := Node3D.new()
				pivot.position = Vector3((i - 1) * 2.0, 1.3, 0)
				pivot.add_child(ring)
				root.add_child(pivot)
				_spinners.append(pivot)
		_:  # balle rouge et blanche
			var ball := MeshInstance3D.new()
			var sphere := SphereMesh.new()
			sphere.radius = 1.2
			sphere.height = 2.4
			sphere.radial_segments = 14
			sphere.rings = 8
			ball.mesh = sphere
			ball.position = Vector3(0, 1.2, 0)
			ball.material_override = Tex.mat("balle")
			root.add_child(ball)
			var col := CollisionShape3D.new()
			var shape := SphereShape3D.new()
			shape.radius = 1.2
			col.shape = shape
			col.position = Vector3(0, 1.2, 0)
			root.add_child(col)
	return root


## Chaque tuyau reçoit une embouchure qui renvoie à l'autre.
func _link_pipes() -> void:
	if pipes.size() != 2:
		return
	var mouths: Array[Area3D] = []
	for pipe in pipes:
		var mouth := Area3D.new()
		mouth.set_script(WarpPipeScript)
		mouth.top = PIPE_TOP
		pipe.add_child(mouth)
		mouths.append(mouth)
	mouths[0].other = mouths[1]
	mouths[1].other = mouths[0]


func _cylinder(parent: Node3D, top: float, bottom: float, height: float, y: float, mat: Material, solid: bool) -> void:
	if mat:
		var mesh_i := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = top
		cyl.bottom_radius = bottom
		cyl.height = height
		cyl.radial_segments = 12
		cyl.rings = 1
		mesh_i.mesh = cyl
		mesh_i.position = Vector3(0, y, 0)
		mesh_i.material_override = mat
		parent.add_child(mesh_i)
	if solid:
		var col := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = maxf(top, bottom)
		shape.height = height
		col.shape = shape
		col.position = Vector3(0, y, 0)
		parent.add_child(col)


func _create_spawns() -> void:
	# Quatre coins (départ de partie), puis quatre points intérieurs qui restent
	# dans la bordure une fois celle-ci resserrée.
	var cells: Array[Vector2i] = []
	for c in [SPAWN_CELLS_OUTER, SPAWN_CELLS_INNER]:
		cells.append_array([Vector2i(-c, -c), Vector2i(c, c), Vector2i(-c, c), Vector2i(c, -c)])
	_create_spawn_points(cells)


func _create_spawn_points(cells: Array[Vector2i]) -> void:
	for i in cells.size():
		var marker := Marker3D.new()
		marker.name = "Spawn%d" % i
		marker.position = Vector3(cells[i].x * BLOCK_SIZE, 0.1, cells[i].y * BLOCK_SIZE)
		marker.add_to_group("spawn_points")
		add_child(marker)


## Point libre au sommet d'une colonne (ou au sol), pour les bananes. Serveur seulement.
## `limit` : demi-côté utilisable en mètres (la bordure du moment).
## Place de la couronne : le sol libre le plus proche du centre, accessible par deux côtés au moins.
func crown_spot() -> Vector3:
	for ring in range(0, 6):
		for x in range(-ring, ring + 1):
			for z in range(-ring, ring + 1):
				if maxi(absi(x), absi(z)) != ring or not _is_open(x, z):
					continue
				var ways := 0
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					if _is_open(x + d.x, z + d.y):
						ways += 1
				if ways >= 2:
					return Vector3(x, 0, z) * BLOCK_SIZE
	return Vector3(0, column_height(0, 0) * BLOCK_SIZE, 0)


func _is_open(x: int, z: int) -> bool:
	return column_height(x, z) == 0 and not _prop_cells.has(Vector2i(x, z))


func random_surface_position(limit: float) -> Vector3:
	var cells := clampi(floori(limit / BLOCK_SIZE) - 1, 2, half_cells - 1)
	for _try in 20:
		var x := randi_range(-cells, cells)
		var z := randi_range(-cells, cells)
		if _prop_cells.has(Vector2i(x, z)):
			continue
		return Vector3(x * BLOCK_SIZE, column_height(x, z) * BLOCK_SIZE + 1.1, z * BLOCK_SIZE)
	return Vector3(0, 16.5, 0)
