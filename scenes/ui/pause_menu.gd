extends CanvasLayer
## Menu d'Échap : reprendre, régler le volume, reconfigurer les touches, abandonner la querelle.

const ControlsPanel := preload("res://scenes/ui/controls_panel.gd")

var _root: Control
var _center: Control
var _controls: Control
var _volume_label: Label


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	var dim := ColorRect.new()
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.01, 0.0, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dim)

	_center = CenterContainer.new()
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(520, 0)
	_center.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)
	box.add_child(UIStyle.title("Intermède", 32))
	box.add_child(HSeparator.new())
	_btn(box, "Reprendre la Querelle", _resume)

	_volume_label = Label.new()
	_volume_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_volume_label)
	var slider := HSlider.new()
	slider.name = "VolumeSlider"
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.05
	slider.value = Sfx.volume
	slider.custom_minimum_size = Vector2(0, 24)
	slider.value_changed.connect(_on_volume_changed)
	box.add_child(slider)
	_refresh_volume_label()

	_btn(box, "Configurer les Touches", _show_binds)
	_btn(box, "Abandonner la Querelle", _quit)
	_set_open(false)


func _btn(parent: Control, text: String, cb: Callable) -> void:
	var b := UIStyle.button(text)
	b.pressed.connect(cb)
	parent.add_child(b)


func _unhandled_input(event: InputEvent) -> void:
	# Tant que le panneau des touches est ouvert, c'est lui qui traite Échap.
	if is_instance_valid(_controls):
		return
	if event.is_action_pressed("pause"):
		_set_open(not visible)
		get_viewport().set_input_as_handled()


func _set_open(open: bool) -> void:
	visible = open
	GameState.menu_open = open
	# Pas de pause du SceneTree : en LAN, le sablier et les adversaires continuent.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if open else Input.MOUSE_MODE_CAPTURED
	if not open:
		_close_binds()


func _resume() -> void:
	_set_open(false)


func _on_volume_changed(value: float) -> void:
	Sfx.set_volume(value)
	_refresh_volume_label()
	Sfx.play_ui("arme")  # donne à entendre le réglage


func _refresh_volume_label() -> void:
	_volume_label.text = "Volume des bruitages : %d %%" % roundi(Sfx.volume * 100.0)


## Le panneau des touches est le même qu'au menu principal.
func _show_binds() -> void:
	if is_instance_valid(_controls):
		return
	_center.visible = false
	_controls = ControlsPanel.new()
	_controls.closed.connect(_on_binds_closed)
	_root.add_child(_controls)


func _on_binds_closed() -> void:
	_controls = null
	_center.visible = true


func _close_binds() -> void:
	if is_instance_valid(_controls):
		_controls.queue_free()
	_controls = null
	_center.visible = true


func _quit() -> void:
	_set_open(false)
	NetworkManager.disconnect_game()
	get_tree().change_scene_to_file("res://scenes/ui/main_menu.tscn")


func _exit_tree() -> void:
	GameState.menu_open = false
