extends CharacterBody3D
## Le Roi Dragon, boss de l'Expédition. Le serveur le fait penser et agir ; les autres
## postes suivent sa position, sa vie et ses gestes. Trois attaques :
## une onde de choc au ras du sol (on la saute), des volées de boules de feu, et une
## charge qui l'assomme contre les murs. Aux deux tiers puis au tiers de sa vie, un
## bouclier le protège tant que la troupe ne tient pas assez de dalles à la fois.

const CrownVisual := preload("res://scripts/crown_visual.gd")
const NAME := "Le Roi Dragon"
const SCALE := 3.2
const BODY_RADIUS := 2.3
const BODY_HEIGHT := 7.2
const HEALTH_BASE := 1200.0
const HEALTH_PER_PLAYER := 1300.0
const WALK_SPEED := 4.5
const CHARGE_SPEED := 20.0
const CHARGE_TIME := 2.6
const CHARGE_DAMAGE := 35.0
const STUN_TIME := 4.0
const WAVE_SPEED := 15.0
const WAVE_RANGE := 34.0
const WAVE_HEIGHT := 0.9         ## qui saute plus haut que cela passe au-dessus
const WAVE_DAMAGE := 22.0
const FIREBALL_SPEED := 24.0
const FIREBALL := {"damage": 30.0, "radius": 3.6}
const SHIELD_STEPS: Array[float] = [0.66, 0.33]
const SHIELD_CHARGE_TIME := 2.5  ## durée pendant laquelle tenir les dalles
const SYNC_INTERVAL := 0.066

enum { WAIT, WALK, WAVE, VOLLEY, CHARGE_AIM, CHARGE, STUN, SHIELD, DEAD }

var state: int = WAIT
var health: float = 1.0
var max_health: float = 1.0
var shield_charge: float = 0.0   ## 0 → 1 : dalles tenues
var plates_needed: int = 1

var _director: Node3D
var _holder: Node3D
var _model: DinoModel
var _shield_mesh: MeshInstance3D
var _stun_mark: Label3D
var _time_left: float = 3.0
var _phase: int = 0              ## nombre de boucliers déjà déclenchés
var _last_attack: int = -1
var _volley_left: int = 0
var _charge_dir := Vector3.FORWARD
var _charge_hit: Array = []
var _waves: Array = []           # serveur : {pos, r, hit}
var _rings: Array = []           # affichage : {mesh, r}
var _sync_acc: float = 0.0
var _target_pos: Vector3
var _target_yaw: float = 0.0
var _last_pos: Vector3
var _speed_shown: float = 0.0
var _hurt_acc: float = 0.0       ## dégâts à afficher, groupés pour ne pas noyer l'écran
var _hurt_wait: float = 0.0


func _ready() -> void:
	add_to_group("bosses")
	_director = get_tree().get_first_node_in_group("coop_director")
	collision_layer = 2
	collision_mask = 1
	var shape := CapsuleShape3D.new()
	shape.radius = BODY_RADIUS
	shape.height = BODY_HEIGHT
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position.y = BODY_HEIGHT * 0.5
	add_child(col)

	# Le modèle règle lui-même son échelle : c'est son support qu'on agrandit.
	_holder = Node3D.new()
	_holder.scale = Vector3.ONE * SCALE
	add_child(_holder)
	_model = DinoModel.new()
	_holder.add_child(_model)
	_model.build(Color(0.5, 0.12, 0.2))
	_add_crown()

	var sphere := SphereMesh.new()
	sphere.radius = 5.0
	sphere.height = 10.0
	sphere.radial_segments = 16
	sphere.rings = 8
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow.albedo_color = Color(0.4, 0.7, 1.0, 0.28)
	glow.cull_mode = BaseMaterial3D.CULL_DISABLED
	_shield_mesh = MeshInstance3D.new()
	_shield_mesh.mesh = sphere
	_shield_mesh.material_override = glow
	_shield_mesh.position.y = 3.6
	_shield_mesh.visible = false
	add_child(_shield_mesh)

	_stun_mark = Label3D.new()
	_stun_mark.text = "Assommé : frappez !"
	_stun_mark.font_size = 72
	_stun_mark.outline_size = 16
	_stun_mark.pixel_size = 0.016
	_stun_mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_stun_mark.modulate = Color(1.0, 0.9, 0.3)
	_stun_mark.position.y = 9.6
	_stun_mark.visible = false
	add_child(_stun_mark)

	_target_pos = position
	_target_yaw = rotation.y
	_last_pos = position


func _add_crown() -> void:
	var crown: Node3D = CrownVisual.build()
	crown.position = Vector3(0, 0.38, -0.08)
	_model._head.add_child(crown)


## Serveur : ouverture du combat, la vie selon l'effectif de la troupe.
func begin(players: int) -> void:
	max_health = HEALTH_BASE + HEALTH_PER_PLAYER * players
	health = max_health
	plates_needed = clampi(players, 1, 3) if players != 3 else 2
	_enter(WAIT, 3.5)
	_net_roar.rpc()


# --- Services pour les armes, les mines et le HUD ----------------------------

func surface_distance(pos: Vector3) -> float:
	var d := pos - global_position
	var flat := maxf(0.0, Vector2(d.x, d.z).length() - BODY_RADIUS)
	var high := maxf(0.0, maxf(-d.y, d.y - BODY_HEIGHT))
	return Vector2(flat, high).length()


func is_in_front(origin: Vector3, forward: Vector3) -> bool:
	var d := global_position - origin
	d.y = 0.0
	return d.length() < BODY_RADIUS + 0.5 or forward.dot(d.normalized()) > 0.3


func server_hit(amount: float, attacker_id: int = 0) -> void:
	if not multiplayer.is_server() or state == DEAD or amount <= 0.0:
		return
	if state == SHIELD:
		_net_deflect.rpc()
		return
	if state == STUN:
		amount *= 2.0
	if GameState.has_favor(attacker_id, "colere"):
		amount *= GameState.FAVOR_BOSS_MULT
	# Le bouclier se lève pile à son palier : on ne le saute pas d'un gros coup.
	var before := health
	health = maxf(0.0, health - amount)
	if _phase < SHIELD_STEPS.size() and health <= max_health * SHIELD_STEPS[_phase]:
		health = max_health * SHIELD_STEPS[_phase]
		_phase += 1
		_raise_shield()
	_net_hurt.rpc(before - health)
	if health <= 0.0:
		_die()


func health_ratio() -> float:
	return clampf(health / maxf(max_health, 1.0), 0.0, 1.0)


func is_shielded() -> bool:
	return state == SHIELD


func objective() -> String:
	match state:
		SHIELD:
			return "Bouclier : tenez %d dalle%s à la fois (%d %%)" % [
				plates_needed, "s" if plates_needed > 1 else "", roundi(shield_charge * 100.0)]
		STUN:
			return "Il est assommé : dégâts doublés !"
		CHARGE_AIM, CHARGE:
			return "Il charge ! Écartez-vous et laissez-le heurter un mur"
		DEAD:
			return "Le Roi Dragon est tombé !"
	return "Terrassez %s. Sautez par-dessus ses ondes de choc" % NAME


# --- Comportement (serveur) --------------------------------------------------

func _enter(next: int, duration: float) -> void:
	state = next
	_time_left = duration


func _living() -> Array:
	return get_tree().get_nodes_in_group("players").filter(func(p): return not p.dead)


func _nearest(list: Array) -> Node3D:
	var best: Node3D = null
	for p in list:
		if best == null or p.global_position.distance_to(global_position) < best.global_position.distance_to(global_position):
			best = p
	return best


func _physics_process(delta: float) -> void:
	if multiplayer.is_server() and MatchManager.match_active:
		_think(delta)
		_advance_waves(delta)
		_sync_acc += delta
		if _sync_acc >= SYNC_INTERVAL:
			_sync_acc = 0.0
			_net_state.rpc(global_position, rotation.y, state, health, max_health, shield_charge, plates_needed)
	elif not multiplayer.is_server():
		global_position = global_position.lerp(_target_pos, 1.0 - exp(-14.0 * delta))
		rotation.y = lerp_angle(rotation.y, _target_yaw, 1.0 - exp(-14.0 * delta))


func _think(delta: float) -> void:
	if state == DEAD:
		return
	_time_left -= delta
	var flat := Vector3.ZERO
	var living := _living()
	if living.is_empty() and state != WAIT:
		_on_wipe()
	var target := _nearest(living)
	match state:
		WAIT:
			if _time_left <= 0.0 and target:
				_enter(WALK, 1.5)
		WALK:
			if target:
				_face(target.global_position, 3.0 * delta)
				if surface_distance(target.global_position) > 1.5:
					flat = -global_transform.basis.z * WALK_SPEED
			if _time_left <= 0.0:
				_pick_attack(target)
		WAVE:
			if _time_left <= 0.0:
				_waves.append({"pos": global_position, "r": BODY_RADIUS, "hit": []})
				_net_wave.rpc(global_position)
				_enter(WALK, randf_range(1.4, 2.4))
		VOLLEY:
			if target:
				_face(target.global_position, 5.0 * delta)
			if _time_left <= 0.0:
				_spit(living, 3)
				_volley_left -= 1
				if _volley_left > 0:
					_time_left = 0.75
				else:
					_enter(WALK, randf_range(1.4, 2.4))
		CHARGE_AIM:
			if target and _time_left > 0.35:  # il fige sa visée juste avant de partir
				_face(target.global_position, 6.0 * delta)
			if _time_left <= 0.0:
				_charge_dir = -global_transform.basis.z
				_charge_hit = []
				_enter(CHARGE, CHARGE_TIME)
		CHARGE:
			flat = _charge_dir * CHARGE_SPEED
			for p in living:
				if p not in _charge_hit and surface_distance(p.global_position + Vector3.UP) < 1.0:
					_charge_hit.append(p)
					p.server_damage(CHARGE_DAMAGE, 0)
					var away: Vector3 = p.global_position - global_position
					away.y = 0.0
					p.server_knock((away.normalized() + _charge_dir) * 12.0 + Vector3.UP * 9.0)
			if _time_left <= 0.0:
				_enter(WALK, 1.2)
		STUN:
			if _time_left <= 0.0:
				_enter(WALK, 1.0)
		SHIELD:
			_think_shield(delta, living)

	velocity = Vector3(flat.x, velocity.y - 26.0 * delta, flat.z)
	move_and_slide()
	if state == CHARGE and is_on_wall() and _time_left < CHARGE_TIME - 0.1:
		_enter(STUN, STUN_TIME)
		_net_crash.rpc()


func _face(pos: Vector3, step: float) -> void:
	var d := pos - global_position
	if Vector2(d.x, d.z).length() > 0.3:
		rotation.y = rotate_toward(rotation.y, atan2(-d.x, -d.z), step)


func _pick_attack(target: Node3D) -> void:
	if target == null:
		_enter(WALK, 1.0)
		return
	var choices: Array = [WAVE, VOLLEY, CHARGE_AIM]
	choices.erase(_last_attack)
	var pick: int = choices.pick_random()
	# Cerné de près, il préfère frapper le sol.
	if _last_attack != WAVE and surface_distance(target.global_position) < 3.0:
		pick = WAVE
	_last_attack = pick
	match pick:
		WAVE:
			_enter(WAVE, 0.9)
		VOLLEY:
			_volley_left = 3
			_enter(VOLLEY, 0.8)
		CHARGE_AIM:
			_enter(CHARGE_AIM, 1.2)
	_net_windup.rpc(pick)


## Crache une boule de feu vers `count` joueurs au plus, pris au hasard.
func _spit(living: Array, count: int) -> void:
	var world := get_tree().get_first_node_in_group("game_world")
	if world == null or living.is_empty():
		return
	living = living.duplicate()
	living.shuffle()
	for p in living.slice(0, count):
		var to: Vector3 = p.global_position + Vector3.UP * 0.6
		var out := to - global_position
		out.y = 0.0
		var mouth := global_position + Vector3.UP * 5.0 + out.normalized() * (BODY_RADIUS + 1.6)
		world.spawn_projectile("fireball", mouth, (to - mouth).normalized() * FIREBALL_SPEED, FIREBALL, 0)
	_net_attack.rpc()


func _advance_waves(delta: float) -> void:
	for w in _waves:
		var before: float = w["r"]
		w["r"] += WAVE_SPEED * delta
		for p in _living():
			if p in w["hit"]:
				continue
			var d: Vector3 = p.global_position - w["pos"]
			var dist := Vector2(d.x, d.z).length()
			if dist >= before - 0.5 and dist <= w["r"] + 0.3 and d.y < WAVE_HEIGHT:
				w["hit"].append(p)
				p.server_damage(WAVE_DAMAGE, 0)
				p.server_knock(Vector3(d.x, 0, d.z).normalized() * 9.0 + Vector3.UP * 8.0)
	_waves = _waves.filter(func(w): return w["r"] < WAVE_RANGE)


func _raise_shield() -> void:
	shield_charge = 0.0
	_enter(SHIELD, 3.0)
	_net_shield.rpc()
	_director.announce.rpc("Le Roi Dragon se protège : tenez les dalles lumineuses !")


func _think_shield(delta: float, living: Array) -> void:
	# Si la troupe s'est réduite entre-temps, on n'exige pas plus de dalles que de vivants.
	plates_needed = mini(plates_needed, _director.player_count())
	var held: int = _director.held_plates()
	if held >= plates_needed:
		shield_charge = minf(1.0, shield_charge + delta / SHIELD_CHARGE_TIME)
	else:
		shield_charge = maxf(0.0, shield_charge - delta * 0.15)
	if _time_left <= 0.0:
		_time_left = 2.6
		_spit(living, 2)
	if shield_charge >= 1.0:
		shield_charge = 0.0
		_enter(STUN, STUN_TIME)
		_net_crash.rpc()
		_director.announce.rpc("Le bouclier cède : frappez tous ensemble !")


## Toute la troupe à terre : il reprend des forces, mais seulement jusqu'au dernier palier.
func _on_wipe() -> void:
	health = max_health * (1.0 if _phase == 0 else SHIELD_STEPS[_phase - 1])
	shield_charge = 0.0
	if state == SHIELD:
		_phase -= 1  # le bouclier inachevé se relèvera au prochain coup
	_waves.clear()
	_enter(WAIT, GameState.BOSS_RESPAWN_DELAY + 2.0)
	_director.announce.rpc("La troupe est à terre… Relevez-vous, le combat reprend !")


func _die() -> void:
	_enter(DEAD, 0.0)
	_waves.clear()
	_net_state.rpc(global_position, rotation.y, state, health, max_health, 0.0, plates_needed)
	_net_death.rpc()
	await get_tree().create_timer(3.5).timeout
	MatchManager.finish_coop()


# --- Annonces à tous les postes ----------------------------------------------

@rpc("authority", "call_remote", "unreliable_ordered")
func _net_state(pos: Vector3, yaw: float, new_state: int, hp: float, hp_max: float, charge: float, needed: int) -> void:
	_target_pos = pos
	_target_yaw = yaw
	state = new_state
	health = hp
	max_health = hp_max
	shield_charge = charge
	plates_needed = needed


@rpc("authority", "call_local", "reliable")
func _net_roar() -> void:
	Sfx.play_at("rugissement", global_position + Vector3.UP * 5.0, 6.0)
	_model.play_attack()


@rpc("authority", "call_local", "reliable")
func _net_windup(kind: int) -> void:
	if kind == CHARGE_AIM:
		Sfx.play_at("rugissement", global_position + Vector3.UP * 5.0, 4.0)
		Fx.burst(get_parent(), global_position + Vector3.UP * 0.5, 5.0, Color(1.0, 0.2, 0.1, 0.5), 1.0)
	elif kind == WAVE:
		Fx.burst(get_parent(), global_position + Vector3.UP * 0.3, 6.0, Color(1.0, 0.8, 0.3, 0.45), 0.9)


@rpc("authority", "call_local", "unreliable")
func _net_attack() -> void:
	_model.play_attack()


@rpc("authority", "call_local", "reliable")
func _net_wave(pos: Vector3) -> void:
	_model.play_attack()
	Sfx.play_at("onde", pos, 6.0)
	var mesh := CylinderMesh.new()
	mesh.top_radius = 1.0
	mesh.bottom_radius = 1.0
	mesh.height = WAVE_HEIGHT
	mesh.cap_top = false
	mesh.cap_bottom = false
	mesh.radial_segments = 40
	mesh.rings = 1
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(1.0, 0.72, 0.2, 0.75)
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	get_parent().add_child(m)
	m.global_position = pos + Vector3.UP * WAVE_HEIGHT * 0.5
	_rings.append({"mesh": m, "r": BODY_RADIUS})


@rpc("authority", "call_local", "unreliable")
func _net_hurt(amount: float) -> void:
	_hurt_acc += amount


@rpc("authority", "call_local", "unreliable")
func _net_deflect() -> void:
	Sfx.play_at("bouclier", global_position + Vector3.UP * 3.0)


@rpc("authority", "call_local", "reliable")
func _net_shield() -> void:
	Sfx.play_at("bouclier", global_position + Vector3.UP * 3.0, 6.0)
	Sfx.play_at("rugissement", global_position + Vector3.UP * 5.0, 4.0)


@rpc("authority", "call_local", "reliable")
func _net_crash() -> void:
	Sfx.play_at("onde", global_position + Vector3.UP * 3.0, 4.0)
	Fx.burst(get_parent(), global_position + Vector3.UP * 3.5, 7.0, Color(1.0, 0.95, 0.7, 0.6), 0.5)


@rpc("authority", "call_local", "reliable")
func _net_death() -> void:
	state = DEAD
	_model.play_death()
	Sfx.play_at("rugissement", global_position + Vector3.UP * 4.0, 8.0)
	for i in 4:
		Fx.burst(get_parent(), global_position + Vector3(randf_range(-3, 3), 1.5 + i * 1.5, randf_range(-3, 3)),
			5.0, Color(1.0, 0.8, 0.25, 0.8), 0.5 + i * 0.25)


# --- Affichage ---------------------------------------------------------------

func _process(delta: float) -> void:
	var moved := global_position - _last_pos
	moved.y = 0.0
	_last_pos = global_position
	_speed_shown = lerpf(_speed_shown, moved.length() / maxf(delta, 0.0001), minf(1.0, delta * 10.0))
	# Ramené à son échelle, sans quoi ses pattes patineraient.
	_model.animate(delta, _speed_shown / SCALE * 1.6, 0)
	_shield_mesh.visible = state == SHIELD
	_stun_mark.visible = state == STUN
	# Assommé, il dodeline ; prêt à charger, il baisse la tête.
	_holder.rotation.z = sin(Time.get_ticks_msec() * 0.006) * 0.07 if state == STUN else 0.0
	_holder.rotation.x = move_toward(_holder.rotation.x, -0.14 if state in [CHARGE_AIM, CHARGE] else 0.0, delta * 0.8)

	for ring in _rings:
		ring["r"] += WAVE_SPEED * delta
		ring["mesh"].scale = Vector3(ring["r"], 1.0, ring["r"])
		if ring["r"] >= WAVE_RANGE:
			ring["mesh"].queue_free()
	_rings = _rings.filter(func(r): return r["r"] < WAVE_RANGE)

	_hurt_wait -= delta
	if _hurt_acc >= 1.0 and _hurt_wait <= 0.0:
		_model.play_hurt()
		Sfx.play_at("blessure", global_position + Vector3.UP * 4.0)
		Fx.damage_number(get_parent(), global_position + Vector3.UP * (BODY_HEIGHT + 1.0), _hurt_acc, Tex.tex("degat"))
		_hurt_acc = 0.0
		_hurt_wait = 0.15
