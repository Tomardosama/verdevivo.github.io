extends Node3D
class_name TRushTrashSpawner
## Genera los residuos del bioma: el lote inicial determinista (por índice) y los que
## reaparecen con el tiempo en las zonas desbloqueadas. El ritmo baja a medida que
## sube la restauración (AutomationManager.respawn_interval) y hay un máximo simultáneo.
## También corre la mecánica propia del bioma (data/biomes/*.json → "mechanic"):
## "drift" (la basura flota y la corriente la mueve), "tides" (la marea trae residuos
## por oleadas) y "wind" (ráfagas que arrastran los residuos livianos).
##
## Zonas: la base ocupa el mapa; las demás son sectores ("area": [x0, z0, x1, z1]) que
## empiezan vacíos y cerrados. Nunca aparece basura en una zona cerrada; al abrirse,
## la zona se llena de golpe con "unlock_trash" residuos (spawn_burst).

## Aviso para el HUD cuando la mecánica del bioma hace algo visible.
signal mechanic_event(message: String)

const TRASH_SCENE := preload("res://scenes/garbage/trash.tscn")
const RARE_EMISSION := Color(1.0, 0.85, 0.35)
const MAX_LOCATION_ATTEMPTS: int = 20
const ZONE_BARRIER_MARGIN: float = 1.0
## Distancia mínima de la basura a la barrera de una zona (para que no quede pegada).
const ZONE_EDGE_INSET: float = 1.5
const WIND_TWEEN_SECONDS: float = 1.4

var is_night: bool = false
## Si es false no aparecen residuos nuevos ni corre la mecánica (lo usan los tests).
var respawn_enabled: bool = true
var _materials: Dictionary = {}
var _timer: float = 0.0
var _mechanic_timer: float = 0.0
var _clock: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()


func _process(delta: float) -> void:
	if not respawn_enabled:
		return
	_clock += delta
	_timer += delta
	if _timer >= AutomationManager.respawn_interval(ProgressionManager.restoration_percent()):
		_timer = 0.0
		if active_count() < max_active():
			spawn_random()
	_process_mechanic(delta)


## Crea los residuos iniciales que faltan recoger y restaura los que reaparecieron.
func setup() -> void:
	clear()
	_mechanic_timer = 0.0
	var day_types := GameData.day_waste_types()
	if day_types.is_empty():
		push_error("TrashSpawner: el bioma no tiene tipos de residuo diurnos.")
		return
	var layout := initial_layout()
	for i in range(layout.size()):
		if not GameState.is_trash_collected(i):
			_create(i, day_types[i % day_types.size()], layout[i], false)
	for entry in GameState.dynamic_trash:
		var waste := GameData.get_waste(str(entry.get("type", "")))
		if waste.is_empty():
			continue
		var trash := _create(int(entry["id"]), waste, Vector3(float(entry["x"]), 0.0, float(entry["z"])), bool(entry.get("rare", false)))
		trash.save_entry = entry


func clear() -> void:
	for child in get_children():
		child.remove_from_group("garbage")
		# Se saca del árbol ya: si no, seguiría entre los hijos hasta el final del frame.
		remove_child(child)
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
	for i in range(ProgressionManager.initial_trash()):
		var location := Vector3.ZERO
		for attempt in range(MAX_LOCATION_ATTEMPTS):
			location = Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
			# El lote inicial va solo a la zona base: los sectores empiezan vacíos y cerrados.
			if location.length() > min_distance and not GameData.is_deep_water(location.x, location.z) \
					and GameData.zone_with_area_at(location.x, location.z).is_empty():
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


## Zona del bioma que contiene el punto: primero los sectores con área, si no la zona base.
func zone_at(location: Vector3) -> Dictionary:
	var base: Dictionary = {}
	for zone in GameData.zones():
		if int(zone.get("unlock_percent", 0)) <= 0:
			if base.is_empty():
				base = zone
			continue
		var rect := GameData.zone_rect(zone)
		if rect.has_area():
			if rect.grow(ZONE_BARRIER_MARGIN).has_point(Vector2(location.x, location.z)):
				return zone
			continue
		var center := GameData.to_vector3(zone.get("spawn_center", []))
		var radius := float(zone.get("spawn_radius", 0.0)) + ZONE_BARRIER_MARGIN
		if Vector2(location.x - center.x, location.z - center.z).length() <= radius:
			return zone
	return base


## ¿El punto cae en una zona que todavía está cerrada?
func is_locked_location(location: Vector3) -> bool:
	var zone := zone_at(location)
	var zone_id := str(zone.get("id", ""))
	if zone_id.is_empty() or int(zone.get("unlock_percent", 0)) <= 0:
		return false
	return not ProgressionManager.is_zone_unlocked(zone_id)


## Genera un residuo nuevo en una zona desbloqueada (de noche, a veces uno nocturno).
func spawn_random() -> TrashPickup:
	return spawn_at(_pick_location())


## Crea un residuo en el lugar. Si cae en una zona cerrada (restos de un jefe, la marea…)
## se mueve a un punto de una zona abierta: nunca queda basura inalcanzable.
func spawn_at(location: Vector3) -> TrashPickup:
	if is_locked_location(location):
		location = _pick_location()
	var waste := _pick_waste()
	if waste.is_empty():
		return null
	var rare_chance := float(_respawn_param("rare_chance", 0.0)) * Economy.current_stat("rare_chance_multiplier")
	var rare := _rng.randf() < rare_chance
	var trash_id := GameState.add_dynamic_trash(str(waste.get("id", "")), location, rare)
	var trash := _create(trash_id, waste, location, rare)
	trash.save_entry = GameState.dynamic_trash[GameState.dynamic_trash.size() - 1]
	return trash


## Residuo más cercano que ningún ayudante reclamó y que está en una zona abierta.
func nearest_unclaimed(from: Vector3) -> TrashPickup:
	var best: TrashPickup = null
	var best_distance := INF
	for child in get_children():
		var trash := child as TrashPickup
		if trash == null or not trash.is_in_group("garbage") or trash.is_claimed():
			continue
		if not trash.zone_id.is_empty() and not ProgressionManager.is_zone_unlocked(trash.zone_id):
			continue
		var distance := from.distance_squared_to(trash.global_position)
		if distance < best_distance:
			best_distance = distance
			best = trash
	return best


## Hasta `limit` residuos libres (sin ayudante ni jugador) a menos de `radius` de `center`,
## los más cercanos primero. Lo usan las depuradoras.
func unclaimed_near(center: Vector3, radius: float, limit: int) -> Array[TrashPickup]:
	var found: Array[TrashPickup] = []
	if limit <= 0:
		return found
	var radius_squared := radius * radius
	for child in get_children():
		var trash := child as TrashPickup
		if trash == null or not trash.is_in_group("garbage") or trash.is_claimed():
			continue
		if not trash.zone_id.is_empty() and not ProgressionManager.is_zone_unlocked(trash.zone_id):
			continue
		var offset := trash.global_position - center
		offset.y = 0.0
		if offset.length_squared() <= radius_squared:
			found.append(trash)
	found.sort_custom(func(a: TrashPickup, b: TrashPickup) -> bool:
		return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	if found.size() > limit:
		found.resize(limit)
	return found


func _create(spawn_index: int, waste: Dictionary, location: Vector3, rare: bool) -> TrashPickup:
	var trash := TRASH_SCENE.instantiate() as TrashPickup
	trash.name = "Trash_%d" % spawn_index
	trash.spawn_index = spawn_index
	trash.position = location
	trash.configure(waste, _material_for(waste, rare))
	var zone := zone_at(location)
	trash.zone_id = str(zone.get("id", ""))
	trash.reward_value *= float(zone.get("reward_multiplier", 1.0))
	trash.water_index = GameData.water_area_index(location.x, location.z)
	if rare:
		trash.make_rare(float(_respawn_param("rare_reward_multiplier", 1.0)))
	add_child(trash)
	return trash


## La zona se abrió: se llena de golpe con `count` residuos repartidos en su área
## (puede pasar el máximo simultáneo, como la marea). Devuelve cuántos creó.
func spawn_burst(zone: Dictionary, count: int) -> int:
	var created := 0
	for i in range(count):
		if spawn_at(_location_in_zone(zone)) != null:
			created += 1
	return created


func _pick_waste() -> Dictionary:
	var night_types := GameData.night_waste_types()
	var night_chance := clampf(float(_respawn_param("night_waste_chance", 0.0)) * Economy.current_stat("night_waste_multiplier"), 0.0, 0.95)
	if is_night and not night_types.is_empty() and _rng.randf() < night_chance:
		return night_types[_rng.randi_range(0, night_types.size() - 1)]
	var day_types := GameData.day_waste_types()
	if day_types.is_empty():
		return {}
	return day_types[_rng.randi_range(0, day_types.size() - 1)]


func _pick_location() -> Vector3:
	var zones: Array[Dictionary] = []
	var total_weight := 0.0
	for zone in GameData.zones():
		if ProgressionManager.is_zone_unlocked(str(zone.get("id", ""))) and (zone.has("spawn_center") or GameData.zone_rect(zone).has_area()):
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
	if GameData.zone_rect(zone).has_area():
		return _location_in_zone(zone)
	var center := GameData.to_vector3(zone.get("spawn_center", []))
	var radius := float(zone.get("spawn_radius", 40.0))
	var location := center
	for attempt in range(MAX_LOCATION_ATTEMPTS):
		var angle := _rng.randf_range(0.0, TAU)
		var distance := sqrt(_rng.randf()) * radius
		location = center + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
		location.x = clampf(location.x, -half_map, half_map)
		location.z = clampf(location.z, -half_map, half_map)
		if location.length() > min_distance and not GameData.is_deep_water(location.x, location.z) and not is_locked_location(location):
			break
	return location


## Punto al azar dentro del área de un sector (lejos de su barrera y fuera del mar).
func _location_in_zone(zone: Dictionary) -> Vector3:
	var half_map := float(_respawn_param("map_half_extent", 57.0))
	var rect := GameData.zone_rect(zone).grow(-ZONE_EDGE_INSET)
	var location := Vector3.ZERO
	for attempt in range(MAX_LOCATION_ATTEMPTS):
		location = Vector3(_rng.randf_range(rect.position.x, rect.end.x), 0.0, _rng.randf_range(rect.position.y, rect.end.y))
		location.x = clampf(location.x, -half_map, half_map)
		location.z = clampf(location.z, -half_map, half_map)
		if not GameData.is_deep_water(location.x, location.z):
			break
	return location


# --- Mecánicas de bioma --------------------------------------------------

func _process_mechanic(delta: float) -> void:
	var mechanic := GameData.mechanic()
	match str(mechanic.get("type", "none")):
		"drift":
			_drift(delta, float(mechanic.get("speed", 0.4)))
		"tides":
			_mechanic_timer += delta
			if _mechanic_timer >= float(mechanic.get("interval", 45.0)):
				_mechanic_timer = 0.0
				var count := spawn_tide(int(mechanic.get("amount", 6)), float(mechanic.get("shore_z", 26.0)), float(mechanic.get("spread_x", 45.0)))
				if count > 0:
					mechanic_event.emit(tr("Subió la marea: %d residuos llegaron a la orilla.") % count)
		"wind":
			_mechanic_timer += delta
			if _mechanic_timer >= float(mechanic.get("interval", 30.0)):
				_mechanic_timer = 0.0
				var angle := _rng.randf_range(0.0, TAU)
				var moved := gust(Vector2(cos(angle), sin(angle)), float(mechanic.get("push", 5.0)))
				if moved > 0:
					mechanic_event.emit(tr("Ráfaga de viento hacia el %s: %d residuos livianos se movieron.") % [_direction_name(angle), moved])


## Humedal: lo que flota avanza con la corriente y da la vuelta al llegar al borde del agua.
func _drift(delta: float, speed: float) -> void:
	var areas := GameData.water_areas()
	for child in get_children():
		var trash := child as TrashPickup
		if trash == null or trash.water_index < 0 or trash.water_index >= areas.size() or not trash.is_in_group("garbage"):
			continue
		var rect := GameData.water_rect(areas[trash.water_index])
		var direction := 1.0 if trash.water_index % 2 == 0 else -1.0
		var location := trash.position
		location.x += direction * speed * delta
		location.z += sin(_clock * 0.7 + float(trash.spawn_index)) * speed * 0.3 * delta
		if location.x > rect.end.x:
			location.x = rect.position.x
		elif location.x < rect.position.x:
			location.x = rect.end.x
		# El agua tiene orillas curvas: lo que se sale vuelve al agua más cercana.
		var inside := GameData.water_project_inside(trash.water_index, Vector2(location.x, location.z))
		trash.move_to(Vector3(inside.x, location.y, inside.y))


## Costa: la marea deja una línea de residuos en la orilla (puede pasar el máximo simultáneo).
func spawn_tide(amount: int, shore_z: float, spread_x: float) -> int:
	var created := 0
	var limit := max_active() + amount
	for i in range(amount):
		if active_count() >= limit:
			break
		var location := Vector3(_rng.randf_range(-spread_x, spread_x), 0.0, shore_z - _rng.randf_range(0.0, 4.0))
		for attempt in range(MAX_LOCATION_ATTEMPTS):
			if not is_locked_location(location):
				break
			location.x = _rng.randf_range(-spread_x, spread_x)
		if spawn_at(location) != null:
			created += 1
	return created


## Pastizal: una ráfaga empuja los residuos livianos `push` metros. Devuelve cuántos movió.
func gust(direction: Vector2, push: float) -> int:
	var half_map := float(_respawn_param("map_half_extent", 57.0))
	var moved := 0
	for child in get_children():
		var trash := child as TrashPickup
		if trash == null or not trash.is_light or not trash.is_in_group("garbage"):
			continue
		var target := trash.position + Vector3(direction.x, 0.0, direction.y) * push
		target.x = clampf(target.x, -half_map, half_map)
		target.z = clampf(target.z, -half_map, half_map)
		if GameData.is_deep_water(target.x, target.z) or is_locked_location(target):
			continue
		var zone := zone_at(target)
		trash.zone_id = str(zone.get("id", ""))
		var tween := trash.create_tween()
		tween.tween_method(trash.move_to, trash.position, target, WIND_TWEEN_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		moved += 1
	return moved


func _direction_name(angle: float) -> String:
	# Ángulo en el plano XZ: +X = este, +Z = sur (la cámara mira hacia −Z, el norte).
	var x := cos(angle)
	var z := sin(angle)
	if absf(x) > absf(z):
		return tr("este") if x > 0.0 else tr("oeste")
	return tr("sur") if z > 0.0 else tr("norte")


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


func _respawn_param(key: String, default_value: Variant) -> Variant:
	var respawn: Dictionary = GameData.biome.get("respawn", {})
	return respawn.get(key, default_value)
