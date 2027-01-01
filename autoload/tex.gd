extends Node
## Bibliothèque de textures pixel-art (16×16, filtrage « nearest ») et de matériaux.
## Les textures sont dessinées au lancement : aucun fichier à importer, coût mémoire nul.
## Pour substituer une vraie image, déposer res://assets/textures/<nom>.png :
## elle prend le pas sur la version dessinée.

const S := 16
const DIR := "res://assets/textures/"
## BoxMesh déplie ses 6 faces sur une grille 3×2 : cette échelle met une tuile entière par face.
const BOX_UV := Vector3(3, 2, 1)

## Blocs de l'arène : [côtés, dessus, dessous].
const BLOCKS := {
	"herbe": ["herbe_cote", "herbe_dessus", "terre"],
	"terre": ["terre", "terre", "terre"],
	"brique": ["brique", "brique", "brique"],
	"question": ["question", "question_dessus", "question_dessus"],
	"pierre": ["pierre", "pierre", "pierre"],
	"caisse": ["caisse", "caisse", "caisse"],
	"compagnon": ["compagnon", "compagnon", "compagnon"],
	"glitch": ["glitch", "glitch", "glitch"],
	"conteneur_rouge": ["conteneur_rouge", "conteneur_rouge", "metal"],
	"conteneur_bleu": ["conteneur_bleu", "conteneur_bleu", "metal"],
	"conteneur_vert": ["conteneur_vert", "conteneur_vert", "metal"],
	"conteneur_ocre": ["conteneur_ocre", "conteneur_ocre", "metal"],
}

var _images: Dictionary = {}
var _textures: Dictionary = {}
var _materials: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func tex(tex_name: String) -> Texture2D:
	if not _textures.has(tex_name):
		_textures[tex_name] = ImageTexture.create_from_image(_image(tex_name))
	return _textures[tex_name]


## Matériau texturé. `tex_name` vide = couleur unie.
func mat(tex_name: String, tint: Color = Color.WHITE, uv: Vector3 = Vector3.ONE, lit: bool = true) -> StandardMaterial3D:
	var key := "%s|%s|%s|%s" % [tex_name, tint, uv, lit]
	if _materials.has(key):
		return _materials[key]
	var m := StandardMaterial3D.new()
	if not tex_name.is_empty():
		m.albedo_texture = tex(tex_name)
	m.albedo_color = tint
	m.uv1_scale = uv
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	# Éclairage par sommet : donne du relief aux faces pour un coût minime (iGPU).
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if lit else BaseMaterial3D.SHADING_MODE_UNSHADED
	_materials[key] = m
	return m


## Matériau d'un bloc d'arène : atlas 3×2 calé sur le dépliage de BoxMesh.
func block_mat(type_name: String) -> StandardMaterial3D:
	var key := "bloc|" + type_name
	if _materials.has(key):
		return _materials[key]
	var faces: Array = BLOCKS[type_name]
	var side: Image = _image(faces[0])
	var atlas := Image.create(S * 3, S * 2, false, Image.FORMAT_RGBA8)
	var src := Rect2i(0, 0, S, S)
	for cell in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0), Vector2i(0, 1)]:
		atlas.blit_rect(side, src, cell * S)
	atlas.blit_rect(_image(faces[1]), src, Vector2i(1, 1) * S)
	atlas.blit_rect(_image(faces[2]), src, Vector2i(2, 1) * S)
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(atlas)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	_materials[key] = m
	return m


## Matériau plaqué selon les coordonnées du monde (murs, grandes surfaces).
func world_mat(tex_name: String, tile_size: float) -> StandardMaterial3D:
	var key := "monde|%s|%s" % [tex_name, tile_size]
	if _materials.has(key):
		return _materials[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex(tex_name)
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / tile_size
	_materials[key] = m
	return m


func _image(tex_name: String) -> Image:
	if _images.has(tex_name):
		return _images[tex_name]
	var img: Image = null
	var path := DIR + tex_name + ".png"
	if ResourceLoader.exists(path):
		var loaded: Texture2D = load(path)
		if loaded:
			img = loaded.get_image()
			img.convert(Image.FORMAT_RGBA8)
			if img.get_width() != S or img.get_height() != S:
				img.resize(S, S, Image.INTERPOLATE_NEAREST)
	if img == null:
		_rng.seed = hash(tex_name)
		img = _draw(tex_name)
	_images[tex_name] = img
	return img


# --- Dessin des tuiles -------------------------------------------------------

func _draw(tex_name: String) -> Image:
	var img := Image.create(S, S, false, Image.FORMAT_RGBA8)
	match tex_name:
		"terre":
			_noise(img, Color(0.47, 0.33, 0.22), 0.05)
			_specks(img, Color(0.33, 0.22, 0.14), 12)
			_specks(img, Color(0.58, 0.44, 0.31), 6)
		"herbe_dessus":
			_noise(img, Color(0.36, 0.62, 0.22), 0.06)
			_specks(img, Color(0.27, 0.5, 0.16), 14)
		"herbe_cote":
			img.blit_rect(_image("terre"), Rect2i(0, 0, S, S), Vector2i.ZERO)
			for x in S:
				for y in 3 + _rng.randi_range(0, 2):
					img.set_pixel(x, y, _vary(Color(0.36, 0.62, 0.22), 0.06))
		"brique":
			_bricks(img, Color(0.72, 0.33, 0.2), Color(0.8, 0.72, 0.62))
		"rempart":
			_bricks(img, Color(0.27, 0.22, 0.33), Color(0.13, 0.1, 0.16))
		"question":
			_question(img, true)
		"question_dessus":
			_question(img, false)
		"pierre":
			_cobble(img)
		"caisse":
			_crate(img)
		"glitch":
			for y in S:
				for x in S:
					var on := (x / 8 + y / 8) % 2 == 0
					img.set_pixel(x, y, Color(1, 0, 1) if on else Color(0.03, 0.03, 0.03))
		"compagnon":
			_companion(img)
		"dalle":
			_noise(img, Color(0.31, 0.3, 0.36), 0.025)
			for i in S:
				img.set_pixel(i, 0, Color(0.4, 0.39, 0.46))
				img.set_pixel(0, i, Color(0.4, 0.39, 0.46))
				img.set_pixel(i, S - 1, Color(0.21, 0.2, 0.25))
				img.set_pixel(S - 1, i, Color(0.21, 0.2, 0.25))
		"ecailles":
			_noise(img, Color(0.92, 0.92, 0.92), 0.04)
			for y in S:
				for x in S:
					var lx := (x + (2 if (y / 4) % 2 == 1 else 0)) % 4
					var ly := y % 4
					if (ly == 3 and (lx == 1 or lx == 2)) or (ly == 2 and (lx == 0 or lx == 3)):
						img.set_pixel(x, y, _vary(Color(0.68, 0.68, 0.68), 0.04))
		"ventre":
			_noise(img, Color(0.96, 0.96, 0.96), 0.03)
			for y in range(3, S, 4):
				for x in S:
					img.set_pixel(x, y, Color(0.78, 0.78, 0.78))
		"metal":
			_noise(img, Color(0.36, 0.37, 0.42), 0.035)
			for i in S:
				img.set_pixel(i, (i + 5) % S, Color(0.52, 0.53, 0.58))
		"bois":
			_noise(img, Color(0.5, 0.33, 0.18), 0.03)
			for x in [2, 6, 7, 11, 14]:
				for y in S:
					if _rng.randf() < 0.8:
						img.set_pixel(x, y, Color(0.38, 0.24, 0.12))
		"toile":
			for y in S:
				for x in S:
					img.set_pixel(x, y, Color(0.97, 0.97, 0.97) if (x / 4) % 2 == 0 else Color(0.6, 0.6, 0.6))
		"banane":
			_noise(img, Color(0.98, 0.85, 0.2), 0.03)
			_specks(img, Color(0.5, 0.32, 0.1), 7)
		"champignon":
			_noise(img, Color(0.85, 0.15, 0.12), 0.03)
			for c in [Vector2i(4, 4), Vector2i(12, 6), Vector2i(7, 12), Vector2i(14, 14)]:
				_disc(img, c, 2.2, Color(0.97, 0.95, 0.9))
		"balle":
			for y in S:
				for x in S:
					var c := Color(0.88, 0.14, 0.14)
					if y >= 9:
						c = Color(0.95, 0.95, 0.95)
					elif y >= 7:
						c = Color(0.08, 0.08, 0.08)
					img.set_pixel(x, y, c)
		"tuyau":
			_noise(img, Color(0.2, 0.65, 0.25), 0.03)
			for y in S:
				img.set_pixel(2, y, Color(0.55, 0.9, 0.55))
				img.set_pixel(3, y, Color(0.4, 0.8, 0.42))
				for x in [12, 13, 14]:
					img.set_pixel(x, y, Color(0.12, 0.45, 0.17))
		"or":
			_noise(img, Color(0.98, 0.8, 0.2), 0.05)
			_specks(img, Color(1.0, 0.95, 0.6), 10)
		"rayures":
			for y in S:
				for x in S:
					img.set_pixel(x, y, Color(0.9, 0.15, 0.15) if ((x + y) / 4) % 2 == 0 else Color(0.97, 0.97, 0.97))
		"bordure":
			# Hachures blanches translucides ; la teinte vient du matériau.
			for y in S:
				for x in S:
					img.set_pixel(x, y, Color(1, 1, 1, 0.6) if ((x + y) / 4) % 2 == 0 else Color(1, 1, 1, 0.14))
		"couronne":
			img.fill(Color(0, 0, 0, 0))
			_stamp(img, [
				"#......##......#",
				"##.....##.....##",
				"###...####...###",
				"####..####..####",
				"################",
				"################",
				"################",
				"################",
				"################",
			], Vector2i(0, 3), Color(0.12, 0.07, 0.02))
			_stamp(img, [
				"#.....##.....#",
				"##....##....##",
				"###..####..###",
				"##############",
				"##############",
				"##############",
				"##############",
			], Vector2i(1, 4), Color(1.0, 0.82, 0.22))
			for x in [4, 8, 11]:
				img.set_pixel(x, 9, Color(0.9, 0.15, 0.25))
		"degat":
			_impact(img)
		"conteneur_rouge":
			_container(img, Color(0.66, 0.2, 0.15))
		"conteneur_bleu":
			_container(img, Color(0.17, 0.36, 0.58))
		"conteneur_vert":
			_container(img, Color(0.2, 0.42, 0.28))
		"conteneur_ocre":
			_container(img, Color(0.8, 0.55, 0.16))
		"asphalte":
			_noise(img, Color(0.27, 0.28, 0.3), 0.03)
			_specks(img, Color(0.38, 0.39, 0.41), 9)
			_specks(img, Color(0.19, 0.2, 0.21), 9)
		"sac":
			for y in S:
				for x in S:
					var row := y / 4
					var seam := y % 4 == 3 or (x + (4 if row % 2 == 1 else 0)) % 8 == 7
					img.set_pixel(x, y, _vary(Color(0.42, 0.36, 0.25) if seam else Color(0.68, 0.6, 0.43), 0.03))
		"danger":
			for y in S:
				for x in S:
					img.set_pixel(x, y, Color(0.95, 0.75, 0.1) if ((x + y) / 4) % 2 == 0 else Color(0.1, 0.1, 0.1))
		"arme_pan":
			_weapon_pan(img)
		"arme_bazooka":
			_weapon_bazooka(img)
		"arme_grenade":
			_weapon_grenade(img)
		"arme_firework":
			_weapon_firework(img)
		"arme_insectoglave":
			_weapon_glaive(img)
		"arme_pickaxe":
			_weapon_pickaxe(img)
		"arme_portal":
			_weapon_portal(img)
		_:
			_noise(img, Color(0.8, 0.8, 0.8), 0.05)
	return img


## Icône 16×16 d'une arme pour la barre (fond transparent).
func weapon_icon(weapon_id: String) -> Texture2D:
	return tex("arme_%s" % weapon_id)


func _weapon_pan(img: Image) -> void:
	# Poignée bois + disque métal.
	_stamp(img, [
		"...##...",
		"...##...",
		"...##...",
		"...##...",
		"..####..",
	], Vector2i(4, 9), Color(0.55, 0.35, 0.16))
	_disc(img, Vector2i(8, 5), 4.6, Color(0.58, 0.58, 0.64))
	_disc(img, Vector2i(8, 5), 3.2, Color(0.72, 0.72, 0.78))
	_disc(img, Vector2i(8, 5), 1.4, Color(0.35, 0.35, 0.4))


func _weapon_bazooka(img: Image) -> void:
	_stamp(img, [
		"..........",
		"..######..",
		".########.",
		"##########",
		".########.",
		"..######..",
		"...####...",
		"....##....",
	], Vector2i(3, 3), Color(0.32, 0.33, 0.38))
	_stamp(img, [
		"####",
		"####",
	], Vector2i(1, 5), Color(0.95, 0.75, 0.2))
	_stamp(img, ["##", "##", "##"], Vector2i(11, 10), Color(0.5, 0.32, 0.15))


func _weapon_grenade(img: Image) -> void:
	_disc(img, Vector2i(8, 9), 5.0, Color(0.22, 0.42, 0.2))
	_disc(img, Vector2i(8, 9), 3.4, Color(0.32, 0.55, 0.28))
	_stamp(img, [
		".##.",
		"####",
		".##.",
	], Vector2i(6, 3), Color(0.45, 0.45, 0.5))
	_stamp(img, ["##"], Vector2i(10, 4), Color(0.95, 0.75, 0.2))


func _weapon_firework(img: Image) -> void:
	_stamp(img, [
		"...##...",
		"..####..",
		".######.",
		"..####..",
		"...##...",
	], Vector2i(4, 1), Color(0.95, 0.75, 0.15))
	_stamp(img, [
		".#.#.",
		"#.#.#",
		".###.",
		"..#..",
		"..#..",
		"..#..",
		"..#..",
		"..#..",
	], Vector2i(5, 5), Color(0.9, 0.15, 0.15))
	_stamp(img, ["#", "#", "#", "#"], Vector2i(7, 9), Color(0.97, 0.97, 0.97))
	_stamp(img, ["#", "#"], Vector2i(7, 13), Color(0.5, 0.32, 0.15))


func _weapon_glaive(img: Image) -> void:
	_stamp(img, [
		"....#...",
		"...##...",
		"..###...",
		".####...",
		"#####...",
		".####...",
		"..###...",
		"...##...",
		"....#...",
		"....#...",
		"....#...",
		"....#...",
	], Vector2i(4, 1), Color(0.7, 0.9, 0.95))
	_stamp(img, [
		"#",
		"#",
		"#",
		"#",
		"#",
		"#",
	], Vector2i(7, 9), Color(0.42, 0.32, 0.6))
	_disc(img, Vector2i(10, 7), 1.8, Color(0.45, 0.9, 0.25))


func _weapon_pickaxe(img: Image) -> void:
	_stamp(img, [
		"########",
		"##....##",
		"#......#",
		"##....##",
	], Vector2i(4, 2), Color(0.4, 0.95, 0.9))
	_stamp(img, [
		"##",
		"##",
		"##",
		"##",
		"##",
		"##",
		"##",
		"##",
	], Vector2i(7, 6), Color(0.55, 0.35, 0.16))


func _weapon_portal(img: Image) -> void:
	_stamp(img, [
		".######.",
		"########",
		"##....##",
		"##....##",
		"########",
		".######.",
	], Vector2i(4, 5), Color(0.92, 0.92, 0.95))
	_disc(img, Vector2i(8, 4), 2.4, Color(0.25, 0.65, 1.0))
	_disc(img, Vector2i(8, 4), 1.2, Color(0.7, 0.9, 1.0))
	_stamp(img, ["##", "##"], Vector2i(7, 12), Color(0.12, 0.12, 0.14))


## Icône de dégâts : un éclat d'impact à huit pointes, sur fond transparent.
func _impact(img: Image) -> void:
	var c := (S - 1) * 0.5
	for y in S:
		for x in S:
			var d := Vector2(x - c, y - c)
			var r := d.length()
			var reach := 3.4 + 4.2 * pow(absf(cos(d.angle() * 4.0)), 3.0)  # 8 pointes
			if r <= reach * 0.42:
				img.set_pixel(x, y, Color(1.0, 0.93, 0.45))
			elif r <= reach * 0.7:
				img.set_pixel(x, y, Color(1.0, 0.55, 0.12))
			elif r <= reach:
				img.set_pixel(x, y, Color(0.9, 0.14, 0.1))
			elif r <= reach + 1.0:
				img.set_pixel(x, y, Color(0.16, 0.03, 0.03))


## Tôle ondulée d'un conteneur : nervures verticales, cadre sombre, points de rouille.
func _container(img: Image, paint: Color) -> void:
	for y in S:
		for x in S:
			var c := paint
			match x % 4:
				0:
					c = paint.lightened(0.16)
				2:
					c = paint.darkened(0.14)
				3:
					c = paint.darkened(0.3)
			if y == 0 or y == S - 1:
				c = paint.darkened(0.42)
			img.set_pixel(x, y, _vary(c, 0.02))
	_specks(img, Color(0.4, 0.22, 0.12), 6)


func _vary(c: Color, amount: float) -> Color:
	var d := _rng.randf_range(-amount, amount)
	return Color(clampf(c.r + d, 0, 1), clampf(c.g + d, 0, 1), clampf(c.b + d, 0, 1), c.a)


func _noise(img: Image, base: Color, amount: float) -> void:
	for y in S:
		for x in S:
			img.set_pixel(x, y, _vary(base, amount))


func _specks(img: Image, c: Color, count: int) -> void:
	for _i in count:
		img.set_pixel(_rng.randi() % S, _rng.randi() % S, c)


func _disc(img: Image, center: Vector2i, radius: float, c: Color) -> void:
	for y in S:
		for x in S:
			if Vector2(x - center.x, y - center.y).length() <= radius:
				img.set_pixel(x, y, c)


func _stamp(img: Image, rows: Array, origin: Vector2i, c: Color) -> void:
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			if row[x] == "#":
				img.set_pixel(origin.x + x, origin.y + y, c)


func _bricks(img: Image, brick: Color, mortar: Color) -> void:
	var shades: Array = []
	for _i in 12:
		shades.append(_rng.randf_range(-0.07, 0.07))
	for y in S:
		for x in S:
			var row := y / 4
			var shifted := x + (4 if row % 2 == 1 else 0)
			if y % 4 == 3 or shifted % 8 == 7:
				img.set_pixel(x, y, _vary(mortar, 0.02))
			else:
				var s: float = shades[(row * 3 + (shifted / 8) % 3) % 12]
				img.set_pixel(x, y, _vary(Color(brick.r + s, brick.g + s, brick.b + s), 0.02))


func _question(img: Image, with_glyph: bool) -> void:
	_noise(img, Color(0.97, 0.72, 0.15), 0.02)
	var dark := Color(0.55, 0.3, 0.05)
	for i in S:
		img.set_pixel(i, 0, Color(1.0, 0.88, 0.5))
		img.set_pixel(0, i, Color(1.0, 0.88, 0.5))
		img.set_pixel(i, S - 1, dark)
		img.set_pixel(S - 1, i, dark)
	for c in [Vector2i(2, 2), Vector2i(13, 2), Vector2i(2, 13), Vector2i(13, 13)]:
		img.set_pixel(c.x, c.y, dark)
	if with_glyph:
		var glyph := [
			"..####..",
			".##..##.",
			".##..##.",
			".....##.",
			"....##..",
			"...##...",
			"...##...",
			"........",
			"...##...",
		]
		_stamp(img, glyph, Vector2i(5, 4), dark)
		_stamp(img, glyph, Vector2i(4, 3), Color(1.0, 0.97, 0.88))


func _cobble(img: Image) -> void:
	# Cellules de Voronoï (répétables) : chaque « pavé » a sa teinte, joints sombres.
	var seeds: Array[Vector2] = []
	var tones: Array[float] = []
	for _i in 7:
		seeds.append(Vector2(_rng.randf() * S, _rng.randf() * S))
		tones.append(_rng.randf_range(0.42, 0.6))
	var owner_of := func(x: int, y: int) -> int:
		var best := 0
		var best_d := 1e9
		for i in seeds.size():
			var dx := absf(x - seeds[i].x)
			var dy := absf(y - seeds[i].y)
			dx = minf(dx, S - dx)
			dy = minf(dy, S - dy)
			var d := dx * dx + dy * dy
			if d < best_d:
				best_d = d
				best = i
		return best
	for y in S:
		for x in S:
			var o: int = owner_of.call(x, y)
			var edge: bool = o != owner_of.call((x + 1) % S, y) or o != owner_of.call(x, (y + 1) % S)
			var t: float = 0.27 if edge else tones[o]
			img.set_pixel(x, y, _vary(Color(t, t, t * 1.04), 0.025))


func _crate(img: Image) -> void:
	var plank := Color(0.64, 0.45, 0.24)
	var frame := Color(0.42, 0.28, 0.14)
	for y in S:
		for x in S:
			var c := _vary(plank, 0.025)
			if y % 4 == 0:
				c = Color(0.52, 0.36, 0.19)
			if x == y or x == y + 1:
				c = frame
			if x < 2 or y < 2 or x >= S - 2 or y >= S - 2:
				c = _vary(frame, 0.02)
			img.set_pixel(x, y, c)
	for c in [Vector2i(1, 1), Vector2i(14, 1), Vector2i(1, 14), Vector2i(14, 14)]:
		img.set_pixel(c.x, c.y, Color(0.8, 0.78, 0.7))


func _companion(img: Image) -> void:
	_noise(img, Color(0.78, 0.8, 0.83), 0.015)
	var edge := Color(0.45, 0.47, 0.52)
	for i in S:
		for p in [Vector2i(i, 0), Vector2i(0, i), Vector2i(i, S - 1), Vector2i(S - 1, i)]:
			img.set_pixel(p.x, p.y, edge)
	for corner in [Vector2i(1, 1), Vector2i(11, 1), Vector2i(1, 11), Vector2i(11, 11)]:
		img.fill_rect(Rect2i(corner, Vector2i(4, 4)), Color(0.6, 0.62, 0.67))
	_disc(img, Vector2i(8, 8), 4.6, Color(0.93, 0.93, 0.95))
	_stamp(img, [
		".##.##.",
		"#######",
		"#######",
		".#####.",
		"..###..",
		"...#...",
	], Vector2i(4, 5), Color(0.95, 0.42, 0.64))
