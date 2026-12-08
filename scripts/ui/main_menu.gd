extends Control
## Menú principal: continuar, nueva partida, opciones, créditos y salir.
## Navegable con mouse, teclado y mando (el foco arranca en el primer botón).

const GAME_SCENE := "res://scenes/main/main.tscn"
const CREDITS_PATH := "res://data/credits/credits.json"

var main_box: VBoxContainer
var continue_button: Button
var new_game_button: Button
var summary_label: Label
var options_panel: TRushOptionsPanel
var credits_panel: PanelContainer
var confirm_panel: PanelContainer
var version_label: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	GameState.autosave_enabled = false
	add_child(TRushUI.gradient_background(Color(0.10, 0.20, 0.16), Color(0.03, 0.06, 0.05)))
	main_box = VBoxContainer.new()
	main_box.add_theme_constant_override("separation", 12)
	TRushUI.center(main_box, 420, 150)
	add_child(main_box)
	var title := TRushUI.label("TRush", 72, TRushUI.SEED_COLOR)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(title)
	var subtitle := TRushUI.label(tr("Restaura los ecosistemas de Uruguay"), 18, TRushUI.MUTED_COLOR)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(subtitle)
	summary_label = TRushUI.label("", 14, TRushUI.GOLD_COLOR)
	summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	main_box.add_child(summary_label)
	continue_button = _menu_button(tr("CONTINUAR"), _on_continue)
	new_game_button = _menu_button(tr("NUEVA PARTIDA"), _on_new_game)
	_menu_button(tr("OPCIONES"), _on_options)
	_menu_button(tr("CRÉDITOS"), _on_credits)
	_menu_button(tr("SALIR"), _on_quit)
	options_panel = TRushOptionsPanel.new()
	options_panel.visible = false
	TRushUI.center(options_panel, 560, 120)
	options_panel.closed.connect(_show_main)
	add_child(options_panel)
	_build_credits()
	_build_confirm()
	_refresh_save_summary()
	AudioManager.play_menu_music()
	Platform.set_presence("menu")
	_build_version_label()
	Settings.settings_changed.connect(_on_settings_changed)
	_show_main()


func _menu_button(text: String, action: Callable) -> Button:
	var button := TRushUI.button(text)
	button.custom_minimum_size = Vector2(0, 48)
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(action)
	main_box.add_child(button)
	return button


func _has_save() -> bool:
	return FileAccess.file_exists(GameState.save_path) or FileAccess.file_exists(GameState.legacy_save_path)


func _refresh_save_summary() -> void:
	continue_button.disabled = not _has_save()
	summary_label.text = ""
	if not FileAccess.file_exists(GameState.save_path):
		return
	var data: Variant = GameData.read_json(GameState.save_path)
	if not data is Dictionary:
		return
	var save := data as Dictionary
	var biome_id := str((save.get("biomes", {}) as Dictionary).get("current", GameData.DEFAULT_BIOME_ID))
	var cycle := int((save.get("progress", {}) as Dictionary).get("prestige_count", 0)) + 1
	var money := float((save.get("economy", {}) as Dictionary).get("money", 0.0))
	summary_label.text = tr("%s · ciclo %d · %s") % [tr(str(GameData.get_biome(biome_id).get("display_name", ""))), cycle, Economy.format_money(money)]


func _build_version_label() -> void:
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	var text := "v%s" % version
	if Platform.is_steam():
		text += " · Steam"
	version_label = TRushUI.label(text, 12, TRushUI.MUTED_COLOR)
	version_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	version_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	version_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	version_label.position -= Vector2(12, 8)
	add_child(version_label)


func _on_quit() -> void:
	Platform.flush()
	get_tree().quit()


func _show_main() -> void:
	main_box.visible = true
	options_panel.visible = false
	credits_panel.visible = false
	confirm_panel.visible = false
	(continue_button if not continue_button.disabled else new_game_button).grab_focus.call_deferred()


func _on_continue() -> void:
	TRushLoadingScreen.go_to(get_tree(), GAME_SCENE)


func _on_new_game() -> void:
	if FileAccess.file_exists(GameState.save_path):
		main_box.visible = false
		confirm_panel.visible = true
		(confirm_panel.find_child("Cancel", true, false) as Button).grab_focus.call_deferred()
		return
	_start_new_game()


func _start_new_game() -> void:
	GameState.delete_save()
	GameState.reset_to_defaults()
	TRushLoadingScreen.go_to(get_tree(), GAME_SCENE)


func _on_options() -> void:
	main_box.visible = false
	options_panel.open()


func _on_credits() -> void:
	main_box.visible = false
	credits_panel.visible = true
	(credits_panel.find_child("Back", true, false) as Button).grab_focus.call_deferred()


func _on_settings_changed() -> void:
	# El idioma puede haber cambiado: se actualiza el resumen (los botones se traducen al reabrir).
	_refresh_save_summary()


func _build_credits() -> void:
	credits_panel = TRushUI.panel(Vector2(620, 0))
	TRushUI.center(credits_panel, 620, 120)
	credits_panel.visible = false
	add_child(credits_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	credits_panel.add_child(box)
	box.add_child(TRushUI.label(tr("CRÉDITOS"), 24))
	var raw: Variant = GameData.read_json(CREDITS_PATH)
	var sections: Array = (raw as Dictionary).get("sections", []) if raw is Dictionary else []
	for section: Variant in sections:
		var entry := section as Dictionary
		box.add_child(TRushUI.label(tr(str(entry.get("title", ""))), 17, TRushUI.GOLD_COLOR))
		for line: Variant in entry.get("lines", []):
			box.add_child(TRushUI.wrapped_label(tr(str(line)), 14))
	var back := TRushUI.button(tr("VOLVER"))
	back.name = "Back"
	back.pressed.connect(_show_main)
	box.add_child(back)


func _build_confirm() -> void:
	confirm_panel = TRushUI.panel(Vector2(520, 0))
	TRushUI.center(confirm_panel, 520, 260)
	confirm_panel.visible = false
	add_child(confirm_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	confirm_panel.add_child(box)
	box.add_child(TRushUI.wrapped_label(tr("¿Empezar una partida nueva? Se borra la partida guardada (Semillas, talentos y bestiario incluidos)."), 17))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	var confirm := TRushUI.button(tr("SÍ, EMPEZAR DE CERO"))
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm.pressed.connect(_start_new_game)
	row.add_child(confirm)
	var cancel := TRushUI.button(tr("CANCELAR"))
	cancel.name = "Cancel"
	cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cancel.pressed.connect(_show_main)
	row.add_child(cancel)
