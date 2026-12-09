extends SceneTree
## Simulador headless de la economía de TRush.
##
## Uso:
##   godot --headless --path . -s res://tools/simulate_economy.gd
##   godot --headless --path . -s res://tools/simulate_economy.gd -- --hours=10 --out=user://economy_sim.csv
##   … -- --hours=10 --check   (sale con código 1 si no se cumplen economy.simulation_targets)
##
## Juega N horas seguidas (sin offline) con una estrategia razonable y exporta un CSV
## con una fila por minuto. Usa las fórmulas reales (Economy, AutomationManager,
## ProgressionManager) y los JSON de data/; lo único modelado aquí es al jugador:
## cuánto tarda en caminar entre residuos y volver a la estación.
##
## Estrategia: compra siempre lo más barato que desbloqueó (mejoras, automatización,
## árboles de noche), fotografía cada especie un minuto después de que aparece,
## renace apenas el bioma llega al 100% hacia el siguiente bioma sin restaurar y gasta
## todas las Semillas en el talento disponible más barato.

const SIM_SAVE := "user://economy_sim_save.json"
const DT: float = 1.0
## Modelo del jugador.
const SPRINT_SHARE: float = 0.6          ## fracción del recorrido corriendo
const PICKUP_SECONDS: float = 0.9        ## apuntar y hacer clic
const DEPOSIT_SECONDS: float = 1.5       ## llegar al radio y apretar E
const PLAYER_EFFICIENCY: float = 0.75    ## desvíos, mirar el paisaje, menús
const STATION_DISTANCE_FACTOR: float = 0.38  ## distancia media a la estación / lado del mapa
const PHOTO_DELAY_SECONDS: float = 60.0
const TREE_BUDGET_SHARE: float = 0.25    ## un árbol solo si cuesta menos que esto × dinero
const HELPER_SUPPLY_SHARE: float = 1.0  ## los ayudantes cubren hasta esta parte de la basura nueva
const EVALUATE_EVERY: int = 5            ## segundos entre evaluaciones de progreso (rendimiento)
const VACUUM_SHARE: float = 0.75         ## parte de lo recogido con la aspiradora una vez comprada
const VACUUM_DEMAND: float = 0.6        ## parte del tiempo que el jugador querría tener la aspiradora andando
const VACUUM_BURST_SECONDS: float = 300.0  ## la batería llena cubre ráfagas: cuánto pesa su tamaño
const BOSS_UPTIME: float = 0.5           ## parte del tiempo de pelea apuntando (esquivar, acercarse, desmayos)

var data: Node
var state: Node
var economy: Node
var progression: Node
var automation: Node

var hours: float = 10.0
var out_path: String = "user://economy_sim.csv"

var active_trash: float = 0.0
## Zonas ya abiertas en el ciclo: al abrirse una nueva se llena con unlock_trash residuos.
var zones_seen: Array = []
var spawn_progress: float = 0.0
var phase_time: float = 0.0
var is_day: bool = true
var cycle_seconds: float = 0.0
var last_purchase_time: float = 0.0
var max_gap_by_cycle: Array[float] = [0.0]
var gaps: Array[float] = []
var photo_queue: Dictionary = {}
var minute_income: Dictionary = {"player": 0.0, "helpers": 0.0, "compost": 0.0, "passive": 0.0}
var total_income: Dictionary = {"player": 0.0, "helpers": 0.0, "compost": 0.0, "passive": 0.0}
var rebirth_minutes: Array[float] = []
var purchases_this_minute: int = 0
var idle_minutes_by_cycle: Array[int] = [0]
var collected_fraction: float = 0.0
var target_scale: float = 1.0
var check_targets: bool = false
var _max_multiplier_share: float = 0.0
var _reward_cache: float = 0.0
var _bonus_cache: float = 1.0
## Stats que solo cambian al comprar o al evaluar: se cachean por rendimiento.
var _stats: Dictionary = {}
var _cheapest: float = 0.0
## Pelea con el jefe del bioma: vida restante de todo el árbol (jefe + fragmentos).
var boss_health_left: float = -1.0
var boss_minutes: Array[float] = []
var _boss_started_at: float = 0.0
var seeds_by_rebirth: Array[int] = []
var talents_done_minute: float = -1.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	data = root.get_node("GameData")
	state = root.get_node("GameState")
	economy = root.get_node("Economy")
	progression = root.get_node("ProgressionManager")
	automation = root.get_node("AutomationManager")
	_parse_args()
	state.set("save_path", SIM_SAVE)
	state.set("autosave_enabled", false)
	automation.set("running", false)
	state.call("reset_to_defaults")
	_start_cycle()
	var rows: Array[String] = [_csv_header()]
	var total_seconds := int(hours * 3600.0)
	var time := 0.0
	for second in range(total_seconds):
		time = float(second)
		_step(time)
		if second % 60 == 59:
			rows.append(_csv_row(time + DT))
			if second % 1800 == 1799:
				print("  … %.1f h simuladas (%d s reales) · %s · ciclo %d · %d%%" % [(time + DT) / 3600.0, int(Time.get_ticks_msec() * 0.001), str(state.get("current_biome")), int(state.get("prestige_count")) + 1, int(_stats["percent"])])
			for key: String in minute_income:
				minute_income[key] = 0.0
			purchases_this_minute = 0
	_write_csv(rows)
	_print_summary(time + DT)
	var failures := _check_targets() if check_targets else 0
	if FileAccess.file_exists(SIM_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SIM_SAVE))
	state.call("reset_to_defaults")
	quit(1 if failures > 0 else 0)


## Compara la corrida con los objetivos de diseño (economy.simulation_targets).
## Devuelve cuántos no se cumplen.
func _check_targets() -> int:
	var failures := 0
	var first := rebirth_minutes[0] if not rebirth_minutes.is_empty() else INF
	var low := float(data.call("balance", "simulation_targets.first_rebirth_min_minutes", 45.0))
	var high := float(data.call("balance", "simulation_targets.first_rebirth_max_minutes", 60.0))
	failures += _target(first >= low and first <= high, "primer Renacer entre %.0f y %.0f min (fue %.1f)" % [low, high, first])
	var sorted_gaps := gaps.duplicate()
	sorted_gaps.sort()
	var p95 := float(sorted_gaps[int(sorted_gaps.size() * 0.95)]) if not sorted_gaps.is_empty() else 0.0
	var p95_limit := float(data.call("balance", "simulation_targets.p95_purchase_wait_seconds", 120.0))
	failures += _target(p95 <= p95_limit, "p95 de espera entre compras ≤ %.0f s (fue %.0f s)" % [p95_limit, p95])
	var max_gap := 0.0
	for gap in max_gap_by_cycle:
		max_gap = maxf(max_gap, gap)
	var max_limit := float(data.call("balance", "simulation_targets.max_purchase_wait_seconds", 180.0))
	failures += _target(max_gap <= max_limit, "mayor espera entre compras ≤ %.0f s (fue %.0f s)" % [max_limit, max_gap])
	var share_limit := float(data.call("balance", "simulation_targets.max_multiplier_share", 0.6))
	failures += _target(_max_multiplier_share <= share_limit, "ningún multiplicador pasa el %.0f%% (el mayor fue %.0f%%)" % [share_limit * 100.0, _max_multiplier_share * 100.0])
	print("OBJETIVOS: %s" % ("todos cumplidos" if failures == 0 else "%d sin cumplir" % failures))
	return failures


func _target(ok: bool, description: String) -> int:
	print("  [%s] %s" % ["OK" if ok else "FALLA", description])
	return 0 if ok else 1


func _parse_args() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--hours="):
			hours = maxf(0.1, argument.trim_prefix("--hours=").to_float())
		elif argument.begins_with("--target-scale="):
			target_scale = maxf(0.01, argument.trim_prefix("--target-scale=").to_float())
		elif argument.begins_with("--out="):
			out_path = argument.trim_prefix("--out=")
		elif argument == "--check":
			check_targets = true


func _start_cycle() -> void:
	active_trash = float(progression.call("initial_trash"))
	zones_seen = (state.get("unlocked_zones") as Array).duplicate()
	spawn_progress = 0.0
	phase_time = 0.0
	is_day = true
	cycle_seconds = 0.0
	photo_queue.clear()
	boss_health_left = -1.0
	if not is_equal_approx(target_scale, 1.0):
		var biome: Dictionary = data.get("biome")
		if not biome.has("_sim_scaled"):
			biome["trash_target"] = int(round(float(biome.get("trash_target", 0)) * target_scale))
			biome["_sim_scaled"] = true
	progression.call("evaluate", true)
	_refresh_cache()


func _refresh_cache() -> void:
	_reward_cache = _average_raw_reward()
	_bonus_cache = _player_bonus()
	var helper_rate := 0.0
	var helper_value := 0.0
	for automation_id: String in automation.call("helper_ids"):
		var rate := float(automation.call("helper_capacity_per_second", automation_id, int(state.call("upgrade_level", automation_id))))
		helper_rate += rate
		helper_value += rate * float((automation.call("helper_config", automation_id) as Dictionary).get("value_factor", 1.0))
	_stats = {
		"helper_factor": helper_value / helper_rate if helper_rate > 0.0 else 1.0,
		"walk": economy.call("current_stat", "walk_speed"),
		"sprint": economy.call("current_stat", "sprint_speed"),
		"reach": economy.call("current_stat", "interaction_range"),
		"capacity": economy.call("current_stat", "bag_capacity"),
		"day": economy.call("current_stat", "day_duration"),
		"night": economy.call("current_stat", "night_duration"),
		"income": economy.call("income_multiplier"),
		"helpers": helper_rate,
		"compost_units": automation.call("compost_units_per_second"),
		"compost_value": automation.call("compost_value_per_unit"),
		# Depuradoras: su ingreso directo va junto al pasivo (que ya trae su bonus).
		"passive": float(automation.call("passive_income_per_second")) + float(automation.call("buildings_income_per_second")),
		"buildings_collect": _buildings_collect_rate(),
		"percent": progression.call("restoration_percent"),
		"raw_percent": progression.call("raw_restoration_percent"),
		"vacuum": economy.call("current_stat", "vacuum_unlocked") >= 1.0,
		"vacuum_radius": economy.call("current_stat", "vacuum_radius"),
		"vacuum_power": economy.call("current_stat", "vacuum_power"),
		"vacuum_duty": _vacuum_duty(),
	}
	_cheapest = INF
	for item: Dictionary in _purchasables():
		_cheapest = minf(_cheapest, _next_cost(str(item.get("id", ""))))


# --- Un segundo de juego -------------------------------------------------

func _step(time: float) -> void:
	cycle_seconds += DT
	_advance_day_night()
	_spawn_trash()
	var fighting := _fight_boss(time)
	_collect(time, fighting)
	var units := minf(float(state.get("compost_stock")), float(_stats["compost_units"]) * DT)
	state.set("compost_stock", float(state.get("compost_stock")) - units)
	var compost := units * float(_stats["compost_value"])
	var passive := float(_stats["passive"]) * DT
	state.call("add_money", compost + passive)
	minute_income["compost"] += compost
	minute_income["passive"] += passive
	total_income["compost"] += compost
	total_income["passive"] += passive
	if int(cycle_seconds) % EVALUATE_EVERY == 0:
		progression.call("evaluate", true)
		_take_photos()
		_refresh_cache()
		if bool(progression.call("can_rebirth")):
			_rebirth(time)
			return
	if float(state.get("money")) >= _cheapest:
		_buy(time)
		_refresh_cache()


func _advance_day_night() -> void:
	phase_time += DT
	var length := float(_stats["day"] if is_day else _stats["night"])
	if phase_time >= length:
		phase_time = 0.0
		is_day = not is_day


func _spawn_trash() -> void:
	for zone: Dictionary in data.call("zones"):
		var zone_id := str(zone.get("id", ""))
		if (state.get("unlocked_zones") as Array).has(zone_id) and not zones_seen.has(zone_id):
			zones_seen.append(zone_id)
			active_trash += float(zone.get("unlock_trash", 0))
	var biome: Dictionary = data.get("biome")
	var max_active := int((biome.get("respawn", {}) as Dictionary).get("max_active", 60))
	if active_trash >= max_active:
		return
	var interval: float = automation.call("respawn_interval", int(_stats["percent"]))
	spawn_progress += DT / maxf(0.1, interval)
	while spawn_progress >= 1.0:
		spawn_progress -= 1.0
		active_trash = minf(active_trash + 1.0, float(max_active))


## Jefe del bioma: aparece en spawn_percent y el jugador lo pelea con la aspiradora
## (sin aspiradora no puede: la sigue esperando). Mientras pelea no junta residuos.
func _fight_boss(time: float) -> bool:
	if bool(state.get("boss_cleared")):
		return false
	var boss_root: Dictionary = data.call("boss_for_biome", str(state.get("current_biome")))
	if boss_root.is_empty():
		return false
	if int(_stats["percent"]) < int(data.call("boss_rule", "spawn_percent", 60)):
		return false
	if boss_health_left < 0.0:
		boss_health_left = 0.0
		for boss_id: String in data.call("boss_tree_ids", str(boss_root.get("id", ""))):
			boss_health_left += float((data.call("get_boss", boss_id) as Dictionary).get("health", 0.0))
		_boss_started_at = time
	if not bool(_stats["vacuum"]):
		return false
	var dps := float(data.call("balance", "vacuum.boss_damage_per_second", 18.0)) * float(_stats["vacuum_power"]) * BOSS_UPTIME * float(_stats["vacuum_duty"])
	boss_health_left -= dps * DT
	# Cada 10% de vida suelta residuos (2 el jefe, 1 los fragmentos: promedio 1,5).
	active_trash += dps * DT / maxf(1.0, float(boss_root.get("health", 100.0))) * 10.0 * 1.5
	if boss_health_left > 0.0:
		return true
	var boss_state: Dictionary = state.get("boss_state")
	for boss_id: String in data.call("boss_tree_ids", str(boss_root.get("id", ""))):
		boss_state[boss_id] = {"health": 0.0, "defeated": true, "x": 0.0, "z": 0.0}
	state.set("boss_cleared", true)
	state.call("increment_stat", "bosses_defeated", 3)
	state.call("add_money", float(state.get("cycle_money_earned")) * float(boss_root.get("reward_cycle_fraction", 0.0)))
	boss_minutes.append((time - _boss_started_at) / 60.0)
	return false


## Jugador y ayudantes compiten por los residuos activos.
func _collect(_time: float, fighting: bool = false) -> void:
	var player_rate := 0.0 if fighting else _player_items_per_second()
	var building_rate := float(_stats["buildings_collect"])
	var helper_rate := float(_stats["helpers"]) + building_rate
	var demand := (player_rate + helper_rate) * DT
	if demand <= 0.0 or active_trash <= 0.0:
		return
	var collected := minf(demand, active_trash)
	active_trash -= collected
	var player_items := collected * player_rate * DT / demand
	var helper_items := collected - player_items
	var vacuum_value := 1.0
	if bool(_stats["vacuum"]):
		vacuum_value = lerpf(1.0, float(data.call("balance", "vacuum.value_factor", 1.0)), VACUUM_SHARE * float(_stats["vacuum_duty"]))
	var player_money := player_items * _reward_cache * _bonus_cache * float(_stats["income"]) * vacuum_value
	# Lo de las depuradoras cuenta como automatización (columna de ayudantes).
	var helper_factor := float(_stats["helper_factor"])
	if helper_rate > 0.0 and building_rate > 0.0:
		var building_factor := float(((data.call("get_building", "purifier") as Dictionary).get("collect", {}) as Dictionary).get("value_factor", 0.8))
		helper_factor = (helper_factor * (helper_rate - building_rate) + building_factor * building_rate) / helper_rate
	var helper_money := helper_items * _reward_cache * float(_stats["income"]) * helper_factor
	state.call("add_money", player_money + helper_money)
	collected_fraction += collected
	var whole := int(collected_fraction)
	collected_fraction -= whole
	state.set("cycle_trash_collected", int(state.get("cycle_trash_collected")) + whole)
	state.set("lifetime_trash", int(state.get("lifetime_trash")) + whole)
	state.call("add_compost", collected)
	minute_income["player"] += player_money
	minute_income["helpers"] += helper_money
	total_income["player"] += player_money
	total_income["helpers"] += helper_money


## Residuos por segundo que juntan solas las depuradoras: lo que permite su intervalo,
## pero nunca más que la basura nueva que cae dentro de su radio (parte del mapa).
func _buildings_collect_rate() -> float:
	var supply: float = automation.call("trash_supply_per_second")
	var side := float(data.call("world_param", "size", 120.0))
	var rate := 0.0
	for entry: Dictionary in state.get("buildings"):
		var building_id := str(entry.get("id", ""))
		var collect: Dictionary = (data.call("get_building", building_id) as Dictionary).get("collect", {})
		var radius := float(collect.get("radius", 9.0))
		var items := float(automation.call("building_collect_items", building_id, int(entry.get("level", 1))))
		var share := PI * radius * radius / (side * side)
		rate += minf(items / maxf(0.5, float(collect.get("interval_seconds", 5.0))), supply * share)
	return rate


## Parte del tiempo en que el jugador quiere aspirar y la batería solar le alcanza:
## a la larga aspira tanto como recarga (de día al 100%, de noche a night_recharge_factor).
## La capacidad de la batería amortigua los picos (pelear con un jefe, una zona recién abierta).
func _vacuum_duty() -> float:
	var day := float(economy.call("current_stat", "day_duration"))
	var night := float(economy.call("current_stat", "night_duration"))
	var night_factor := float(data.call("balance", "vacuum.night_recharge_factor", 0.15))
	var recharge := float(economy.call("current_stat", "vacuum_recharge")) * (day + night * night_factor) / maxf(1.0, day + night)
	var buffer := float(economy.call("current_stat", "vacuum_battery")) / VACUUM_BURST_SECONDS
	return clampf((recharge + buffer) / VACUUM_DEMAND, 0.0, 1.0)


func _player_items_per_second() -> float:
	var biome: Dictionary = data.get("biome")
	var side := float((biome.get("respawn", {}) as Dictionary).get("map_half_extent", 57.0)) * 2.0
	var speed := lerpf(float(_stats["walk"]), float(_stats["sprint"]), SPRINT_SHARE)
	var reach := float(_stats["reach"])
	var pickup := PICKUP_SECONDS
	if bool(_stats["vacuum"]):
		# La aspiradora alcanza más lejos y no hace falta apuntar a cada residuo.
		var share := VACUUM_SHARE * float(_stats["vacuum_duty"])
		reach = lerpf(reach, maxf(reach, float(_stats["vacuum_radius"])), share)
		var rate := float(data.call("balance", "vacuum.pulls_per_second", 1.5)) * float(_stats["vacuum_power"])
		pickup = lerpf(PICKUP_SECONDS, 1.0 / maxf(0.1, rate), share)
	var spacing := side / sqrt(maxf(1.0, active_trash))
	var per_item := maxf(0.0, spacing - reach) / speed + pickup
	var capacity := float(_stats["capacity"])
	var round_trip := 2.0 * side * STATION_DISTANCE_FACTOR / speed + DEPOSIT_SECONDS
	return capacity / (capacity * per_item + round_trip) * PLAYER_EFFICIENCY


## Recompensa media de un residuo: día/noche, raros y zonas abiertas.
func _average_raw_reward() -> float:
	var biome: Dictionary = data.get("biome")
	var respawn: Dictionary = biome.get("respawn", {})
	var day_reward: float = data.call("average_reward", data.call("day_waste_types"))
	var night_reward: float = data.call("average_reward", data.call("night_waste_types"))
	var reward := day_reward
	if not is_day and night_reward > 0.0:
		var night_chance := minf(1.0, float(respawn.get("night_waste_chance", 0.0)) * float(economy.call("current_stat", "night_waste_multiplier")))
		reward = lerpf(day_reward, night_reward, night_chance)
	var rare_chance := minf(1.0, float(respawn.get("rare_chance", 0.0)) * float(economy.call("current_stat", "rare_chance_multiplier")))
	reward *= 1.0 + rare_chance * (float(respawn.get("rare_reward_multiplier", 1.0)) - 1.0)
	var weight := 0.0
	var weighted := 0.0
	for zone: Dictionary in data.call("zones"):
		if (state.get("unlocked_zones") as Array).has(str(zone.get("id", ""))):
			weight += float(zone.get("spawn_weight", 1.0))
			weighted += float(zone.get("spawn_weight", 1.0)) * float(zone.get("reward_multiplier", 1.0))
	return reward * (weighted / weight if weight > 0.0 else 1.0)


## Combo medio de una bolsa (se recoge seguido) × crítico esperado.
func _player_bonus() -> float:
	var capacity := maxi(1, int(economy.call("current_stat", "bag_capacity")))
	# Promedio de min(1 + step·(i−1), tope) para i = 1..capacidad, sin recorrer la bolsa.
	var step := float(data.call("balance", "combo.step", 0.0))
	var cap := maxf(1.0, float(economy.call("current_stat", "combo_max_multiplier")))
	var ramp := capacity if step <= 0.0 else mini(capacity, int(floor((cap - 1.0) / step)) + 1)
	var combo_total := ramp + step * ramp * (ramp - 1) * 0.5 + (capacity - ramp) * cap
	var combo := combo_total / float(capacity)
	var critical_chance := clampf(float(economy.call("current_stat", "critical_chance")), 0.0, 1.0)
	var critical := 1.0 + critical_chance * (float(economy.call("current_stat", "critical_multiplier")) - 1.0)
	return combo * critical


func _take_photos() -> void:
	for species_id: String in state.get("species_unlocked"):
		if (state.get("species_photographed") as Array).has(species_id):
			continue
		if not photo_queue.has(species_id):
			photo_queue[species_id] = cycle_seconds + PHOTO_DELAY_SECONDS
		elif cycle_seconds >= float(photo_queue[species_id]):
			progression.call("photograph", species_id)


# --- Compras -------------------------------------------------------------

func _buy(time: float) -> void:
	var bought := true
	while bought:
		bought = false
		var best_id := ""
		var best_cost := INF
		for item: Dictionary in _purchasables():
			var item_id := str(item.get("id", ""))
			var cost := _next_cost(item_id)
			if cost < best_cost:
				best_cost = cost
				best_id = item_id
		if best_id.is_empty() or best_cost > float(state.get("money")):
			return
		if best_id == "tree":
			if not _can_plant(best_cost):
				return
			state.call("spend_money", best_cost)
			var trees: Array[Vector2] = state.get("planted_trees")
			trees.append(Vector2(trees.size(), 0))
		elif best_id.begins_with("build:"):
			state.call("spend_money", best_cost)
			var count := int(state.call("building_count", best_id.substr(6)))
			state.call("add_building", best_id.substr(6), Vector2(count * 8.0, -44.0), 0.0)
			state.call("increment_stat", "buildings_built")
		elif best_id.begins_with("bup:"):
			state.call("spend_money", best_cost)
			var entry: Dictionary = (state.get("buildings") as Array)[int(best_id.substr(4))]
			entry["level"] = int(entry.get("level", 1)) + 1
		else:
			state.call("spend_money", best_cost)
			state.call("set_upgrade_level", best_id, int(state.call("upgrade_level", best_id)) + 1)
			state.call("increment_stat", "upgrades_bought")
		_register_purchase(time)
		bought = true


func _purchasables() -> Array[Dictionary]:
	var items: Array[Dictionary] = []
	for item: Dictionary in data.get("upgrades"):
		if bool(progression.call("is_purchasable_unlocked", str(item.get("id", "")))):
			items.append(item)
	for item: Dictionary in data.get("automation"):
		var unlock: Dictionary = item.get("unlock", {})
		if unlock.is_empty() or bool(progression.call("condition_met", unlock)):
			items.append(item)
	if not is_day:
		items.append({"id": "tree"})
	# Construcciones: levantar otra (si hay lugar) y mejorar cada una.
	for definition: Dictionary in data.get("buildings"):
		var building_id := str(definition.get("id", ""))
		if not bool(progression.call("condition_met", definition.get("unlock", {}))):
			continue
		# La cesta de frutas da efectos temporales que el simulador no modela.
		if not definition.has("collect"):
			continue
		if int(state.call("building_count", building_id)) < int(definition.get("max_per_biome", 1)):
			items.append({"id": "build:" + building_id})
	var built: Array = state.get("buildings")
	for index in range(built.size()):
		items.append({"id": "bup:%d" % index})
	var available: Array[Dictionary] = []
	for item in items:
		var item_id := str(item.get("id", ""))
		if item_id.begins_with("build:") or item_id.begins_with("bup:"):
			if _next_cost(item_id) < INF:
				available.append(item)
			continue
		if item_id == "tree" or not bool(economy.call("is_maxed", item_id, int(state.call("upgrade_level", item_id)))):
			if _is_useful(item):
				available.append(item)
	return available


## Un jugador razonable no compra lo que no rinde: compostadora sin material
## o más ayudantes de los que la basura que aparece puede ocupar.
func _is_useful(item: Dictionary) -> bool:
	var item_id := str(item.get("id", ""))
	var supply: float = automation.call("trash_supply_per_second")
	# Las frutas no se simulan: alargar su efecto no rinde en el modelo.
	if item_id == "fruit_duration":
		return false
	# El modelo ya supone que el jugador encadena el combo dentro de cada bolsa.
	if item_id == "combo_window":
		return false
	if item_id == "compost":
		var units: float = automation.call("compost_units_per_second")
		return units < supply * 1.2
	if str(item.get("kind", "")) == "helper":
		var capacity := 0.0
		for helper_id: String in automation.call("helper_ids"):
			capacity += float(automation.call("helper_capacity_per_second", helper_id, int(state.call("upgrade_level", helper_id))))
		return capacity < supply * HELPER_SUPPLY_SHARE
	return true


func _next_cost(item_id: String) -> float:
	if item_id == "tree":
		var planted := (state.get("planted_trees") as Array).size()
		if planted >= int(data.call("balance", "planting.max_trees", 0)):
			return INF
		return economy.call("tree_cost", planted)
	if item_id.begins_with("build:"):
		var building_id := item_id.substr(6)
		return economy.call("building_cost", building_id, int(state.call("building_count", building_id)))
	if item_id.begins_with("bup:"):
		var entry: Dictionary = (state.get("buildings") as Array)[int(item_id.substr(4))]
		var cost := float(economy.call("building_upgrade_cost", str(entry.get("id", "")), int(entry.get("level", 1))))
		return cost if cost >= 0.0 else INF
	return economy.call("upgrade_cost", item_id, int(state.call("upgrade_level", item_id)))


func _can_plant(cost: float) -> bool:
	return cost <= float(state.get("money")) * TREE_BUDGET_SHARE or cost <= float(state.get("money")) and (state.get("planted_trees") as Array).size() < 3


func _register_purchase(time: float) -> void:
	var gap := time - last_purchase_time
	gaps.append(gap)
	max_gap_by_cycle[max_gap_by_cycle.size() - 1] = maxf(max_gap_by_cycle[max_gap_by_cycle.size() - 1], gap)
	last_purchase_time = time
	purchases_this_minute += 1


## Segundos hasta poder pagar la compra más barata al ritmo de ingreso del último minuto.
func _seconds_to_next_purchase() -> float:
	var cheapest := INF
	for item: Dictionary in _purchasables():
		cheapest = minf(cheapest, _next_cost(str(item.get("id", ""))))
	var money: float = state.get("money")
	if cheapest <= money:
		return 0.0
	var rate := 0.0
	for key: String in minute_income:
		rate += float(minute_income[key])
	rate /= 60.0
	return (cheapest - money) / rate if rate > 0.0 else INF


# --- Renacer -------------------------------------------------------------

func _rebirth(time: float) -> void:
	progression.call("evaluate", true)
	# El bioma desbloqueado menos restaurado (más Semillas); a igualdad, el más avanzado.
	var target := str(state.get("current_biome"))
	var best_count := 1 << 30
	var counts: Dictionary = state.get("biome_restore_counts")
	for biome_id: String in data.call("biome_ids"):
		if not (state.get("biomes_unlocked") as Array).has(biome_id):
			continue
		var count := int(counts.get(biome_id, 0)) + (1 if biome_id == str(state.get("current_biome")) else 0)
		if count <= best_count:
			best_count = count
			target = biome_id
	var gained: int = progression.call("perform_rebirth", target)
	if gained < 0:
		return
	seeds_by_rebirth.append(gained)
	data.call("set_biome", target)
	rebirth_minutes.append(time / 60.0)
	max_gap_by_cycle.append(0.0)
	idle_minutes_by_cycle.append(0)
	last_purchase_time = time
	_spend_seeds()
	if talents_done_minute < 0.0 and _talents_complete():
		talents_done_minute = time / 60.0
	_start_cycle()


func _talents_complete() -> bool:
	for talent: Dictionary in data.get("talents"):
		var talent_id := str(talent.get("id", ""))
		if int(state.call("talent_rank", talent_id)) < int(economy.call("talent_max_rank", talent_id)):
			return false
	return true


func _spend_seeds() -> void:
	var bought := true
	while bought:
		bought = false
		var best_id := ""
		var best_cost := 1 << 30
		for talent: Dictionary in data.get("talents"):
			var talent_id := str(talent.get("id", ""))
			if not str(progression.call("talent_block_reason", talent_id)).is_empty():
				continue
			var cost: int = economy.call("talent_cost", talent_id, int(state.call("talent_rank", talent_id)))
			if cost > 0 and cost < best_cost:
				best_cost = cost
				best_id = talent_id
		if not best_id.is_empty() and bool(progression.call("buy_talent", best_id)):
			bought = true


# --- Salida --------------------------------------------------------------

func _csv_header() -> String:
	var columns: Array[String] = ["minute", "biome", "cycle", "money", "cycle_money", "lifetime_money", "income_per_minute",
		"player_share", "helpers_share", "compost_share", "passive_share", "restoration_percent", "active_trash",
		"upgrade_levels", "automation_levels", "trees", "purchases", "seconds_to_next_purchase",
		"value_multiplier", "seeds", "seeds_lifetime", "talent_ranks", "rebirths", "photos"]
	for item: Dictionary in data.get("upgrades"):
		columns.append("lvl_" + str(item.get("id", "")))
	for item: Dictionary in data.get("automation"):
		columns.append("lvl_" + str(item.get("id", "")))
	columns.append("buildings")
	columns.append("building_levels")
	return ",".join(columns)


func _csv_row(time: float) -> String:
	var income := 0.0
	for key: String in minute_income:
		income += float(minute_income[key])
	var next_purchase := _seconds_to_next_purchase()
	if next_purchase == INF:
		idle_minutes_by_cycle[idle_minutes_by_cycle.size() - 1] += 1
	var upgrade_levels := 0
	for item: Dictionary in data.get("upgrades"):
		upgrade_levels += int(state.call("upgrade_level", str(item.get("id", ""))))
	var automation_levels := 0
	for item: Dictionary in data.get("automation"):
		automation_levels += int(state.call("upgrade_level", str(item.get("id", ""))))
	var values: Array[String] = [
		"%d" % int(time / 60.0), str(state.get("current_biome")), "%d" % (int(state.get("prestige_count")) + 1),
		"%.2f" % float(state.get("money")), "%.2f" % float(state.get("cycle_money_earned")), "%.2f" % float(state.get("lifetime_money")),
		"%.2f" % income, _share("player", income), _share("helpers", income), _share("compost", income), _share("passive", income),
		"%d" % int(progression.call("restoration_percent")), "%d" % int(active_trash),
		"%d" % upgrade_levels, "%d" % automation_levels, "%d" % (state.get("planted_trees") as Array).size(),
		"%d" % purchases_this_minute, "%.0f" % minf(99999.0, next_purchase),
		"%.3f" % float(economy.call("current_stat", "value_multiplier")),
		"%d" % int(state.get("seeds")), "%d" % int(state.get("seeds_lifetime")), "%d" % int(state.call("talent_ranks_total")),
		"%d" % int(state.get("prestige_count")), "%d" % (state.get("species_photographed") as Array).size(),
	]
	for item: Dictionary in data.get("upgrades"):
		values.append("%d" % int(state.call("upgrade_level", str(item.get("id", "")))))
	for item: Dictionary in data.get("automation"):
		values.append("%d" % int(state.call("upgrade_level", str(item.get("id", "")))))
	values.append("%d" % (state.get("buildings") as Array).size())
	values.append("%d" % int(automation.call("building_levels")))
	return ",".join(values)


func _share(key: String, income: float) -> String:
	return "%.3f" % (float(minute_income[key]) / income if income > 0.0 else 0.0)


func _write_csv(rows: Array[String]) -> void:
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		printerr("No se pudo escribir ", out_path)
		return
	file.store_string("\n".join(rows) + "\n")
	file.close()


func _print_summary(time: float) -> void:
	print("Simulación: %.1f h · CSV en %s" % [time / 3600.0, ProjectSettings.globalize_path(out_path)])
	var previous := 0.0
	for index in range(rebirth_minutes.size()):
		print("  Renacer %d al minuto %.1f (ciclo de %.1f min) · +%d Semillas" % [index + 1, rebirth_minutes[index], rebirth_minutes[index] - previous, seeds_by_rebirth[index] if index < seeds_by_rebirth.size() else 0])
		previous = rebirth_minutes[index]
	for index in range(max_gap_by_cycle.size()):
		print("  Ciclo %d: mayor espera entre compras %.0f s · minutos con todo al máximo: %d" % [index + 1, max_gap_by_cycle[index], idle_minutes_by_cycle[index]])
	var sorted_gaps := gaps.duplicate()
	sorted_gaps.sort()
	if not sorted_gaps.is_empty():
		print("  Esperas entre compras: mediana %.0f s · p95 %.0f s" % [sorted_gaps[int(sorted_gaps.size() * 0.5)], sorted_gaps[int(sorted_gaps.size() * 0.95)]])
	var income := 0.0
	for key: String in total_income:
		income += float(total_income[key])
	for key: String in total_income:
		print("  Ingreso de %s: %.0f%%" % [key, float(total_income[key]) / maxf(1.0, income) * 100.0])
	print("  Semillas totales: %d · talentos: %d · fotos: %d · dinero total: %s" % [int(state.get("seeds_lifetime")), int(state.call("talent_ranks_total")), (state.get("species_photographed") as Array).size(), economy.call("format_money", float(state.get("lifetime_money")))])
	if not boss_minutes.is_empty():
		var fights: Array[String] = []
		for minutes in boss_minutes:
			fights.append("%.1f" % minutes)
		print("  Peleas con jefes (min desde que aparece hasta vencerlo): %s" % ", ".join(fights))
	print("  Árbol de talentos completo: %s" % ("minuto %.0f" % talents_done_minute if talents_done_minute >= 0.0 else "no en esta corrida"))
	_print_multiplier_breakdown()


## Cuánto aporta cada fuente al multiplicador final de un residuo recogido por el jugador
## (en escala logarítmica: así se ve si alguna domina).
func _print_multiplier_breakdown() -> void:
	var upgrade_factor := 1.0
	for item: Dictionary in data.get("upgrades"):
		for effect: Dictionary in item.get("effects", []):
			if str(effect.get("stat", "")) != "value_multiplier":
				continue
			var level := int(state.call("upgrade_level", str(item.get("id", ""))))
			var amount := float(effect.get("value", 1.0))
			match str(effect.get("op", "")):
				"mult":
					upgrade_factor *= pow(amount, level)
				"milestone":
					upgrade_factor *= pow(amount, floori(float(level) / float(maxi(1, int(effect.get("every", 1))))))
				"add":
					var base := maxf(0.01, float(data.call("base_stat", "value_multiplier")))
					upgrade_factor *= (base + amount * level) / base
	var factors := {
		"mejora Valor de reciclaje": upgrade_factor,
		"talentos y especies (%)": float(economy.call("current_stat", "value_multiplier")) / upgrade_factor,
		"bioma": float(economy.call("biome_value_multiplier")),
		"combo y crítico": _player_bonus(),
		"zonas, raros y noche": _average_raw_reward() / maxf(0.01, float(data.call("average_reward", data.call("day_waste_types")))),
	}
	var total_log := 0.0
	for key: String in factors:
		total_log += log(maxf(1.0, float(factors[key])))
	print("  Multiplicador final ×%.1f, repartido (escala log):" % exp(total_log))
	_max_multiplier_share = 0.0
	for key: String in factors:
		var share := log(maxf(1.0, float(factors[key]))) / maxf(0.0001, total_log)
		_max_multiplier_share = maxf(_max_multiplier_share, share)
		print("    %s ×%.2f → %.0f%%" % [key, float(factors[key]), share * 100.0])
