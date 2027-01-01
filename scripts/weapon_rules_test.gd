extends SceneTree
## Règles d'armes custom (ban, cadence, prérequis).
## Usage : godot --headless --path . -s res://scripts/weapon_rules_test.gd

var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok:
		_failures += 1


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var gs: Node = root.get_node("GameState")
	gs.reset_weapon_rules()

	_check("défauts : portails à 5", gs.get_streak_required("portal") == 5)
	_check("défauts : poêle libre", gs.get_streak_required("pan") == 0 and not gs.is_weapon_banned("pan"))
	_check("défauts : cadence tromblon", is_equal_approx(gs.get_weapon_cooldown("bazooka"), 1.4))
	_check("pas encore custom", not gs.rules_customized)

	gs.set_host_rules(
		["grenade", "firework"],
		{"pan": 0.2, "bazooka": 3.0},
		{"portal": 2, "insectoglave": 3},
	)
	_check("bannis", gs.is_weapon_banned("grenade") and gs.is_weapon_banned("firework"))
	_check("cadences", is_equal_approx(gs.get_weapon_cooldown("pan"), 0.2)
		and is_equal_approx(gs.get_weapon_cooldown("bazooka"), 3.0))
	_check("prérequis", gs.get_streak_required("portal") == 2 and gs.get_streak_required("insectoglave") == 3)
	_check("custom", gs.rules_customized)

	gs.ensure_player(1)
	_check("grenade bannie inaccessible", not gs.is_weapon_unlocked_for(1, "grenade"))
	_check("poêle libre", gs.is_weapon_unlocked_for(1, "pan"))
	_check("glaive scellé", not gs.is_weapon_unlocked_for(1, "insectoglave"))
	_check("portails scellés", not gs.is_weapon_unlocked_for(1, "portal"))

	gs.register_kill(1, 42)
	gs.register_kill(1, 42)
	_check("après 2 querelles : portails", gs.is_weapon_unlocked_for(1, "portal") and gs.player_stats[1]["has_portal"])
	_check("après 2 : glaive encore scellé", not gs.is_weapon_unlocked_for(1, "insectoglave"))
	gs.register_kill(1, 42)
	_check("après 3 : glaive", gs.is_weapon_unlocked_for(1, "insectoglave")
		and gs.player_stats[1]["unlocked"].has("insectoglave"))

	var payload: Dictionary = gs.rules_to_dict()
	gs.reset_weapon_rules()
	_check("reset défauts", not gs.rules_customized and gs.get_streak_required("portal") == 5)
	gs.apply_rules_dict(payload)
	_check("sync dict", gs.rules_customized and gs.is_weapon_banned("grenade")
		and is_equal_approx(gs.get_weapon_cooldown("pan"), 0.2))

	# Au moins une arme libre.
	gs.set_host_rules(gs.WEAPON_IDS.duplicate(), {}, {})
	_check("impossible de tout bannir", not gs.is_weapon_banned("pan") or gs.banned_weapons.size() < gs.WEAPON_IDS.size())

	gs.set_host_rules([], {"pan": 1.75}, {})
	_check("cadence lue pour setup d'arme", is_equal_approx(gs.get_weapon_cooldown("pan"), 1.75))

	print("WEAPON RULES OK" if _failures == 0 else "WEAPON RULES FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)
