class_name TRushBossManager
extends Node3D
## Jefes de basura del bioma actual: aparecen al llegar a boss_rules.spawn_percent,
## se dividen en fragmentos al vencerlos y, cuando no queda ninguno, el bioma puede
## pasar del gate_percent al 100%. El estado (vida, posición, derrotado) vive en
## GameState.boss_state para que sobreviva al guardado.

signal boss_spawned(boss: TRushTrashBoss, is_root: bool)
signal boss_defeated(boss: TRushTrashBoss)
signal all_cleared(root: Dictionary)
signal player_hit(damage: float)
signal drops_requested(location: Vector3, count: int)
signal attack_started(boss: TRushTrashBoss)
signal wave_started(boss: TRushTrashBoss)

const SPLIT_OFFSET: float = 3.0

var player: Node3D
var root_definition: Dictionary = {}


func setup(target: Node3D) -> void:
	player = target
	root_definition = GameData.boss_for_biome(GameState.current_biome)
	if root_definition.is_empty() or GameState.boss_cleared:
		return
	for boss_id: String in GameData.boss_tree_ids(str(root_definition.get("id", ""))):
		var state: Variant = GameState.boss_state.get(boss_id, null)
		if state is Dictionary and not bool((state as Dictionary).get("defeated", false)):
			var location := Vector3(float((state as Dictionary).get("x", 0.0)), 0.0, float((state as Dictionary).get("z", 0.0)))
			_spawn(GameData.get_boss(boss_id), location, state as Dictionary)


func has_boss() -> bool:
	return not root_definition.is_empty()


## Hace aparecer al jefe si la restauración llegó al umbral. Devuelve el jefe nuevo o null.
func check_spawn(percent: int) -> TRushTrashBoss:
	if root_definition.is_empty() or GameState.boss_cleared:
		return null
	var root_id := str(root_definition.get("id", ""))
	if GameState.boss_state.has(root_id) or percent < int(GameData.boss_rule("spawn_percent", 60)):
		return null
	var home := GameData.to_vector3(root_definition.get("home", []))
	var state := {"health": float(root_definition.get("health", 100.0)), "defeated": false, "x": home.x, "z": home.z}
	GameState.boss_state[root_id] = state
	return _spawn(root_definition, home, state)


func _spawn(definition: Dictionary, location: Vector3, state: Dictionary) -> TRushTrashBoss:
	var boss := TRushTrashBoss.new()
	boss.name = "Boss_%s" % definition.get("id", "")
	boss.configure(definition, state, location)
	boss.target = player
	add_child(boss)
	boss.health_changed.connect(_on_health_changed)
	boss.defeated.connect(_on_defeated)
	boss.player_hit.connect(func(damage: float) -> void: player_hit.emit(damage))
	boss.drops_requested.connect(func(at: Vector3, count: int) -> void: drops_requested.emit(at, count))
	boss.attack_started.connect(func(attacker: TRushTrashBoss) -> void: attack_started.emit(attacker))
	boss.wave_started.connect(func(attacker: TRushTrashBoss) -> void: wave_started.emit(attacker))
	boss_spawned.emit(boss, str(definition.get("id", "")) == str(root_definition.get("id", "")))
	return boss


func active_bosses() -> Array[TRushTrashBoss]:
	var result: Array[TRushTrashBoss] = []
	for child in get_children():
		var boss := child as TRushTrashBoss
		if boss != null and not boss.is_defeated:
			result.append(boss)
	return result


## El jefe más cercano que está peleando con el jugador (para la barra del HUD).
func engaged_boss() -> TRushTrashBoss:
	var best: TRushTrashBoss = null
	var best_distance := INF
	for boss in active_bosses():
		if not boss.is_engaged():
			continue
		var distance := boss.global_position.distance_squared_to(player.global_position)
		if distance < best_distance:
			best_distance = distance
			best = boss
	return best


## Daño de la aspiradora: al jefe más cercano dentro del radio y del cono delante del jugador.
func vacuum_damage(origin: Vector3, forward: Vector3, radius: float, cone_dot: float, amount: float) -> TRushTrashBoss:
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	var best: TRushTrashBoss = null
	var best_distance := INF
	for boss in active_bosses():
		var offset := boss.global_position - origin
		offset.y = 0.0
		var distance := offset.length() - boss.body_radius()
		if distance > radius:
			continue
		if offset.length() > boss.body_radius() and flat_forward.dot(offset.normalized()) < cone_dot * 0.8:
			continue
		if distance < best_distance:
			best_distance = distance
			best = boss
	if best != null:
		best.apply_vacuum_damage(amount)
	return best


func _physics_process(_delta: float) -> void:
	for boss in active_bosses():
		var state: Variant = GameState.boss_state.get(boss.boss_id, null)
		if state is Dictionary:
			(state as Dictionary)["x"] = boss.global_position.x
			(state as Dictionary)["z"] = boss.global_position.z


func _on_health_changed(boss: TRushTrashBoss) -> void:
	var state: Variant = GameState.boss_state.get(boss.boss_id, null)
	if state is Dictionary:
		(state as Dictionary)["health"] = boss.health


func _on_defeated(boss: TRushTrashBoss) -> void:
	GameState.boss_state[boss.boss_id] = {"health": 0.0, "defeated": true, "x": boss.global_position.x, "z": boss.global_position.z}
	GameState.increment_stat("bosses_defeated")
	var children: Array = boss.definition.get("split", [])
	for index in range(children.size()):
		var child: Variant = children[index]
		if not child is Dictionary:
			continue
		var angle := TAU * float(index) / float(children.size()) + boss.rotation.y
		var location := boss.global_position + Vector3(cos(angle), 0.0, sin(angle)) * SPLIT_OFFSET
		var child_def := child as Dictionary
		var state := {"health": float(child_def.get("health", 50.0)), "defeated": false, "x": location.x, "z": location.z}
		GameState.boss_state[str(child_def.get("id", ""))] = state
		var spawned := _spawn(child_def, location, state)
		spawned.home = boss.home
	boss_defeated.emit(boss)
	if is_cleared():
		GameState.boss_cleared = true
		all_cleared.emit(root_definition)


## Todos los jefes del bioma (el principal y sus fragmentos) están derrotados.
func is_cleared() -> bool:
	if root_definition.is_empty():
		return true
	for boss_id: String in GameData.boss_tree_ids(str(root_definition.get("id", ""))):
		var state: Variant = GameState.boss_state.get(boss_id, null)
		if not state is Dictionary or not bool((state as Dictionary).get("defeated", false)):
			return false
	return true
