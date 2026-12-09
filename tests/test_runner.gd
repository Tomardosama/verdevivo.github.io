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
	_test_v2_migration()
	_test_respawn_and_supply()
	_test_offline_progress()
	_test_combo_and_costs()
	await _test_spawner_persistence()
	await _test_main_scene_determinism()
	_test_phase3_data()
	_test_talent_and_species_stats()
	_test_seeds_and_talent_purchase()
	_test_rebirth()
	_test_missions()
	_test_photographs()
	_test_v3_migration()
	await _test_zones_and_mechanics()
	await _test_all_biomes_build()
	_test_settings()
	_test_audio_catalog()
	await _test_world_batches_and_restoration()
	await _test_menus()
	_test_platform_achievements_and_presence()
	_test_platform_cloud()
	await _test_loading_screen()
	_test_export_and_version()
	_test_boss_gate_and_migration()
	await _test_boss_fight()
	await _test_vacuum_and_faint()
	_test_building_rules()
	await _test_buildings_in_scene()
	await _test_crosshair_flashlight_walls()
	_test_fruits_water_and_extras()
	await _test_fruit_basket_in_scene()
	await _test_battery_night_trees_ui()
	await _test_vacuum_looks_crosshair_dev()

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
	for path in [TEST_SAVE, TEST_SAVE + ".tmp", TEST_SAVE + ".corrupt", TEST_SAVE + ".before_cloud", TEST_LEGACY]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_autoload("GameState").call("reset_to_defaults")


# --- Tests ---------------------------------------------------------------

func _test_data_loaded() -> void:
	_begin("Datos cargados desde JSON")
	var data := _autoload("GameData")
	_check((data.get("upgrades") as Array).size() == 14, "14 mejoras en upgrades.json")
	_check((data.get("automation") as Array).size() == 3, "3 automatizaciones en automation.json")
	_check((data.get("species") as Array).size() == 10, "10 especies en el bioma activo (bosque)")
	_check((data.call("day_waste_types") as Array).size() == 4, "4 tipos de residuo diurnos")
	_check((data.call("night_waste_types") as Array).size() == 2, "2 tipos de residuo nocturnos")
	_check((data.get("achievements") as Array).size() >= 4, "logros cargados")
	var initial := int((data.get("biome") as Dictionary).get("initial_trash", 0))
	_check(initial >= 200, "el bosque arranca con mucha basura (%d residuos)" % initial)
	_check(int((data.get("biome") as Dictionary).get("trash_target", 0)) > initial, "la meta de restauración incluye residuos que reaparecen")
	for upgrade: Dictionary in data.get("purchasables"):
		var growth := float(upgrade.get("growth", 0.0))
		_check(growth >= 1.12 and growth <= 1.35, "growth de %s en rango 1.12–1.35" % upgrade.get("id"))
	for upgrade: Dictionary in data.get("purchasables"):
		for effect: Dictionary in upgrade.get("effects", []):
			if str(effect.get("op", "")) == "mult":
				_check(float(upgrade.get("growth", 0.0)) > float(effect.get("value", 1.0)), "%s: el precio crece más rápido que su multiplicador" % upgrade.get("id"))
			elif str(effect.get("op", "")) == "milestone":
				var per_level := pow(float(effect.get("value", 1.0)), 1.0 / maxf(1.0, float(effect.get("every", 1))))
				_check(float(upgrade.get("growth", 0.0)) > per_level, "%s: el precio crece más rápido que sus hitos" % upgrade.get("id"))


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
	_check(_near(economy.call("stat_value", "value_multiplier", {"value": 2}), 1.2), "valor nivel 2 = 1 + 0.1·2 (suma, no interés compuesto)")
	_check(_near(economy.call("stat_value", "value_multiplier", {"value": 24}), 3.4), "valor nivel 24 = ×3.4, todavía sin hito")
	_check(_near(economy.call("stat_value", "value_multiplier", {"value": 25}), 7.0), "nivel 25: hito ×2 → (1 + 2.5) × 2")
	_check(_near(economy.call("stat_value", "value_multiplier", {"value": 50}), 24.0), "nivel 50: dos hitos → 6 × 4")
	_check(_near(economy.call("stat_value", "bag_capacity", {"capacity": 3}), 11.0), "bolsa nivel 3 = 5 + 2·3")
	_check(_near(economy.call("stat_value", "walk_speed", {"speed": 2}), 6.4), "velocidad nivel 2 = 5 + 0.7·2")
	_check(_near(economy.call("stat_value", "day_duration", {"day": 1}), 240.0), "turno nivel 1 = 210 + 30")
	var game_state := _autoload("GameState")
	game_state.call("set_upgrade_level", "value", 1)
	_check(_near(economy.call("deposit_value", 100.0), 110.0), "depósito de 100 con valor nivel 1 = 110")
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
	game_state.set("cycle_trash_collected", 9)
	game_state.set("compost_stock", 17.5)
	game_state.call("set_upgrade_level", "volunteers", 3)
	(game_state.get("planted_trees") as Array).append(Vector2(12.0, -8.5))
	var dynamic_id := int(game_state.call("add_dynamic_trash", "battery", Vector3(4.0, 0.0, 9.0), true))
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
	_check(int(game_state.get("cycle_trash_collected")) == 9, "contador de restauración del ciclo restaurado")
	_check(_near(game_state.get("compost_stock"), 17.5), "stock de compost restaurado")
	_check(int(game_state.call("upgrade_level", "volunteers")) == 3, "nivel de automatización restaurado")
	_check((game_state.get("planted_trees") as Array) == [Vector2(12.0, -8.5)], "árboles plantados restaurados")
	var dynamic: Array = game_state.get("dynamic_trash")
	_check(dynamic.size() == 1 and int(dynamic[0]["id"]) == dynamic_id and bool(dynamic[0]["rare"]), "residuo reaparecido (raro) restaurado")
	_check(int(game_state.get("next_dynamic_id")) == dynamic_id + 1, "contador de ids dinámicos restaurado")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE))
	_check(parsed is Dictionary and int((parsed as Dictionary).get("save_version", 0)) == 7, "save_version = 7 en el archivo")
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
	_check(int(game_state.get("cycle_trash_collected")) == 13, "v1→v3: restauración del ciclo = 13")
	_check(FileAccess.file_exists(TEST_SAVE), "la migración escribe el JSON nuevo")
	_cleanup()


func _test_progression() -> void:
	_begin("Especies, zonas y logros persistentes")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	var emitted: Array[String] = []
	var on_achievement := func(achievement: Dictionary) -> void: emitted.append(str(achievement.get("id")))
	progression.connect("achievement_unlocked", on_achievement)
	var quarter := int(ceil(int(progression.call("total_trash")) * 0.25))
	for index in range(quarter):
		game_state.call("register_collection", index)
	_check(int(progression.call("restoration_percent")) == 25, "un cuarto de la meta = 25%")
	progression.call("evaluate")
	_check((game_state.get("species_unlocked") as Array).has("bird"), "hornero desbloqueado al 25%")
	_check(emitted.count("restore_25") == 1, "logro del 25% emitido una vez")
	var emitted_count := emitted.size()
	progression.call("evaluate")
	_check(emitted.size() == emitted_count, "evaluar de nuevo no repite logros")
	game_state.call("save_game")
	game_state.call("reset_to_defaults")
	game_state.call("load_game")
	progression.call("evaluate", true)
	progression.call("evaluate")
	_check(emitted.size() == emitted_count, "tras recargar no se repiten logros")
	progression.disconnect("achievement_unlocked", on_achievement)
	_cleanup()


func _test_input_map() -> void:
	_begin("InputMap definido en project.godot")
	var expected := {"move_forward": KEY_W, "move_back": KEY_S, "move_left": KEY_A, "move_right": KEY_D, "sprint": KEY_SHIFT, "deposit": KEY_E, "plant_tree": KEY_T, "photo": KEY_F, "pause": KEY_ESCAPE, "toggle_cursor": KEY_TAB, "jump": KEY_SPACE}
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
	for ui_action: String in ["ui_accept", "ui_select"]:
		var has_space := false
		for event in InputMap.action_get_events(ui_action):
			var key_event := event as InputEventKey
			if key_event and (key_event.keycode == KEY_SPACE or key_event.physical_keycode == KEY_SPACE):
				has_space = true
		_check(not has_space, "Espacio no activa %s (no compra mejoras al saltar)" % ui_action)


func _test_main_scene_determinism() -> void:
	_begin("Escena principal: residuos deterministas y bolsa restaurada")
	var game_state := _autoload("GameState")
	for index in [1, 2, 10]:
		game_state.call("mark_trash_collected", index)
	game_state.set("bag_count", 2)
	game_state.set("bag_reward_total", 11.0)
	game_state.call("save_game")
	var first := await _spawn_main_and_capture()
	var initial := int(_autoload("ProgressionManager").call("initial_trash"))
	_check(int(first.get("count", 0)) == initial - 3, "%d - 3 recogidos = %d residuos (obtenido %d)" % [initial, initial - 3, int(first.get("count", 0))])
	_check(not (first.get("positions") as Dictionary).has(1), "el residuo 1 ya recogido no reaparece")
	_check(int(first.get("bag", -1)) == 2, "la bolsa guardada se restaura en el jugador")
	var second := await _spawn_main_and_capture()
	_check(first.get("positions") == second.get("positions"), "mismas posiciones al recargar")
	var key_events := 0
	for event in InputMap.action_get_events("move_forward"):
		if event is InputEventKey:
			key_events += 1
	_check(key_events == 2, "crear el jugador dos veces no duplica eventos")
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


# --- Fase 2 --------------------------------------------------------------

func _test_v2_migration() -> void:
	_begin("Migración v2 → v3")
	var game_state := _autoload("GameState")
	var v2 := {
		"save_version": 2,
		"economy": {"money": 50.0, "lifetime_money": 80.0},
		"progress": {"prestige_count": 0, "species_unlocked": ["bird"], "unlocked_zones": ["claro"], "achievements": ["restore_25"]},
		"upgrades": {"speed": 1},
		"bag": {"count": 1, "reward_total": 5.0},
		"world": {"collected_trash_indices": [3, 4, 5, 6], "is_day": false, "phase_time": 12.0},
		"stats": {"lifetime_trash": 30, "play_time_seconds": 100.0},
	}
	var migrated: Dictionary = game_state.call("migrate", v2)
	_check(int(migrated.get("save_version", 0)) == 7, "save_version sube hasta 7")
	_check(int((migrated["world"] as Dictionary).get("cycle_trash_collected", -1)) == 4, "restauración del ciclo = índices recogidos")
	_check((migrated["world"] as Dictionary).get("dynamic_trash") == [], "sin residuos dinámicos")
	game_state.call("from_dict", migrated)
	_check(int(game_state.call("upgrade_level", "volunteers")) == 0, "automatización nueva arranca en 0")
	var expected_percent := int(round(4.0 / int(_autoload("ProgressionManager").call("total_trash")) * 100.0))
	_check(int(_autoload("ProgressionManager").call("restoration_percent")) == expected_percent, "restauración = 4 / meta")
	(game_state.get("planted_trees") as Array).append(Vector2(20, 20))
	var per_tree := float(_autoload("GameData").call("balance", "planting.restoration_per_tree", 0.0))
	_check(int(_autoload("ProgressionManager").call("restoration_percent")) == int(round(4.0 / int(_autoload("ProgressionManager").call("total_trash")) * 100.0 + per_tree)), "cada árbol plantado suma restauración")
	_cleanup()


func _test_respawn_and_supply() -> void:
	_begin("Reaparición más lenta con bosque sano y producción de ayudantes")
	var automation := _autoload("AutomationManager")
	var game_state := _autoload("GameState")
	var at_zero := float(automation.call("respawn_interval", 0))
	var at_full := float(automation.call("respawn_interval", 100))
	var respawn: Dictionary = (_autoload("GameData").get("biome") as Dictionary).get("respawn", {})
	_check(_near(at_zero, float(respawn.get("interval_at_0"))) and _near(at_full, float(respawn.get("interval_at_100"))), "intervalos al 0% y al 100% leídos del bioma")
	_check(at_full > at_zero and float(automation.call("respawn_interval", 50)) > at_zero, "un bosque más sano ensucia menos")
	var supply := float(automation.call("trash_supply_per_second"))
	_check(_near(supply, 1.0 / at_zero), "oferta de basura al 0% = 1 / intervalo")
	_check(float(automation.call("helper_income_per_second", "volunteers", 0)) == 0.0, "0 voluntarios no producen")
	var one := float(automation.call("helper_income_per_second", "volunteers", 1))
	_check(one > 0.0, "1 voluntario produce")
	var many := float(automation.call("helper_income_per_second", "volunteers", 20))
	var reward := float(automation.call("average_helper_reward"))
	var factor := float((automation.call("helper_config", "volunteers") as Dictionary).get("value_factor", 1.0))
	_check(_near(many, supply * reward * factor), "20 voluntarios quedan limitados por la basura disponible")
	var processor: Dictionary = automation.call("compost_config")
	var unit_value := float(processor.get("value_per_unit"))
	game_state.call("set_upgrade_level", "compost", 2)
	_check(_near(automation.call("compost_income_per_second"), 2 * float(processor.get("units_per_second_per_level")) * unit_value), "compostadora nivel 2 = 2 × u/s × valor")
	game_state.set("compost_stock", 1.0)
	var produced := float(automation.call("process_compost", 1000.0))
	_check(_near(produced, unit_value) and _near(game_state.get("compost_stock"), 0.0), "la compostadora no procesa más material del que hay")
	_check(not bool(_autoload("ProgressionManager").call("is_purchasable_unlocked", "drones")), "drones bloqueados al 0%")
	_cleanup()


func _test_offline_progress() -> void:
	_begin("Progreso offline con tope")
	var automation := _autoload("AutomationManager")
	var game_state := _autoload("GameState")
	game_state.set("cycle_trash_collected", int(_autoload("ProgressionManager").call("total_trash") * 0.5))
	game_state.call("set_upgrade_level", "volunteers", 2)
	var report: Dictionary = automation.call("compute_offline", 20.0 * 3600.0)
	_check(bool(report["capped"]), "20 h superan el tope base de 8 h")
	_check(_near(report["counted_seconds"], 8.0 * 3600.0), "se cuentan 8 h")
	var per_percent := float(_autoload("GameData").call("balance", "passive_income.per_restoration_percent", 0.0))
	var expected_passive := 50 * per_percent * 8.0 * 3600.0 * 0.8
	_check(_near(report["passive"], expected_passive), "ingreso por restauración al 50% durante 8 h al 80%%")
	_check(float(report["helpers"]) > 0.0, "los voluntarios producen offline")
	game_state.call("set_upgrade_level", "offline", 4)
	var longer: Dictionary = automation.call("compute_offline", 20.0 * 3600.0)
	_check(_near(longer["counted_seconds"], 12.0 * 3600.0), "Bitácora de campo nivel 4 amplía el tope a 12 h")
	var money_before := float(game_state.get("money"))
	automation.call("apply_offline", longer)
	_check(_near(float(game_state.get("money")) - money_before, longer["total"]), "aplicar suma el total al dinero")
	_cleanup()


func _test_combo_and_costs() -> void:
	_begin("Combo, árboles y formato de tasas")
	var economy := _autoload("Economy")
	_check(_near(economy.call("combo_multiplier", 1), 1.0), "combo ×1 sin bonus")
	_check(_near(economy.call("combo_multiplier", 3), 1.2), "combo ×3 = +20%")
	_check(_near(economy.call("combo_multiplier", 50), 2.0), "el combo tiene tope ×2")
	_check(_near(economy.call("tree_cost", 0), 120.0), "primer árbol cuesta 120")
	_check(_near(economy.call("tree_cost", 2), 120.0 * pow(float(_autoload("GameData").call("balance", "planting.growth", 1.0)), 2)), "el coste de árboles crece")
	_check(str(economy.call("format_rate", 0.42)) == "+$0.42/s", "tasa chica con decimales")
	_check(str(economy.call("format_rate", 2500.0)) == "+$2.50K/s", "tasa grande con sufijo")
	_check(str(economy.call("format_duration", 7500.0)) == "2 h 05 min", "duración en horas")


func _test_spawner_persistence() -> void:
	_begin("Residuos que reaparecen: se guardan y se quitan al recogerlos")
	var game_state := _autoload("GameState")
	var spawner: Node3D = (load("res://scripts/environment/trash_spawner.gd") as GDScript).new()
	spawner.set("respawn_enabled", false)
	root.add_child(spawner)
	spawner.call("setup")
	var initial := int(_autoload("ProgressionManager").call("initial_trash"))
	_check(int(spawner.call("active_count")) == initial, "%d residuos iniciales" % initial)
	var trash: Node = spawner.call("spawn_random")
	_check(trash != null and int(trash.get("spawn_index")) >= 1000000, "el residuo nuevo usa un id dinámico")
	_check((game_state.get("dynamic_trash") as Array).size() == 1, "el residuo nuevo queda en el guardado")
	game_state.call("register_collection", int(trash.get("spawn_index")))
	_check((game_state.get("dynamic_trash") as Array).is_empty(), "recogerlo lo saca del guardado")
	_check(int(game_state.get("cycle_trash_collected")) == 1, "y suma restauración")
	game_state.call("add_dynamic_trash", "oil_drum", Vector3(10, 0, 10), false)
	spawner.call("setup")
	await process_frame
	_check(int(spawner.call("active_count")) == initial + 1, "al recargar vuelven los iniciales + 1 dinámico")
	spawner.queue_free()
	await process_frame
	_cleanup()


# --- Fase 3 --------------------------------------------------------------

func _test_phase3_data() -> void:
	_begin("Contenido de la Fase 3 en JSON")
	var data := _autoload("GameData")
	var biome_ids: Array = data.call("biome_ids")
	_check(biome_ids == ["temperate_forest", "wetland", "atlantic_coast", "grassland"], "4 biomas en orden")
	_check((data.get("all_species") as Array).size() == 40, "40 especies en total")
	for biome_id: String in biome_ids:
		var species: Array = data.call("species_of", biome_id)
		_check(species.size() >= 8 and species.size() <= 12, "%s tiene 8–12 especies" % biome_id)
		var biome: Dictionary = data.call("get_biome", biome_id)
		_check(not str((biome.get("mechanic", {}) as Dictionary).get("type", "")).is_empty(), "%s define su mecánica" % biome_id)
		var waste_ids: Array = biome.get("waste_types", [])
		for waste_id: Variant in waste_ids:
			_check(not (data.call("get_waste", str(waste_id)) as Dictionary).is_empty(), "%s: el residuo %s existe" % [biome_id, waste_id])
	for species: Dictionary in data.get("all_species"):
		var bonus: Dictionary = species.get("bonus", {})
		_check(not str(species.get("scientific_name", "")).is_empty() and not str(species.get("ecological_role", "")).is_empty(), "%s: nombre científico y rol" % species.get("id"))
		_check(float(data.call("base_stat", str(bonus.get("stat", "")))) != 0.0 or str(bonus.get("op")) == "add", "%s: bonus sobre un stat existente" % species.get("id"))
	var talents: Array = data.get("talents")
	_check(talents.size() >= 15 and talents.size() <= 25, "15–25 talentos (hay %d)" % talents.size())
	for talent: Dictionary in talents:
		for required: Variant in talent.get("requires", []):
			_check(not (data.call("get_talent", str(required)) as Dictionary).is_empty(), "%s requiere un talento existente" % talent.get("id"))
	var achievements: Array = data.get("achievements")
	_check(achievements.size() >= 40, "40+ logros (hay %d)" % achievements.size())
	var steam_names: Array[String] = []
	for achievement: Dictionary in achievements:
		var steam_name := str(achievement.get("steam_api_name", ""))
		_check(steam_name.begins_with("ACH_") and not steam_names.has(steam_name), "%s: nombre Steam único" % achievement.get("id"))
		steam_names.append(steam_name)
	_check((data.get("missions") as Array).size() >= 10, "10+ misiones para la primera hora")
	_check((data.get("tutorial_steps") as Array).size() >= 3, "tutorial con pasos")


func _test_talent_and_species_stats() -> void:
	_begin("Stats con talentos y bonos de especies fotografiadas")
	var economy := _autoload("Economy")
	var game_state := _autoload("GameState")
	(game_state.get("talents") as Dictionary)["manos_agiles"] = 2
	_check(_near(economy.call("current_stat", "value_multiplier"), 1.2), "Manos ágiles rango 2 = ×1.2")
	game_state.call("set_upgrade_level", "value", 1)
	_check(_near(economy.call("current_stat", "value_multiplier"), 1.1 * 1.2), "mejora ×1.1 combinada con talento +20%")
	(game_state.get("species_photographed") as Array).append("bird")
	_check(_near(economy.call("current_stat", "value_multiplier"), 1.1 * 1.25), "foto del hornero suma +5% (total +25%)")
	(game_state.get("talents") as Dictionary)["red_guardaparques"] = 1
	_check(_near(economy.call("current_stat", "value_multiplier"), 1.1 * (1.0 + 0.2 + 0.075)), "Red de guardaparques: bonus de especies ×1.5")
	(game_state.get("talents") as Dictionary)["vivero"] = 2
	_check(_near(economy.call("tree_cost", 0), 120.0 * 0.64), "Vivero rango 2: árboles ×0.8²")
	(game_state.get("talents") as Dictionary)["racha"] = 1
	_check(_near(economy.call("combo_multiplier", 100), 2.5), "Racha sube el tope del combo a ×2.5")
	_check(_near(economy.call("current_stat", "air_jumps"), 0.0), "sin talento no hay doble salto")
	(game_state.get("talents") as Dictionary)["salto_de_tero"] = 1
	_check(_near(economy.call("current_stat", "air_jumps"), 1.0), "Salto de tero da un salto en el aire")
	_cleanup()


func _test_seeds_and_talent_purchase() -> void:
	_begin("Semillas y compra de talentos")
	var economy := _autoload("Economy")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	var data := _autoload("GameData")
	var restore := float(data.call("balance", "rebirth.restore_seeds", 4.0))
	var first := float(data.call("balance", "rebirth.first_restore_bonus", 3.0))
	var repeat := float(data.call("balance", "rebirth.repeat_factor", 0.5))
	var per_photo := float(data.call("balance", "rebirth.seeds_per_new_photo", 1.0))
	var base_total := int(floor(restore + first))
	_check(int((economy.call("cycle_seeds") as Dictionary)["total"]) == base_total, "restaurar el bosque por primera vez = %d Semillas" % base_total)
	game_state.call("add_money", 1.0e12)
	_check(int((economy.call("cycle_seeds") as Dictionary)["total"]) == base_total, "el dinero del ciclo ya no da Semillas")
	game_state.set("cycle_new_photos", 3)
	_check(int((economy.call("cycle_seeds") as Dictionary)["total"]) == int(floor(restore + first + 3.0 * per_photo)), "cada especie nueva fotografiada suma")
	var boss_seeds := 0.0
	for boss_id: String in data.call("boss_tree_ids", "raiz_negra"):
		(game_state.get("boss_state") as Dictionary)[boss_id] = {"health": 0.0, "defeated": true, "x": 0.0, "z": 0.0}
		boss_seeds += float((data.call("get_boss", boss_id) as Dictionary).get("reward_seeds", 0))
	_check(boss_seeds >= 4.0, "el jefe y sus fragmentos dan Semillas")
	_check(int((economy.call("cycle_seeds") as Dictionary)["total"]) == int(floor(restore + first + 3.0 * per_photo + boss_seeds)), "los jefes vencidos suman sus Semillas")
	(game_state.get("biome_restore_counts") as Dictionary)["temperate_forest"] = 2
	var repeated := int(floor(restore * repeat * repeat + boss_seeds * repeat * repeat + 3.0 * per_photo))
	_check(int((economy.call("cycle_seeds") as Dictionary)["total"]) == repeated, "restaurar un bioma repetido rinde menos (%d)" % repeated)
	var repeat_floor := float(data.call("balance", "rebirth.repeat_floor", 0.0))
	(game_state.get("biome_restore_counts") as Dictionary)["temperate_forest"] = 12
	var floored := int(floor(restore * repeat_floor + boss_seeds * repeat_floor + 3.0 * per_photo + 0.0001))
	_check(repeat_floor > 0.0 and int((economy.call("cycle_seeds") as Dictionary)["total"]) == floored, "repetir mucho un bioma no baja del piso (%d)" % floored)
	game_state.call("reset_to_defaults")
	_check(not str(progression.call("talent_block_reason", "zancadas")).is_empty(), "Zancadas requiere Manos ágiles")
	_check(not bool(progression.call("buy_talent", "manos_agiles")), "sin Semillas no se compra")
	game_state.set("seeds", 4)
	_check(bool(progression.call("buy_talent", "manos_agiles")), "rango 1 cuesta 1")
	_check(bool(progression.call("buy_talent", "manos_agiles")), "rango 2 cuesta 2")
	_check(int(game_state.get("seeds")) == 1, "quedan 4 - 1 - 2 = 1 Semilla")
	_check(bool(progression.call("buy_talent", "zancadas")), "ahora Zancadas está disponible")
	_check(int(game_state.call("talent_ranks_total")) == 3, "3 rangos de talento en total")
	(game_state.get("talents") as Dictionary)["semillero"] = 1
	_check(int((economy.call("cycle_seeds") as Dictionary)["total"]) == int(floor((restore + first) * 1.2 + 0.0001)), "Semillero +20% de Semillas")
	_cleanup()


func _restore_current_biome(game_state: Node) -> void:
	for index in range(int(_autoload("ProgressionManager").call("total_trash"))):
		game_state.call("register_collection", index)
	game_state.set("boss_cleared", true)


func _test_rebirth() -> void:
	_begin("Renacer del bioma")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	var data := _autoload("GameData")
	_check(int(progression.call("perform_rebirth", "temperate_forest")) == -1, "no se puede renacer antes del 100%")
	(game_state.get("talents") as Dictionary)["convocatoria"] = 1
	(game_state.get("talents") as Dictionary)["capital_semilla"] = 1
	(game_state.get("species_photographed") as Array).append("bird")
	(game_state.get("species_unlocked") as Array).append("bird")
	game_state.call("add_money", 2500000.0)
	game_state.call("set_upgrade_level", "speed", 5)
	game_state.call("set_upgrade_level", "compost", 3)
	(game_state.get("planted_trees") as Array).append(Vector2(10, 10))
	_restore_current_biome(game_state)
	progression.call("evaluate")
	_check((game_state.get("biomes_restored") as Array).has("temperate_forest"), "bosque marcado como restaurado")
	_check((game_state.get("biomes_unlocked") as Array).has("wetland"), "restaurar el bosque desbloquea el Humedal")
	_check(not (game_state.get("biomes_unlocked") as Array).has("atlantic_coast"), "la Costa sigue bloqueada")
	var expected_seeds := int((_autoload("Economy").call("cycle_seeds") as Dictionary)["total"])
	var gained := int(progression.call("perform_rebirth", "wetland"))
	_check(gained == expected_seeds and gained >= 5, "Semillas por renacer = fórmula (%d)" % gained)
	_check(int((game_state.get("biome_restore_counts") as Dictionary).get("temperate_forest", 0)) == 1, "se cuenta que el bosque se restauró una vez")
	_check(not bool(game_state.get("boss_cleared")) and (game_state.get("boss_state") as Dictionary).is_empty(), "el nuevo ciclo trae su propio jefe")
	_check(int(game_state.get("seeds")) == gained, "las Semillas se acreditan")
	_check(int(game_state.get("prestige_count")) == 1, "contador de renaceres")
	_check(str(game_state.get("current_biome")) == "wetland" and str((data.get("biome") as Dictionary).get("id")) == "wetland", "se cambia al Humedal")
	_check(int(progression.call("restoration_percent")) == 0, "el nuevo ciclo arranca en 0%")
	_check(_near(game_state.get("money"), 250.0), "Capital semilla: arranca con $250")
	_check(int(game_state.call("upgrade_level", "speed")) == 0 and int(game_state.call("upgrade_level", "compost")) == 0, "mejoras y automatización reiniciadas")
	_check(int(game_state.call("upgrade_level", "volunteers")) == 2, "Convocatoria: 2 voluntarios iniciales")
	_check((game_state.get("planted_trees") as Array).is_empty(), "árboles plantados reiniciados")
	_check((game_state.get("species_photographed") as Array).has("bird"), "las fotos se conservan")
	_check(int(game_state.call("talent_rank", "convocatoria")) == 1, "los talentos se conservan")
	_check((game_state.get("unlocked_zones") as Array) == ["orilla"], "solo la zona base del Humedal está abierta")
	_check(_near(game_state.get("cycle_money_earned"), 0.0), "el dinero del ciclo vuelve a 0")
	game_state.call("save_game")
	game_state.call("reset_to_defaults")
	game_state.call("load_game")
	_check(str(game_state.get("current_biome")) == "wetland" and str((data.get("biome") as Dictionary).get("id")) == "wetland", "al cargar se restaura el bioma")
	_check(int(game_state.get("seeds")) == gained and int(game_state.call("talent_rank", "capital_semilla")) == 1, "Semillas y talentos persisten")
	_cleanup()


func _test_missions() -> void:
	_begin("Misiones de la primera hora")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	_check(str((progression.call("current_mission") as Dictionary).get("id")) == "m_collect_5", "primera misión: recoger 5")
	for index in range(3):
		game_state.call("register_collection", index)
	progression.call("evaluate")
	_check((progression.call("mission_progress") as Vector2) == Vector2(3, 5), "progreso 3/5")
	for index in range(3, 5):
		game_state.call("register_collection", index)
	var money_before := float(game_state.get("money"))
	progression.call("evaluate")
	_check(int(game_state.get("mission_index")) == 1, "la misión se completa")
	_check(_near(float(game_state.get("money")) - money_before, 20.0), "y paga su recompensa")
	progression.call("evaluate", true)
	_check(int(game_state.get("mission_index")) == 1, "evaluar en silencio no completa misiones")
	_cleanup()


func _test_photographs() -> void:
	_begin("Cámara de fotos y bestiario")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	_check(not bool(progression.call("photograph", "benteveo")), "no se fotografía una especie sin avistar")
	(game_state.get("species_unlocked") as Array).append("benteveo")
	_check(bool(progression.call("photograph", "benteveo")), "una especie avistada se fotografía")
	_check(not bool(progression.call("photograph", "benteveo")), "la misma especie no cuenta dos veces")
	_check(int(game_state.call("stat_counter", "photos_taken")) == 1, "contador de fotos")
	_check((game_state.get("achievements") as Array).has("photos_1"), "logro Primera foto")
	_check(_near(_autoload("Economy").call("current_stat", "walk_speed"), 5.2), "bonus del benteveo: +0.2 m/s")
	_cleanup()


func _test_v3_migration() -> void:
	_begin("Migración v3 → v4")
	var game_state := _autoload("GameState")
	var v3 := {
		"save_version": 3,
		"economy": {"money": 900.0, "lifetime_money": 1500.0},
		"progress": {"prestige_count": 2, "species_unlocked": ["bird", "owl"], "unlocked_zones": ["claro", "arroyo"], "achievements": ["restore_25"]},
		"upgrades": {"speed": 3, "volunteers": 2},
		"world": {"collected_trash_indices": [0, 1], "cycle_trash_collected": 20, "dynamic_trash": [], "planted_trees": [[5.0, 6.0]]},
		"automation": {"compost_stock": 3.0},
		"stats": {"lifetime_trash": 140, "play_time_seconds": 600.0},
	}
	var migrated: Dictionary = game_state.call("migrate", v3)
	_check(int(migrated.get("save_version", 0)) == 7, "save_version = 7")
	game_state.call("from_dict", migrated)
	_check(str(game_state.get("current_biome")) == "temperate_forest", "sigue en el bosque")
	_check(int(game_state.get("seeds")) == 0 and (game_state.get("talents") as Dictionary).is_empty(), "sin Semillas ni talentos")
	_check(bool(game_state.get("tutorial_done")), "una partida avanzada no repite el tutorial")
	_check(int(game_state.get("prestige_count")) == 2 and int(game_state.call("upgrade_level", "speed")) == 3, "se conserva el progreso v3")
	_check(_near(game_state.get("cycle_money_earned"), 900.0), "el dinero actual cuenta para las Semillas del ciclo")
	_cleanup()


func _test_zones_and_mechanics() -> void:
	_begin("Zonas con barrera y mecánicas de bioma")
	var game_state := _autoload("GameState")
	var spawner: Node3D = (load("res://scripts/environment/trash_spawner.gd") as GDScript).new()
	spawner.set("respawn_enabled", false)
	root.add_child(spawner)
	spawner.call("setup")
	_autoload("ProgressionManager").call("evaluate", true)
	_check(str((spawner.call("zone_at", Vector3(0, 0, -46)) as Dictionary).get("id")) == "arroyo", "el centro del arroyo es zona arroyo")
	_check(str((spawner.call("zone_at", Vector3(5, 0, 5)) as Dictionary).get("id")) == "claro", "cerca de la estación es el claro")
	var data := _autoload("GameData")
	var arroyo := {}
	for zone: Dictionary in data.call("zones"):
		if str(zone.get("id")) == "arroyo":
			arroyo = zone
	var arroyo_rect: Rect2 = data.call("zone_rect", arroyo)
	_check(arroyo_rect.has_area(), "el arroyo es un sector con área")
	var in_sector := 0
	for position: Vector3 in spawner.call("initial_layout"):
		if arroyo_rect.has_point(Vector2(position.x, position.z)):
			in_sector += 1
	_check(in_sector == 0, "los sectores cerrados empiezan sin basura")
	var relocated: Node3D = spawner.call("spawn_at", Vector3(0, 0, -46))
	_check(str(relocated.get("zone_id")) != "arroyo" and not bool(spawner.call("is_locked_location", relocated.position)), "lo que cae en una zona cerrada se mueve a una abierta")
	(game_state.get("unlocked_zones") as Array).append("arroyo")
	var before_burst := int(spawner.call("active_count"))
	var burst := int(spawner.call("spawn_burst", arroyo, int(arroyo.get("unlock_trash", 0))))
	_check(burst >= 20 and int(spawner.call("active_count")) == before_burst + burst, "al abrirse, el arroyo se llena de basura (%d)" % burst)
	var inside: Node = spawner.call("spawn_at", Vector3(0, 0, -46))
	_check(str(inside.get("zone_id")) == "arroyo", "el residuo conoce su zona")
	var base_reward := float((_autoload("GameData").call("get_waste", str(inside.get("waste_id"))) as Dictionary).get("reward", 0.0))
	var expected := base_reward * 1.5 * (5.0 if bool(inside.get("is_rare")) else 1.0)
	_check(_near(float(inside.get("reward_value")), expected), "residuo del arroyo vale ×1.5")
	for child in spawner.get_children():
		if str(child.get("zone_id")) != "arroyo":
			child.remove_from_group("garbage")
	(game_state.get("unlocked_zones") as Array).erase("arroyo")
	_check(spawner.call("nearest_unclaimed", Vector3(0, 0, -46)) == null, "los ayudantes ignoran zonas cerradas")
	game_state.call("set_current_biome", "atlantic_coast")
	spawner.call("setup")
	for position: Vector3 in spawner.call("initial_layout"):
		_check(not bool(_autoload("GameData").call("is_deep_water", position.x, position.z)), "residuo inicial fuera del mar")
	var before := int(spawner.call("active_count"))
	var created := int(spawner.call("spawn_tide", 8, 26.0, 48.0))
	_check(created == 8 and int(spawner.call("active_count")) == before + 8, "la marea trae 8 residuos")
	game_state.call("set_current_biome", "grassland")
	spawner.call("setup")
	var light: Node3D = null
	for child in spawner.get_children():
		if bool(child.get("is_light")):
			light = child
			break
	_check(light != null, "el pastizal tiene residuos livianos")
	var moved := int(spawner.call("gust", Vector2(1, 0), 6.0))
	_check(moved > 0, "la ráfaga mueve residuos livianos")
	game_state.call("set_current_biome", "wetland")
	spawner.call("setup")
	var floating: Node3D = null
	for child in spawner.get_children():
		if int(child.get("water_index")) >= 0:
			floating = child
			break
	_check(floating != null, "en el humedal hay residuos flotando")
	if floating:
		var start := floating.position
		spawner.call("_drift", 2.0, 0.5)
		_check(not floating.position.is_equal_approx(start), "la corriente mueve lo que flota")
	spawner.queue_free()
	await process_frame
	_cleanup()


## Cada bioma construye su escena principal sin errores (mundo, agua, barreras, fauna).
func _test_all_biomes_build() -> void:
	_begin("La escena principal se construye en los 4 biomas")
	var game_state := _autoload("GameState")
	for biome_id: String in _autoload("GameData").call("biome_ids"):
		game_state.call("reset_to_defaults")
		game_state.call("set_current_biome", biome_id)
		(game_state.get("biomes_unlocked") as Array).append(biome_id)
		for species: Dictionary in _autoload("GameData").call("species_of", biome_id):
			(game_state.get("species_unlocked") as Array).append(str(species.get("id")))
		game_state.call("save_game")
		var main := (load(MAIN_SCENE) as PackedScene).instantiate()
		root.add_child(main)
		await process_frame
		_check(main.get("player") != null, "%s: main creó al jugador" % biome_id)
		_check(get_nodes_in_group("wildlife").size() == 10, "%s: 10 animales en escena" % biome_id)
		var world: Node = main.get("world")
		_check((world.get("barriers") as Dictionary).size() == 2, "%s: 2 barreras de zona" % biome_id)
		_check(get_nodes_in_group("garbage").size() == int(_autoload("ProgressionManager").call("initial_trash")), "%s: residuos iniciales completos" % biome_id)
		main.queue_free()
		await process_frame
		await process_frame
	_cleanup()


# --- Fase 4 --------------------------------------------------------------

func _test_settings() -> void:
	_begin("Opciones: valores por defecto, rangos y guardado")
	var settings := _autoload("Settings")
	var original_path := str(settings.get("settings_path"))
	var test_path := "user://test_settings.cfg"
	settings.set("settings_path", test_path)
	settings.call("reset_to_defaults")
	_check(_near(float(settings.call("get_float", "fov")), 80.0), "FOV por defecto 80")
	settings.call("set_value", "fov", 500.0)
	_check(_near(float(settings.call("get_float", "fov")), 110.0), "FOV se limita al máximo del rango")
	settings.call("set_value", "mouse_sensitivity", -1.0)
	_check(float(settings.call("get_float", "mouse_sensitivity")) > 0.0, "la sensibilidad nunca queda en cero")
	settings.call("set_value", "music_volume", 3.0)
	_check(_near(float(settings.call("get_float", "music_volume")), 1.0), "volumen limitado a 1")
	settings.call("set_value", "language", "klingon")
	_check(str(settings.call("get_value", "language")) == "es", "idioma desconocido vuelve a español")
	settings.call("set_value", "quality", 99)
	_check(int(settings.call("get_value", "quality")) == 2, "calidad limitada al último nivel")
	settings.call("set_value", "quality", 0)
	_check(float(settings.call("detail_density")) < 0.5, "calidad baja reduce la densidad de detalle")
	_check(not bool(settings.call("shadows_enabled")), "calidad baja sin sombras")
	settings.call("set_value", "invert_y", true)
	settings.set("values", {})
	settings.call("load_settings")
	_check(bool(settings.call("get_bool", "invert_y")), "invertir Y se guarda y se carga")
	_check(int(settings.call("get_value", "quality")) == 0, "la calidad se guarda y se carga")
	for bus_name: String in ["Music", "SFX", "Ambient"]:
		_check(AudioServer.get_bus_index(bus_name) >= 0, "existe el bus de audio %s" % bus_name)
	for action: String in ["move_forward", "collect", "pause", "look_left"]:
		var has_joypad := false
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				has_joypad = true
		_check(has_joypad, "%s tiene control de mando" % action)
	settings.call("set_value", "language", "en")
	_check(TranslationServer.translate("OPCIONES") == "OPTIONS", "en inglés el menú dice OPTIONS")
	_check(TranslationServer.translate("Hornero") == "Rufous hornero", "las especies también se traducen")
	settings.call("set_value", "language", "es")
	_check(TranslationServer.translate("OPCIONES") == "OPCIONES", "en español vuelve al texto original")
	settings.call("reset_to_defaults")
	settings.set("settings_path", original_path)
	if FileAccess.file_exists(test_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(test_path))
	settings.call("apply")


func _test_audio_catalog() -> void:
	_begin("Audio: catálogo y sonidos de reemplazo")
	var audio := _autoload("AudioManager")
	var catalog: Dictionary = audio.get("catalog")
	var sfx: Dictionary = catalog.get("sfx", {})
	_check(sfx.size() >= 12, "al menos 12 efectos catalogados")
	for sfx_id: String in sfx:
		var stream := audio.call("sfx_stream", sfx_id) as AudioStream
		_check(stream != null, "%s tiene sonido (archivo o sintetizado)" % sfx_id)
		var entry: Dictionary = sfx[sfx_id]
		_check(str(entry.get("path", "")).begins_with("res://assets/audio/"), "%s apunta a assets/audio/" % sfx_id)
	var wav := audio.call("synthesize", {"wave": "sine", "frequency": 440.0, "duration": 0.1}) as AudioStreamWAV
	_check(wav != null and wav.data.size() > 1000, "el sintetizador genera muestras")
	audio.call("play_sfx", "collect", 1.3)
	audio.call("play_sfx", "no_existe")
	_check(true, "reproducir un efecto inexistente no rompe")


func _test_world_batches_and_restoration() -> void:
	_begin("Mundo: MultiMesh y restauración visible")
	var game_state := _autoload("GameState")
	game_state.call("reset_to_defaults")
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var world: Node = main.get("world")
	var counts: Dictionary = world.call("batch_counts")
	_check(counts.size() >= 4, "la vegetación se dibuja en lotes MultiMesh (%d lotes)" % counts.size())
	var total := 0
	for key: String in counts:
		total += int(counts[key])
	_check(total > 300, "los lotes agrupan cientos de instancias (%d)" % total)
	var flowers := world.get("flowers") as MultiMeshInstance3D
	_check(flowers != null, "hay flores")
	world.call("set_restoration", 0.0)
	var degraded_ground: Color = (world.get("_ground_material") as StandardMaterial3D).albedo_color
	_check(flowers.multimesh.visible_instance_count == 0, "sin restauración no hay flores")
	var environment := (world.get("world_environment") as WorldEnvironment).environment
	var fog_start := environment.fog_density
	world.call("set_restoration", 1.0)
	var healthy_ground: Color = (world.get("_ground_material") as StandardMaterial3D).albedo_color
	_check(flowers.multimesh.visible_instance_count == flowers.multimesh.instance_count, "bosque restaurado: todas las flores")
	_check(healthy_ground.g - healthy_ground.r > degraded_ground.g - degraded_ground.r, "el suelo se vuelve más verde")
	_check(environment.fog_density < fog_start, "la niebla se disipa")
	TRushFX.floating_text(main, Vector3(0, 2, 0), "+$1", Color.WHITE)
	TRushFX.burst(main, Vector3(0, 2, 0), Color.GREEN)
	_check(main.find_children("*", "Label3D", true, false).size() >= 1, "número flotante creado")
	_check(main.find_children("*", "CPUParticles3D", true, false).size() >= 1, "partículas creadas")
	_check(main.get_node_or_null("PauseMenu") != null, "el menú de pausa está en la escena")
	_check(world.get_node_or_null("Horizon/Hills") != null, "cerros y montañas cierran el horizonte")
	_check(world.get_node_or_null("EdgeWalls") != null, "muros invisibles en el borde del mapa")
	_check(world.get("_grass_material") is ShaderMaterial, "el pasto usa el shader de viento")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_menus() -> void:
	_begin("Menú principal, opciones y pausa")
	var game_state := _autoload("GameState")
	game_state.call("reset_to_defaults")
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	var menu := (load("res://scenes/menu/main_menu.tscn") as PackedScene).instantiate()
	root.add_child(menu)
	await process_frame
	var continue_button := menu.get("continue_button") as Button
	_check(continue_button != null and continue_button.disabled, "sin partida guardada no se puede continuar")
	menu.call("_on_options")
	var options := menu.get("options_panel") as Control
	_check(options != null and options.visible, "el botón OPCIONES abre el panel")
	_check(options.find_children("*", "HSlider", true, false).size() >= 6, "sensibilidad, FOV y 4 volúmenes como deslizadores")
	_check(options.find_children("*", "OptionButton", true, false).size() >= 2, "calidad e idioma como listas")
	menu.call("_on_credits")
	var credits := menu.get("credits_panel") as Control
	_check(credits != null and credits.visible, "el botón CRÉDITOS muestra los créditos")
	menu.queue_free()
	await process_frame
	game_state.call("save_game")
	var with_save := (load("res://scenes/menu/main_menu.tscn") as PackedScene).instantiate()
	root.add_child(with_save)
	await process_frame
	_check(not (with_save.get("continue_button") as Button).disabled, "con partida guardada se puede continuar")
	var version_label := with_save.get("version_label") as Label
	_check(version_label != null and version_label.text.begins_with("v0."), "el menú muestra la versión del juego")
	with_save.queue_free()
	var pause := (load("res://scripts/ui/pause_menu.gd") as GDScript).new() as Node
	root.add_child(pause)
	await process_frame
	pause.call("open")
	_check(paused and bool(pause.call("is_open")), "la pausa detiene el juego")
	pause.call("resume")
	_check(not paused and not bool(pause.call("is_open")), "continuar reanuda el juego")
	pause.queue_free()
	await process_frame
	_cleanup()


func _test_platform_achievements_and_presence() -> void:
	_begin("Platform: logros y Rich Presence sin Steam")
	var platform := _autoload("Platform")
	var game_data := _autoload("GameData")
	var game_state := _autoload("GameState")
	_check(not TRushSteamBackend.is_supported(), "en los tests no hay GodotSteam")
	_check(str(platform.call("backend_name")) == "offline" and not bool(platform.call("is_steam")), "sin Steam se usa el backend sin conexión")
	var names: Dictionary = {}
	var pattern := RegEx.create_from_string("^ACH_[A-Z0-9_]+$")
	for achievement: Dictionary in game_data.get("achievements"):
		var api_name := str(achievement.get("steam_api_name", ""))
		_check(pattern.search(api_name) != null, "%s tiene un steam_api_name válido" % achievement.get("id", "?"))
		_check(not names.has(api_name), "steam_api_name único: %s" % api_name)
		names[api_name] = true
	var backend := TRushPlatformBackend.new()
	platform.call("set_backend", backend)
	var achievements: Array = game_data.get("achievements")
	var first: Dictionary = achievements[0]
	var second: Dictionary = achievements[1]
	(_autoload("ProgressionManager")).emit_signal("achievement_unlocked", first)
	_check(backend.unlocked.has(str(first["steam_api_name"])), "un logro desbloqueado llega a la plataforma")
	(game_state.get("achievements") as Array).append(str(second["id"]))
	platform.call("sync_achievements")
	_check(backend.unlocked.has(str(second["steam_api_name"])), "los logros del guardado se sincronizan al cargar")
	platform.call("set_presence", "playing", "wetland", 42)
	_check(str(backend.presence.get("steam_display", "")) == "#Status_Playing", "Rich Presence usa el token de jugando")
	_check(str(backend.presence.get("biome", "")) == "wetland" and str(backend.presence.get("percent", "")) == "42", "Rich Presence lleva bioma y porcentaje")
	_check(str(backend.presence.get("status", "")).contains("42"), "el estado en texto incluye el porcentaje")
	platform.call("set_presence", "menu")
	_check(str(backend.presence.get("steam_display", "")) == "#Status_Menu" and not backend.presence.has("biome"), "en el menú no se informa bioma")
	platform.call("set_backend", TRushPlatformBackend.new())
	_cleanup()


func _test_platform_cloud() -> void:
	_begin("Platform: Steam Cloud del guardado")
	var platform := _autoload("Platform")
	var game_state := _autoload("GameState")
	var backend := TRushPlatformBackend.new()
	platform.call("set_backend", backend)
	_check(not bool(platform.call("pull_cloud_save", TEST_SAVE)), "sin nube no se baja nada")
	game_state.call("save_game")
	_check(backend.cloud_files.is_empty(), "sin nube no se sube nada")
	backend.cloud_enabled = true
	var file_name := str(platform.call("cloud_file_name"))
	game_state.set("money", 77.0)
	game_state.call("save_game")
	_check(backend.cloud_files.has(file_name), "guardar sube el archivo a la nube")
	var local_time := int(game_state.get("last_saved_unix"))
	var newer: Dictionary = game_state.call("to_dict")
	newer["saved_at_unix"] = local_time + 100
	(newer["economy"] as Dictionary)["money"] = 12345.0
	backend.cloud_files[file_name] = JSON.stringify(newer).to_utf8_buffer()
	_check(bool(platform.call("pull_cloud_save", TEST_SAVE)), "la copia más nueva de la nube reemplaza la local")
	_check(FileAccess.file_exists(TEST_SAVE + ".before_cloud"), "la copia local queda como respaldo")
	game_state.call("load_game")
	_check(_near(float(game_state.get("money")), 12345.0), "se carga la partida bajada de la nube")
	_check(not bool(platform.call("pull_cloud_save", TEST_SAVE)), "si la nube no es más nueva no se toca nada")
	var older := newer.duplicate(true)
	older["saved_at_unix"] = local_time - 1000
	backend.cloud_files[file_name] = JSON.stringify(older).to_utf8_buffer()
	_check(not bool(platform.call("pull_cloud_save", TEST_SAVE)), "una copia vieja de la nube no pisa la local")
	backend.cloud_files[file_name] = "no es json".to_utf8_buffer()
	_check(not bool(platform.call("pull_cloud_save", TEST_SAVE)), "una copia dañada de la nube se ignora")
	platform.call("set_backend", TRushPlatformBackend.new())
	_cleanup()


func _test_loading_screen() -> void:
	_begin("Pantalla de carga")
	# Por ruta y no por class_name: la clase depende de TRushUI, que usa autoloads.
	var screen := (load("res://scenes/menu/loading_screen.tscn") as PackedScene).instantiate()
	screen.set("target", "res://scenes/menu/main_menu.tscn")
	root.add_child(screen)
	screen.set("_min_seconds", 9999.0)
	var label := screen.get("tip_label") as Label
	_check(label != null and not label.text.is_empty(), "muestra un consejo de data/loading")
	var frames := 0
	while screen.get("_loaded") == null and frames < 600:
		await process_frame
		frames += 1
	_check(screen.get("_loaded") is PackedScene, "carga la escena en segundo plano")
	_check(_near((screen.get("progress_bar") as ProgressBar).value, 100.0), "la barra llega al 100%")
	screen.queue_free()
	await process_frame


func _test_export_and_version() -> void:
	_begin("Exportación y versión")
	var version := str(ProjectSettings.get_setting("application/config/version", ""))
	_check(RegEx.create_from_string("^\\d+\\.\\d+\\.\\d+$").search(version) != null, "project.godot tiene versión semántica (%s)" % version)
	_check(ProjectSettings.has_setting("autoload/Platform"), "Platform está registrado como autoload")
	var presets := ConfigFile.new()
	_check(presets.load("res://export_presets.cfg") == OK, "existe export_presets.cfg")
	var platforms: Array[String] = []
	for section in presets.get_sections():
		if not section.ends_with(".options"):
			platforms.append(str(presets.get_value(section, "platform", "")))
			var exclude := str(presets.get_value(section, "exclude_filter", ""))
			_check(exclude.contains("tests/*") and exclude.contains("tools/*"), "%s no exporta tests ni herramientas" % section)
			_check(str(presets.get_value(section, "include_filter", "")).contains("data/*.json"), "%s incluye los JSON de data/" % section)
	_check(platforms.has("Windows Desktop") and platforms.has("Linux"), "presets para Windows y Linux")


func _test_boss_gate_and_migration() -> void:
	_begin("Jefes: datos, freno de la restauración y migración v5")
	var data := _autoload("GameData")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	for biome_id: String in data.call("biome_ids"):
		var boss: Dictionary = data.call("boss_for_biome", biome_id)
		_check(not boss.is_empty(), "%s tiene su montaña de basura" % biome_id)
		var home: Vector3 = data.call("to_vector3", boss.get("home", []))
		_check(Vector2(home.x, home.z).length() > 15.0 and absf(home.x) < 49.0 and absf(home.z) < 49.0, "%s: el jefe vive lejos de la estación y dentro del mapa" % biome_id)
		_check((data.call("boss_tree_ids", str(boss.get("id", ""))) as Array).size() == 3, "%s: jefe + 2 fragmentos" % biome_id)
	var gate := int(data.call("boss_rule", "gate_percent", 90))
	for index in range(int(progression.call("total_trash"))):
		game_state.call("register_collection", index)
	_check(int(progression.call("raw_restoration_percent")) == 100, "sin el tope, el bosque estaría al 100%")
	_check(int(progression.call("restoration_percent")) == gate, "con el jefe en pie la restauración se frena en %d%%" % gate)
	_check(not bool(progression.call("can_rebirth")), "no se puede renacer sin vencer al jefe")
	game_state.set("boss_cleared", true)
	_check(int(progression.call("restoration_percent")) == 100 and bool(progression.call("can_rebirth")), "vencido el jefe, llega al 100%")
	game_state.call("save_game")
	game_state.call("reset_to_defaults")
	game_state.call("load_game")
	_check(bool(game_state.get("boss_cleared")), "el jefe vencido se guarda")
	var old := {
		"save_version": 4,
		"economy": {"money": 50.0, "lifetime_money": 900.0},
		"biomes": {"current": "wetland", "unlocked": ["temperate_forest", "wetland"], "restored": ["temperate_forest"]},
		"rebirth": {"seeds": 3, "seeds_lifetime": 9, "talents": {}, "cycle_money_earned": 50.0},
	}
	var migrated: Dictionary = game_state.call("migrate", old)
	_check(int(migrated.get("save_version", 0)) == 7, "v4 → v7")
	_check(int(((migrated["rebirth"] as Dictionary)["restore_counts"] as Dictionary).get("temperate_forest", 0)) == 1, "los biomas ya restaurados cuentan una vez")
	_check(not bool((migrated["bosses"] as Dictionary)["cleared"]), "el ciclo migrado trae su jefe")
	_cleanup()


func _test_boss_fight() -> void:
	_begin("Jefes: aparición, ataque, daño de la aspiradora y fragmentos")
	var data := _autoload("GameData")
	var game_state := _autoload("GameState")
	var dummy := Node3D.new()
	root.add_child(dummy)
	var manager := (load("res://scripts/environment/boss_manager.gd") as GDScript).new() as Node3D
	root.add_child(manager)
	manager.call("setup", dummy)
	var spawn := int(data.call("boss_rule", "spawn_percent", 60))
	_check(manager.call("check_spawn", spawn - 1) == null, "antes del %d%% no aparece" % spawn)
	var boss := manager.call("check_spawn", spawn) as Node3D
	_check(boss != null and (game_state.get("boss_state") as Dictionary).has("raiz_negra"), "al %d%% aparece Raíz Negra" % spawn)
	_check(manager.call("check_spawn", 100) == null, "no aparece dos veces")
	await process_frame
	# Ataque: el jugador en el piso dentro del cono recibe daño; en el aire, no.
	var hits: Array[float] = []
	manager.connect("player_hit", func(damage: float) -> void: hits.append(damage))
	dummy.global_position = boss.global_position + Vector3(0, 0, -6)
	boss.call("_begin_attack", Vector3(0, 0, -6))
	boss.call("_start_wave")
	for step in range(120):
		boss.call("_advance_wave", 0.05)
	_check(hits.size() == 1 and hits[0] > 0.0, "la onda lastima una vez al jugador en el piso")
	var flyer_script := GDScript.new()
	flyer_script.source_code = "extends Node3D\nfunc is_airborne() -> bool:\n\treturn true\n"
	flyer_script.reload()
	var flyer := Node3D.new()
	flyer.set_script(flyer_script)
	root.add_child(flyer)
	flyer.global_position = dummy.global_position
	boss.set("target", flyer)
	boss.call("_begin_attack", Vector3(0, 0, -6))
	boss.call("_start_wave")
	for step in range(120):
		boss.call("_advance_wave", 0.05)
	_check(hits.size() == 1, "saltando se esquiva la onda")
	boss.set("target", dummy)
	# Daño de la aspiradora y residuos que suelta.
	var drops: Array[int] = []
	manager.connect("drops_requested", func(_at: Vector3, count: int) -> void: drops.append(count))
	var health := float(boss.get("max_health"))
	var hit: Variant = manager.call("vacuum_damage", boss.global_position + Vector3(0, 0, 4), Vector3(0, 0, -1), 6.0, 0.5, health * 0.25)
	_check(hit == boss and _near(float(boss.get("health")), health * 0.75), "la aspiradora le baja la vida")
	_check(not drops.is_empty() and drops[0] >= 2, "cada 10%% de vida suelta residuos (%d)" % (drops[0] if not drops.is_empty() else 0))
	_check(manager.call("vacuum_damage", boss.global_position + Vector3(0, 0, 4), Vector3(0, 0, 1), 6.0, 0.5, 10.0) == null, "de espaldas no lo aspira")
	var cleared: Array[bool] = []
	manager.connect("all_cleared", func(_root_def: Dictionary) -> void: cleared.append(true))
	boss.call("apply_vacuum_damage", health)
	_check(bool((game_state.get("boss_state") as Dictionary)["raiz_negra"]["defeated"]), "Raíz Negra vencida")
	var pieces: Array = manager.call("active_bosses")
	_check(pieces.size() == 2, "se divide en 2 fragmentos")
	_check(cleared.is_empty() and not bool(game_state.get("boss_cleared")), "con fragmentos en pie el bioma sigue frenado")
	game_state.call("save_game")
	for piece: Node3D in pieces:
		piece.call("apply_vacuum_damage", float(piece.get("max_health")))
	_check(cleared.size() == 1 and bool(game_state.get("boss_cleared")), "sin fragmentos, el bioma se libera")
	_check(int(game_state.call("stat_counter", "bosses_defeated")) == 3, "se cuentan 3 jefes vencidos")
	# Al cargar a mitad de pelea, vuelven los fragmentos guardados (no el jefe vencido).
	game_state.call("load_game")
	var reloaded := (load("res://scripts/environment/boss_manager.gd") as GDScript).new() as Node3D
	root.add_child(reloaded)
	reloaded.call("setup", dummy)
	_check((reloaded.call("active_bosses") as Array).size() == 2, "al cargar vuelven solo los fragmentos")
	for node: Node in [manager, reloaded, dummy, flyer]:
		node.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_vacuum_and_faint() -> void:
	_begin("Aspiradora y desmayo en la escena principal")
	var game_state := _autoload("GameState")
	game_state.call("reset_to_defaults")
	game_state.call("set_upgrade_level", "vacuum", 1)
	game_state.call("set_upgrade_level", "capacity", 10)
	(game_state.get("talents") as Dictionary)["salto_de_tero"] = 1
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var player := main.get("player") as Node3D
	_check(bool(player.get("vacuum_enabled")), "comprada la aspiradora, el jugador la tiene")
	_check(int(player.get("air_jumps")) == 1, "con Salto de tero el jugador tiene doble salto")
	player.set("vacuum_radius", 200.0)
	player.set("vacuum_cone_dot", -1.0)
	var target := player.call("vacuum_target") as Node3D
	_check(target != null and target.is_in_group("garbage"), "la aspiradora encuentra un residuo")
	var vacuumed_before := int(game_state.call("stat_counter", "trash_vacuumed"))
	player.set("vacuum_pull_seconds", 0.05)
	player.call("_pull", target)
	for frame in range(30):
		await process_frame
	_check(int(player.get("bag_count")) >= 1, "el residuo aspirado entra en la bolsa")
	_check(int(game_state.call("stat_counter", "trash_vacuumed")) == vacuumed_before + 1, "se cuenta lo aspirado")
	player.global_position = Vector3(20, 1, 20)
	player.call("take_damage", 9999.0)
	_check(int(player.get("bag_count")) == 0, "desmayarse vacía la bolsa")
	_check(_near(float(player.get("health")), float(player.get("max_health"))), "y se recupera la vida")
	_check(player.global_position.distance_to(Vector3(0, 1, 7)) < 1.0, "y vuelve a la estación")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_building_rules() -> void:
	_begin("Construcciones: datos, costes, reglas de colocación y guardado v6")
	var data := _autoload("GameData")
	var game_state := _autoload("GameState")
	var economy := _autoload("Economy")
	var automation := _autoload("AutomationManager")
	var progression := _autoload("ProgressionManager")
	game_state.call("reset_to_defaults")
	var purifier: Dictionary = data.call("get_building", "purifier")
	_check(not purifier.is_empty() and int(purifier.get("max_per_biome", 0)) == 4, "la depuradora existe y admite 4 por bioma")
	_check(_near(float(economy.call("building_cost", "purifier", 0)), float(purifier.get("base_cost", 0.0))), "la primera cuesta el precio base")
	_check(float(economy.call("building_cost", "purifier", 1)) > float(economy.call("building_cost", "purifier", 0)), "cada depuradora nueva cuesta más")
	_check(float(economy.call("building_upgrade_cost", "purifier", int(purifier.get("max_level", 1)))) < 0.0, "al nivel máximo no hay mejora")
	var bank := Vector2(0, -44)
	var locked_reason := str(automation.call("building_placement_error", "purifier", bank, false))
	_check(not locked_reason.is_empty(), "antes del 35% de restauración no se puede construir")
	var target := int(ceil(int(progression.call("total_trash")) * 0.4))
	for index in range(target):
		game_state.call("register_collection", index)
	game_state.set("money", 1.0e7)
	_check(str(automation.call("building_placement_error", "purifier", bank, false)).is_empty(), "a la orilla del arroyo se puede (verde)")
	_check(not str(automation.call("building_placement_error", "purifier", bank, true)).is_empty(), "en una zona cerrada no (rojo)")
	_check(not str(automation.call("building_placement_error", "purifier", Vector2(0, -50), false)).is_empty(), "dentro del agua no")
	_check(not str(automation.call("building_placement_error", "purifier", Vector2(20, 20), false)).is_empty(), "lejos del agua no")
	_check(not str(automation.call("building_placement_error", "purifier", Vector2(0, 80), false)).is_empty(), "fuera del mapa no")
	game_state.set("money", 10.0)
	_check(not str(automation.call("building_placement_error", "purifier", bank, false)).is_empty(), "sin plata se ve en rojo")
	_check(str(automation.call("building_placement_error", "purifier", bank, false, false)).is_empty(), "el resto de las reglas no dependen de la plata")
	game_state.set("money", 1.0e7)
	game_state.call("add_building", "purifier", bank, 0.0)
	_check(not str(automation.call("building_placement_error", "purifier", bank + Vector2(2, 0), false)).is_empty(), "pegada a otra construcción no")
	_check(float(automation.call("buildings_income_per_second")) > 0.0, "la depuradora da ingreso")
	_check(_near(float(automation.call("building_passive_bonus")), float(purifier.get("passive_bonus_per_level", 0.0))), "y suma al ingreso por restauración")
	for i in range(3):
		game_state.call("add_building", "purifier", Vector2(-12 + i * 8, -44), 0.0)
	_check(int(game_state.call("building_count", "purifier")) == 4, "4 depuradoras construidas")
	_check(not str(automation.call("building_placement_error", "purifier", Vector2(14, -44), false)).is_empty(), "la quinta no se puede")
	_check(int(automation.call("building_collect_items", "purifier", 1)) == 1 and int(automation.call("building_collect_items", "purifier", 10)) == 4, "más nivel, junta más residuos por pasada")
	((game_state.get("buildings") as Array)[0] as Dictionary)["level"] = 3
	game_state.call("save_game")
	game_state.call("reset_to_defaults")
	game_state.call("load_game")
	var loaded: Array = game_state.get("buildings")
	_check(loaded.size() == 4 and int((loaded[0] as Dictionary).get("level", 0)) == 3, "las depuradoras y su nivel se guardan")
	game_state.call("start_new_cycle", 0.0, {})
	_check((game_state.get("buildings") as Array).is_empty(), "al renacer se reinician")
	var migrated: Dictionary = game_state.call("migrate", {"save_version": 5, "world": {"planted_trees": []}})
	_check(int(migrated.get("save_version", 0)) == 7 and (migrated["world"] as Dictionary).get("buildings", null) is Array, "v5 → v6 agrega la lista de construcciones")
	_cleanup()


func _test_buildings_in_scene() -> void:
	_begin("Construcciones, obstáculos y robo a voluntarios en la escena principal")
	var game_state := _autoload("GameState")
	var progression := _autoload("ProgressionManager")
	game_state.call("reset_to_defaults")
	game_state.call("set_upgrade_level", "vacuum", 1)
	game_state.set("tutorial_done", true)
	var target := int(ceil(int(progression.call("total_trash")) * 0.4))
	for index in range(target):
		game_state.call("register_collection", index)
	game_state.set("money", 1.0e7)
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var world := main.get("world") as Node3D
	var obstacles := world.get("obstacles") as Node
	var shapes := 0
	var hulls := 0
	for child in obstacles.get_children():
		var shape := child as CollisionShape3D
		if shape != null:
			shapes += 1
			if shape.shape is ConvexPolygonShape3D:
				hulls += 1
	_check(shapes - hulls > 20, "los árboles tienen tronco sólido (%d)" % (shapes - hulls))
	_check(hulls > 10, "las rocas tienen un montículo para pasar por arriba (%d)" % hulls)
	_check(world.get("compost_bin") != null, "hay una compostera física junto a la estación")
	# Robo: aunque un voluntario reclame todos los residuos, la aspiradora los toma.
	var player := main.get("player") as Node3D
	var thief_target := Node.new()
	main.add_child(thief_target)
	var spawner := main.get("spawner") as Node
	for offset: float in [3.0, 5.0, 7.0]:
		spawner.call("spawn_at", player.global_position + Vector3(offset, 0, -offset))
	for child in spawner.get_children():
		if child.is_in_group("garbage"):
			child.call("claim", thief_target)
	player.set("vacuum_radius", 300.0)
	player.set("vacuum_cone_dot", -1.0)
	_check(player.call("vacuum_target") != null, "la aspiradora le roba la basura a un voluntario")
	for child in spawner.get_children():
		if child.is_in_group("garbage"):
			child.call("release", thief_target)
	# Modo construir: entra, bloquea la aspiradora y se cancela.
	var controller := main.get("build_controller") as Node
	main.call("_on_build_requested", "purifier")
	_check(bool(controller.get("active")) and bool(player.get("build_mode")), "Construir abre el modo construir")
	controller.call("cancel")
	_check(not bool(controller.get("active")) and not bool(player.get("build_mode")), "cancelar vuelve al juego normal")
	main.call("_on_build_requested", "purifier")
	var trunk_shape: CollisionShape3D = null
	for child in obstacles.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is CylinderShape3D:
			trunk_shape = child
			break
	await physics_frame
	await physics_frame
	_check(trunk_shape != null and bool(controller.call("is_blocked", Vector2(trunk_shape.global_position.x, trunk_shape.global_position.z))), "sobre un tronco se ve en rojo")
	_check(not bool(controller.call("is_blocked", Vector2(0, -44))), "en la orilla despejada no hay obstáculo")
	controller.call("cancel")
	var money_before := float(game_state.get("money"))
	main.call("_on_building_placed", "purifier", Vector2(0, -44), 0.0)
	_check(int(game_state.call("building_count", "purifier")) == 1, "colocar la construye")
	_check(float(game_state.get("money")) < money_before, "y se cobra")
	var buildings_root := main.get("buildings_root") as Node
	_check(buildings_root.get_child_count() == 1, "aparece en el mapa")
	var building := buildings_root.get_child(0) as Node3D
	main.call("_upgrade_building", 0)
	_check(int(building.get("level")) == 2 and int(((game_state.get("buildings") as Array)[0] as Dictionary).get("level", 0)) == 2, "se mejora desde la lista")
	var near_trash := spawner.call("spawn_at", building.global_position + Vector3(3, 0, 0)) as Node3D
	_check(near_trash != null, "aparece un residuo junto a la depuradora")
	var absorbed_before := int(game_state.call("stat_counter", "purifier_collected"))
	main.call("_on_building_collect", building)
	await create_timer(1.2).timeout
	_check(int(game_state.call("stat_counter", "purifier_collected")) > absorbed_before, "la depuradora junta sola los residuos cercanos")
	var rows: Array = main.call("_building_rows")
	_check(rows.size() == 7, "la lista muestra la depuradora #1 y la sección de la cesta de frutas")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_crosshair_flashlight_walls() -> void:
	_begin("Mira, linterna y paredes del borde")
	var game_state := _autoload("GameState")
	game_state.call("reset_to_defaults")
	game_state.set("tutorial_done", true)
	(game_state.get("talents") as Dictionary)["linterna"] = 3
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var player := main.get("player") as Node3D
	var hud := main.get("hud") as Node
	var crosshair := hud.get("crosshair") as Control
	_check(crosshair != null, "el HUD tiene la mira")
	# Un residuo justo en el centro de la mira, a 2 m.
	var camera := player.get("game_camera") as Camera3D
	var spawner := main.get("spawner") as Node
	var trash := spawner.call("spawn_at", player.global_position + Vector3(0, 0, -3)) as Node3D
	trash.global_position = camera.global_position - camera.global_basis.z * 2.0
	await physics_frame
	await physics_frame
	_check(int(player.call("update_aim_state")) == 1, "apuntando a un residuo la mira lo marca")
	_check(player.call("aimed_trash") == trash, "y es el residuo que se recoge con clic")
	crosshair.call("set_state", 1, false)
	_check((crosshair.call("target_color") as Color).g > 0.9, "la mira se pone verde")
	trash.global_position += Vector3(40, 0, 0)
	await physics_frame
	await physics_frame
	_check(int(player.call("update_aim_state")) != 1, "sin residuo en la mira vuelve al estado normal")
	# Linterna: talento en rango 3.
	var light := player.get("flashlight") as SpotLight3D
	_check(light != null and int(player.get("flashlight_level")) == 3, "con el talento el jugador tiene linterna")
	var expected_range := 16.0 + 2.0 * 5.0
	_check(light != null and _near(light.spot_range, expected_range, 0.01), "cada rango alarga el haz (%.0f m)" % expected_range)
	player.call("set_night", true)
	_check(bool(player.call("is_flashlight_on")), "de noche se prende sola")
	player.set("flashlight_wanted", false)
	_check(not bool(player.call("is_flashlight_on")), "L la apaga")
	player.call("set_night", false)
	player.set("flashlight_wanted", true)
	_check(not bool(player.call("is_flashlight_on")), "de día está apagada")
	# Paredes del borde: más altas que cualquier salto.
	var world := main.get("world") as Node
	var walls := world.get_node("EdgeWalls") as Node
	var tall := true
	for shape in walls.get_children():
		var box := (shape as CollisionShape3D).shape as BoxShape3D
		tall = tall and box.size.y >= 20.0 and minf(box.size.x, box.size.z) >= 3.0
	_check(walls.get_child_count() == 4 and tall, "las 4 paredes del borde son altas y gruesas")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_fruits_water_and_extras() -> void:
	_begin("Frutas, reaparición, agua curva y extras de la interfaz")
	var data := _autoload("GameData")
	var game_state := _autoload("GameState")
	var economy := _autoload("Economy")
	var automation := _autoload("AutomationManager")
	var progression := _autoload("ProgressionManager")
	game_state.call("reset_to_defaults")
	var fruits := data.get("fruits") as Array
	_check(fruits.size() == 6, "6 frutas en fruits.json")
	var all_effects := true
	for fruit: Dictionary in fruits:
		all_effects = all_effects and not (fruit.get("effects", []) as Array).is_empty() and not str(fruit.get("effect_text", "")).is_empty()
	_check(all_effects, "cada fruta tiene su efecto y su descripción")
	var basket := data.call("get_building", "fruit_basket") as Dictionary
	_check(str(basket.get("kind", "")) == "basket" and int(basket.get("max_per_biome", 0)) == 1, "la cesta es una construcción única por bioma")
	_check(not bool(progression.call("condition_met", basket.get("unlock", {}))), "sin el talento la cesta está bloqueada")
	(game_state.get("talents") as Dictionary)["cesta_frutas"] = 1
	_check(bool(progression.call("condition_met", basket.get("unlock", {}))), "el talento Cesta de frutas (Semillas) la desbloquea")
	_check(float(economy.call("building_cost", "fruit_basket", 0)) == 0.0, "construirla es gratis")
	# Efecto temporal: el butiá acelera al jugador mientras dura.
	var walk := float(economy.call("current_stat", "walk_speed"))
	(game_state.get("active_boosts") as Dictionary)["butia"] = 30.0
	_check(_near(float(economy.call("current_stat", "walk_speed")), walk * 1.35, 0.001), "comer butiá da +35% de velocidad")
	# Duración mejorable en la tienda.
	_check(_near(float(economy.call("fruit_duration_seconds")), 45.0, 0.01), "sin mejoras una fruta dura 45 s")
	game_state.call("set_upgrade_level", "fruit_duration", 2)
	_check(float(economy.call("fruit_duration_seconds")) > 100.0, "Frutas maduras alarga la duración")
	game_state.call("set_upgrade_level", "fruit_duration", 10)
	var cycle := float(economy.call("current_stat", "day_duration")) + float(economy.call("current_stat", "night_duration"))
	_check(_near(float(economy.call("fruit_duration_seconds")), 2.0 * cycle, 0.5), "al máximo dura 2 días completos (%.0f s)" % (2.0 * cycle))
	game_state.call("set_upgrade_level", "day", 3)
	var longer := float(economy.call("current_stat", "day_duration")) + float(economy.call("current_stat", "night_duration"))
	_check(_near(float(economy.call("fruit_duration_seconds")), 2.0 * longer, 0.5), "con días más largos sigue durando 2 días")
	_check(str(economy.call("format_upgrade_value", "fruit_duration", 2.0)).contains("2.0 días"), "la tienda muestra los 2 días al máximo")
	game_state.call("set_upgrade_level", "day", 0)
	game_state.call("set_upgrade_level", "fruit_duration", 2)
	# El efecto activo se guarda (formato v7).
	game_state.call("save_game")
	game_state.call("reset_to_defaults")
	_check((game_state.get("active_boosts") as Dictionary).is_empty(), "reiniciar borra los efectos")
	game_state.call("load_game")
	_check(_near(float((game_state.get("active_boosts") as Dictionary).get("butia", 0.0)), 30.0, 0.001), "los efectos activos se guardan y se cargan")
	var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE))
	_check(saved is Dictionary and (saved as Dictionary).has("boosts"), "el guardado v7 incluye los efectos activos")
	game_state.call("reset_to_defaults")
	# Reaparición más rápida con la mejora Red de avisos.
	var slow := float(automation.call("respawn_interval", 50))
	game_state.call("set_upgrade_level", "respawn", 5)
	var fast := float(automation.call("respawn_interval", 50))
	_check(fast < slow * 0.8, "Red de avisos acorta la espera de reaparición (%.1f s → %.1f s)" % [slow, fast])
	var vacuum := data.call("get_purchasable", "vacuum") as Dictionary
	_check(float(vacuum.get("base_cost", 0.0)) >= 1500.0, "la aspiradora cuesta más ($1500)")
	game_state.call("reset_to_defaults")
	# Agua con orillas curvas: muchos puntos y sin tramos rectos largos.
	var areas := data.call("water_areas") as Array
	_check(not areas.is_empty(), "el bioma tiene cuerpos de agua")
	var curved := true
	var inside := true
	for index in range(areas.size()):
		var polygon := data.call("water_polygon", index) as PackedVector2Array
		curved = curved and polygon.size() >= 40
		var longest := 0.0
		for i in range(polygon.size()):
			longest = maxf(longest, polygon[i].distance_to(polygon[(i + 1) % polygon.size()]))
		curved = curved and longest < 8.0
		var centroid := Vector2.ZERO
		for point in polygon:
			centroid += point
		centroid /= float(polygon.size())
		var projected := data.call("water_project_inside", index, centroid + Vector2(500, 500), 0.6) as Vector2
		inside = inside and Geometry2D.is_point_in_polygon(projected, polygon)
	_check(curved, "las orillas son curvas (≥40 puntos, sin tramos rectos largos)")
	_check(inside, "un residuo que deriva fuera vuelve dentro del agua")


func _test_fruit_basket_in_scene() -> void:
	_begin("Cesta de frutas, progreso de logros y ocultar mejoras al máximo")
	var game_state := _autoload("GameState")
	game_state.call("reset_to_defaults")
	game_state.set("tutorial_done", true)
	(game_state.get("talents") as Dictionary)["cesta_frutas"] = 1
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await physics_frame
	var controller := main.get("build_controller") as Node
	var spot := Vector2.INF
	for x in range(-40, 41, 4):
		for z in range(-40, 41, 4):
			var candidate := Vector2(x, z)
			if str(main.call("_building_placement_error", "fruit_basket", candidate)).is_empty() and not bool(controller.call("is_blocked", candidate)):
				spot = candidate
				break
		if spot != Vector2.INF:
			break
	_check(spot != Vector2.INF, "hay lugar libre para la cesta")
	if spot == Vector2.INF:
		main.queue_free()
		await process_frame
		_cleanup()
		return
	main.call("_on_building_placed", "fruit_basket", spot, 0.0)
	_check(int(game_state.call("building_count", "fruit_basket")) == 1, "la cesta se construye")
	var buildings := game_state.get("buildings") as Array
	var entry := buildings[0] as Dictionary
	_check((entry.get("fruits", []) as Array).size() == 3, "trae 3 frutas")
	var buildings_root := main.get("buildings_root") as Node
	var actor := buildings_root.get_child(0) as Node3D
	_check(str(actor.get("kind")) == "basket" and not bool(actor.get("collects")), "la cesta no junta residuos")
	var player := main.get("player") as Node3D
	player.global_position = Vector3(spot.x + 1.5, player.global_position.y, spot.y)
	var hud := main.get("hud") as Node
	main.call("_on_interact_requested")
	_check(bool(hud.call("is_fruit_choice_open")), "E junto a la cesta abre la elección de fruta")
	var chosen := str((entry.get("fruits", []) as Array)[0])
	hud.call("_on_fruit_pressed", 0)
	_check(not bool(hud.call("is_fruit_choice_open")), "elegir cierra el panel")
	_check((entry.get("fruits", []) as Array).is_empty(), "una fruta por día: al elegir, la cesta queda vacía")
	var boosts := game_state.get("active_boosts") as Dictionary
	_check(boosts.has(chosen) and _near(float(boosts[chosen]), 45.0, 0.01), "su efecto queda activo 45 s")
	main.call("_on_interact_requested")
	_check(not bool(hud.call("is_fruit_choice_open")), "el mismo día no se puede elegir otra")
	main.call("_tick_fruits", 46.0)
	_check(boosts.is_empty(), "el efecto se termina")
	_check((entry.get("fruits", []) as Array).is_empty(), "sin amanecer no vuelven las frutas")
	game_state.set("is_day", true)
	main.call("_on_phase_changed", true)
	_check((entry.get("fruits", []) as Array).size() == 3, "al amanecer la cesta vuelve a tener 3 frutas")
	# Con Frutas maduras al máximo los efectos de dos días se juntan.
	game_state.call("set_upgrade_level", "fruit_duration", 10)
	var first := str((entry.get("fruits", []) as Array)[0])
	main.call("_on_interact_requested")
	hud.call("_on_fruit_pressed", 0)
	main.call("_tick_fruits", 300.0)
	_check(boosts.has(first), "un día después la primera fruta sigue activa")
	main.call("_on_phase_changed", true)
	var fruits_now := entry.get("fruits", []) as Array
	var other_slot := -1
	for slot in range(fruits_now.size()):
		if str(fruits_now[slot]) != first:
			other_slot = slot
			break
	main.call("_on_interact_requested")
	hud.call("_on_fruit_pressed", other_slot)
	_check(boosts.size() == 2, "y se combina con la fruta del día siguiente")
	main.call("_tick_fruits", 301.0)
	_check(boosts.size() == 1 and not boosts.has(first), "a los 2 días se termina la primera")
	game_state.call("set_upgrade_level", "fruit_duration", 0)
	boosts.clear()
	main.call("_apply_upgrades")
	# Progreso de los logros.
	var rows := main.call("_achievement_rows") as Array
	var with_progress := 0
	for row: Dictionary in rows:
		if row.has("ratio") and not str(row.get("progress_text", "")).is_empty():
			with_progress += 1
	_check(with_progress == rows.size() and not rows.is_empty(), "cada logro muestra cuánto falta")
	# Ocultar las mejoras al máximo.
	game_state.call("set_upgrade_level", "vacuum", 1)
	var toggle := hud.get("hide_maxed_toggle") as CheckBox
	toggle.button_pressed = true
	main.call("_refresh_upgrades")
	var vacuum_button := (hud.get("upgrade_buttons") as Dictionary).get("vacuum") as Button
	_check(vacuum_button != null and not vacuum_button.visible, "con la opción activa la aspiradora al máximo se oculta")
	toggle.button_pressed = false
	_check(vacuum_button != null and vacuum_button.visible, "y vuelve a verse al desmarcarla")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_battery_night_trees_ui() -> void:
	_begin("Batería solar, noche oscura, árboles nativos, combo y paneles")
	var game_state := _autoload("GameState")
	var economy := _autoload("Economy")
	game_state.call("reset_to_defaults")
	game_state.set("tutorial_done", true)
	game_state.call("set_upgrade_level", "vacuum", 1)
	(game_state.get("talents") as Dictionary)["linterna"] = 5
	# Combo mejorable.
	var window := float(economy.call("current_stat", "combo_window"))
	game_state.call("set_upgrade_level", "combo_window", 2)
	_check(_near(float(economy.call("current_stat", "combo_window")), window + 1.0, 0.001), "Ritmo de combo alarga la ventana (+0.5 s por nivel)")
	game_state.call("set_upgrade_level", "combo_window", 0)
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var player := main.get("player") as Node3D
	var hud := main.get("hud") as Node
	var world := main.get("world") as Node
	# Batería: se gasta aspirando, se agota y vuelve a andar con un poco de sol.
	var capacity := float(player.get("battery_capacity"))
	_check(capacity >= 20.0, "la aspiradora tiene batería (%.0f s)" % capacity)
	player.set("solar_factor", 1.0)
	player.set("vacuum_active", true)
	player.call("_update_battery", capacity * 3.0)
	_check(bool(player.get("battery_depleted")) and float(player.get("battery")) == 0.0, "aspirar sin parar la agota")
	player.set("vacuum_active", false)
	player.call("_update_battery", 1.0)
	_check(bool(player.get("battery_depleted")), "recién agotada no arranca enseguida")
	player.call("_update_battery", capacity * 0.2 / float(player.get("battery_recharge")) + 0.5)
	_check(not bool(player.get("battery_depleted")), "con el sol se recarga y vuelve a andar")
	var day_charge := float(player.get("battery"))
	player.set("solar_factor", 0.15)
	player.call("_update_battery", 10.0)
	_check(float(player.get("battery")) - day_charge < 10.0 * float(player.get("battery_recharge")) * 0.2, "de noche recarga mucho más lento")
	game_state.call("set_upgrade_level", "vacuum_battery", 2)
	game_state.call("set_upgrade_level", "vacuum_recharge", 2)
	main.call("_apply_upgrades")
	_check(_near(float(player.get("battery_capacity")), capacity + 20.0, 0.01), "Batería ampliada suma 10 s por nivel")
	_check(_near(float(player.get("battery_recharge")), float(economy.call("current_stat", "vacuum_recharge")), 0.001) and float(player.get("battery_recharge")) > 0.45, "Paneles solares recargan más rápido")
	# Noche oscura con transición.
	_check(_near(float(world.call("night_amount", true, 0.5)), 0.0) and _near(float(world.call("night_amount", true, 1.0)), 1.0), "anochece al final del día")
	_check(_near(float(world.call("night_amount", false, 0.5)), 1.0) and _near(float(world.call("night_amount", false, 1.0)), 0.0), "amanece al final de la noche")
	world.call("update_lighting", false, 0.5)
	var sun := world.get("sun") as DirectionalLight3D
	var environment := (world.get("world_environment") as WorldEnvironment).environment
	_check(sun.light_energy < 0.06 and environment.ambient_light_energy < 0.1, "de noche casi no hay luz: hace falta la linterna")
	world.call("update_lighting", true, 0.3)
	_check(sun.light_energy > 0.8, "de día vuelve la luz")
	# Árboles plantados con la forma del árbol nativo del bioma.
	var palm := world.call("create_tree", Vector3.ZERO, "palms") as Node3D
	var ceibo := world.call("create_tree", Vector3.ZERO, "reeds") as Node3D
	var broadleaf := world.call("create_tree", Vector3.ZERO, "broadleaf") as Node3D
	_check(palm.get_child_count() == 9, "en la costa se planta un butiá (tronco y 8 hojas)")
	_check(ceibo.get_child_count() > broadleaf.get_child_count(), "en el bañado se planta un ceibo con flores")
	for tree: Node3D in [palm, ceibo, broadleaf]:
		tree.free()
	var planted := world.call("add_planted_tree", Vector2(9, 9), 0.0) as Node3D
	_check(str(planted.get_meta("style", "")) == "broadleaf", "en el bosque se planta el árbol del bosque")
	# Panel de talentos: el mouse no se recaptura y Esc lo cierra.
	hud.call("toggle_panel", "talents")
	main.call("_refresh_panel", "talents")
	_check(bool(hud.call("any_panel_open")) and bool((player.get("cursor_lock_check") as Callable).call()), "con un panel abierto el clic no recaptura el mouse")
	var golden := false
	for child in (hud.get("talents_list") as Node).get_children():
		var button := child as Button
		if button != null and button.text.begins_with("★"):
			var style := button.get_theme_stylebox("normal") as StyleBoxFlat
			golden = style != null and style.bg_color.r > 0.6 and style.bg_color.b < 0.3
	_check(golden, "un talento al máximo tiene fondo dorado")
	var escape := InputEventAction.new()
	escape.action = "pause"
	escape.pressed = true
	hud.call("_input", escape)
	_check(not bool(hud.call("is_panel_open", "talents")), "Esc cierra el panel de talentos")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()


func _test_vacuum_looks_crosshair_dev() -> void:
	_begin("Aspecto de la aspiradora, mira, desarrollador, avisos y renacer")
	var data := _autoload("GameData")
	var game_state := _autoload("GameState")
	var settings := _autoload("Settings")
	# Tramos de aspecto: cada 3 niveles de alcance y cada 4 de fuerza, hasta el máximo.
	for part_id: String in ["vacuum_range", "vacuum_power"]:
		var part := data.call("vacuum_look_part", part_id) as Dictionary
		var tiers := part.get("tiers", []) as Array
		var max_level := int((data.call("get_purchasable", part_id) as Dictionary).get("max_level", 0))
		_check(tiers.size() >= 5, "%s tiene al menos 5 aspectos" % part_id)
		_check(int((tiers[tiers.size() - 1] as Dictionary).get("level", 0)) == max_level, "%s estrena su último aspecto al nivel máximo" % part_id)
	_check(str((data.call("vacuum_look", "tube", 0) as Dictionary).get("name", "")) == "Manguera de jardín", "tubo inicial: manguera")
	_check(str((data.call("vacuum_look", "tube", 7) as Dictionary).get("name", "")) == "Tubo telescópico", "nivel 7 de alcance: tubo telescópico")
	_check(int((data.call("vacuum_look_next", "tube", 7) as Dictionary).get("level", 0)) == 9, "el próximo tubo llega en el nivel 9")
	_check((data.call("vacuum_look_next", "nozzle", 20) as Dictionary).is_empty(), "al máximo no hay boquilla siguiente")
	var model_script := load("res://scripts/fx/vacuum_model.gd") as GDScript
	var basic := model_script.new() as Node3D
	basic.call("build", data.call("vacuum_look", "tube", 0), data.call("vacuum_look", "nozzle", 0))
	var top := model_script.new() as Node3D
	top.call("build", data.call("vacuum_look", "tube", 15), data.call("vacuum_look", "nozzle", 20))
	_check(int(top.call("part_count")) > int(basic.call("part_count")) + 6, "la aspiradora al máximo tiene muchas más piezas (%d vs %d)" % [int(top.call("part_count")), int(basic.call("part_count"))])
	_check(bool(top.call("has_fan")) and not bool(basic.call("has_fan")), "la boquilla turbo en adelante tiene ventilador")
	basic.free()
	top.free()
	# Mira: opciones limitadas y aplicadas.
	var original_path := str(settings.get("settings_path"))
	settings.set("settings_path", "user://test_settings.cfg")
	settings.call("set_value", "crosshair_size", 9.0)
	_check(_near(float(settings.call("get_float", "crosshair_size")), 2.5), "el tamaño de mira se limita a ×2.5")
	settings.call("set_value", "crosshair_style", 99)
	_check(int(settings.call("get_value", "crosshair_style")) == (settings.get("defaults") as Dictionary).get("crosshair_styles", []).size() - 1, "estilo de mira limitado a los que existen")
	settings.call("set_value", "crosshair_color", 2)
	var crosshair := (load("res://scripts/ui/crosshair.gd") as GDScript).new() as Control
	crosshair.call("configure", 2, 1.8, settings.call("crosshair_color"), 0.5)
	_check(int(crosshair.get("style")) == 2 and _near(float(crosshair.get("scale_factor")), 1.8), "la mira toma estilo y tamaño")
	_check((crosshair.call("target_color") as Color).b > 0.9, "sin objetivo usa el color elegido (celeste)")
	crosshair.set("aim", 1)
	_check((crosshair.call("target_color") as Color).g > 0.9 and (crosshair.call("target_color") as Color).r < 0.6, "apuntando a un residuo sigue poniéndose verde")
	crosshair.free()
	settings.call("reset_to_defaults")
	settings.call("save_settings")
	settings.set("settings_path", original_path)
	settings.call("load_settings")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://test_settings.cfg"))
	# Bolsa con más niveles.
	_check(int((data.call("get_purchasable", "capacity") as Dictionary).get("max_level", 0)) == 40, "la bolsa tiene 40 niveles")
	# En escena: aspecto aplicado, panel de desarrollador, sin avisos de compra, renacer.
	game_state.call("reset_to_defaults")
	game_state.set("tutorial_done", true)
	game_state.call("set_upgrade_level", "vacuum", 1)
	game_state.call("set_upgrade_level", "vacuum_range", 6)
	game_state.call("set_upgrade_level", "vacuum_power", 12)
	game_state.call("save_game")
	var main := (load(MAIN_SCENE) as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	var player := main.get("player") as Node3D
	var hud := main.get("hud") as Node
	_check(str((player.get("vacuum_tube_look") as Dictionary).get("name", "")) == "Tubo telescópico", "el jugador lleva el tubo de su nivel")
	_check(str((player.get("vacuum_nozzle_look") as Dictionary).get("name", "")) == "Boquilla turbo", "y la boquilla de su nivel")
	var model := player.find_child("Model", true, false)
	_check(model != null and bool(model.call("has_fan")), "la aspiradora se ve en la mano con su boquilla")
	var rows := main.call("_upgrade_rows") as Array
	var look_text := ""
	for row: Dictionary in rows:
		if str(row.get("id", "")) == "vacuum_range":
			look_text = str(row.get("look_text", ""))
	_check(look_text.contains("Tubo telescópico") and look_text.contains("Nv. 9"), "la tienda muestra el tubo actual y en qué nivel cambia")
	# Desarrollador: dinero sin estadísticas y Semillas.
	var lifetime := float(game_state.get("lifetime_money"))
	var money := float(game_state.get("money"))
	main.call("_on_dev_action", "money", 100000.0)
	_check(_near(float(game_state.get("money")), money + 100000.0) and _near(float(game_state.get("lifetime_money")), lifetime), "dar dinero no cuenta como ganado")
	main.call("_on_dev_action", "seeds", 10.0)
	_check(int(game_state.get("seeds")) == 10, "dar Semillas")
	_check((load("res://scripts/ui/pause_menu.gd") as GDScript).call("dev_tools_enabled") == OS.is_debug_build(), "el panel solo existe en versiones de depuración")
	# Sin aviso arriba al comprar.
	var message_label := hud.get("message_label") as Label
	var level_before := int(game_state.call("upgrade_level", "speed"))
	main.call("_buy_upgrade", "speed")
	var shown := message_label.text + " ".join(PackedStringArray(hud.get("_message_queue") as Array))
	_check(int(game_state.call("upgrade_level", "speed")) == level_before + 1, "se compró la mejora")
	_check(not shown.contains("Mejora adquirida") and not shown.contains("Velocidad (Nv."), "comprar una mejora no muestra aviso arriba")
	# Renacer: la confirmación aparece debajo del bioma elegido.
	hud.call("set_rebirth_info", {"can": true, "percent": 100, "seeds_preview": 3, "current_biome": "temperate_forest",
		"biomes": [{"id": "temperate_forest", "name": "Bosque", "unlocked": true}, {"id": "wetland", "name": "Bañado", "unlocked": true}]})
	var list := hud.get("rebirth_list") as VBoxContainer
	var target: Button = null
	for child in list.get_children():
		if child is Button and (child as Button).text.begins_with("Bañado"):
			target = child as Button
	_check(target != null, "hay botón para el Bañado")
	if target != null:
		target.emit_signal("pressed")
		var confirm := list.get_node_or_null("RebirthConfirm")
		_check(confirm != null and confirm.get_index() == target.get_index() + 1, "la confirmación queda justo debajo del bioma")
	main.queue_free()
	await process_frame
	await process_frame
	_cleanup()
