class_name WeaponBase
extends Node
## Logique d'une arme (cadence, tir). L'apparence est gérée par WeaponVisuals.
## Ne s'exécute réellement que sur le poste du joueur qui la porte.

@export var weapon_id: String = "pan"
@export var display_name: String = "Arme"
@export var cooldown: float = 0.5
@export var damage: float = 0.0

var owner_player: CharacterBody3D
var _cooldown_left: float = 0.0
var _cooldown_total: float = 0.0  ## durée de la recharge en cours (les faveurs la raccourcissent)


func setup(player: CharacterBody3D) -> void:
	owner_player = player
	display_name = GameState.WEAPON_NAMES.get(weapon_id, display_name)
	cooldown = GameState.get_weapon_cooldown(weapon_id)


func _process(delta: float) -> void:
	if _cooldown_left > 0.0:
		_cooldown_left -= delta


func can_fire() -> bool:
	return _cooldown_left <= 0.0 and owner_player != null and owner_player.is_multiplayer_authority()


## Temps restant avant de pouvoir servir à nouveau (secondes).
func cooldown_left() -> float:
	return maxf(_cooldown_left, 0.0)


## 1 = tout juste servi, 0 = prêt. Pour l'overlay de la barre d'armes.
func cooldown_ratio() -> float:
	if _cooldown_total <= 0.001:
		return 0.0
	return clampf(_cooldown_left / _cooldown_total, 0.0, 1.0)


## Tente un tir ; renvoie vrai si l'arme a effectivement servi.
func try_fire(alt: bool = false) -> bool:
	if not can_fire():
		return false
	var used := _alt_fire() if alt else _primary_fire()
	if used:
		_cooldown_total = cooldown
		if weapon_id == "firework" and GameState.is_crown() and GameState.crown_holder == owner_player.peer_id:
			_cooldown_total *= GameState.CROWN_FIREWORK_COOLDOWN_MULT
		if GameState.has_favor(owner_player.peer_id, "cadence"):
			_cooldown_total *= GameState.FAVOR_COOLDOWN_MULT
		_cooldown_left = _cooldown_total
	return used


func _primary_fire() -> bool:
	return false


func _alt_fire() -> bool:
	return _primary_fire()


func get_muzzle_origin() -> Vector3:
	return owner_player.get_aim_origin()


func get_aim_direction() -> Vector3:
	return owner_player.get_aim_direction()
