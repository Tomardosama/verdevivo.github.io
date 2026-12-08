extends SceneTree
## Tests headless de TRush.
## Uso: godot --headless --path . -s res://tests/test_runner.gd
## Sale con código 1 si algún test falla.

const TEST_SAVE := "user://test_trush_save.json"
const TEST_LEGACY := "user://test_trush_save.cfg"
const MAIN_SCENE := "res://scenes/main/main.tscn"

var _failures: int = 0
var _checks: int = 0
var _current: String = ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var game_data := root.get_node_or_null("GameData")
	var game_state := root.get_node_or_null("GameState")
	if game_data == null or game_state == null:
		printerr("FALLO: los autoloads no están disponibles en modo script.")
		quit(1)
		return
	game_state.set("save_path", TEST_SAVE)
	game_state.set("legacy_save_path", TEST_LEGACY)
	_cleanup()

	_test_data_loaded()
	_test_upgrade_pricing()
	_test_buy_quantities()
	_test_stats()
	_test_number_format()
	_test_save_roundtrip()
	_test_legacy_migration()
	_test_progression()
	_test_input_map()
	await _test_main_scene_determinism()

	_cleanup()
	print("")
	if _failures > 0:
		printerr("TESTS: %d de %d comprobaciones fallaron." % [_failures, _checks])
		quit(1)
	else:
		print("TESTS: %d comprobaciones OK." % _checks)
		quit(0)


# --- Utilidades ----------------------------------------------------------

func _begin(test_name: String) -> void:
	_current = test_name
	print("· ", test_name)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("  FALLO [%s]: %s" % [_current, description])


func _near(a: float, b: float, tolerance: float = 0.0001) -> bool:
	return absf(a - b) <= tolerance * maxf(1.0, absf(b))


func _autoload(autoload_name: String) -> Node:
	return root.get_node(autoload_name)


func _cleanup() -> void:
	for path in [TEST_SAVE, TEST_SAVE + ".tmp", TEST_SAVE + ".corrupt", TEST_LEGACY]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_autoload("GameState").call("reset_to_defaults")


# --- Tests ---------------------------------------------------------------

func _test_data_loaded() -> void:
	_begin("Datos cargados desde JSON")
	var data := _autoload("GameData")
	_check((data.get("upgrades") as Array).size() == 5, "5 mejoras en upgrades.json")
	_check((data.get("species") as Array).size() == 3, "3 especies cargadas vía species_file")
	_check((data.get("waste_types") as Array).size() == 4, "4 tipos de residuo")
	_check((data.get("achievements") as Array).size() >= 4, "logros cargados")
	_check(int((data.get("biome") as Dictionary).get("trash_target", 0)) == 48, "trash_target del bioma = 48")
	for upgrade: Dictionary in data.get("upgrades"):
		var growth := float(upgrade.get("growth", 0.0))
		_check(growth >= 1.12 and growth <= 1.20, "growth de %s en rango 1.12–1.20" % upgrade.get("id"))


func _test_upgrade_pricing() -> void:
	_begin("Precio exponencial")
	var economy := _autoload("Economy")
	_check(_near(economy.call("upgrade_cost", "speed", 0), 40.0), "speed nivel 0 = 40")
	_check(_near(economy.call("upgrade_cost", "speed", 3), 40.0 * pow(1.15, 3)), "speed nivel 3 = 40·1.15³")
	var manual := 0.0
	for level in range(4, 14):
		manual += float(economy.call("upgrade_cost", "value", level))
	_check(_near(economy.call("bulk_cost", "value", 4, 10), manual), "bulk_cost ×10 = suma de precios individuales")
	_check(_near(economy.call("bulk_cost", "value", 0, 0), 0.0), "bulk_cost de 0 niveles = 0")


func _test_buy_quantities() -> void:
	_begin("Comprar ×1 / ×10 / Máx")
	var economy := _autoload("Economy")
	var cost_three := float(economy.call("bulk_cost", "capacity", 0, 3))
	_check(int(economy.call("max_affordable", "capacity", 0, cost_three)) == 3, "Máx con dinero exacto para 3 = 3")
	_check(int(economy.call("max_affordable", "capacity", 0, cost_three - 0.01)) == 2, "Máx con un centavo menos = 2")
	_check(int(economy.call("resolve_quantity", "capacity", 0, cost_three, 10)) == 0, "×10 sin fondos suficientes = 0")
	_check(int(economy.call("resolve_quantity", "capacity", 0, 1e9, 10)) == 10, "×10 con fondos = 10")
	_check(int(economy.call("resolve_quantity", "range", 8, 1e12, 10)) == 2, "×10 respeta max_level (range máx 10)")
	_check(int(economy.call("resolve_quantity", "range", 0, 1e12, -1)) == 10, "Máx respeta max_level")
	_check(bool(economy.call("is_maxed", "range", 10)), "range nivel 10 está al máximo")
	_check(int(economy.call("display_quantity", "speed", 0, 0.0, -1)) == 1, "Máx sin dinero muestra 1 nivel")


func _test_stats() -> void:
	_begin("Stats derivados y multiplicador de reciclaje")
	var economy := _autoload("Economy")
	_check(_near(economy.call("stat_value", "value_multiplier", {"value": 0}), 1.0), "multiplicador base ×1")
	_check(_near(economy.call("stat_value", "value_multiplier", {"value": 2}), 1.5625), "valor nivel 2 = ×1.25²")
	_check(_near(economy.call("stat_value", "bag_capacity", {"capacity": 3}), 11.0), "bolsa nivel 3 = 5 + 2·3")
	_check(_near(economy.call("stat_value", "walk_speed", {"speed": 2}), 6.4), "velocidad nivel 2 = 5 + 0.7·2")
	_check(_near(economy.call("stat_value", "day_duration", {"day": 1}), 240.0), "turno nivel 1 = 210 + 30")
	var game_state := _autoload("GameState")
	game_state.call("set_upgrade_level", "value", 1)
	_check(_near(economy.call("deposit_value", 100.0), 125.0), "depósito de 100 con valor nivel 1 = 125")
	game_state.call("reset_to_defaults")


func _test_number_format() -> void:
	_begin("Formato de números grandes")
	var economy := _autoload("Economy")
	var cases := {0.0: "0", 999.0: "999", 1234.0: "1.23K", 4560000.0: "4.56M", 7.89e9: "7.89B", 999999.0: "1.00M", 1.5e40: "1.50e40"}
	for value: float in cases:
		var formatted := str(economy.call("format_number", value))
		_check(formatted == cases[value], "%s → '%s' (obtenido '%s')" % [value, cases[value], formatted])
	_check(str(economy.call("format_money", 1500.0)) == "$1.50K", "format_money agrega $")


func _test_save_roundtrip() -> void:
	_begin("Guardado y carga (incluye bolsa y logros)")
	var game_state := _autoload("GameState")
	game_state.call("reset_to_defaults")
	game_state.set("money", 1234.5)
	game_state.set("prestige_count", 2)
	game_state.call("set_upgrade_level", "speed", 4)
	game_state.set("bag_count", 3)
	game_state.set("bag_reward_total", 19.0)
	(game_state.get("achievements") as Array).append("restore_25")
	(game_state.get("species_unlocked") as Array).append("bird")
	for index in [0, 5, 7]:
		game_state.call("mark_trash_collected", index)
	game_state.set("lifetime_trash", 40)
	_check(bool(game_state.call("save_game")), "save_game devuelve true")
	_check(FileAccess.file_exists(TEST_SAVE), "se creó el JSON")
	game_state.call("reset_to_defaults")
	_check(bool(game_state.call("load_game")), "load_game encuentra la partida")
	_check(_near(game_state.get("money"), 1234.5), "dinero restaurado")
	_check(int(game_state.get("prestige_count")) == 2, "prestigio restaurado")
	_check(int(game_state.call("upgrade_level", "speed")) == 4, "mejora restaurada")
	_check(int(game_state.get("bag_count")) == 3, "bolsa: cantidad restaurada")
	_check(_near(game_state.get("bag_reward_total"), 19.0), "bolsa: recompensa restaurada")
	_check((game_state.get("achievements") as Array).has("restore_25"), "logros restaurados")
	_check((game_state.get("collected_trash_indices") as Array) == [0, 5, 7], "residuos recogidos restaurados")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE))
	_check(parsed is Dictionary and int((parsed as Dictionary).get("save_version", 0)) == 2, "save_version = 2 en el archivo")
	_cleanup()


func _test_legacy_migration() -> void:
	_begin("Migración desde trush_save.cfg (v1)")
	var config := ConfigFile.new()
	config.set_value("economy", "money", 321)
	config.set_value("progress", "prestige", 1)
	config.set_value("progress", "collected_trash", 13)
	config.set_value("progress", "species_unlocked", ["Hornero"])
	config.set_value("progress", "unlocked_zones", ["arroyo"])
	config.set_value("upgrades", "levels", {"speed": 2, "capacity": 1, "value": 3, "range": 0, "day": 1})
	config.save(TEST_LEGACY)
	var game_state := _autoload("GameState")
	_check(bool(game_state.call("load_game")), "carga desde el .cfg")
	_check(bool(game_state.get("loaded_from_legacy")), "marca loaded_from_legacy")
	_check(_near(game_state.get("money"), 321.0), "dinero migrado")
	_check(int(game_state.get("prestige_count")) == 1, "prestigio migrado")
	_check(int(game_state.call("upgrade_level", "value")) == 3, "niveles de mejora migrados")
	_check((game_state.get("species_unlocked") as Array) == ["bird"], "nombre 'Hornero' → id 'bird'")
	_check((game_state.get("unlocked_zones") as Array).has("arroyo"), "zonas migradas")
	_check((game_state.get("collected_trash_indices") as Array).size() == 13, "13 residuos → índices 0..12")
	_check(FileAccess.file_exists(TEST_SAVE), "la migración escribe el JSON nuevo")
	_cleanup()


func _test_progression() -> void:
	_begin("Especies, zonas y logros persistentes")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	var emitted: Array[String] = []
	var on_achievement := func(achievement: Dictionary) -> void: emitted.append(str(achievement.get("id")))
	progression.connect("achievement_unlocked", on_achievement)
	for index in range(12):
		game_state.call("mark_trash_collected", index)
	_check(int(progression.call("restoration_percent")) == 25, "12/48 = 25%")
	progression.call("evaluate")
	_check((game_state.get("species_unlocked") as Array).has("bird"), "hornero desbloqueado al 25%")
	_check(emitted == ["restore_25"], "logro del 25% emitido una vez")
	progression.call("evaluate")
	_check(emitted.size() == 1, "evaluar de nuevo no repite el logro")
	game_state.call("save_game")
	game_state.call("reset_to_defaults")
	game_state.call("load_game")
	progression.call("evaluate", true)
	progression.call("evaluate")
	_check(emitted.size() == 1, "tras recargar no se repite el logro")
	progression.disconnect("achievement_unlocked", on_achievement)
	_cleanup()


func _test_input_map() -> void:
	_begin("InputMap definido en project.godot")
	var expected := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D, "sprint": KEY_SHIFT, "deposit": KEY_E}
	for action: String in expected:
		_check(InputMap.has_action(action), "existe la acción %s" % action)
		var keys: Array[int] = []
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				keys.append((event as InputEventKey).physical_keycode)
		_check(keys.has(expected[action]), "%s usa la tecla esperada" % action)
		var unique: Array[int] = []
		for key in keys:
			if not unique.has(key):
				unique.append(key)
		_check(unique.size() == keys.size(), "%s sin eventos duplicados" % action)


func _test_main_scene_determinism() -> void:
	_begin("Escena principal: residuos deterministas y bolsa restaurada")
	var game_state := _autoload("GameState")
	for index in [1, 2, 10]:
		game_state.call("mark_trash_collected", index)
	game_state.set("bag_count", 2)
	game_state.set("bag_reward_total", 11.0)
	game_state.call("save_game")
	var first := await _spawn_main_and_capture()
	_check(int(first.get("count", 0)) == 45, "48 - 3 recogidos = 45 residuos (obtenido %d)" % int(first.get("count", 0)))
	_check(not (first.get("positions") as Dictionary).has(1), "el residuo 1 ya recogido no reaparece")
	_check(int(first.get("bag", -1)) == 2, "la bolsa guardada se restaura en el jugador")
	var second := await _spawn_main_and_capture()
	_check(first.get("positions") == second.get("positions"), "mismas posiciones al recargar")
	_check(InputMap.action_get_events("move_forward").size() == 2, "crear el jugador dos veces no duplica eventos")
	_cleanup()


func _spawn_main_and_capture() -> Dictionary:
	_autoload("GameState").call("reset_to_defaults")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var positions := {}
	for trash in get_nodes_in_group("garbage"):
		positions[int(trash.get("spawn_index"))] = (trash as Node3D).position
	var player := main.get("player") as Node
	_check(player != null, "main.gd compiló y creó al jugador")
	var result := {"count": positions.size(), "positions": positions, "bag": int(player.get("bag_count")) if player else -1}
	main.queue_free()
	await process_frame
	await process_frame
	return result
