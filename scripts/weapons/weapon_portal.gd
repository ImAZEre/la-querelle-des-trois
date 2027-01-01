extends WeaponBase
## Le Fusil à Portails : clic gauche pose l'entrée (bleue), clic droit la sortie (orangée).

const REACH := 90.0


func _init() -> void:
	weapon_id = "portal"
	cooldown = 0.35


func _primary_fire() -> bool:
	owner_player.call_server(&"request_place_portal", [0, get_muzzle_origin(), get_aim_direction(), REACH])
	return true


func _alt_fire() -> bool:
	owner_player.call_server(&"request_place_portal", [1, get_muzzle_origin(), get_aim_direction(), REACH])
	return true
