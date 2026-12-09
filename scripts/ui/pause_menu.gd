extends CanvasLayer
class_name TRushPauseMenu
## Menú de pausa (Esc / Start): pausa el árbol y ofrece continuar, opciones,
## guardar y volver al menú, o salir del juego. En las versiones de desarrollo
## (editor o export de depuración) suma un panel para darse dinero y Semillas.

## Pedido del panel de desarrollador: "money" o "seeds" con una cantidad, "phase" (pasar
## a la siguiente fase del día) o "battery" (llenar la batería). Lo atiende main.gd.
signal dev_action(action: String, amount: float)

const MENU_SCENE := "res://scenes/menu/main_menu.tscn"

var panel: PanelContainer
var options_panel: TRushOptionsPanel
var dev_panel: PanelContainer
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
	if dev_tools_enabled():
		_button(box, tr("🛠  DESARROLLADOR"), _open_dev)
	_button(box, tr("GUARDAR Y VOLVER AL MENÚ"), _to_menu)
	_button(box, tr("GUARDAR Y SALIR DEL JUEGO"), _quit)
	options_panel = TRushOptionsPanel.new()
	options_panel.visible = false
	TRushUI.center(options_panel, 560, 120)
	options_panel.closed.connect(_close_options)
	root.add_child(options_panel)
	if dev_tools_enabled():
		_build_dev_panel(root)
	root.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		if is_open():
			if options_panel.visible:
				_close_options()
			elif dev_panel != null and dev_panel.visible:
				_close_dev()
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
	if dev_panel != null:
		dev_panel.visible = false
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


## Herramientas de prueba: solo en el editor y en exports de depuración, nunca en la
## versión que se publica (export de release).
static func dev_tools_enabled() -> bool:
	return OS.is_debug_build()


func _build_dev_panel(root: Control) -> void:
	dev_panel = TRushUI.panel(Vector2(460, 0))
	TRushUI.center(dev_panel, 460, 160)
	dev_panel.visible = false
	root.add_child(dev_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	dev_panel.add_child(box)
	box.add_child(TRushUI.label(tr("DESARROLLADOR"), 22))
	box.add_child(TRushUI.wrapped_label(tr("Para probar sin esperar. El dinero que agregas aquí no suma Semillas al renacer. Este panel no aparece en la versión publicada."), 12, TRushUI.MUTED_COLOR))
	_dev_row(box, tr("Dinero"), [["+$1K", "money", 1000.0], ["+$100K", "money", 100000.0], ["+$10M", "money", 10000000.0]])
	_dev_row(box, tr("Semillas"), [["+1", "seeds", 1.0], ["+10", "seeds", 10.0], ["+100", "seeds", 100.0]])
	_dev_row(box, tr("Mundo"), [[tr("Pasar día/noche"), "phase", 0.0], [tr("Llenar batería"), "battery", 0.0]])
	_button(box, tr("VOLVER"), _close_dev)


func _dev_row(box: VBoxContainer, title: String, actions: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := TRushUI.label(title, 15)
	label.custom_minimum_size = Vector2(90, 0)
	row.add_child(label)
	for entry: Array in actions:
		var button := TRushUI.button(str(entry[0]))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size = Vector2(0, 38)
		var action := str(entry[1])
		var amount := float(entry[2])
		button.pressed.connect(func() -> void: dev_action.emit(action, amount))
		row.add_child(button)
	box.add_child(row)


func _open_dev() -> void:
	panel.visible = false
	dev_panel.visible = true


func _close_dev() -> void:
	dev_panel.visible = false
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
