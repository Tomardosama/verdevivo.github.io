extends Node
## Autoload GameData: carga todo el balance y el contenido desde data/*.json.
## Ningún otro sistema debe tener números de balance escritos en código.

const ECONOMY_PATH := "res://data/balance/economy.json"
const UPGRADES_PATH := "res://data/upgrades/upgrades.json"
const WASTE_PATH := "res://data/waste/waste_types.json"
const ACHIEVEMENTS_PATH := "res://data/achievements/achievements.json"
const AUTOMATION_PATH := "res://data/automation/automation.json"
const BIOMES_PATH := "res://data/biomes/biomes.json"
const TALENTS_PATH := "res://data/talents/talents.json"
const MISSIONS_PATH := "res://data/missions/missions.json"
const TUTORIAL_PATH := "res://data/tutorial/tutorial.json"
const MODELS_PATH := "res://data/art/models.json"
const BOSSES_PATH := "res://data/bosses/bosses.json"
const BUILDINGS_PATH := "res://data/buildings/buildings.json"
const DEFAULT_BIOME_ID := "temperate_forest"

var economy: Dictionary = {}
var upgrades: Array[Dictionary] = []
var automation: Array[Dictionary] = []
## Mejoras + automatización: todo lo que se compra por niveles con precio exponencial.
var purchasables: Array[Dictionary] = []
var waste_types: Array[Dictionary] = []
var achievements: Array[Dictionary] = []
## Registro de biomas (biomes.json) en orden, con su condición de desbloqueo.
var biome_registry: Array[Dictionary] = []
## Definición completa de cada bioma por id.
var biome_defs: Dictionary = {}
## Bioma activo y sus especies.
var biome: Dictionary = {}
var species: Array[Dictionary] = []
## Las especies de todos los biomas; cada una lleva "biome" con el id de su bioma.
var all_species: Array[Dictionary] = []
var talent_branches: Array[Dictionary] = []
var talents: Array[Dictionary] = []
var missions: Array[Dictionary] = []
var tutorial_steps: Array[Dictionary] = []
## Escenas que reemplazan primitivas (data/art/models.json), por categoría e id.
var models: Dictionary = {}
## data/bosses/bosses.json: jefes de basura por bioma, reglas y vida del jugador.
var bosses: Array[Dictionary] = []
## data/buildings/buildings.json: construcciones que el jugador coloca en el mapa.
var buildings: Array[Dictionary] = []
var boss_rules: Dictionary = {}
var player_rules: Dictionary = {}
## Todos los jefes y fragmentos por id (los fragmentos llevan "root" con el id del jefe).
var _boss_index: Dictionary = {}
var is_loaded: bool = false


func _ready() -> void:
	load_all()


func load_all() -> void:
	economy = _as_dictionary(read_json(ECONOMY_PATH))
	upgrades = _dictionary_list(_as_dictionary(read_json(UPGRADES_PATH)).get("upgrades", []))
	waste_types = _dictionary_list(_as_dictionary(read_json(WASTE_PATH)).get("waste_types", []))
	# Escala global de recompensas (economy.waste_reward_scale): ajusta el valor de toda la
	# basura junto con el ritmo de reaparición sin reescribir cada residuo.
	var reward_scale := float(balance("waste_reward_scale", 1.0))
	for waste in waste_types:
		waste["reward"] = float(waste.get("reward", 0.0)) * reward_scale
	achievements = _dictionary_list(_as_dictionary(read_json(ACHIEVEMENTS_PATH)).get("achievements", []))
	automation = _dictionary_list(_as_dictionary(read_json(AUTOMATION_PATH)).get("automation", []))
	purchasables = []
	purchasables.append_array(upgrades)
	purchasables.append_array(automation)
	var talent_data := _as_dictionary(read_json(TALENTS_PATH))
	talent_branches = _dictionary_list(talent_data.get("branches", []))
	talents = _dictionary_list(talent_data.get("talents", []))
	missions = _dictionary_list(_as_dictionary(read_json(MISSIONS_PATH)).get("missions", []))
	tutorial_steps = _dictionary_list(_as_dictionary(read_json(TUTORIAL_PATH)).get("steps", []))
	models = _as_dictionary(read_json(MODELS_PATH))
	buildings = _dictionary_list(_as_dictionary(read_json(BUILDINGS_PATH)).get("buildings", []))
	var boss_data := _as_dictionary(read_json(BOSSES_PATH))
	bosses = _dictionary_list(boss_data.get("bosses", []))
	boss_rules = _as_dictionary(boss_data.get("rules", {}))
	player_rules = _as_dictionary(boss_data.get("player", {}))
	_boss_index = {}
	for boss in bosses:
		_index_boss(boss, str(boss.get("id", "")))
	biome_registry = _dictionary_list(_as_dictionary(read_json(BIOMES_PATH)).get("biomes", []))
	biome_defs = {}
	all_species = []
	for entry in biome_registry:
		var definition := _as_dictionary(read_json(str(entry.get("file", ""))))
		var biome_id := str(entry.get("id", definition.get("id", "")))
		biome_defs[biome_id] = definition
		var species_path := str(definition.get("species_file", ""))
		if species_path.is_empty():
			continue
		for item in _dictionary_list(_as_dictionary(read_json(species_path)).get("species", [])):
			item["biome"] = biome_id
			all_species.append(item)
	set_biome(DEFAULT_BIOME_ID)
	is_loaded = true


## Cambia el bioma activo (al cargar la partida o al renacer en otro bioma).
func set_biome(biome_id: String) -> void:
	if not biome_defs.has(biome_id):
		push_warning("GameData: bioma desconocido '%s'; se usa %s." % [biome_id, DEFAULT_BIOME_ID])
		biome_id = DEFAULT_BIOME_ID
	biome = biome_defs.get(biome_id, {})
	species = species_of(biome_id)


func current_biome_id() -> String:
	return str(biome.get("id", DEFAULT_BIOME_ID))


func biome_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry in biome_registry:
		ids.append(str(entry.get("id", "")))
	return ids


func get_biome(biome_id: String) -> Dictionary:
	return biome_defs.get(biome_id, {})


func biome_unlock_condition(biome_id: String) -> Dictionary:
	return _as_dictionary(_find_by_id(biome_registry, biome_id).get("unlock", {}))


func species_of(biome_id: String) -> Array[Dictionary]:
	return _dictionary_list(all_species.filter(func(entry: Dictionary) -> bool: return str(entry.get("biome", "")) == biome_id))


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


func get_building(building_id: String) -> Dictionary:
	return _find_by_id(buildings, building_id)


## Busca una mejora o una automatización por id.
func _index_boss(boss: Dictionary, root_id: String) -> void:
	boss["root"] = root_id
	_boss_index[str(boss.get("id", ""))] = boss
	for child in _dictionary_list(boss.get("split", [])):
		_index_boss(child, root_id)


## Jefe de basura del bioma (vacío si no tiene).
func boss_for_biome(biome_id: String) -> Dictionary:
	for boss in bosses:
		if str(boss.get("biome", "")) == biome_id:
			return boss
	return {}


func get_boss(boss_id: String) -> Dictionary:
	return _boss_index.get(boss_id, {})


## Ids del jefe y de todos sus fragmentos (hay que vencerlos a todos).
func boss_tree_ids(boss_id: String) -> Array[String]:
	var ids: Array[String] = []
	var boss := get_boss(boss_id)
	if boss.is_empty():
		return ids
	ids.append(boss_id)
	for child in _dictionary_list(boss.get("split", [])):
		ids.append_array(boss_tree_ids(str(child.get("id", ""))))
	return ids


func boss_rule(key: String, default_value: Variant) -> Variant:
	return boss_rules.get(key, default_value)


func player_rule(key: String, default_value: Variant) -> Variant:
	return player_rules.get(key, default_value)


func get_purchasable(purchasable_id: String) -> Dictionary:
	return _find_by_id(purchasables, purchasable_id)


func is_automation(purchasable_id: String) -> bool:
	return not get_automation(purchasable_id).is_empty()


func get_waste(waste_id: String) -> Dictionary:
	return _find_by_id(waste_types, waste_id)


## Residuos que existen en el bioma activo (lista "waste_types" del bioma).
func biome_waste_types() -> Array[Dictionary]:
	var allowed: Array = biome.get("waste_types", [])
	if allowed.is_empty():
		return waste_types.duplicate()
	return _dictionary_list(waste_types.filter(func(waste: Dictionary) -> bool: return allowed.has(str(waste.get("id", "")))))


## Tipos de residuo del día (los nocturnos solo los genera la reaparición de noche).
func day_waste_types() -> Array[Dictionary]:
	return _dictionary_list(biome_waste_types().filter(func(waste: Dictionary) -> bool: return not bool(waste.get("night_only", false))))


func night_waste_types() -> Array[Dictionary]:
	return _dictionary_list(biome_waste_types().filter(func(waste: Dictionary) -> bool: return bool(waste.get("night_only", false))))


func average_reward(types: Array[Dictionary]) -> float:
	if types.is_empty():
		return 0.0
	var total := 0.0
	for waste in types:
		total += float(waste.get("reward", 0.0))
	return total / types.size()


## Busca una especie en cualquier bioma.
func get_species(species_id: String) -> Dictionary:
	return _find_by_id(all_species, species_id)


func get_achievement(achievement_id: String) -> Dictionary:
	return _find_by_id(achievements, achievement_id)


func get_talent(talent_id: String) -> Dictionary:
	return _find_by_id(talents, talent_id)


## Escena intercambiable para una categoría e id (por ejemplo "archetypes", "bird"),
## o null si todavía no existe el archivo: entonces se usan las primitivas.
func model_scene(category: String, id: String) -> PackedScene:
	var path := str(_as_dictionary(models.get(category, {})).get(id, ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as PackedScene


func zones() -> Array[Dictionary]:
	return _dictionary_list(biome.get("zones", []))


## Rectángulo XZ de una zona con "area": [x0, z0, x1, z1]. Tamaño cero si la zona no
## tiene área (la zona base ocupa el resto del mapa).
func zone_rect(zone: Dictionary) -> Rect2:
	var area: Variant = zone.get("area", [])
	if not area is Array or (area as Array).size() < 4:
		return Rect2()
	var values := area as Array
	var start := Vector2(minf(float(values[0]), float(values[2])), minf(float(values[1]), float(values[3])))
	var end := Vector2(maxf(float(values[0]), float(values[2])), maxf(float(values[1]), float(values[3])))
	return Rect2(start, end - start)


## Zona con área que contiene el punto (x, z); vacío si cae en la zona base.
func zone_with_area_at(x: float, z: float) -> Dictionary:
	for zone in zones():
		var rect := zone_rect(zone)
		if rect.has_area() and rect.has_point(Vector2(x, z)):
			return zone
	return {}


## Medio lado del mapa jugable (el suelo mide world.size).
func map_half_size() -> float:
	return float(world_param("size", 120.0)) * 0.5


func water_areas() -> Array[Dictionary]:
	return _dictionary_list(biome.get("water_areas", []))


## Índice del área de agua que contiene (x, z), o -1. Con `deep_only` solo cuenta el agua profunda.
func water_area_index(x: float, z: float, deep_only: bool = false) -> int:
	var areas := water_areas()
	for i in range(areas.size()):
		var area := areas[i]
		if deep_only and not bool(area.get("deep", false)):
			continue
		if water_rect(area).has_point(Vector2(x, z)):
			return i
	return -1


## Distancia en metros al área de agua más cercana (0 si está adentro; INF si el bioma no tiene agua).
func distance_to_water(x: float, z: float) -> float:
	var best := INF
	var point := Vector2(x, z)
	for area in water_areas():
		var rect := water_rect(area)
		var closest := Vector2(clampf(x, rect.position.x, rect.end.x), clampf(z, rect.position.y, rect.end.y))
		best = minf(best, closest.distance_to(point))
	return best


func is_deep_water(x: float, z: float) -> bool:
	return water_area_index(x, z, true) >= 0


## Rectángulo XZ de un área de agua (center y size en el JSON).
func water_rect(area: Dictionary) -> Rect2:
	var center := to_vector2(area.get("center", []))
	var size := to_vector2(area.get("size", []), Vector2.ONE)
	return Rect2(center - size * 0.5, size)


func mechanic() -> Dictionary:
	return _as_dictionary(biome.get("mechanic", {}))


func world_param(key: String, default_value: Variant) -> Variant:
	var world: Dictionary = biome.get("world", {})
	return world.get(key, default_value)


func visual_param(key: String, default_value: Variant) -> Variant:
	var visuals: Dictionary = biome.get("visuals", {})
	return visuals.get(key, default_value)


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


func to_vector2(value: Variant, fallback: Vector2 = Vector2.ZERO) -> Vector2:
	if value is Array and (value as Array).size() >= 2:
		var array := value as Array
		return Vector2(float(array[0]), float(array[1]))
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
