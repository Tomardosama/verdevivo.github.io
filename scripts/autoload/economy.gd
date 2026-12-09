extends Node
## Autoload Economy: precios, stats derivados de mejoras, ingresos y formato de números.
## El dinero se maneja como float (doble precisión): llega hasta ~1e308 sin desbordar.

const BUY_MAX: int = -1
const UNLIMITED_LEVELS: int = 1_000_000
const SUFFIXES: Array[String] = ["", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc"]


# --- Precios -------------------------------------------------------------

func upgrade_cost(upgrade_id: String, level: int) -> float:
	var upgrade := GameData.get_purchasable(upgrade_id)
	return float(upgrade.get("base_cost", 0.0)) * pow(_growth(upgrade), level)


## Coste de comprar `count` niveles seguidos empezando en `level` (suma geométrica).
func bulk_cost(upgrade_id: String, level: int, count: int) -> float:
	if count <= 0:
		return 0.0
	var upgrade := GameData.get_purchasable(upgrade_id)
	var growth := _growth(upgrade)
	var first := upgrade_cost(upgrade_id, level)
	if is_equal_approx(growth, 1.0):
		return first * count
	return first * (pow(growth, count) - 1.0) / (growth - 1.0)


func remaining_levels(upgrade_id: String, level: int) -> int:
	var max_level := int(GameData.get_purchasable(upgrade_id).get("max_level", -1))
	if max_level < 0:
		return UNLIMITED_LEVELS
	return maxi(0, max_level - level)


func is_maxed(upgrade_id: String, level: int) -> bool:
	return remaining_levels(upgrade_id, level) <= 0


## Cuántos niveles se pueden pagar con `money`, respetando el nivel máximo.
func max_affordable(upgrade_id: String, level: int, money: float) -> int:
	var remaining := remaining_levels(upgrade_id, level)
	var first := upgrade_cost(upgrade_id, level)
	if remaining <= 0 or first <= 0.0 or money < first:
		return 0
	var growth := _growth(GameData.get_purchasable(upgrade_id))
	var count: int
	if is_equal_approx(growth, 1.0):
		count = int(floor(money / first))
	else:
		count = int(floor(log(money * (growth - 1.0) / first + 1.0) / log(growth)))
	count = clampi(count, 0, remaining)
	# Corrige errores de redondeo de la fórmula cerrada.
	while count > 0 and bulk_cost(upgrade_id, level, count) > money:
		count -= 1
	while count < remaining and bulk_cost(upgrade_id, level, count + 1) <= money:
		count += 1
	return count


## Cantidad que se compraría ahora con el modo dado (1, 10 o BUY_MAX). 0 = no alcanza.
func resolve_quantity(upgrade_id: String, level: int, money: float, mode: int) -> int:
	var remaining := remaining_levels(upgrade_id, level)
	if remaining <= 0:
		return 0
	if mode == BUY_MAX:
		return max_affordable(upgrade_id, level, money)
	var quantity := mini(maxi(mode, 1), remaining)
	return quantity if bulk_cost(upgrade_id, level, quantity) <= money else 0


## Cantidad a mostrar en el botón aunque no alcance el dinero.
func display_quantity(upgrade_id: String, level: int, money: float, mode: int) -> int:
	var remaining := remaining_levels(upgrade_id, level)
	if remaining <= 0:
		return 0
	if mode == BUY_MAX:
		return maxi(1, max_affordable(upgrade_id, level, money))
	return mini(maxi(mode, 1), remaining)


# --- Stats derivados -----------------------------------------------------

## Valor de un stat: (base + Σadd) × Πmult × (1 + Σpercent). "milestone" multiplica
## por su valor cada `every` niveles.
## Suman mejoras/automatización (por nivel), talentos (por rango) y los bonos de
## las especies fotografiadas (una vez cada una, escalados por species_bonus_multiplier).
func stat_value(stat: String, levels: Dictionary) -> float:
	var totals := {"add": 0.0, "mult": 1.0, "percent": 0.0}
	for upgrade in GameData.purchasables:
		_accumulate(totals, upgrade.get("effects", []), stat, int(levels.get(upgrade.get("id", ""), 0)))
	for talent in GameData.talents:
		_accumulate(totals, talent.get("effects", []), stat, int(GameState.talents.get(talent.get("id", ""), 0)))
	# Frutas de la cesta: efectos temporales activos.
	for fruit_id: Variant in GameState.active_boosts:
		if float(GameState.active_boosts[fruit_id]) > 0.0:
			_accumulate(totals, GameData.get_fruit(str(fruit_id)).get("effects", []), stat, 1)
	if not GameState.species_photographed.is_empty() and stat != "species_bonus_multiplier":
		var bonus_scale := species_bonus_scale()
		for species_id in GameState.species_photographed:
			var bonus: Dictionary = GameData.get_species(species_id).get("bonus", {})
			if str(bonus.get("stat", "")) != stat:
				continue
			var scaled := bonus.duplicate()
			if str(scaled.get("op", "")) != "mult":
				scaled["value"] = float(scaled.get("value", 0.0)) * bonus_scale
			_accumulate(totals, [scaled], stat, 1)
	return (GameData.base_stat(stat) + float(totals["add"])) * float(totals["mult"]) * (1.0 + float(totals["percent"]))


func current_stat(stat: String) -> float:
	return stat_value(stat, GameState.upgrades)


## Multiplicador de los bonos de especies (talento Red de guardaparques).
func species_bonus_scale() -> float:
	return stat_value("species_bonus_multiplier", GameState.upgrades)


func _accumulate(totals: Dictionary, effects: Variant, stat: String, level: int) -> void:
	if level <= 0 or not effects is Array:
		return
	for effect_value: Variant in effects:
		if not effect_value is Dictionary:
			continue
		var effect: Dictionary = effect_value
		if str(effect.get("stat", "")) != stat:
			continue
		var amount := float(effect.get("value", 0.0))
		match str(effect.get("op", "add")):
			"mult":
				totals["mult"] = float(totals["mult"]) * pow(amount, level)
			"milestone":
				# ×value cada `every` niveles (hitos): 10 niveles = un salto, no un interés compuesto.
				var every := maxi(1, int(effect.get("every", 10)))
				totals["mult"] = float(totals["mult"]) * pow(amount, floori(float(level) / float(every)))
			"percent":
				totals["percent"] = float(totals["percent"]) + amount * level
			_:
				totals["add"] = float(totals["add"]) + amount * level


## Valor del stat principal de una mejora si tuviera `level` niveles.
func upgrade_display_value(upgrade_id: String, level: int) -> float:
	var upgrade := GameData.get_purchasable(upgrade_id)
	var display: Dictionary = upgrade.get("display", {})
	var levels := GameState.upgrades.duplicate()
	levels[upgrade_id] = level
	return stat_value(str(display.get("stat", "")), levels)


func format_upgrade_value(upgrade_id: String, value: float) -> String:
	var display: Dictionary = GameData.get_purchasable(upgrade_id).get("display", {})
	if str(display.get("format", "")) == "toggle":
		return tr("Comprada") if value >= 1.0 else tr("Sin comprar")
	if str(display.get("format", "")) == "days":
		var text := format_clock(value * day_cycle_seconds())
		if value >= 1.0:
			text += tr(" · %s días") % String.num(snappedf(value, 0.1), 1)
		return text
	var decimals := int(display.get("decimals", 0))
	var number := str(int(round(value))) if decimals <= 0 else String.num(value, decimals)
	return "%s%s%s" % [display.get("prefix", ""), number, tr(str(display.get("suffix", "")))]


# --- Ingresos ------------------------------------------------------------

func biome_value_multiplier() -> float:
	return float(GameData.biome.get("value_multiplier", 1.0))


## Multiplicador total de lo que se recicla: mejoras/talentos/especies × bioma.
func income_multiplier() -> float:
	return current_stat("value_multiplier") * biome_value_multiplier()


func deposit_value(raw_reward: float) -> float:
	return raw_reward * income_multiplier()


## Multiplicador de recolección manual por combo: 1 + step × (recogidas seguidas − 1), con tope.
func combo_multiplier(combo_count: int) -> float:
	var step := float(GameData.balance("combo.step", 0.0))
	var cap := maxf(1.0, current_stat("combo_max_multiplier"))
	return clampf(1.0 + step * maxi(combo_count - 1, 0), 1.0, cap)


## Coste del próximo árbol plantado: base × growth^árboles_ya_plantados × talentos.
func tree_cost(planted: int) -> float:
	var base := float(GameData.balance("planting.base_cost", 0.0)) * pow(maxf(1.0, float(GameData.balance("planting.growth", 1.0))), planted)
	return base * current_stat("tree_cost_multiplier")


# --- Construcciones -------------------------------------------------------

## Coste de levantar la construcción número `built` + 1: base × cost_growth^ya_construidas.
func building_cost(building_id: String, built: int) -> float:
	var definition := GameData.get_building(building_id)
	return float(definition.get("base_cost", 0.0)) * pow(maxf(1.0, float(definition.get("cost_growth", 1.0))), maxi(0, built))


## Coste de pasar del nivel `level` al siguiente; -1 si ya está al máximo.
func building_upgrade_cost(building_id: String, level: int) -> float:
	var definition := GameData.get_building(building_id)
	if level >= int(definition.get("max_level", 1)):
		return -1.0
	return float(definition.get("upgrade_base_cost", 0.0)) * pow(maxf(1.0, float(definition.get("upgrade_growth", 1.0))), maxi(0, level - 1))


# --- Renacer y talentos --------------------------------------------------

## Semillas al renacer, por lo logrado en el ciclo (no por el dinero):
## - restaurar el bioma: restore_seeds × seed_multiplier del bioma × repeat_factor^(veces ya restaurado);
## - la primera vez que se restaura ese bioma: + first_restore_bonus;
## - jefes y fragmentos derrotados: su reward_seeds × el mismo repeat_factor^n;
## - especies fotografiadas por primera vez en el ciclo: seeds_per_new_photo cada una.
## El total se multiplica por los talentos (seed_multiplier) y nunca baja de min_seeds.
func cycle_seeds() -> Dictionary:
	var biome_id := GameState.current_biome
	var times := int(GameState.biome_restore_counts.get(biome_id, 0))
	## Repetir un bioma rinde menos, pero nunca baja de repeat_floor: así los ciclos tardíos siguen sumando.
	var repeat := pow(clampf(float(GameData.balance("rebirth.repeat_factor", 0.5)), 0.0, 1.0), times)
	if times > 0:
		repeat = maxf(repeat, clampf(float(GameData.balance("rebirth.repeat_floor", 0.0)), 0.0, 1.0))
	var restore := float(GameData.balance("rebirth.restore_seeds", 4.0)) * float(GameData.biome.get("seed_multiplier", 1.0)) * repeat
	var first := float(GameData.balance("rebirth.first_restore_bonus", 0.0)) if times == 0 else 0.0
	var bosses := 0.0
	for boss_id: Variant in GameState.boss_state:
		var state: Variant = GameState.boss_state[boss_id]
		if state is Dictionary and bool((state as Dictionary).get("defeated", false)):
			bosses += float(GameData.get_boss(str(boss_id)).get("reward_seeds", 0)) * repeat
	var photos := float(GameData.balance("rebirth.seeds_per_new_photo", 1.0)) * GameState.cycle_new_photos
	var multiplier := current_stat("seed_multiplier")
	var total := int(floor((restore + first + bosses + photos) * multiplier + 0.0001))
	return {
		"restore": restore, "first": first, "bosses": bosses, "photos": photos,
		"multiplier": multiplier, "times_restored": times,
		"total": maxi(int(GameData.balance("rebirth.min_seeds", 1)), total),
	}


func talent_max_rank(talent_id: String) -> int:
	return (GameData.get_talent(talent_id).get("costs", []) as Array).size()


## Coste en Semillas del rango siguiente; -1 si ya está al máximo.
func talent_cost(talent_id: String, current_rank: int) -> int:
	var costs: Array = GameData.get_talent(talent_id).get("costs", [])
	if current_rank < 0 or current_rank >= costs.size():
		return -1
	return int(costs[current_rank])


# --- Formato -------------------------------------------------------------

## 999 → "999", 1234 → "1.23K", 4.56e6 → "4.56M"; pasados los sufijos, notación científica.
func format_number(value: float) -> String:
	if is_nan(value):
		return "0"
	if is_inf(value):
		return "∞"
	var sign_text := "-" if value < 0.0 else ""
	var magnitude := absf(value)
	if magnitude < 1000.0:
		return sign_text + str(int(floor(magnitude)))
	var tier := int(floor(log(magnitude) / log(10.0) / 3.0))
	var mantissa := magnitude / pow(1000.0, tier)
	if mantissa >= 999.995:
		tier += 1
		mantissa /= 1000.0
	if tier < SUFFIXES.size():
		return "%s%.2f%s" % [sign_text, mantissa, SUFFIXES[tier]]
	var exponent := int(floor(log(magnitude) / log(10.0)))
	var scientific := magnitude / pow(10.0, exponent)
	if scientific >= 9.995:
		exponent += 1
		scientific /= 10.0
	return "%s%.2fe%d" % [sign_text, scientific, exponent]


func format_money(value: float) -> String:
	return "$" + format_number(value)


## Tasas por segundo: con decimales cuando son chicas ("+$0.42/s", "+$12.5/s", "+$1.23K/s").
func format_rate(per_second: float) -> String:
	var text: String
	if absf(per_second) < 10.0:
		text = String.num(per_second, 2)
	elif absf(per_second) < 1000.0:
		text = String.num(per_second, 1)
	else:
		text = format_number(per_second)
	return "+$%s/s" % text


## "2 h 05 min", "12 min", "45 s".
func format_duration(seconds: float) -> String:
	var total := int(seconds)
	var hours := int(total / 3600.0)
	var minutes := int((total % 3600) / 60.0)
	if hours > 0:
		return "%d h %02d min" % [hours, minutes]
	if minutes > 0:
		return "%d min" % minutes
	return "%d s" % total


## "45 s", "3:20 min": para duraciones cortas donde importan los segundos.
func format_clock(seconds: float) -> String:
	var total := int(ceil(seconds))
	if total < 60:
		return "%d s" % total
	return "%d:%02d min" % [int(total / 60.0), total % 60]


## Un día completo (día + noche) con las mejoras actuales, en segundos.
func day_cycle_seconds() -> float:
	return current_stat("day_duration") + current_stat("night_duration")


## Cuánto dura el efecto de una fruta: `fruit_days` días completos.
func fruit_duration_seconds() -> float:
	return maxf(1.0, current_stat("fruit_days") * day_cycle_seconds())


func _growth(upgrade: Dictionary) -> float:
	return maxf(1.0, float(upgrade.get("growth", 1.15)))
