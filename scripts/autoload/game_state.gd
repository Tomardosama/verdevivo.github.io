extends Node
## Autoload GameState: estado de la partida y guardado versionado en JSON.
## Versión 1 = el antiguo user://trush_save.cfg; se migra automáticamente.

signal money_changed(amount: float)
signal game_saved
signal game_loaded

const SAVE_VERSION: int = 2
const DEFAULT_SAVE_PATH := "user://trush_save.json"
const DEFAULT_LEGACY_SAVE_PATH := "user://trush_save.cfg"

var save_path: String = DEFAULT_SAVE_PATH
var legacy_save_path: String = DEFAULT_LEGACY_SAVE_PATH
## Solo la escena de juego lo activa: evita que tests o el editor escriban guardados.
var autosave_enabled: bool = false

var money: float = 0.0
var lifetime_money: float = 0.0
var prestige_count: int = 0
var upgrades: Dictionary = {}
var species_unlocked: Array[String] = []
var unlocked_zones: Array[String] = []
var achievements: Array[String] = []
var collected_trash_indices: Array[int] = []
var bag_count: int = 0
var bag_reward_total: float = 0.0
var lifetime_trash: int = 0
var is_day: bool = true
var phase_time: float = 0.0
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
	money = float(GameData.balance("starting_money", 0.0))
	lifetime_money = 0.0
	prestige_count = 0
	upgrades = {}
	for upgrade in GameData.upgrades:
		upgrades[str(upgrade.get("id", ""))] = 0
	species_unlocked.clear()
	unlocked_zones.clear()
	achievements.clear()
	collected_trash_indices.clear()
	bag_count = 0
	bag_reward_total = 0.0
	lifetime_trash = 0
	is_day = true
	phase_time = 0.0
	play_time_seconds = 0.0
	last_saved_unix = 0
	loaded_from_legacy = false
	_autosave_timer = 0.0


func add_money(amount: float) -> void:
	if amount <= 0.0:
		return
	money += amount
	lifetime_money += amount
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


func is_trash_collected(index: int) -> bool:
	return collected_trash_indices.has(index)


func mark_trash_collected(index: int) -> void:
	if index >= 0 and not collected_trash_indices.has(index):
		collected_trash_indices.append(index)


## Prestigio: el bioma vuelve a ensuciarse, se conserva el resto.
func start_new_cycle() -> void:
	collected_trash_indices.clear()


# --- Serialización -------------------------------------------------------

func to_dict() -> Dictionary:
	return {
		"save_version": SAVE_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"economy": {"money": money, "lifetime_money": lifetime_money},
		"progress": {
			"prestige_count": prestige_count,
			"species_unlocked": Array(species_unlocked),
			"unlocked_zones": Array(unlocked_zones),
			"achievements": Array(achievements),
		},
		"upgrades": upgrades.duplicate(),
		"bag": {"count": bag_count, "reward_total": bag_reward_total},
		"world": {
			"collected_trash_indices": Array(collected_trash_indices),
			"is_day": is_day,
			"phase_time": phase_time,
		},
		"stats": {"lifetime_trash": lifetime_trash, "play_time_seconds": play_time_seconds},
	}


func from_dict(data: Dictionary) -> void:
	reset_to_defaults()
	var economy_data: Dictionary = data.get("economy", {})
	money = maxf(0.0, float(economy_data.get("money", money)))
	lifetime_money = maxf(money, float(economy_data.get("lifetime_money", money)))
	var progress: Dictionary = data.get("progress", {})
	prestige_count = int(progress.get("prestige_count", 0))
	_fill_strings(species_unlocked, progress.get("species_unlocked", []))
	_fill_strings(unlocked_zones, progress.get("unlocked_zones", []))
	_fill_strings(achievements, progress.get("achievements", []))
	var saved_upgrades: Dictionary = data.get("upgrades", {})
	for upgrade_id: Variant in upgrades.keys():
		upgrades[upgrade_id] = maxi(0, int(saved_upgrades.get(upgrade_id, 0)))
	var bag: Dictionary = data.get("bag", {})
	bag_count = maxi(0, int(bag.get("count", 0)))
	bag_reward_total = maxf(0.0, float(bag.get("reward_total", 0.0)))
	var world: Dictionary = data.get("world", {})
	for index: Variant in world.get("collected_trash_indices", []):
		mark_trash_collected(int(index))
	is_day = bool(world.get("is_day", true))
	phase_time = maxf(0.0, float(world.get("phase_time", 0.0)))
	var stats: Dictionary = data.get("stats", {})
	lifetime_trash = int(stats.get("lifetime_trash", collected_trash_indices.size()))
	play_time_seconds = float(stats.get("play_time_seconds", 0.0))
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
	var version := int(result.get("save_version", 1))
	if version < 2:
		result = _migrate_v1_to_v2(result)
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
	var collected := clampi(int(old.get("collected_trash", 0)), 0, int(GameData.biome.get("trash_target", 0)))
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


func _species_id_from_legacy(value: String) -> String:
	for entry in GameData.species:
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
