extends CanvasLayer
class_name TRushPauseMenu
## Menú de pausa (Esc / Start): pausa el árbol y ofrece continuar, opciones,
## guardar y volver al menú, o salir del juego.

const MENU_SCENE := "res://scenes/menu/main_menu.tscn"

var panel: PanelContainer
var options_panel: TRushOptionsPanel
var _resume_button: Button
var _mouse_was_captured: bool = true


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	var shade := ColorRect.new()
	shade.name = "Shade"
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(shade)
	panel = TRushUI.panel(Vector2(420, 0))
	TRushUI.center(panel, 420, 220)
	root.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.add_child(TRushUI.label(tr("PAUSA"), 26))
	_resume_button = _button(box, tr("CONTINUAR"), resume)
	_button(box, tr("OPCIONES"), _open_options)
	_button(box, tr("GUARDAR Y VOLVER AL MENÚ"), _to_menu)
	_button(box, tr("GUARDAR Y SALIR DEL JUEGO"), _quit)
	options_panel = TRushOptionsPanel.new()
	options_panel.visible = false
	TRushUI.center(options_panel, 560, 120)
	options_panel.closed.connect(_close_options)
	root.add_child(options_panel)
	root.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if is_open():
			if options_panel.visible:
				_close_options()
			else:
				resume()
		else:
			open()


func is_open() -> bool:
	return (get_child(0) as Control).visible


func open() -> void:
	_mouse_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	(get_child(0) as Control).visible = true
	panel.visible = true
	options_panel.visible = false
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_resume_button.grab_focus.call_deferred()


func resume() -> void:
	(get_child(0) as Control).visible = false
	get_tree().paused = false
	if _mouse_was_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _button(box: VBoxContainer, text: String, action: Callable) -> Button:
	var button := TRushUI.button(text)
	button.custom_minimum_size = Vector2(0, 44)
	button.pressed.connect(action)
	box.add_child(button)
	return button


func _open_options() -> void:
	panel.visible = false
	options_panel.open()


func _close_options() -> void:
	options_panel.visible = false
	panel.visible = true
	_resume_button.grab_focus.call_deferred()


func _to_menu() -> void:
	GameState.save_game()
	get_tree().paused = false
	get_tree().change_scene_to_file(MENU_SCENE)


func _quit() -> void:
	GameState.save_game()
	Platform.flush()
	get_tree().quit()
