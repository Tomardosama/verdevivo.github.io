extends PanelContainer
class_name TRushOptionsPanel
## Panel de opciones (lo usan el menú principal y la pausa). Cada cambio se aplica
## y se guarda al instante con el autoload Settings.

signal closed

var _rows: VBoxContainer
var _first_control: Control


func _ready() -> void:
	add_theme_stylebox_override("panel", TRushUI.panel_style())
	custom_minimum_size = Vector2(560, 0)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	box.add_child(TRushUI.label(tr("OPCIONES"), 24))
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 8)
	box.add_child(_rows)
	_build_rows()
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	box.add_child(buttons)
	var reset := TRushUI.button(tr("RESTABLECER"))
	reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset.pressed.connect(_on_reset)
	buttons.add_child(reset)
	var back := TRushUI.button(tr("VOLVER"))
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(func() -> void:
		visible = false
		closed.emit())
	buttons.add_child(back)


func open() -> void:
	visible = true
	if _first_control:
		_first_control.grab_focus.call_deferred()


func _build_rows() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_first_control = null
	var sensitivity := Settings.range_of("mouse_sensitivity")
	_slider(tr("Sensibilidad del mouse"), "mouse_sensitivity", sensitivity.x, sensitivity.y, 0.0001, func(v: float) -> String: return String.num(v * 1000.0, 1))
	_check(tr("Invertir eje Y"), "invert_y")
	var fov := Settings.range_of("fov")
	_slider(tr("Campo de visión"), "fov", fov.x, fov.y, 1.0, func(v: float) -> String: return "%d°" % int(v))
	for entry: Array in [["master_volume", tr("Volumen general")], ["music_volume", tr("Música")], ["sfx_volume", tr("Efectos")], ["ambient_volume", tr("Ambiente")]]:
		_slider(str(entry[1]), str(entry[0]), 0.0, 1.0, 0.01, func(v: float) -> String: return "%d%%" % int(round(v * 100.0)))
	var qualities: Array[String] = []
	for level: Variant in Settings.defaults.get("quality_levels", []):
		qualities.append(tr(str((level as Dictionary).get("name", ""))))
	_options(tr("Calidad gráfica"), "quality", qualities, [0, 1, 2])
	_check(tr("Pantalla completa"), "fullscreen")
	var language_names: Array[String] = []
	var language_ids: Array = []
	for language: Variant in Settings.defaults.get("languages", []):
		language_names.append(str((language as Dictionary).get("name", "")))
		language_ids.append(str((language as Dictionary).get("id", "")))
	_options(tr("Idioma"), "language", language_names, language_ids)
	_rows.add_child(TRushUI.wrapped_label(tr("La calidad gráfica cambia el detalle del mundo al volver a cargar el bioma."), 12, TRushUI.MUTED_COLOR))


func _row(title: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var name_label := TRushUI.label(title, 15)
	name_label.custom_minimum_size = Vector2(220, 0)
	row.add_child(name_label)
	_rows.add_child(row)
	return row


func _remember_focus(control: Control) -> void:
	if _first_control == null:
		_first_control = control


func _slider(title: String, key: String, min_value: float, max_value: float, step: float, format: Callable) -> void:
	var row := _row(title)
	var slider := HSlider.new()
	slider.min_value = min_value
	slider.max_value = max_value
	slider.step = step
	slider.value = Settings.get_float(key)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.focus_mode = Control.FOCUS_ALL
	row.add_child(slider)
	var value_label := TRushUI.label(str(format.call(slider.value)), 14, TRushUI.MUTED_COLOR)
	value_label.custom_minimum_size = Vector2(60, 0)
	row.add_child(value_label)
	slider.value_changed.connect(func(value: float) -> void:
		value_label.text = str(format.call(value))
		Settings.set_value(key, value))
	_remember_focus(slider)


func _check(title: String, key: String) -> void:
	var row := _row(title)
	var toggle := CheckButton.new()
	toggle.button_pressed = Settings.get_bool(key)
	toggle.toggled.connect(func(pressed: bool) -> void: Settings.set_value(key, pressed))
	row.add_child(toggle)
	_remember_focus(toggle)


func _options(title: String, key: String, names: Array[String], ids: Array) -> void:
	var row := _row(title)
	var picker := OptionButton.new()
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for i in range(names.size()):
		picker.add_item(names[i], i)
	var current: Variant = Settings.get_value(key)
	for i in range(ids.size()):
		if str(ids[i]) == str(current):
			picker.select(i)
	picker.item_selected.connect(func(index: int) -> void:
		Settings.set_value(key, ids[index])
		# Al cambiar de idioma se rearma el panel con los textos traducidos.
		if key == "language":
			_build_rows.call_deferred())
	row.add_child(picker)
	_remember_focus(picker)


func _on_reset() -> void:
	Settings.reset_to_defaults()
	Settings.save_settings()
	Settings.apply()
	_build_rows()
