class_name Fx
## Effets visuels bon marché : une sphère non éclairée qui enfle et s'efface,
## et le chiffre des dégâts qui s'élève au-dessus d'un duelliste touché.

const NUMBER_LIFE := 0.9         ## durée d'affichage d'un chiffre de dégâts
const NUMBER_RISE := 1.3         ## hauteur dont il s'élève, en mètres
const NUMBER_NEAR := 10.0        ## au-delà, il grossit pour rester lisible…
const NUMBER_MAX_SCALE := 4.0    ## …jusqu'à cette limite
const NUMBER_BIG_HIT := 60.0     ## dégâts à partir desquels il est rouge vif et au plus gros

static var _sphere: SphereMesh


static func burst(parent: Node, pos: Vector3, radius: float, color: Color, duration: float = 0.35) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	if _sphere == null:
		_sphere = SphereMesh.new()
		_sphere.radius = 1.0
		_sphere.height = 2.0
		_sphere.radial_segments = 12
		_sphere.rings = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	var m := MeshInstance3D.new()
	m.mesh = _sphere
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	m.global_position = pos
	m.scale = Vector3.ONE * radius * 0.2
	var faded := color
	faded.a = 0.0
	var tween := m.create_tween().set_parallel(true)
	tween.tween_property(m, "scale", Vector3.ONE * radius, duration).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(mat, "albedo_color", faded, duration)
	tween.chain().tween_callback(m.queue_free)


## Icône d'impact et montant des dégâts, au-dessus du duelliste touché : le tout
## monte puis s'efface. Plus le coup est fort, plus c'est gros et rouge. Visible
## à travers le décor, pour qu'un coup porté derrière un mur se sache aussi.
static func damage_number(parent: Node, pos: Vector3, amount: float, icon: Texture2D) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var weight := clampf(amount / NUMBER_BIG_HIT, 0.0, 1.0)
	var color := Color(1.0, 0.93, 0.6).lerp(Color(1.0, 0.22, 0.14), weight)
	var size := 1.0 + 0.5 * weight
	var cam := parent.get_viewport().get_camera_3d()
	if cam:
		size *= clampf(cam.global_position.distance_to(pos) / NUMBER_NEAR, 1.0, NUMBER_MAX_SCALE)

	var root := Node3D.new()
	root.add_to_group("damage_numbers")
	parent.add_child(root)
	# Léger écart au hasard : deux coups rapprochés ne se recouvrent pas.
	root.global_position = pos + Vector3(randf_range(-0.4, 0.4), randf_range(0.0, 0.3), randf_range(-0.4, 0.4))

	# Icône et chiffre partagent le même point d'ancrage et se décalent en pixels :
	# ils restent côte à côte quel que soit l'angle de vue.
	var sprite := Sprite3D.new()
	sprite.texture = icon
	sprite.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	sprite.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sprite.no_depth_test = true
	sprite.render_priority = 2
	sprite.offset = Vector2(-10, 0)
	root.add_child(sprite)

	var label := Label3D.new()
	label.text = "-%d" % clampi(roundi(amount), 1, 999)
	label.font_size = 56
	label.outline_size = 14
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 3
	label.outline_render_priority = 2
	label.modulate = color
	label.outline_modulate = Color(0.12, 0.02, 0.02)
	label.offset = Vector2(4, 0)
	root.add_child(label)

	# Il surgit un peu trop gros, se cale, monte, puis s'efface.
	var sprite_px := 0.032 * size
	var label_px := 0.008 * size
	sprite.pixel_size = sprite_px * 1.5
	label.pixel_size = label_px * 1.5
	var clear := color
	clear.a = 0.0
	var fade := NUMBER_LIFE * 0.45
	var tween := root.create_tween().set_parallel(true)
	tween.tween_property(sprite, "pixel_size", sprite_px, 0.12)
	tween.tween_property(label, "pixel_size", label_px, 0.12)
	tween.tween_property(root, "position:y", root.position.y + NUMBER_RISE * size, NUMBER_LIFE) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(sprite, "modulate:a", 0.0, fade).set_delay(NUMBER_LIFE - fade)
	tween.tween_property(label, "modulate", clear, fade).set_delay(NUMBER_LIFE - fade)
	tween.tween_property(label, "outline_modulate:a", 0.0, fade).set_delay(NUMBER_LIFE - fade)
	tween.chain().tween_callback(root.queue_free)
