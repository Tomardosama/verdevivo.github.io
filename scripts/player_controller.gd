extends CharacterBody3D
class_name TRushPlayer
## Jugador en primera persona. Las acciones de input se definen en project.godot.
## Sus stats (velocidad, capacidad, alcance) los fija main.gd a partir de Economy.

signal inventory_changed(current: int, capacity: int)
signal deposit_requested
## E lejos de la estación: main decide si hay algo cerca para usar (p. ej. la cesta).
signal interact_requested
## La batería solar de la aspiradora se vació (vuelve a andar al recargar un poco).
signal vacuum_battery_empty
## El jugador apunta a un residuo; main.gd decide la recompensa (combo, crítico) y llama a add_to_bag.
signal collect_requested(trash: TrashPickup)
signal plant_requested(location: Vector2)
## Cámara de fotos (F): `species_id` vacío si no había ningún animal en la mira.
signal photo_requested(species_id: String)
## Se liberó (`released` = true) o se volvió a capturar el mouse con Tab / clic derecho / Back.
signal cursor_toggled(released: bool)
signal jumped
signal flashlight_toggled(on: bool)
## El segundo salto rinde un poco menos que el primero.
const AIR_JUMP_FACTOR: float = 0.9
## La aspiradora empezó (true) o dejó (false) de aspirar.
signal vacuum_toggled(active: bool)
## Se mantiene la aspiradora encendida; main.gd lo usa para dañar a los jefes de basura.
signal vacuum_tick(delta: float)
## Quiso juntar o aspirar con la bolsa llena (como mucho cada BAG_FULL_NOTICE_SECONDS).
signal bag_full_attempted
## Velocidad con la que la aspiradora arrastra lo que está en el cono mientras espera
## turno para tragarlo (así se ve que aspira todo el tiempo que se mantiene el clic).
const VACUUM_DRAG_SPEED: float = 1.6
const BAG_FULL_NOTICE_SECONDS: float = 3.0
signal health_changed(current: float, maximum: float)
## Le pegó un jefe de basura (para el sonido y el destello rojo).
signal damaged(amount: float)
## La vida llegó a 0: main.gd vacía la bolsa y lo lleva a la estación.
signal fainted

## Capa de física donde está el Area3D de la fauna (ver TRushWildlife.PHOTO_LAYER).
const PHOTO_MASK: int = 8

@export_group("Movement")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.0
## Velocidad vertical del salto (economy.base_stats.jump_velocity); 5 m/s ≈ 1,3 m de alto.
@export var jump_velocity: float = 5.0
## Saltos extra en el aire (talento Salto de tero: doble salto).
@export var air_jumps: int = 0
var _air_jumps_used: int = 0
@export var mouse_sensitivity: float = 0.0025
@export var gamepad_look_speed: float = 2.6
@export var invert_y: bool = false
@export var camera_min_angle: float = -80.0
@export var camera_max_angle: float = 80.0

@export_group("Inventory")
@export var bag_capacity: int = 5
@export var interaction_range: float = 5.0
@export var deposit_radius: float = 3.5
@export var photo_range: float = 45.0

@export_group("Vacuum")
## Se habilita al comprar la aspiradora; los valores los fija main.gd desde Economy.
@export var vacuum_enabled: bool = false
@export var vacuum_radius: float = 3.0
@export var vacuum_pulls_per_second: float = 1.5
@export var vacuum_pull_seconds: float = 0.35
@export var vacuum_cone_dot: float = 0.55
@export var vacuum_hold_seconds: float = 0.18
@export var vacuum_max_pulls: int = 4

@export_group("Health")
@export var max_health: float = 100.0
@export var regen_per_second: float = 8.0
@export var regen_delay: float = 4.0
@export var invulnerable_seconds: float = 0.8

var health: float = 100.0
var _since_damage: float = 999.0

var bag_count: int = 0
var bag_reward_total: float = 0.0
var camera_pivot: Node3D
var game_camera: Camera3D
## FOV de las opciones; el efecto de recoger lo achica un instante y vuelve a este valor.
var base_fov: float = 80.0
var vacuum_active: bool = false
## Batería solar: segundos de aspiración disponibles y cuánto recarga por segundo.
var battery_capacity: float = 25.0
var battery_recharge: float = 0.45
var battery: float = 25.0
## 1 a pleno sol, menos de noche (lo actualiza main cada cuadro).
var solar_factor: float = 1.0
## Al agotarse no arranca hasta tener esta fracción de carga.
var battery_restart_fraction: float = 0.2
var battery_depleted: bool = false
## Modo construir activo: el clic coloca la construcción, no recoge ni aspira.
var build_mode: bool = false
## Devuelve true si hay un panel de la interfaz abierto (lo asigna main con el HUD).
var cursor_lock_check: Callable
## Lo que hay en la mira (lo dibuja la mira del HUD); ver update_aim_state().
var aim_state: int = 0
## Linterna (talento): rango 0 = no la tiene. Se prende sola de noche; L la apaga.
var flashlight_level: int = 0
var flashlight_wanted: bool = true
var flashlight: SpotLight3D
var _is_night: bool = false
var _flashlight_energy: float = 2.0
var _collect_held: float = 0.0
var _bag_full_cooldown: float = 0.0
var _pull_budget: float = 0.0
var _pulls_in_flight: int = 0
var _vacuum_visual: Node3D
var _vacuum_particles: CPUParticles3D
var _vacuum_model: TRushVacuumModel
## Aspecto del tubo y la boquilla (tramos de data/art/vacuum_looks.json); ver set_vacuum_looks().
var vacuum_tube_look: Dictionary = {}
var vacuum_nozzle_look: Dictionary = {}


func _ready() -> void:
	# Pendientes de hasta 52° se caminan: así se suben las rocas chicas sin frenar.
	floor_max_angle = deg_to_rad(52.0)
	floor_snap_length = 0.35
	camera_pivot = get_node_or_null("CameraPivot")
	game_camera = get_node_or_null("CameraPivot/Camera3D")
	if camera_pivot == null or game_camera == null:
		push_error("TRushPlayer: faltan CameraPivot o Camera3D.")
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Settings.settings_changed.connect(apply_settings)
	apply_settings()
	inventory_changed.emit(bag_count, bag_capacity)
	health = max_health
	health_changed.emit(health, max_health)


# --- Linterna ------------------------------------------------------------

## Configura la linterna según el rango del talento (0 la quita).
func set_flashlight(level: int, light_range: float, angle_degrees: float, energy: float) -> void:
	flashlight_level = maxi(0, level)
	if flashlight_level > 0 and flashlight == null and game_camera != null:
		flashlight = SpotLight3D.new()
		flashlight.name = "Flashlight"
		flashlight.light_color = Color(1.0, 0.95, 0.82)
		flashlight.spot_attenuation = 0.9
		flashlight.spot_angle_attenuation = 1.6
		flashlight.shadow_enabled = false
		flashlight.light_energy = 0.0
		flashlight.visible = false
		# Un poco abajo y a la derecha de la cámara, como si la llevara en la mano.
		flashlight.position = Vector3(0.25, -0.2, 0.0)
		game_camera.add_child(flashlight)
	if flashlight == null:
		return
	flashlight.spot_range = light_range
	flashlight.spot_angle = angle_degrees
	_flashlight_energy = energy
	_update_flashlight()


func set_night(is_night: bool) -> void:
	_is_night = is_night
	_update_flashlight()


func is_flashlight_on() -> bool:
	return flashlight != null and flashlight_level > 0 and flashlight_wanted and _is_night


func _update_flashlight() -> void:
	if flashlight == null:
		return
	var on := is_flashlight_on()
	if on:
		flashlight.visible = true
	var fade := flashlight.create_tween()
	fade.tween_property(flashlight, "light_energy", _flashlight_energy if on else 0.0, 0.35)
	if not on:
		fade.tween_callback(func() -> void:
			if not is_flashlight_on():
				flashlight.visible = false)


## Sensibilidad, invertir Y y FOV desde las opciones del jugador.
func apply_settings() -> void:
	mouse_sensitivity = Settings.get_float("mouse_sensitivity")
	invert_y = Settings.get_bool("invert_y")
	gamepad_look_speed = Settings.get_float("gamepad_look_speed")
	if game_camera:
		game_camera.fov = Settings.get_float("fov")
		base_fov = game_camera.fov


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_cursor"):
		var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if captured else Input.MOUSE_MODE_CAPTURED
		cursor_toggled.emit(captured)
		return
	if event.is_action_pressed("flashlight") and flashlight_level > 0:
		flashlight_wanted = not flashlight_wanted
		flashlight_toggled.emit(flashlight_wanted)
		_update_flashlight()
		return
	if event.is_action_pressed("collect"):
		if build_mode:
			return
		if event is InputEventMouseButton and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			# Con un panel abierto (talentos, logros, cesta…) el clic no recaptura el mouse.
			if cursor_lock_check.is_valid() and bool(cursor_lock_check.call()):
				return
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		else:
			_try_collect()
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_look(motion.relative * mouse_sensitivity)


func _look(amount: Vector2) -> void:
	rotate_y(-amount.x)
	if camera_pivot:
		var vertical := -amount.y if not invert_y else amount.y
		camera_pivot.rotation.x = clamp(camera_pivot.rotation.x + vertical, deg_to_rad(camera_min_angle), deg_to_rad(camera_max_angle))


func _physics_process(delta: float) -> void:
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down")
	if stick.length() > 0.0:
		_look(stick * gamepad_look_speed * delta)
	var input_vector := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var direction := (global_basis * Vector3(input_vector.x, 0.0, input_vector.y)).normalized()
	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity.y -= float(ProjectSettings.get_setting("physics/3d/default_gravity")) * delta
		if Input.is_action_just_pressed("jump") and _air_jumps_used < air_jumps:
			_air_jumps_used += 1
			velocity.y = jump_velocity * AIR_JUMP_FACTOR
			jumped.emit()
			TRushFX.burst(get_parent(), global_position, Color(0.85, 0.92, 0.8), 14, 1.6)
	elif Input.is_action_just_pressed("jump"):
		_air_jumps_used = 0
		velocity.y = jump_velocity
		jumped.emit()
	else:
		_air_jumps_used = 0
		velocity.y = 0.0
	move_and_slide()
	if Input.is_action_just_pressed("deposit"):
		_request_deposit()
	if Input.is_action_just_pressed("plant_tree"):
		var ahead := global_position - global_basis.z * 2.0
		plant_requested.emit(Vector2(ahead.x, ahead.z))
	if Input.is_action_just_pressed("photo"):
		photo_requested.emit(_species_in_sight())
	_update_vacuum(delta)
	_regenerate(delta)
	update_aim_state()


# --- Vida ----------------------------------------------------------------

## En el aire (saltando) las ondas de los jefes no lo alcanzan.
func is_airborne() -> bool:
	return not is_on_floor()


func take_damage(amount: float) -> void:
	if amount <= 0.0 or health <= 0.0 or _since_damage < invulnerable_seconds:
		return
	_since_damage = 0.0
	health = maxf(0.0, health - amount)
	damaged.emit(amount)
	health_changed.emit(health, max_health)
	if game_camera:
		var shake := create_tween()
		shake.tween_property(game_camera, "rotation:z", 0.06, 0.05)
		shake.tween_property(game_camera, "rotation:z", -0.04, 0.07)
		shake.tween_property(game_camera, "rotation:z", 0.0, 0.08)
	if health <= 0.0:
		fainted.emit()


func restore_health() -> void:
	health = max_health
	_since_damage = 999.0
	health_changed.emit(health, max_health)


func _regenerate(delta: float) -> void:
	_since_damage += delta
	if health >= max_health or health <= 0.0 or _since_damage < regen_delay:
		return
	health = minf(max_health, health + regen_per_second * delta)
	health_changed.emit(health, max_health)


# --- Aspiradora ----------------------------------------------------------

## Manteniendo presionado recoger (clic izquierdo / RT) con la aspiradora comprada,
## absorbe los residuos que hay en un cono delante del jugador.
func _update_vacuum(delta: float) -> void:
	var holding := Input.is_action_pressed("collect") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not build_mode
	_collect_held = _collect_held + delta if holding else 0.0
	_update_battery(delta)
	var should_run := vacuum_enabled and holding and _collect_held >= vacuum_hold_seconds and not battery_depleted
	if should_run != vacuum_active:
		vacuum_active = should_run
		_pull_budget = 0.0
		_set_vacuum_visual(should_run)
		vacuum_toggled.emit(should_run)
	_bag_full_cooldown = maxf(0.0, _bag_full_cooldown - delta)
	if not vacuum_active:
		return
	vacuum_tick.emit(delta)
	if bag_count >= bag_capacity:
		_notify_bag_full()
		return
	_pull_budget = minf(_pull_budget + delta * vacuum_pulls_per_second, float(vacuum_max_pulls))
	while _pull_budget >= 1.0 and _pulls_in_flight < vacuum_max_pulls:
		var target := vacuum_target()
		if target == null:
			break
		_pull_budget -= 1.0
		_pull(target)
	_drag_toward_nozzle(delta)


## El sol recarga siempre (también mientras aspira); aspirar gasta 1 s de carga por segundo.
func _update_battery(delta: float) -> void:
	battery = minf(battery_capacity, battery + battery_recharge * solar_factor * delta)
	if vacuum_active:
		battery -= delta
		if battery <= 0.0:
			battery = 0.0
			battery_depleted = true
			vacuum_battery_empty.emit()
	if battery_depleted and battery >= battery_capacity * battery_restart_fraction:
		battery_depleted = false


func battery_ratio() -> float:
	return clampf(battery / battery_capacity, 0.0, 1.0) if battery_capacity > 0.0 else 0.0


## Lo que está dentro del cono y del alcance se desliza hacia la boquilla mientras
## espera turno: la aspiración se ve continua aunque se traguen de a uno.
func _drag_toward_nozzle(delta: float) -> void:
	if game_camera == null:
		return
	var forward := -game_camera.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var radius_squared := vacuum_radius * vacuum_radius
	for node in get_tree().get_nodes_in_group("garbage"):
		var trash := node as TrashPickup
		if trash == null or trash.claimed_by == self:
			continue
		var offset := global_position - trash.global_position
		offset.y = 0.0
		var distance_squared := offset.length_squared()
		if distance_squared > radius_squared or distance_squared < 1.0:
			continue
		if forward.dot(-offset.normalized()) < vacuum_cone_dot:
			continue
		if not trash.zone_id.is_empty() and not ProgressionManager.is_zone_unlocked(trash.zone_id):
			continue
		trash.move_to(trash.position + offset.normalized() * VACUUM_DRAG_SPEED * delta)


func _notify_bag_full() -> void:
	if _bag_full_cooldown > 0.0:
		return
	_bag_full_cooldown = BAG_FULL_NOTICE_SECONDS
	bag_full_attempted.emit()


## Residuo más cercano dentro del cono de la aspiradora que entra en la bolsa.
func vacuum_target() -> TrashPickup:
	if game_camera == null:
		return null
	var origin := global_position
	var forward := -game_camera.global_basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var best: TrashPickup = null
	var best_distance := vacuum_radius * vacuum_radius
	for node in get_tree().get_nodes_in_group("garbage"):
		var trash := node as TrashPickup
		# Lo que va a buscar un voluntario también se puede aspirar («robárselo»).
		if trash == null or trash.claimed_by == self or not can_carry(trash.trash_value + _pulls_in_flight):
			continue
		var offset := trash.global_position - origin
		offset.y = 0.0
		var distance := offset.length_squared()
		if distance > best_distance:
			continue
		if distance > 1.0 and forward.dot(offset.normalized()) < vacuum_cone_dot:
			continue
		if not trash.zone_id.is_empty() and not ProgressionManager.is_zone_unlocked(trash.zone_id):
			continue
		best_distance = distance
		best = trash
	return best


func _pull(trash: TrashPickup) -> void:
	trash.claim(self)
	trash.set_meta("vacuumed", true)
	_pulls_in_flight += 1
	var start := trash.global_position
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		if is_instance_valid(trash):
			var mouth := global_position + Vector3(0, 0.9, 0)
			trash.global_position = start.lerp(mouth, t * t)
			trash.scale = Vector3.ONE * lerpf(1.0, 0.35, t)
	, 0.0, 1.0, vacuum_pull_seconds)
	tween.finished.connect(func() -> void:
		_pulls_in_flight = maxi(0, _pulls_in_flight - 1)
		if not is_instance_valid(trash):
			return
		trash.release(self)
		if can_carry(trash.trash_value):
			collect_requested.emit(trash)
		if is_instance_valid(trash) and trash.is_in_group("garbage"):
			# No entró en la bolsa: queda en el suelo donde llegó.
			trash.remove_meta("vacuumed")
			trash.scale = Vector3.ONE
			trash.move_to(Vector3(trash.global_position.x, 0.0, trash.global_position.z))
	)


func _set_vacuum_visual(active: bool) -> void:
	if game_camera == null:
		return
	if _vacuum_visual == null and active:
		_build_vacuum_visual()
	if _vacuum_particles:
		_vacuum_particles.emitting = active
	if _vacuum_model:
		_vacuum_model.active = active
	if _vacuum_visual:
		var tween := create_tween()
		tween.tween_property(_vacuum_visual, "position:z", -0.62 if active else -0.55, 0.08)


## Cambia el aspecto del tubo y la boquilla; si la aspiradora ya está armada, la rearma.
func set_vacuum_looks(tube: Dictionary, nozzle: Dictionary) -> void:
	if tube == vacuum_tube_look and nozzle == vacuum_nozzle_look:
		return
	vacuum_tube_look = tube
	vacuum_nozzle_look = nozzle
	if _vacuum_model != null:
		_vacuum_model.build(tube, nozzle)
		if _vacuum_particles and _vacuum_particles.mesh:
			var speck_material := (_vacuum_particles.mesh as SphereMesh).material as StandardMaterial3D
			if speck_material:
				speck_material.albedo_color = Color(_vacuum_model.particle_color(), 0.7)


## La aspiradora se ve en la mano desde que se compra (aunque no esté aspirando).
func sync_vacuum_visibility() -> void:
	if game_camera == null:
		return
	if vacuum_enabled and _vacuum_visual == null:
		_build_vacuum_visual()
	if _vacuum_visual != null:
		_vacuum_visual.visible = vacuum_enabled


## Aspiradora en primera persona: TRushVacuumModel según las mejoras (o un .glb de data/art/models.json)
## y partículas que vuelan hacia ella.
func _build_vacuum_visual() -> void:
	_vacuum_visual = Node3D.new()
	_vacuum_visual.name = "Vacuum"
	_vacuum_visual.position = Vector3(0.32, -0.3, -0.55)
	game_camera.add_child(_vacuum_visual)
	var custom := GameData.model_scene("props", "vacuum")
	if custom != null:
		_vacuum_visual.add_child(custom.instantiate())
	else:
		_vacuum_model = TRushVacuumModel.new()
		_vacuum_model.name = "Model"
		_vacuum_visual.add_child(_vacuum_model)
		_vacuum_model.build(vacuum_tube_look, vacuum_nozzle_look)
	_vacuum_particles = CPUParticles3D.new()
	_vacuum_particles.emitting = false
	_vacuum_particles.amount = 40
	_vacuum_particles.lifetime = 0.45
	_vacuum_particles.local_coords = true
	_vacuum_particles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_vacuum_particles.emission_sphere_radius = 1.2
	_vacuum_particles.position = Vector3(0, 0, -1.8)
	_vacuum_particles.gravity = Vector3.ZERO
	_vacuum_particles.radial_accel_min = -9.0
	_vacuum_particles.radial_accel_max = -6.0
	_vacuum_particles.direction = Vector3(0, 0, 1)
	_vacuum_particles.initial_velocity_min = 2.0
	_vacuum_particles.initial_velocity_max = 3.5
	_vacuum_particles.scale_amount_min = 0.4
	_vacuum_particles.scale_amount_max = 0.8
	var speck := SphereMesh.new()
	speck.radius = 0.025
	speck.height = 0.05
	var speck_material := StandardMaterial3D.new()
	speck_material.albedo_color = Color(_vacuum_model.particle_color() if _vacuum_model else Color(0.85, 0.95, 0.8), 0.7)
	speck_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	speck_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	speck.material = speck_material
	_vacuum_particles.mesh = speck
	_vacuum_visual.add_child(_vacuum_particles)


## Animal que está en el centro de la mira (raycast contra la capa de fotos).
func _species_in_sight() -> String:
	if game_camera == null:
		return ""
	var center := get_viewport().get_visible_rect().size * 0.5
	var origin := game_camera.project_ray_origin(center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + game_camera.project_ray_normal(center) * photo_range)
	query.collision_mask = PHOTO_MASK
	query.collide_with_areas = true
	query.collide_with_bodies = false
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var area := hit.get("collider") as Area3D
	if area == null or not area.has_meta("species_id"):
		return ""
	var owner_node := area.get_parent() as Node3D
	if owner_node != null and not owner_node.is_visible_in_tree():
		return ""
	return str(area.get_meta("species_id"))


func _try_collect() -> void:
	if bag_count >= bag_capacity:
		_notify_bag_full()
		return
	var target := aimed_trash()
	if target == null or target.trash_value <= 0 or not can_carry(target.trash_value):
		return
	collect_requested.emit(target)


## Residuo en el centro de la mira y al alcance de la mano, o null.
func aimed_trash() -> TrashPickup:
	if game_camera == null or not is_inside_tree():
		return null
	var center := get_viewport().get_visible_rect().size * 0.5
	var origin := game_camera.project_ray_origin(center)
	var ray_direction := game_camera.project_ray_normal(center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_direction * interaction_range)
	query.collision_mask = 2
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := hit.get("collider") as TrashPickup
	if target == null or not target.is_in_group("garbage"):
		return null
	return target


## Qué hay en la mira, para dibujarla (TRushCrosshair.Aim): 0 nada, 1 residuo,
## 2 residuo con la bolsa llena, 3 animal para fotografiar.
func update_aim_state() -> int:
	var trash := aimed_trash()
	if trash != null:
		aim_state = 1 if can_carry(trash.trash_value) else 2
	elif not _species_in_sight().is_empty():
		aim_state = 3
	else:
		aim_state = 0
	return aim_state


func can_carry(space: int) -> bool:
	return bag_count + space <= bag_capacity


## Suma un residuo a la bolsa con su recompensa final y da feedback de cámara.
func add_to_bag(space: int, reward: float) -> void:
	bag_count += space
	bag_reward_total += maxf(reward, 1.0)
	if game_camera:
		var collect_tween := create_tween()
		collect_tween.tween_property(game_camera, "fov", base_fov - 3.0, 0.07)
		collect_tween.tween_property(game_camera, "fov", base_fov, 0.16)
	inventory_changed.emit(bag_count, bag_capacity)


func _request_deposit() -> void:
	for station in get_tree().get_nodes_in_group("recycling_station"):
		if station is Node3D and global_position.distance_to((station as Node3D).global_position) <= deposit_radius:
			if bag_count > 0:
				deposit_requested.emit()
			return
	interact_requested.emit()


## Vacía la bolsa y devuelve la recompensa bruta acumulada.
func collect_bag_contents() -> float:
	var amount := bag_reward_total
	bag_count = 0
	bag_reward_total = 0.0
	inventory_changed.emit(bag_count, bag_capacity)
	return amount


## Restaura la bolsa guardada al cargar la partida.
func restore_bag(count: int, reward_total: float) -> void:
	bag_count = maxi(0, count)
	bag_reward_total = maxf(0.0, reward_total)
	inventory_changed.emit(bag_count, bag_capacity)


func set_capacity(capacity: int) -> void:
	bag_capacity = maxi(1, capacity)
	inventory_changed.emit(bag_count, bag_capacity)
