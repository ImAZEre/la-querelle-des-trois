extends Node

signal round_started(round_index: int)
signal round_ended(round_index: int)
signal match_ended(winner_id: int)
signal timer_updated(time_left: float)
signal scores_updated
signal player_died(victim_id: int, killer_id: int)
## Co-op : le boss est vaincu, après `seconds` secondes d'expédition.
signal coop_finished(seconds: float)

const ROUND_BREAK := 5.0

var current_round: int = 0
var time_left: float = GameState.ROUND_DURATION
var match_active: bool = false
var between_rounds: bool = false
var _token: int = 0  ## invalide les attentes d'une partie précédente


func _process(delta: float) -> void:
	if not match_active or between_rounds or not multiplayer.is_server():
		return
	if GameState.is_coop():
		time_left += delta  # en co-op, le sablier devient un chronomètre
		if Engine.get_process_frames() % 15 == 0:
			_sync_timer.rpc(time_left)
		return
	time_left -= delta
	if Engine.get_process_frames() % 15 == 0:
		_sync_timer.rpc(time_left)
	if time_left <= 0.0:
		time_left = 0.0
		_end_round()


func start_match() -> void:
	if not multiplayer.is_server():
		return
	_token += 1
	current_round = 0
	match_active = true
	between_rounds = false
	_begin_round()


## Co-op : ni rounds ni limite de temps, l'Expédition s'achève avec le boss.
func start_coop() -> void:
	if not multiplayer.is_server():
		return
	_token += 1
	_sync_coop_start.rpc()


@rpc("authority", "call_local", "reliable")
func _sync_coop_start() -> void:
	current_round = 1
	time_left = 0.0
	match_active = true
	between_rounds = false
	scores_updated.emit()
	timer_updated.emit(time_left)


func finish_coop() -> void:
	if multiplayer.is_server() and match_active:
		_sync_coop_end.rpc(time_left)


@rpc("authority", "call_local", "reliable")
func _sync_coop_end(seconds: float) -> void:
	match_active = false
	time_left = seconds
	scores_updated.emit()
	coop_finished.emit(seconds)


## Arrête tout décompte (retour au menu, déconnexion).
func stop() -> void:
	_token += 1
	match_active = false
	between_rounds = false


func _begin_round() -> void:
	current_round += 1
	time_left = GameState.ROUND_DURATION
	between_rounds = false
	_sync_round_start.rpc(current_round, time_left)
	scores_updated.emit()


@rpc("authority", "call_local", "reliable")
func _sync_round_start(round_index: int, remaining: float) -> void:
	current_round = round_index
	time_left = remaining
	match_active = true
	between_rounds = false
	GameState.begin_round_stats()  # chaque round repart de zéro
	scores_updated.emit()
	round_started.emit(round_index)
	timer_updated.emit(time_left)


@rpc("authority", "call_local", "unreliable")
func _sync_timer(remaining: float) -> void:
	time_left = remaining
	timer_updated.emit(time_left)


func _end_round() -> void:
	between_rounds = true
	GameState.archive_round()
	_sync_round_end.rpc(current_round, GameState.round_history)
	if current_round >= GameState.TOTAL_ROUNDS:
		_sync_match_end.rpc(GameState.get_winner_id())
		return
	var token := _token
	await get_tree().create_timer(ROUND_BREAK).timeout
	if token == _token and match_active:
		_begin_round()


@rpc("authority", "call_local", "reliable")
func _sync_round_end(round_index: int, history: Array) -> void:
	between_rounds = true
	GameState.round_history = history
	scores_updated.emit()
	round_ended.emit(round_index)


@rpc("authority", "call_local", "reliable")
func _sync_match_end(winner_id: int) -> void:
	match_active = false
	between_rounds = false
	match_ended.emit(winner_id)


func report_kill(killer_id: int, victim_id: int) -> void:
	if not multiplayer.is_server():
		return
	# Entre deux rounds, on meurt encore, mais plus rien ne compte.
	if match_active and not between_rounds:
		GameState.register_kill(killer_id, victim_id)
	_sync_kill.rpc(GameState.player_stats, victim_id, killer_id)


@rpc("authority", "call_local", "reliable")
func _sync_kill(stats: Dictionary, victim_id: int, killer_id: int) -> void:
	GameState.player_stats = stats
	scores_updated.emit()
	player_died.emit(victim_id, killer_id)


func format_time(seconds: float) -> String:
	var s := int(ceil(seconds))
	return "%d:%02d" % [s / 60, s % 60]
