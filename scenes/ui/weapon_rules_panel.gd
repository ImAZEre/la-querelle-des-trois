extends Control
## Config du Salon : mode de jeu, carte, puis armes (bannissement, cadence, série requise).
## Réservé à l'hôte du Salon ; les défauts restent ceux de la Querelle ordinaire.

signal closed

var _ban: Dictionary = {}  # id -> CheckButton
var _cd: Dictionary = {}  # id -> SpinBox
var _streak: Dictionary = {}  # id -> SpinBox
var _hint: Label
var _mode: OptionButton
var _map: OptionButton


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.02, 0.02, 0.8)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(760, 560)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	vbox.add_child(UIStyle.title("Configuration du Salon", 26))
	var choices := HBoxContainer.new()
	choices.add_theme_constant_override("separation", 12)
	vbox.add_child(choices)
	_mode = UIStyle.choice(choices, "Mode", GameState.MODES)
	_map = UIStyle.choice(choices, "Carte", GameState.MAPS)
	_mode.item_selected.connect(func(_i: int): _refresh_choices())

	_hint = Label.new()
	_hint.text = "Bannissez une arme, changez sa cadence, ou exigez une série de querelles pour la débloquer. Les valeurs actuelles sont celles de la Querelle ordinaire."
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.add_theme_font_size_override("font_size", 13)
	vbox.add_child(_hint)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)
	_add_header(header, "Arme", 220)
	header.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_header(header, "Bannie", 70)
	_add_header(header, "Cadence (s)", 130)
	_add_header(header, "Série requise", 130)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	for id in GameState.WEAPON_IDS:
		list.add_child(_make_row(id))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	vbox.add_child(row)
	var reset := UIStyle.button("Rétablir l'usage ordinaire")
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(_reset_fields)
	row.add_child(reset)
	var apply := UIStyle.button("Appliquer au Salon")
	apply.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	apply.pressed.connect(_apply)
	row.add_child(apply)
	var close := UIStyle.button("Fermer")
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(_close)
	row.add_child(close)

	_load_from_game_state()


## L'Expédition a ses propres décors, et se passe de séries.
func _refresh_choices() -> void:
	var coop: bool = _mode.get_selected_metadata() == "coop"
	_map.disabled = coop
	for id in _streak:
		_streak[id].editable = not coop and not _ban[id].button_pressed


func _add_header(parent: HBoxContainer, text: String, width: float) -> void:
	var lab := Label.new()
	lab.text = text
	lab.custom_minimum_size = Vector2(width, 0)
	lab.add_theme_color_override("font_color", UIStyle.GOLD)
	lab.add_theme_font_size_override("font_size", 13)
	parent.add_child(lab)


func _make_row(id: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)

	var name_lab := Label.new()
	name_lab.text = GameState.WEAPON_NAMES.get(id, id)
	name_lab.custom_minimum_size = Vector2(220, 0)
	name_lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_lab)

	var ban := CheckButton.new()
	ban.custom_minimum_size = Vector2(70, 0)
	ban.toggled.connect(_on_ban_toggled.bind(id))
	row.add_child(ban)
	_ban[id] = ban

	var cd := SpinBox.new()
	cd.min_value = 0.05
	cd.max_value = 30.0
	cd.step = 0.05
	cd.custom_minimum_size = Vector2(130, 0)
	cd.prefix = ""
	cd.suffix = " s"
	row.add_child(cd)
	_cd[id] = cd

	var streak := SpinBox.new()
	streak.min_value = 0
	streak.max_value = 50
	streak.step = 1
	streak.rounded = true
	streak.custom_minimum_size = Vector2(130, 0)
	streak.suffix = " querelles"
	row.add_child(streak)
	_streak[id] = streak

	return row


func _on_ban_toggled(pressed: bool, id: String) -> void:
	_cd[id].editable = not pressed
	_refresh_choices()


func _load_from_game_state() -> void:
	for id in GameState.WEAPON_IDS:
		var banned: bool = GameState.banned_weapons.has(id)
		_ban[id].set_pressed_no_signal(banned)
		_cd[id].value = GameState.get_weapon_cooldown(id)
		_streak[id].value = GameState.get_streak_required(id)
		_cd[id].editable = not banned
	UIStyle.select(_mode, GameState.match_mode)
	UIStyle.select(_map, GameState.map_id)
	_refresh_choices()


func _reset_fields() -> void:
	for id in GameState.WEAPON_IDS:
		_ban[id].set_pressed_no_signal(false)
		_cd[id].value = float(GameState.DEFAULT_COOLDOWNS[id])
		_streak[id].value = int(GameState.DEFAULT_STREAK_REQUIRED[id])
		_cd[id].editable = true
	UIStyle.select(_mode, "ffa")
	UIStyle.select(_map, "voxel")
	_refresh_choices()
	_hint.text = "Usage ordinaire rétabli dans le formulaire — Appuyez sur Appliquer pour l'imposer au Salon."


func _apply() -> void:
	var banned: Array = []
	var cooldowns := {}
	var streak := {}
	for id in GameState.WEAPON_IDS:
		if _ban[id].button_pressed:
			banned.append(id)
		cooldowns[id] = float(_cd[id].value)
		streak[id] = int(_streak[id].value)
	if banned.size() >= GameState.WEAPON_IDS.size():
		_hint.text = "Il faut laisser au moins une arme libre."
		return
	GameState.set_host_rules(banned, cooldowns, streak)
	GameState.set_host_match(_mode.get_selected_metadata(), _map.get_selected_metadata())
	NetworkManager.push_weapon_rules()
	_hint.text = "Appliqué au Salon : %s%s." % [GameState.match_label(), ", arsenal personnalisé" if GameState.rules_customized else ""]


func _close() -> void:
	closed.emit()
	queue_free()
