extends Node

## Noms d'armes en français du XVIIIe
const WEAPON_NAMES := {
	"pan": "La Poêle à frire",
	"bazooka": "Le Tromblon Explosif",
	"grenade": "L'Orbe à Retardement",
	"firework": "Le Fusée-Festin",
	"insectoglave": "L'Insectoglaive",
	"pickaxe": "La Pioche des Architectes",
	"portal": "Le Fusil à Portails",
}

## Noms courts pour la barre d'armes.
const WEAPON_SHORT := {
	"pan": "Poêle",
	"bazooka": "Tromblon",
	"grenade": "Orbe",
	"firework": "Fusée",
	"insectoglave": "Glaive",
	"pickaxe": "Pioche",
	"portal": "Portails",
}

## Tout l'arsenal est offert d'emblée, hormis le Fusil à Portails,
## qui récompense une série de querelles sans trépas (réglage par défaut).
const WEAPON_IDS: Array[String] = [
	"pan", "bazooka", "grenade", "firework", "insectoglave", "pickaxe", "portal",
]
const DEFAULT_COOLDOWNS := {
	"pan": 0.55,
	"bazooka": 1.4,
	"grenade": 1.1,
	"firework": 2.5,
	"insectoglave": 0.35,
	"pickaxe": 0.25,
	"portal": 0.35,
}
## Série de querelles requise (0 = libre dès le départ).
const DEFAULT_STREAK_REQUIRED := {
	"pan": 0,
	"bazooka": 0,
	"grenade": 0,
	"firework": 0,
	"insectoglave": 0,
	"pickaxe": 0,
	"portal": 5,
}
const PORTAL_STREAK_REQUIRED := 5
const MAX_HEALTH := 100.0
const ROUND_DURATION := 300.0  # 5 minutes
const TOTAL_ROUNDS := 3
const RESPAWN_DELAY := 3.0

## Modes et cartes proposés par l'hôte dans la configuration du Salon.
const MODES := {
	"ffa": "Querelle classique (ratio)",
	"couronne": "La Couronne du Roi",
	"coop": "Co-op : l'Expédition",
}
const MODE_HINTS := {
	"ffa": "Chacun pour soi : la meilleure moyenne de querelles par trépas l'emporte.",
	"couronne": "Une seule couronne : un point par seconde à qui la porte. On le voit à travers les murs, il court moins vite, n'a que 50 de vitalité, et sa Fusée se recharge deux fois plus lentement.",
	"coop": "Tous ensemble : deux parcours, une faveur après chacun, puis le Roi Dragon.",
}
const MAPS := {"voxel": "Le Pré Carré (blocs)", "cargaison": "Le Quai des Cargaisons (conteneurs)"}
## Récompense d'une querelle : un peu de vie et un léger élan.
const KILL_HEAL := 25.0
const KILL_SPEED_TIME := 5.0
const KILL_SPEED_MULT := 1.2
## La Couronne : son poids ralentit un peu le porteur, et il n'a plus que 50 de vitalité.
## Sa Fusée, elle, se recharge deux fois plus lentement tant qu'il la porte.
const CROWN_SPEED_MULT := 0.9
const CROWN_MAX_HEALTH := 50.0
const CROWN_FIREWORK_COOLDOWN_MULT := 2.0
## Co-op : faveurs offertes après chaque étape, gardées jusqu'au bout de l'Expédition.
const FAVORS := {
	"ailes": {"name": "Ailes de Cour", "text": "Un second saut en plein air."},
	"celerite": {"name": "Souliers Ailés", "text": "Vous courez 15 % plus vite."},
	"vigueur": {"name": "Vigueur Royale", "text": "Votre vitalité passe à 150."},
	"egide": {"name": "Égide du Roi", "text": "Vous subissez 30 % de dégâts en moins."},
	"artificier": {"name": "Maître Artificier", "text": "Orbes et mines 50 % plus puissantes, et cinq mines au lieu de trois."},
	"cadence": {"name": "Main Leste", "text": "Vos armes se rechargent 25 % plus vite."},
	"colere": {"name": "Sainte Colère", "text": "25 % de dégâts en plus contre le boss."},
	"secours": {"name": "Main Secourable", "text": "Face au boss, restez 2 s près d'un allié tombé pour le relever."},
}
const FAVOR_MAX_HEALTH := 150.0
const FAVOR_SPEED_MULT := 1.15
const FAVOR_DAMAGE_TAKEN := 0.7
const FAVOR_BLAST_MULT := 1.5
const FAVOR_COOLDOWN_MULT := 0.75
const FAVOR_BOSS_MULT := 1.25
## Co-op : deux parcours de plateformes, puis le boss.
const COOP_BOSS_STAGE := 3
## Armes qui permettraient de survoler les parcours : rendues pour le boss.
const COURSE_LOCKED: Array[String] = ["firework", "insectoglave", "portal"]
const COURSE_RESPAWN_DELAY := 1.5
const BOSS_RESPAWN_DELAY := 6.0

signal rules_changed

var local_player_name: String = "Duelliste"
var arena_seed: int = 0
## Vrai tant qu'un menu en jeu est ouvert sur ce poste : le joueur ignore alors les commandes.
var menu_open: bool = false
## Vrai pendant qu'on choisit une faveur : mêmes effets qu'un menu, sans en être un.
var choosing: bool = false

## peer_id -> {kills, deaths, kill_streak, has_portal, unlocked, name}.
## « kills » et « deaths » ne valent que pour le round en cours : ils repartent de
## zéro à chaque round. La série et les armes gagnées, eux, durent toute la partie.
var player_stats: Dictionary = {}
## Un élément par round achevé : {peer_id -> {"kills": int, "deaths": int}}.
var round_history: Array = []

## Règles de la partie (l'hôte peut les personnaliser avant le départ).
var banned_weapons: Array = []
var weapon_cooldowns: Dictionary = {}
var weapon_streak_required: Dictionary = {}
var rules_customized: bool = false
var match_mode: String = "ffa"
var map_id: String = "voxel"
## Co-op : étape en cours (1 et 2 = parcours, 3 = boss), fixée par le directeur de l'Expédition.
var coop_stage: int = 1
## Co-op : peer_id -> faveurs acquises.
var favors: Dictionary = {}
## La Couronne : porteur actuel (0 : personne).
var crown_holder: int = 0


func _ready() -> void:
	reset_weapon_rules()


func reset_match_stats() -> void:
	player_stats.clear()
	round_history.clear()
	menu_open = false
	choosing = false
	coop_stage = 1
	favors = {}
	crown_holder = 0


func reset_weapon_rules() -> void:
	banned_weapons = []
	weapon_cooldowns = DEFAULT_COOLDOWNS.duplicate()
	weapon_streak_required = DEFAULT_STREAK_REQUIRED.duplicate()
	rules_customized = false
	match_mode = "ffa"
	map_id = "voxel"
	rules_changed.emit()


func is_coop() -> bool:
	return match_mode == "coop"


func is_crown() -> bool:
	return match_mode == "couronne"


## Ce poste doit ignorer les commandes de jeu (menu ouvert, ou faveur à choisir).
func input_blocked() -> bool:
	return menu_open or choosing


func has_favor(peer_id: int, id: String) -> bool:
	return is_coop() and favors.get(peer_id, []).has(id)


func max_health_of(peer_id: int) -> float:
	if is_crown() and crown_holder == peer_id:
		return CROWN_MAX_HEALTH
	return FAVOR_MAX_HEALTH if has_favor(peer_id, "vigueur") else MAX_HEALTH


## Vrai pendant les parcours de plateformes (ni paravoile, ni armes volantes).
func in_course() -> bool:
	return is_coop() and coop_stage < COOP_BOSS_STAGE


func respawn_delay() -> float:
	if not is_coop():
		return RESPAWN_DELAY
	return COURSE_RESPAWN_DELAY if in_course() else BOSS_RESPAWN_DELAY


## Hôte : mode de jeu et carte.
func set_host_match(mode: String, map: String) -> void:
	match_mode = mode if MODES.has(mode) else "ffa"
	map_id = map if MAPS.has(map) else "voxel"
	rules_changed.emit()


## « Querelle classique (ratio), Le Pré Carré » : résumé affiché dans le Salon.
func match_label() -> String:
	if is_coop():
		return MODES["coop"]
	return "%s, %s" % [MODES[match_mode], MAPS[map_id]]


func get_weapon_cooldown(id: String) -> float:
	return float(weapon_cooldowns.get(id, DEFAULT_COOLDOWNS.get(id, 0.5)))


func get_streak_required(id: String) -> int:
	return int(weapon_streak_required.get(id, DEFAULT_STREAK_REQUIRED.get(id, 0)))


func is_weapon_banned(id: String) -> bool:
	if id == "pan" and is_coop():
		return false  # la troupe garde toujours de quoi frapper le boss
	return banned_weapons.has(id)


func is_weapon_unlocked_for(peer_id: int, id: String) -> bool:
	if is_weapon_banned(id):
		return false
	if is_coop():
		# Pas de séries entre alliés : tout est libre, hors ce qui court-circuiterait le jeu.
		return id != "pickaxe" and not (in_course() and COURSE_LOCKED.has(id))
	var need := get_streak_required(id)
	if need <= 0:
		return true
	ensure_player(peer_id)
	var s: Dictionary = player_stats[peer_id]
	if id == "portal":
		return bool(s.get("has_portal", false))
	return id in s.get("unlocked", [])


func rules_match_defaults() -> bool:
	if not banned_weapons.is_empty():
		return false
	for id in WEAPON_IDS:
		if not is_equal_approx(get_weapon_cooldown(id), float(DEFAULT_COOLDOWNS[id])):
			return false
		if get_streak_required(id) != int(DEFAULT_STREAK_REQUIRED[id]):
			return false
	return true


func rules_to_dict() -> Dictionary:
	return {
		"banned": banned_weapons.duplicate(),
		"cooldowns": weapon_cooldowns.duplicate(),
		"streak": weapon_streak_required.duplicate(),
		"custom": rules_customized,
		"mode": match_mode,
		"map": map_id,
	}


func apply_rules_dict(d: Dictionary) -> void:
	var banned: Array = []
	for id in d.get("banned", []):
		banned.append(str(id))
	banned_weapons = banned
	weapon_cooldowns = DEFAULT_COOLDOWNS.duplicate()
	var cds: Dictionary = d.get("cooldowns", {})
	for k in cds:
		weapon_cooldowns[str(k)] = float(cds[k])
	weapon_streak_required = DEFAULT_STREAK_REQUIRED.duplicate()
	var streaks: Dictionary = d.get("streak", {})
	for k in streaks:
		weapon_streak_required[str(k)] = int(streaks[k])
	if d.has("custom"):
		rules_customized = bool(d["custom"])
	else:
		rules_customized = not rules_match_defaults()
	set_host_match(str(d.get("mode", "ffa")), str(d.get("map", "voxel")))


## Hôte : applique une config (ou les défauts) avant le départ.
func set_host_rules(banned: Array, cooldowns: Dictionary, streak: Dictionary) -> void:
	var clean_banned: Array = []
	for id in banned:
		var sid := str(id)
		if WEAPON_IDS.has(sid) and not clean_banned.has(sid):
			clean_banned.append(sid)
	# Au moins une arme doit rester libre.
	if clean_banned.size() >= WEAPON_IDS.size():
		clean_banned.erase("pan")
	banned_weapons = clean_banned
	weapon_cooldowns = DEFAULT_COOLDOWNS.duplicate()
	for k in cooldowns:
		var sid := str(k)
		if WEAPON_IDS.has(sid):
			weapon_cooldowns[sid] = clampf(float(cooldowns[k]), 0.05, 30.0)
	weapon_streak_required = DEFAULT_STREAK_REQUIRED.duplicate()
	for k in streak:
		var sid := str(k)
		if WEAPON_IDS.has(sid):
			weapon_streak_required[sid] = clampi(int(streak[k]), 0, 50)
	rules_customized = not rules_match_defaults()
	rules_changed.emit()


func unlock_signature(peer_id: int) -> String:
	var bits := ""
	for id in WEAPON_IDS:
		bits += "1" if is_weapon_unlocked_for(peer_id, id) else "0"
	return bits


## Fin de round (serveur) : range les scores du round dans l'historique.
func archive_round() -> void:
	var snapshot := {}
	for peer_id in player_stats:
		snapshot[peer_id] = {"kills": int(player_stats[peer_id]["kills"]), "deaths": int(player_stats[peer_id]["deaths"]), "crown": crown_points(peer_id)}
	round_history.append(snapshot)


## Début de round : les scores repartent de zéro.
func begin_round_stats() -> void:
	for peer_id in player_stats:
		player_stats[peer_id]["kills"] = 0
		player_stats[peer_id]["deaths"] = 0
		player_stats[peer_id]["crown"] = 0.0


func ratio(kills: int, deaths: int) -> float:
	return float(kills) / float(maxi(deaths, 1))


## Scores d'un duelliste à un round achevé (indice à partir de 0).
func get_round_score(peer_id: int, round_index: int) -> Dictionary:
	if round_index < 0 or round_index >= round_history.size():
		return {"kills": 0, "deaths": 0}
	return round_history[round_index].get(peer_id, {"kills": 0, "deaths": 0})


## Moyenne des ratios des rounds achevés : c'est elle qui désigne le vainqueur.
func get_average_kd(peer_id: int) -> float:
	if round_history.is_empty():
		return 0.0
	var total := 0.0
	for i in round_history.size():
		var s := get_round_score(peer_id, i)
		total += ratio(s["kills"], s["deaths"])
	return total / round_history.size()


## Cumul sur les rounds achevés : {"kills", "deaths"}.
func get_totals(peer_id: int) -> Dictionary:
	var totals := {"kills": 0, "deaths": 0}
	for i in round_history.size():
		var s := get_round_score(peer_id, i)
		totals["kills"] += s["kills"]
		totals["deaths"] += s["deaths"]
	return totals


## Secondes passées couronné, pendant le round en cours.
func crown_points(peer_id: int) -> int:
	return floori(float(player_stats.get(peer_id, {}).get("crown", 0.0)))


## Points de couronne cumulés sur les rounds achevés.
func get_total_crown(peer_id: int) -> int:
	var total := 0
	for i in round_history.size():
		total += int(get_round_score(peer_id, i).get("crown", 0))
	return total


func ensure_player(peer_id: int) -> void:
	if player_stats.has(peer_id):
		if not player_stats[peer_id].has("unlocked"):
			player_stats[peer_id]["unlocked"] = []
		return
	player_stats[peer_id] = {
		"kills": 0,
		"deaths": 0,
		"kill_streak": 0,
		"has_portal": false,
		"crown": 0.0,
		"unlocked": [],
		"name": NetworkManager.player_names.get(peer_id, "Duelliste %d" % peer_id),
	}


func get_kd(peer_id: int) -> float:
	ensure_player(peer_id)
	var s: Dictionary = player_stats[peer_id]
	return ratio(int(s["kills"]), int(s["deaths"]))


func register_kill(killer_id: int, victim_id: int) -> void:
	ensure_player(victim_id)
	player_stats[victim_id]["deaths"] += 1
	player_stats[victim_id]["kill_streak"] = 0
	if killer_id == victim_id or killer_id == 0:
		return  # trépas sans adversaire : nulle querelle à créditer

	ensure_player(killer_id)
	player_stats[killer_id]["kills"] += 1
	player_stats[killer_id]["kill_streak"] += 1
	_grant_streak_weapons(killer_id)


func _grant_streak_weapons(peer_id: int) -> void:
	var s: Dictionary = player_stats[peer_id]
	var streak: int = int(s["kill_streak"])
	if not s.has("unlocked"):
		s["unlocked"] = []
	for id in WEAPON_IDS:
		if is_weapon_banned(id):
			continue
		var need := get_streak_required(id)
		if need <= 0 or streak < need:
			continue
		if id == "portal":
			s["has_portal"] = true
		elif not s["unlocked"].has(id):
			s["unlocked"].append(id)


## La Couronne : le plus de points au total ; à égalité, querelles puis trépas.
func _crown_winner() -> int:
	var ids: Array = player_stats.keys()
	if ids.is_empty():
		return -1
	ids.sort_custom(func(a, b):
		var ta := get_totals(a)
		var tb := get_totals(b)
		if get_total_crown(a) != get_total_crown(b):
			return get_total_crown(a) > get_total_crown(b)
		if ta["kills"] != tb["kills"]:
			return ta["kills"] > tb["kills"]
		return ta["deaths"] < tb["deaths"])
	return ids[0]


## Vainqueur de la partie : meilleure moyenne des ratios sur les rounds joués ;
## à égalité, le plus de querelles au total, puis le moins de trépas.
func get_winner_id() -> int:
	if is_crown():
		return _crown_winner()
	var best_id := -1
	var best_avg := -1.0
	var best_kills := -1
	var best_deaths := 999999
	for peer_id in player_stats:
		var avg := get_average_kd(peer_id)
		var totals := get_totals(peer_id)
		var kills: int = totals["kills"]
		var deaths: int = totals["deaths"]
		if avg > best_avg + 0.00001 \
				or (is_equal_approx(avg, best_avg) and kills > best_kills) \
				or (is_equal_approx(avg, best_avg) and kills == best_kills and deaths < best_deaths):
			best_avg = avg
			best_kills = kills
			best_deaths = deaths
			best_id = peer_id
	return best_id
