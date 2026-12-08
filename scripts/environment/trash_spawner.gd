extends Node3D
class_name TRushTrashSpawner
## Genera los residuos del bioma: el lote inicial determinista (por índice) y los que
## reaparecen con el tiempo en las zonas desbloqueadas. El ritmo baja a medida que
## sube la restauración (AutomationManager.respawn_interval) y hay un máximo simultáneo.

const TRASH_SCENE := preload("res://scenes/garbage/trash.tscn")
const RARE_EMISSION := Color(1.0, 0.85, 0.35)

var is_night: bool = false
## Si es false no aparecen residuos nuevos (lo usan los tests).
var respawn_enabled: bool = true
var _materials: Dictionary = {}
var _timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func _process(delta: float) -> void:
	if not respawn_enabled:
		return
	_timer += delta
	if _timer < AutomationManager.respawn_interval(ProgressionManager.restoration_percent()):
		return
	_timer = 0.0
	if active_count() < max_active():
		spawn_random()


## Crea los residuos iniciales que faltan recoger y restaura los que reaparecieron.
func setup() -> void:
	clear()
	var day_types := GameData.day_waste_types()
	if day_types.is_empty():
		push_error("TrashSpawner: no hay tipos de residuo diurnos en data/waste/waste_types.json.")
		return
	var layout := initial_layout()
	for i in range(layout.size()):
		if not GameState.is_trash_collected(i):
			_create(i, day_types[i % day_types.size()], layout[i], false)
	for entry in GameState.dynamic_trash:
		var waste := _waste_by_id(str(entry.get("type", "")))
		if waste.is_empty():
			continue
		_create(int(entry["id"]), waste, Vector3(float(entry["x"]), 0.0, float(entry["z"])), bool(entry.get("rare", false)))


func clear() -> void:
	for child in get_children():
		child.remove_from_group("garbage")
		child.queue_free()


## Posiciones de los residuos iniciales del ciclo. Siempre consume el RNG para todos
## los índices, así cada índice cae en el mismo lugar al recargar.
func initial_layout() -> Array[Vector3]:
	var biome := GameData.biome
	var rng := RandomNumberGenerator.new()
	rng.seed = int(biome.get("trash_seed", 90317)) + GameState.prestige_count
	var half_extent := float(biome.get("trash_spawn_half_extent", 49.0))
	var min_distance := float(biome.get("trash_min_distance_from_center", 7.0))
	var result: Array[Vector3] = []
	for i in range(ProgressionManager.total_trash()):
		var location := Vector3.ZERO
		for attempt in range(20):
			location = Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
			if location.length() > min_distance:
				break
		result.append(location)
	return result


func active_count() -> int:
	var count := 0
	for child in get_children():
		if child.is_in_group("garbage"):
			count += 1
	return count


func max_active() -> int:
	return int(_respawn_param("max_active", 60))


## Genera un residuo nuevo en una zona desbloqueada (de noche, a veces uno nocturno).
func spawn_random() -> TrashPickup:
	var waste := _pick_waste()
	if waste.is_empty():
		return null
	var location := _pick_location()
	var rare := _rng.randf() < float(_respawn_param("rare_chance", 0.0))
	var trash_id := GameState.add_dynamic_trash(str(waste.get("id", "")), location, rare)
	return _create(trash_id, waste, location, rare)


## Residuo más cercano que ningún ayudante reclamó todavía.
func nearest_unclaimed(from: Vector3) -> TrashPickup:
	var best: TrashPickup = null
	var best_distance := INF
	for child in get_children():
		var trash := child as TrashPickup
		if trash == null or not trash.is_in_group("garbage") or trash.is_claimed():
			continue
		var distance := from.distance_squared_to(trash.global_position)
		if distance < best_distance:
			best_distance = distance
			best = trash
	return best


func _create(spawn_index: int, waste: Dictionary, location: Vector3, rare: bool) -> TrashPickup:
	var trash := TRASH_SCENE.instantiate() as TrashPickup
	trash.name = "Trash_%d" % spawn_index
	trash.spawn_index = spawn_index
	trash.position = location
	trash.configure(waste, _material_for(waste, rare))
	if rare:
		trash.make_rare(float(_respawn_param("rare_reward_multiplier", 1.0)))
	add_child(trash)
	return trash


func _pick_waste() -> Dictionary:
	var night_types := GameData.night_waste_types()
	if is_night and not night_types.is_empty() and _rng.randf() < float(_respawn_param("night_waste_chance", 0.0)):
		return night_types[_rng.randi_range(0, night_types.size() - 1)]
	var day_types := GameData.day_waste_types()
	if day_types.is_empty():
		return {}
	return day_types[_rng.randi_range(0, day_types.size() - 1)]


func _pick_location() -> Vector3:
	var zones: Array[Dictionary] = []
	var total_weight := 0.0
	for zone in GameData.zones():
		if ProgressionManager.is_zone_unlocked(str(zone.get("id", ""))) and zone.has("spawn_center"):
			zones.append(zone)
			total_weight += float(zone.get("spawn_weight", 1.0))
	var half_map := float(_respawn_param("map_half_extent", 57.0))
	var min_distance := float(GameData.biome.get("trash_min_distance_from_center", 7.0))
	var zone: Dictionary = zones[0] if not zones.is_empty() else {}
	var roll := _rng.randf() * total_weight
	for candidate in zones:
		roll -= float(candidate.get("spawn_weight", 1.0))
		if roll <= 0.0:
			zone = candidate
			break
	var center := GameData.to_vector3(zone.get("spawn_center", []))
	var radius := float(zone.get("spawn_radius", 40.0))
	var location := center
	for attempt in range(20):
		var angle := _rng.randf_range(0.0, TAU)
		var distance := sqrt(_rng.randf()) * radius
		location = center + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
		location.x = clampf(location.x, -half_map, half_map)
		location.z = clampf(location.z, -half_map, half_map)
		if location.length() > min_distance:
			break
	return location


func _material_for(waste: Dictionary, rare: bool) -> StandardMaterial3D:
	var key := "%s%s" % [waste.get("id", ""), "_rare" if rare else ""]
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = GameData.to_color(waste.get("color", []))
	material.metallic = float(waste.get("metallic", 0.0))
	material.roughness = float(waste.get("roughness", 0.7))
	if waste.has("emission"):
		material.emission_enabled = true
		material.emission = GameData.to_color(waste.get("emission", []))
		material.emission_energy_multiplier = float(waste.get("emission_energy", 1.0))
	if rare:
		material.emission_enabled = true
		material.emission = RARE_EMISSION
		material.emission_energy_multiplier = 2.2
	_materials[key] = material
	return material


func _waste_by_id(waste_id: String) -> Dictionary:
	for waste in GameData.waste_types:
		if str(waste.get("id", "")) == waste_id:
			return waste
	return {}


func _respawn_param(key: String, default_value: Variant) -> Variant:
	var respawn: Dictionary = GameData.biome.get("respawn", {})
	return respawn.get(key, default_value)
