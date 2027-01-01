class_name UIStyle
## Habillage commun des menus : or sur fond sombre, police à empattements.

const GOLD := Color(0.92, 0.82, 0.52)
const GOLD_DIM := Color(0.72, 0.58, 0.28)
const INK := Color(0.08, 0.06, 0.05, 0.94)
const PARCHMENT := Color(0.85, 0.78, 0.62)


static func box(bg: Color, border: Color, width: int = 2, margin: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(width)
	sb.set_corner_radius_all(3)
	sb.set_content_margin_all(margin)
	return sb


static func panel_box() -> StyleBoxFlat:
	return box(INK, GOLD_DIM, 2, 24)


static func build_theme() -> Theme:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"EB Garamond", "Garamond", "Cormorant Garamond", "Georgia",
		"Liberation Serif", "DejaVu Serif", "Times New Roman", "serif",
	])
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 17

	theme.set_stylebox("normal", "Button", box(Color(0.14, 0.11, 0.09), GOLD_DIM, 1))
	theme.set_stylebox("hover", "Button", box(Color(0.24, 0.19, 0.12), GOLD, 1))
	theme.set_stylebox("pressed", "Button", box(Color(0.32, 0.25, 0.13), GOLD, 2))
	theme.set_stylebox("disabled", "Button", box(Color(0.1, 0.09, 0.08), Color(0.3, 0.26, 0.2), 1))
	theme.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme.set_color("font_color", "Button", PARCHMENT)
	theme.set_color("font_hover_color", "Button", GOLD)
	theme.set_color("font_pressed_color", "Button", Color(1.0, 0.93, 0.7))
	theme.set_color("font_disabled_color", "Button", Color(0.45, 0.4, 0.33))

	theme.set_color("font_color", "Label", PARCHMENT)
	theme.set_stylebox("normal", "LineEdit", box(Color(0.05, 0.04, 0.035), GOLD_DIM, 1, 8))
	theme.set_stylebox("focus", "LineEdit", box(Color(0.07, 0.055, 0.04), GOLD, 1, 8))
	theme.set_color("font_color", "LineEdit", Color(0.95, 0.9, 0.78))
	theme.set_stylebox("panel", "ItemList", box(Color(0.05, 0.04, 0.035), GOLD_DIM, 1, 8))
	theme.set_color("font_color", "ItemList", PARCHMENT)
	theme.set_stylebox("panel", "PanelContainer", panel_box())
	return theme


static func title(text: String, size: int = 28) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", GOLD)
	l.add_theme_font_size_override("font_size", size)
	return l


static func button(text: String, min_height: int = 40) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_height)
	return b


## Liste déroulante précédée de son intitulé ; chaque entrée porte son identifiant.
static func choice(parent: Control, text: String, options: Dictionary) -> OptionButton:
	var lab := Label.new()
	lab.text = text
	lab.add_theme_color_override("font_color", GOLD)
	parent.add_child(lab)
	var pick := OptionButton.new()
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.fit_to_longest_item = false
	pick.clip_text = true
	for id in options:
		pick.add_item(options[id])
		pick.set_item_metadata(pick.item_count - 1, id)
	parent.add_child(pick)
	return pick


static func select(pick: OptionButton, id: String) -> void:
	for i in pick.item_count:
		if pick.get_item_metadata(i) == id:
			pick.select(i)
