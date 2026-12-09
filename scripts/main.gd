extends Node3D
## Orquestador de la escena principal: crea mundo, generador de residuos, jugador,
## ayudantes, fauna y HUD, y conecta sus señales con los autoloads
## (GameState, Economy, ProgressionManager, AutomationManager). No contiene reglas de
## balance: las fórmulas viven en los autoloads y los números en data/.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCRIPT := preload("res://scripts/ui/hud.gd")
const WILDLIFE_SCRIPT := preload("res://scripts/environment/wildlife_actor.gd")
const WORLD_SCRIPT := preload("res://scripts/environment/world_builder.gd")
const SPAWNER_SCRIPT := preload("res://scripts/environment/trash_spawner.gd")
const HELPER_SCRIPT := preload("res://scripts/automation/helper_actor.gd")
const PAUSE_SCRIPT := preload("res://scripts/ui/pause_menu.gd")
const BOSS_MANAGER_SCRIPT := preload("res://scripts/environment/boss_manager.gd")
const BUILDING_SCRIPT := preload("res://scripts/automation/building_actor.gd")
const BUILD_CONTROLLER_SCRIPT := preload("res://scripts/automation/build_controller.gd")
const BOSS_DROP_SPREAD: float = 3.5
const COMBO_PITCH_STEP: float = 0.04
const COMBO_PITCH_MAX_STEPS: int = 15
const MONEY_COLOR := Color(1.0, 0.86, 0.35)
const CRITICAL_COLOR := Color(1.0, 0.45, 0.25)
const LEAF_COLOR := Color(0.45, 0.85, 0.35)
const PLAYER_SPAWN := Vector3(0, 1, 7)
const HUD_REFRESH_SECONDS: float = 0.5
const MOVE_TUTORIAL_SPEED: float = 0.5

## Aviso para mostrar después de recargar la escena (por ejemplo, tras renacer).
static var _pending_message: String = ""

var world: TRushWorldBuilder
var spawner: TRushTrashSpawner
var player: TRushPlayer
var hud: TRushHUD
var pause_menu: TRushPauseMenu
var helpers_root: Node3D
var buildings_root: Node3D
var build_controller: TRushBuildController
var _vacuum_sound_cooldown: float = 0.0
var boss_manager: TRushBossManager
var session_start_time: float = 0.0
var buy_mode: int = 1
var combo_count: int = 0
var _combo_time_left: float = 0.0
var _hud_refresh_timer: float = 0.0
var _tutorial_timer: float = 0.0
var _rng := RandomNumberGenerator.new()
## Cesta abierta en el panel de elegir fruta (-1 = ninguna).
var _open_basket: int = -1
var _boost_hud_timer: float = 0.0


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
	buildings_root = Node3D.new()
	buildings_root.name = "Buildings"
	add_child(buildings_root)
	for i in range(GameState.buildings.size()):
		_spawn_building(i)
	_spawn_player()
	boss_manager = BOSS_MANAGER_SCRIPT.new() as TRushBossManager
	boss_manager.name = "Bosses"
	add_child(boss_manager)
	boss_manager.setup(player)
	_create_hud()
	pause_menu = PAUSE_SCRIPT.new() as TRushPauseMenu
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	pause_menu.dev_action.connect(_on_dev_action)
	# Después del menú de pausa: recibe Esc primero para cancelar el modo construir.
	build_controller = BUILD_CONTROLLER_SCRIPT.new() as TRushBuildController
	build_controller.name = "BuildController"
	build_controller.player = player
	build_controller.validator = _building_placement_error
	add_child(build_controller)
	_restore_unlocked_wildlife()
	_connect_systems()
	_apply_upgrades()
	_sync_helpers()
	_on_phase_changed(false)
	_update_hud()
	_show_tutorial_step()
	if not offline_report.is_empty():
		hud.show_offline_report(_offline_text(offline_report))
	if not _pending_message.is_empty():
		hud.show_message(_pending_message)
		_pending_message = ""
	AudioManager.play_biome_audio(GameData.biome)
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
	_update_boss_hud()
	hud.update_crosshair(player.aim_state, player.vacuum_active, Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not player.build_mode)
	_process_tutorial(delta)
	_tick_fruits(delta)
	var night := TRushWorldBuilder.night_amount(GameState.is_day, GameState.phase_time / duration)
	player.solar_factor = lerpf(1.0, float(GameData.balance("vacuum.night_recharge_factor", 0.15)), night)
	hud.update_battery(player.vacuum_enabled, player.battery_ratio(), player.battery_depleted, night < 0.5)
	_hud_refresh_timer -= delta
	if _hud_refresh_timer <= 0.0:
		_hud_refresh_timer = HUD_REFRESH_SECONDS
		_refresh_periodic_hud()


# --- Ciclo día/noche -----------------------------------------------------

func _current_phase_duration() -> float:
	return Economy.current_stat("day_duration" if GameState.is_day else "night_duration")


func _on_phase_changed(announce: bool) -> void:
	spawner.is_night = not GameState.is_day
	player.set_night(not GameState.is_day)
	for actor in get_tree().get_nodes_in_group("nocturnal_wildlife"):
		(actor as Node3D).visible = not GameState.is_day
	if not announce:
		return
	if GameState.is_day:
		_refill_baskets()
		hud.show_message(tr("Amanece: buen momento para salir a recolectar."))
	else:
		hud.show_message(tr("Llegó la noche: aparecen residuos que brillan y fauna nocturna. Planta árboles con T."))
		if player.is_flashlight_on():
			hud.show_message(tr("Linterna encendida (L para apagarla)."))
		GameState.save_game()


# --- Jugador, HUD y señales ----------------------------------------------

func _spawn_player() -> void:
	player = PLAYER_SCENE.instantiate() as TRushPlayer
	add_child(player)
	player.global_position = PLAYER_SPAWN
	player.deposit_radius = float(GameData.balance("station.deposit_radius", 3.5))
	player.photo_range = float(GameData.balance("photo.range", 45.0))
	# Antes de conectar señales: si no, inventory_changed pisaría la bolsa guardada.
	player.restore_bag(GameState.bag_count, GameState.bag_reward_total)
	player.max_health = float(GameData.player_rule("max_health", 100.0))
	player.regen_per_second = float(GameData.player_rule("regen_per_second", 8.0))
	player.regen_delay = float(GameData.player_rule("regen_delay_seconds", 4.0))
	player.invulnerable_seconds = float(GameData.player_rule("invulnerable_seconds", 0.8))
	player.restore_health()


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
	_refresh_bestiary()


func _connect_systems() -> void:
	player.inventory_changed.connect(_on_inventory_changed)
	player.deposit_requested.connect(_on_deposit_requested)
	player.interact_requested.connect(_on_interact_requested)
	player.cursor_lock_check = hud.any_panel_open
	player.vacuum_battery_empty.connect(func() -> void:
		AudioManager.play_sfx("battery_empty")
		hud.show_message(tr("Batería agotada: la aspiradora se recarga con el sol. Mejora la batería y los paneles en la tienda.")))
	player.collect_requested.connect(_on_collect_requested)
	player.plant_requested.connect(_on_plant_requested)
	player.photo_requested.connect(_on_photo_requested)
	player.jumped.connect(func() -> void: AudioManager.play_sfx("jump"))
	player.vacuum_tick.connect(_on_vacuum_tick)
	player.flashlight_toggled.connect(func(on: bool) -> void:
		hud.show_message(tr("Linterna encendida.") if on else tr("Linterna apagada.")))
	player.bag_full_attempted.connect(func() -> void: hud.show_message(tr("Bolsa llena: vuelve a la estación y presiona E para reciclar.")))
	player.damaged.connect(_on_player_damaged)
	player.health_changed.connect(func(current: float, maximum: float) -> void:
		hud.update_health(current, maximum, boss_manager.engaged_boss() != null))
	player.fainted.connect(_on_player_fainted)
	boss_manager.boss_spawned.connect(_on_boss_spawned)
	boss_manager.boss_defeated.connect(_on_boss_defeated)
	boss_manager.all_cleared.connect(_on_bosses_cleared)
	boss_manager.player_hit.connect(player.take_damage)
	boss_manager.drops_requested.connect(_on_boss_drops)
	boss_manager.attack_started.connect(func(_boss: TRushTrashBoss) -> void: AudioManager.play_sfx("boss_telegraph"))
	boss_manager.wave_started.connect(func(_boss: TRushTrashBoss) -> void: AudioManager.play_sfx("boss_shockwave"))
	hud.upgrade_requested.connect(_buy_upgrade)
	hud.buy_mode_changed.connect(_on_buy_mode_changed)
	hud.talent_requested.connect(_on_talent_requested)
	hud.rebirth_requested.connect(_on_rebirth_requested)
	hud.tutorial_skip_requested.connect(_skip_tutorial)
	hud.panel_opened.connect(_refresh_panel)
	hud.build_requested.connect(_on_build_requested)
	hud.building_upgrade_requested.connect(_upgrade_building)
	hud.fruit_chosen.connect(_on_fruit_chosen)
	build_controller.status_changed.connect(hud.update_build_status)
	build_controller.placement_requested.connect(_on_building_placed)
	build_controller.placement_rejected.connect(func(reason: String) -> void:
		AudioManager.play_sfx("build_denied")
		hud.show_message(reason))
	build_controller.finished.connect(hud.hide_build_mode)
	spawner.mechanic_event.connect(_on_mechanic_event)
	player.cursor_toggled.connect(func(released: bool) -> void:
		if released:
			hud.focus_shop())
	Settings.settings_changed.connect(world.apply_quality)
	GameState.money_changed.connect(_on_money_changed)
	ProgressionManager.species_unlocked.connect(_on_species_unlocked)
	ProgressionManager.species_photographed.connect(_on_species_photographed)
	ProgressionManager.zone_unlocked.connect(_on_zone_unlocked)
	ProgressionManager.achievement_unlocked.connect(_on_achievement_unlocked)
	ProgressionManager.mission_completed.connect(_on_mission_completed)
	ProgressionManager.biome_unlocked.connect(_on_biome_unlocked)
	ProgressionManager.biome_restored.connect(_on_biome_restored)


func _biome_name() -> String:
	return tr(str(GameData.biome.get("display_name", "")))


func _update_hud() -> void:
	hud.update_money(Economy.format_money(GameState.money))
	hud.update_bag(player.bag_count, player.bag_capacity)
	hud.update_biome(_biome_name(), GameState.prestige_count)
	_update_restoration_visuals()
	_refresh_periodic_hud()


func _update_restoration_visuals() -> void:
	var percent := ProgressionManager.restoration_percent()
	hud.update_progress(percent, _biome_name())
	world.set_restoration(percent / 100.0)
	boss_manager.check_spawn(percent)
	Platform.set_presence("playing", GameState.current_biome, int(percent))


func _on_mechanic_event(message: String) -> void:
	hud.show_message(message)
	match str(GameData.mechanic().get("type", "")):
		"tides":
			AudioManager.play_sfx("tide")
		"wind":
			AudioManager.play_sfx("wind")


## Lo que cambia solo con el tiempo (producción, compost, misión, Semillas, paneles abiertos).
func _refresh_periodic_hud() -> void:
	hud.update_income(Economy.format_rate(AutomationManager.total_income_per_second()))
	hud.update_compost(GameState.compost_stock, float(AutomationManager.compost_config().get("stock_cap", 0.0)))
	_refresh_compost_bin()
	hud.set_buildings(_building_rows())
	hud.update_seeds(GameState.seeds)
	hud.update_rebirth_button(ProgressionManager.can_rebirth(), ProgressionManager.restoration_percent(), ProgressionManager.rebirth_seed_preview())
	_refresh_mission()
	_refresh_upgrades()
	if hud.is_panel_open("stats"):
		_refresh_panel("stats")


func _refresh_mission() -> void:
	var mission := ProgressionManager.current_mission()
	if mission.is_empty():
		hud.update_mission(tr("Sigue restaurando y completa el bestiario."))
		return
	var progress := ProgressionManager.mission_progress()
	var progress_text := "%d/%d" % [int(progress.x), int(progress.y)] if progress.y > 1.0 else ""
	hud.update_mission(tr(str(mission.get("text", ""))), progress_text)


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
	_combo_time_left = Economy.current_stat("combo_window")
	GameState.record_max("max_combo", combo_count)
	var multiplier := Economy.combo_multiplier(combo_count)
	var critical := _rng.randf() < Economy.current_stat("critical_chance")
	var critical_multiplier := Economy.current_stat("critical_multiplier")
	if critical:
		multiplier *= critical_multiplier
		GameState.increment_stat("critical_hits")
	var reward := trash.reward_value * multiplier
	if trash.has_meta("vacuumed"):
		reward *= float(GameData.balance("vacuum.value_factor", 1.0))
		GameState.increment_stat("trash_vacuumed")
		_vacuum_sound_cooldown = 0.0
	player.add_to_bag(trash.trash_value, reward)
	hud.update_combo(combo_count, Economy.combo_multiplier(combo_count))
	_collect_feedback(trash, Economy.deposit_value(reward), critical)
	# Crítico y residuo raro se ven en el número flotante; sin aviso arriba.
	if trash.is_rare:
		GameState.increment_stat("rare_collected")
	_advance_tutorial("collected")
	_register_collection(trash)


## Mientras la aspiradora está encendida: zumbido periódico y daño a los jefes.
func _on_vacuum_tick(delta: float) -> void:
	var damage := float(GameData.balance("vacuum.boss_damage_per_second", 18.0)) * Economy.current_stat("vacuum_power") * delta
	var camera_forward := -player.game_camera.global_basis.z if player.game_camera else -player.global_basis.z
	var hit := boss_manager.vacuum_damage(player.global_position, camera_forward, player.vacuum_radius * float(GameData.balance("vacuum.boss_range_factor", 1.5)), player.vacuum_cone_dot, damage)
	if hit != null and _vacuum_sound_cooldown <= 0.0:
		AudioManager.play_sfx("boss_hit", randf_range(0.9, 1.1))
	_vacuum_sound_cooldown -= delta
	if _vacuum_sound_cooldown <= 0.0:
		_vacuum_sound_cooldown = float(GameData.balance("vacuum.sound_interval", 0.32))
		AudioManager.play_sfx("vacuum")


# --- Jefes de basura y vida ----------------------------------------------

func _update_boss_hud() -> void:
	var boss := boss_manager.engaged_boss()
	if boss == null:
		hud.update_boss("", 0.0, false)
		return
	hud.update_boss("%s · %s" % [boss.display_name(), tr(str(boss.definition.get("title", "")))] if boss.definition.has("title") else boss.display_name(), boss.health_ratio(), true)


func _on_boss_spawned(boss: TRushTrashBoss, is_root: bool) -> void:
	if not is_root:
		return
	AudioManager.play_sfx("boss_roar")
	hud.show_message(tr("¡Apareció %s! Frena la restauración en %d%%. Aspírala y salta (Espacio) para esquivar sus ondas.") % [boss.display_name(), int(GameData.boss_rule("gate_percent", 90))])


func _on_boss_defeated(boss: TRushTrashBoss) -> void:
	AudioManager.play_sfx("boss_defeated")
	TRushFX.burst(self, boss.global_position + Vector3(0, 1.5, 0), LEAF_COLOR, 40)
	var children: Array = boss.definition.get("split", [])
	if not children.is_empty():
		hud.show_message(tr("¡%s se deshizo en %d pedazos! Aspíralos también.") % [boss.display_name(), children.size()])
	ProgressionManager.evaluate()


func _on_bosses_cleared(root: Dictionary) -> void:
	var reward := GameState.cycle_money_earned * float(root.get("reward_cycle_fraction", 0.0))
	if reward > 0.0:
		GameState.add_money(reward)
	hud.show_message(tr("¡Venciste a %s! Recompensa: %s. El bioma ya puede llegar al 100%%.") % [tr(str(root.get("name", ""))), Economy.format_money(reward)])
	_update_restoration_visuals()
	ProgressionManager.evaluate()
	GameState.save_game()


## El jefe suelta residuos a su alrededor a medida que pierde vida.
func _on_boss_drops(location: Vector3, count: int) -> void:
	for index in range(count):
		var angle := _rng.randf() * TAU
		var offset := Vector3(cos(angle), 0.0, sin(angle)) * _rng.randf_range(1.5, BOSS_DROP_SPREAD)
		spawner.spawn_at(Vector3(location.x + offset.x, 0.0, location.z + offset.z))


func _on_player_damaged(_amount: float) -> void:
	AudioManager.play_sfx("player_hurt")
	hud.flash_damage()


## Sin vida: se pierde lo que había en la bolsa y se vuelve a la estación.
func _on_player_fainted() -> void:
	AudioManager.play_sfx("player_faint")
	var lost := player.bag_count
	player.collect_bag_contents()
	player.global_position = PLAYER_SPAWN
	player.velocity = Vector3.ZERO
	player.restore_health()
	GameState.increment_stat("faints")
	hud.show_message(tr("Te desmayaste: perdiste %d residuos de la bolsa y volviste a la estación.") % lost)


## Sonido que sube de tono con el combo, número flotante y hojitas.
func _collect_feedback(trash: TrashPickup, value: float, critical: bool) -> void:
	var pitch := 1.0 + COMBO_PITCH_STEP * mini(combo_count - 1, COMBO_PITCH_MAX_STEPS)
	var sfx := "collect_rare" if trash.is_rare else ("collect_critical" if critical else ("vacuum_pull" if trash.has_meta("vacuumed") else "collect"))
	AudioManager.play_sfx(sfx, pitch)
	var location := trash.global_position + Vector3(0, 0.6, 0)
	var color := CRITICAL_COLOR if critical else MONEY_COLOR
	# Sin aviso arriba: el número flotante marca el crítico (×multiplicador) y el raro (★).
	var suffix := ""
	if critical:
		suffix += "  ×%s" % String.num(Economy.current_stat("critical_multiplier"), 1)
	if trash.is_rare:
		suffix += "  ★"
	TRushFX.floating_text(self, location, "+%s%s" % [Economy.format_money(value), suffix], color, 72 if critical or trash.is_rare else 56)
	TRushFX.burst(self, location, LEAF_COLOR if not trash.is_rare else MONEY_COLOR, 18 if trash.is_rare else 10)


## Común a jugador y ayudantes: el residuo sale del mundo y suma restauración.
func _register_collection(trash: TrashPickup) -> void:
	if bool(GameData.get_waste(trash.waste_id).get("night_only", false)):
		GameState.increment_stat("night_trash_collected")
	GameState.register_collection(trash.spawn_index)
	trash.remove_from_group("garbage")
	trash.queue_free()
	_update_restoration_visuals()
	ProgressionManager.evaluate()


func _on_deposit_requested() -> void:
	var items := player.bag_count
	var earned := Economy.deposit_value(player.collect_bag_contents())
	GameState.add_money(earned)
	GameState.add_compost(items)
	GameState.increment_stat("deposits")
	world.pulse_station()
	AudioManager.play_sfx("deposit")
	var above_station := world.station.global_position + Vector3(0, 2.4, 0)
	TRushFX.floating_text(self, above_station, "+%s" % Economy.format_money(earned), MONEY_COLOR, 96)
	TRushFX.burst(self, above_station, LEAF_COLOR, 24, 1.4)
	hud.show_message(tr("¡Reciclaje completado! +%s") % Economy.format_money(earned))
	_advance_tutorial("deposited")
	ProgressionManager.evaluate()
	GameState.save_game()


# --- Cámara de fotos -----------------------------------------------------

func _on_photo_requested(species_id: String) -> void:
	hud.photo_flash()
	AudioManager.play_sfx("photo")
	if species_id.is_empty():
		hud.show_message(tr("No hay ningún animal en la mira. Acércate y apunta con la mira."))
		return
	var species := GameData.get_species(species_id)
	var species_name := tr(str(species.get("name", species_id)))
	if ProgressionManager.is_species_photographed(species_id):
		hud.show_message(tr("Ya tienes la ficha completa de %s.") % species_name)
		return
	ProgressionManager.photograph(species_id)


func _on_species_photographed(species: Dictionary) -> void:
	var bonus: Dictionary = species.get("bonus", {})
	hud.show_message(tr("¡Ficha completa: %s! Bonus permanente: %s") % [tr(str(species.get("name", ""))), tr(str(bonus.get("text", "")))])
	_apply_upgrades()
	_refresh_bestiary()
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
	var earned := Economy.deposit_value(raw_reward) * factor
	GameState.add_money(earned)
	GameState.add_compost(items)
	TRushFX.floating_text(self, world.station.global_position + Vector3(_rng.randf_range(-1.0, 1.0), 2.0, 0), "+%s" % Economy.format_money(earned), Color(0.75, 0.95, 0.7), 40)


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
		lines.append(tr("(Se contaron %s: mejora la Bitácora de campo para más.)") % Economy.format_duration(float(report.get("counted_seconds", 0.0))))
	lines.append(tr("Eficiencia offline: %d%%") % int(round(AutomationManager.offline_efficiency() * 100.0)))
	lines.append("")
	lines.append(tr("Ecoturismo y bonos de carbono: %s") % Economy.format_money(float(report.get("passive", 0.0))))
	lines.append(tr("Voluntarios y drones: %s") % Economy.format_money(float(report.get("helpers", 0.0))))
	lines.append(tr("Compostadora: %s") % Economy.format_money(float(report.get("compost", 0.0))))
	if float(report.get("buildings", 0.0)) > 0.0:
		lines.append(tr("Depuradoras: %s") % Economy.format_money(float(report.get("buildings", 0.0))))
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
	if GameData.water_area_index(location.x, location.y) >= 0:
		hud.show_message(tr("No se puede plantar en el agua."))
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
	GameState.increment_stat("trees_planted")
	world.add_planted_tree(location, float(GameData.balance("planting.grow_seconds", 30.0)))
	var bonus := float(GameData.balance("passive_income.bonus_per_planted_tree", 0.0)) * 100.0
	hud.show_message(tr("Plantaste un árbol nativo (-%s). Ingreso por restauración +%d%%.") % [Economy.format_money(cost), int(round(bonus))])
	ProgressionManager.evaluate()
	GameState.save_game()


# --- Progresión ----------------------------------------------------------

func _on_species_unlocked(species: Dictionary) -> void:
	hud.show_message(tr(str(species.get("unlock_message", species.get("name", "")))))
	_spawn_species_actor(species)
	_refresh_bestiary()
	GameState.save_game()


func _on_zone_unlocked(zone: Dictionary) -> void:
	var zone_name := tr(str(zone.get("name", "")))
	world.open_barrier(str(zone.get("id", "")))
	AudioManager.play_sfx("barrier_open")
	var created := spawner.spawn_burst(zone, int(zone.get("unlock_trash", 0)))
	hud.show_message(tr("Nueva zona abierta: %s. Hay %d residuos que valen ×%s.") % [zone_name, created, String.num(float(zone.get("reward_multiplier", 1.0)), 1)])
	GameState.save_game()


func _on_achievement_unlocked(achievement: Dictionary) -> void:
	hud.show_message(tr("Logro desbloqueado: %s") % tr(str(achievement.get("name", ""))))
	AudioManager.play_sfx("achievement")
	if hud.is_panel_open("achievements"):
		_refresh_panel("achievements")
	GameState.save_game()


func _on_mission_completed(mission: Dictionary) -> void:
	var reward := float(mission.get("reward_money", 0.0))
	var reward_text := " (+%s)" % Economy.format_money(reward) if reward > 0.0 else ""
	hud.show_message(tr("Misión cumplida: %s%s") % [tr(str(mission.get("text", ""))), reward_text])
	_refresh_mission()


func _on_biome_unlocked(biome: Dictionary) -> void:
	hud.show_message(tr("Nuevo bioma disponible para renacer: %s") % tr(str(biome.get("display_name", ""))))


func _on_biome_restored(biome: Dictionary) -> void:
	hud.show_message(tr("¡%s restaurado al 100%%! Ya puedes renacer y ganar Semillas.") % tr(str(biome.get("display_name", ""))))
	GameState.save_game()


# --- Fauna ---------------------------------------------------------------

func _spawn_species_actor(species: Dictionary) -> void:
	var actor := WILDLIFE_SCRIPT.new() as TRushWildlife
	actor.configure(species)
	var area := str(species.get("spawn_area", ""))
	var water := _water_for_area(area)
	if water.has_area():
		actor.wander_bounds = water
		if area == "deep_water":
			# Cerca de la orilla, para que se vea desde la playa.
			actor.position = Vector3(_rng.randf_range(water.position.x + 20.0, water.end.x - 20.0), 0.0, water.position.y + _rng.randf_range(8.0, 14.0))
		else:
			actor.position = Vector3(_rng.randf_range(water.position.x, water.end.x), 0.0, _rng.randf_range(water.position.y, water.end.y))
	else:
		actor.position = _land_position()
	actor.name = "Wildlife_" + actor.species_id
	add_child(actor)
	if actor.nocturnal:
		actor.visible = not GameState.is_day


## Rectángulo del agua donde vive una especie acuática (vacío si es terrestre).
func _water_for_area(area: String) -> Rect2:
	if area.is_empty():
		return Rect2()
	var candidates: Array[Rect2] = []
	for water in GameData.water_areas():
		if bool(water.get("deep", false)) == (area == "deep_water"):
			candidates.append(GameData.water_rect(water))
	if candidates.is_empty():
		return Rect2()
	return candidates[_rng.randi_range(0, candidates.size() - 1)]


func _land_position() -> Vector3:
	var location := Vector3.ZERO
	for attempt in range(12):
		var angle := _rng.randf_range(0.0, TAU)
		var radius := _rng.randf_range(8.0, 22.0)
		location = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
		if GameData.water_area_index(location.x, location.z) < 0:
			break
	return location


func _restore_unlocked_wildlife() -> void:
	for species in ProgressionManager.unlocked_species_entries():
		_spawn_species_actor(species)


# --- Herramientas de desarrollador (solo versiones de depuración) ----------

## Panel 🛠 de la pausa: el dinero no pasa por add_money (no sube lifetime_money ni las
## Semillas que da renacer).
func _on_dev_action(action: String, amount: float) -> void:
	match action:
		"money":
			GameState.money += amount
			GameState.money_changed.emit(GameState.money)
		"seeds":
			GameState.seeds += int(amount)
			GameState.seeds_lifetime = maxi(GameState.seeds_lifetime, GameState.seeds)
		"phase":
			GameState.phase_time = _current_phase_duration()
		"battery":
			player.battery = player.battery_capacity
			player.battery_depleted = false
	_refresh_upgrades()
	for panel_id in ["talents", "rebirth"]:
		_refresh_panel(panel_id)
	_update_hud()
	GameState.save_game()


# --- Paneles (bestiario, logros, talentos, Renacer, estadísticas) ---------

func _refresh_panel(panel_id: String) -> void:
	match panel_id:
		"bestiary":
			_refresh_bestiary()
		"achievements":
			hud.set_achievements(_achievement_rows())
		"talents":
			hud.set_talents(GameState.seeds, _talent_branches())
		"rebirth":
			hud.set_rebirth_info(_rebirth_info())
		"stats":
			hud.update_stats(_stats_text())


func _refresh_bestiary() -> void:
	var biomes: Array[Dictionary] = []
	for biome_id in GameData.biome_ids():
		var definition := GameData.get_biome(biome_id)
		var entries: Array[Dictionary] = []
		var sighted := 0
		var photographed := 0
		var species_list := GameData.species_of(biome_id)
		species_list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("unlock_percent", 0)) < int(b.get("unlock_percent", 0)))
		for species in species_list:
			var species_id := str(species.get("id", ""))
			var state := "unknown"
			if ProgressionManager.is_species_photographed(species_id):
				state = "photographed"
				photographed += 1
				sighted += 1
			elif GameState.species_unlocked.has(species_id):
				state = "sighted"
				sighted += 1
			var bonus: Dictionary = species.get("bonus", {})
			entries.append({
				"name": species.get("name", ""), "scientific_name": species.get("scientific_name", ""), "state": state,
				"description": species.get("description", ""), "habitat": species.get("habitat", ""),
				"role": species.get("ecological_role", ""), "bonus_text": bonus.get("text", ""),
				"colors": species.get("colors", []), "unlock_percent": species.get("unlock_percent", 0),
				"nocturnal": species.get("nocturnal", false),
			})
		biomes.append({
			"id": biome_id, "name": definition.get("display_name", biome_id), "short_name": str(definition.get("display_name", biome_id)).get_slice(" · ", 0),
			"unlocked": GameState.biomes_unlocked.has(biome_id), "sighted": sighted, "photographed": photographed,
			"total": species_list.size(), "entries": entries,
		})
	hud.set_bestiary(biomes, GameState.current_biome)


func _achievement_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for achievement in GameData.achievements:
		var condition: Dictionary = achievement.get("condition", {})
		var target := maxf(1.0, float(condition.get("value", 1)))
		var current := minf(ProgressionManager.condition_current(condition), target)
		rows.append({
			"name": achievement.get("name", ""), "description": achievement.get("description", ""),
			"unlocked": GameState.achievements.has(str(achievement.get("id", ""))),
			"ratio": current / target,
			"progress_text": _progress_text(str(condition.get("type", "")), current, target),
		})
	return rows


## "3 / 10", "45% / 100%" o "$1.2K / $100K" según qué mide la condición.
func _progress_text(condition_type: String, current: float, target: float) -> String:
	match condition_type:
		"lifetime_money":
			return "%s / %s" % [Economy.format_money(current), Economy.format_money(target)]
		"restoration_percent":
			return "%d%% / %d%%" % [int(current), int(target)]
		_:
			return "%s / %s" % [Economy.format_number(floorf(current)), Economy.format_number(target)]


func _talent_branches() -> Array[Dictionary]:
	var branches: Array[Dictionary] = []
	for branch in GameData.talent_branches:
		var talents: Array[Dictionary] = []
		for talent in GameData.talents:
			if str(talent.get("branch", "")) != str(branch.get("id", "")):
				continue
			var talent_id := str(talent.get("id", ""))
			var rank := GameState.talent_rank(talent_id)
			var reason := ProgressionManager.talent_block_reason(talent_id)
			talents.append({
				"id": talent_id, "name": talent.get("name", ""), "description": talent.get("description", ""),
				"rank": rank, "max_rank": Economy.talent_max_rank(talent_id), "cost": Economy.talent_cost(talent_id, rank),
				"reason": reason,
			})
		branches.append({"name": branch.get("name", ""), "talents": talents})
	return branches


func _rebirth_info() -> Dictionary:
	var biomes: Array[Dictionary] = []
	for biome_id in GameData.biome_ids():
		var definition := GameData.get_biome(biome_id)
		var mechanic: Dictionary = definition.get("mechanic", {})
		biomes.append({
			"id": biome_id, "name": definition.get("display_name", biome_id), "description": definition.get("description", ""),
			"unlocked": GameState.biomes_unlocked.has(biome_id),
			"lock_text": ProgressionManager.condition_text(GameData.biome_unlock_condition(biome_id)),
			"value_multiplier": definition.get("value_multiplier", 1.0), "seed_multiplier": definition.get("seed_multiplier", 1.0),
			"mechanic": mechanic.get("description", ""),
		})
	return {
		"can": ProgressionManager.can_rebirth(), "percent": ProgressionManager.restoration_percent(),
		"seeds_preview": ProgressionManager.rebirth_seed_preview(), "seeds": GameState.seeds,
		"seeds_breakdown": _seeds_breakdown_text(),
		"current_biome": GameState.current_biome, "biomes": biomes,
	}


## De dónde salen las Semillas de este ciclo (se muestra en el panel de Renacer).
func _seeds_breakdown_text() -> String:
	var seeds := Economy.cycle_seeds()
	var lines: Array[String] = []
	var times := int(seeds.get("times_restored", 0))
	if times == 0:
		lines.append(tr("Restaurar el bioma: +%s (+%s por ser la primera vez)") % [String.num(float(seeds.get("restore", 0.0)), 1), String.num(float(seeds.get("first", 0.0)), 0)])
	else:
		lines.append(tr("Restaurar el bioma: +%s (ya lo restauraste %d veces: rinde menos)") % [String.num(float(seeds.get("restore", 0.0)), 1), times])
	lines.append(tr("Jefes de basura vencidos: +%s") % String.num(float(seeds.get("bosses", 0.0)), 1))
	lines.append(tr("Especies nuevas fotografiadas: +%s") % String.num(float(seeds.get("photos", 0.0)), 0))
	if float(seeds.get("multiplier", 1.0)) > 1.0:
		lines.append(tr("Talentos: ×%s") % String.num(float(seeds.get("multiplier", 1.0)), 2))
	if ProgressionManager.is_boss_gate_closed():
		lines.append(tr("La montaña de basura frena la restauración en %d%%: véncela con la aspiradora.") % int(GameData.boss_rule("gate_percent", 90)))
	return "
".join(lines)


func _stats_text() -> String:
	var elapsed := int(Time.get_ticks_msec() / 1000.0 - session_start_time)
	var lines: Array[String] = [
		tr("Fondos: %s") % Economy.format_money(GameState.money),
		tr("Ganado en total: %s") % Economy.format_money(GameState.lifetime_money),
		tr("Residuos recuperados: %d") % GameState.lifetime_trash,
		tr("Renaceres: %d · Semillas ganadas: %d") % [GameState.prestige_count, GameState.seeds_lifetime],
		tr("Especies avistadas: %d · fichas completas: %d de %d") % [GameState.species_unlocked.size(), GameState.species_photographed.size(), GameData.all_species.size()],
		tr("Biomas restaurados: %d de %d") % [GameState.biomes_restored.size(), GameData.biome_ids().size()],
		tr("Logros: %d / %d") % [ProgressionManager.achievement_count(), ProgressionManager.achievement_total()],
		tr("Combo máximo: %d · críticos: %d · raros: %d") % [GameState.stat_counter("max_combo"), GameState.stat_counter("critical_hits"), GameState.stat_counter("rare_collected")],
		tr("Árboles plantados: %d · depósitos: %d") % [GameState.stat_counter("trees_planted"), GameState.stat_counter("deposits")],
		tr("Tiempo de sesión: %02d:%02d") % [int(elapsed / 60.0), elapsed % 60],
	]
	return "\n".join(lines)


# --- Talentos y Renacer --------------------------------------------------

func _on_talent_requested(talent_id: String) -> void:
	var reason := ProgressionManager.talent_block_reason(talent_id)
	if not reason.is_empty():
		hud.show_message(reason)
		return
	ProgressionManager.buy_talent(talent_id)
	AudioManager.play_sfx("talent")
	var talent := GameData.get_talent(talent_id)
	hud.show_message(tr("Talento: %s (rango %d)") % [tr(str(talent.get("name", ""))), GameState.talent_rank(talent_id)])
	_apply_upgrades()
	_refresh_panel("talents")
	_refresh_upgrades()
	GameState.save_game()


## Renacer: se aplica en ProgressionManager y se recarga la escena para construir el
## bioma elegido desde cero (mundo, residuos, fauna y ayudantes iniciales).
func _on_rebirth_requested(biome_id: String) -> void:
	var gained := ProgressionManager.perform_rebirth(biome_id)
	if gained < 0:
		hud.show_message(tr("Necesitas restaurar el bioma al 100% para renacer."))
		return
	_pending_message = tr("¡Renaciste en %s! +%d Semillas. Gástalas en TALENTOS.") % [_biome_name(), gained]
	AudioManager.play_sfx("rebirth")
	GameState.save_game()
	get_tree().reload_current_scene.call_deferred()


# --- Tutorial ------------------------------------------------------------

func _current_tutorial_step() -> Dictionary:
	if GameState.tutorial_done or GameState.tutorial_step >= GameData.tutorial_steps.size():
		return {}
	return GameData.tutorial_steps[GameState.tutorial_step]


func _show_tutorial_step() -> void:
	var step := _current_tutorial_step()
	if step.is_empty():
		if not GameState.tutorial_done and GameState.tutorial_step >= GameData.tutorial_steps.size():
			GameState.tutorial_done = true
		hud.hide_tutorial()
		return
	_tutorial_timer = float(step.get("seconds", 0.0))
	hud.show_tutorial(tr(str(step.get("text", ""))))


func _advance_tutorial(trigger: String) -> void:
	var step := _current_tutorial_step()
	if step.is_empty() or str(step.get("trigger", "")) != trigger:
		return
	GameState.tutorial_step += 1
	_show_tutorial_step()


func _process_tutorial(delta: float) -> void:
	var step := _current_tutorial_step()
	if step.is_empty():
		return
	match str(step.get("trigger", "")):
		"moved":
			if Vector2(player.velocity.x, player.velocity.z).length() > MOVE_TUTORIAL_SPEED:
				_advance_tutorial("moved")
		"timer":
			_tutorial_timer -= delta
			if _tutorial_timer <= 0.0:
				_advance_tutorial("timer")


func _skip_tutorial() -> void:
	GameState.tutorial_done = true
	hud.hide_tutorial()
	GameState.save_game()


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
		row["look_text"] = _vacuum_look_text(purchasable_id, level)
		rows.append(row)
	return rows


## Línea de aspecto para las mejoras que cambian la aspiradora ("" para las demás).
func _vacuum_look_text(purchasable_id: String, level: int) -> String:
	if GameData.vacuum_look_part(purchasable_id).is_empty():
		return ""
	var current := GameData.vacuum_look(purchasable_id, level)
	var next := GameData.vacuum_look_next(purchasable_id, level)
	# Corto para que no ensanche la tienda: el nombre del aspecto ya dice qué parte es.
	var text := "▸ %s" % tr(str(current.get("name", "")))
	if next.is_empty():
		text += tr("  (aspecto final)")
	else:
		text += tr("  ·  siguiente en Nv. %d") % int(next.get("level", 0))
	return text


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
		hud.show_message(tr("Fondos insuficientes. Necesitas %s.") % Economy.format_money(needed))
		return
	GameState.set_upgrade_level(purchasable_id, level + quantity)
	GameState.increment_stat("upgrades_bought")
	AudioManager.play_sfx("purchase")
	_apply_upgrades()
	_sync_helpers()
	_refresh_upgrades()
	# Sin aviso por compra (el sonido y la fila de la tienda ya lo muestran); solo la
	# primera vez, si la mejora explica un control nuevo (la aspiradora).
	var purchase_message := str(definition.get("purchase_message", ""))
	if level == 0 and not purchase_message.is_empty():
		hud.show_message(tr(purchase_message))
	_advance_tutorial("bought")
	ProgressionManager.evaluate()
	GameState.save_game()


## Aplica los stats actuales (mejoras + talentos + especies) al jugador y a los ayudantes.
func _apply_upgrades() -> void:
	player.walk_speed = Economy.current_stat("walk_speed")
	player.sprint_speed = Economy.current_stat("sprint_speed")
	player.jump_velocity = Economy.current_stat("jump_velocity")
	player.air_jumps = int(Economy.current_stat("air_jumps"))
	player.vacuum_enabled = Economy.current_stat("vacuum_unlocked") >= 1.0
	var had_capacity := player.battery_capacity
	player.battery_capacity = maxf(1.0, Economy.current_stat("vacuum_battery"))
	player.battery_recharge = Economy.current_stat("vacuum_recharge")
	player.battery_restart_fraction = float(GameData.balance("vacuum.restart_fraction", 0.2))
	if player.battery_capacity > had_capacity:
		player.battery += player.battery_capacity - had_capacity
	player.vacuum_radius = Economy.current_stat("vacuum_radius")
	player.vacuum_pulls_per_second = float(GameData.balance("vacuum.pulls_per_second", 1.5)) * Economy.current_stat("vacuum_power")
	player.vacuum_pull_seconds = float(GameData.balance("vacuum.pull_seconds", 0.35))
	player.vacuum_cone_dot = float(GameData.balance("vacuum.cone_dot", 0.55))
	player.vacuum_hold_seconds = float(GameData.balance("vacuum.hold_seconds", 0.18))
	player.vacuum_max_pulls = int(GameData.balance("vacuum.max_pulls", 4))
	player.set_vacuum_looks(GameData.vacuum_look("tube", GameState.upgrade_level("vacuum_range")),
		GameData.vacuum_look("nozzle", GameState.upgrade_level("vacuum_power")))
	player.sync_vacuum_visibility()
	player.set_capacity(int(round(Economy.current_stat("bag_capacity"))))
	player.interaction_range = Economy.current_stat("interaction_range")
	var flashlight_level := int(Economy.current_stat("flashlight_level"))
	var extra := maxi(0, flashlight_level - 1)
	player.set_flashlight(flashlight_level,
		float(GameData.balance("flashlight.range", 16.0)) + extra * float(GameData.balance("flashlight.range_per_level", 0.0)),
		float(GameData.balance("flashlight.angle", 24.0)) + extra * float(GameData.balance("flashlight.angle_per_level", 0.0)),
		float(GameData.balance("flashlight.energy", 2.0)) + extra * float(GameData.balance("flashlight.energy_per_level", 0.0)))
	for node in helpers_root.get_children():
		var helper := node as TRushHelper
		if helper != null:
			helper.speed = AutomationManager.helper_speed(helper.automation_id)
			helper.capacity = AutomationManager.helper_capacity(helper.automation_id)


# --- Construcciones (depuradoras) -----------------------------------------

func _spawn_building(index: int) -> TRushBuilding:
	var entry := GameState.buildings[index]
	var definition := GameData.get_building(str(entry.get("id", "")))
	var building := BUILDING_SCRIPT.new() as TRushBuilding
	building.name = "Building_%d" % index
	buildings_root.add_child(building)
	building.configure(definition, index, int(entry.get("level", 1)))
	building.position = Vector3(float(entry.get("x", 0.0)), 0.0, float(entry.get("z", 0.0)))
	building.rotation.y = float(entry.get("rot", 0.0))
	building.collect_wanted.connect(_on_building_collect)
	building.trash_absorbed.connect(_on_building_absorbed)
	if building.kind == "basket":
		building.set_fruits(entry.get("fruits", []))
	return building


func _building_actor(index: int) -> TRushBuilding:
	for node in buildings_root.get_children():
		var building := node as TRushBuilding
		if building != null and building.index == index:
			return building
	return null


func _building_placement_error(building_id: String, location: Vector2) -> String:
	var locked := spawner.is_locked_location(Vector3(location.x, 0.0, location.y))
	return AutomationManager.building_placement_error(building_id, location, locked)


func _on_build_requested(building_id: String) -> void:
	var definition := GameData.get_building(building_id)
	if definition.is_empty():
		return
	if not ProgressionManager.condition_met(definition.get("unlock", {})):
		hud.show_message(ProgressionManager.condition_text(definition.get("unlock", {})))
		return
	if GameState.building_count(building_id) >= int(definition.get("max_per_biome", 1)):
		hud.show_message(tr("Ya construiste el máximo en este bioma. Mejóralas desde Automatización."))
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Primero el panel: el controlador ya emite el primer estado (verde/rojo) al empezar.
	hud.show_build_mode(tr(str(definition.get("name", building_id))))
	build_controller.start(definition)
	if bool(definition.get("placement", {}).get("needs_water", false)):
		hud.show_message(tr("Apunta a la orilla del agua: en verde se puede construir, en rojo no."))
	else:
		hud.show_message(tr("Apunta a un lugar libre: en verde se puede construir, en rojo no."))


func _on_building_placed(building_id: String, location: Vector2, rotation_y: float) -> void:
	# Se valida de nuevo: entre el último cuadro y el clic pudo cambiar el dinero.
	var error := _building_placement_error(building_id, location)
	if error.is_empty() and build_controller.is_blocked(location):
		error = tr("Hay un árbol u otro obstáculo en el medio.")
	if not error.is_empty():
		hud.show_message(error)
		return
	var cost := Economy.building_cost(building_id, GameState.building_count(building_id))
	if not GameState.spend_money(cost):
		hud.show_message(tr("Fondos insuficientes. Necesitas %s.") % Economy.format_money(cost))
		return
	var index := GameState.add_building(building_id, location, rotation_y)
	var is_basket := str(GameData.get_building(building_id).get("kind", "")) == "basket"
	if is_basket:
		GameState.buildings[index]["fruits"] = _random_fruits(int(GameData.basket_rules.get("slots", 3)))
	var building := _spawn_building(index)
	building.pulse()
	GameState.increment_stat("buildings_built")
	AudioManager.play_sfx("build_place")
	TRushFX.burst(self, building.global_position + Vector3(0, 1.5, 0), LEAF_COLOR, 28, 2.0)
	var name_text := tr(str(GameData.get_building(building_id).get("name", building_id)))
	if is_basket:
		hud.show_message(tr("Construiste la %s. Acércate y presiona E para elegir una fruta.") % name_text.to_lower())
	else:
		hud.show_message(tr("Construiste: %s (-%s). Mejórala desde Automatización.") % [name_text, Economy.format_money(cost)])
	hud.set_buildings(_building_rows())
	ProgressionManager.evaluate()
	GameState.save_game()


func _upgrade_building(index: int) -> void:
	if index < 0 or index >= GameState.buildings.size():
		return
	var entry := GameState.buildings[index]
	var building_id := str(entry.get("id", ""))
	var level := int(entry.get("level", 1))
	var cost := Economy.building_upgrade_cost(building_id, level)
	if cost < 0.0:
		hud.show_message(tr("Esa construcción ya está al máximo."))
		return
	if not GameState.spend_money(cost):
		hud.show_message(tr("Fondos insuficientes. Necesitas %s.") % Economy.format_money(cost))
		return
	entry["level"] = level + 1
	GameState.increment_stat("building_upgrades")
	AudioManager.play_sfx("purchase")
	var building := _building_actor(index)
	if building != null:
		building.set_level(level + 1)
		building.pulse()
		TRushFX.burst(self, building.global_position + Vector3(0, 1.5, 0), Color(0.5, 0.85, 1.0), 20, 1.6)
	hud.show_message(tr("Depuradora #%d mejorada a Nv. %d (-%s).") % [index + 1, level + 1, Economy.format_money(cost)])
	hud.set_buildings(_building_rows())
	GameState.save_game()


## Cada tanto la depuradora atrae los residuos libres que tiene cerca.
func _on_building_collect(building: TRushBuilding) -> void:
	var items := AutomationManager.building_collect_items(building.building_id, building.level)
	for trash in spawner.unclaimed_near(building.global_position, building.collect_radius, items):
		building.absorb(trash)


func _on_building_absorbed(building: TRushBuilding, trash: TrashPickup) -> void:
	if not is_instance_valid(trash) or not trash.is_in_group("garbage"):
		return
	var collect: Dictionary = GameData.get_building(building.building_id).get("collect", {})
	var earned := Economy.deposit_value(trash.reward_value) * float(collect.get("value_factor", 1.0))
	GameState.add_money(earned)
	GameState.add_compost(1)
	GameState.increment_stat("purifier_collected")
	TRushFX.floating_text(self, building.global_position + Vector3(0, 2.2, 0), "+%s" % Economy.format_money(earned), Color(0.6, 0.9, 1.0), 40)
	_register_collection(trash)


## Filas de la sección Construcciones en la pestaña Automatización.
func _building_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for definition in GameData.buildings:
		var building_id := str(definition.get("id", ""))
		var display_name := tr(str(definition.get("name", building_id)))
		var built := GameState.building_count(building_id)
		var maximum := int(definition.get("max_per_biome", 1))
		rows.append({"kind": "header", "id": building_id, "text": "%s · %s %d / %d" % [tr("CONSTRUCCIONES"), display_name, built, maximum]})
		rows.append({"kind": "note", "id": building_id, "text": tr(str(definition.get("description", "")))})
		var build_row := {"kind": "build", "id": building_id, "tooltip": tr(str(definition.get("description", "")))}
		var unlock: Dictionary = definition.get("unlock", {})
		if not ProgressionManager.condition_met(unlock):
			build_row["text"] = "🔒  %s\n%s" % [tr("Construir %s") % display_name, ProgressionManager.condition_text(unlock)]
			build_row["disabled"] = true
		elif built >= maximum:
			build_row["text"] = "%s\n%s" % [tr("Construir %s") % display_name, tr("Máximo por bioma alcanzado")]
			build_row["disabled"] = true
		elif str(definition.get("kind", "")) == "basket":
			build_row["text"] = "🧺  %s   ·   %s\n%s" % [tr("Construir %s") % display_name, tr("Gratis"), tr("Trae %d frutas: eliges 1 y te da un efecto temporal") % int(GameData.basket_rules.get("slots", 3))]
			build_row["disabled"] = build_controller.active
		else:
			var cost := Economy.building_cost(building_id, built)
			build_row["text"] = "🏗  %s   ·   %s\n%s" % [tr("Construir %s") % display_name, Economy.format_money(cost), tr("Ingreso %s · junta residuos cerca") % Economy.format_rate(AutomationManager.building_income_at(building_id, 1))]
			build_row["disabled"] = cost > GameState.money or build_controller.active
		rows.append(build_row)
		var number := 0
		for i in range(GameState.buildings.size()):
			var entry := GameState.buildings[i]
			if str(entry.get("id", "")) != building_id:
				continue
			number += 1
			if str(definition.get("kind", "")) == "basket":
				var fruit_count := (entry.get("fruits", []) as Array).size()
				rows.append({"kind": "upgrade", "id": building_id, "index": i, "disabled": true,
					"text": "%s #%d · %s\n%s" % [display_name, number, tr("%d / %d frutas") % [fruit_count, int(GameData.basket_rules.get("slots", 3))], tr("Acércate y presiona E para elegir una fruta")]})
				continue
			var level := int(entry.get("level", 1))
			var upgrade_cost := Economy.building_upgrade_cost(building_id, level)
			var row := {"kind": "upgrade", "id": building_id, "index": i}
			var current := Economy.format_rate(AutomationManager.building_income_at(building_id, level))
			if upgrade_cost < 0.0:
				row["text"] = "%s #%d · %s\n%s" % [display_name, number, tr("Nv. MÁX"), current]
				row["disabled"] = true
			else:
				row["text"] = "%s #%d · %s %d\n%s → %s   ·   %s" % [display_name, number, tr("Nv."), level, current, Economy.format_rate(AutomationManager.building_income_at(building_id, level + 1)), Economy.format_money(upgrade_cost)]
				row["disabled"] = upgrade_cost > GameState.money
			rows.append(row)
	return rows


# --- Cesta de frutas -------------------------------------------------------

## Frutas distintas al azar para llenar una cesta nueva.
func _random_fruits(count: int) -> Array:
	var ids: Array = []
	for fruit in GameData.fruits:
		ids.append(str(fruit.get("id", "")))
	ids.shuffle()
	return ids.slice(0, mini(count, ids.size()))


## Una fruta al azar, preferentemente una que la cesta todavía no tenga.
func _random_fruit_id(exclude: Array) -> String:
	var options: Array[String] = []
	for fruit in GameData.fruits:
		var fruit_id := str(fruit.get("id", ""))
		if not exclude.has(fruit_id):
			options.append(fruit_id)
	if options.is_empty():
		for fruit in GameData.fruits:
			options.append(str(fruit.get("id", "")))
	if options.is_empty():
		return ""
	return options[_rng.randi_range(0, options.size() - 1)]


## Cuenta regresiva de los efectos activos de las frutas.
func _tick_fruits(delta: float) -> void:
	if GameState.active_boosts.is_empty():
		return
	var expired: Array[String] = []
	for fruit_id: Variant in GameState.active_boosts.keys():
		var left := float(GameState.active_boosts[fruit_id]) - delta
		GameState.active_boosts[fruit_id] = left
		if left <= 0.0:
			expired.append(str(fruit_id))
	for fruit_id in expired:
		GameState.active_boosts.erase(fruit_id)
		hud.show_message(tr("Se terminó el efecto de %s.") % tr(str(GameData.get_fruit(fruit_id).get("name", fruit_id))))
	if not expired.is_empty():
		_apply_upgrades()
	_boost_hud_timer -= delta
	if _boost_hud_timer <= 0.0 or not expired.is_empty():
		_boost_hud_timer = 0.25
		_refresh_boosts_hud()


## Al amanecer cada cesta vuelve a dar sus frutas (una para elegir por día).
func _refill_baskets() -> void:
	var slots := int(GameData.basket_rules.get("slots", 3))
	var refilled := false
	for i in range(GameState.buildings.size()):
		var entry := GameState.buildings[i]
		if str(GameData.get_building(str(entry.get("id", ""))).get("kind", "")) != "basket":
			continue
		if (entry.get("fruits", []) as Array).size() >= slots:
			continue
		entry["fruits"] = _random_fruits(slots)
		refilled = true
		var actor := _building_actor(i)
		if actor != null:
			actor.set_fruits(entry["fruits"])
			actor.pulse()
	if refilled:
		hud.set_buildings(_building_rows())


func _refresh_boosts_hud() -> void:
	var parts := PackedStringArray()
	for fruit_id: Variant in GameState.active_boosts:
		var fruit := GameData.get_fruit(str(fruit_id))
		parts.append("● %s · %s\n   %s" % [tr(str(fruit.get("name", fruit_id))), Economy.format_clock(float(GameState.active_boosts[fruit_id])), tr(str(fruit.get("effect_text", "")))])
	hud.update_boosts("\n".join(parts))


## Índice de la cesta más cercana al alcance del jugador (-1 si no hay).
func _nearest_basket() -> int:
	var best := -1
	var best_distance := float(GameData.basket_rules.get("interact_radius", 3.2))
	var feet := Vector2(player.global_position.x, player.global_position.z)
	for node in buildings_root.get_children():
		var building := node as TRushBuilding
		if building == null or building.kind != "basket" or building.index < 0:
			continue
		var distance := feet.distance_to(Vector2(building.global_position.x, building.global_position.z))
		if distance <= best_distance:
			best_distance = distance
			best = building.index
	return best


## E cerca de una cesta: abre la elección de fruta.
func _on_interact_requested() -> void:
	if build_controller.active or hud.is_fruit_choice_open():
		return
	var index := _nearest_basket()
	if index < 0:
		return
	var entry := GameState.buildings[index]
	var fruits: Array = entry.get("fruits", [])
	if fruits.is_empty():
		hud.show_message(tr("Ya elegiste la fruta de hoy: la cesta vuelve a dar frutas al amanecer."))
		return
	_open_basket = index
	var options: Array[Dictionary] = []
	for slot in range(fruits.size()):
		var fruit := GameData.get_fruit(str(fruits[slot]))
		options.append({"slot": slot, "name": tr(str(fruit.get("name", fruits[slot]))),
			"effect": tr(str(fruit.get("effect_text", ""))),
			"color": GameData.to_color(fruit.get("color", []), Color.WHITE)})
	hud.show_fruit_choice(options, Economy.fruit_duration_seconds())


## Come la fruta elegida: su efecto dura `fruit_days` días (no se acumula, se renueva). Con
## *Frutas maduras* al máximo dura 2 días, así que se suman los efectos de dos frutas.
## Solo una por día: la cesta queda vacía hasta el próximo amanecer.
func _on_fruit_chosen(slot: int) -> void:
	var index := _open_basket
	_open_basket = -1
	if index < 0 or index >= GameState.buildings.size():
		return
	var entry := GameState.buildings[index]
	var fruits: Array = entry.get("fruits", [])
	if slot < 0 or slot >= fruits.size():
		return
	var fruit_id := str(fruits[slot])
	# Una fruta por día: las otras se pierden y la cesta se llena de nuevo al amanecer.
	fruits = []
	entry["fruits"] = fruits
	var fruit := GameData.get_fruit(fruit_id)
	var duration := Economy.fruit_duration_seconds()
	GameState.active_boosts[fruit_id] = maxf(float(GameState.active_boosts.get(fruit_id, 0.0)), duration)
	GameState.increment_stat("fruits_eaten")
	_apply_upgrades()
	var color := GameData.to_color(fruit.get("color", []), LEAF_COLOR)
	var actor := _building_actor(index)
	if actor != null:
		actor.set_fruits(fruits)
		actor.pulse()
		TRushFX.burst(self, actor.global_position + Vector3(0, 1.2, 0), color, 18, 1.4)
	AudioManager.play_sfx("purchase")
	hud.show_message(tr("Comiste %s: %s durante %s.") % [tr(str(fruit.get("name", fruit_id))), tr(str(fruit.get("effect_text", ""))), Economy.format_clock(duration)])
	_refresh_boosts_hud()
	hud.set_buildings(_building_rows())
	ProgressionManager.evaluate()
	GameState.save_game()


## Cartel de la compostera junto a la estación.
func _refresh_compost_bin() -> void:
	var level := GameState.upgrade_level("compost")
	var cap := float(AutomationManager.compost_config().get("stock_cap", 0.0))
	var text := tr("COMPOSTERA")
	if level <= 0:
		text += "\n" + tr("Material: %d / %d") % [int(GameState.compost_stock), int(cap)] + "\n" + tr("Cómprala en Automatización")
	else:
		text += " · " + tr("Nv. %d") % level
		text += "\n" + tr("Material: %d / %d") % [int(GameState.compost_stock), int(cap)]
		text += "\n" + (tr("Vende abono: %s") % Economy.format_rate(AutomationManager.compost_income_per_second()) if GameState.compost_stock > 0.0 else tr("Sin material: recicla residuos"))
	world.update_compost_bin(text, GameState.compost_stock / cap if cap > 0.0 else 0.0, level > 0)
