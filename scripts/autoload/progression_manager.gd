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
	return mini(100, int(round(float(GameState.collected_trash_indices.size()) / float(total) * 100.0)))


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
		if _condition_met(achievement.get("condition", {}), percent):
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


func _condition_met(condition: Dictionary, percent: int) -> bool:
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
