extends CanvasLayer
class_name TRushHUD
## Interfaz del juego. No contiene reglas: main.gd le pasa los datos ya calculados.

signal upgrade_requested(upgrade_id: String)
signal buy_mode_changed(mode: int)
signal talent_requested(talent_id: String)
signal rebirth_requested(biome_id: String)
signal tutorial_skip_requested
## Se abrió un panel que muestra datos (main.gd lo rellena en el momento).
signal panel_opened(panel_id: String)
## Construcciones: entrar al modo construir o mejorar la construcción número `index`.
signal build_requested(building_id: String)
signal building_upgrade_requested(index: int)
## Cesta de frutas: el jugador eligió la fruta del hueco `slot`.
signal fruit_chosen(slot: int)

const BUY_MAX: int = -1
const MESSAGE_DURATION: float = 3.8
const QUEUED_MESSAGE_DURATION: float = 2.4
const TEXT_COLOR := Color(0.91, 0.95, 0.89)
const MUTED_COLOR := Color(0.70, 0.79, 0.72)
const BAG_FULL_COLOR := Color(1.0, 0.55, 0.45)
const GOLD_COLOR := Color(1.0, 0.84, 0.40)
const SEED_COLOR := Color(0.70, 0.92, 0.48)
const OVERLAY_POSITION := Vector2(470, 110)
const OVERLAY_SIZE := Vector2(600, 600)
const COLUMN_WIDTH: float = 400.0

var money_label: Label
var income_label: Label
var combo_label: Label
var compost_label: Label
var bag_label: Label
## Bolsa dibujada abajo a la derecha (reemplaza al texto de la bolsa).
var bag_meter: TRushBagMeter
var battery_bar: ProgressBar
var battery_label: Label
var crosshair: TRushCrosshair
var shop_scroll: ScrollContainer
var progress_label: Label
var phase_label: Label
var mission_label: Label
var shop_hint_label: Label
var stats_label: Label
var message_label: Label
var upgrade_box: VBoxContainer
var automation_box: VBoxContainer
var building_box: VBoxContainer
var _building_layout: String = ""
var _building_buttons: Array[Button] = []
var build_panel: PanelContainer
var build_title_label: Label
var build_status_label: Label
var fruit_panel: PanelContainer
var fruit_box: VBoxContainer
var boosts_label: Label
var tab_buttons: Dictionary = {}
var offline_panel: PanelContainer
var offline_label: Label
var upgrade_buttons: Dictionary = {}
var buy_mode_buttons: Dictionary = {}
var hide_maxed_toggle: CheckBox
## Ids de mejoras/automatizaciones que ya están al máximo (para ocultarlas).
var _maxed_ids: Dictionary = {}
var bestiary_panel: PanelContainer
var bestiary_list: VBoxContainer
var stats_panel: PanelContainer
var menu_panel: PanelContainer
var notification_panel: PanelContainer
var biome_label: Label
var seeds_label: Label
var rebirth_button: Button
var achievements_panel: PanelContainer
var achievements_list: VBoxContainer
var talents_panel: PanelContainer
var talents_list: VBoxContainer
var rebirth_panel: PanelContainer
var rebirth_list: VBoxContainer
var bestiary_tabs: HBoxContainer
var tutorial_panel: PanelContainer
var tutorial_label: Label
var photo_flash_rect: ColorRect
var damage_flash_rect: ColorRect
var boss_panel: PanelContainer
var boss_name_label: Label
var boss_bar: ProgressBar
var health_panel: PanelContainer
var health_bar: ProgressBar
## Paneles superpuestos: abrir uno cierra los demás.
var overlay_panels: Dictionary = {}

var _bestiary_data: Array[Dictionary] = []
var _bestiary_biome: String = ""
var _rebirth_info: Dictionary = {}
var _pending_rebirth_biome: String = ""
var _last_bag_count: int = 0

var _message_queue: Array[String] = []
var _message_time_left: float = 0.0


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Columna izquierda anclada de arriba hasta la ayuda de controles: la lista de
	# mejoras se desplaza y el Renacer y los botones de abajo quedan siempre a la vista.
	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	column.offset_left = 22
	column.offset_top = 16
	column.offset_right = 22 + COLUMN_WIDTH
	column.offset_bottom = -76
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 10)
	root.add_child(column)

	var status_panel := _make_panel()
	column.add_child(status_panel)
	var status_box := VBoxContainer.new()
	status_box.add_theme_constant_override("separation", 4)
	status_panel.add_child(status_box)
	biome_label = _make_label("", 15, MUTED_COLOR)
	money_label = _make_label("✦  $0", 23)
	seeds_label = _make_label("", 15, SEED_COLOR)
	income_label = _make_label("", 14, Color(0.62, 0.90, 0.62))
	combo_label = _make_label("", 16, Color(1.0, 0.84, 0.40))
	combo_label.visible = false
	boosts_label = _make_label("", 14, Color(1.0, 0.72, 0.42))
	boosts_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	boosts_label.custom_minimum_size = Vector2(COLUMN_WIDTH - 32, 0)
	boosts_label.visible = false
	bag_label = _make_label("", 18)
	progress_label = _make_label("", 17)
	phase_label = _make_label("", 17)
	mission_label = _make_label("", 14)
	mission_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mission_label.custom_minimum_size = Vector2(COLUMN_WIDTH - 32, 0)
	for label in [biome_label, money_label, seeds_label, income_label, combo_label, boosts_label, progress_label, phase_label, mission_label]:
		status_box.add_child(label)

	var upgrades_panel := _make_panel()
	upgrades_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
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
	shop_hint_label = _make_label(tr("Compra en cualquier momento, de día o de noche"), 12, MUTED_COLOR)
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
	hide_maxed_toggle = CheckBox.new()
	hide_maxed_toggle.text = tr("Ocultar al máximo")
	hide_maxed_toggle.add_theme_font_size_override("font_size", 12)
	hide_maxed_toggle.tooltip_text = tr("Oculta las mejoras que ya llegaron a su nivel máximo.")
	hide_maxed_toggle.button_pressed = Settings.get_bool("hide_maxed_upgrades")
	hide_maxed_toggle.toggled.connect(func(on: bool) -> void:
		Settings.set_value("hide_maxed_upgrades", on)
		_apply_maxed_visibility())
	mode_row.add_child(hide_maxed_toggle)
	shop_scroll = ScrollContainer.new()
	shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shop_scroll.follow_focus = true
	shop_box.add_child(shop_scroll)
	var scroll_box := VBoxContainer.new()
	scroll_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_box.add_theme_constant_override("separation", 6)
	shop_scroll.add_child(scroll_box)
	upgrade_box = VBoxContainer.new()
	upgrade_box.add_theme_constant_override("separation", 6)
	scroll_box.add_child(upgrade_box)
	automation_box = VBoxContainer.new()
	automation_box.add_theme_constant_override("separation", 6)
	scroll_box.add_child(automation_box)
	compost_label = _make_label("", 12, MUTED_COLOR)
	compost_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll_box.add_child(compost_label)
	building_box = VBoxContainer.new()
	building_box.add_theme_constant_override("separation", 6)
	scroll_box.add_child(building_box)
	_show_tab("upgrades")
	_build_build_panel(root)
	_build_fruit_panel(root)
	rebirth_button = _make_button(tr("🌱  RENACER DEL BIOMA"))
	rebirth_button.pressed.connect(toggle_panel.bind("rebirth"))
	shop_box.add_child(rebirth_button)

	var button_row := HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 6)
	column.add_child(button_row)
	for entry: Array in [["bestiary", tr("BESTIARIO")], ["achievements", tr("LOGROS")], ["talents", tr("TALENTOS")], ["stats", tr("ESTADÍST.")], ["menu", tr("MENÚ")]]:
		var panel_button := _make_button(str(entry[1]))
		panel_button.custom_minimum_size = Vector2(0, 40)
		panel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel_button.add_theme_font_size_override("font_size", 13)
		panel_button.pressed.connect(toggle_panel.bind(str(entry[0])))
		button_row.add_child(panel_button)

	menu_panel = _make_panel(Vector2(440, 300))
	menu_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	menu_panel.visible = false
	root.add_child(menu_panel)
	var menu_box := VBoxContainer.new()
	menu_panel.add_child(menu_box)
	menu_box.add_child(_make_label(tr("TRush · RESTAURACIÓN"), 24))
	menu_box.add_child(_make_label(tr("Explora, recupera residuos y devuélvele la vida al bosque."), 15))
	var resume_button := _make_button(tr("CONTINUAR JUGANDO"))
	resume_button.pressed.connect(toggle_panel.bind("menu"))
	menu_box.add_child(resume_button)
	var menu_stats_button := _make_button(tr("VER ESTADÍSTICAS"))
	menu_stats_button.pressed.connect(toggle_panel.bind("stats"))
	menu_box.add_child(menu_stats_button)
	menu_box.add_child(_make_label(tr("WASD mover · Shift correr · Clic recoger · E reciclar · F foto"), 13))
	overlay_panels["menu"] = menu_panel

	bestiary_list = _make_overlay("bestiary", tr("BESTIARIO"))
	bestiary_panel = overlay_panels["bestiary"]
	bestiary_tabs = HBoxContainer.new()
	bestiary_tabs.add_theme_constant_override("separation", 6)
	var bestiary_outer := bestiary_list.get_parent().get_parent()
	bestiary_outer.add_child(bestiary_tabs)
	bestiary_outer.move_child(bestiary_tabs, 1)
	achievements_list = _make_overlay("achievements", tr("LOGROS"))
	achievements_panel = overlay_panels["achievements"]
	talents_list = _make_overlay("talents", tr("ÁRBOL DE TALENTOS"))
	talents_panel = overlay_panels["talents"]
	rebirth_list = _make_overlay("rebirth", tr("RENACER DEL BIOMA"))
	rebirth_panel = overlay_panels["rebirth"]
	var stats_box := _make_overlay("stats", tr("RESUMEN DE PARTIDA"))
	stats_panel = overlay_panels["stats"]
	stats_label = _make_label(tr("Todavía no hay estadísticas."), 16)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_box.add_child(stats_label)

	bag_label = _make_label("", 18)
	crosshair = TRushCrosshair.new()
	crosshair.name = "Crosshair"
	root.add_child(crosshair)
	apply_crosshair_settings()
	Settings.settings_changed.connect(apply_crosshair_settings)
	bag_meter = TRushBagMeter.new()
	bag_meter.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	bag_meter.offset_left = -230
	bag_meter.offset_top = -220
	bag_meter.offset_right = -30
	bag_meter.offset_bottom = -30
	root.add_child(bag_meter)
	_build_battery(root)

	var help_panel := _make_panel(Vector2(700, 46))
	help_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	help_panel.position = Vector2(22, -62)
	root.add_child(help_panel)
	help_panel.add_child(_make_label(tr("WASD mover   ·   Shift correr   ·   Clic recoger   ·   E reciclar   ·   F foto   ·   T plantar (noche)   ·   Tab mouse   ·   Esc pausa"), 13))

	tutorial_panel = _make_panel(Vector2(620, 0))
	tutorial_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	tutorial_panel.offset_left = -310
	tutorial_panel.offset_right = 310
	tutorial_panel.offset_top = -190
	tutorial_panel.offset_bottom = -90
	tutorial_panel.visible = false
	root.add_child(tutorial_panel)
	var tutorial_box := HBoxContainer.new()
	tutorial_box.add_theme_constant_override("separation", 12)
	tutorial_panel.add_child(tutorial_box)
	tutorial_label = _make_label("", 17, GOLD_COLOR)
	tutorial_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tutorial_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tutorial_box.add_child(tutorial_label)
	var skip_button := _make_button(tr("Saltar tutorial"))
	skip_button.pressed.connect(func() -> void: tutorial_skip_requested.emit())
	tutorial_box.add_child(skip_button)

	photo_flash_rect = ColorRect.new()
	photo_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	photo_flash_rect.color = Color(1, 1, 1, 0)
	photo_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(photo_flash_rect)
	damage_flash_rect = ColorRect.new()
	damage_flash_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	damage_flash_rect.color = Color(0.8, 0.05, 0.0, 0)
	damage_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(damage_flash_rect)
	_build_boss_and_health(root)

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
	offline_panel.mouse_filter = Control.MOUSE_FILTER_STOP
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
	return TRushUI.panel(min_size)


func _make_button(value: String) -> Button:
	return TRushUI.button(value)


func _make_label(value: String, font_size: int, color: Color = TEXT_COLOR) -> Label:
	return TRushUI.label(value, font_size, color)


## Panel superpuesto con título, botón de cierre y contenido desplazable.
func _make_overlay(panel_id: String, title: String) -> VBoxContainer:
	var panel := _make_panel(OVERLAY_SIZE)
	panel.position = OVERLAY_POSITION
	# Que ningún clic sobre el panel (márgenes, título, huecos) llegue al juego:
	# si no, el jugador recaptura el mouse con el panel todavía abierto.
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.visible = false
	get_child(0).add_child(panel)
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)
	var header := HBoxContainer.new()
	outer.add_child(header)
	var title_label := _make_label(title, 21)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	var close_button := _make_button("✕")
	close_button.custom_minimum_size = Vector2(40, 34)
	close_button.pressed.connect(toggle_panel.bind(panel_id))
	header.add_child(close_button)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(OVERLAY_SIZE.x - 30, OVERLAY_SIZE.y - 90)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 8)
	scroll.add_child(content)
	overlay_panels[panel_id] = panel
	return content


func _clear(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()


func _wrapped_label(value: String, font_size: int, color: Color = TEXT_COLOR) -> Label:
	var label := _make_label(value, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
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
			_maxed_ids[str(row.get("id", ""))] = true
			button.text = "%s  (%s)\n%s" % [title, tr("MÁX."), row.get("current_text", "")]
			if not str(row.get("look_text", "")).is_empty():
				button.text += "\n" + str(row.get("look_text", ""))
			button.disabled = true
			continue
		var quantity := int(row.get("quantity", 1))
		var quantity_text := "  +%d" % quantity if quantity > 1 else ""
		button.text = "%s%s\n%s → %s   ·   %s" % [title, quantity_text, row.get("current_text", ""), row.get("next_text", ""), row.get("cost_text", "")]
		if not str(row.get("look_text", "")).is_empty():
			button.text += "\n" + str(row.get("look_text", ""))
		button.disabled = not bool(row.get("affordable", false))
	_apply_maxed_visibility()


# --- Construcciones ------------------------------------------------------

## rows: [{kind: "header"|"note"|"build"|"upgrade", text, disabled, id (build), index (upgrade), tooltip}]
## Los botones se recrean solo si cambia la estructura; si no, se actualiza el texto
## (así no se pierde el foco ni el clic mientras se refresca cada medio segundo).
func set_buildings(rows: Array[Dictionary]) -> void:
	var layout := ""
	for row in rows:
		layout += "%s:%s:%s|" % [row.get("kind", ""), row.get("id", ""), row.get("index", -1)]
	if layout != _building_layout:
		_building_layout = layout
		_clear(building_box)
		_building_buttons.clear()
		for row in rows:
			var kind := str(row.get("kind", ""))
			if kind == "header" or kind == "note":
				var header := _wrapped_label("", 14, GOLD_COLOR) if kind == "header" else _wrapped_label("", 12, MUTED_COLOR)
				building_box.add_child(header)
				_building_buttons.append(null)
				continue
			var button := _make_button("")
			button.custom_minimum_size = Vector2(0, 52)
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			if str(row.get("kind", "")) == "build":
				button.pressed.connect(func() -> void: build_requested.emit(str(row.get("id", ""))))
			else:
				button.pressed.connect(func() -> void: building_upgrade_requested.emit(int(row.get("index", -1))))
			building_box.add_child(button)
			_building_buttons.append(button)
	var children := building_box.get_children()
	for i in range(mini(rows.size(), children.size())):
		var row := rows[i]
		if children[i] is Label:
			(children[i] as Label).text = str(row.get("text", ""))
		elif children[i] is Button:
			var button := children[i] as Button
			button.text = str(row.get("text", ""))
			button.disabled = bool(row.get("disabled", false))
			button.tooltip_text = str(row.get("tooltip", ""))


## Barra inferior del modo construir: qué se construye, si se puede y los controles.
func show_build_mode(title: String) -> void:
	build_title_label.text = tr("MODO CONSTRUIR · %s") % title
	build_status_label.text = ""
	build_panel.visible = true


func update_build_status(valid: bool, reason: String) -> void:
	if valid:
		build_status_label.text = tr("✔ Se puede construir aquí")
		build_status_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.6))
	else:
		build_status_label.text = "✖ " + reason
		build_status_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.45))


func hide_build_mode() -> void:
	build_panel.visible = false


func _build_build_panel(root: Control) -> void:
	build_panel = _make_panel(Vector2(560, 0))
	build_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	build_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	build_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	build_panel.offset_left = -280
	build_panel.offset_right = 280
	build_panel.offset_bottom = -96
	build_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	build_panel.visible = false
	root.add_child(build_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	build_panel.add_child(box)
	build_title_label = _make_label("", 17, GOLD_COLOR)
	build_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(build_title_label)
	build_status_label = _make_label("", 16)
	build_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	build_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(build_status_label)
	var help := _make_label(tr("Clic izq.: construir   ·   R / rueda: girar   ·   Clic der. / Esc: cancelar"), 13, MUTED_COLOR)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(help)


# --- Cesta de frutas -----------------------------------------------------

func _build_fruit_panel(root: Control) -> void:
	fruit_panel = _make_panel(Vector2(520, 0))
	fruit_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	fruit_panel.offset_left = -260
	fruit_panel.offset_right = 260
	fruit_panel.offset_top = -170
	fruit_panel.visible = false
	fruit_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(fruit_panel)
	fruit_box = VBoxContainer.new()
	fruit_box.add_theme_constant_override("separation", 10)
	fruit_panel.add_child(fruit_box)


## Muestra las frutas de la cesta para elegir una. Cada opción: {slot, name, effect, color}.
func show_fruit_choice(options: Array[Dictionary], duration_seconds: float) -> void:
	_clear(fruit_box)
	var title := _make_label(tr("CESTA DE FRUTAS"), 22, GOLD_COLOR)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fruit_box.add_child(title)
	var hint := TRushUI.wrapped_label(tr("Elige una fruta para comer: su efecto dura %s. Las demás se pierden y la cesta vuelve a llenarse al amanecer.") % Economy.format_clock(duration_seconds), 15, MUTED_COLOR)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fruit_box.add_child(hint)
	for option in options:
		var button := _make_button("●  %s
%s" % [str(option.get("name", "")), str(option.get("effect", ""))])
		button.custom_minimum_size = Vector2(0, 58)
		button.add_theme_color_override("font_color", (option.get("color", Color.WHITE) as Color).lerp(Color.WHITE, 0.35))
		button.pressed.connect(_on_fruit_pressed.bind(int(option.get("slot", 0))))
		fruit_box.add_child(button)
	var close_button := _make_button(tr("Ahora no"))
	close_button.pressed.connect(hide_fruit_choice)
	fruit_box.add_child(close_button)
	fruit_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func hide_fruit_choice() -> void:
	if fruit_panel == null or not fruit_panel.visible:
		return
	fruit_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_fruit_choice_open() -> bool:
	return fruit_panel != null and fruit_panel.visible


func _on_fruit_pressed(slot: int) -> void:
	hide_fruit_choice()
	fruit_chosen.emit(slot)


## Efectos de frutas activos con los segundos que les quedan (vacío = se oculta).
func update_boosts(text: String) -> void:
	boosts_label.visible = not text.is_empty()
	boosts_label.text = text


func _apply_maxed_visibility() -> void:
	var hide_maxed := hide_maxed_toggle != null and hide_maxed_toggle.button_pressed
	for upgrade_id: Variant in upgrade_buttons:
		(upgrade_buttons[upgrade_id] as Button).visible = not (hide_maxed and _maxed_ids.has(upgrade_id))


func _show_tab(tab: String) -> void:
	upgrade_box.visible = tab == "upgrades"
	automation_box.visible = tab == "automation"
	compost_label.visible = tab == "automation"
	building_box.visible = tab == "automation"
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

func _build_battery(root: Control) -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	box.offset_left = -230
	box.offset_right = -30
	box.offset_top = -262
	box.offset_bottom = -222
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	box.visible = false
	root.add_child(box)
	battery_label = _make_label("", 13)
	battery_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(battery_label)
	battery_bar = ProgressBar.new()
	battery_bar.custom_minimum_size = Vector2(0, 12)
	battery_bar.show_percentage = false
	battery_bar.max_value = 1.0
	battery_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var back := StyleBoxFlat.new()
	back.bg_color = Color(0.05, 0.08, 0.07, 0.85)
	back.set_corner_radius_all(6)
	battery_bar.add_theme_stylebox_override("background", back)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.98, 0.82, 0.3)
	fill.set_corner_radius_all(6)
	battery_bar.add_theme_stylebox_override("fill", fill)
	box.add_child(battery_bar)


## Batería solar de la aspiradora: amarilla cargando con sol, roja si se agotó.
func update_battery(visible_now: bool, ratio: float, depleted: bool, sunny: bool) -> void:
	var box := battery_bar.get_parent() as Control
	box.visible = visible_now
	if not visible_now:
		return
	battery_bar.value = ratio
	var fill := battery_bar.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = Color(0.95, 0.35, 0.3) if depleted or ratio < 0.2 else Color(0.98, 0.82, 0.3)
	var state := tr("recargando…") if depleted else (tr("☀ con sol") if sunny else tr("☾ poca luz"))
	battery_label.text = tr("Batería %d%% · %s") % [int(round(ratio * 100.0)), state]


func update_bag(current: int, capacity: int) -> void:
	bag_label.text = "%s %d / %d" % [tr("Bolsa"), current, capacity]
	bag_meter.set_load(current, capacity)
	_last_bag_count = current


## Con el mouse liberado (o con mando), pone el foco en la primera compra disponible.
func focus_shop() -> void:
	for box: VBoxContainer in [upgrade_box, automation_box, building_box]:
		if not box.visible:
			continue
		for child in box.get_children():
			var button := child as Button
			if button != null and not button.disabled:
				button.grab_focus()
				return
	var tab := tab_buttons.get("upgrades") as Button
	if tab:
		tab.grab_focus()


## Estado de la mira del centro; se oculta con el mouse suelto (tienda) o en modo construir.
## Estilo, tamaño, color y opacidad de la mira (Opciones).
func apply_crosshair_settings() -> void:
	crosshair.configure(int(Settings.get_value("crosshair_style")), Settings.get_float("crosshair_size"),
		Settings.crosshair_color(), Settings.get_float("crosshair_opacity"))


func update_crosshair(aim: int, vacuuming: bool, visible_now: bool) -> void:
	crosshair.visible = visible_now
	crosshair.set_state(aim, vacuuming)


func update_money(money_text: String) -> void:
	money_label.text = "✦  " + money_text


func update_income(rate_text: String) -> void:
	income_label.text = tr("Producción: %s") % rate_text


func update_combo(count: int, multiplier: float) -> void:
	combo_label.visible = count > 1
	combo_label.text = tr("Combo ×%d  ·  recompensa ×%.1f") % [count, multiplier]


func update_compost(stock: float, cap: float) -> void:
	compost_label.text = tr("Compostera (junto a la estación): %d / %d de material. Cada residuo reciclado suma 1.") % [int(stock), int(cap)]


func show_offline_report(text: String) -> void:
	offline_label.text = text
	offline_panel.visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func update_progress(percent: int, biome_name: String = "") -> void:
	progress_label.text = tr("%s: %d%% restaurado") % [biome_name if not biome_name.is_empty() else tr("Bioma"), percent]


func update_biome(biome_name: String, cycle: int) -> void:
	biome_label.text = tr("%s · ciclo %d") % [biome_name, cycle + 1]


func _build_boss_and_health(root: Control) -> void:
	boss_panel = _make_panel(Vector2(520, 0))
	boss_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	boss_panel.offset_left = -260
	boss_panel.offset_right = 260
	boss_panel.offset_top = 100
	boss_panel.visible = false
	boss_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(boss_panel)
	var boss_box := VBoxContainer.new()
	boss_box.add_theme_constant_override("separation", 4)
	boss_panel.add_child(boss_box)
	boss_name_label = _make_label("", 17, Color(1.0, 0.7, 0.5))
	boss_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_box.add_child(boss_name_label)
	boss_bar = _make_bar(Color(0.85, 0.35, 0.2))
	boss_box.add_child(boss_bar)
	health_panel = _make_panel(Vector2(320, 0))
	health_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	health_panel.offset_left = -160
	health_panel.offset_right = 160
	health_panel.offset_top = -64
	health_panel.offset_bottom = -22
	health_panel.visible = false
	health_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(health_panel)
	health_bar = _make_bar(Color(0.45, 0.85, 0.4))
	health_panel.add_child(health_bar)


func _make_bar(fill_color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.max_value = 100.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.set_corner_radius_all(6)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0, 0, 0, 0.45)
	background.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("fill", fill)
	bar.add_theme_stylebox_override("background", background)
	return bar


## Barra del jefe de basura que está peleando (oculta si no hay ninguno cerca).
func update_boss(boss_name: String, ratio: float, visible_now: bool) -> void:
	boss_panel.visible = visible_now
	if visible_now:
		boss_name_label.text = boss_name
		boss_bar.value = clampf(ratio, 0.0, 1.0) * 100.0


## Vida del jugador: solo se muestra si no está llena o si hay pelea.
func update_health(current: float, maximum: float, in_fight: bool) -> void:
	health_bar.value = current / maxf(1.0, maximum) * 100.0
	health_panel.visible = in_fight or current < maximum


func flash_damage() -> void:
	damage_flash_rect.color.a = 0.35
	var tween := create_tween()
	tween.tween_property(damage_flash_rect, "color:a", 0.0, 0.4)


func update_seeds(seeds: int) -> void:
	seeds_label.text = tr("🌱 Semillas: %d") % seeds


func update_phase(is_day: bool, seconds_left: int) -> void:
	var minutes := int(seconds_left / 60.0)
	var seconds := seconds_left % 60
	phase_label.text = "%s  %s  ·  %02d:%02d" % ["☀" if is_day else "☾", tr("DÍA") if is_day else tr("NOCHE"), minutes, seconds]


func update_mission(value: String, progress_text: String = "") -> void:
	mission_label.text = tr("MISIÓN") + " · " + value + ("  (%s)" % progress_text if not progress_text.is_empty() else "")


func update_stats(text: String) -> void:
	stats_label.text = text


## Texto del botón de Renacer según el progreso del ciclo.
func update_rebirth_button(can_rebirth: bool, percent: int, seeds_preview: int) -> void:
	if can_rebirth:
		rebirth_button.text = tr("🌱  RENACER DEL BIOMA · +%d Semillas") % seeds_preview
	else:
		rebirth_button.text = tr("🌱  Renacer del bioma al 100%% (ahora %d%%)") % percent


# --- Bestiario -----------------------------------------------------------

## biomes: [{id, name, sighted, photographed, total, entries: [{name, scientific_name, state,
## description, habitat, role, bonus_text, colors, unlock_percent, nocturnal}]}]
## state: "unknown" (sin avistar), "sighted" (avistada) o "photographed" (ficha completa).
func set_bestiary(biomes: Array[Dictionary], current_biome: String = "") -> void:
	_bestiary_data = biomes
	if _bestiary_biome.is_empty() and not current_biome.is_empty():
		_bestiary_biome = current_biome
	_clear(bestiary_tabs)
	for biome in biomes:
		var biome_id := str(biome.get("id", ""))
		var tab := _make_button("%s  %d/%d" % [tr(str(biome.get("short_name", biome.get("name", "")))), int(biome.get("photographed", 0)), int(biome.get("total", 0))])
		tab.toggle_mode = true
		tab.button_pressed = biome_id == _bestiary_biome
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.add_theme_font_size_override("font_size", 12)
		tab.disabled = not bool(biome.get("unlocked", false))
		tab.pressed.connect(_select_bestiary_biome.bind(biome_id))
		bestiary_tabs.add_child(tab)
	_render_bestiary()


func _select_bestiary_biome(biome_id: String) -> void:
	_bestiary_biome = biome_id
	set_bestiary(_bestiary_data)


func _render_bestiary() -> void:
	_clear(bestiary_list)
	var selected: Dictionary = {}
	for biome in _bestiary_data:
		if str(biome.get("id", "")) == _bestiary_biome:
			selected = biome
	if selected.is_empty():
		return
	bestiary_list.add_child(_wrapped_label(tr("%s · %d avistadas · %d fichas completas de %d") % [
		tr(str(selected.get("name", ""))), int(selected.get("sighted", 0)), int(selected.get("photographed", 0)), int(selected.get("total", 0))
	], 14, MUTED_COLOR))
	for entry: Dictionary in selected.get("entries", []):
		bestiary_list.add_child(_bestiary_card(entry))


func _bestiary_card(entry: Dictionary) -> Control:
	var state := str(entry.get("state", "unknown"))
	var card := HBoxContainer.new()
	card.add_theme_constant_override("separation", 12)
	# Ilustración provisoria: dos colores de la especie (ver docs/ASSETS_NEEDED.md).
	var frame := ColorRect.new()
	frame.custom_minimum_size = Vector2(72, 72)
	var colors: Array = entry.get("colors", [])
	frame.color = Color(0.12, 0.15, 0.13) if state == "unknown" or colors.is_empty() else GameData.to_color(colors[0])
	card.add_child(frame)
	if state != "unknown" and colors.size() > 1:
		var inner := ColorRect.new()
		inner.color = GameData.to_color(colors[1])
		inner.position = Vector2(18, 30)
		inner.size = Vector2(36, 26)
		frame.add_child(inner)
	if state == "unknown":
		var mark := _make_label("?", 34, MUTED_COLOR)
		mark.position = Vector2(26, 12)
		frame.add_child(mark)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_child(info)
	var night := "  ☾" if bool(entry.get("nocturnal", false)) else ""
	match state:
		"unknown":
			info.add_child(_make_label("???" + night, 17, MUTED_COLOR))
			info.add_child(_wrapped_label(tr("Aparece al %d%% de restauración de este bioma.") % int(entry.get("unlock_percent", 0)), 13, MUTED_COLOR))
		"sighted":
			info.add_child(_make_label("%s%s" % [tr(str(entry.get("name", ""))), night], 17))
			info.add_child(_make_label(str(entry.get("scientific_name", "")), 13, MUTED_COLOR))
			info.add_child(_wrapped_label(tr("📷 Fotografíala con F para completar la ficha y ganar: %s") % tr(str(entry.get("bonus_text", ""))), 13, GOLD_COLOR))
		_:
			info.add_child(_make_label("✦ %s%s" % [tr(str(entry.get("name", ""))), night], 17, SEED_COLOR))
			info.add_child(_make_label(str(entry.get("scientific_name", "")), 13, MUTED_COLOR))
			info.add_child(_wrapped_label(tr(str(entry.get("description", ""))), 13))
			info.add_child(_wrapped_label(tr("Hábitat: %s") % tr(str(entry.get("habitat", ""))), 12, MUTED_COLOR))
			info.add_child(_wrapped_label(tr("Rol ecológico: %s") % tr(str(entry.get("role", ""))), 12, MUTED_COLOR))
			info.add_child(_wrapped_label(tr("Bonus permanente: %s") % tr(str(entry.get("bonus_text", ""))), 13, GOLD_COLOR))
	return card


func toggle_bestiary() -> void:
	toggle_panel("bestiary")


# --- Logros --------------------------------------------------------------

## rows: [{name, description, unlocked}]
func set_achievements(rows: Array[Dictionary]) -> void:
	_clear(achievements_list)
	var unlocked := 0
	for row in rows:
		if bool(row.get("unlocked", false)):
			unlocked += 1
	achievements_list.add_child(_make_label(tr("%d de %d desbloqueados") % [unlocked, rows.size()], 15, MUTED_COLOR))
	for row in rows:
		var done := bool(row.get("unlocked", false))
		var line := _wrapped_label("%s  %s\n%s" % ["🏆" if done else "🔒", tr(str(row.get("name", ""))), tr(str(row.get("description", "")))], 14, GOLD_COLOR if done else MUTED_COLOR)
		achievements_list.add_child(line)
		if done:
			continue
		# Progreso: barra + "actual / objetivo" para saber cuánto falta.
		var progress_row := HBoxContainer.new()
		progress_row.add_theme_constant_override("separation", 8)
		achievements_list.add_child(progress_row)
		var bar := _make_bar(Color(0.45, 0.78, 0.45))
		bar.custom_minimum_size = Vector2(0, 10)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.max_value = 1.0
		bar.value = clampf(float(row.get("ratio", 0.0)), 0.0, 1.0)
		progress_row.add_child(bar)
		progress_row.add_child(_make_label(str(row.get("progress_text", "")), 12, MUTED_COLOR))


# --- Talentos ------------------------------------------------------------

## branches: [{name, talents: [{id, name, description, rank, max_rank, cost, reason}]}]
func set_talents(seeds: int, branches: Array[Dictionary]) -> void:
	_clear(talents_list)
	talents_list.add_child(_wrapped_label(tr("🌱 Semillas disponibles: %d. Los talentos son permanentes: se conservan al renacer.") % seeds, 15, SEED_COLOR))
	for branch in branches:
		talents_list.add_child(_make_label(tr(str(branch.get("name", ""))).to_upper(), 17, GOLD_COLOR))
		for talent: Dictionary in branch.get("talents", []):
			var rank := int(talent.get("rank", 0))
			var max_rank := int(talent.get("max_rank", 1))
			var reason := str(talent.get("reason", ""))
			var cost_text := tr("MÁX.") if rank >= max_rank else tr("%d 🌱") % int(talent.get("cost", 0))
			var button := _make_button("%s  ·  %d/%d  ·  %s\n%s" % [tr(str(talent.get("name", ""))), rank, max_rank, cost_text, tr(str(talent.get("description", "")))])
			button.alignment = HORIZONTAL_ALIGNMENT_LEFT
			button.custom_minimum_size = Vector2(0, 52)
			button.disabled = not reason.is_empty()
			button.tooltip_text = reason
			if rank >= max_rank:
				# Talento completo: fondo dorado en vez de apagado.
				button.text = "★  " + button.text
				button.disabled = true
				TRushUI.make_gold(button)
			button.pressed.connect(func() -> void: talent_requested.emit(str(talent.get("id", ""))))
			talents_list.add_child(button)
			if not reason.is_empty() and rank < max_rank:
				talents_list.add_child(_make_label("   " + reason, 12, MUTED_COLOR))


# --- Renacer -------------------------------------------------------------

## info: {can, percent, seeds_preview, seeds, current_biome, biomes: [{id, name, description,
## unlocked, lock_text, value_multiplier, seed_multiplier, mechanic}]}
func set_rebirth_info(info: Dictionary) -> void:
	_rebirth_info = info
	_clear(rebirth_list)
	var can := bool(info.get("can", false))
	if can:
		rebirth_list.add_child(_wrapped_label(tr("¡Bioma restaurado! Si renaces ganas %d Semillas.") % int(info.get("seeds_preview", 0)), 17, SEED_COLOR))
	else:
		rebirth_list.add_child(_wrapped_label(tr("Restaura el bioma al 100%% para renacer (ahora %d%%). Las Semillas salen de lo que logras en el ciclo: ahora serían %d.") % [int(info.get("percent", 0)), int(info.get("seeds_preview", 0))], 15))
	var breakdown := str(info.get("seeds_breakdown", ""))
	if not breakdown.is_empty():
		rebirth_list.add_child(_wrapped_label(breakdown, 13, SEED_COLOR))
	rebirth_list.add_child(_wrapped_label(tr("Se reinicia: dinero, mejoras, automatización, construcciones, residuos, zonas, compost y árboles plantados."), 13, MUTED_COLOR))
	rebirth_list.add_child(_wrapped_label(tr("Se conserva: Semillas, talentos, bestiario y fotos, logros, biomas desbloqueados y estadísticas."), 13, MUTED_COLOR))
	rebirth_list.add_child(_make_label(tr("ELIGE DÓNDE RENACER"), 16, GOLD_COLOR))
	for biome: Dictionary in info.get("biomes", []):
		var biome_id := str(biome.get("id", ""))
		var unlocked := bool(biome.get("unlocked", false))
		var title := tr(str(biome.get("name", "")))
		if biome_id == str(info.get("current_biome", "")):
			title += tr("  (actual)")
		var detail := tr(str(biome.get("description", ""))) if unlocked else str(biome.get("lock_text", ""))
		var button := _make_button("%s  ·  %s ×%s  ·  %s ×%s\n%s" % [
			title, tr("valor"), String.num(float(biome.get("value_multiplier", 1.0)), 1), tr("Semillas"), String.num(float(biome.get("seed_multiplier", 1.0)), 2), detail
		])
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.custom_minimum_size = Vector2(0, 56)
		button.disabled = not (can and unlocked)
		rebirth_list.add_child(button)
		button.pressed.connect(_ask_rebirth_confirmation.bind(biome_id, title, button))
		if unlocked and not str(biome.get("mechanic", "")).is_empty():
			rebirth_list.add_child(_wrapped_label("   " + tr(str(biome.get("mechanic", ""))), 12, MUTED_COLOR))


## La confirmación aparece justo debajo del botón del bioma elegido (y reemplaza a otra abierta).
func _ask_rebirth_confirmation(biome_id: String, biome_title: String, biome_button: Button = null) -> void:
	_pending_rebirth_biome = biome_id
	var previous := rebirth_list.get_node_or_null("RebirthConfirm")
	if previous != null:
		rebirth_list.remove_child(previous)
		previous.queue_free()
	var row := HBoxContainer.new()
	row.name = "RebirthConfirm"
	row.add_theme_constant_override("separation", 8)
	var question := _wrapped_label(tr("¿Renacer en %s? No se puede deshacer.") % biome_title, 15, GOLD_COLOR)
	question.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(question)
	var confirm := _make_button(tr("CONFIRMAR"))
	confirm.pressed.connect(func() -> void:
		toggle_panel("rebirth")
		rebirth_requested.emit(_pending_rebirth_biome))
	row.add_child(confirm)
	var cancel := _make_button(tr("CANCELAR"))
	cancel.pressed.connect(func() -> void: set_rebirth_info(_rebirth_info))
	row.add_child(cancel)
	rebirth_list.add_child(row)
	if biome_button != null and biome_button.get_parent() == rebirth_list:
		rebirth_list.move_child(row, biome_button.get_index() + 1)
	else:
		rebirth_list.move_child(row, 0)
	confirm.grab_focus.call_deferred()


# --- Paneles, tutorial y foto --------------------------------------------

## Abre o cierra un panel superpuesto; abrir uno cierra los demás y libera el mouse.
func toggle_panel(panel_id: String) -> void:
	var panel := overlay_panels.get(panel_id) as PanelContainer
	if panel == null:
		return
	var opening := not panel.visible
	for other: PanelContainer in overlay_panels.values():
		other.visible = false
	panel.visible = opening
	if opening:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		panel_opened.emit(panel_id)


## Esc cierra primero el panel abierto (talentos, logros, cesta…) en vez de pausar.
func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return
	if is_fruit_choice_open():
		hide_fruit_choice()
		get_viewport().set_input_as_handled()
		return
	for panel_id: Variant in overlay_panels:
		if (overlay_panels[panel_id] as PanelContainer).visible and str(panel_id) != "menu":
			toggle_panel(str(panel_id))
			get_viewport().set_input_as_handled()
			return


func any_panel_open() -> bool:
	if is_fruit_choice_open():
		return true
	for panel: PanelContainer in overlay_panels.values():
		if panel.visible:
			return true
	return false


func is_panel_open(panel_id: String) -> bool:
	var panel := overlay_panels.get(panel_id) as PanelContainer
	return panel != null and panel.visible


func show_tutorial(text: String) -> void:
	tutorial_label.text = text
	tutorial_panel.visible = true


func hide_tutorial() -> void:
	tutorial_panel.visible = false


func photo_flash() -> void:
	photo_flash_rect.color = Color(1, 1, 1, 0.75)
	var flash := create_tween()
	flash.tween_property(photo_flash_rect, "color:a", 0.0, float(GameData.balance("photo.flash_seconds", 0.25)))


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
