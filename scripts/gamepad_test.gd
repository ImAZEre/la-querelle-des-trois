extends SceneTree
## Vérifie disposition manette + réassignation séparée du clavier.
## Usage : godot --headless --path . -s res://scripts/gamepad_test.gd

var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok:
		_failures += 1


func _has_joy_button(action: String, button: int) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton and e.button_index == button:
			return true
	return false


func _has_joy_axis(action: String, axis: int, signum: float) -> bool:
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadMotion and e.axis == axis and sign(e.axis_value) == sign(signum):
			return true
	return false


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var c: Node = root.get_node("Controls")
	c.save_path = ""

	_check("aide manette affichée", not c.GAMEPAD_HELP.is_empty())
	_check("marche : stick gauche", _has_joy_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
		and _has_joy_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
		and _has_joy_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
		and _has_joy_axis("move_right", JOY_AXIS_LEFT_X, 1.0))
	_check("saut : A", _has_joy_button("jump", JOY_BUTTON_A))
	_check("paravoile : B", _has_joy_button("glide", JOY_BUTTON_B))
	_check("sprint : L3", _has_joy_button("sprint", JOY_BUTTON_LEFT_STICK))
	_check("tir : RT", _has_joy_axis("fire", JOY_AXIS_TRIGGER_RIGHT, 1.0))
	_check("usage second : LT", _has_joy_axis("alt_fire", JOY_AXIS_TRIGGER_LEFT, 1.0))
	_check("armes : LB/RB", _has_joy_button("weapon_prev", JOY_BUTTON_LEFT_SHOULDER)
		and _has_joy_button("weapon_next", JOY_BUTTON_RIGHT_SHOULDER))
	_check("point de vue : Y", _has_joy_button("toggle_view", JOY_BUTTON_Y))
	_check("menu : Start", _has_joy_button("pause", JOY_BUTTON_START))
	_check("croix : armes 1–4", _has_joy_button("weapon_1", JOY_BUTTON_DPAD_UP)
		and _has_joy_button("weapon_2", JOY_BUTTON_DPAD_RIGHT)
		and _has_joy_button("weapon_3", JOY_BUTTON_DPAD_DOWN)
		and _has_joy_button("weapon_4", JOY_BUTTON_DPAD_LEFT))
	_check("X glaive, Select pioche, R3 portails", _has_joy_button("weapon_5", JOY_BUTTON_X)
		and _has_joy_button("weapon_6", JOY_BUTTON_BACK)
		and _has_joy_button("weapon_7", JOY_BUTTON_RIGHT_STICK))

	var has_key_jump := false
	for e in InputMap.action_get_events("jump"):
		if e is InputEventKey and e.physical_keycode == KEY_SPACE:
			has_key_jump = true
	_check("clavier conservé en parallèle", has_key_jump)

	# Réassignation manette : change le pad, pas le clavier.
	var joy := InputEventJoypadButton.new()
	joy.button_index = JOY_BUTTON_X
	joy.pressed = true
	_check("réassignation manette acceptée", c.rebind_pad("jump", joy))
	_check("saut manette devenu X", c.pad_binding_text("jump") == "Manette X")
	_check("saut clavier toujours Espace", c.binding_text("jump") == "Espace")
	_check("saut InputMap : X + Espace", _has_joy_button("jump", JOY_BUTTON_X) and has_key_jump)

	# Réassignation clavier refuse la manette.
	_check("rebind clavier refuse la manette", not c.rebind("glide", joy))

	# Gâchette.
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_LEFT
	trigger.axis_value = 1.0
	_check("réassignation gâchette", c.rebind_pad("fire", trigger))
	_check("tir manette = LT", c.pad_binding_text("fire") == "Manette LT")

	c.reset_defaults()
	_check("reset : saut A", _has_joy_button("jump", JOY_BUTTON_A))

	var constants: Dictionary = (load("res://scenes/player/player.gd") as GDScript).get_script_constant_map()
	_check("sensibilité / zone morte définies", float(constants.get("PAD_LOOK_SENS", 0.0)) > 0.0
		and float(constants.get("PAD_DEADZONE", 0.0)) > 0.0)

	print("GAMEPAD OK" if _failures == 0 else "GAMEPAD FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)
