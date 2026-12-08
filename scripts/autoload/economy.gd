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

## Valor de un stat: (base + suma de efectos "add") × producto de efectos "mult".
func stat_value(stat: String, levels: Dictionary) -> float:
	var additive := 0.0
	var multiplier := 1.0
	for upgrade in GameData.purchasables:
		var level := int(levels.get(upgrade.get("id", ""), 0))
		if level <= 0:
			continue
		for effect_value: Variant in upgrade.get("effects", []):
			var effect: Dictionary = effect_value
			if str(effect.get("stat", "")) != stat:
				continue
			var amount := float(effect.get("value", 0.0))
			match str(effect.get("op", "add")):
				"mult":
					multiplier *= pow(amount, level)
				_:
					additive += amount * level
	return (GameData.base_stat(stat) + additive) * multiplier


func current_stat(stat: String) -> float:
	return stat_value(stat, GameState.upgrades)


## Valor del stat principal de una mejora si tuviera `level` niveles.
func upgrade_display_value(upgrade_id: String, level: int) -> float:
	var upgrade := GameData.get_purchasable(upgrade_id)
	var display: Dictionary = upgrade.get("display", {})
	var levels := GameState.upgrades.duplicate()
	levels[upgrade_id] = level
	return stat_value(str(display.get("stat", "")), levels)


func format_upgrade_value(upgrade_id: String, value: float) -> String:
	var display: Dictionary = GameData.get_purchasable(upgrade_id).get("display", {})
	var decimals := int(display.get("decimals", 0))
	var number := str(int(round(value))) if decimals <= 0 else String.num(value, decimals)
	return "%s%s%s" % [display.get("prefix", ""), number, tr(str(display.get("suffix", "")))]


# --- Ingresos ------------------------------------------------------------

func deposit_value(raw_reward: float) -> float:
	return raw_reward * current_stat("value_multiplier")


## Multiplicador de recolección manual por combo: 1 + step × (recogidas seguidas − 1), con tope.
func combo_multiplier(combo_count: int) -> float:
	var step := float(GameData.balance("combo.step", 0.0))
	var cap := float(GameData.balance("combo.max_multiplier", 1.0))
	return clampf(1.0 + step * maxi(combo_count - 1, 0), 1.0, cap)


## Coste del próximo árbol plantado: base × growth^árboles_ya_plantados.
func tree_cost(planted: int) -> float:
	return float(GameData.balance("planting.base_cost", 0.0)) * pow(maxf(1.0, float(GameData.balance("planting.growth", 1.0))), planted)


func prestige_money_reward(prestige_count: int) -> float:
	return float(GameData.balance("prestige.money_reward_per_prestige", 0.0)) * prestige_count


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


func _growth(upgrade: Dictionary) -> float:
	return maxf(1.0, float(upgrade.get("growth", 1.15)))
