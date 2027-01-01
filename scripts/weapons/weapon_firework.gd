extends WeaponBase
## Le Fusée-Festin : propulse son porteur fort haut dans les airs.

const BOOST := 30.0  ## environ 17 m d'ascension


func _init() -> void:
	weapon_id = "firework"
	cooldown = 2.5


func _primary_fire() -> bool:
	owner_player.launch_up(BOOST)
	return true
