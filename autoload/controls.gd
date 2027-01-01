extends Node
## Disposition des touches : valeurs par défaut, réassignation et sauvegarde.
## Les touches clavier sont « physiques » : ZQSD sur AZERTY = WASD sur QWERTY.
## Clavier et manette sont réassignables séparément ; les deux restent actifs ensemble.
## Le stick gauche (marche) et le stick droit (visée) restent fixes.

signal bindings_changed

## Fichier de sauvegarde ; vide = ne rien écrire (tests).
var save_path: String = "user://controles.cfg"

## Actions réassignables, dans l'ordre d'affichage : [action, libellé].
const ACTIONS := [
	["move_forward", "S'avancer"],
	["move_back", "Battre en retraite"],
	["move_left", "Obliquer à senestre"],
	["move_right", "Obliquer à dextre"],
	["jump", "Bondir"],
	["sprint", "Presser le pas"],
	["glide", "Déployer la Paravoile"],
	["fire", "Faire usage de l'arme"],
	["alt_fire", "Usage second de l'arme"],
	["mine", "Poser une mine (Orbe en main)"],
	["toggle_view", "Changer de point de vue"],
	["weapon_next", "Arme suivante"],
	["weapon_prev", "Arme précédente"],
	["weapon_1", "La Poêle à frire"],
	["weapon_2", "Le Tromblon Explosif"],
	["weapon_3", "L'Orbe à Retardement"],
	["weapon_4", "Le Fusée-Festin"],
	["weapon_5", "L'Insectoglaive"],
	["weapon_6", "La Pioche des Architectes"],
	["weapon_7", "Le Fusil à Portails"],
]

## Assignation clavier / souris par défaut : {"type": "key" | "mouse", "code": int}.
const DEFAULTS := {
	"move_forward": {"type": "key", "code": KEY_W},
	"move_back": {"type": "key", "code": KEY_S},
	"move_left": {"type": "key", "code": KEY_A},
	"move_right": {"type": "key", "code": KEY_D},
	"jump": {"type": "key", "code": KEY_SPACE},
	"sprint": {"type": "key", "code": KEY_CTRL},
	"glide": {"type": "key", "code": KEY_SHIFT},
	"fire": {"type": "mouse", "code": MOUSE_BUTTON_LEFT},
	"alt_fire": {"type": "mouse", "code": MOUSE_BUTTON_RIGHT},
	"mine": {"type": "key", "code": KEY_Z},  # touche physique : « W » sur AZERTY
	"toggle_view": {"type": "key", "code": KEY_ALT},
	"weapon_next": {"type": "key", "code": KEY_E},
	"weapon_prev": {"type": "key", "code": KEY_Q},
	"weapon_1": {"type": "key", "code": KEY_1},
	"weapon_2": {"type": "key", "code": KEY_2},
	"weapon_3": {"type": "key", "code": KEY_3},
	"weapon_4": {"type": "key", "code": KEY_4},
	"weapon_5": {"type": "key", "code": KEY_5},
	"weapon_6": {"type": "key", "code": KEY_6},
	"weapon_7": {"type": "key", "code": KEY_7},
}

## Assignation manette par défaut (boutons / gâchettes). Marche = stick G (fixe).
const DEFAULT_PAD := {
	"jump": {"type": "joy_button", "code": JOY_BUTTON_A},
	"sprint": {"type": "joy_button", "code": JOY_BUTTON_LEFT_STICK},
	"glide": {"type": "joy_button", "code": JOY_BUTTON_B},
	"fire": {"type": "joy_axis", "code": JOY_AXIS_TRIGGER_RIGHT, "value": 1.0},
	"alt_fire": {"type": "joy_axis", "code": JOY_AXIS_TRIGGER_LEFT, "value": 1.0},
	"toggle_view": {"type": "joy_button", "code": JOY_BUTTON_Y},
	"weapon_next": {"type": "joy_button", "code": JOY_BUTTON_RIGHT_SHOULDER},
	"weapon_prev": {"type": "joy_button", "code": JOY_BUTTON_LEFT_SHOULDER},
	"weapon_1": {"type": "joy_button", "code": JOY_BUTTON_DPAD_UP},
	"weapon_2": {"type": "joy_button", "code": JOY_BUTTON_DPAD_RIGHT},
	"weapon_3": {"type": "joy_button", "code": JOY_BUTTON_DPAD_DOWN},
	"weapon_4": {"type": "joy_button", "code": JOY_BUTTON_DPAD_LEFT},
	"weapon_5": {"type": "joy_button", "code": JOY_BUTTON_X},
	"weapon_6": {"type": "joy_button", "code": JOY_BUTTON_BACK},
	"weapon_7": {"type": "joy_button", "code": JOY_BUTTON_RIGHT_STICK},
	"pause": {"type": "joy_button", "code": JOY_BUTTON_START},
}

## Toujours actifs : molette, Échap, stick gauche pour marcher.
const FIXED := {
	"weapon_next": [{"type": "mouse", "code": MOUSE_BUTTON_WHEEL_DOWN}],
	"weapon_prev": [{"type": "mouse", "code": MOUSE_BUTTON_WHEEL_UP}],
	"pause": [{"type": "key", "code": KEY_ESCAPE}],
	"move_left": [{"type": "joy_axis", "code": JOY_AXIS_LEFT_X, "value": -1.0}],
	"move_right": [{"type": "joy_axis", "code": JOY_AXIS_LEFT_X, "value": 1.0}],
	"move_forward": [{"type": "joy_axis", "code": JOY_AXIS_LEFT_Y, "value": -1.0}],
	"move_back": [{"type": "joy_axis", "code": JOY_AXIS_LEFT_Y, "value": 1.0}],
}

## Libellé d'aide (les boutons se reconfigurent dans le panneau).
const GAMEPAD_HELP := "Manette : stick G marcher · stick D viser (fixes). Boutons et gâchettes : cliquez la colonne Manette pour les réassigner. Start ouvre le menu par défaut."

## Seuil pour accepter une gâchette / un axe lors de la réassignation.
const AXIS_REBIND_THRESHOLD := 0.55

var bindings: Dictionary = {}
var pad_bindings: Dictionary = {}


func _ready() -> void:
	get_tree().root.theme = UIStyle.build_theme()
	bindings = DEFAULTS.duplicate(true)
	pad_bindings = DEFAULT_PAD.duplicate(true)
	_load()
	_apply()


func binding_text(action: String) -> String:
	var b: Dictionary = bindings.get(action, {})
	if b.is_empty():
		return "—"
	return _binding_label(b)


func pad_binding_text(action: String) -> String:
	var b: Dictionary = pad_bindings.get(action, {})
	if b.is_empty():
		return "—"
	return _binding_label(b)


func _binding_label(b: Dictionary) -> String:
	var code: int = int(b["code"])
	match str(b["type"]):
		"mouse":
			match code:
				MOUSE_BUTTON_LEFT:
					return "Clic gauche"
				MOUSE_BUTTON_RIGHT:
					return "Clic droit"
				MOUSE_BUTTON_MIDDLE:
					return "Clic molette"
				MOUSE_BUTTON_WHEEL_UP:
					return "Molette haut"
				MOUSE_BUTTON_WHEEL_DOWN:
					return "Molette bas"
			return "Souris %d" % code
		"joy_button":
			return joy_button_name(code)
		"joy_axis":
			return joy_axis_name(code, float(b.get("value", 1.0)))
		_:
			return key_name(code)


## Nom affiché d'une touche (code physique).
func key_name(code: int) -> String:
	match code:
		KEY_SPACE:
			return "Espace"
		KEY_SHIFT:
			return "Maj"
		KEY_CTRL:
			return "Ctrl"
		KEY_ALT:
			return "Alt"
		KEY_CAPSLOCK:
			return "Verr Maj"
		KEY_TAB:
			return "Tab"
		KEY_ENTER:
			return "Entrée"
	# Lettres : on affiche ce qui est gravé sur la touche (KEY_Z physique = « W » en AZERTY).
	var shown := code
	if code >= KEY_A and code <= KEY_Z and DisplayServer.get_name() != "headless":
		var local := int(DisplayServer.keyboard_get_keycode_from_physical(code as Key))
		if local != KEY_NONE:
			shown = local
	var text := OS.get_keycode_string(shown as Key)
	return text if not text.is_empty() else "Touche %d" % code


func joy_button_name(code: int) -> String:
	match code:
		JOY_BUTTON_A:
			return "Manette A"
		JOY_BUTTON_B:
			return "Manette B"
		JOY_BUTTON_X:
			return "Manette X"
		JOY_BUTTON_Y:
			return "Manette Y"
		JOY_BUTTON_LEFT_SHOULDER:
			return "Manette LB"
		JOY_BUTTON_RIGHT_SHOULDER:
			return "Manette RB"
		JOY_BUTTON_LEFT_STICK:
			return "Manette L3"
		JOY_BUTTON_RIGHT_STICK:
			return "Manette R3"
		JOY_BUTTON_START:
			return "Manette Start"
		JOY_BUTTON_BACK:
			return "Manette Select"
		JOY_BUTTON_DPAD_UP:
			return "Croix haut"
		JOY_BUTTON_DPAD_DOWN:
			return "Croix bas"
		JOY_BUTTON_DPAD_LEFT:
			return "Croix gauche"
		JOY_BUTTON_DPAD_RIGHT:
			return "Croix droite"
	return "Manette bouton %d" % code


func joy_axis_name(axis: int, value: float) -> String:
	var side := " +" if value >= 0.0 else " −"
	match axis:
		JOY_AXIS_LEFT_X:
			return "Stick G horizontal" + side
		JOY_AXIS_LEFT_Y:
			return "Stick G vertical" + side
		JOY_AXIS_RIGHT_X:
			return "Stick D horizontal" + side
		JOY_AXIS_RIGHT_Y:
			return "Stick D vertical" + side
		JOY_AXIS_TRIGGER_LEFT:
			return "Manette LT"
		JOY_AXIS_TRIGGER_RIGHT:
			return "Manette RT"
	return "Axe %d%s" % [axis, side]


## Assigne l'évènement clavier/souris. Échange si déjà pris. Refuse la manette.
func rebind(action: String, event: InputEvent) -> bool:
	var nb := _binding_from_keyboard_event(event)
	if nb.is_empty() or not bindings.has(action):
		return false
	var old: Dictionary = bindings[action]
	for other in bindings:
		if other != action and _bindings_equal(bindings[other], nb):
			bindings[other] = old
	bindings[action] = nb
	_apply()
	_save()
	bindings_changed.emit()
	return true


## Assigne un bouton / une gâchette manette. Échange si déjà pris.
func rebind_pad(action: String, event: InputEvent) -> bool:
	var nb := _binding_from_pad_event(event)
	if nb.is_empty() or not pad_bindings.has(action):
		return false
	var old: Dictionary = pad_bindings[action]
	for other in pad_bindings:
		if other != action and _bindings_equal(pad_bindings[other], nb):
			pad_bindings[other] = old
	pad_bindings[action] = nb
	_apply()
	_save()
	bindings_changed.emit()
	return true


func reset_defaults() -> void:
	bindings = DEFAULTS.duplicate(true)
	pad_bindings = DEFAULT_PAD.duplicate(true)
	_apply()
	_save()
	bindings_changed.emit()


func _bindings_equal(a: Dictionary, b: Dictionary) -> bool:
	if str(a.get("type", "")) != str(b.get("type", "")):
		return false
	if int(a.get("code", -1)) != int(b.get("code", -2)):
		return false
	if str(a.get("type", "")) == "joy_axis":
		return sign(float(a.get("value", 1.0))) == sign(float(b.get("value", 1.0)))
	return true


func _binding_from_keyboard_event(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		var code: int = event.physical_keycode
		if code == KEY_NONE:
			code = event.keycode
		if code == KEY_NONE:
			return {}
		return {"type": "key", "code": code}
	if event is InputEventMouseButton:
		return {"type": "mouse", "code": event.button_index}
	return {}


func _binding_from_pad_event(event: InputEvent) -> Dictionary:
	if event is InputEventJoypadButton and event.pressed:
		return {"type": "joy_button", "code": event.button_index}
	if event is InputEventJoypadMotion:
		var axis: int = event.axis
		# Sticks de marche / visée : on ne les assigne pas aux commandes.
		if axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
			return {}
		if absf(event.axis_value) < AXIS_REBIND_THRESHOLD:
			return {}
		return {"type": "joy_axis", "code": axis, "value": 1.0 if event.axis_value >= 0.0 else -1.0}
	return {}


func _event_from_binding(b: Dictionary) -> InputEvent:
	match str(b["type"]):
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = b["code"]
			return m
		"joy_button":
			var jb := InputEventJoypadButton.new()
			jb.button_index = b["code"]
			return jb
		"joy_axis":
			var ja := InputEventJoypadMotion.new()
			ja.axis = b["code"]
			ja.axis_value = float(b.get("value", 1.0))
			return ja
		_:
			var k := InputEventKey.new()
			k.physical_keycode = b["code"]
			return k


func _apply() -> void:
	var all_actions: Array = []
	for a in bindings:
		all_actions.append(a)
	for a in pad_bindings:
		if not all_actions.has(a):
			all_actions.append(a)
	for a in FIXED:
		if not all_actions.has(a):
			all_actions.append(a)
	for action in all_actions:
		# Zone morte un peu plus large pour les sticks (moins de dérive au centre).
		var deadzone := 0.25 if str(action).begins_with("move_") else 0.2
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
			InputMap.action_set_deadzone(action, deadzone)
		else:
			InputMap.add_action(action, deadzone)
		if bindings.has(action):
			InputMap.action_add_event(action, _event_from_binding(bindings[action]))
		if pad_bindings.has(action):
			InputMap.action_add_event(action, _event_from_binding(pad_bindings[action]))
		for b in FIXED.get(action, []):
			InputMap.action_add_event(action, _event_from_binding(b))


func _encode_binding(b: Dictionary) -> String:
	if str(b.get("type", "")) == "joy_axis":
		return "%s:%d:%s" % [b["type"], int(b["code"]), str(float(b.get("value", 1.0)))]
	return "%s:%d" % [b["type"], int(b["code"])]


func _decode_binding(raw: String, allowed: Array) -> Dictionary:
	var parts := raw.split(":")
	if parts.size() < 2 or not parts[1].is_valid_int():
		return {}
	var kind := parts[0]
	if not allowed.has(kind):
		return {}
	var out := {"type": kind, "code": parts[1].to_int()}
	if kind == "joy_axis":
		var value := 1.0
		if parts.size() >= 3 and parts[2].is_valid_float():
			value = parts[2].to_float()
		out["value"] = 1.0 if value >= 0.0 else -1.0
	return out


func _save() -> void:
	var cfg := ConfigFile.new()
	for action in bindings:
		cfg.set_value("touches", action, _encode_binding(bindings[action]))
	for action in pad_bindings:
		cfg.set_value("manette", action, _encode_binding(pad_bindings[action]))
	if not save_path.is_empty():
		cfg.save(save_path)


func _load() -> void:
	var cfg := ConfigFile.new()
	if save_path.is_empty() or cfg.load(save_path) != OK:
		return
	for action in bindings:
		var decoded := _decode_binding(str(cfg.get_value("touches", action, "")), ["key", "mouse"])
		if not decoded.is_empty():
			bindings[action] = decoded
	for action in pad_bindings:
		var decoded := _decode_binding(str(cfg.get_value("manette", action, "")), ["joy_button", "joy_axis"])
		if not decoded.is_empty():
			pad_bindings[action] = decoded
