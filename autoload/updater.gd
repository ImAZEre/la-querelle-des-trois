extends Node
## Version du jeu et mise à jour par le réseau local.
##
## Quand un invité se présente à un Salon, les deux postes comparent leurs versions
## AVANT toute autre chose. Si l'hôte possède une version plus récente, il transmet
## son fichier de jeu (.pck) à l'invité, qui l'enregistre dans son dossier personnel
## (user://maj), l'installe à la place de celui posé à côté de l'exécutable, redémarre
## et regagne le Salon tout seul. L'exécutable, lui, ne change pas.
## (Jusqu'à la V1.4, le jeu redémarrait avec l'option --main-pack, que les binaires
## officiels de Godot refusent : ces versions-là ne savent pas se mettre à jour.)
##
## Publier une version : monter `config/version` dans project.godot, puis lancer
## ./publier.sh. Il suffit ensuite que le détenteur de la nouvelle version ouvre le
## Salon : les autres la reçoivent en le rejoignant.
##
## Confiance : l'invité exécute le jeu que lui envoie l'hôte. C'est voulu, pour un
## jeu qui se joue entre amis ; ne rejoignez pas le Salon d'un inconnu.
##
## ATTENTION — PROTOCOLE FIGÉ. Les quatre méthodes RPC de ce script (hello, verdict,
## request_chunks, chunk) doivent garder à jamais ce nom et cette signature, et l'on
## ne doit ni en ajouter ni en retirer : c'est par elles qu'une ancienne version et
## une nouvelle se parlent encore. Toute donnée nouvelle passe par les dictionnaires.

## Invité : même version que l'hôte, il peut entrer au Salon.
signal admitted
## Invité : refus définitif (le message dit pourquoi).
signal refused(message: String)
## Invité : l'hôte propose une version plus récente ; attendre Accepter / Refuser.
signal update_offered(host_version: String, size: int)
## Invité : avancement (texte + proportion 0..1, ou -1 si hors transfert).
signal progress(message: String, ratio: float)
## Invité : mise à jour reçue et vérifiée ; le jeu va redémarrer (il reste ouvert
## jusqu'à la relance, avec la barre à 100 %).
signal update_ready(version: String)
## Hôte : fait notable au sujet d'un visiteur (mis à jour, éconduit…).
signal host_notice(message: String)
## Hôte : ce visiteur a la bonne version.
signal peer_admitted(peer_id: int)
## Hôte : ce visiteur doit être déconnecté.
signal peer_dismissed(peer_id: int)

const PROTOCOL := 1
const BUILD_INFO := "res://build_info.cfg"
const PACK_NAME := "LaQuerelleDesTrois.pck"
const CHUNK_SIZE := 32768          ## octets par morceau transmis
const BATCH := 8                   ## morceaux demandés à la fois
const HELLO_TIMEOUT := 4.0         ## sans nouvelles de l'autre poste : c'est une version d'avant la V1.0
const OFFER_TIMEOUT := 120.0       ## temps laissé pour accepter ou refuser la mise à jour
const TRANSFER_TIMEOUT := 15.0     ## silence toléré pendant une transmission
const DISMISS_DELAY := 2.0         ## laisse au visiteur éconduit le temps de lire le verdict
const MAX_PACK_SIZE := 1 << 30
const MAX_ATTEMPTS := 2            ## relances sur une mise à jour avant de l'abandonner
const REJOIN_VALIDITY := 90        ## secondes pendant lesquelles on regagne le Salon après redémarrage
## Fichiers qui font le jeu : leur empreinte identifie une version sans équivoque.
const FINGERPRINT_EXTENSIONS: Array[String] = ["gd", "tscn", "tres", "godot", "gdshader", "svg", "png", "wav", "ogg", "glb", "ttf"]
const FINGERPRINT_SKIP: Array[String] = ["build"]

## Numéro de version, tel qu'écrit dans project.godot (« 1.0 »).
var version: String = "0"
## Date de publication (heure Unix) : départage deux publications d'un même numéro.
var stamp: int = 0
## Empreinte du contenu du jeu : deux postes de même empreinte ont le même jeu.
var build_id: String = ""
## Vrai si l'on joue depuis les sources et qu'elles ont changé depuis la dernière publication.
var dev: bool = false
## Fichier .pck que ce poste peut transmettre (vide : aucun).
var pack_path: String = ""
## Vrai si ce poste sait s'appliquer une mise à jour (jeu exporté).
var can_self_update: bool = false
## Hôte : faux une fois la Querelle engagée, on n'admet plus personne.
var lobby_open: bool = true

## Réglages pour les tests.
var update_dir: String = "user://maj"
var allow_restart: bool = true
var mute: bool = false             ## se tait comme une version d'avant la V1.0

var _guests: Dictionary = {}       ## hôte : peer_id -> {state, deadline, name, file}
var _client: Dictionary = {}       ## invité : poignée de main ou transmission en cours
var _pack_md5: String = ""
var _pack_md5_of: String = ""


func _ready() -> void:
	version = str(ProjectSettings.get_setting("application/config/version", "0"))
	var recorded_stamp := 0
	var recorded_print := ""
	var cfg := ConfigFile.new()
	if cfg.load(BUILD_INFO) == OK:
		recorded_stamp = int(cfg.get_value("publication", "stamp", 0))
		recorded_print = str(cfg.get_value("publication", "fingerprint", ""))
	if OS.has_feature("template"):
		# Jeu exporté : son identité est celle qu'on a scellée dans le .pck à la publication.
		build_id = recorded_print if not recorded_print.is_empty() else "V" + version
		stamp = recorded_stamp
		can_self_update = true
		pack_path = _running_pack()
		_check_pending_update()
	else:
		# Depuis les sources : l'identité se calcule sur les fichiers eux-mêmes.
		build_id = compute_fingerprint()
		dev = build_id != recorded_print
		stamp = int(Time.get_unix_time_from_system()) if dev else recorded_stamp
		var built := ProjectSettings.globalize_path("res://build/" + PACK_NAME)
		pack_path = built if not dev and FileAccess.file_exists(built) else ""


func _process(_delta: float) -> void:
	if _guests.is_empty() and _client.is_empty():
		return
	var now := _now()
	for id in _guests.keys():
		var g: Dictionary = _guests[id]
		if g["state"] == "ok" or now < float(g["deadline"]):
			continue
		if g["state"] == "wait":
			host_notice.emit("Un visiteur muni d'une version antérieure à la V1.0 a été éconduit : il lui faut d'abord l'archive de la %s." % label())
		elif g["state"] == "transfer":
			host_notice.emit("La transmission de la mise à jour à %s s'est interrompue." % g["name"])
		_guests.erase(id)
		peer_dismissed.emit(id)
	if not _client.is_empty() and now >= float(_client["deadline"]):
		if _client["state"] == "hello":
			_client_fail("Ce Salon est tenu avec une version antérieure à la V1.0, qui ignore les mises à jour. Que le détenteur de la version la plus récente ouvre le Salon.")
		elif _client["state"] == "offer":
			_client_fail("Vous n'avez ni accepté ni refusé la mise à jour à temps.")
		else:
			_client_fail("La transmission de la mise à jour s'est interrompue. Présentez-vous de nouveau au Salon.")


# --- Identité ----------------------------------------------------------------

## « V1.0 », suivi d'une mention pour une copie de travail non publiée.
func label() -> String:
	return "V%s%s" % [version, " (copie de travail)" if dev else ""]


func local_info() -> Dictionary:
	return {
		"protocol": PROTOCOL,
		"version": version,
		"stamp": stamp,
		"id": build_id,
		"self_update": can_self_update,
		"in_place": true,  # sait installer le .pck à côté de l'exécutable (V1.5 et suivantes)
	}


## Compare deux numéros de version (« 1.0 », « 1.10.2 »…) : -1, 0 ou 1.
static func compare_versions(a: String, b: String) -> int:
	var pa := a.split(".")
	var pb := b.split(".")
	for i in maxi(pa.size(), pb.size()):
		var na := int(pa[i]) if i < pa.size() else 0
		var nb := int(pb[i]) if i < pb.size() else 0
		if na != nb:
			return -1 if na < nb else 1
	return 0


## Ordre de deux publications : le numéro d'abord, la date ensuite.
static func compare_builds(version_a: String, stamp_a: int, version_b: String, stamp_b: int) -> int:
	var c := compare_versions(version_a, version_b)
	if c != 0:
		return c
	return 0 if stamp_a == stamp_b else (-1 if stamp_a < stamp_b else 1)


## Empreinte des fichiers du jeu (depuis les sources seulement).
func compute_fingerprint() -> String:
	var files: PackedStringArray = []
	_collect("res://", files)
	files.sort()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	for path in files:
		ctx.update(path.to_utf8_buffer())
		ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


func _collect(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for sub in dir.get_directories():
		if dir_path == "res://" and FINGERPRINT_SKIP.has(sub):
			continue
		if not sub.begins_with("."):
			_collect(dir_path.path_join(sub), out)
	for file in dir.get_files():
		if FINGERPRINT_EXTENSIONS.has(file.get_extension().to_lower()):
			out.append(dir_path.path_join(file))


# --- Hôte --------------------------------------------------------------------

## Un poste vient de se connecter : on attend qu'il décline sa version.
func host_track(peer_id: int) -> void:
	_guests[peer_id] = {"state": "wait", "deadline": _now() + HELLO_TIMEOUT, "name": "Un visiteur", "file": null}


func host_forget(peer_id: int) -> void:
	_guests.erase(peer_id)


func is_admitted(peer_id: int) -> bool:
	return _guests.has(peer_id) and _guests[peer_id]["state"] == "ok"


## Oublie toute poignée de main et toute transmission en cours (hôte comme invité).
func reset() -> void:
	_guests.clear()
	_abort_client()
	lobby_open = true


## Invité → hôte : « voici ma version ».
@rpc("any_peer", "call_remote", "reliable")
func hello(info: Dictionary) -> void:
	if not multiplayer.is_server() or mute:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _guests.has(id):
		host_track(id)
	var g: Dictionary = _guests[id]
	if g["state"] != "wait":
		return
	var guest_name := str(info.get("name", "")).strip_edges().left(24)
	if not guest_name.is_empty():
		g["name"] = guest_name
	var their_version := str(info.get("version", "0"))
	var answer := {"status": "ok", "version": version, "stamp": stamp, "id": build_id}

	if not lobby_open:
		answer["status"] = "busy"
	elif str(info.get("id", "")) == build_id:
		g["state"] = "ok"
		verdict.rpc_id(id, answer)
		peer_admitted.emit(id)
		return
	elif compare_builds(their_version, int(info.get("stamp", 0)), version, stamp) > 0:
		answer["status"] = "host_older"
		host_notice.emit("%s possède une version plus récente (V%s) que la vôtre (%s) : laissez-lui ouvrir le Salon, vous la recevrez en le rejoignant." % [g["name"], their_version, label()])
	elif not bool(info.get("self_update", false)):
		answer["status"] = "manual"
		host_notice.emit("%s joue depuis les sources, en V%s : il lui faut les mettre à jour à la main." % [g["name"], their_version])
	elif not bool(info.get("in_place", false)):
		# V1.0 à V1.4 : elles recevraient le fichier, mais ne redémarreraient pas dessus.
		# Elles affichent le champ « version » tel quel : on y glisse la marche à suivre.
		answer["status"] = "archive"
		answer["version"] = "%s, à installer avec son archive complète" % version
		host_notice.emit("%s joue en V%s, qui ne sait pas se mettre à jour : donnez-lui l'archive complète de la %s." % [g["name"], their_version, label()])
	elif pack_path.is_empty() or not FileAccess.file_exists(pack_path):
		answer["status"] = "unavailable"
		host_notice.emit("%s a une version plus ancienne (V%s), mais la vôtre n'est pas publiée : lancez ./publier.sh, puis rouvrez le Salon." % [g["name"], their_version])
	else:
		var file := FileAccess.open(pack_path, FileAccess.READ)
		if file == null:
			answer["status"] = "unavailable"
		else:
			answer["status"] = "update"
			answer["size"] = file.get_length()
			answer["md5"] = _host_pack_md5()
			answer["chunk"] = CHUNK_SIZE
			g["state"] = "transfer"
			g["file"] = file
			g["deadline"] = _now() + TRANSFER_TIMEOUT
			host_notice.emit("%s (V%s) reçoit votre version (%s) ; il reviendra de lui-même, le jeu relancé." % [g["name"], their_version, label()])
	if answer["status"] != "update":
		g["state"] = "out"
		g["deadline"] = _now() + DISMISS_DELAY
	verdict.rpc_id(id, answer)


## Invité → hôte : « envoyez-moi `count` morceaux à partir du n° `first` ».
@rpc("any_peer", "call_remote", "reliable")
func request_chunks(first: int, count: int) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _guests.has(id) or _guests[id]["state"] != "transfer":
		return
	var g: Dictionary = _guests[id]
	var file: FileAccess = g["file"]
	var total := ceili(file.get_length() / float(CHUNK_SIZE))
	if first < 0 or first >= total:
		return
	g["deadline"] = _now() + TRANSFER_TIMEOUT
	for index in range(first, mini(first + clampi(count, 1, BATCH), total)):
		file.seek(index * CHUNK_SIZE)
		chunk.rpc_id(id, index, file.get_buffer(CHUNK_SIZE))
		if index == total - 1:
			# Tout est parti : le visiteur se retire de lui-même pour redémarrer.
			g["state"] = "out"
			g["file"] = null
			g["deadline"] = _now() + TRANSFER_TIMEOUT


func _host_pack_md5() -> String:
	if _pack_md5_of != pack_path:
		_pack_md5 = FileAccess.get_md5(pack_path)
		_pack_md5_of = pack_path
	return _pack_md5


# --- Invité ------------------------------------------------------------------

## À peine connecté, l'invité décline sa version. `context` : {name, address, port}.
func begin_handshake(context: Dictionary) -> void:
	_abort_client()
	_client = {"state": "hello", "deadline": _now() + HELLO_TIMEOUT, "context": context}
	if mute:
		return
	var info := local_info()
	info["name"] = str(context.get("name", ""))
	hello.rpc_id(1, info)


## Hôte → invité : admis, mis à jour, ou éconduit.
@rpc("authority", "call_remote", "reliable")
func verdict(answer: Dictionary) -> void:
	if multiplayer.get_remote_sender_id() != 1 or _client.is_empty() or _client["state"] != "hello":
		return
	var theirs := "V" + str(answer.get("version", "?"))
	match str(answer.get("status", "")):
		"ok":
			_client.clear()
			admitted.emit()
		"update":
			# On propose ; c'est le joueur qui décide (Accepter / Refuser).
			_client["state"] = "offer"
			_client["offer"] = answer
			_client["deadline"] = _now() + OFFER_TIMEOUT
			progress.emit("L'hôte vous propose la V%s (%s)." % [
				str(answer.get("version", "?")), String.humanize_size(int(answer.get("size", 0))),
			], -1.0)
			update_offered.emit(str(answer.get("version", "?")), int(answer.get("size", 0)))
		"host_older":
			_client_fail("Votre version (%s) est plus récente que celle de l'hôte (%s). Ouvrez vous-même le Salon : l'hôte la recevra en vous rejoignant." % [label(), theirs])
		"manual":
			_client_fail("L'hôte joue en %s et vous en %s, depuis les sources : mettez-les à jour à la main." % [theirs, label()])
		"unavailable":
			_client_fail("L'hôte joue une version (%s) qu'il ne peut vous transmettre, faute de l'avoir publiée. Qu'il la publie, puis rouvre le Salon." % theirs)
		"busy":
			_client_fail("La Querelle est déjà engagée dans ce Salon : revenez au prochain.")
		_:
			_client_fail("L'hôte (%s) vous a éconduit pour une raison que votre version (%s) ne comprend pas." % [theirs, label()])


## Le joueur accepte la mise à jour proposée par l'hôte.
func accept_update() -> void:
	if _client.get("state") != "offer":
		return
	var answer: Dictionary = _client.get("offer", {})
	_client.erase("offer")
	_begin_download(answer)


## Le joueur refuse : on coupe, le salon renvoie au menu d'accueil.
func refuse_update() -> void:
	if _client.get("state") != "offer":
		return
	_client_fail("Vous avez décliné la mise à jour.")


func _begin_download(answer: Dictionary) -> void:
	var size := int(answer.get("size", 0))
	var chunk_size := int(answer.get("chunk", CHUNK_SIZE))
	var their_version := str(answer.get("version", "0"))
	var their_stamp := int(answer.get("stamp", 0))
	if not can_self_update:
		_client_fail("L'hôte joue en V%s et vous en %s, depuis les sources : mettez-les à jour à la main." % [their_version, label()])
		return
	if size <= 0 or size > MAX_PACK_SIZE or chunk_size < 1024 or chunk_size > (1 << 20) \
			or str(answer.get("md5", "")).length() != 32 \
			or compare_builds(their_version, their_stamp, version, stamp) < 0:
		_client_fail("L'hôte propose une mise à jour irrecevable ; elle est refusée.")
		return
	DirAccess.make_dir_recursive_absolute(update_dir)
	var file := FileAccess.open(_tmp_path(), FileAccess.WRITE)
	if file == null:
		_client_fail("Impossible d'écrire la mise à jour dans votre dossier personnel.")
		return
	_client["state"] = "transfer"
	_client["file"] = file
	_client["size"] = size
	_client["chunk"] = chunk_size
	_client["total"] = ceili(size / float(chunk_size))
	_client["next"] = 0
	_client["md5"] = str(answer["md5"])
	_client["version"] = their_version
	_client["stamp"] = their_stamp
	_client["id"] = str(answer.get("id", ""))
	_client["deadline"] = _now() + TRANSFER_TIMEOUT
	_report_progress()
	request_chunks.rpc_id(1, 0, BATCH)


## Hôte → invité : un morceau du fichier de jeu.
@rpc("authority", "call_remote", "reliable")
func chunk(index: int, data: PackedByteArray) -> void:
	if multiplayer.get_remote_sender_id() != 1 or _client.is_empty() or _client["state"] != "transfer":
		return
	if index != int(_client["next"]) or data.size() > int(_client["chunk"]):
		return
	var file: FileAccess = _client["file"]
	file.store_buffer(data)
	_client["next"] = index + 1
	_client["deadline"] = _now() + TRANSFER_TIMEOUT
	_report_progress()
	if index + 1 >= int(_client["total"]):
		_finish_download()
	elif (index + 1) % BATCH == 0:
		request_chunks.rpc_id(1, index + 1, BATCH)


func _report_progress() -> void:
	var total: int = maxi(int(_client["size"]), 1)
	var done := mini(int(_client["next"]) * int(_client["chunk"]), total)
	var ratio := clampf(float(done) / float(total), 0.0, 1.0)
	progress.emit("Téléchargement de la V%s (%s)…" % [
		_client["version"], String.humanize_size(total),
	], ratio)


func _finish_download() -> void:
	var file: FileAccess = _client["file"]
	file.close()
	_client["file"] = null
	var tmp := _tmp_path()
	if FileAccess.get_md5(tmp) != str(_client["md5"]):
		_client_fail("La mise à jour est arrivée altérée ; elle est écartée. Présentez-vous de nouveau au Salon.")
		return
	var file_name := "querelle_%d.pck" % int(_client["stamp"])
	var final_path := update_dir.path_join(file_name)
	if FileAccess.file_exists(final_path):
		DirAccess.remove_absolute(final_path)
	if DirAccess.rename_absolute(tmp, final_path) != OK:
		_client_fail("Impossible d'enregistrer la mise à jour dans votre dossier personnel.")
		return
	var cfg := ConfigFile.new()
	cfg.set_value("maj", "file", file_name)
	cfg.set_value("maj", "version", _client["version"])
	cfg.set_value("maj", "stamp", _client["stamp"])
	cfg.set_value("maj", "id", _client["id"])
	cfg.set_value("maj", "md5", _client["md5"])
	cfg.set_value("maj", "attempts", 0)
	cfg.save(_info_path())
	# De quoi regagner le Salon sitôt le jeu relancé.
	var context: Dictionary = _client["context"]
	var rejoin := ConfigFile.new()
	rejoin.set_value("reprise", "address", str(context.get("address", "")))
	rejoin.set_value("reprise", "port", int(context.get("port", 0)))
	rejoin.set_value("reprise", "name", str(context.get("name", "")))
	rejoin.set_value("reprise", "until", int(Time.get_unix_time_from_system()) + REJOIN_VALIDITY)
	rejoin.save(_rejoin_path())

	var new_version := str(_client["version"])
	var pack_abs := ProjectSettings.globalize_path(final_path)
	_client.clear()
	# Le jeu reste ouvert : barre pleine, message, puis fermeture + relance seules.
	progress.emit("V%s reçue : relance dans un instant…" % new_version, 1.0)
	update_ready.emit(new_version)
	if allow_restart:
		await get_tree().create_timer(2.0).timeout
		if _install(pack_abs):
			_relaunch()
		else:
			_discard_update()
			DirAccess.remove_absolute(_rejoin_path())
			refused.emit("Le dossier du jeu refuse la mise à jour. Installez à la main l'archive de la V%s." % new_version)


func _client_fail(message: String) -> void:
	_abort_client()
	refused.emit(message)


func _abort_client() -> void:
	if _client.get("file") != null:
		_client["file"].close()
		DirAccess.remove_absolute(_tmp_path())
	_client.clear()


## Salon à regagner après un redémarrage de mise à jour : {address, port, name},
## ou {} s'il n'y a rien (ou si c'est trop vieux). Ne sert qu'une fois.
func take_rejoin() -> Dictionary:
	var cfg := ConfigFile.new()
	if cfg.load(_rejoin_path()) != OK:
		return {}
	DirAccess.remove_absolute(_rejoin_path())
	var address := str(cfg.get_value("reprise", "address", ""))
	var port := int(cfg.get_value("reprise", "port", 0))
	if address.is_empty() or port <= 0 or int(Time.get_unix_time_from_system()) > int(cfg.get_value("reprise", "until", 0)):
		return {}
	return {"address": address, "port": port, "name": str(cfg.get_value("reprise", "name", ""))}


# --- Au lancement : repartir sur la mise à jour reçue ------------------------

## Le .pck sur lequel tourne ce jeu exporté : celui posé à côté de l'exécutable.
func _running_pack() -> String:
	var beside := OS.get_executable_path().get_basename() + ".pck"
	return beside if FileAccess.file_exists(beside) else ""


func _check_pending_update() -> void:
	DirAccess.remove_absolute(pack_path + ".old")  # le jeu a démarré : l'ancien ne sert plus
	var cfg := ConfigFile.new()
	if cfg.load(_info_path()) != OK:
		return
	var file_name := str(cfg.get_value("maj", "file", ""))
	var path := ProjectSettings.globalize_path(update_dir.path_join(file_name))
	if str(cfg.get_value("maj", "id", "")) == build_id:
		_discard_update()  # elle est installée : on tourne dessus
		return
	var attempts := int(cfg.get_value("maj", "attempts", 0))
	var newer := compare_builds(str(cfg.get_value("maj", "version", "0")), int(cfg.get_value("maj", "stamp", 0)), version, stamp) > 0
	if file_name.is_empty() or not newer or attempts >= MAX_ATTEMPTS or not FileAccess.file_exists(path) \
			or FileAccess.get_md5(path) != str(cfg.get_value("maj", "md5", "")):
		_discard_update()  # périmée, abîmée, ou qui n'a pas voulu démarrer
		return
	cfg.set_value("maj", "attempts", attempts + 1)
	cfg.save(_info_path())
	if _install(path):
		_relaunch()
	else:
		_discard_update()


## Met le .pck reçu à la place de celui du jeu. L'ancien reste à côté (.old) jusqu'au
## prochain démarrage réussi, et reprend sa place si l'échange échoue en chemin.
func _install(pack: String) -> bool:
	if pack_path.is_empty():
		return false
	var fresh := pack_path + ".new"
	var old := pack_path + ".old"
	if DirAccess.copy_absolute(pack, fresh) != OK or FileAccess.get_md5(fresh) != FileAccess.get_md5(pack):
		DirAccess.remove_absolute(fresh)
		return false
	DirAccess.remove_absolute(old)
	if DirAccess.rename_absolute(pack_path, old) != OK:
		DirAccess.remove_absolute(fresh)
		return false
	if DirAccess.rename_absolute(fresh, pack_path) != OK:
		DirAccess.rename_absolute(old, pack_path)
		DirAccess.remove_absolute(fresh)
		return false
	return true


## Relance le jeu avec les mêmes arguments.
func _relaunch() -> void:
	# Coupe le réseau sans renvoyer au menu : on quitte pour se relancer.
	var net := get_node_or_null("/root/NetworkManager")
	if net and net.has_method("prepare_relaunch"):
		net.prepare_relaunch()
	var args: PackedStringArray = []
	for arg in OS.get_cmdline_args():
		if arg == "--" or arg == "++":
			break
		args.append(arg)
	var user_args := OS.get_cmdline_user_args()
	if not user_args.is_empty():
		args.append("--")
		args.append_array(user_args)
	OS.set_restart_on_exit(true, args)
	get_tree().quit()


func _discard_update() -> void:
	_remove_packs("")
	DirAccess.remove_absolute(_info_path())


## Efface les .pck du dossier de mise à jour, sauf `keep`.
func _remove_packs(keep: String) -> void:
	var dir := DirAccess.open(update_dir)
	if dir == null:
		return
	for file in dir.get_files():
		if file != keep and (file.get_extension() == "pck" or file.get_extension() == "tmp"):
			dir.remove(file)


func _tmp_path() -> String:
	return update_dir.path_join("reception.tmp")


func _info_path() -> String:
	return update_dir.path_join("maj.cfg")


func _rejoin_path() -> String:
	return update_dir.path_join("reprise.cfg")


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0
