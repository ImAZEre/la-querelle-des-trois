extends SceneTree
## Vérifie, sur un hôte seul : sons, touches (Verr Maj), carte variée et ses deux
## tuyaux, éclair rouge, projectiles et portails, grenade touchée, scores par round.
## Usage : godot --headless --path . -s res://scripts/features_test.gd

const PARK := Vector3(-45.0, 0.1, -45.0)  ## le duelliste attend ici, loin des explosions

var _failures: int = 0
var _player: CharacterBody3D
var _world: Node
var _sfx: Node


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool, detail: String = "") -> void:
	print("%s  %s  %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok:
		_failures += 1


func _until(condition: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if condition.call():
			return true
		await create_timer(0.05).timeout
	return condition.call()


func _count(sound: String) -> int:
	return int(_sfx.play_counts.get(sound, 0))


func _projectiles() -> Array:
	var live: Array = []
	for p in _world.get_node("Projectiles").get_children():
		if not p.is_queued_for_deletion():
			live.append(p)
	return live


func _park() -> void:
	_player.server_heal(1000.0)
	_player.velocity = Vector3.ZERO
	_player.global_position = PARK
	await create_timer(0.4).timeout


func _run() -> void:
	preload("res://scripts/test_env.gd").isolate(root)
	var net: Node = root.get_node("NetworkManager")
	var gs: Node = root.get_node("GameState")
	var mm: Node = root.get_node("MatchManager")
	var controls: Node = root.get_node("Controls")
	_sfx = root.get_node("Sfx")

	# --- Sons ----------------------------------------------------------------
	var built := await _until(func(): return _sfx.ready_to_play, 15.0)
	_check("sons : tous fabriqués au lancement", built, "en %d ms, hors du fil principal" % _sfx.build_msec)
	var silent: Array = []
	var longest := 0.0
	for sound in _sfx.SOUNDS:
		var stream: AudioStreamWAV = _sfx.get_stream(sound)
		if stream == null or stream.data.size() < 400:
			silent.append(sound)
			continue
		var peak := 0
		for i in range(0, stream.data.size(), 2):
			peak = maxi(peak, absi(stream.data.decode_s16(i)))
		if peak < 3000:
			silent.append(sound)
		longest = maxf(longest, stream.get_length())
	_check("sons : aucun n'est vide ni muet", silent.is_empty(), "%d sons, le plus long %.2f s %s" % [_sfx.SOUNDS.size(), longest, silent])

	# --- Touches -------------------------------------------------------------
	_check("touches : Verr Maj est nommée", controls.key_name(KEY_CAPSLOCK) == "Verr Maj")
	var caps := InputEventKey.new()
	caps.physical_keycode = KEY_CAPSLOCK
	caps.pressed = true
	var before: Dictionary = controls.bindings["glide"].duplicate()
	_check("touches : Verr Maj s'assigne", controls.rebind("glide", caps) and controls.binding_text("glide") == "Verr Maj")
	var unknown := InputEventKey.new()
	unknown.pressed = true
	_check("touches : une touche sans code est refusée", not controls.rebind("glide", unknown) and controls.binding_text("glide") == "Verr Maj")
	controls.bindings["glide"] = before
	controls._apply()
	var panel := Control.new()
	panel.set_script(load("res://scenes/ui/controls_panel.gd"))
	root.add_child(panel)
	await process_frame
	panel._listen("glide", false)
	var release := InputEventKey.new()
	release.physical_keycode = KEY_CAPSLOCK
	release.pressed = false
	panel._input(release)
	_check("touches : appui jamais reçu → explication à l'écran", panel._hint.text.contains("Verr Maj") and panel._listening == "glide", panel._hint.text.left(60))
	panel._input(caps)
	_check("touches : le panneau assigne Verr Maj quand l'appui arrive", controls.binding_text("glide") == "Verr Maj" and panel._listening == "")
	controls.bindings["glide"] = before
	controls._apply()
	panel.queue_free()

	# --- Réglages simples ----------------------------------------------------
	_check("round de 5 minutes", is_equal_approx(gs.ROUND_DURATION, 300.0))
	var pan: GDScript = load("res://scripts/weapons/weapon_pan.gd")
	var glaive: GDScript = load("res://scripts/weapons/weapon_insectoglave.gd")
	_check("poêle : portée agrandie, elle seule", pan.RANGE > 6.0 and glaive.MELEE_RANGE < 4.5, "poêle=%.1f m glaive=%.1f m" % [pan.RANGE, glaive.MELEE_RANGE])

	# --- Carte variée --------------------------------------------------------
	var gen := Node3D.new()
	gen.set_script(load("res://scenes/arena/arena_generator.gd"))
	root.add_child(gen)
	var themes := {}
	var centres := {}
	var layouts := {}
	var pipe_spots := {}
	var counts: Array = []
	var bad := ""
	var shrunk: float = gen.half_extent() - 6.0 * gen.BLOCK_SIZE
	for seed_value in range(1, 41):
		gen.generate(seed_value * 7919)
		themes[gen.theme_name] = true
		centres[gen.centre_kind] = true
		var cells: Array = gen.blocks.keys()
		cells.sort()
		layouts[hash(cells)] = true
		counts.append(gen.blocks.size())
		for cell in gen.blocks:
			for y in range(1, cell.y):
				if not gen.blocks.has(Vector3i(cell.x, y, cell.z)):
					bad = "bloc flottant (graine %d)" % seed_value
		for cells_from_centre in [gen.SPAWN_CELLS_OUTER, gen.SPAWN_CELLS_INNER]:
			for sx in [-cells_from_centre, cells_from_centre]:
				for sz in [-cells_from_centre, cells_from_centre]:
					if gen.column_height(sx, sz) != 0:
						bad = "point d'apparition encombré (graine %d)" % seed_value
		if gen.pipes.size() != 2:
			bad = "%d tuyaux (graine %d)" % [gen.pipes.size(), seed_value]
			continue
		var a: Vector3 = gen.pipes[0].position
		var b: Vector3 = gen.pipes[1].position
		pipe_spots[a] = true
		if not (a + b).is_zero_approx() or maxf(absf(a.x), absf(a.z)) > shrunk - 3.0 or a.distance_to(b) < 30.0:
			bad = "tuyaux mal placés %s %s (graine %d)" % [a, b, seed_value]
		if gen.column_height(roundi(a.x / 3.0), roundi(a.z / 3.0)) != 0:
			bad = "tuyau sous des blocs (graine %d)" % seed_value
		await process_frame
	counts.sort()
	_check("cartes : toutes saines sur 40 graines", bad.is_empty(), bad)
	_check("cartes : 40 graines donnent 40 cartes distinctes", layouts.size() == 40, "%d distinctes" % layouts.size())
	_check("cartes : thèmes et pièces centrales variés", themes.size() == 4 and centres.size() == 4, "thèmes=%s centres=%d" % [themes.keys(), centres.size()])
	_check("cartes : densités variées, jamais vides", counts[0] >= 150 and counts[-1] >= counts[0] * 1.6, "de %d à %d blocs" % [counts[0], counts[-1]])
	_check("cartes : les tuyaux changent de place", pipe_spots.size() >= 6, "%d emplacements" % pipe_spots.size())
	gen.generate(123)
	var first: Array = gen.blocks.keys()
	gen.generate(123)
	_check("cartes : même graine, même carte (tous les postes d'accord)", first == gen.blocks.keys())
	gen.free()
	await process_frame

	# --- Partie --------------------------------------------------------------
	gs.local_player_name = "Hôte"
	if net.host_game(7933) != OK:
		printerr("FEATURES FAIL hôte")
		quit(1)
		return
	net.request_start_match()
	await create_timer(2.8).timeout
	_world = root.get_node_or_null("GameWorld")
	var players: Array = get_nodes_in_group("players")
	if _world == null or players.size() != 1:
		printerr("FEATURES FAIL scène")
		quit(1)
		return
	_player = players[0]
	var arena: Node = _world.get_node("ArenaGenerator")
	_check("son : annonce du round", _count("round") == 1)
	_check("apparitions : 8 points, tous sur cette carte", get_nodes_in_group("spawn_points").size() == 8)

	# --- Tuyaux --------------------------------------------------------------
	_check("tuyaux : deux par carte", arena.pipes.size() == 2)
	var pipe_a: Vector3 = arena.pipes[0].global_position
	var pipe_b: Vector3 = arena.pipes[1].global_position
	await _park()
	_player.global_position = pipe_a + Vector3.UP * 3.25
	var moved := await _until(func(): return _flat_dist(_player.global_position, pipe_b) < 3.0, 1.0)
	_check("tuyau : on ressort à l'instant par l'autre", moved and _count("tuyau") >= 1, "à %.1f m de l'autre tuyau" % _flat_dist(_player.global_position, pipe_b))
	await create_timer(2.5).timeout
	var away := _flat_dist(_player.global_position, pipe_b)
	_check("tuyau : éjecté à côté, sans retour ni dégât de chute",
		_player.is_on_floor() and away > 1.6 and away < 14.0 and is_equal_approx(_player.health, 100.0),
		"à %.1f m du tuyau, santé=%.1f" % [away, _player.health])
	_player.global_position = pipe_b + Vector3.UP * 3.25
	_player.velocity = Vector3.ZERO
	moved = await _until(func(): return _flat_dist(_player.global_position, pipe_a) < 3.0, 1.0)
	_check("tuyau : le retour marche aussi", moved)
	await create_timer(1.5).timeout

	# --- Éclair rouge --------------------------------------------------------
	await _park()
	var model: Node = _player.model
	_player.server_damage(10.0, 0)
	await process_frame
	var overlays := 0
	for m in model.find_children("*", "MeshInstance3D", true, false):
		if m.material_overlay != null:
			overlays += 1
	_check("coup reçu : le dinosaure rougit", model.is_flashing() and overlays > 20 and _count("blessure") >= 1, "%d pièces voilées de rouge" % overlays)
	var hud_hit: Node = _world.get_node("HUD")
	_check("coup reçu : icône et montant près de la vitalité", hud_hit._hit_box.modulate.a > 0.9 and hud_hit._hit_label.text == "-10"
		and get_nodes_in_group("damage_numbers").is_empty(), "affiché : %s" % hud_hit._hit_label.text)
	_player.server_heal(4.0)
	await process_frame
	_check("soin : pas de chiffre de dégâts", hud_hit._hit_label.text == "-10")
	_player.server_damage(4.0, 0)
	await create_timer(2.0).timeout
	_check("le montant s'efface de lui-même", hud_hit._hit_box.modulate.a < 0.05 and hud_hit._hit_label.text == "-4")
	Fx.damage_number(_world, PARK + Vector3.UP * 3.0, 135.0, root.get_node("Tex").tex("degat"))
	var number: Node = get_nodes_in_group("damage_numbers")[0]
	var number_ok: bool = number.get_child(1).text == "-135" and number.get_child(0).texture != null
	await create_timer(1.2).timeout
	_check("chiffre au-dessus d'un adversaire : icône, montant, puis disparaît", number_ok and get_nodes_in_group("damage_numbers").is_empty())
	overlays = 0
	for m in model.find_children("*", "MeshInstance3D", true, false):
		if m.material_overlay != null:
			overlays += 1
	_check("éclair : bref, puis plus rien", not model.is_flashing() and overlays == 0)
	_player.server_knock(Vector3.ZERO, 0, true)
	await process_frame
	_check("poêle : fracas sans éclair (elle ne blesse pas)", _count("poele_choc") == 1 and not model.is_flashing())

	# --- Projectiles et portails ---------------------------------------------
	# Un mur de deux blocs dans la parcelle d'angle ; portail bleu dessus, orangé au sol ailleurs.
	arena.place_block_at_cell(Vector3i(16, 1, 15), arena.PIERRE)
	arena.place_block_at_cell(Vector3i(16, 2, 15), arena.PIERRE)
	var wall_portal := Vector3(46.5, 3.0, 45.0)
	var floor_portal := Vector3(45.0, 0.0, -45.0)
	_world._rpc_place_portal(1, 0, wall_portal, Vector3.LEFT)
	_world._rpc_place_portal(1, 1, floor_portal, Vector3.UP)
	await create_timer(0.2).timeout
	var rocket := {"damage": 10.0, "radius": 3.0}
	var booms := _count("explosion")

	_world.spawn_projectile("rocket", Vector3(38.0, 3.0, 46.2), Vector3(32, 0, 0), rocket, 0)
	await create_timer(0.5).timeout
	_check("roquette à côté du portail : explose sur le mur", _count("explosion") == booms + 1 and _projectiles().is_empty())

	booms = _count("explosion")
	_world.spawn_projectile("rocket", Vector3(38.0, 3.0, 45.0), Vector3(32, 0, 0), rocket, 0)
	await create_timer(0.45).timeout
	var live := _projectiles()
	var through: bool = live.size() == 1 and _count("explosion") == booms
	var detail := "disparue"
	if through:
		var r: RigidBody3D = live[0]
		detail = "position=%s vitesse=%s" % [r.global_position.snapped(Vector3.ONE * 0.1), r.linear_velocity.snapped(Vector3.ONE * 0.1)]
		through = _flat_dist(r.global_position, floor_portal) < 1.5 and r.global_position.y > 2.0 and r.linear_velocity.y > 25.0
		r.detonate()
	_check("roquette dans le portail bleu : ressort de l'orangé, avec son élan", through, detail)
	await create_timer(0.2).timeout

	# En biais : l'angle d'entrée se retrouve à la sortie.
	booms = _count("explosion")
	_world.spawn_projectile("rocket", Vector3(40.5, 3.0, 42.0), Vector3(24, 0, 12), rocket, 0)
	await create_timer(0.45).timeout
	live = _projectiles()
	through = live.size() == 1 and _count("explosion") == booms
	detail = "disparue"
	if through:
		var r2: RigidBody3D = live[0]
		detail = "vitesse=%s" % r2.linear_velocity.snapped(Vector3.ONE * 0.1)
		through = r2.linear_velocity.y > 20.0 and Vector2(r2.linear_velocity.x, r2.linear_velocity.z).length() > 8.0
		r2.detonate()
	_check("roquette en biais : traverse et garde son angle", through, detail)
	await create_timer(0.2).timeout

	# Dans l'autre sens : une grenade tombe dans le portail au sol et sort du mur.
	booms = _count("explosion")
	_world.spawn_projectile("grenade", floor_portal + Vector3.UP * 2.0, Vector3(0, -2, 0), {"damage": 10.0, "radius": 3.0, "fuse": 4.0, "bounce": true}, 0)
	await create_timer(0.75).timeout
	live = _projectiles()
	through = live.size() == 1 and _count("explosion") == booms
	detail = "disparue"
	if through:
		var g: RigidBody3D = live[0]
		detail = "position=%s" % g.global_position.snapped(Vector3.ONE * 0.1)
		through = g.global_position.distance_to(wall_portal) < 6.0 and g.global_position.x < 46.3
		g.detonate()
	_check("grenade dans le portail orangé : ressort du bleu", through, detail)
	await create_timer(0.2).timeout
	_check("son : passage de portail", _count("teleport") >= 3 and _count("portail") == 2)

	# --- Grenade touchée -----------------------------------------------------
	var rest := Vector3(-45.0, 0.4, 45.0)
	var grenade := {"damage": 10.0, "radius": 6.0, "fuse": 5.0, "bounce": true}
	booms = _count("explosion")
	_world.spawn_projectile("grenade", rest, Vector3.ZERO, grenade, 0)
	await create_timer(0.6).timeout
	_check("grenade posée : attend sa mèche", _projectiles().size() == 1 and _count("explosion") == booms)
	_world.spawn_projectile("rocket", rest + Vector3(-7.0, 0.05, 0.0), Vector3(32, 0, 0), rocket, 0)
	var chained := await _until(func(): return _count("explosion") == booms + 2, 0.6)
	_check("grenade touchée par une roquette : explose à l'instant", chained and _projectiles().is_empty(), "%d explosions" % (_count("explosion") - booms))

	booms = _count("explosion")
	_world.spawn_projectile("grenade", rest, Vector3.ZERO, grenade, 0)
	await create_timer(0.5).timeout
	_world.spawn_projectile("grenade", rest + Vector3(-5.0, 0.6, 0.0), Vector3(14, 2, 0), grenade, 0)
	chained = await _until(func(): return _count("explosion") == booms + 2, 1.0)
	_check("grenade touchée par une autre grenade : les deux explosent", chained and _projectiles().is_empty(), "%d explosions" % (_count("explosion") - booms))

	booms = _count("explosion")
	_world.spawn_projectile("grenade", rest, Vector3.ZERO, grenade, 0)
	_world.spawn_projectile("grenade", rest + Vector3(2.5, 0, 0), Vector3.ZERO, {"damage": 10.0, "radius": 6.0, "fuse": 0.5, "bounce": true}, 0)
	await create_timer(0.3).timeout
	var both_wait: bool = _projectiles().size() == 2
	chained = await _until(func(): return _count("explosion") == booms + 2, 0.6)
	_check("grenade prise dans un souffle voisin : explose aussi", both_wait and chained and _projectiles().is_empty())

	booms = _count("explosion")
	_world.spawn_projectile("grenade", rest, Vector3.ZERO, grenade, 0)
	_world.spawn_projectile("grenade", rest + Vector3(12.0, 0, 0), Vector3.ZERO, {"damage": 10.0, "radius": 6.0, "fuse": 0.4, "bounce": true}, 0)
	await create_timer(1.0).timeout
	live = _projectiles()
	_check("grenade loin du souffle : garde sa mèche", live.size() == 1 and _count("explosion") == booms + 1)
	for p in live:
		p.detonate()
	await create_timer(0.2).timeout
	_check("le duelliste, au loin, n'a rien pris", is_equal_approx(_player.health, 90.0), "santé=%.1f" % _player.health)

	# --- Volume --------------------------------------------------------------
	var slider: HSlider = _world.get_node("PauseMenu").find_child("VolumeSlider", true, false)
	var bus := AudioServer.get_bus_index("Bruitages")
	var volume_before: float = _sfx.volume
	slider.value = 0.4
	var quieter: bool = is_equal_approx(_sfx.volume, 0.4) and absf(AudioServer.get_bus_volume_db(bus) - linear_to_db(0.4)) < 0.1
	slider.value = 0.0
	_check("menu Échap : la réglette règle le volume, zéro coupe le son", quieter and AudioServer.is_bus_mute(bus))
	slider.value = volume_before

	# --- Scores par round ----------------------------------------------------
	# Round 1 : l'hôte meurt une fois puis triomphe deux fois (2/1) ; l'autre 1/2.
	mm.report_kill(42, 1)
	mm.report_kill(1, 42)
	mm.report_kill(1, 42)
	_check("round 1 : comptes du round", gs.player_stats[1]["kills"] == 2 and gs.player_stats[1]["deaths"] == 1)
	mm.time_left = 0.05
	await _until(func(): return mm.between_rounds, 2.0)
	_check("fin du round 1 : scores rangés", gs.round_history.size() == 1 and gs.get_round_score(1, 0) == {"kills": 2, "deaths": 1, "crown": 0})
	mm.report_kill(1, 42)
	_check("entre deux rounds : plus rien ne compte", gs.player_stats[1]["kills"] == 2)
	await _until(func(): return mm.current_round == 2 and not mm.between_rounds, 8.0)
	var s: Dictionary = gs.player_stats[1]
	_check("round 2 : comptes remis à zéro, série gardée", s["kills"] == 0 and s["deaths"] == 0 and s["kill_streak"] == 2 and mm.time_left > 295.0,
		"%d/%d série %d" % [s["kills"], s["deaths"], s["kill_streak"]])
	_check("round 2 : la moyenne garde le round 1", is_equal_approx(gs.get_average_kd(1), 2.0) and is_equal_approx(gs.get_average_kd(42), 0.5))
	var board: String = _world.get_node("HUD").scoreboard.text
	_check("tableau : round en cours et moyenne", board.contains("Round 2") and board.contains("Moyenne sur 1 round") and board.contains("2.00"))
	# Round 2 : hôte 1/1, l'autre 1/1.
	mm.report_kill(1, 42)
	mm.report_kill(42, 1)
	mm.time_left = 0.05
	await _until(func(): return mm.current_round == 3 and not mm.between_rounds, 9.0)
	# Round 3 : l'autre l'emporte trois fois (3/0) ; l'hôte 0/3.
	for i in 3:
		mm.report_kill(42, 1)
	var winner := [0]
	mm.match_ended.connect(func(id): winner[0] = id)
	mm.time_left = 0.05
	await _until(func(): return winner[0] != 0, 3.0)
	# Hôte : (2 + 1 + 0) / 3 = 1,00 ; l'autre : (0,5 + 1 + 3) / 3 = 1,50.
	_check("fin de partie : trois rounds en mémoire", gs.round_history.size() == 3)
	_check("moyennes des trois rounds", is_equal_approx(gs.get_average_kd(1), 1.0) and is_equal_approx(gs.get_average_kd(42), 1.5),
		"hôte=%.2f autre=%.2f" % [gs.get_average_kd(1), gs.get_average_kd(42)])
	_check("vainqueur : la meilleure moyenne", winner[0] == 42, "vainqueur=%d" % winner[0])
	var hud: Node = _world.get_node("HUD")
	_check("bilan : détail de chaque round et moyenne", hud.end_panel.visible and hud.end_label.text.contains("2/1 · 1/1 · 0/3 — moyenne 1.00")
		and hud.end_label.text.contains("1/2 · 1/1 · 3/0 — moyenne 1.50"), hud.end_label.text.replace("\n", " | "))
	_check("sons : fin de round et victoire", _count("fin_round") == 2 and _count("victoire") == 1 and _count("round") == 3)

	print("FEATURES OK" if _failures == 0 else "FEATURES FAIL (%d)" % _failures)
	quit(0 if _failures == 0 else 1)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
