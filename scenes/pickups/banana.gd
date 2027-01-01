extends Area3D
## La Banane Curative : rend de la vitalité au duelliste blessé qui la foule.

const HEAL_AMOUNT := 35.0

var banana_id: int = 0
var _visual: Node3D
var _time: float = 0.0


func _ready() -> void:
	collision_layer = 8
	collision_mask = 2
	monitoring = true
	_visual = Node3D.new()
	add_child(_visual)
	# Un arc de cinq tronçons, bouts bruns.
	var peel: Material = Tex.mat("banane", Color.WHITE, Tex.BOX_UV)
	var tip: Material = Tex.mat("", Color(0.35, 0.22, 0.08))
	for i in 5:
		var angle := lerpf(-1.0, 1.0, i / 4.0)
		var seg := MeshInstance3D.new()
		var box := BoxMesh.new()
		var thick := 0.42 if absi(i - 2) < 2 else 0.3
		box.size = Vector3(0.52, thick, thick)
		seg.mesh = box
		seg.position = Vector3(sin(angle), 1.0 - cos(angle), 0.0) * 1.1
		seg.rotation.z = angle
		seg.material_override = peel
		_visual.add_child(seg)
	for side in [-1.0, 1.0]:
		var cap := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.2, 0.18, 0.18)
		cap.mesh = box
		var angle: float = side * 1.25
		cap.position = Vector3(sin(angle), 1.0 - cos(angle), 0.0) * 1.1
		cap.rotation.z = angle
		cap.material_override = tip
		_visual.add_child(cap)


func _process(delta: float) -> void:
	_time += delta
	_visual.rotation.y += delta * 1.8
	_visual.position.y = 0.15 + sin(_time * 2.5) * 0.18


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	for body in get_overlapping_bodies():
		if body.is_in_group("players") and not body.dead and body.health < GameState.max_health_of(body.peer_id):
			body.server_heal(HEAL_AMOUNT)
			var world := get_tree().get_first_node_in_group("game_world")
			if world:
				world.despawn_banana(banana_id)
			set_physics_process(false)
			return
