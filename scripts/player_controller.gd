extends CharacterBody3D
class_name TRushPlayer
## Jugador en primera persona. Las acciones de input se definen en project.godot.
## Sus stats (velocidad, capacidad, alcance) los fija main.gd a partir de Economy.

signal inventory_changed(current: int, capacity: int)
signal deposit_requested
## El jugador apunta a un residuo; main.gd decide la recompensa (combo, crítico) y llama a add_to_bag.
signal collect_requested(trash: TrashPickup)
signal plant_requested(location: Vector2)
## Cámara de fotos (F): `species_id` vacío si no había ningún animal en la mira.
signal photo_requested(species_id: String)
## Se liberó (`released` = true) o se volvió a capturar el mouse con Tab / clic derecho / Back.
signal cursor_toggled(released: bool)

## Capa de física donde está el Area3D de la fauna (ver TRushWildlife.PHOTO_LAYER).
const PHOTO_MASK: int = 8

@export_group("Movement")
@export var walk_speed: float = 5.0
@export var sprint_speed: float = 8.0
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

var bag_count: int = 0
var bag_reward_total: float = 0.0
var camera_pivot: Node3D
var game_camera: Camera3D
## FOV de las opciones; el efecto de recoger lo achica un instante y vuelve a este valor.
var base_fov: float = 80.0


func _ready() -> void:
	camera_pivot = get_node_or_null("CameraPivot")
	game_camera = get_node_or_null("CameraPivot/Camera3D")
	if camera_pivot == null or game_camera == null:
		push_error("TRushPlayer: faltan CameraPivot o Camera3D.")
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Settings.settings_changed.connect(apply_settings)
	apply_settings()
	inventory_changed.emit(bag_count, bag_capacity)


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
	if event.is_action_pressed("collect"):
		if event is InputEventMouseButton and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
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
	else:
		velocity.y = 0.0
	move_and_slide()
	if Input.is_action_just_pressed("deposit"):
		_request_deposit()
	if Input.is_action_just_pressed("plant_tree"):
		var ahead := global_position - global_basis.z * 2.0
		plant_requested.emit(Vector2(ahead.x, ahead.z))
	if Input.is_action_just_pressed("photo"):
		photo_requested.emit(_species_in_sight())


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
	if bag_count >= bag_capacity or game_camera == null:
		return
	var center := get_viewport().get_visible_rect().size * 0.5
	var origin := game_camera.project_ray_origin(center)
	var ray_direction := game_camera.project_ray_normal(center)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + ray_direction * interaction_range)
	query.collision_mask = 2
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var target := hit.get("collider") as TrashPickup
	if target == null or not target.is_in_group("garbage"):
		return
	if target.trash_value <= 0 or not can_carry(target.trash_value):
		return
	collect_requested.emit(target)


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
