extends WeaponBase
## La Pioche des Architectes : clic gauche mine un bloc, clic droit en pose un.

const REACH := 10.0


func _init() -> void:
	weapon_id = "pickaxe"
	cooldown = 0.25


func _primary_fire() -> bool:
	owner_player.call_server(&"request_voxel_action", [false, get_muzzle_origin(), get_aim_direction(), REACH])
	return true


func _alt_fire() -> bool:
	owner_player.call_server(&"request_voxel_action", [true, get_muzzle_origin(), get_aim_direction(), REACH])
	return true
