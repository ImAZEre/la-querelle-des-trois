extends WeaponBase
## Le Tromblon Explosif : roquette à dégâts de zone.

const PROJECTILE_SPEED := 32.0
const EXPLOSION_DAMAGE := 55.0
const EXPLOSION_RADIUS := 6.5


func _init() -> void:
	weapon_id = "bazooka"
	cooldown = 1.4
	damage = EXPLOSION_DAMAGE


func _primary_fire() -> bool:
	var dir := get_aim_direction()
	owner_player.call_server(&"request_spawn_projectile", [
		"rocket",
		get_muzzle_origin() + dir * 1.4,
		dir * PROJECTILE_SPEED,
		{"damage": EXPLOSION_DAMAGE, "radius": EXPLOSION_RADIUS},
	])
	return true
