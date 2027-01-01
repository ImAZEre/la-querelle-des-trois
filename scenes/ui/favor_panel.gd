extends Control
## Les Faveurs du Roi : trois cartes, une seule à prendre. Au clic, aux touches 1 à 3
## (celles du haut du clavier, sans majuscule), ou à la croix de la manette.

const KEYS := {
	KEY_1: 0, KEY_2: 1, KEY_3: 2, KEY_KP_1: 0, KEY_KP_2: 1, KEY_KP_3: 2,
}
const PAD := {JOY_BUTTON_DPAD_LEFT: 0, JOY_BUTTON_DPAD_UP: 1, JOY_BUTTON_DPAD_RIGHT: 2}
const PAD_HINTS: Array[String] = ["croix gauche", "croix haut", "croix droite"]

var director: Node
var offer: Array = []
var _timer: Label


func setup(p_director: Node, p_offer: Array) -> void:
	director = p_director
	offer = p_offer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.05, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	center.add_child(box)
	box.add_child(UIStyle.title("Les Faveurs du Roi", 32))
	_timer = Label.new()
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_timer)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	box.add_child(row)
	for i in offer.size():
		row.add_child(_card(i))


func _card(index: int) -> Button:
	var favor: Dictionary = GameState.FAVORS[offer[index]]
	var card := Button.new()
	card.custom_minimum_size = Vector2(250, 210)
	card.focus_mode = Control.FOCUS_NONE
	card.add_theme_stylebox_override("normal", UIStyle.box(UIStyle.INK, UIStyle.GOLD_DIM, 2, 14))
	card.add_theme_stylebox_override("hover", UIStyle.box(Color(0.24, 0.18, 0.08, 0.97), UIStyle.GOLD, 3, 14))
	card.pressed.connect(_pick.bind(index))
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 16)
	col.add_theme_constant_override("separation", 12)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(col)
	col.add_child(UIStyle.title(favor["name"], 21))
	var text := Label.new()
	text.text = favor["text"]
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(text)
	var key := Label.new()
	key.text = "Touche %d" % (index + 1)
	if not Input.get_connected_joypads().is_empty():
		key.text += " ou %s" % PAD_HINTS[index]
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.add_theme_font_size_override("font_size", 14)
	key.add_theme_color_override("font_color", UIStyle.GOLD_DIM)
	col.add_child(key)
	return card


func _process(_delta: float) -> void:
	_timer.text = "Choisissez-en une, elle vous suivra jusqu'au boss (%d s)" % ceili(maxf(director.offer_left, 0.0))
	# Le menu d'Échap recapture la souris en se fermant : on la rend aux cartes.
	if not GameState.menu_open and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _input(event: InputEvent) -> void:
	if GameState.menu_open or not event.is_pressed() or event.is_echo():
		return
	var index := -1
	if event is InputEventKey:
		index = KEYS.get(event.physical_keycode, -1)
	elif event is InputEventJoypadButton:
		index = PAD.get(event.button_index, -1)
	if index >= 0:
		get_viewport().set_input_as_handled()
		_pick(index)


func _pick(index: int) -> void:
	if index < offer.size() and not GameState.menu_open:
		director.choose_favor(offer[index])


func _exit_tree() -> void:
	if MatchManager.match_active and not GameState.menu_open:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
