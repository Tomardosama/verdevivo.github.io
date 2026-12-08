extends Node3D
## Orquestador de la escena principal: crea mundo, generador de residuos, jugador,
## ayudantes y HUD, y conecta sus señales con los autoloads
## (GameState, Economy, ProgressionManager, AutomationManager).

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCRIPT := preload("res://scripts/ui/hud.gd")
const WILDLIFE_SCRIPT := preload("res://scripts/environment/wildlife_actor.gd")
const WORLD_SCRIPT := preload("res://scripts/environment/world_builder.gd")
const SPAWNER_SCRIPT := preload("res://scripts/environment/trash_spawner.gd")
const HELPER_SCRIPT := preload("res://scripts/automation/helper_actor.gd")
const PLAYER_SPAWN := Vector3(0, 1, 7)
const HUD_REFRESH_SECONDS: float = 0.5

var world: TRushWorldBuilder
var spawner: TRushTrashSpawner
var player: TRushPlayer
var hud: TRushHUD
var helpers_root: Node3D
var session_start_time: float = 0.0
var buy_mode: int = 1
var combo_count: int = 0
var _combo_time_left: float = 0.0
var _hud_refresh_timer: float = 0.0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	session_start_time = Time.get_ticks_msec() / 1000.0
	GameState.load_game()
	ProgressionManager.evaluate(true)
	var offline_report := _collect_offline_progress()
	world = WORLD_SCRIPT.new() as TRushWorldBuilder
	world.name = "World"
	add_child(world)
	world.build()
	for tree in GameState.planted_trees:
		world.add_planted_tree(tree, 0.0)
	spawner = SPAWNER_SCRIPT.new() as TRushTrashSpawner
	spawner.name = "TrashSpawner"
	add_child(spawner)
	spawner.setup()
	helpers_root = Node3D.new()
	helpers_root.name = "Helpers"
	add_child(helpers_root)
	_spawn_player()
	_create_hud()
	_restore_unlocked_wildlife()
	_connect_systems()
	_apply_upgrades()
	_sync_helpers()
	_on_phase_changed(false)
	_update_hud()
	if not offline_report.is_empty():
		hud.show_offline_report(_offline_text(offline_report))
	GameState.autosave_enabled = true
	AutomationManager.running = true


func _exit_tree() -> void:
	AutomationManager.running = false
	if GameState.autosave_enabled:
		GameState.save_game()
		GameState.autosave_enabled = false


func _process(delta: float) -> void:
	GameState.phase_time += delta
	var duration := _current_phase_duration()
	if GameState.phase_time >= duration:
		GameState.phase_time = 0.0
		GameState.is_day = not GameState.is_day
		_on_phase_changed(true)
		duration = _current_phase_duration()
	world.update_lighting(GameState.is_day, GameState.phase_time / duration)
	if combo_count > 0:
		_combo_time_left -= delta
		if _combo_time_left <= 0.0:
			combo_count = 0
			hud.update_combo(0, 1.0)
	hud.update_phase(GameState.is_day, int(ceil(duration - GameState.phase_time)))
	_hud_refresh_timer -= delta
	if _hud_refresh_timer <= 0.0:
		_hud_refresh_timer = HUD_REFRESH_SECONDS
		_refresh_periodic_hud()


# --- Ciclo día/noche -----------------------------------------------------

func _current_phase_duration() -> float:
	return Economy.current_stat("day_duration" if GameState.is_day else "night_duration")


func _on_phase_changed(announce: bool) -> void:
	spawner.is_night = not GameState.is_day
	for actor in get_tree().get_nodes_in_group("nocturnal_wildlife"):
		(actor as Node3D).visible = not GameState.is_day
	if not announce:
		return
	if GameState.is_day:
		hud.show_message(tr("Amanece: buen momento para salir a recolectar."))
	else:
		hud.show_message(tr("Llegó la noche: aparecen residuos que brillan y fauna nocturna. Plantá árboles con T."))
		GameState.save_game()


# --- Jugador, HUD y señales ----------------------------------------------

func _spawn_player() -> void:
	player = PLAYER_SCENE.instantiate() as TRushPlayer
	add_child(player)
	player.global_position = PLAYER_SPAWN
	player.deposit_radius = float(GameData.balance("station.deposit_radius", 3.5))
	# Antes de conectar señales: si no, inventory_changed pisaría la bolsa guardada.
	player.restore_bag(GameState.bag_count, GameState.bag_reward_total)


func _create_hud() -> void:
	hud = HUD_SCRIPT.new() as TRushHUD
	add_child(hud)
	var definitions: Array[Dictionary] = []
	for upgrade in GameData.upgrades:
		var entry := upgrade.duplicate()
		entry["tab"] = "upgrades"
		definitions.append(entry)
	for automation in GameData.automation:
		var entry := automation.duplicate()
		entry["tab"] = "automation"
		definitions.append(entry)
	hud.set_shop_definitions(definitions)
	hud.set_buy_mode(buy_mode)
	hud.update_mission(tr("Recolectá residuos y llevalos a reciclar"))
	_refresh_bestiary()


func _connect_systems() -> void:
	player.inventory_changed.connect(_on_inventory_changed)
	player.deposit_requested.connect(_on_deposit_requested)
	player.collect_requested.connect(_on_collect_requested)
	player.plant_requested.connect(_on_plant_requested)
	hud.upgrade_requested.connect(_buy_upgrade)
	hud.buy_mode_changed.connect(_on_buy_mode_changed)
	hud.prestige_requested.connect(_perform_prestige)
	GameState.money_changed.connect(_on_money_changed)
	ProgressionManager.species_unlocked.connect(_on_species_unlocked)
	ProgressionManager.zone_unlocked.connect(_on_zone_unlocked)
	ProgressionManager.achievement_unlocked.connect(_on_achievement_unlocked)


func _update_hud() -> void:
	hud.update_money(Economy.format_money(GameState.money))
	hud.update_bag(player.bag_count, player.bag_capacity)
	hud.update_progress(ProgressionManager.restoration_percent())
	_refresh_periodic_hud()


## Lo que cambia solo con el tiempo (producción, compost, estadísticas).
func _refresh_periodic_hud() -> void:
	hud.update_income(Economy.format_rate(AutomationManager.total_income_per_second()))
	hud.update_compost(GameState.compost_stock, float(AutomationManager.compost_config().get("stock_cap", 0.0)))
	_refresh_upgrades()
	if hud.stats_panel.visible:
		hud.update_stats(
			Economy.format_money(GameState.money),
			GameState.lifetime_trash,
			GameState.prestige_count,
			"%d / %d" % [ProgressionManager.achievement_count(), ProgressionManager.achievement_total()],
			int(Time.get_ticks_msec() / 1000.0 - session_start_time)
		)


func _on_inventory_changed(current: int, capacity: int) -> void:
	GameState.bag_count = player.bag_count
	GameState.bag_reward_total = player.bag_reward_total
	hud.update_bag(current, capacity)


func _on_money_changed(_amount: float) -> void:
	hud.update_money(Economy.format_money(GameState.money))


# --- Recolección ---------------------------------------------------------

## El jugador apunta a un residuo: se aplica combo, crítico y bonus de raro.
func _on_collect_requested(trash: TrashPickup) -> void:
	if not is_instance_valid(trash) or not trash.is_in_group("garbage") or not player.can_carry(trash.trash_value):
		return
	combo_count = combo_count + 1 if _combo_time_left > 0.0 else 1
	_combo_time_left = float(GameData.balance("combo.window_seconds", 0.0))
	var multiplier := Economy.combo_multiplier(combo_count)
	var critical := _rng.randf() < float(GameData.balance("critical.chance", 0.0))
	if critical:
		multiplier *= float(GameData.balance("critical.multiplier", 1.0))
	var reward := trash.reward_value * multiplier
	player.add_to_bag(trash.trash_value, reward)
	hud.update_combo(combo_count, Economy.combo_multiplier(combo_count))
	if trash.is_rare:
		hud.show_message(tr("¡Residuo raro! %s vale %s") % [tr(trash.trash_type), Economy.format_money(Economy.deposit_value(reward))])
	elif critical:
		hud.show_message(tr("¡Crítico! ×%s en %s") % [String.num(float(GameData.balance("critical.multiplier", 1.0)), 1), tr(trash.trash_type)])
	_register_collection(trash)


## Común a jugador y ayudantes: el residuo sale del mundo y suma restauración.
func _register_collection(trash: TrashPickup) -> void:
	GameState.register_collection(trash.spawn_index)
	trash.remove_from_group("garbage")
	trash.queue_free()
	hud.update_progress(ProgressionManager.restoration_percent())
	ProgressionManager.evaluate()


func _on_deposit_requested() -> void:
	var items := player.bag_count
	var earned := Economy.deposit_value(player.collect_bag_contents())
	GameState.add_money(earned)
	GameState.add_compost(items)
	hud.update_mission(tr("Seguí explorando y recuperá el ecosistema"))
	world.pulse_station()
	hud.show_message(tr("¡Reciclaje completado! +%s") % Economy.format_money(earned))
	GameState.save_game()


# --- Automatización ------------------------------------------------------

## Mantiene en el mundo tantos ayudantes visibles como niveles comprados.
func _sync_helpers() -> void:
	for automation_id in AutomationManager.helper_ids():
		var current: Array[Node] = []
		for helper in helpers_root.get_children():
			if (helper as TRushHelper).automation_id == automation_id and not helper.is_queued_for_deletion():
				current.append(helper)
		var wanted := GameState.upgrade_level(automation_id)
		for i in range(current.size(), wanted):
			var helper := HELPER_SCRIPT.new() as TRushHelper
			helper.name = "%s_%d" % [automation_id, i]
			helper.configure(automation_id, AutomationManager.helper_config(automation_id), spawner, world.station.global_position)
			helper.position = world.station.position + Vector3(_rng.randf_range(-2.5, 2.5), 0.0, _rng.randf_range(-2.5, 2.5))
			helper.trash_picked.connect(_on_helper_picked)
			helper.load_delivered.connect(_on_helper_delivered)
			helpers_root.add_child(helper)
		for i in range(wanted, current.size()):
			current[i].queue_free()


func _on_helper_picked(trash: TrashPickup) -> void:
	if is_instance_valid(trash) and trash.is_in_group("garbage"):
		_register_collection(trash)


func _on_helper_delivered(raw_reward: float, items: int, automation_id: String) -> void:
	var factor := float(AutomationManager.helper_config(automation_id).get("value_factor", 1.0))
	GameState.add_money(Economy.deposit_value(raw_reward) * factor)
	GameState.add_compost(items)


func _collect_offline_progress() -> Dictionary:
	var elapsed := AutomationManager.seconds_since_last_save()
	if elapsed < float(GameData.balance("offline.min_seconds", 60.0)):
		return {}
	var report := AutomationManager.compute_offline(elapsed)
	if float(report.get("total", 0.0)) <= 0.0:
		return {}
	AutomationManager.apply_offline(report)
	return report


func _offline_text(report: Dictionary) -> String:
	var lines: Array[String] = []
	lines.append(tr("Estuviste fuera %s.") % Economy.format_duration(float(report.get("elapsed_seconds", 0.0))))
	if bool(report.get("capped", false)):
		lines.append(tr("(Se contaron %s: mejorá la Bitácora de campo para más.)") % Economy.format_duration(float(report.get("counted_seconds", 0.0))))
	lines.append("")
	lines.append(tr("Ecoturismo y bonos de carbono: %s") % Economy.format_money(float(report.get("passive", 0.0))))
	lines.append(tr("Voluntarios y drones: %s") % Economy.format_money(float(report.get("helpers", 0.0))))
	lines.append(tr("Compostadora: %s") % Economy.format_money(float(report.get("compost", 0.0))))
	lines.append("")
	lines.append(tr("Total: %s") % Economy.format_money(float(report.get("total", 0.0))))
	return "\n".join(lines)


# --- Noche: plantar árboles ----------------------------------------------

func _on_plant_requested(location: Vector2) -> void:
	if bool(GameData.balance("planting.night_only", true)) and GameState.is_day:
		hud.show_message(tr("Los árboles se plantan de noche, cuando el suelo está fresco."))
		return
	if GameState.planted_trees.size() >= int(GameData.balance("planting.max_trees", 0)):
		hud.show_message(tr("Ya plantaste todos los árboles que admite este bioma."))
		return
	if location.length() < float(GameData.balance("planting.min_distance_from_station", 5.0)):
		hud.show_message(tr("Demasiado cerca de la estación de reciclaje."))
		return
	var min_between := float(GameData.balance("planting.min_distance_between", 2.5))
	for tree in GameState.planted_trees:
		if tree.distance_to(location) < min_between:
			hud.show_message(tr("Ya hay un árbol plantado muy cerca."))
			return
	var cost := Economy.tree_cost(GameState.planted_trees.size())
	if not GameState.spend_money(cost):
		hud.show_message(tr("Plantar un árbol cuesta %s.") % Economy.format_money(cost))
		return
	GameState.planted_trees.append(location)
	world.add_planted_tree(location, float(GameData.balance("planting.grow_seconds", 30.0)))
	var bonus := float(GameData.balance("passive_income.bonus_per_planted_tree", 0.0)) * 100.0
	hud.show_message(tr("Plantaste un árbol nativo (-%s). Ingreso por restauración +%d%%.") % [Economy.format_money(cost), int(round(bonus))])
	GameState.save_game()


# --- Progresión ----------------------------------------------------------

func _on_species_unlocked(species: Dictionary) -> void:
	hud.show_message(tr(str(species.get("unlock_message", species.get("name", "")))))
	hud.update_mission(tr("Seguí limpiando para recuperar el ecosistema"))
	_spawn_species_actor(species)
	_refresh_bestiary()
	GameState.save_game()


func _on_zone_unlocked(zone: Dictionary) -> void:
	var zone_name := tr(str(zone.get("name", "")))
	hud.show_message(tr("Nueva zona desbloqueada: %s") % zone_name)
	hud.update_mission(tr("Explorá la nueva zona: %s") % zone_name)
	GameState.save_game()


func _on_achievement_unlocked(achievement: Dictionary) -> void:
	hud.show_message(tr("Logro desbloqueado: %s") % tr(str(achievement.get("name", ""))))
	GameState.save_game()


func _spawn_species_actor(species: Dictionary) -> void:
	var actor := WILDLIFE_SCRIPT.new() as TRushWildlife
	actor.species_id = str(species.get("id", "bird"))
	actor.nocturnal = bool(species.get("nocturnal", false))
	actor.position = Vector3(_rng.randf_range(-7.0, 7.0), 0.0, _rng.randf_range(-7.0, 7.0))
	actor.name = "Wildlife_" + actor.species_id
	add_child(actor)
	if actor.nocturnal:
		actor.visible = not GameState.is_day


func _restore_unlocked_wildlife() -> void:
	for species in ProgressionManager.unlocked_species_entries():
		_spawn_species_actor(species)


func _refresh_bestiary() -> void:
	hud.set_bestiary(ProgressionManager.unlocked_species_entries())


# --- Mejoras y automatización --------------------------------------------

func _on_buy_mode_changed(mode: int) -> void:
	buy_mode = mode
	_refresh_upgrades()


func _upgrade_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for definition in GameData.purchasables:
		var purchasable_id := str(definition.get("id", ""))
		var level := GameState.upgrade_level(purchasable_id)
		var quantity := Economy.display_quantity(purchasable_id, level, GameState.money, buy_mode)
		var cost := Economy.bulk_cost(purchasable_id, level, quantity)
		var row := {
			"id": purchasable_id,
			"name": definition.get("name", purchasable_id),
			"level": level,
			"quantity": quantity,
			"maxed": Economy.is_maxed(purchasable_id, level),
			"affordable": quantity > 0 and cost <= GameState.money,
			"cost_text": Economy.format_money(cost),
			"locked": not ProgressionManager.is_purchasable_unlocked(purchasable_id),
			"lock_text": ProgressionManager.condition_text(definition.get("unlock", {})),
		}
		var next_level := level + maxi(quantity, 1)
		if GameData.is_automation(purchasable_id):
			row["current_text"] = Economy.format_rate(AutomationManager.production_per_second(purchasable_id, level))
			row["next_text"] = Economy.format_rate(AutomationManager.production_per_second(purchasable_id, next_level))
		else:
			row["current_text"] = Economy.format_upgrade_value(purchasable_id, Economy.upgrade_display_value(purchasable_id, level))
			row["next_text"] = Economy.format_upgrade_value(purchasable_id, Economy.upgrade_display_value(purchasable_id, next_level))
		rows.append(row)
	return rows


func _refresh_upgrades() -> void:
	hud.refresh_upgrades(_upgrade_rows())


func _buy_upgrade(purchasable_id: String) -> void:
	var definition := GameData.get_purchasable(purchasable_id)
	if definition.is_empty():
		return
	var display_name := tr(str(definition.get("name", purchasable_id)))
	if not ProgressionManager.is_purchasable_unlocked(purchasable_id):
		hud.show_message(ProgressionManager.condition_text(definition.get("unlock", {})))
		return
	var level := GameState.upgrade_level(purchasable_id)
	if Economy.is_maxed(purchasable_id, level):
		hud.show_message(tr("%s ya está al máximo.") % display_name)
		return
	var quantity := Economy.resolve_quantity(purchasable_id, level, GameState.money, buy_mode)
	var cost := Economy.bulk_cost(purchasable_id, level, quantity)
	if quantity <= 0 or not GameState.spend_money(cost):
		var needed := Economy.bulk_cost(purchasable_id, level, Economy.display_quantity(purchasable_id, level, GameState.money, buy_mode))
		hud.show_message(tr("Fondos insuficientes. Necesitás %s.") % Economy.format_money(needed))
		return
	GameState.set_upgrade_level(purchasable_id, level + quantity)
	_apply_upgrades()
	_sync_helpers()
	_refresh_upgrades()
	hud.show_message(tr("Mejora adquirida: %s (Nv. %d) · -%s") % [display_name, level + quantity, Economy.format_money(cost)])
	GameState.save_game()


func _apply_upgrades() -> void:
	player.walk_speed = Economy.current_stat("walk_speed")
	player.sprint_speed = Economy.current_stat("sprint_speed")
	player.set_capacity(int(round(Economy.current_stat("bag_capacity"))))
	player.interaction_range = Economy.current_stat("interaction_range")


# --- Prestigio -----------------------------------------------------------

func _perform_prestige() -> void:
	if ProgressionManager.restoration_percent() < 100:
		hud.show_message(tr("Necesitás restaurar el bioma al 100% para prestigiar."))
		return
	GameState.prestige_count += 1
	GameState.start_new_cycle()
	spawner.setup()
	var reward := Economy.prestige_money_reward(GameState.prestige_count)
	GameState.add_money(reward)
	hud.update_progress(ProgressionManager.restoration_percent())
	hud.show_message(tr("¡Prestigio %d! Mejoras conservadas y +%s.") % [GameState.prestige_count, Economy.format_money(reward)])
	ProgressionManager.evaluate()
	GameState.save_game()
