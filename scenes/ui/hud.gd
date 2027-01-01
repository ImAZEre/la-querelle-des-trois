extends CanvasLayer

@onready var root: Control = $Root
@onready var bottom_left: VBoxContainer = $Root/BottomLeft
@onready var health_label: Label = %HealthLabel
@onready var weapon_label: Label = %WeaponLabel
@onready var kd_label: Label = %KDLabel
@onready var streak_label: Label = %StreakLabel
@onready var timer_label: Label = %TimerLabel
@onready var round_label: Label = %RoundLabel
@onready var banner: Label = %Banner
@onready var scoreboard: RichTextLabel = %Scoreboard
@onready var end_panel: PanelContainer = %EndPanel
@onready var end_label: Label = %EndLabel
@onready var controls_hint: Label = %ControlsHint

var _player: CharacterBody3D
var _crosshair: Control
var _health_bar: ProgressBar
var _slots: Array[PanelContainer] = []
var _slot_icons: Array[TextureRect] = []
var _slot_keys: Array[Label] = []
var _slot_names: Array[Label] = []
var _slot_cd_overlays: Array[ColorRect] = []
var _slot_cd_labels: Array[Label] = []
var _hotbar_state: String = ""
var _banner_until: float = 0.0
var _had_portal: bool = false
var _prev_unlock_sig: String = ""
var _border: Node
var _hit_box: HBoxContainer   ## icône + montant du dernier coup reçu
var _hit_label: Label
var _hit_tween: Tween
var _style_idle: StyleBoxFlat
var _style_active: StyleBoxFlat
var _speed_label: Label       ## élan gagné sur une querelle
var _coop: Node               ## directeur de l'Expédition, en co-op
var _objective: Label
var _crown: Node3D            ## enjeu du mode La Couronne
var _favor_label: Label       ## faveurs acquises (co-op)
var _favor_panel: Control
var _boss_box: VBoxContainer
var _boss_name: Label
var _boss_bar: ProgressBar
var _boss_fill: StyleBoxFlat
const FavorPanel := preload("res://scenes/ui/favor_panel.gd")
const HOTBAR_SLOT := 68.0


func _ready() -> void:
	end_panel.visible = false
	banner.text = ""
	scoreboard.add_theme_color_override("default_color", UIStyle.PARCHMENT)
	# Voile sombre : à huit, la liste descend devant le décor et doit rester lisible.
	scoreboard.add_theme_stylebox_override("normal", UIStyle.box(Color(0.05, 0.04, 0.03, 0.5), Color(0, 0, 0, 0), 0, 8))
	# L'aide tient à gauche de la barre d'armes, sur plusieurs lignes.
	controls_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls_hint.custom_minimum_size.x = 370.0
	controls_hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	controls_hint.add_theme_color_override("font_color", Color(0.8, 0.75, 0.63))
	bottom_left.offset_bottom = -12.0
	_build_crosshair()
	_build_health_bar()
	_build_hotbar()
	_build_coop_panel()
	MatchManager.timer_updated.connect(_on_timer)
	MatchManager.round_started.connect(_on_round_started)
	MatchManager.round_ended.connect(_on_round_ended)
	MatchManager.match_ended.connect(_on_match_ended)
	MatchManager.coop_finished.connect(_on_coop_finished)
	MatchManager.scores_updated.connect(_refresh_scores)
	MatchManager.player_died.connect(_on_player_died)
	Controls.bindings_changed.connect(_on_bindings_changed)
	_on_bindings_changed()
	_refresh_scores()


func _process(_delta: float) -> void:
	if _banner_until > 0.0 and Time.get_ticks_msec() / 1000.0 > _banner_until:
		banner.text = ""
		_banner_until = 0.0
	var player := _local_player()
	_crosshair.visible = player != null and not player.dead and not end_panel.visible
	if player == null:
		return
	health_label.text = "Vitalité : %d" % ceili(player.health)
	_health_bar.max_value = GameState.max_health_of(player.peer_id)
	_health_bar.value = player.health
	weapon_label.text = "Arme : %s" % player.get_current_weapon_name()
	var pid: int = player.peer_id
	GameState.ensure_player(pid)
	var s: Dictionary = GameState.player_stats[pid]
	kd_label.text = "Querelles / Trépas : %d / %d (%.2f)" % [s["kills"], s["deaths"], GameState.get_kd(pid)]
	streak_label.text = "Série : %d" % s["kill_streak"]

	if GameState.is_coop():
		kd_label.text = "Trépas : %d" % s["deaths"]
	streak_label.visible = not GameState.is_coop()
	_speed_label.visible = player.speed_boost_left > 0.0 and not player.dead
	_speed_label.text = "Élan : %.1f s" % player.speed_boost_left

	if GameState.is_crown():
		kd_label.text = "Couronne : %d pts  ·  Querelles / Trépas : %d / %d" % [GameState.crown_points(pid), s["kills"], s["deaths"]]
	_watch_border(player)
	_watch_coop()
	_watch_crown(player)

	var unlock_sig := GameState.unlock_signature(pid)
	if unlock_sig != _prev_unlock_sig:
		_announce_new_unlocks(player, unlock_sig)
		_prev_unlock_sig = unlock_sig
	var state := "%s|%s" % [player.weapon_id, unlock_sig]
	if state != _hotbar_state:
		_hotbar_state = state
		_refresh_hotbar(player)
	_update_hotbar_cooldowns(player)


func _local_player() -> CharacterBody3D:
	if is_instance_valid(_player):
		return _player
	for p in get_tree().get_nodes_in_group("players"):
		if p.is_multiplayer_authority():
			_player = p
			p.damaged.connect(_on_damaged)
			return p
	return null


# --- Construction ------------------------------------------------------------

func _build_crosshair() -> void:
	_crosshair = Control.new()
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_crosshair)
	for rect in [Rect2(-9, -1, 6, 2), Rect2(3, -1, 6, 2), Rect2(-1, -9, 2, 6), Rect2(-1, 3, 2, 6), Rect2(-1, -1, 2, 2)]:
		var bar := ColorRect.new()
		bar.color = Color(1.0, 0.95, 0.75, 0.9)
		bar.position = rect.position
		bar.size = rect.size
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_crosshair.add_child(bar)


func _build_health_bar() -> void:
	_health_bar = ProgressBar.new()
	_health_bar.max_value = GameState.MAX_HEALTH
	_health_bar.value = GameState.MAX_HEALTH
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(260, 14)
	_health_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_health_bar.add_theme_stylebox_override("background", UIStyle.box(Color(0.1, 0.05, 0.05, 0.8), UIStyle.GOLD_DIM, 1, 0))
	_health_bar.add_theme_stylebox_override("fill", UIStyle.box(Color(0.75, 0.2, 0.18), UIStyle.GOLD_DIM, 1, 0))
	bottom_left.add_child(_health_bar)
	bottom_left.move_child(_health_bar, 0)

	# Dégâts du dernier coup reçu : une icône d'impact et le montant, à droite de
	# la vitalité, qui s'effacent d'eux-mêmes.
	_hit_box = HBoxContainer.new()
	_hit_box.position = Vector2(170, -5)
	_hit_box.add_theme_constant_override("separation", 6)
	_hit_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hit_box.modulate.a = 0.0
	var icon := TextureRect.new()
	icon.texture = Tex.tex("degat")
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(32, 32)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hit_box.add_child(icon)
	_hit_label = Label.new()
	_hit_label.add_theme_font_size_override("font_size", 24)
	_hit_label.add_theme_color_override("font_color", Color(1.0, 0.4, 0.3))
	_hit_label.add_theme_color_override("font_outline_color", Color(0.12, 0.02, 0.02))
	_hit_label.add_theme_constant_override("outline_size", 6)
	_hit_box.add_child(_hit_label)
	health_label.add_child(_hit_box)


func _on_damaged(amount: float) -> void:
	_hit_label.text = "-%d" % clampi(roundi(amount), 1, 999)
	if _hit_tween:
		_hit_tween.kill()
	_hit_box.modulate.a = 1.0
	_hit_box.scale = Vector2.ONE * 1.35
	_hit_tween = _hit_box.create_tween()
	_hit_tween.tween_property(_hit_box, "scale", Vector2.ONE, 0.12)
	_hit_tween.tween_interval(0.9)
	_hit_tween.tween_property(_hit_box, "modulate:a", 0.0, 0.5)


func _build_hotbar() -> void:
	_style_idle = UIStyle.box(Color(0.08, 0.06, 0.05, 0.82), UIStyle.GOLD_DIM, 2, 4)
	_style_active = UIStyle.box(Color(0.38, 0.28, 0.1, 0.95), UIStyle.GOLD, 3, 4)
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_bottom = -12.0
	bar.add_theme_constant_override("separation", 4)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bar)
	for i in 7:
		var slot := PanelContainer.new()
		slot.custom_minimum_size = Vector2(HOTBAR_SLOT, HOTBAR_SLOT)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(slot)
		_slots.append(slot)

		var body := Control.new()
		body.custom_minimum_size = Vector2(HOTBAR_SLOT - 8.0, HOTBAR_SLOT - 8.0)
		body.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(body)

		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.position = Vector2((HOTBAR_SLOT - 8.0 - 40.0) * 0.5, 6.0)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_SCALE
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.texture = Tex.weapon_icon(GameState.WEAPON_IDS[i])
		body.add_child(icon)
		icon.size = Vector2(40, 40)
		_slot_icons.append(icon)

		var cd := ColorRect.new()
		cd.color = Color(0.02, 0.02, 0.04, 0.72)
		cd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd.visible = false
		cd.set_anchors_preset(Control.PRESET_TOP_WIDE)
		cd.offset_left = 0.0
		cd.offset_right = 0.0
		cd.offset_top = 0.0
		cd.offset_bottom = 0.0
		body.add_child(cd)
		_slot_cd_overlays.append(cd)

		var key := Label.new()
		key.position = Vector2(2, 0)
		key.add_theme_font_size_override("font_size", 11)
		key.add_theme_color_override("font_color", Color(0.95, 0.9, 0.7))
		key.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
		key.add_theme_constant_override("outline_size", 4)
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(key)
		_slot_keys.append(key)

		var name_lab := Label.new()
		name_lab.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		name_lab.offset_top = -16.0
		name_lab.offset_bottom = 0.0
		name_lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_lab.add_theme_font_size_override("font_size", 10)
		name_lab.add_theme_color_override("font_color", Color(0.92, 0.86, 0.65))
		name_lab.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
		name_lab.add_theme_constant_override("outline_size", 3)
		name_lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		body.add_child(name_lab)
		_slot_names.append(name_lab)

		var cd_lab := Label.new()
		cd_lab.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cd_lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cd_lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cd_lab.add_theme_font_size_override("font_size", 16)
		cd_lab.add_theme_color_override("font_color", Color(1.0, 0.95, 0.75))
		cd_lab.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
		cd_lab.add_theme_constant_override("outline_size", 5)
		cd_lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cd_lab.visible = false
		body.add_child(cd_lab)
		_slot_cd_labels.append(cd_lab)


func _refresh_hotbar(player: CharacterBody3D) -> void:
	var order: Array = GameState.WEAPON_IDS
	var current: String = player.weapon_id
	for i in order.size():
		var id: String = order[i]
		var banned: bool = GameState.is_weapon_banned(id)
		var locked: bool = banned or not player.is_unlocked(id)
		var label: String
		if banned:
			label = "banni"
		elif locked:
			label = "scellé"
		else:
			label = GameState.WEAPON_SHORT[id]
		_slot_keys[i].text = Controls.binding_text("weapon_%d" % (i + 1))
		_slot_names[i].text = label
		_slot_icons[i].texture = Tex.weapon_icon(id)
		_slots[i].add_theme_stylebox_override("panel", _style_active if id == current else _style_idle)
		_slots[i].modulate = Color(1, 1, 1, 0.4) if locked else Color.WHITE


## Overlay façon Minecraft : voile sombre qui descend tant que l'arme refroidit.
func _update_hotbar_cooldowns(player: CharacterBody3D) -> void:
	var order: Array = GameState.WEAPON_IDS
	var body_h := HOTBAR_SLOT - 8.0
	for i in order.size():
		var id: String = order[i]
		var ratio := 0.0
		var left := 0.0
		if player.has_method("get_weapon"):
			var w: WeaponBase = player.get_weapon(id)
			if w != null:
				ratio = w.cooldown_ratio()
				left = w.cooldown_left()
		var overlay: ColorRect = _slot_cd_overlays[i]
		var cd_lab: Label = _slot_cd_labels[i]
		if ratio > 0.01 and player.is_unlocked(id) and not GameState.is_weapon_banned(id):
			overlay.visible = true
			overlay.offset_bottom = body_h * ratio
			cd_lab.visible = true
			cd_lab.text = "%.1f" % left
		else:
			overlay.visible = false
			cd_lab.visible = false


func _announce_new_unlocks(player: CharacterBody3D, unlock_sig: String) -> void:
	if _prev_unlock_sig.is_empty() or GameState.is_coop():
		return
	for i in GameState.WEAPON_IDS.size():
		if unlock_sig[i] != "1" or _prev_unlock_sig[i] == "1":
			continue
		var id: String = GameState.WEAPON_IDS[i]
		_show_banner("%s vous est octroyé !" % GameState.WEAPON_NAMES[id], 4.0)
		Sfx.play_ui("octroi")
		_had_portal = player.is_unlocked("portal")


func _on_bindings_changed() -> void:
	controls_hint.text = "Paravoile : %s  ·  Mine (Orbe en main) : %s  ·  Point de vue : %s  ·  Armes : molette ou %s–%s  ·  Menu : Échap  ·  Manette acceptée" % [
		Controls.binding_text("glide"),
		Controls.binding_text("mine"),
		Controls.binding_text("toggle_view"),
		Controls.binding_text("weapon_1"),
		Controls.binding_text("weapon_7"),
	]
	_hotbar_state = ""  # force le rafraîchissement des libellés de la barre


# --- Annonces ----------------------------------------------------------------

func _show_banner(text: String, duration: float) -> void:
	banner.text = text
	_banner_until = Time.get_ticks_msec() / 1000.0 + duration


## Bordure du monde : annonce du resserrement, et rappel pressant à qui s'attarde dehors.
func _watch_border(player: CharacterBody3D) -> void:
	if not is_instance_valid(_border):
		_border = get_tree().get_first_node_in_group("world_border")
		if _border == null:
			return
		_border.shrink_started.connect(_on_border_shrink)
	if not player.dead and MatchManager.match_active and not MatchManager.between_rounds \
			and _border.is_outside(player.global_position):
		_show_banner("Vous voilà hors des bornes du monde : regagnez la lice, ou périssez !", 0.4)


func _on_border_shrink() -> void:
	_show_banner("Les bornes du monde se resserrent : hâtez-vous vers le centre !", 5.0)
	Sfx.play_ui("bordure")


func _build_coop_panel() -> void:
	_speed_label = Label.new()
	_speed_label.add_theme_color_override("font_color", Color(0.45, 1.0, 0.5))
	_speed_label.visible = false
	bottom_left.add_child(_speed_label)
	bottom_left.move_child(_speed_label, 0)

	_favor_label = Label.new()
	_favor_label.add_theme_color_override("font_color", UIStyle.GOLD)
	_favor_label.add_theme_font_size_override("font_size", 14)
	_favor_label.visible = false
	bottom_left.add_child(_favor_label)
	bottom_left.move_child(_favor_label, controls_hint.get_index())

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.offset_top = 46.0
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(box)
	_objective = Label.new()
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective.add_theme_font_size_override("font_size", 18)
	_objective.add_theme_color_override("font_color", Color(1.0, 0.93, 0.7))
	_objective.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
	_objective.add_theme_constant_override("outline_size", 6)
	_objective.visible = false
	box.add_child(_objective)

	_boss_box = VBoxContainer.new()
	_boss_box.visible = false
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_boss_box)
	_boss_name = Label.new()
	_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_name.add_theme_color_override("font_color", UIStyle.GOLD)
	_boss_name.add_theme_color_override("font_outline_color", Color(0.05, 0.03, 0.02))
	_boss_name.add_theme_constant_override("outline_size", 6)
	_boss_box.add_child(_boss_name)
	_boss_bar = ProgressBar.new()
	_boss_bar.max_value = 1.0
	_boss_bar.step = 0.001
	_boss_bar.show_percentage = false
	_boss_bar.custom_minimum_size = Vector2(460, 16)
	_boss_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_boss_fill = UIStyle.box(Color(0.72, 0.14, 0.2), UIStyle.GOLD_DIM, 1, 0)
	_boss_bar.add_theme_stylebox_override("background", UIStyle.box(Color(0.1, 0.05, 0.05, 0.85), UIStyle.GOLD, 1, 0))
	_boss_bar.add_theme_stylebox_override("fill", _boss_fill)
	_boss_box.add_child(_boss_bar)


## Co-op : consigne du moment, et vie du boss.
func _watch_coop() -> void:
	if not is_instance_valid(_coop):
		_coop = get_tree().get_first_node_in_group("coop_director")
		if _coop == null:
			return
		_coop.announced.connect(func(text: String): _show_banner(text, 4.0))
	_objective.visible = not end_panel.visible
	_objective.text = _coop.objective()
	round_label.text = _coop.STAGE_NAMES[_coop.stage]
	var names: PackedStringArray = []
	for id in GameState.favors.get(multiplayer.get_unique_id(), []):
		names.append(GameState.FAVORS[id]["name"])
	_favor_label.visible = not names.is_empty()
	_favor_label.text = "Faveurs : " + ", ".join(names)
	if _coop.offer.is_empty():
		if is_instance_valid(_favor_panel):
			_favor_panel.queue_free()
			_favor_panel = null
	elif not is_instance_valid(_favor_panel):
		_show_banner("", 0.1)  # la bannière passerait sous le titre des cartes
		_favor_panel = FavorPanel.new()
		_favor_panel.setup(_coop, _coop.offer)
		root.add_child(_favor_panel)
	var boss: Node = _coop.boss
	_boss_box.visible = boss != null and not end_panel.visible
	if boss:
		_boss_name.text = boss.NAME
		_boss_bar.value = boss.health_ratio()
		_boss_fill.bg_color = Color(0.3, 0.55, 0.95) if boss.is_shielded() else Color(0.72, 0.14, 0.2)


## La Couronne : où elle est, et qui la porte.
func _watch_crown(player: CharacterBody3D) -> void:
	if not is_instance_valid(_crown):
		_crown = get_tree().get_first_node_in_group("crown")
		if _crown == null:
			return
		_crown.seized.connect(_on_crown_seized)
	_objective.visible = MatchManager.match_active and not MatchManager.between_rounds and not end_panel.visible
	var far := roundi(player.global_position.distance_to(_crown.global_position))
	if _crown.holder_id == player.peer_id:
		_objective.text = "Vous portez la couronne : tenez bon !"
	elif _crown.holder_id != 0:
		_objective.text = "%s porte la couronne (%d m)" % [GameState.player_stats.get(_crown.holder_id, {}).get("name", "?"), far]
	else:
		_objective.text = "La couronne est à prendre (%d m)" % far


func _on_crown_seized(peer_id: int) -> void:
	if not MatchManager.match_active or MatchManager.between_rounds:
		return
	if peer_id == 0:
		_show_banner("La couronne est à terre !", 2.0)
	elif peer_id == multiplayer.get_unique_id():
		_show_banner("La couronne est à vous ! Un point par seconde.", 3.0)
	else:
		_show_banner("%s s'empare de la couronne !" % GameState.player_stats.get(peer_id, {}).get("name", "?"), 2.5)
	_refresh_scores()


## Bilan de l'Expédition : le temps mis, et les trépas de chacun.
func _on_coop_finished(seconds: float) -> void:
	var text := "L'Expédition triomphe !\nLe Roi Dragon est tombé en %s\n" % MatchManager.format_time(seconds)
	for pid in _ranked_ids(false):
		var s: Dictionary = GameState.player_stats[pid]
		text += "\n%s : %d trépas" % [s.get("name", str(pid)), s["deaths"]]
	end_panel.visible = true
	end_label.add_theme_font_size_override("font_size", 20)
	end_label.text = text
	_show_banner("", 0.1)
	Sfx.play_ui("victoire")
	_refresh_scores()


func _on_timer(time_left: float) -> void:
	if GameState.is_coop():
		timer_label.text = "Chronomètre : %s" % MatchManager.format_time(time_left)
		return
	timer_label.text = "Sablier du Round : %s" % MatchManager.format_time(time_left)


func _on_round_started(round_index: int) -> void:
	round_label.text = "Round %d / %d" % [round_index, GameState.TOTAL_ROUNDS]
	end_panel.visible = false
	_show_banner("Que commence le round %d !" % round_index, 2.5)
	Sfx.play_ui("round")
	_refresh_scores()


func _on_round_ended(round_index: int) -> void:
	if round_index < GameState.TOTAL_ROUNDS:
		_show_banner("Fin du round %d — les comptes repartent de zéro au suivant." % round_index, 5.0)
		Sfx.play_ui("fin_round")
	_refresh_scores()


## Bilan de la partie : le détail de chaque round, et la moyenne qui désigne le vainqueur.
func _on_match_ended(winner_id: int) -> void:
	var wname: String = GameState.player_stats.get(winner_id, {}).get("name", "Inconnu")
	var text := "Victoire de %s\nRatio moyen : %.2f\n" % [wname, GameState.get_average_kd(winner_id)]
	if GameState.is_crown():
		text = "%s règne sur la Querelle !\n%d points de couronne\n" % [wname, GameState.get_total_crown(winner_id)]
	for pid in _ranked_ids(true):
		if GameState.is_crown():
			var reigns: PackedStringArray = []
			for i in GameState.round_history.size():
				reigns.append(str(GameState.get_round_score(pid, i).get("crown", 0)))
			text += "\n%s : %s — total %d" % [
				GameState.player_stats[pid].get("name", str(pid)), " · ".join(reigns), GameState.get_total_crown(pid)]
			continue
		var rounds: PackedStringArray = []
		for i in GameState.round_history.size():
			var s: Dictionary = GameState.get_round_score(pid, i)
			rounds.append("%d/%d" % [s["kills"], s["deaths"]])
		text += "\n%s : %s — moyenne %.2f" % [
			GameState.player_stats[pid].get("name", str(pid)), " · ".join(rounds), GameState.get_average_kd(pid),
		]
	text += "\n\n(%s de chaque round)\nLa Querelle est close." % ("points" if GameState.is_crown() else "querelles / trépas")
	end_panel.visible = true
	end_label.add_theme_font_size_override("font_size", 20)
	end_label.text = text
	_show_banner("Gloire à %s !" % wname, 9.0)
	Sfx.play_ui("victoire")
	_refresh_scores()


func _on_player_died(victim_id: int, killer_id: int) -> void:
	var v: String = GameState.player_stats.get(victim_id, {}).get("name", "?")
	var k: String = GameState.player_stats.get(killer_id, {}).get("name", "?")
	if killer_id == victim_id or killer_id == 0:
		_show_banner("%s a succombé misérablement." % v, 2.5)
	else:
		_show_banner("%s a terrassé %s." % [k, v], 2.5)
		var me := _local_player()
		if me and me.peer_id == killer_id:
			Sfx.play_ui("querelle")


## Duellistes classés : par moyenne des rounds achevés (`by_average`), sinon par
## le ratio du round en cours.
func _ranked_ids(by_average: bool) -> Array:
	var ids: Array = GameState.player_stats.keys()
	if GameState.is_crown():
		if by_average:
			ids.sort_custom(func(a, b): return GameState.get_total_crown(a) > GameState.get_total_crown(b))
		else:
			ids.sort_custom(func(a, b): return GameState.crown_points(a) > GameState.crown_points(b))
	elif by_average:
		ids.sort_custom(func(a, b): return GameState.get_average_kd(a) > GameState.get_average_kd(b))
	else:
		ids.sort_custom(func(a, b): return GameState.get_kd(a) > GameState.get_kd(b))
	return ids


## Le tableau montre le round en cours (les comptes repartent de zéro à chaque
## round), puis la moyenne des rounds achevés, qui désignera le vainqueur.
func _refresh_scores() -> void:
	if GameState.is_coop():
		var troupe := "[center][b]La Troupe[/b][/center]\n"
		for pid in _ranked_ids(false):
			var st: Dictionary = GameState.player_stats[pid]
			troupe += "%s — %d trépas\n" % [st.get("name", str(pid)), st["deaths"]]
		scoreboard.text = troupe
		return
	if GameState.is_crown():
		var reign := "[center][b]La Couronne[/b]\nRound %d[/center]\n" % maxi(MatchManager.current_round, 1)
		for pid in _ranked_ids(false):
			var cs: Dictionary = GameState.player_stats[pid]
			reign += "%s%s — %d pts (%d/%d)\n" % [
				"[color=#ffd23c]Roi[/color] " if pid == GameState.crown_holder else "",
				cs.get("name", str(pid)), GameState.crown_points(pid), cs["kills"], cs["deaths"]]
		if not GameState.round_history.is_empty():
			reign += "[center][b]Total des rounds achevés[/b][/center]\n"
			for pid in _ranked_ids(true):
				reign += "%s — %d pts\n" % [GameState.player_stats[pid].get("name", str(pid)), GameState.get_total_crown(pid)]
		scoreboard.text = reign
		return
	var lines := "[center][b]Tableau des Hostilités[/b]\nRound %d[/center]\n" % maxi(MatchManager.current_round, 1)
	for pid in _ranked_ids(false):
		var s: Dictionary = GameState.player_stats[pid]
		lines += "%s — %d/%d (%.2f) — série %d\n" % [
			s.get("name", str(pid)), s["kills"], s["deaths"], GameState.get_kd(pid), s["kill_streak"],
		]
	var done := GameState.round_history.size()
	if done > 0:
		lines += "[center][b]Moyenne sur %d round%s[/b][/center]\n" % [done, "s" if done > 1 else ""]
		for pid in _ranked_ids(true):
			lines += "%s — %.2f\n" % [GameState.player_stats[pid].get("name", str(pid)), GameState.get_average_kd(pid)]
	scoreboard.text = lines
