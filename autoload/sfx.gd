extends Node
## Bruitages du jeu. Comme les textures, ils sont fabriqués au lancement (petite
## synthèse façon console 8 bits) : aucun fichier audio à fournir.
## Pour substituer un vrai son, déposer res://assets/sons/<nom>.wav (ou .ogg) :
## il prend le pas sur la version synthétisée.
##
## Le calcul se fait dans un fil à part, pour ne pas retarder l'ouverture du jeu ;
## tant qu'il n'est pas fini (une fraction de seconde), les sons sont simplement omis.

signal volume_changed(value: float)

const RATE := 22050
const BUS := "Bruitages"
const DIR := "res://assets/sons/"
const POOL_3D := 12   ## sons simultanés dans l'arène
const POOL_UI := 4    ## sons simultanés d'interface

## Chaque son est une somme de couches. Clés d'une couche :
##   w : onde ("sin", "car" carrée, "scie", "tri", "bruit")      d : durée (s)
##   f / f1 : fréquence de départ / d'arrivée (Hz)                 t : retard (s)
##   v : volume (0..1)        a : attaque (s)        c : courbe d'extinction (1 = linéaire)
##   vr / vd : vibrato (Hz, profondeur relative)                   r : rapport cyclique (carrée)
##   lp / lp1 : filtre passe-bas du bruit, de 0 (sourd) à 1 (clair), départ / arrivée
const SOUNDS := {
	# --- Armes
	"poele": [{"w": "bruit", "d": 0.16, "v": 0.4, "lp": 0.15, "lp1": 0.5, "a": 0.04}],
	"poele_choc": [
		{"w": "car", "f": 830, "d": 0.35, "v": 0.3, "c": 3},
		{"w": "sin", "f": 1245, "d": 0.42, "v": 0.35, "c": 2},
		{"w": "sin", "f": 2090, "d": 0.25, "v": 0.2, "c": 3},
		{"w": "bruit", "d": 0.03, "v": 0.5, "lp": 1.0},
	],
	"tromblon": [
		{"w": "sin", "f": 240, "f1": 60, "d": 0.3, "v": 0.8, "c": 2},
		{"w": "bruit", "d": 0.25, "v": 0.5, "lp": 0.6, "lp1": 0.1, "c": 2},
	],
	"orbe": [
		{"w": "tri", "f": 300, "f1": 700, "d": 0.14, "v": 0.5},
		{"w": "bruit", "d": 0.1, "v": 0.2, "lp": 0.4},
	],
	"mine": [
		{"w": "car", "f": 1200, "d": 0.05, "v": 0.25},
		{"w": "car", "f": 1600, "d": 0.07, "v": 0.25, "t": 0.1},
		{"w": "bruit", "d": 0.05, "v": 0.4, "lp": 0.3},
	],
	"fusee": [
		{"w": "scie", "f": 300, "f1": 1500, "d": 0.55, "v": 0.3, "vr": 30, "vd": 0.05},
		{"w": "bruit", "d": 0.6, "v": 0.45, "lp": 0.2, "lp1": 0.7},
	],
	"glaive": [
		{"w": "bruit", "d": 0.14, "v": 0.35, "lp": 0.5, "lp1": 0.9, "a": 0.03},
		{"w": "sin", "f": 1800, "f1": 2600, "d": 0.12, "v": 0.2, "c": 2},
	],
	"pioche": [
		{"w": "car", "f": 180, "f1": 90, "d": 0.08, "v": 0.4, "c": 2},
		{"w": "bruit", "d": 0.05, "v": 0.3, "lp": 0.5},
	],
	"portail_tir": [
		{"w": "scie", "f": 1400, "f1": 350, "d": 0.2, "v": 0.3},
		{"w": "sin", "f": 700, "f1": 1400, "d": 0.2, "v": 0.25},
	],
	"explosion": [
		{"w": "bruit", "d": 0.9, "v": 0.9, "lp": 0.5, "lp1": 0.02, "c": 2},
		{"w": "sin", "f": 110, "f1": 35, "d": 0.7, "v": 0.8, "c": 2},
		{"w": "bruit", "d": 0.08, "v": 0.6, "lp": 1.0},
	],
	# --- Arène
	"bloc_casse": [
		{"w": "bruit", "d": 0.22, "v": 0.6, "lp": 0.35, "lp1": 0.08, "c": 2},
		{"w": "car", "f": 120, "f1": 60, "d": 0.12, "v": 0.3},
	],
	"bloc_pose": [
		{"w": "sin", "f": 320, "f1": 160, "d": 0.1, "v": 0.6, "c": 2},
		{"w": "bruit", "d": 0.03, "v": 0.25, "lp": 0.5},
	],
	"portail": [
		{"w": "sin", "f": 500, "f1": 900, "d": 0.35, "v": 0.4, "vr": 18, "vd": 0.08},
		{"w": "tri", "f": 1000, "f1": 1800, "d": 0.3, "v": 0.2, "c": 2},
	],
	"teleport": [
		{"w": "sin", "f": 900, "f1": 200, "d": 0.28, "v": 0.4, "vr": 40, "vd": 0.1},
		{"w": "bruit", "d": 0.2, "v": 0.2, "lp": 0.3, "lp1": 0.8},
	],
	"tuyau": [
		{"w": "car", "f": 660, "d": 0.07, "v": 0.3},
		{"w": "car", "f": 440, "d": 0.07, "v": 0.3, "t": 0.07},
		{"w": "car", "f": 330, "d": 0.07, "v": 0.3, "t": 0.14},
		{"w": "car", "f": 660, "d": 0.07, "v": 0.3, "t": 0.22},
		{"w": "car", "f": 440, "d": 0.07, "v": 0.3, "t": 0.29},
		{"w": "car", "f": 330, "d": 0.1, "v": 0.3, "t": 0.36},
	],
	"banane": [
		{"w": "car", "f": 988, "d": 0.08, "v": 0.28},
		{"w": "car", "f": 1319, "d": 0.24, "v": 0.28, "t": 0.08, "c": 2},
	],
	# --- Duellistes
	"blessure": [
		{"w": "car", "f": 520, "f1": 180, "d": 0.16, "v": 0.35, "r": 0.25},
		{"w": "bruit", "d": 0.05, "v": 0.3, "lp": 0.6},
	],
	"trepas": [
		{"w": "car", "f": 440, "d": 0.12, "v": 0.3},
		{"w": "car", "f": 370, "d": 0.12, "v": 0.3, "t": 0.12},
		{"w": "car", "f": 311, "d": 0.12, "v": 0.3, "t": 0.24},
		{"w": "car", "f": 220, "f1": 110, "d": 0.4, "v": 0.3, "t": 0.36, "vr": 9, "vd": 0.04},
	],
	"retour": [
		{"w": "tri", "f": 330, "d": 0.09, "v": 0.4},
		{"w": "tri", "f": 440, "d": 0.09, "v": 0.4, "t": 0.09},
		{"w": "tri", "f": 660, "d": 0.2, "v": 0.4, "t": 0.18, "c": 2},
	],
	"saut": [{"w": "car", "f": 260, "f1": 520, "d": 0.11, "v": 0.18, "r": 0.25}],
	"chute": [
		{"w": "sin", "f": 140, "f1": 60, "d": 0.1, "v": 0.5, "c": 2},
		{"w": "bruit", "d": 0.06, "v": 0.2, "lp": 0.2},
	],
	"arme": [
		{"w": "car", "f": 700, "d": 0.03, "v": 0.18},
		{"w": "car", "f": 1050, "d": 0.04, "v": 0.18, "t": 0.035},
	],
	"couronne": [
		{"w": "tri", "f": 523, "d": 0.14, "v": 0.4},
		{"w": "tri", "f": 659, "d": 0.14, "v": 0.4, "t": 0.1},
		{"w": "tri", "f": 784, "d": 0.3, "v": 0.45, "t": 0.2},
	],
	# --- Expédition (co-op)
	"dalle": [
		{"w": "sin", "f": 220, "f1": 440, "d": 0.16, "v": 0.5},
		{"w": "bruit", "d": 0.05, "v": 0.3, "lp": 0.3},
	],
	"rugissement": [
		{"w": "scie", "f": 130, "f1": 55, "d": 1.1, "v": 0.5, "vr": 22, "vd": 0.16, "a": 0.08},
		{"w": "bruit", "d": 1.0, "v": 0.6, "lp": 0.12, "lp1": 0.03, "a": 0.08},
	],
	"onde": [
		{"w": "sin", "f": 90, "f1": 30, "d": 0.6, "v": 0.9, "c": 2},
		{"w": "bruit", "d": 0.5, "v": 0.5, "lp": 0.25, "lp1": 0.03, "c": 2},
	],
	"bouclier": [
		{"w": "sin", "f": 500, "f1": 760, "d": 0.45, "v": 0.35, "vr": 14, "vd": 0.05},
		{"w": "tri", "f": 250, "f1": 380, "d": 0.45, "v": 0.3},
	],
	# --- Annonces
	"round": [
		{"w": "tri", "f": 392, "d": 0.12, "v": 0.4},
		{"w": "tri", "f": 523, "d": 0.12, "v": 0.4, "t": 0.12},
		{"w": "tri", "f": 659, "d": 0.12, "v": 0.4, "t": 0.24},
		{"w": "tri", "f": 784, "d": 0.4, "v": 0.4, "t": 0.36, "c": 2},
	],
	"fin_round": [
		{"w": "tri", "f": 659, "d": 0.16, "v": 0.4},
		{"w": "tri", "f": 523, "d": 0.16, "v": 0.4, "t": 0.16},
		{"w": "tri", "f": 392, "d": 0.45, "v": 0.4, "t": 0.32, "c": 2},
	],
	"victoire": [
		{"w": "car", "f": 523, "d": 0.12, "v": 0.26},
		{"w": "car", "f": 659, "d": 0.12, "v": 0.26, "t": 0.12},
		{"w": "car", "f": 784, "d": 0.12, "v": 0.26, "t": 0.24},
		{"w": "car", "f": 1047, "d": 0.24, "v": 0.26, "t": 0.36},
		{"w": "car", "f": 784, "d": 0.12, "v": 0.26, "t": 0.6},
		{"w": "car", "f": 1047, "d": 0.6, "v": 0.26, "t": 0.72, "c": 2},
		{"w": "tri", "f": 262, "d": 1.3, "v": 0.3, "c": 2},
	],
	"bordure": [
		{"w": "scie", "f": 440, "d": 0.14, "v": 0.26},
		{"w": "scie", "f": 330, "d": 0.14, "v": 0.26, "t": 0.14},
		{"w": "scie", "f": 440, "d": 0.14, "v": 0.26, "t": 0.28},
		{"w": "scie", "f": 330, "d": 0.2, "v": 0.26, "t": 0.42},
	],
	"octroi": [
		{"w": "sin", "f": 784, "d": 0.07, "v": 0.35},
		{"w": "sin", "f": 988, "d": 0.07, "v": 0.35, "t": 0.07},
		{"w": "sin", "f": 1175, "d": 0.07, "v": 0.35, "t": 0.14},
		{"w": "sin", "f": 1568, "d": 0.4, "v": 0.35, "t": 0.21, "c": 2, "vr": 12, "vd": 0.02},
	],
	"querelle": [
		{"w": "car", "f": 660, "d": 0.06, "v": 0.28},
		{"w": "car", "f": 990, "d": 0.18, "v": 0.28, "t": 0.06, "c": 2},
	],
}

## Fichier de réglages ; vide = ne rien lire ni écrire (tests).
var settings_path: String = "user://reglages.cfg"
var volume: float = 0.8
## Vrai une fois tous les sons prêts.
var ready_to_play: bool = false
## Nombre de déclenchements par son depuis le lancement (sert aux tests).
var play_counts: Dictionary = {}
## Temps passé à fabriquer les sons, en millisecondes (dans le fil à part).
var build_msec: int = 0

var _streams: Dictionary = {}
var _players_3d: Array[AudioStreamPlayer3D] = []
var _players_ui: Array[AudioStreamPlayer] = []
var _next_3d: int = 0
var _next_ui: int = 0
var _thread: Thread


func _ready() -> void:
	AudioServer.add_bus()
	AudioServer.set_bus_name(AudioServer.bus_count - 1, BUS)
	_load_settings()
	_apply_volume()
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = BUS
		p.unit_size = 10.0          # plein volume à 10 m, puis décroît avec la distance
		p.max_distance = 120.0      # au-delà de l'arène, plus rien
		p.attenuation_filter_cutoff_hz = 20500.0  # pas de filtrage par la distance : moins de calcul
		add_child(p)
		_players_3d.append(p)
	for i in POOL_UI:
		var p := AudioStreamPlayer.new()
		p.bus = BUS
		add_child(p)
		_players_ui.append(p)
	_thread = Thread.new()
	_thread.start(_build_all)


func _exit_tree() -> void:
	if _thread and _thread.is_started():
		_thread.wait_to_finish()


# --- Lecture -----------------------------------------------------------------

## Son situé dans l'arène : son volume dépend de la distance à la caméra.
func play_at(sound: String, pos: Vector3, volume_db: float = 0.0, pitch_jitter: float = 0.08) -> void:
	play_counts[sound] = int(play_counts.get(sound, 0)) + 1
	var stream: AudioStream = _streams.get(sound)
	if stream == null:
		return
	var p := _players_3d[_next_3d]
	_next_3d = (_next_3d + 1) % POOL_3D
	p.stream = stream
	p.global_position = pos
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + randf_range(-pitch_jitter, pitch_jitter)
	p.play()


## Son d'interface ou d'annonce, entendu tel quel.
func play_ui(sound: String, volume_db: float = 0.0) -> void:
	play_counts[sound] = int(play_counts.get(sound, 0)) + 1
	var stream: AudioStream = _streams.get(sound)
	if stream == null:
		return
	var p := _players_ui[_next_ui]
	_next_ui = (_next_ui + 1) % POOL_UI
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = 1.0
	p.play()


func has_sound(sound: String) -> bool:
	return _streams.has(sound)


func get_stream(sound: String) -> AudioStream:
	return _streams.get(sound)


# --- Volume ------------------------------------------------------------------

func set_volume(value: float) -> void:
	volume = clampf(value, 0.0, 1.0)
	_apply_volume()
	_save_settings()
	volume_changed.emit(volume)


func _apply_volume() -> void:
	var bus := AudioServer.get_bus_index(BUS)
	if bus < 0:
		return
	AudioServer.set_bus_mute(bus, volume < 0.01)
	AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(volume, 0.01)))


func _load_settings() -> void:
	if settings_path.is_empty():
		return
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) == OK:
		volume = clampf(float(cfg.get_value("son", "volume", volume)), 0.0, 1.0)


func _save_settings() -> void:
	if settings_path.is_empty():
		return
	var cfg := ConfigFile.new()
	cfg.load(settings_path)
	cfg.set_value("son", "volume", volume)
	cfg.save(settings_path)


# --- Fabrication -------------------------------------------------------------

func _build_all() -> void:
	var started := Time.get_ticks_msec()
	var built := {}
	for sound in SOUNDS:
		built[sound] = _render(SOUNDS[sound])
	build_msec = Time.get_ticks_msec() - started
	_on_built.call_deferred(built)


func _on_built(built: Dictionary) -> void:
	_streams = built
	# Les fichiers déposés par le joueur remplacent les sons synthétisés.
	for sound in SOUNDS:
		for ext in [".wav", ".ogg"]:
			if ResourceLoader.exists(DIR + sound + ext):
				var custom: AudioStream = load(DIR + sound + ext)
				if custom:
					_streams[sound] = custom
	ready_to_play = true


func _render(layers: Array) -> AudioStreamWAV:
	var total := 0.0
	for layer in layers:
		total = maxf(total, float(layer.get("t", 0.0)) + float(layer["d"]))
	var count := int(total * RATE) + 1
	var mix := PackedFloat32Array()
	mix.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261114
	for layer in layers:
		_add_layer(mix, layer, rng)
	var bytes := PackedByteArray()
	bytes.resize(count * 2)
	for i in count:
		bytes.encode_s16(i * 2, int(clampf(mix[i], -1.0, 1.0) * 32000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	return wav


func _add_layer(mix: PackedFloat32Array, layer: Dictionary, rng: RandomNumberGenerator) -> void:
	var wave: String = layer["w"]
	var dur: float = layer["d"]
	var f0: float = layer.get("f", 440.0)
	var f1: float = layer.get("f1", f0)
	var vol: float = layer.get("v", 0.5)
	var attack: float = maxf(float(layer.get("a", 0.004)), 0.001)
	var curve: int = int(layer.get("c", 1))
	var vib_rate: float = layer.get("vr", 0.0)
	var vib_depth: float = layer.get("vd", 0.0)
	var duty: float = layer.get("r", 0.5)
	var lp0: float = layer.get("lp", 1.0)
	var lp1: float = layer.get("lp1", lp0)
	var start := int(float(layer.get("t", 0.0)) * RATE)
	var n := int(dur * RATE)
	var phase := 0.0
	var low := 0.0
	var step := 1.0 / RATE
	for i in n:
		var k := float(i) / n
		var t := i * step
		var x := 0.0
		if wave == "bruit":
			low += lerpf(lp0, lp1, k) * (rng.randf_range(-1.0, 1.0) - low)
			x = low
		else:
			var freq := lerpf(f0, f1, k)
			if vib_rate > 0.0:
				freq *= 1.0 + vib_depth * sin(TAU * vib_rate * t)
			phase = fposmod(phase + freq * step, 1.0)
			match wave:
				"sin":
					x = sin(TAU * phase)
				"car":
					x = 1.0 if phase < duty else -1.0
				"scie":
					x = 2.0 * phase - 1.0
				_:  # triangle
					x = 4.0 * absf(phase - 0.5) - 1.0
		var env := 1.0 - k
		if curve == 2:
			env *= env
		elif curve >= 3:
			env *= env * env
		mix[start + i] += x * vol * env * minf(1.0, t / attack)
