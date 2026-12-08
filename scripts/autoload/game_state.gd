extends Node
## Autoload GameState: estado de la partida y guardado versionado en JSON.
## Versiones: 1 = antiguo user://trush_save.cfg · 2 = JSON (Fase 1) ·
## 3 = residuos que reaparecen, automatización, compost y árboles plantados ·
## 4 = Renacer (Semillas, talentos), biomas, fotos del bestiario, estadísticas, misiones y tutorial ·
## 5 = jefes de basura, especies nuevas del ciclo y veces que se restauró cada bioma (Semillas por logros).

signal money_changed(amount: float)
signal game_saved
signal game_loaded

const SAVE_VERSION: int = 7
const DEFAULT_SAVE_PATH := "user://trush_save.json"
const DEFAULT_LEGACY_SAVE_PATH := "user://trush_save.cfg"
## Los residuos que reaparecen usan ids desde aquí para no chocar con los iniciales.
const DYNAMIC_TRASH_ID_START: int = 1_000_000

var save_path: String = DEFAULT_SAVE_PATH
var legacy_save_path: String = DEFAULT_LEGACY_SAVE_PATH
## Solo la escena de juego lo activa: evita que tests o el editor escriban guardados.
var autosave_enabled: bool = false

var money: float = 0.0
var lifetime_money: float = 0.0
var prestige_count: int = 0
## Niveles de mejoras y de automatización (ids de upgrades.json y automation.json).
var upgrades: Dictionary = {}
var species_unlocked: Array[String] = []
var unlocked_zones: Array[String] = []
var achievements: Array[String] = []
## Residuos iniciales (deterministas) ya recogidos en este ciclo.
var collected_trash_indices: Array[int] = []
## Residuos que reaparecieron y siguen en el mundo: {id, type, x, z, rare}.
var dynamic_trash: Array[Dictionary] = []
var next_dynamic_id: int = DYNAMIC_TRASH_ID_START
## Residuos recogidos en este ciclo (jugador + automatización): mide la restauración.
var cycle_trash_collected: int = 0
var bag_count: int = 0
var bag_reward_total: float = 0.0
var compost_stock: float = 0.0
var planted_trees: Array[Vector2] = []
## Construcciones del ciclo: {"id", "x", "z", "rot", "level"} (se pierden al renacer).
var buildings: Array[Dictionary] = []
## Frutas comidas con efecto activo: id de fruta → segundos que le quedan.
var active_boosts: Dictionary = {}
var lifetime_trash: int = 0
var is_day: bool = true
var phase_time: float = 0.0
## Renacer del bioma: moneda permanente y talentos comprados (id → rango).
var seeds: int = 0
var seeds_lifetime: int = 0
var talents: Dictionary = {}
## Dinero ganado en el ciclo actual (estadística; las Semillas ya no salen de aquí).
var cycle_money_earned: float = 0.0
## Especies fotografiadas por primera vez en este ciclo: dan Semillas al renacer.
var cycle_new_photos: int = 0
## Veces que se restauró cada bioma (id → cantidad): restaurar uno repetido da menos Semillas.
var biome_restore_counts: Dictionary = {}
## Jefes de basura del ciclo: id → {"health": float, "defeated": bool, "x": float, "z": float}.
var boss_state: Dictionary = {}
## Se derrotó al jefe del bioma y a todos sus fragmentos: la restauración puede llegar al 100%.
var boss_cleared: bool = false
var current_biome: String = GameData.DEFAULT_BIOME_ID
var biomes_unlocked: Array[String] = []
var biomes_restored: Array[String] = []
## Especies con ficha completa (fotografiadas con F): dan su bonus permanente.
var species_photographed: Array[String] = []
## Contadores que usan logros y misiones (photos_taken, deposits, max_combo…).
var stats: Dictionary = {}
var mission_index: int = 0
var tutorial_step: int = 0
var tutorial_done: bool = false
var play_time_seconds: float = 0.0
var last_saved_unix: int = 0
var loaded_from_legacy: bool = false

var _autosave_timer: float = 0.0


func _ready() -> void:
	reset_to_defaults()


func _process(delta: float) -> void:
	if not autosave_enabled:
		return
	play_time_seconds += delta
	_autosave_timer += delta
	if _autosave_timer >= float(GameData.balance("save.autosave_interval", 30.0)):
		_autosave_timer = 0.0
		save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and autosave_enabled:
		save_game()


# --- Estado --------------------------------------------------------------

func reset_to_defaults() -> void:
	money = 0.0
	lifetime_money = 0.0
	prestige_count = 0
	upgrades = {}
	for purchasable in GameData.purchasables:
		upgrades[str(purchasable.get("id", ""))] = 0
	species_unlocked.clear()
	unlocked_zones.clear()
	achievements.clear()
	collected_trash_indices.clear()
	dynamic_trash.clear()
	next_dynamic_id = DYNAMIC_TRASH_ID_START
	cycle_trash_collected = 0
	bag_count = 0
	bag_reward_total = 0.0
	compost_stock = 0.0
	planted_trees.clear()
	buildings.clear()
	active_boosts = {}
	lifetime_trash = 0
	is_day = true
	phase_time = 0.0
	seeds = 0
	seeds_lifetime = 0
	talents = {}
	cycle_money_earned = 0.0
	cycle_new_photos = 0
	biome_restore_counts = {}
	boss_state = {}
	boss_cleared = false
	set_current_biome(GameData.DEFAULT_BIOME_ID)
	biomes_unlocked.clear()
	biomes_unlocked.append(GameData.DEFAULT_BIOME_ID)
	biomes_restored.clear()
	species_photographed.clear()
	stats = {}
	mission_index = 0
	tutorial_step = 0
	tutorial_done = false
	play_time_seconds = 0.0
	last_saved_unix = 0
	loaded_from_legacy = false
	_autosave_timer = 0.0


func add_money(amount: float) -> void:
	if amount <= 0.0:
		return
	money += amount
	lifetime_money += amount
	cycle_money_earned += amount
	money_changed.emit(money)


func spend_money(amount: float) -> bool:
	if amount < 0.0 or money < amount:
		return false
	money -= amount
	money_changed.emit(money)
	return true


func upgrade_level(upgrade_id: String) -> int:
	return int(upgrades.get(upgrade_id, 0))


func set_upgrade_level(upgrade_id: String, level: int) -> void:
	upgrades[upgrade_id] = maxi(0, level)


func set_current_biome(biome_id: String) -> void:
	GameData.set_biome(biome_id)
	current_biome = GameData.current_biome_id()


func talent_rank(talent_id: String) -> int:
	return int(talents.get(talent_id, 0))


func talent_ranks_total() -> int:
	var total := 0
	for rank: Variant in talents.values():
		total += int(rank)
	return total


func stat_counter(stat_name: String) -> int:
	return int(stats.get(stat_name, 0))


func increment_stat(stat_name: String, amount: int = 1) -> void:
	stats[stat_name] = stat_counter(stat_name) + amount


## Guarda el máximo histórico (por ejemplo, el combo más largo).
func record_max(stat_name: String, value: int) -> void:
	if value > stat_counter(stat_name):
		stats[stat_name] = value


func is_trash_collected(index: int) -> bool:
	return collected_trash_indices.has(index)


func mark_trash_collected(index: int) -> void:
	if index >= 0 and index < DYNAMIC_TRASH_ID_START and not collected_trash_indices.has(index):
		collected_trash_indices.append(index)


## Registra que alguien (jugador o automatización) recogió un residuo.
func register_collection(spawn_index: int) -> void:
	if spawn_index >= DYNAMIC_TRASH_ID_START:
		remove_dynamic_trash(spawn_index)
	else:
		mark_trash_collected(spawn_index)
	cycle_trash_collected += 1
	lifetime_trash += 1


func add_dynamic_trash(waste_id: String, position: Vector3, rare: bool) -> int:
	var trash_id := next_dynamic_id
	next_dynamic_id += 1
	dynamic_trash.append({"id": trash_id, "type": waste_id, "x": position.x, "z": position.z, "rare": rare})
	return trash_id


func remove_dynamic_trash(trash_id: int) -> void:
	for i in range(dynamic_trash.size()):
		if int(dynamic_trash[i].get("id", -1)) == trash_id:
			dynamic_trash.remove_at(i)
			return


## Agrega una construcción y devuelve su índice. El nivel queda entre 1 y el máximo del JSON.
func add_building(building_id: String, location: Vector2, rotation_y: float, level: int = 1) -> int:
	var max_level := maxi(1, int(GameData.get_building(building_id).get("max_level", 1)))
	buildings.append({"id": building_id, "x": location.x, "z": location.y, "rot": rotation_y, "level": clampi(level, 1, max_level)})
	return buildings.size() - 1


func building_count(building_id: String) -> int:
	var count := 0
	for entry in buildings:
		if str(entry.get("id", "")) == building_id:
			count += 1
	return count


func add_compost(units: float) -> void:
	var cap := float(GameData.get_automation("compost").get("processor", {}).get("stock_cap", 0.0))
	compost_stock = clampf(compost_stock + units, 0.0, cap)


## Nuevo ciclo (Renacer): el bioma vuelve a ensuciarse y se reinicia lo "normal".
## Se conservan Semillas, talentos, bestiario, fotos, logros, biomas y estadísticas.
func start_new_cycle(starting_money: float, starting_upgrades: Dictionary) -> void:
	money = maxf(0.0, starting_money)
	cycle_money_earned = 0.0
	cycle_new_photos = 0
	boss_state = {}
	boss_cleared = false
	for purchasable_id: Variant in upgrades.keys():
		upgrades[purchasable_id] = maxi(0, int(starting_upgrades.get(purchasable_id, 0)))
	collected_trash_indices.clear()
	dynamic_trash.clear()
	next_dynamic_id = DYNAMIC_TRASH_ID_START
	cycle_trash_collected = 0
	unlocked_zones.clear()
	bag_count = 0
	bag_reward_total = 0.0
	compost_stock = 0.0
	planted_trees.clear()
	buildings.clear()
	active_boosts = {}
	is_day = true
	phase_time = 0.0
	money_changed.emit(money)


# --- Serialización -------------------------------------------------------

func to_dict() -> Dictionary:
	var trees: Array = []
	for tree in planted_trees:
		trees.append([tree.x, tree.y])
	return {
		"save_version": SAVE_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"economy": {"money": money, "lifetime_money": lifetime_money},
		"progress": {
			"prestige_count": prestige_count,
			"species_unlocked": Array(species_unlocked),
			"unlocked_zones": Array(unlocked_zones),
			"achievements": Array(achievements),
			"species_photographed": Array(species_photographed),
		},
		"rebirth": {
			"seeds": seeds,
			"seeds_lifetime": seeds_lifetime,
			"talents": talents.duplicate(),
			"cycle_money_earned": cycle_money_earned,
			"cycle_new_photos": cycle_new_photos,
			"restore_counts": biome_restore_counts.duplicate(),
		},
		"bosses": {"state": boss_state.duplicate(true), "cleared": boss_cleared},
		"biomes": {"current": current_biome, "unlocked": Array(biomes_unlocked), "restored": Array(biomes_restored)},
		"onboarding": {"mission_index": mission_index, "tutorial_step": tutorial_step, "tutorial_done": tutorial_done},
		"upgrades": upgrades.duplicate(),
		"bag": {"count": bag_count, "reward_total": bag_reward_total},
		"world": {
			"collected_trash_indices": Array(collected_trash_indices),
			"dynamic_trash": Array(dynamic_trash).duplicate(true),
			"next_dynamic_id": next_dynamic_id,
			"cycle_trash_collected": cycle_trash_collected,
			"planted_trees": trees,
			"buildings": Array(buildings).duplicate(true),
			"is_day": is_day,
			"phase_time": phase_time,
		},
		"automation": {"compost_stock": compost_stock},
		"boosts": active_boosts.duplicate(),
		"stats": {"lifetime_trash": lifetime_trash, "play_time_seconds": play_time_seconds, "counters": stats.duplicate()},
	}


func from_dict(data: Dictionary) -> void:
	reset_to_defaults()
	# El bioma va primero: define el objetivo de restauración y las especies.
	var biome_data: Dictionary = data.get("biomes", {})
	set_current_biome(str(biome_data.get("current", GameData.DEFAULT_BIOME_ID)))
	_fill_strings(biomes_unlocked, biome_data.get("unlocked", [GameData.DEFAULT_BIOME_ID]))
	if not biomes_unlocked.has(current_biome):
		biomes_unlocked.append(current_biome)
	_fill_strings(biomes_restored, biome_data.get("restored", []))
	var rebirth: Dictionary = data.get("rebirth", {})
	seeds = maxi(0, int(rebirth.get("seeds", 0)))
	seeds_lifetime = maxi(seeds, int(rebirth.get("seeds_lifetime", seeds)))
	var saved_talents: Dictionary = rebirth.get("talents", {})
	for talent_id: Variant in saved_talents:
		if not GameData.get_talent(str(talent_id)).is_empty():
			talents[str(talent_id)] = clampi(int(saved_talents[talent_id]), 0, (GameData.get_talent(str(talent_id)).get("costs", []) as Array).size())
	var onboarding: Dictionary = data.get("onboarding", {})
	mission_index = maxi(0, int(onboarding.get("mission_index", 0)))
	tutorial_step = maxi(0, int(onboarding.get("tutorial_step", 0)))
	tutorial_done = bool(onboarding.get("tutorial_done", false))
	var economy_data: Dictionary = data.get("economy", {})
	money = maxf(0.0, float(economy_data.get("money", money)))
	lifetime_money = maxf(money, float(economy_data.get("lifetime_money", money)))
	var progress: Dictionary = data.get("progress", {})
	prestige_count = int(progress.get("prestige_count", 0))
	_fill_strings(species_unlocked, progress.get("species_unlocked", []))
	_fill_strings(unlocked_zones, progress.get("unlocked_zones", []))
	_fill_strings(achievements, progress.get("achievements", []))
	_fill_strings(species_photographed, progress.get("species_photographed", []))
	var saved_upgrades: Dictionary = data.get("upgrades", {})
	for upgrade_id: Variant in upgrades.keys():
		upgrades[upgrade_id] = maxi(0, int(saved_upgrades.get(upgrade_id, 0)))
	var bag: Dictionary = data.get("bag", {})
	bag_count = maxi(0, int(bag.get("count", 0)))
	bag_reward_total = maxf(0.0, float(bag.get("reward_total", 0.0)))
	var world: Dictionary = data.get("world", {})
	for index: Variant in world.get("collected_trash_indices", []):
		mark_trash_collected(int(index))
	for entry: Variant in world.get("dynamic_trash", []):
		if entry is Dictionary:
			var item: Dictionary = entry
			dynamic_trash.append({
				"id": int(item.get("id", 0)), "type": str(item.get("type", "")),
				"x": float(item.get("x", 0.0)), "z": float(item.get("z", 0.0)), "rare": bool(item.get("rare", false)),
			})
	next_dynamic_id = maxi(DYNAMIC_TRASH_ID_START, int(world.get("next_dynamic_id", DYNAMIC_TRASH_ID_START)))
	cycle_trash_collected = maxi(0, int(world.get("cycle_trash_collected", collected_trash_indices.size())))
	for tree: Variant in world.get("planted_trees", []):
		if tree is Array and (tree as Array).size() >= 2:
			planted_trees.append(Vector2(float(tree[0]), float(tree[1])))
	for entry: Variant in world.get("buildings", []):
		if entry is Dictionary and not GameData.get_building(str((entry as Dictionary).get("id", ""))).is_empty():
			var item: Dictionary = entry
			var index := add_building(str(item.get("id", "")), Vector2(float(item.get("x", 0.0)), float(item.get("z", 0.0))), float(item.get("rot", 0.0)), int(item.get("level", 1)))
			# Cesta de frutas: qué frutas tiene y cuánto falta para la próxima.
			if item.get("fruits", null) is Array:
				var basket_fruits: Array = []
				for fruit_id: Variant in item["fruits"]:
					if not GameData.get_fruit(str(fruit_id)).is_empty():
						basket_fruits.append(str(fruit_id))
				buildings[index]["fruits"] = basket_fruits
				buildings[index]["regrow"] = maxf(0.0, float(item.get("regrow", 0.0)))
	is_day = bool(world.get("is_day", true))
	phase_time = maxf(0.0, float(world.get("phase_time", 0.0)))
	var automation: Dictionary = data.get("automation", {})
	compost_stock = maxf(0.0, float(automation.get("compost_stock", 0.0)))
	var saved_boosts: Variant = data.get("boosts", {})
	if saved_boosts is Dictionary:
		for fruit_id: Variant in saved_boosts:
			if not GameData.get_fruit(str(fruit_id)).is_empty() and float((saved_boosts as Dictionary)[fruit_id]) > 0.0:
				active_boosts[str(fruit_id)] = float((saved_boosts as Dictionary)[fruit_id])
	var saved_stats: Dictionary = data.get("stats", {})
	lifetime_trash = int(saved_stats.get("lifetime_trash", collected_trash_indices.size()))
	play_time_seconds = float(saved_stats.get("play_time_seconds", 0.0))
	var counters: Dictionary = saved_stats.get("counters", {})
	for counter_name: Variant in counters:
		stats[str(counter_name)] = int(counters[counter_name])
	cycle_money_earned = maxf(0.0, float(rebirth.get("cycle_money_earned", 0.0)))
	cycle_new_photos = maxi(0, int(rebirth.get("cycle_new_photos", 0)))
	var counts: Variant = rebirth.get("restore_counts", {})
	if counts is Dictionary:
		for biome_id: Variant in counts:
			biome_restore_counts[str(biome_id)] = maxi(0, int((counts as Dictionary)[biome_id]))
	var bosses: Dictionary = data.get("bosses", {})
	var saved_bosses: Variant = bosses.get("state", {})
	if saved_bosses is Dictionary:
		for boss_id: Variant in saved_bosses:
			var entry: Variant = (saved_bosses as Dictionary)[boss_id]
			if entry is Dictionary:
				boss_state[str(boss_id)] = {
					"health": maxf(0.0, float((entry as Dictionary).get("health", 0.0))),
					"defeated": bool((entry as Dictionary).get("defeated", false)),
					"x": float((entry as Dictionary).get("x", 0.0)),
					"z": float((entry as Dictionary).get("z", 0.0)),
				}
	boss_cleared = bool(bosses.get("cleared", false))
	last_saved_unix = int(data.get("saved_at_unix", 0))


# --- Guardado ------------------------------------------------------------

func save_game() -> bool:
	var data := to_dict()
	var temp_path := save_path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_error("GameState: no se pudo escribir %s (%s)" % [temp_path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var absolute_target := ProjectSettings.globalize_path(save_path)
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(absolute_target)
	var error := DirAccess.rename_absolute(ProjectSettings.globalize_path(temp_path), absolute_target)
	if error != OK:
		push_error("GameState: no se pudo reemplazar el guardado (%s)" % error_string(error))
		return false
	last_saved_unix = int(data["saved_at_unix"])
	game_saved.emit()
	return true


## Carga el JSON; si no existe, migra el .cfg antiguo. Devuelve false si es partida nueva.
func load_game() -> bool:
	var raw: Variant = null
	if FileAccess.file_exists(save_path):
		raw = GameData.read_json(save_path)
		if not raw is Dictionary:
			# Se aparta el archivo dañado para que el autoguardado no lo pise.
			var corrupt_path := save_path + ".corrupt"
			DirAccess.rename_absolute(ProjectSettings.globalize_path(save_path), ProjectSettings.globalize_path(corrupt_path))
			push_error("GameState: guardado dañado; se movió a %s y se empieza una partida nueva." % corrupt_path)
	elif FileAccess.file_exists(legacy_save_path):
		raw = _read_legacy_cfg()
		loaded_from_legacy = raw is Dictionary
	if not raw is Dictionary:
		reset_to_defaults()
		return false
	var was_legacy := loaded_from_legacy
	from_dict(migrate(raw))
	loaded_from_legacy = was_legacy
	if loaded_from_legacy:
		save_game()
	game_loaded.emit()
	return true


func delete_save() -> void:
	for path in [save_path, save_path + ".tmp"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


# --- Migraciones ---------------------------------------------------------

func migrate(data: Dictionary) -> Dictionary:
	var result := data.duplicate(true)
	if int(result.get("save_version", 1)) < 2:
		result = _migrate_v1_to_v2(result)
	if int(result.get("save_version", 1)) < 3:
		result = _migrate_v2_to_v3(result)
	if int(result.get("save_version", 1)) < 4:
		result = _migrate_v3_to_v4(result)
	if int(result.get("save_version", 1)) < 5:
		result = _migrate_v4_to_v5(result)
	if int(result.get("save_version", 1)) < 6:
		result = _migrate_v5_to_v6(result)
	if int(result.get("save_version", 1)) < 7:
		result = _migrate_v6_to_v7(result)
	if int(result.get("save_version", SAVE_VERSION)) > SAVE_VERSION:
		push_warning("GameState: el guardado es de una versión más nueva del juego.")
	return result


func _read_legacy_cfg() -> Variant:
	var config := ConfigFile.new()
	if config.load(legacy_save_path) != OK:
		return null
	return {
		"save_version": 1,
		"money": config.get_value("economy", "money", 0),
		"prestige": config.get_value("progress", "prestige", 0),
		"collected_trash": config.get_value("progress", "collected_trash", 0),
		"species_unlocked": config.get_value("progress", "species_unlocked", []),
		"unlocked_zones": config.get_value("progress", "unlocked_zones", []),
		"upgrades": config.get_value("upgrades", "levels", {}),
	}


## v1 guardaba nombres de especie y un contador de residuos recogidos.
## El código viejo generaba los residuos desde el índice `collected_trash`, así que
## los índices 0..N-1 son los que el jugador ya había limpiado.
func _migrate_v1_to_v2(old: Dictionary) -> Dictionary:
	var collected := clampi(int(old.get("collected_trash", 0)), 0, int(GameData.biome.get("initial_trash", GameData.biome.get("trash_target", 0))))
	var indices: Array = []
	for index in range(collected):
		indices.append(index)
	var species_ids: Array = []
	for value: Variant in old.get("species_unlocked", []):
		var species_id := _species_id_from_legacy(str(value))
		if not species_id.is_empty() and not species_ids.has(species_id):
			species_ids.append(species_id)
	var old_money := float(old.get("money", 0))
	return {
		"save_version": 2,
		"economy": {"money": old_money, "lifetime_money": old_money},
		"progress": {
			"prestige_count": int(old.get("prestige", 0)),
			"species_unlocked": species_ids,
			"unlocked_zones": old.get("unlocked_zones", []),
			"achievements": [],
		},
		"upgrades": old.get("upgrades", {}),
		"bag": {"count": 0, "reward_total": 0.0},
		"world": {"collected_trash_indices": indices, "is_day": true, "phase_time": 0.0},
		"stats": {"lifetime_trash": collected, "play_time_seconds": 0.0},
	}


## v2 medía la restauración por índices recogidos; v3 usa un contador del ciclo
## (los residuos ahora reaparecen) y agrega residuos dinámicos, compost y árboles.
func _migrate_v2_to_v3(old: Dictionary) -> Dictionary:
	var result := old.duplicate(true)
	var world: Dictionary = result.get("world", {})
	world["cycle_trash_collected"] = (world.get("collected_trash_indices", []) as Array).size()
	world["dynamic_trash"] = []
	world["next_dynamic_id"] = DYNAMIC_TRASH_ID_START
	world["planted_trees"] = []
	result["world"] = world
	result["automation"] = {"compost_stock": 0.0}
	result["save_version"] = 3
	return result


## v4 agrega Renacer, biomas, fotos, contadores, misiones y tutorial. El prestigio viejo
## daba dinero; las partidas existentes siguen en el bosque, sin Semillas, y no repiten el tutorial.
func _migrate_v3_to_v4(old: Dictionary) -> Dictionary:
	var result := old.duplicate(true)
	var progress: Dictionary = result.get("progress", {})
	progress["species_photographed"] = []
	result["progress"] = progress
	var economy_data: Dictionary = result.get("economy", {})
	result["rebirth"] = {"seeds": 0, "seeds_lifetime": 0, "talents": {}, "cycle_money_earned": float(economy_data.get("money", 0.0))}
	result["biomes"] = {"current": GameData.DEFAULT_BIOME_ID, "unlocked": [GameData.DEFAULT_BIOME_ID], "restored": []}
	var lifetime := int((result.get("stats", {}) as Dictionary).get("lifetime_trash", 0))
	result["onboarding"] = {"mission_index": 0, "tutorial_step": 0, "tutorial_done": lifetime > 0}
	var saved_stats: Dictionary = result.get("stats", {})
	saved_stats["counters"] = {}
	result["stats"] = saved_stats
	result["save_version"] = 4
	return result


## v5: aparecen los jefes de basura y las Semillas por logros del ciclo.
## Cada bioma ya restaurado cuenta como restaurado una vez; el ciclo actual
## arranca sin jefes derrotados (si ya estaba al 100%, hay que vencer al jefe).
func _migrate_v4_to_v5(old: Dictionary) -> Dictionary:
	var result := old.duplicate(true)
	var rebirth: Dictionary = result.get("rebirth", {})
	var counts: Dictionary = {}
	for biome_id: Variant in (result.get("biomes", {}) as Dictionary).get("restored", []):
		counts[str(biome_id)] = 1
	rebirth["restore_counts"] = counts
	rebirth["cycle_new_photos"] = 0
	result["rebirth"] = rebirth
	result["bosses"] = {"state": {}, "cleared": false}
	result["save_version"] = 5
	return result


func _species_id_from_legacy(value: String) -> String:
	for entry in GameData.species_of(GameData.DEFAULT_BIOME_ID):
		if str(entry.get("id", "")) == value or str(entry.get("name", "")) == value:
			return str(entry.get("id", ""))
	return ""


static func _fill_strings(target: Array[String], source: Variant) -> void:
	target.clear()
	if source is Array:
		for value: Variant in source:
			var text := str(value)
			if not target.has(text):
				target.append(text)


## v6: aparecen las construcciones (depuradoras). Las partidas viejas arrancan sin ninguna.
func _migrate_v5_to_v6(old: Dictionary) -> Dictionary:
	var result := old.duplicate(true)
	var world: Dictionary = result.get("world", {})
	if not world.has("buildings"):
		world["buildings"] = []
	result["world"] = world
	result["save_version"] = 6
	return result


## v7: Cesta de frutas. Aparecen los efectos activos de las frutas (vacío al migrar).
func _migrate_v6_to_v7(old: Dictionary) -> Dictionary:
	var result := old.duplicate(true)
	if not result.has("boosts"):
		result["boosts"] = {}
	result["save_version"] = 7
	return result
