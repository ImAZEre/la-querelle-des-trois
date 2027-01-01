extends RefCounted
## Isole un script de test du jeu réel : il n'écrit ni les touches ni les réglages
## du joueur, et s'annonce sur un autre port que les vrais Salons (ainsi un test ne
## paraît jamais dans la liste d'une partie en cours sur le réseau).

const TEST_DISCOVERY_PORT := 7798


static func isolate(root: Node) -> void:
	root.get_node("NetworkManager").discovery_port = TEST_DISCOVERY_PORT
	root.get_node("Controls").save_path = ""
	root.get_node("Sfx").settings_path = ""
	var updater: Node = root.get_node("Updater")
	updater.update_dir = "user://maj_test"
	updater.allow_restart = false
	updater.mute = false
