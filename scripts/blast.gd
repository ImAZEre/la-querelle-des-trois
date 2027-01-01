extends RefCounted
## Souffle d'une explosion (serveur seulement) : duellistes, boss, grenades et mines
## voisines. Partagé par les projectiles et les mines.

const KNOCK_FORCE := 20.0
const SELF_RATIO := 0.4          ## on se roussit soi-même, sans plus
const CHAIN_RADIUS_RATIO := 0.6  ## part du rayon qui fait sauter les engins voisins


static func apply(source: Node3D, radius: float, damage: float, attacker_id: int) -> void:
	var tree := source.get_tree()
	var pos := source.global_position
	for p in tree.get_nodes_in_group("players"):
		if p.dead:
			continue
		# En co-op, on ne souffle pas ses alliés.
		if GameState.is_coop() and attacker_id != 0 and p.peer_id != attacker_id:
			continue
		var to_p: Vector3 = p.global_position + Vector3.UP * 0.95 - pos
		var dist := to_p.length()
		if dist > radius:
			continue
		var falloff := 1.0 - dist / radius
		var dir := to_p / dist if dist > 0.05 else Vector3.UP
		var dmg := damage * falloff
		if p.peer_id == attacker_id:
			dmg *= SELF_RATIO
		p.server_damage(dmg, attacker_id)
		p.server_knock((dir + Vector3.UP * 0.35) * KNOCK_FORCE * falloff, attacker_id)
	if attacker_id != 0:
		for boss in tree.get_nodes_in_group("bosses"):
			var gap: float = boss.surface_distance(pos)
			if gap < radius:
				boss.server_hit(damage * (1.0 - gap / radius), attacker_id)
	# Le souffle emporte aussi les engins voisins : ils sautent à l'instant suivant.
	for other in tree.get_nodes_in_group("projectiles"):
		if other != source and other.kind == "grenade" and other.is_live() \
				and other.global_position.distance_to(pos) <= radius * CHAIN_RADIUS_RATIO:
			other.detonate.call_deferred()
	for mine in tree.get_nodes_in_group("mines"):
		if mine != source and mine.is_live() and mine.global_position.distance_to(pos) <= radius * CHAIN_RADIUS_RATIO:
			mine.detonate.call_deferred()
