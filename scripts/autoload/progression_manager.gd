extends Node
## Autoload ProgressionManager: restauración, especies, fotos, zonas, logros, misiones,
## talentos, biomas y Renacer. Lee las definiciones de GameData y persiste en GameState.

signal species_unlocked(species: Dictionary)
signal species_photographed(species: Dictionary)
signal zone_unlocked(zone: Dictionary)
signal achievement_unlocked(achievement: Dictionary)
signal mission_completed(mission: Dictionary)
signal biome_unlocked(biome: Dictionary)
signal biome_restored(biome: Dictionary)
signal talent_bought(talent: Dictionary, rank: int)
signal rebirth_performed(seeds_gained: int, biome_id: String)


## Residuos a recoger en el ciclo para llegar al 100% (jugador + ayudantes).
func total_trash() -> int:
	return int(GameData.biome.get("trash_target", 0))


## Residuos que ya están en el mapa al empezar el ciclo; el resto llega reapareciendo.
func initial_trash() -> int:
	return mini(int(GameData.biome.get("initial_trash", total_trash())), total_trash())


## Residuos recogidos en el ciclo / meta, más lo que aporta cada árbol nativo plantado.
func restoration_percent() -> int:
	var raw := raw_restoration_percent()
	if is_boss_gate_closed():
		return mini(raw, int(GameData.boss_rule("gate_percent", 90)))
	return raw


## Restauración sin el tope del jefe: residuos del ciclo + árboles plantados.
func raw_restoration_percent() -> int:
	var total := total_trash()
	if total <= 0:
		return 100
	var from_trash := float(GameState.cycle_trash_collected) / float(total) * 100.0
	var from_trees := float(GameData.balance("planting.restoration_per_tree", 0.0)) * GameState.planted_trees.size()
	return mini(100, int(round(from_trash + from_trees)))


## Mientras el jefe de basura del bioma (y sus fragmentos) siga en pie, la
## restauración no pasa de boss_rules.gate_percent.
func is_boss_gate_closed() -> bool:
	return not GameState.boss_cleared and not GameData.boss_for_biome(GameState.current_biome).is_empty()


## Desbloquea todo lo que ya cumpla su condición. Con `silent` no emite señales ni
## completa misiones (se usa al cargar, para no repetir avisos de cosas ya conseguidas).
func evaluate(silent: bool = false) -> void:
	var percent := restoration_percent()
	for species in GameData.species:
		var species_id := str(species.get("id", ""))
		if percent >= int(species.get("unlock_percent", 0)) and not GameState.species_unlocked.has(species_id):
			GameState.species_unlocked.append(species_id)
			if not silent:
				species_unlocked.emit(species)
	var open_all := Economy.current_stat("start_zones_open") >= 1.0
	for zone in GameData.zones():
		var zone_id := str(zone.get("id", ""))
		var required := int(zone.get("unlock_percent", 0))
		if (percent >= required or open_all) and not GameState.unlocked_zones.has(zone_id):
			GameState.unlocked_zones.append(zone_id)
			if not silent and required > 0:
				zone_unlocked.emit(zone)
	if percent >= int(GameData.balance("rebirth.required_restoration", 100)) and not GameState.biomes_restored.has(GameState.current_biome):
		GameState.biomes_restored.append(GameState.current_biome)
		if not silent:
			biome_restored.emit(GameData.biome)
	for biome_id in GameData.biome_ids():
		if GameState.biomes_unlocked.has(biome_id):
			continue
		var condition := GameData.biome_unlock_condition(biome_id)
		if condition.is_empty() or condition_met(condition):
			GameState.biomes_unlocked.append(biome_id)
			if not silent:
				biome_unlocked.emit(GameData.get_biome(biome_id))
	for achievement in GameData.achievements:
		var achievement_id := str(achievement.get("id", ""))
		if GameState.achievements.has(achievement_id):
			continue
		if condition_met(achievement.get("condition", {})):
			GameState.achievements.append(achievement_id)
			if not silent:
				achievement_unlocked.emit(achievement)
	if not silent:
		_evaluate_missions()


func unlocked_species_entries() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for species in GameData.species:
		if GameState.species_unlocked.has(str(species.get("id", ""))):
			result.append(species)
	return result


func is_species_photographed(species_id: String) -> bool:
	return GameState.species_photographed.has(species_id)


## Completa la ficha del bestiario. Solo cuentan especies ya avistadas y sin foto.
func photograph(species_id: String) -> bool:
	if not GameState.species_unlocked.has(species_id) or GameState.species_photographed.has(species_id):
		return false
	var species := GameData.get_species(species_id)
	if species.is_empty():
		return false
	GameState.species_photographed.append(species_id)
	GameState.cycle_new_photos += 1
	GameState.increment_stat("photos_taken")
	species_photographed.emit(species)
	evaluate()
	return true


func is_zone_unlocked(zone_id: String) -> bool:
	return GameState.unlocked_zones.has(zone_id)


func achievement_count() -> int:
	return GameState.achievements.size()


func achievement_total() -> int:
	return GameData.achievements.size()


## ¿Ya se puede comprar esta automatización? (condición "unlock" en automation.json)
func is_purchasable_unlocked(purchasable_id: String) -> bool:
	var unlock: Dictionary = GameData.get_purchasable(purchasable_id).get("unlock", {})
	return unlock.is_empty() or GameState.upgrade_level(purchasable_id) > 0 or condition_met(unlock)


# --- Condiciones ---------------------------------------------------------

## Valor actual de lo que mide una condición (para saber si se cumple y mostrar progreso).
func condition_current(condition: Dictionary) -> float:
	match str(condition.get("type", "")):
		"restoration_percent":
			return restoration_percent()
		"prestige_count":
			return GameState.prestige_count
		"lifetime_trash":
			return GameState.lifetime_trash
		"lifetime_money":
			return GameState.lifetime_money
		"species_count":
			return GameState.species_unlocked.size()
		"stat":
			return GameState.stat_counter(str(condition.get("stat", "")))
		"purchasable_level":
			return GameState.upgrade_level(str(condition.get("id", "")))
		"talents_count":
			return GameState.talent_ranks_total()
		"biome_unlocked":
			return 1.0 if GameState.biomes_unlocked.has(str(condition.get("biome", ""))) else 0.0
		"biome_restored":
			return 1.0 if GameState.biomes_restored.has(str(condition.get("biome", ""))) else 0.0
		"biomes_restored_count":
			return GameState.biomes_restored.size()
		"talent":
			return GameState.talent_rank(str(condition.get("id", "")))
		_:
			push_warning("ProgressionManager: tipo de condición desconocido '%s'." % condition.get("type", ""))
			return 0.0


func condition_met(condition: Dictionary) -> bool:
	return condition_current(condition) >= float(condition.get("value", 0))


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
			return tr("Se desbloquea tras renacer %d veces") % int(value)
		"talent":
			return tr("Se desbloquea con el talento %s") % tr(str(GameData.get_talent(str(condition.get("id", ""))).get("name", "")))
		"biome_restored":
			return tr("Se desbloquea al restaurar %s") % tr(str(GameData.get_biome(str(condition.get("biome", ""))).get("display_name", "")))
		"purchasable_level":
			return tr("Requiere: %s") % tr(str(GameData.get_purchasable(str(condition.get("id", ""))).get("name", "")))
		_:
			return tr("Bloqueado")


# --- Misiones ------------------------------------------------------------

func current_mission() -> Dictionary:
	if GameState.mission_index < 0 or GameState.mission_index >= GameData.missions.size():
		return {}
	return GameData.missions[GameState.mission_index]


## Progreso de la misión actual como (actual, objetivo).
func mission_progress() -> Vector2:
	var mission := current_mission()
	if mission.is_empty():
		return Vector2.ZERO
	var condition: Dictionary = mission.get("condition", {})
	var target := float(condition.get("value", 0))
	return Vector2(minf(condition_current(condition), target), target)


func _evaluate_missions() -> void:
	var guard := 0
	while guard < GameData.missions.size():
		guard += 1
		var mission := current_mission()
		if mission.is_empty() or not condition_met(mission.get("condition", {})):
			return
		GameState.mission_index += 1
		var reward := float(mission.get("reward_money", 0.0))
		if reward > 0.0:
			GameState.add_money(reward)
		mission_completed.emit(mission)


# --- Talentos ------------------------------------------------------------

## "" si se puede comprar el próximo rango; si no, el motivo (para mostrar en la UI).
func talent_block_reason(talent_id: String) -> String:
	var talent := GameData.get_talent(talent_id)
	if talent.is_empty():
		return tr("Talento desconocido")
	var rank := GameState.talent_rank(talent_id)
	var cost := Economy.talent_cost(talent_id, rank)
	if cost < 0:
		return tr("Al máximo")
	for required: Variant in talent.get("requires", []):
		if GameState.talent_rank(str(required)) <= 0:
			return tr("Requiere: %s") % tr(str(GameData.get_talent(str(required)).get("name", required)))
	if GameState.seeds < cost:
		return tr("Necesitas %d Semillas") % cost
	return ""


func buy_talent(talent_id: String) -> bool:
	if not talent_block_reason(talent_id).is_empty():
		return false
	var rank := GameState.talent_rank(talent_id)
	GameState.seeds -= Economy.talent_cost(talent_id, rank)
	GameState.talents[talent_id] = rank + 1
	talent_bought.emit(GameData.get_talent(talent_id), rank + 1)
	evaluate()
	return true


# --- Renacer del bioma ---------------------------------------------------

func can_rebirth() -> bool:
	return restoration_percent() >= int(GameData.balance("rebirth.required_restoration", 100))


func rebirth_seed_preview() -> int:
	return int(Economy.cycle_seeds().get("total", 0))


## Renace en `target_biome` (debe estar desbloqueado). Da Semillas y reinicia el ciclo:
## dinero, mejoras, automatización, residuos, zonas, compost y árboles plantados.
func perform_rebirth(target_biome: String) -> int:
	if not can_rebirth():
		return -1
	evaluate(true)
	if not GameState.biomes_unlocked.has(target_biome):
		target_biome = GameState.current_biome
	var gained := rebirth_seed_preview()
	GameState.biome_restore_counts[GameState.current_biome] = int(GameState.biome_restore_counts.get(GameState.current_biome, 0)) + 1
	GameState.seeds += gained
	GameState.seeds_lifetime += gained
	GameState.prestige_count += 1
	GameState.set_current_biome(target_biome)
	var starting_upgrades := {}
	var volunteers := int(Economy.current_stat("starting_volunteers"))
	if volunteers > 0:
		var max_level := int(GameData.get_purchasable("volunteers").get("max_level", volunteers))
		starting_upgrades["volunteers"] = mini(volunteers, max_level) if max_level > 0 else volunteers
	GameState.start_new_cycle(Economy.current_stat("starting_money"), starting_upgrades)
	evaluate(true)
	evaluate()
	rebirth_performed.emit(gained, target_biome)
	return gained
