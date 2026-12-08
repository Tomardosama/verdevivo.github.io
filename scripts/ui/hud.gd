extends CanvasLayer
class_name TRushHUD
## Interfaz del juego. No contiene reglas: main.gd le pasa los datos ya calculados.

signal upgrade_requested(upgrade_id: String)
signal buy_mode_changed(mode: int)
signal prestige_requested

const BUY_MAX: int = -1
const MESSAGE_DURATION: float = 3.8
const QUEUED_MESSAGE_DURATION: float = 2.4
const TEXT_COLOR := Color(0.91, 0.95, 0.89)
const MUTED_COLOR := Color(0.70, 0.79, 0.72)
const DISABLED_TEXT_COLOR := Color(0.55, 0.60, 0.56)

var money_label: Label
var income_label: Label
var combo_label: Label
var compost_label: Label
var bag_label: Label
var progress_label: Label
var phase_label: Label
var mission_label: Label
var shop_hint_label: Label
var stats_label: Label
var message_label: Label
var upgrade_box: VBoxContainer
var automation_box: VBoxContainer
var tab_buttons: Dictionary = {}
var offline_panel: PanelContainer
var offline_label: Label
var upgrade_buttons: Dictionary = {}
var buy_mode_buttons: Dictionary = {}
var bestiary_panel: PanelContainer
var bestiary_list: VBoxContainer
var stats_panel: PanelContainer
var menu_panel: PanelContainer
var notification_panel: PanelContainer

var _message_queue: Array[String] = []
var _message_time_left: float = 0.0


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var column := VBoxContainer.new()
	column.position = Vector2(22, 20)
	column.custom_minimum_size = Vector2(420, 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 12)
	root.add_child(column)

	var status_panel := _make_panel()
	column.add_child(status_panel)
	var status_box := VBoxContainer.new()
	status_box.add_theme_constant_override("separation", 7)
	status_panel.add_child(status_box)
	money_label = _make_label("✦  $0", 23)
	income_label = _make_label("", 14, Color(0.62, 0.90, 0.62))
	combo_label = _make_label("", 16, Color(1.0, 0.84, 0.40))
	combo_label.visible = false
	bag_label = _make_label("", 18)
	progress_label = _make_label("", 17)
	phase_label = _make_label("", 17)
	mission_label = _make_label("", 14)
	for label in [money_label, income_label, combo_label, bag_label, progress_label, phase_label, mission_label]:
		status_box.add_child(label)

	var upgrades_panel := _make_panel()
	column.add_child(upgrades_panel)
	var shop_box := VBoxContainer.new()
	shop_box.add_theme_constant_override("separation", 6)
	upgrades_panel.add_child(shop_box)
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 6)
	shop_box.add_child(tab_row)
	var tab_group := ButtonGroup.new()
	for tab: Array in [["upgrades", tr("MEJORAS")], ["automation", tr("AUTOMATIZACIÓN")]]:
		var tab_button := _make_button(str(tab[1]))
		tab_button.toggle_mode = true
		tab_button.button_group = tab_group
		tab_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_button.pressed.connect(_show_tab.bind(str(tab[0])))
		tab_row.add_child(tab_button)
		tab_buttons[str(tab[0])] = tab_button
	shop_hint_label = _make_label(tr("Comprá en cualquier momento, de día o de noche"), 12, MUTED_COLOR)
	shop_box.add_child(shop_hint_label)
	var mode_row := HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 6)
	shop_box.add_child(mode_row)
	mode_row.add_child(_make_label(tr("Comprar:"), 13, MUTED_COLOR))
	var mode_group := ButtonGroup.new()
	for mode: int in [1, 10, BUY_MAX]:
		var mode_button := _make_button(tr("Máx.") if mode == BUY_MAX else "×%d" % mode)
		mode_button.toggle_mode = true
		mode_button.button_group = mode_group
		mode_button.custom_minimum_size = Vector2(64, 30)
		mode_button.pressed.connect(_on_buy_mode_pressed.bind(mode))
		mode_row.add_child(mode_button)
		buy_mode_buttons[mode] = mode_button
	upgrade_box = VBoxContainer.new()
	upgrade_box.add_theme_constant_override("separation", 6)
	shop_box.add_child(upgrade_box)
	automation_box = VBoxContainer.new()
	automation_box.add_theme_constant_override("separation", 6)
	shop_box.add_child(automation_box)
	compost_label = _make_label("", 12, MUTED_COLOR)
	shop_box.add_child(compost_label)
	_show_tab("upgrades")
	var prestige_button := _make_button(tr("✧  RESTAURAR BIOMA · PRESTIGIO"))
	prestige_button.pressed.connect(func() -> void: prestige_requested.emit())
	shop_box.add_child(prestige_button)

	var button_row := HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 10)
	column.add_child(button_row)
	var bestiary_button := _make_button(tr("📖  BESTIARIO"))
	bestiary_button.custom_minimum_size = Vector2(150, 42)
	bestiary_button.pressed.connect(toggle_bestiary)
	button_row.add_child(bestiary_button)
	var stats_button := _make_button(tr("ESTADÍSTICAS"))
	stats_button.custom_minimum_size = Vector2(150, 42)
	stats_button.pressed.connect(_toggle_stats)
	button_row.add_child(stats_button)
	var menu_button := _make_button(tr("MENÚ"))
	menu_button.custom_minimum_size = Vector2(100, 42)
	menu_button.pressed.connect(_toggle_menu)
	button_row.add_child(menu_button)

	menu_panel = _make_panel(Vector2(440, 300))
	menu_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu_panel.visible = false
	root.add_child(menu_panel)
	var menu_box := VBoxContainer.new()
	menu_panel.add_child(menu_box)
	menu_box.add_child(_make_label(tr("TRush · RESTAURACIÓN"), 24))
	menu_box.add_child(_make_label(tr("Explorá, recuperá residuos y devolvele la vida al bosque."), 15))
	var resume_button := _make_button(tr("CONTINUAR JUGANDO"))
	resume_button.pressed.connect(_toggle_menu)
	menu_box.add_child(resume_button)
	var menu_stats_button := _make_button(tr("VER ESTADÍSTICAS"))
	menu_stats_button.pressed.connect(_toggle_stats)
	menu_box.add_child(menu_stats_button)
	menu_box.add_child(_make_label(tr("WASD mover · Shift correr · Clic recoger · E reciclar"), 13))

	bestiary_panel = _make_panel(Vector2(430, 330))
	bestiary_panel.position = Vector2(470, 210)
	bestiary_panel.visible = false
	root.add_child(bestiary_panel)
	bestiary_list = VBoxContainer.new()
	bestiary_list.add_theme_constant_override("separation", 10)
	bestiary_panel.add_child(bestiary_list)
	bestiary_list.add_child(_make_label(tr("BESTIARIO DEL BOSQUE"), 21))

	stats_panel = _make_panel(Vector2(430, 250))
	stats_panel.position = Vector2(470, 210)
	stats_panel.visible = false
	root.add_child(stats_panel)
	var stats_box := VBoxContainer.new()
	stats_panel.add_child(stats_box)
	stats_box.add_child(_make_label(tr("RESUMEN DE PARTIDA"), 20))
	stats_label = _make_label(tr("Todavía no hay estadísticas."), 16)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_box.add_child(stats_label)

	var help_panel := _make_panel(Vector2(700, 46))
	help_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	help_panel.position = Vector2(22, -62)
	root.add_child(help_panel)
	help_panel.add_child(_make_label(tr("WASD mover   ·   Shift correr   ·   Clic recoger   ·   E reciclar   ·   T plantar (noche)   ·   Esc liberar mouse"), 13))

	notification_panel = _make_panel(Vector2(560, 62))
	notification_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	notification_panel.offset_left = -280
	notification_panel.offset_right = 280
	notification_panel.offset_top = 26
	notification_panel.visible = false
	root.add_child(notification_panel)
	message_label = _make_label("", 18)
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notification_panel.add_child(message_label)

	offline_panel = _make_panel(Vector2(480, 0))
	offline_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	offline_panel.offset_left = -240
	offline_panel.offset_right = 240
	offline_panel.offset_top = -140
	offline_panel.visible = false
	root.add_child(offline_panel)
	var offline_box := VBoxContainer.new()
	offline_box.add_theme_constant_override("separation", 10)
	offline_panel.add_child(offline_box)
	offline_box.add_child(_make_label(tr("MIENTRAS NO ESTABAS…"), 22))
	offline_label = _make_label("", 16)
	offline_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	offline_box.add_child(offline_label)
	var offline_button := _make_button(tr("¡A SEGUIR RESTAURANDO!"))
	offline_button.pressed.connect(func() -> void: offline_panel.visible = false)
	offline_box.add_child(offline_button)


func _process(delta: float) -> void:
	if _message_time_left <= 0.0:
		return
	_message_time_left -= delta
	if _message_time_left <= 0.0:
		if _message_queue.is_empty():
			notification_panel.visible = false
		else:
			_display_message(_message_queue.pop_front())


# --- Construcción --------------------------------------------------------

func _make_panel(min_size: Vector2 = Vector2.ZERO) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.105, 0.085, 0.91)
	style.border_color = Color(0.36, 0.57, 0.39, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(18)
	style.content_margin_left = 15
	style.content_margin_right = 15
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_button(value: String) -> Button:
	var button := Button.new()
	button.text = value
	button.custom_minimum_size = Vector2(0, 37)
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_disabled_color", DISABLED_TEXT_COLOR)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.13, 0.24, 0.18, 0.98)
	normal.border_color = Color(0.32, 0.48, 0.34)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(12)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.19, 0.34, 0.23, 1.0)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.24, 0.45, 0.29, 1.0)
	pressed.border_color = Color(0.62, 0.86, 0.58)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.09, 0.12, 0.10, 0.8)
	disabled.border_color = Color(0.22, 0.28, 0.23)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("disabled", disabled)
	return button


func _make_label(value: String, font_size: int, color: Color = TEXT_COLOR) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


# --- Mejoras -------------------------------------------------------------

## Crea un botón por mejora o automatización. Cada definición indica su "tab".
func set_shop_definitions(definitions: Array[Dictionary]) -> void:
	for box: VBoxContainer in [upgrade_box, automation_box]:
		for child in box.get_children():
			child.queue_free()
	upgrade_buttons.clear()
	for definition in definitions:
		var upgrade_id := str(definition.get("id", ""))
		var button := _make_button(tr(str(definition.get("name", upgrade_id))))
		button.custom_minimum_size = Vector2(0, 52)
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.tooltip_text = tr(str(definition.get("description", "")))
		button.pressed.connect(_on_upgrade_pressed.bind(upgrade_id))
		var box := automation_box if str(definition.get("tab", "upgrades")) == "automation" else upgrade_box
		box.add_child(button)
		upgrade_buttons[upgrade_id] = button


## rows: [{id, name, level, quantity, cost_text, current_text, next_text, affordable, maxed, locked, lock_text}]
func refresh_upgrades(rows: Array[Dictionary]) -> void:
	for row in rows:
		var button := upgrade_buttons.get(str(row.get("id", ""))) as Button
		if button == null:
			continue
		var display_name := tr(str(row.get("name", "")))
		if bool(row.get("locked", false)):
			button.text = "🔒  %s\n%s" % [display_name, row.get("lock_text", "")]
			button.disabled = true
			continue
		var title := "%s · %s %d" % [display_name, tr("Nv."), int(row.get("level", 0))]
		if bool(row.get("maxed", false)):
			button.text = "%s  (%s)\n%s" % [title, tr("MÁX."), row.get("current_text", "")]
			button.disabled = true
			continue
		var quantity := int(row.get("quantity", 1))
		var quantity_text := "  +%d" % quantity if quantity > 1 else ""
		button.text = "%s%s\n%s → %s   ·   %s" % [title, quantity_text, row.get("current_text", ""), row.get("next_text", ""), row.get("cost_text", "")]
		button.disabled = not bool(row.get("affordable", false))


func _show_tab(tab: String) -> void:
	upgrade_box.visible = tab == "upgrades"
	automation_box.visible = tab == "automation"
	compost_label.visible = tab == "automation"
	var button := tab_buttons.get(tab) as Button
	if button:
		button.set_pressed_no_signal(true)


func set_buy_mode(mode: int) -> void:
	var button := buy_mode_buttons.get(mode) as Button
	if button:
		button.set_pressed_no_signal(true)


func _on_upgrade_pressed(upgrade_id: String) -> void:
	upgrade_requested.emit(upgrade_id)


func _on_buy_mode_pressed(mode: int) -> void:
	buy_mode_changed.emit(mode)


# --- Estado --------------------------------------------------------------

func update_bag(current: int, capacity: int) -> void:
	bag_label.text = "♧  %s %d / %d" % [tr("Bolsa"), current, capacity]


func update_money(money_text: String) -> void:
	money_label.text = "✦  " + money_text


func update_income(rate_text: String) -> void:
	income_label.text = tr("Producción: %s") % rate_text


func update_combo(count: int, multiplier: float) -> void:
	combo_label.visible = count > 1
	combo_label.text = tr("Combo ×%d  ·  recompensa ×%.1f") % [count, multiplier]


func update_compost(stock: float, cap: float) -> void:
	compost_label.text = tr("Material en la compostadora: %d / %d") % [int(stock), int(cap)]


func show_offline_report(text: String) -> void:
	offline_label.text = text
	offline_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func update_progress(percent: int) -> void:
	progress_label.text = tr("Bosque %d%% restaurado") % percent


func update_phase(is_day: bool, seconds_left: int) -> void:
	var minutes := int(seconds_left / 60.0)
	var seconds := seconds_left % 60
	phase_label.text = "%s  %s  ·  %02d:%02d" % ["☀" if is_day else "☾", tr("DÍA") if is_day else tr("NOCHE"), minutes, seconds]


func update_mission(value: String) -> void:
	mission_label.text = tr("MISIÓN") + " · " + value


func update_stats(money_text: String, collected: int, prestige: int, achievements_text: String, elapsed_seconds: int) -> void:
	var minutes := int(elapsed_seconds / 60.0)
	stats_label.text = tr("Fondos: %s\nResiduos recuperados: %d\nPrestigios: %d\nLogros: %s\nTiempo de sesión: %02d:%02d") % [
		money_text, collected, prestige, achievements_text, minutes, elapsed_seconds % 60
	]


# --- Bestiario y paneles -------------------------------------------------

func set_bestiary(entries: Array[Dictionary]) -> void:
	for index in range(1, bestiary_list.get_child_count()):
		bestiary_list.get_child(index).queue_free()
	if entries.is_empty():
		bestiary_list.add_child(_make_label(tr("Aún no descubriste especies. Limpiá el bosque para atraer fauna."), 15))
	for entry in entries:
		var label := _make_label("✦ %s (%s)\n%s" % [
			tr(str(entry.get("name", "Especie"))), entry.get("scientific_name", ""), tr(str(entry.get("description", "")))
		], 15)
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bestiary_list.add_child(label)


func toggle_bestiary() -> void:
	bestiary_panel.visible = not bestiary_panel.visible
	stats_panel.visible = false


func _toggle_stats() -> void:
	stats_panel.visible = not stats_panel.visible
	bestiary_panel.visible = false
	menu_panel.visible = false


func _toggle_menu() -> void:
	menu_panel.visible = not menu_panel.visible
	stats_panel.visible = false
	bestiary_panel.visible = false
	if menu_panel.visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


# --- Notificaciones ------------------------------------------------------

## Muestra un aviso; si ya hay uno en pantalla, lo encola en vez de pisarlo.
func show_message(message: String) -> void:
	if _message_time_left > 0.0:
		if _message_queue.size() < 6:
			_message_queue.append(message)
		_message_time_left = minf(_message_time_left, QUEUED_MESSAGE_DURATION)
		return
	_display_message(message)


func _display_message(message: String) -> void:
	message_label.text = message
	notification_panel.visible = true
	_message_time_left = QUEUED_MESSAGE_DURATION if not _message_queue.is_empty() else MESSAGE_DURATION
