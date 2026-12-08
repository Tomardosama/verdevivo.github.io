extends Node
## Autoload GameData: carga todo el balance y el contenido desde data/*.json.
## Ningún otro sistema debe tener números de balance escritos en código.

const ECONOMY_PATH := "res://data/balance/economy.json"
const UPGRADES_PATH := "res://data/upgrades/upgrades.json"
const WASTE_PATH := "res://data/waste/waste_types.json"
const ACHIEVEMENTS_PATH := "res://data/achievements/achievements.json"
const AUTOMATION_PATH := "res://data/automation/automation.json"
const DEFAULT_BIOME_PATH := "res://data/biomes/temperate_forest.json"

var economy: Dictionary = {}
var upgrades: Array[Dictionary] = []
var automation: Array[Dictionary] = []
## Mejoras + automatización: todo lo que se compra por niveles con precio exponencial.
var purchasables: Array[Dictionary] = []
var waste_types: Array[Dictionary] = []
var achievements: Array[Dictionary] = []
var biome: Dictionary = {}
var species: Array[Dictionary] = []
var is_loaded: bool = false


func _ready() -> void:
	load_all()


func load_all(biome_path: String = DEFAULT_BIOME_PATH) -> void:
	economy = _as_dictionary(read_json(ECONOMY_PATH))
	upgrades = _dictionary_list(_as_dictionary(read_json(UPGRADES_PATH)).get("upgrades", []))
	waste_types = _dictionary_list(_as_dictionary(read_json(WASTE_PATH)).get("waste_types", []))
	achievements = _dictionary_list(_as_dictionary(read_json(ACHIEVEMENTS_PATH)).get("achievements", []))
	automation = _dictionary_list(_as_dictionary(read_json(AUTOMATION_PATH)).get("automation", []))
	purchasables = []
	purchasables.append_array(upgrades)
	purchasables.append_array(automation)
	biome = _as_dictionary(read_json(biome_path))
	var species_path := str(biome.get("species_file", ""))
	species = []
	if not species_path.is_empty():
		species = _dictionary_list(_as_dictionary(read_json(species_path)).get("species", []))
	is_loaded = true


## Lee un valor anidado de economy.json, por ejemplo "save.autosave_interval".
func balance(path: String, default_value: Variant = null) -> Variant:
	var current: Variant = economy
	for key in path.split("."):
		if current is Dictionary and (current as Dictionary).has(key):
			current = (current as Dictionary)[key]
		else:
			return default_value
	return current


func base_stat(stat: String) -> float:
	var stats: Dictionary = economy.get("base_stats", {})
	if not stats.has(stat):
		push_warning("GameData: el stat base '%s' no está definido en economy.json." % stat)
		return 0.0
	return float(stats[stat])


func get_upgrade(upgrade_id: String) -> Dictionary:
	return _find_by_id(upgrades, upgrade_id)


func get_automation(automation_id: String) -> Dictionary:
	return _find_by_id(automation, automation_id)


## Busca una mejora o una automatización por id.
func get_purchasable(purchasable_id: String) -> Dictionary:
	return _find_by_id(purchasables, purchasable_id)


func is_automation(purchasable_id: String) -> bool:
	return not get_automation(purchasable_id).is_empty()


## Tipos de residuo del día (los nocturnos solo los genera la reaparición de noche).
func day_waste_types() -> Array[Dictionary]:
	return _dictionary_list(waste_types.filter(func(waste: Dictionary) -> bool: return not bool(waste.get("night_only", false))))


func night_waste_types() -> Array[Dictionary]:
	return _dictionary_list(waste_types.filter(func(waste: Dictionary) -> bool: return bool(waste.get("night_only", false))))


func average_reward(types: Array[Dictionary]) -> float:
	if types.is_empty():
		return 0.0
	var total := 0.0
	for waste in types:
		total += float(waste.get("reward", 0.0))
	return total / types.size()


func get_species(species_id: String) -> Dictionary:
	return _find_by_id(species, species_id)


func get_achievement(achievement_id: String) -> Dictionary:
	return _find_by_id(achievements, achievement_id)


func zones() -> Array[Dictionary]:
	return _dictionary_list(biome.get("zones", []))


func world_param(key: String, default_value: Variant) -> Variant:
	var world: Dictionary = biome.get("world", {})
	return world.get(key, default_value)


func read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		push_error("GameData: no existe el archivo %s" % path)
		return null
	var json := JSON.new()
	var error := json.parse(FileAccess.get_file_as_string(path))
	if error != OK:
		push_error("GameData: JSON inválido en %s (línea %d): %s" % [path, json.get_error_line(), json.get_error_message()])
		return null
	return json.data


func to_color(value: Variant, fallback: Color = Color.WHITE) -> Color:
	if value is Array and (value as Array).size() >= 3:
		var array := value as Array
		var alpha := float(array[3]) if array.size() > 3 else 1.0
		return Color(float(array[0]), float(array[1]), float(array[2]), alpha)
	return fallback


func to_vector3(value: Variant, fallback: Vector3 = Vector3.ZERO) -> Vector3:
	if value is Array and (value as Array).size() >= 3:
		var array := value as Array
		return Vector3(float(array[0]), float(array[1]), float(array[2]))
	return fallback


static func _as_dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _dictionary_list(value: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if value is Array:
		for item: Variant in value:
			if item is Dictionary:
				result.append(item)
	return result


static func _find_by_id(list: Array[Dictionary], id: String) -> Dictionary:
	for entry in list:
		if str(entry.get("id", "")) == id:
			return entry
	return {}
