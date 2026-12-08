extends Node3D
## Orquestador de la escena principal: construye el mundo a partir de los datos
## del bioma y conecta jugador, HUD y autoloads (GameState, Economy, ProgressionManager).

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const TRASH_SCENE := preload("res://scenes/garbage/trash.tscn")
const HUD_SCRIPT := preload("res://scripts/ui/hud.gd")
const WILDLIFE_SCRIPT := preload("res://scripts/environment/wildlife_actor.gd")
const PLAYER_SPAWN := Vector3(0, 1, 7)

var player: TRushPlayer
var hud: TRushHUD
var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var station: Node3D
var session_start_time: float = 0.0
var buy_mode: int = 1
var _waste_materials: Dictionary = {}


func _ready() -> void:
	session_start_time = Time.get_ticks_msec() / 1000.0
	GameState.load_game()
	ProgressionManager.evaluate(true)
	_build_world()
	_spawn_player()
	_spawn_trash()
	_spawn_station()
	_create_hud()
	_restore_unlocked_wildlife()
	_connect_systems()
	_apply_upgrades()
	_on_phase_changed(false)
	_update_hud()
	GameState.autosave_enabled = true


func _exit_tree() -> void:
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
	_update_sun()
	if hud:
		hud.update_phase(GameState.is_day, int(ceil(duration - GameState.phase_time)))
		if hud.stats_panel.visible:
			hud.update_stats(
				Economy.format_money(GameState.money),
				GameState.lifetime_trash,
				GameState.prestige_count,
				"%d / %d" % [ProgressionManager.achievement_count(), ProgressionManager.achievement_total()],
				int(Time.get_ticks_msec() / 1000.0 - session_start_time)
			)


# --- Ciclo día/noche -----------------------------------------------------

func _current_phase_duration() -> float:
	return Economy.current_stat("day_duration" if GameState.is_day else "night_duration")


func _on_phase_changed(announce: bool) -> void:
	if player:
		player.collection_enabled = GameState.is_day
	_refresh_upgrades()
	if announce and hud:
		hud.show_message(tr("Comienza el día: ¡a limpiar!") if GameState.is_day else tr("Llegó la noche: momento de invertir en mejoras."))
	if announce and not GameState.is_day:
		GameState.save_game()


func _update_sun() -> void:
	if sun == null:
		return
	var phase := GameState.phase_time / _current_phase_duration()
	if GameState.is_day:
		sun.light_energy = lerpf(1.1, 0.65, phase)
		sun.rotation_degrees.x = lerpf(-48.0, -8.0, phase)
	else:
		sun.light_energy = 0.12
		sun.rotation_degrees.x = -12.0
	if world_environment and world_environment.environment:
		world_environment.environment.ambient_light_energy = 0.65 if GameState.is_day else 0.18


# --- Mundo ---------------------------------------------------------------

func _build_world() -> void:
	var world_size := float(GameData.world_param("size", 120.0))
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.position.y = -0.5
	add_child(ground)
	var ground_mesh := MeshInstance3D.new()
	var plane := BoxMesh.new()
	plane.size = Vector3(world_size, 1, world_size)
	ground_mesh.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.20, 0.32, 0.19)
	ground_mesh.material_override = ground_material
	ground.add_child(ground_mesh)
	var ground_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(world_size, 1, world_size)
	ground_shape.shape = box
	ground.add_child(ground_shape)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)

	world_environment = WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.30, 0.43)
	sky_material.sky_horizon_color = Color(0.65, 0.73, 0.68)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.62, 0.52)
	environment.ambient_light_energy = 0.65
	world_environment.environment = environment
	add_child(world_environment)

	var trees := Node3D.new()
	trees.name = "Trees"
	add_child(trees)
	var world_seed := int(GameData.world_param("seed", 74129))
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	# Generador aparte para el aspecto: así el color no altera las posiciones.
	var look_rng := RandomNumberGenerator.new()
	look_rng.seed = world_seed + 1
	var min_radius := float(GameData.world_param("tree_min_radius", 19.0))
	var max_radius := float(GameData.world_param("tree_max_radius", 54.0))
	for i in range(int(GameData.world_param("tree_count", 64))):
		var angle := rng.randf_range(0.0, TAU)
		var radius := rng.randf_range(min_radius, max_radius)
		_create_tree(trees, Vector3(cos(angle) * radius, 0, sin(angle) * radius), look_rng)
	_populate_ground_detail(rng, trees)
	_create_zone_markers()


func _create_tree(parent: Node3D, location: Vector3, look_rng: RandomNumberGenerator) -> void:
	var tree := Node3D.new()
	tree.position = location
	parent.add_child(tree)
	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.34
	trunk_mesh.height = 2.4
	trunk.mesh = trunk_mesh
	trunk.position.y = 1.2
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color(0.28, 0.16, 0.09)
	trunk.material_override = bark
	tree.add_child(trunk)
	var crown := MeshInstance3D.new()
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.35
	crown_mesh.height = 2.7
	crown.mesh = crown_mesh
	crown.position.y = 3.0
	var leaves := StandardMaterial3D.new()
	leaves.albedo_color = Color(0.10 + look_rng.randf() * 0.08, 0.27 + look_rng.randf() * 0.12, 0.12 + look_rng.randf() * 0.07)
	leaves.roughness = 1.0
	crown.material_override = leaves
	tree.add_child(crown)
	var crown_second := MeshInstance3D.new()
	var crown_mesh_second := SphereMesh.new()
	crown_mesh_second.radius = 0.95
	crown_mesh_second.height = 1.9
	crown_second.mesh = crown_mesh_second
	crown_second.position = Vector3(0.65, 3.25, 0.15)
	crown_second.material_override = leaves
	tree.add_child(crown_second)
	tree.rotation.y = look_rng.randf_range(0.0, TAU)


func _populate_ground_detail(rng: RandomNumberGenerator, parent: Node3D) -> void:
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var grass_materials: Array[StandardMaterial3D] = []
	for color: Color in [Color(0.24, 0.39, 0.18), Color(0.34, 0.43, 0.20), Color(0.43, 0.42, 0.22)]:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 1.0
		grass_materials.append(material)
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = Color(0.34, 0.36, 0.32)
	rock_material.roughness = 1.0
	for i in range(int(GameData.world_param("grass_tufts", 360))):
		var tuft := Node3D.new()
		tuft.position = Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var blade_count := rng.randi_range(3, 5)
		for blade in range(blade_count):
			var mesh_node := MeshInstance3D.new()
			var blade_mesh := BoxMesh.new()
			blade_mesh.size = Vector3(0.035, rng.randf_range(0.18, 0.42), 0.045)
			mesh_node.mesh = blade_mesh
			mesh_node.position = Vector3(rng.randf_range(-0.12, 0.12), blade_mesh.size.y * 0.5, rng.randf_range(-0.12, 0.12))
			mesh_node.rotation.z = rng.randf_range(-0.35, 0.35)
			mesh_node.material_override = grass_materials[rng.randi_range(0, grass_materials.size() - 1)]
			tuft.add_child(mesh_node)
		parent.add_child(tuft)
	var rock_extent := half_extent - 1.0
	for i in range(int(GameData.world_param("rocks", 95))):
		var rock := MeshInstance3D.new()
		var rock_mesh := SphereMesh.new()
		rock_mesh.radius = rng.randf_range(0.22, 0.72)
		rock_mesh.height = rock_mesh.radius * rng.randf_range(0.75, 1.35)
		rock.mesh = rock_mesh
		rock.position = Vector3(rng.randf_range(-rock_extent, rock_extent), rock_mesh.radius * 0.34, rng.randf_range(-rock_extent, rock_extent))
		rock.scale = Vector3(rng.randf_range(0.8, 1.6), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.5))
		rock.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0, TAU), rng.randf_range(-0.2, 0.2))
		rock.material_override = rock_material
		parent.add_child(rock)


func _create_zone_markers() -> void:
	for zone in GameData.zones():
		var sign_root := Node3D.new()
		sign_root.name = "Zone_" + str(zone.get("id", ""))
		sign_root.position = GameData.to_vector3(zone.get("position", []))
		add_child(sign_root)
		var post := MeshInstance3D.new()
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.16, 1.8, 0.16)
		post.mesh = post_mesh
		post.position.y = 0.9
		sign_root.add_child(post)
		var label := Label3D.new()
		var zone_name := tr(str(zone.get("name", ""))).to_upper()
		var required := int(zone.get("unlock_percent", 0))
		label.text = zone_name if required <= 0 else tr("%s · %d%% DE RESTAURACIÓN") % [zone_name, required]
		label.position.y = 2.0
		label.font_size = 32
		label.modulate = GameData.to_color(zone.get("color", []))
		sign_root.add_child(label)


func _spawn_station() -> void:
	station = Node3D.new()
	station.name = "RecyclingStation"
	station.position = Vector3.ZERO
	station.add_to_group("recycling_station")
	add_child(station)
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.0
	base_mesh.bottom_radius = 1.15
	base_mesh.height = 0.8
	base.mesh = base_mesh
	base.position.y = 0.4
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.48, 0.35)
	base.material_override = material
	station.add_child(base)
	var bin_colors: Array[Color] = [Color(0.15, 0.55, 0.78), Color(0.78, 0.68, 0.18), Color(0.18, 0.62, 0.38)]
	for i in range(bin_colors.size()):
		var bin := MeshInstance3D.new()
		var bin_mesh := BoxMesh.new()
		bin_mesh.size = Vector3(0.48, 0.78, 0.48)
		bin.mesh = bin_mesh
		bin.position = Vector3(-0.68 + float(i) * 0.68, 0.82, 0.0)
		var bin_material := StandardMaterial3D.new()
		bin_material.albedo_color = bin_colors[i]
		bin.material_override = bin_material
		station.add_child(bin)
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.18
	ring_mesh.outer_radius = 1.28
	ring.mesh = ring_mesh
	ring.position.y = 0.82
	ring.material_override = material
	station.add_child(ring)
	var station_label := Label3D.new()
	station_label.text = tr("RECICLAJE") + "\n[E]"
	station_label.position.y = 1.6
	station_label.font_size = 48
	station_label.modulate = Color(0.85, 1.0, 0.88)
	station.add_child(station_label)


# --- Residuos ------------------------------------------------------------

## Posiciones de todos los residuos del ciclo actual. Siempre consume el RNG para
## todos los índices, así cada índice cae en el mismo lugar al recargar.
func trash_layout() -> Array[Vector3]:
	var biome := GameData.biome
	var rng := RandomNumberGenerator.new()
	rng.seed = int(biome.get("trash_seed", 90317)) + GameState.prestige_count
	var half_extent := float(biome.get("trash_spawn_half_extent", 49.0))
	var min_distance := float(biome.get("trash_min_distance_from_center", 7.0))
	var result: Array[Vector3] = []
	for i in range(ProgressionManager.total_trash()):
		var location := Vector3.ZERO
		for attempt in range(20):
			location = Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
			if location.length() > min_distance:
				break
		result.append(location)
	return result


func _spawn_trash() -> void:
	var types := GameData.waste_types
	if types.is_empty():
		push_error("main: no hay tipos de residuo en data/waste/waste_types.json.")
		return
	var layout := trash_layout()
	for i in range(layout.size()):
		if GameState.is_trash_collected(i):
			continue
		var waste: Dictionary = types[i % types.size()]
		var trash := TRASH_SCENE.instantiate() as TrashPickup
		trash.name = "Trash_%d" % i
		trash.spawn_index = i
		trash.position = layout[i]
		trash.configure(waste, _waste_material(waste))
		add_child(trash)


func _waste_material(waste: Dictionary) -> StandardMaterial3D:
	var waste_id := str(waste.get("id", ""))
	if not _waste_materials.has(waste_id):
		var material := StandardMaterial3D.new()
		material.albedo_color = GameData.to_color(waste.get("color", []))
		material.metallic = float(waste.get("metallic", 0.0))
		material.roughness = float(waste.get("roughness", 0.7))
		_waste_materials[waste_id] = material
	return _waste_materials[waste_id]


# --- Jugador y HUD -------------------------------------------------------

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
	hud.set_upgrade_definitions(GameData.upgrades)
	hud.set_buy_mode(buy_mode)
	hud.update_mission(tr("Recolectá residuos y llevalos a reciclar"))
	_refresh_bestiary()


func _connect_systems() -> void:
	player.inventory_changed.connect(_on_inventory_changed)
	player.deposit_requested.connect(_on_deposit_requested)
	player.trash_collected.connect(_on_trash_collected)
	hud.upgrade_requested.connect(_buy_upgrade)
	hud.buy_mode_changed.connect(_on_buy_mode_changed)
	hud.prestige_requested.connect(_perform_prestige)
	GameState.money_changed.connect(_on_money_changed)
	ProgressionManager.species_unlocked.connect(_on_species_unlocked)
	ProgressionManager.zone_unlocked.connect(_on_zone_unlocked)
	ProgressionManager.achievement_unlocked.connect(_on_achievement_unlocked)


func _update_hud() -> void:
	if hud == null:
		return
	hud.update_money(Economy.format_money(GameState.money))
	hud.update_bag(player.bag_count, player.bag_capacity)
	hud.update_progress(ProgressionManager.restoration_percent())


func _on_inventory_changed(current: int, capacity: int) -> void:
	GameState.bag_count = player.bag_count
	GameState.bag_reward_total = player.bag_reward_total
	if hud:
		hud.update_bag(current, capacity)


func _on_money_changed(_amount: float) -> void:
	if hud:
		hud.update_money(Economy.format_money(GameState.money))
	_refresh_upgrades()


func _on_trash_collected(spawn_index: int, _bag_space: int, _reward: float) -> void:
	GameState.mark_trash_collected(spawn_index)
	GameState.lifetime_trash += 1
	hud.update_progress(ProgressionManager.restoration_percent())
	ProgressionManager.evaluate()


func _on_deposit_requested() -> void:
	var earned := Economy.deposit_value(player.collect_bag_contents())
	GameState.add_money(earned)
	hud.update_mission(tr("Seguí explorando y recuperá el ecosistema"))
	if station:
		var pulse := create_tween()
		pulse.tween_property(station, "scale", Vector3.ONE * 1.12, 0.12)
		pulse.tween_property(station, "scale", Vector3.ONE, 0.2)
	hud.show_message(tr("¡Reciclaje completado! +%s") % Economy.format_money(earned))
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
	actor.position = Vector3(randf_range(-7.0, 7.0), 0.0, randf_range(-7.0, 7.0))
	actor.name = "Wildlife_" + actor.species_id
	add_child(actor)


func _restore_unlocked_wildlife() -> void:
	for species in ProgressionManager.unlocked_species_entries():
		_spawn_species_actor(species)


func _refresh_bestiary() -> void:
	if hud:
		hud.set_bestiary(ProgressionManager.unlocked_species_entries())


# --- Mejoras -------------------------------------------------------------

func _on_buy_mode_changed(mode: int) -> void:
	buy_mode = mode
	_refresh_upgrades()


func _upgrade_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for upgrade in GameData.upgrades:
		var upgrade_id := str(upgrade.get("id", ""))
		var level := GameState.upgrade_level(upgrade_id)
		var quantity := Economy.display_quantity(upgrade_id, level, GameState.money, buy_mode)
		var cost := Economy.bulk_cost(upgrade_id, level, quantity)
		rows.append({
			"id": upgrade_id,
			"name": upgrade.get("name", upgrade_id),
			"level": level,
			"quantity": quantity,
			"maxed": Economy.is_maxed(upgrade_id, level),
			"affordable": quantity > 0 and cost <= GameState.money,
			"cost_text": Economy.format_money(cost),
			"current_text": Economy.format_upgrade_value(upgrade_id, Economy.upgrade_display_value(upgrade_id, level)),
			"next_text": Economy.format_upgrade_value(upgrade_id, Economy.upgrade_display_value(upgrade_id, level + maxi(quantity, 1))),
		})
	return rows


func _refresh_upgrades() -> void:
	if hud:
		hud.refresh_upgrades(_upgrade_rows(), not GameState.is_day)


func _buy_upgrade(upgrade_id: String) -> void:
	if GameState.is_day:
		hud.show_message(tr("Las mejoras solo se compran de noche."))
		return
	var upgrade := GameData.get_upgrade(upgrade_id)
	if upgrade.is_empty():
		return
	var upgrade_name := tr(str(upgrade.get("name", upgrade_id)))
	var level := GameState.upgrade_level(upgrade_id)
	if Economy.is_maxed(upgrade_id, level):
		hud.show_message(tr("%s ya está al máximo.") % upgrade_name)
		return
	var quantity := Economy.resolve_quantity(upgrade_id, level, GameState.money, buy_mode)
	var cost := Economy.bulk_cost(upgrade_id, level, quantity)
	if quantity <= 0 or not GameState.spend_money(cost):
		var needed := Economy.bulk_cost(upgrade_id, level, Economy.display_quantity(upgrade_id, level, GameState.money, buy_mode))
		hud.show_message(tr("Fondos insuficientes. Necesitás %s.") % Economy.format_money(needed))
		return
	GameState.set_upgrade_level(upgrade_id, level + quantity)
	_apply_upgrades()
	_refresh_upgrades()
	hud.show_message(tr("Mejora adquirida: %s (Nv. %d) · -%s") % [upgrade_name, level + quantity, Economy.format_money(cost)])
	GameState.save_game()


func _apply_upgrades() -> void:
	if player == null:
		return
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
	for trash in get_tree().get_nodes_in_group("garbage"):
		trash.remove_from_group("garbage")
		trash.queue_free()
	_spawn_trash()
	var reward := Economy.prestige_money_reward(GameState.prestige_count)
	GameState.add_money(reward)
	hud.update_progress(ProgressionManager.restoration_percent())
	hud.show_message(tr("¡Prestigio %d! Mejoras conservadas y +%s.") % [GameState.prestige_count, Economy.format_money(reward)])
	ProgressionManager.evaluate()
	GameState.save_game()
