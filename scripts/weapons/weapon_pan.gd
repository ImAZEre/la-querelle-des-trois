extends WeaponBase
## La Poêle à frire : nul dégât, mais un recul prodigieux.

const KNOCKBACK := 28.0
const RANGE := 6.5  ## les autres armes de mêlée restent autour de 4 m


func _init() -> void:
	weapon_id = "pan"
	cooldown = 0.55


func _primary_fire() -> bool:
	owner_player.call_server(&"request_melee_hit", [RANGE, 0.0, KNOCKBACK, weapon_id])
	return true
