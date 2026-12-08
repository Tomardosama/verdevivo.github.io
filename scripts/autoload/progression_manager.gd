extends Node
## Autoload ProgressionManager: restauración, especies, zonas y logros.
## Lee las definiciones de GameData y persiste lo desbloqueado en GameState.

signal species_unlocked(species: Dictionary)
signal zone_unlocked(zone: Dictionary)
signal achievement_unlocked(achievement: Dictionary)


func total_trash() -> int:
	return int(GameData.biome.get("trash_target", 0))


func restoration_percent() -> int:
	var total := total_trash()
	if total <= 0:
		return 100
	return mini(100, int(round(float(GameState.cycle_trash_collected) / float(total) * 100.0)))


## Desbloquea todo lo que ya cumpla su condición. Con `silent` no emite señales
## (se usa al cargar, para no repetir avisos de cosas ya conseguidas).
func evaluate(silent: bool = false) -> void:
	var percent := restoration_percent()
	for species in GameData.species:
		var species_id := str(species.get("id", ""))
		if percent >= int(species.get("unlock_percent", 0)) and not GameState.species_unlocked.has(species_id):
			GameState.species_unlocked.append(species_id)
			if not silent:
				species_unlocked.emit(species)
	for zone in GameData.zones():
		var zone_id := str(zone.get("id", ""))
		var required := int(zone.get("unlock_percent", 0))
		if percent >= required and not GameState.unlocked_zones.has(zone_id):
			GameState.unlocked_zones.append(zone_id)
			if not silent and required > 0:
				zone_unlocked.emit(zone)
	for achievement in GameData.achievements:
		var achievement_id := str(achievement.get("id", ""))
		if GameState.achievements.has(achievement_id):
			continue
		if condition_met(achievement.get("condition", {}), percent):
			GameState.achievements.append(achievement_id)
			if not silent:
				achievement_unlocked.emit(achievement)


func unlocked_species_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for species in GameData.species:
		if GameState.species_unlocked.has(str(species.get("id", ""))):
			result.append(species)
	return result


func is_zone_unlocked(zone_id: String) -> bool:
	return GameState.unlocked_zones.has(zone_id)


func achievement_count() -> int:
	return GameState.achievements.size()


func achievement_total() -> int:
	return GameData.achievements.size()


## ¿Ya se puede comprar esta automatización? (condición "unlock" en automation.json)
func is_purchasable_unlocked(purchasable_id: String) -> bool:
	var unlock: Dictionary = GameData.get_purchasable(purchasable_id).get("unlock", {})
	return unlock.is_empty() or GameState.upgrade_level(purchasable_id) > 0 or condition_met(unlock, restoration_percent())


func condition_text(condition: Dictionary) -> String:
	var value := float(condition.get("value", 0))
	match str(condition.get("type", "")):
		"restoration_percent":
			return tr("Se desbloquea al %d%% de restauración") % int(value)
		"lifetime_trash":
			return tr("Se desbloquea al recoger %d residuos") % int(value)
		"lifetime_money":
			return tr("Se desbloquea al ganar %s en total") % Economy.format_money(value)
		"prestige_count":
			return tr("Se desbloquea tras %d prestigios") % int(value)
		_:
			return tr("Bloqueado")


func condition_met(condition: Dictionary, percent: int) -> bool:
	var target := float(condition.get("value", 0))
	match str(condition.get("type", "")):
		"restoration_percent":
			return percent >= target
		"prestige_count":
			return GameState.prestige_count >= target
		"lifetime_trash":
			return GameState.lifetime_trash >= target
		"lifetime_money":
			return GameState.lifetime_money >= target
		"species_count":
			return GameState.species_unlocked.size() >= target
		_:
			push_warning("ProgressionManager: tipo de condición desconocido '%s'." % condition.get("type", ""))
			return false
