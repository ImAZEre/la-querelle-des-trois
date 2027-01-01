extends Control

const ControlsPanel := preload("res://scenes/ui/controls_panel.gd")

@onready var name_edit: LineEdit = %NameEdit
@onready var subtitle: Label = %Subtitle
@onready var vbox: VBoxContainer = $Center/Panel/VBox

var _controls: Control


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameState.menu_open = false
	name_edit.text = GameState.local_player_name
	subtitle.text = "De deux à huit âmes. Une arène. Nulle pitié.  —  %s" % Updater.label()
	# Bouton touches, placé juste avant « Se retirer ».
	var controls_btn := Button.new()
	controls_btn.text = "Disposition des Touches"
	controls_btn.custom_minimum_size = Vector2(0, 36)
	controls_btn.pressed.connect(_on_controls_pressed)
	vbox.add_child(controls_btn)
	vbox.move_child(controls_btn, vbox.get_child_count() - 2)

	# Après une mise à jour reçue par LAN : on regagne le même Salon.
	var rejoin: Dictionary = Updater.take_rejoin()
	if not rejoin.is_empty():
		var n := str(rejoin.get("name", "")).strip_edges()
		if not n.is_empty():
			GameState.local_player_name = n
			name_edit.text = n
		GameState.set_meta("lobby_intent", "rejoin")
		GameState.set_meta("rejoin_address", str(rejoin["address"]))
		GameState.set_meta("rejoin_port", int(rejoin["port"]))
		get_tree().change_scene_to_file.call_deferred("res://scenes/ui/lobby.tscn")


func _on_host_pressed() -> void:
	_save_name()
	GameState.set_meta("lobby_intent", "host")
	get_tree().change_scene_to_file("res://scenes/ui/lobby.tscn")


func _on_join_pressed() -> void:
	_save_name()
	GameState.set_meta("lobby_intent", "join")
	get_tree().change_scene_to_file("res://scenes/ui/lobby.tscn")


func _on_controls_pressed() -> void:
	if is_instance_valid(_controls):
		return
	_controls = ControlsPanel.new()
	add_child(_controls)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _save_name() -> void:
	var n := name_edit.text.strip_edges()
	GameState.local_player_name = n if not n.is_empty() else "Duelliste"
