extends Control
## « De la Disposition des Touches » : clavier et manette réassignables.
## Sert au menu principal comme au menu de pause.

signal closed

var _key_buttons: Dictionary = {}  # action -> Button
var _pad_buttons: Dictionary = {}  # action -> Button (si réassignable)
var _listening: String = ""
var _listening_pad: bool = false
var _hint: Label
var _keys_down: Dictionary = {}  ## touches dont on a bien reçu l'appui

const HINT := "Cliquez Clavier ou Manette, puis pressez la touche / le bouton désiré. Échap pour y renoncer.\nLe stick gauche (marche) et le stick droit (visée) restent fixes."
const HINT_UNKNOWN := "Cette entrée n'est pas reconnue : choisissez-en une autre."
const HINT_SWALLOWED := "Votre système garde cette touche pour lui (%s) : le jeu n'en reçoit pas l'appui. Choisissez-en une autre, ou libérez-la dans les réglages du clavier."
const HINT_PAD_MOVE := "La marche à la manette reste sur le stick gauche."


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
	panel.custom_minimum_size = Vector2(780, 640)
	center.add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	vbox.add_child(UIStyle.title("De la Disposition des Touches", 26))
	var hint := Label.new()
	_hint = hint
	hint.text = HINT
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 14)
	vbox.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)

	var h_cmd := Label.new()
	h_cmd.text = "Commande"
	h_cmd.add_theme_color_override("font_color", UIStyle.GOLD)
	grid.add_child(h_cmd)
	var h_key := Label.new()
	h_key.text = "Clavier / souris"
	h_key.add_theme_color_override("font_color", UIStyle.GOLD)
	grid.add_child(h_key)
	var h_pad := Label.new()
	h_pad.text = "Manette"
	h_pad.add_theme_color_override("font_color", UIStyle.GOLD)
	grid.add_child(h_pad)

	for entry in Controls.ACTIONS:
		var action: String = entry[0]
		var label := Label.new()
		label.text = entry[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(label)

		var key_btn := UIStyle.button("", 32)
		key_btn.custom_minimum_size = Vector2(170, 32)
		key_btn.pressed.connect(_listen.bind(action, false))
		grid.add_child(key_btn)
		_key_buttons[action] = key_btn

		if Controls.pad_bindings.has(action):
			var pad_btn := UIStyle.button("", 32)
			pad_btn.custom_minimum_size = Vector2(170, 32)
			pad_btn.pressed.connect(_listen.bind(action, true))
			grid.add_child(pad_btn)
			_pad_buttons[action] = pad_btn
		else:
			var fixed := Label.new()
			fixed.text = "LT, Orbe en main" if action == "mine" else "Stick G (fixe)"
			fixed.add_theme_font_size_override("font_size", 13)
			fixed.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
			grid.add_child(fixed)

	var note := Label.new()
	note.text = "La molette change aussi d'arme ; Échap ouvre le menu. Stick droit = viser."
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color(0.6, 0.55, 0.45))
	vbox.add_child(note)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	vbox.add_child(row)
	var reset := UIStyle.button("Rétablir l'usage ordinaire")
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(func() -> void:
		_listening = ""
		_listening_pad = false
		Controls.reset_defaults())
	row.add_child(reset)
	var close := UIStyle.button("Voilà qui est bien")
	close.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	close.pressed.connect(close_panel)
	row.add_child(close)

	Controls.bindings_changed.connect(_refresh)
	_refresh()


func close_panel() -> void:
	_listening = ""
	_listening_pad = false
	closed.emit()
	queue_free()


func _listen(action: String, pad: bool) -> void:
	_listening = action
	_listening_pad = pad
	_hint.text = HINT
	_refresh()


func _refresh() -> void:
	for action in _key_buttons:
		var button: Button = _key_buttons[action]
		if action == _listening and not _listening_pad:
			button.text = "Pressez…"
		else:
			button.text = Controls.binding_text(action)
	for action in _pad_buttons:
		var button: Button = _pad_buttons[action]
		if action == _listening and _listening_pad:
			button.text = "Pressez…"
		else:
			button.text = Controls.pad_binding_text(action)


func _input(event: InputEvent) -> void:
	var key_down: bool = event is InputEventKey and event.pressed and not event.echo
	if event is InputEventKey:
		var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if event.pressed:
			_keys_down[code] = true
		elif not _keys_down.erase(code) and not _listening.is_empty() and not _listening_pad:
			get_viewport().set_input_as_handled()
			_hint.text = HINT_SWALLOWED % Controls.key_name(code)
			return
	if _listening.is_empty():
		if key_down and event.physical_keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close_panel()
		return

	if key_down and event.physical_keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_listening = ""
		_listening_pad = false
		_hint.text = HINT
		_refresh()
		return

	if _listening_pad:
		if event is InputEventJoypadButton and event.pressed:
			get_viewport().set_input_as_handled()
			var action := _listening
			_listening = ""
			_listening_pad = false
			if not Controls.rebind_pad(action, event):
				_hint.text = HINT_UNKNOWN
			_refresh()
		elif event is InputEventJoypadMotion and absf(event.axis_value) >= Controls.AXIS_REBIND_THRESHOLD:
			get_viewport().set_input_as_handled()
			var action := _listening
			_listening = ""
			_listening_pad = false
			if not Controls.rebind_pad(action, event):
				_hint.text = HINT_UNKNOWN if event.axis in [
					JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y
				] else HINT_UNKNOWN
				if event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
					_hint.text = HINT_PAD_MOVE
			_refresh()
		return

	if key_down:
		get_viewport().set_input_as_handled()
		var action := _listening
		_listening = ""
		if not Controls.rebind(action, event):
			_hint.text = HINT_UNKNOWN
		_refresh()
	elif event is InputEventMouseButton and event.pressed:
		get_viewport().set_input_as_handled()
		var action := _listening
		_listening = ""
		Controls.rebind(action, event)
		_refresh()
	elif event is InputEventJoypadButton and event.pressed:
		# En mode clavier : on oriente vers la colonne Manette.
		get_viewport().set_input_as_handled()
		_hint.text = "Pour la manette, cliquez la colonne Manette de la commande."
