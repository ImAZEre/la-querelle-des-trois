extends WeaponBase
## L'Insectoglaive : mêlée rapide et voltige. Clic gauche : estocade (avec un petit
## rebond si l'on est en l'air). Clic droit : bond de voltige.
## Les manœuvres aériennes sont comptées et se rechargent en touchant le sol.

const MELEE_DAMAGE := 18.0
const MELEE_RANGE := 4.2
const MELEE_KNOCK := 8.0
const AIR_HOP := 9.0
const VAULT := 15.0
const MAX_AIR_MOVES := 3

var _air_moves: int = 0


func _init() -> void:
	weapon_id = "insectoglave"
	cooldown = 0.35
	damage = MELEE_DAMAGE


func _process(delta: float) -> void:
	super(delta)
	if owner_player and owner_player.is_on_floor():
		_air_moves = 0


func _primary_fire() -> bool:
	owner_player.call_server(&"request_melee_hit", [MELEE_RANGE, MELEE_DAMAGE, MELEE_KNOCK, weapon_id])
	if not owner_player.is_on_floor() and _air_moves < MAX_AIR_MOVES:
		_air_moves += 1
		var dir := get_aim_direction()
		owner_player.dash(Vector3(dir.x, 0.0, dir.z) * 4.0 + Vector3.UP * AIR_HOP)
	return true


func _alt_fire() -> bool:
	if _air_moves >= MAX_AIR_MOVES:
		return false
	_air_moves += 1
	var dir := get_aim_direction()
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	owner_player.dash(flat * VAULT * 0.6 + Vector3.UP * VAULT)
	return true
