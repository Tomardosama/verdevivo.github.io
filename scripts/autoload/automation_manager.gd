extends Node
## Autoload AutomationManager: producción idle (ingreso por restauración, compostadora,
## estimación de voluntarios/drones) y cálculo del progreso offline.
## Los actores visibles (voluntarios, drones) los crea main.gd; aquí solo hay reglas.

signal passive_income_paid(amount: float)

## Lo activa la escena de juego; en tests y menús no se produce nada.
var running: bool = false

var _pending_income: float = 0.0
var _tick_timer: float = 0.0


func _process(delta: float) -> void:
	if not running:
		return
	_pending_income += passive_income_per_second() * delta
	_pending_income += process_compost(delta)
	_tick_timer += delta
	if _tick_timer >= float(GameData.balance("passive_income.tick_seconds", 1.0)):
		_tick_timer = 0.0
		if _pending_income > 0.0:
			GameState.add_money(_pending_income)
			passive_income_paid.emit(_pending_income)
			_pending_income = 0.0


# --- Ingreso por restauración (ecoturismo, bonos de carbono) --------------

func passive_income_per_second() -> float:
	var per_percent := float(GameData.balance("passive_income.per_restoration_percent", 0.0))
	var tree_bonus := float(GameData.balance("passive_income.bonus_per_planted_tree", 0.0)) * GameState.planted_trees.size()
	var multiplier := Economy.current_stat("passive_multiplier") * Economy.biome_value_multiplier()
	return ProgressionManager.restoration_percent() * per_percent * (1.0 + tree_bonus) * multiplier


# --- Reaparición de residuos ---------------------------------------------

## Segundos entre residuos nuevos: un bosque más sano ensucia menos.
func respawn_interval(percent: int) -> float:
	var respawn: Dictionary = GameData.biome.get("respawn", {})
	var at_zero := float(respawn.get("interval_at_0", 5.0))
	var at_full := float(respawn.get("interval_at_100", 15.0))
	return lerpf(at_zero, at_full, clampf(percent / 100.0, 0.0, 1.0))


func trash_supply_per_second() -> float:
	var interval := respawn_interval(ProgressionManager.restoration_percent())
	return 1.0 / interval if interval > 0.0 else 0.0


# --- Ayudantes (voluntarios, drones) -------------------------------------

func helper_config(automation_id: String) -> Dictionary:
	return GameData.get_automation(automation_id).get("helper", {})


func helper_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry in GameData.automation:
		if str(entry.get("kind", "")) == "helper":
			ids.append(str(entry.get("id", "")))
	return ids


## Carga de un ayudante: la del JSON + talento Bolsas grandes.
func helper_capacity(automation_id: String) -> int:
	return maxi(1, int(helper_config(automation_id).get("capacity", 1)) + int(Economy.current_stat("helper_capacity_bonus")))


func helper_speed(automation_id: String) -> float:
	return float(helper_config(automation_id).get("speed", 2.0)) * maxf(0.1, Economy.current_stat("helper_speed_multiplier"))


## Residuos por segundo que podrían juntar `level` ayudantes sin falta de basura.
func helper_capacity_per_second(automation_id: String, level: int) -> float:
	var config := helper_config(automation_id)
	var speed_factor := maxf(0.1, Economy.current_stat("helper_speed_multiplier"))
	var trip := maxf(1.0, float(config.get("estimated_trip_seconds", 30.0)) / speed_factor)
	return level * helper_capacity(automation_id) / trip


func average_helper_reward() -> float:
	return GameData.average_reward(GameData.day_waste_types()) * Economy.income_multiplier()


## Ingreso estimado de un tipo de ayudante, limitado por la basura que aparece.
func helper_income_per_second(automation_id: String, level: int) -> float:
	var items := minf(helper_capacity_per_second(automation_id, level), trash_supply_per_second())
	var factor := float(helper_config(automation_id).get("value_factor", 1.0))
	return items * average_helper_reward() * factor


## Todos los ayudantes juntos compiten por la misma basura.
func helpers_income_per_second() -> float:
	var capacity := 0.0
	for automation_id in helper_ids():
		capacity += helper_capacity_per_second(automation_id, GameState.upgrade_level(automation_id))
	return minf(capacity, trash_supply_per_second()) * average_helper_reward()


# --- Compostadora --------------------------------------------------------

func compost_config() -> Dictionary:
	return GameData.get_automation("compost").get("processor", {})


func compost_units_per_second(level: int = -1) -> float:
	var effective_level := GameState.upgrade_level("compost") if level < 0 else level
	return effective_level * float(compost_config().get("units_per_second_per_level", 0.0))


func compost_value_per_unit() -> float:
	return float(compost_config().get("value_per_unit", 0.0)) * Economy.current_stat("compost_value_multiplier") * Economy.income_multiplier()


## Producción potencial de la compostadora a un nivel dado (si tiene material).
func compost_income_per_second(level: int = -1) -> float:
	return compost_units_per_second(level) * compost_value_per_unit()


## Consume material del stock y devuelve el dinero producido en `delta` segundos.
func process_compost(delta: float) -> float:
	var units := minf(GameState.compost_stock, compost_units_per_second() * delta)
	if units <= 0.0:
		return 0.0
	GameState.compost_stock -= units
	return units * compost_value_per_unit()


# --- Totales y producción por automatización -----------------------------

func total_income_per_second() -> float:
	var compost := compost_income_per_second() if GameState.compost_stock > 0.0 else 0.0
	return passive_income_per_second() + helpers_income_per_second() + compost


## Producción por segundo que mostraría una automatización con `level` niveles.
func production_per_second(automation_id: String, level: int) -> float:
	match str(GameData.get_automation(automation_id).get("kind", "")):
		"helper":
			return helper_income_per_second(automation_id, level)
		"processor":
			return compost_income_per_second(level)
		_:
			return 0.0


# --- Progreso offline ----------------------------------------------------

func offline_cap_seconds() -> float:
	return Economy.current_stat("offline_cap_hours") * 3600.0


## Calcula (sin aplicar) lo ganado durante `elapsed_seconds` con el juego cerrado.
func compute_offline(elapsed_seconds: float) -> Dictionary:
	var cap := offline_cap_seconds()
	var seconds := clampf(elapsed_seconds, 0.0, cap)
	var efficiency := offline_efficiency()
	var compost_units := minf(GameState.compost_stock, compost_units_per_second() * seconds)
	var passive := passive_income_per_second() * seconds * efficiency
	var helpers := helpers_income_per_second() * seconds * efficiency
	var compost := compost_units * compost_value_per_unit() * efficiency
	return {
		"elapsed_seconds": elapsed_seconds,
		"counted_seconds": seconds,
		"capped": elapsed_seconds > cap,
		"passive": passive,
		"helpers": helpers,
		"compost": compost,
		"compost_units": compost_units,
		"total": passive + helpers + compost,
	}


## Eficiencia offline (base 80%, sube con especies y talentos), con tope del 100%.
func offline_efficiency() -> float:
	return clampf(Economy.current_stat("offline_efficiency"), 0.0, 1.0)


func apply_offline(report: Dictionary) -> void:
	GameState.compost_stock = maxf(0.0, GameState.compost_stock - float(report.get("compost_units", 0.0)))
	GameState.add_money(float(report.get("total", 0.0)))


## Segundos desde el último guardado, o 0 si no hay guardado previo o el reloj retrocedió.
func seconds_since_last_save() -> float:
	if GameState.last_saved_unix <= 0:
		return 0.0
	return maxf(0.0, Time.get_unix_time_from_system() - GameState.last_saved_unix)
