extends SceneTree
## Vérifie les règles ajoutées : dégâts de chute (et leurs dispenses), bordure du
## monde, grenade, étiquette de nom, réapparition dans la bordure.
## Usage : godot --headless --path . -s res://scripts/rules_test.gd

const OPEN := Vector3(45.0, 0.1, 45.0)  ## parcelle d'angle, toujours dégagée

var _failures: int = 0
var _player: CharacterBody3D


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok:
		_failures += 1


## Remet le duelliste sur pied, en pleine santé, à l'endroit voulu.
func _reset(pos: Vector3) -> void:
	_player.server_heal(1000.0)
	_player.velocity = Vector3.ZERO
	_player.global_position = pos
	await create_timer(0.4).timeout


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var net: Node = root.get_node("NetworkManager")
	var gs: Node = root.get_node("GameState")
	var mm: Node = root.get_node("MatchManager")
	gs.local_player_name = "Hôte"
	if net.host_game(7955) != OK:
		printerr("RULES FAIL hôte")
		quit(1)
		return
	net.request_start_match()
	await create_timer(2.8).timeout

	var world: Node = root.get_node_or_null("GameWorld")
	var players: Array = get_nodes_in_group("players")
	if world == null or players.size() != 1:
		printerr("RULES FAIL scène")
		quit(1)
		return
	_player = players[0]
	var arena: Node = world.get_node("ArenaGenerator")
	var border: Node = world.get_node("WorldBorder")
	var full: float = arena.half_extent()

	# --- Arène ---------------------------------------------------------------
	_check("arène agrandie", full > 50.0 and arena.blocks.size() > 80, "demi-côté=%.1f m blocs=%d" % [full, arena.blocks.size()])
	var spawn_clear := true
	for sp in get_nodes_in_group("spawn_points"):
		if arena.column_height(roundi(sp.position.x / 3.0), roundi(sp.position.z / 3.0)) != 0:
			spawn_clear = false
	_check("points d'apparition dégagés", spawn_clear and get_nodes_in_group("spawn_points").size() == 8)

	# --- Chute ---------------------------------------------------------------
	await _reset(OPEN)
	_player.global_position = OPEN + Vector3.UP * 20.0
	await create_timer(2.2).timeout
	_check("chute de 20 m : (20 - 9) × 4 = 44 points", absf(_player.health - 56.0) < 3.0, "santé=%.1f" % _player.health)

	await _reset(OPEN)
	_player.global_position = OPEN + Vector3.UP * 8.9
	await create_timer(1.6).timeout
	_check("chute de 3 blocs : indemne", is_equal_approx(_player.health, 100.0), "santé=%.1f" % _player.health)

	await _reset(OPEN)
	_player.global_position = OPEN + Vector3.UP * 12.0
	await create_timer(1.8).timeout
	_check("chute de 4 blocs : 12 points", absf(_player.health - 88.0) < 3.0, "santé=%.1f" % _player.health)

	await _reset(OPEN)
	_player.launch_up(30.0)
	await create_timer(0.3).timeout
	var rose: bool = _player.global_position.y > 4.0
	await create_timer(3.0).timeout
	_check("envol à la fusée : indemne", rose and _player.is_on_floor() and is_equal_approx(_player.health, 100.0), "santé=%.1f" % _player.health)

	await _reset(OPEN)
	_player.global_position = OPEN + Vector3.UP * 20.0
	await create_timer(1.8).timeout
	_check("la dispense de la fusée cesse à l'atterrissage", _player.health < 60.0, "santé=%.1f" % _player.health)

	await _reset(OPEN)
	_player.global_position = OPEN + Vector3.UP * 18.0
	Input.action_press("glide")
	await create_timer(4.5).timeout
	var glide_y: float = _player.global_position.y
	Input.action_release("glide")
	await create_timer(1.6).timeout
	_check("paravoile puis lâcher à moins de 3 blocs : indemne",
		glide_y > 2.0 and glide_y < 9.0 and _player.is_on_floor() and is_equal_approx(_player.health, 100.0),
		"lâché à %.1f m, santé=%.1f" % [glide_y, _player.health])

	# --- Étiquette de nom ----------------------------------------------------
	var label: Label3D = _player.get_node("NameLabel")
	_player.third_person = true
	await create_timer(0.8).timeout
	var tag_third := label.visible and label.text == "Hôte"
	_player.third_person = false
	await create_timer(0.8).timeout
	_check("étiquette : visible à la 3e personne, cachée à la 1re", tag_third and not label.visible, "texte=%s" % label.text)

	# --- Grenade -------------------------------------------------------------
	var grenade: GDScript = load("res://scripts/weapons/weapon_grenade.gd")
	_check("grenade : 135 points (3 × 45)", is_equal_approx(grenade.DAMAGE, 135.0))
	await _reset(OPEN)
	var deaths_before: int = gs.player_stats[1]["deaths"]
	world.spawn_projectile("grenade", OPEN + Vector3(1.0, 0.5, 0.0), Vector3.ZERO,
		{"damage": grenade.DAMAGE, "radius": grenade.RADIUS, "fuse": 0.3, "bounce": true}, 0)
	await create_timer(0.8).timeout
	_check("grenade à bout portant : trépas", _player.dead and gs.player_stats[1]["deaths"] == deaths_before + 1)
	await create_timer(gs.RESPAWN_DELAY + 0.5).timeout
	_check("réapparition", not _player.dead and is_equal_approx(_player.health, 100.0))

	# --- Bordure du monde ----------------------------------------------------
	_check("bordure : pleine jusqu'à 3 min", is_equal_approx(border.half_at(300.0), full) and is_equal_approx(border.half_at(120.0), full))
	_check("bordure : -1 bloc à 3 min 20", is_equal_approx(border.half_at(100.0), full - 3.0))
	_check("bordure : -3 blocs à 4 min", is_equal_approx(border.half_at(60.0), full - 9.0))
	_check("bordure : -6 blocs en fin de round", is_equal_approx(border.half_at(0.0), full - 18.0))

	await _reset(OPEN)
	_check("avant 3 min : nul dégât au bord", not border.is_outside(_player.global_position) and is_equal_approx(_player.health, 100.0))
	mm.time_left = 40.0  # 4 min 20 : la bordure a reculé de 4 blocs (43,5 m), le coin (45 m) est dehors
	await create_timer(1.3).timeout
	_check("hors bordure : la santé décline", border.is_outside(_player.global_position) and _player.health < 100.0 and _player.health > 70.0,
		"bordure=%.1f m santé=%.1f" % [border.current_half(), _player.health])
	_check("bordure affichée resserrée", border.half < full - 1.0, "affichée=%.1f m" % border.half)

	_player.server_respawn()
	await create_timer(0.3).timeout
	var pos: Vector3 = _player.global_position
	_check("réapparition à l'intérieur de la bordure", maxf(absf(pos.x), absf(pos.z)) < border.current_half() - 2.0, "position=%s" % pos)
	var health_in: float = _player.health
	await create_timer(1.2).timeout
	_check("dans la bordure : indemne", is_equal_approx(_player.health, health_in))

	# --- Crédit du trépas ----------------------------------------------------
	_player.server_knock(Vector3.ZERO, 42)  # un adversaire (fictif) vient de le projeter
	_player.server_hazard_damage(1000.0)
	await create_timer(0.2).timeout
	_check("chute après un coup : trépas crédité à l'agresseur", _player.dead and gs.player_stats.get(42, {}).get("kills", 0) == 1)

	print("RULES OK" if _failures == 0 else "RULES FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)
