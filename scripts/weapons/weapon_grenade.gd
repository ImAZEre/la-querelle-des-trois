extends WeaponBase
## L'Orbe à Retardement : grenade rebondissante à mèche. Usage second (ou la touche
## « Poser une mine ») : une mine au sol, devant soi.

const THROW_SPEED := 18.0
const FUSE := 2.2
const DAMAGE := 135.0
const RADIUS := 6.0


func _init() -> void:
	weapon_id = "grenade"
	cooldown = 1.1
	damage = DAMAGE


func _primary_fire() -> bool:
	var dir := get_aim_direction()
	owner_player.call_server(&"request_spawn_projectile", [
		"grenade",
		get_muzzle_origin() + dir * 1.2,
		dir * THROW_SPEED + Vector3.UP * 4.0,
		{"damage": DAMAGE, "radius": RADIUS, "fuse": FUSE, "bounce": true},
	])
	return true


func _alt_fire() -> bool:
	var spot: Vector3 = owner_player.find_mine_spot()
	if not spot.is_finite():
		return false  # pas de sol sous les pieds : rien n'est dépensé
	owner_player.call_server(&"request_place_mine", [spot])
	return true
