extends SceneTree
## La Couronne du Roi, puis les effets des Faveurs.
## Usage : godot --headless --path . -s res://scripts/v16_test.gd

var _failed := false
var _gs: Node
var _mm: Node
var _world: Node
var _me: CharacterBody3D
var _foe: CharacterBody3D


func _init() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String, detail: String = "") -> void:
	print("ok    " if ok else "ECHEC ", label, "  ", detail)
	if not ok:
		_failed = true


func _frames(n: int) -> void:
	for _i in n:
		await physics_frame


func _put(p: CharacterBody3D, pos: Vector3) -> void:
	p.global_position = pos
	p.velocity = Vector3.ZERO


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	_gs = root.get_node("GameState")
	_mm = root.get_node("MatchManager")
	var net: Node = root.get_node("NetworkManager")
	_gs.local_player_name = "Hôte"

	# --- Le choix se fait dans le Salon, dès sa création
	change_scene_to_file("res://scenes/ui/lobby.tscn")
	await create_timer(0.4).timeout
	var lobby: Node = current_scene
	lobby.port_edit.text = "7969"
	_check(not lobby._match_box.visible, "salon fermé : pas de choix de mode")
	lobby._on_host_pressed()
	_check(lobby._match_box.visible and lobby._mode_pick.item_count == 3, "salon créé : le mode se choisit aussitôt")
	_check(_gs.match_mode == "ffa", "par défaut : le mode classique au ratio")
	lobby._mode_pick.select(1)
	lobby._on_match_picked(1)
	_check(_gs.is_crown(), "mode La Couronne choisi", lobby.status_label.text.replace("\n", " | "))
	var copy: Dictionary = _gs.rules_to_dict()
	_gs.set_host_match("ffa", "voxel")
	_gs.apply_rules_dict(copy)
	_check(_gs.is_crown(), "le mode voyage jusqu'aux invités")
	net.request_start_match()
	await create_timer(2.5).timeout
	_world = root.get_node("GameWorld")
	_me = get_nodes_in_group("players")[0]
	_world._spawn_player_local(42, 1)
	await _frames(3)
	_foe = _world.players_root.get_node("42")
	var crown: Node3D = _world.crown
	var arena: Node = _world.get_node("ArenaGenerator")
	_check(crown != null and crown.holder_id == 0, "la couronne attend", str(crown.global_position))

	# --- Accessible sur toutes les cartes
	var bad := 0
	for map in ["voxel", "cargaison"]:
		for seed_value in range(1, 31):
			arena.generate(seed_value * 77, map)
			var spot: Vector3 = arena.crown_spot()
			if spot.y > 0.01 or spot.length() > 16.0:
				bad += 1
	_check(bad == 0, "60 cartes : couronne au sol, près du centre", "ratées=%d" % bad)
	arena.generate(7, "voxel")
	await _frames(3)
	crown.go_home()
	var home := crown.global_position

	# --- Prise, points, lenteur
	_put(_foe, Vector3(40, 0.1, 40))
	_put(_me, home + Vector3(0.5, 0.1, 0))
	await _frames(60)
	_check(crown.holder_id == 1 and _gs.crown_holder == 1, "marcher dessus la prend")
	_check(_me.health == 50.0 and _gs.max_health_of(1) == 50.0, "le porteur n'a que 50 de vitalité", str(_me.health))
	_me.server_heal(100.0)
	_check(_me.health == 50.0, "un soin ne dépasse pas 50 tant qu'il porte la couronne", str(_me.health))
	_me.equip("firework")
	_me.get_weapon("firework")._cooldown_left = 0.0
	_me._use_weapon(false)
	_check(absf(_me.get_weapon("firework").cooldown_left() - 5.0) < 0.06, "Fusée du porteur : recharge doublée",
		"%.2f" % _me.get_weapon("firework").cooldown_left())
	var before: float = _gs.player_stats[1]["crown"]
	await _frames(120)
	var won: float = _gs.player_stats[1]["crown"] - before
	_check(absf(won - 2.0) < 0.15, "un point par seconde", "%.2f en 2 s" % won)
	_check(_gs.crown_points(42) == 0, "l'autre ne marque rien")
	_check(_world.get_node("HUD").scoreboard.text.contains("Roi"), "tableau : le roi est désigné")

	# --- Trépas : elle tombe sur place, le tueur la ramasse
	_put(_me, home + Vector3(9, 0.1, 0))
	await _frames(5)
	var fell := _me.global_position
	_me.server_damage(500.0, 42)
	await _frames(3)
	_check(crown.holder_id == 0 and Vector2(crown.global_position.x - fell.x, crown.global_position.z - fell.z).length() < 1.0,
		"au trépas, elle tombe sur place", str(crown.global_position))
	_put(_foe, crown.global_position + Vector3(0.3, 0.1, 0))
	await _frames(70)
	_check(crown.holder_id == 42, "l'adversaire la ramasse")
	_check(crown._aura.visible and crown._mark.visible, "il brille à travers les murs")
	await _frames(60)
	_check(_gs.crown_points(42) >= 0 and _gs.player_stats[42]["crown"] > 0.5, "et marque à son tour")

	# --- Départ du porteur, délaissement
	_world._on_peer_left(42)
	await _frames(5)
	_check(crown.holder_id == 0 and crown.global_position.distance_to(home) < 0.1, "porteur parti : retour au centre")
	crown._at_home = false
	crown._rpc_state(0, Vector3(30, 0, 30))
	crown._loose_time = 11.9
	await _frames(20)
	_check(crown.global_position.distance_to(home) < 0.1, "délaissée : retour au centre")
	_me.server_respawn()
	await _frames(5)
	_check(_me.health == 100.0 and _gs.max_health_of(1) == 100.0, "sans la couronne, la vitalité revient à 100", str(_me.health))
	_me.equip("firework")
	_me.get_weapon("firework")._cooldown_left = 0.0
	_me._use_weapon(false)
	_check(absf(_me.get_weapon("firework").cooldown_left() - 2.5) < 0.06, "sans la couronne, la Fusée garde sa recharge",
		"%.2f" % _me.get_weapon("firework").cooldown_left())

	# --- Rounds et vainqueur
	_gs.ensure_player(42)
	_gs.player_stats[1]["crown"] = 12.7
	_gs.player_stats[42]["crown"] = 30.2
	_gs.player_stats[1]["kills"] = 9
	_gs.archive_round()
	_gs.begin_round_stats()
	_check(_gs.crown_points(1) == 0 and _gs.get_total_crown(1) == 12, "nouveau round : points rangés, compteur à zéro")
	_check(_gs.get_winner_id() == 42, "vainqueur : les points de couronne, pas le ratio")
	_world.get_node("HUD")._on_match_ended(42)
	_check(_world.get_node("HUD").end_label.text.contains("30 points"), "bilan de la Couronne",
		_world.get_node("HUD").end_label.text.replace("\n", " | "))
	_gs.match_mode = "ffa"
	_check(_gs.get_winner_id() == 1, "mode classique : le ratio décide toujours")

	# --- Effets des faveurs
	_gs.match_mode = "coop"
	_gs.coop_stage = 3
	_gs.favors = {1: ["ailes", "celerite", "vigueur", "egide", "artificier", "cadence"]}
	_gs.crown_holder = 0
	_me.server_respawn()
	_put(_me, Vector3(40.5, 0.2, 40.5))
	await _frames(20)
	_check(_me.health == 150.0, "Vigueur : 150 de vitalité", str(_me.health))
	_me.server_damage(100.0, 0)
	_check(is_equal_approx(_me.health, 80.0), "Égide : 30 % de dégâts en moins", str(_me.health))
	_me.equip("bazooka")
	_me._use_weapon(false)
	_check(absf(_me.get_weapon("bazooka").cooldown_left() - 1.05) < 0.06, "Main Leste : recharge de 1,4 à 1,05 s",
		"%.2f" % _me.get_weapon("bazooka").cooldown_left())
	for i in 7:
		_world.place_mine(1, Vector3(-40 + i * 8, 0, 45))
	await _frames(3)
	var mines: Array = get_nodes_in_group("mines").filter(func(m): return not m.is_queued_for_deletion())
	_check(mines.size() == 5 and is_equal_approx(mines[0].radius(), 6.0), "Artificier : cinq mines, plus larges", str(mines.size()))
	_put(_me, Vector3(40.5, 0.2, 40.5))
	await _frames(20)
	var top := 0.0
	Input.action_press("jump")
	await _frames(3)
	Input.action_release("jump")
	await _frames(22)
	Input.action_press("jump")
	for _i in 60:
		top = maxf(top, _me.global_position.y)
		await physics_frame
		if _i == 3:
			Input.action_release("jump")
		if _i == 20:
			Input.action_press("jump")
		if _i == 24:
			Input.action_release("jump")
	_check(top > 6.0 and top < 7.6, "Ailes de Cour : un second saut, pas un troisième", "sommet %.1f m" % top)
	_gs.favors = {}
	print("V16 ECHEC" if _failed else "V16 OK")
	quit(1 if _failed else 0)
