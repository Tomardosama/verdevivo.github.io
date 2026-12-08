extends Node3D
class_name TRushBuildController
## Modo construir: un fantasma de la construcción sigue la mira del jugador sobre el suelo.
## Verde = se puede construir ahí; rojo = no (el motivo va al HUD).
## Clic izquierdo / RT coloca, R o la rueda del mouse giran, clic derecho / Tab / Esc cancelan.
## Las reglas las decide `validator` (Callable: building_id, Vector2 → motivo o "").

signal placement_requested(building_id: String, location: Vector2, rotation_y: float)
signal placement_rejected(reason: String)
signal status_changed(valid: bool, reason: String)
signal started(building_id: String)
signal finished

const BUILDING_SCRIPT := preload("res://scripts/automation/building_actor.gd")
const ROTATE_STEP: float = PI / 8.0
## El chequeo de choque empieza a esta altura: las rocas bajas no molestan, los troncos sí.
const PROBE_BOTTOM: float = 0.5
const PROBE_HEIGHT: float = 1.6

var player: TRushPlayer
var validator: Callable
var building_id: String = ""
var active: bool = false
var location: Vector2 = Vector2.ZERO
var rotation_y: float = 0.0
var is_valid: bool = false
var reason: String = ""

var _ghost: TRushBuilding
var _min_reach: float = 4.0
var _max_reach: float = 14.0
var _last_reason: String = "-"
var _probe: CylinderShape3D


func _ready() -> void:
	set_process(false)


func start(definition: Dictionary) -> void:
	if active:
		cancel()
	building_id = str(definition.get("id", ""))
	var placement: Dictionary = definition.get("placement", {})
	_min_reach = float(placement.get("min_reach", 4.0))
	_max_reach = maxf(_min_reach, float(placement.get("max_reach", 14.0)))
	_probe = CylinderShape3D.new()
	_probe.radius = float(placement.get("footprint_radius", 1.6)) * 0.9
	_probe.height = PROBE_HEIGHT
	_ghost = BUILDING_SCRIPT.new() as TRushBuilding
	_ghost.name = "BuildGhost"
	add_child(_ghost)
	_ghost.configure(definition, -1, 1, true)
	if player:
		# Por defecto el caño (-Z) mira hacia donde mira el jugador.
		rotation_y = player.global_rotation.y
		player.build_mode = true
	active = true
	_last_reason = "-"
	set_process(true)
	_update_ghost()
	started.emit(building_id)


func cancel() -> void:
	if not active:
		return
	_finish()


func _finish() -> void:
	active = false
	set_process(false)
	if is_instance_valid(_ghost):
		_ghost.queue_free()
	_ghost = null
	if player:
		player.build_mode = false
	finished.emit()


func _process(_delta: float) -> void:
	if active:
		_update_ghost()


func _update_ghost() -> void:
	location = aim_point()
	_ghost.global_position = Vector3(location.x, 0.0, location.y)
	_ghost.rotation.y = rotation_y
	reason = str(validator.call(building_id, location)) if validator.is_valid() else ""
	if reason.is_empty() and is_blocked(location):
		reason = tr("Hay un árbol u otro obstáculo en el medio.")
	is_valid = reason.is_empty()
	_ghost.set_ghost_valid(is_valid)
	if reason != _last_reason:
		_last_reason = reason
		status_changed.emit(is_valid, reason)


## ¿Choca la huella de la construcción con un tronco, una barrera u otra construcción?
func is_blocked(point: Vector2) -> bool:
	if _probe == null or not is_inside_tree():
		return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _probe
	query.transform = Transform3D(Basis.IDENTITY, Vector3(point.x, PROBE_BOTTOM + PROBE_HEIGHT * 0.5, point.y))
	query.collide_with_areas = false
	if player:
		query.exclude = [player.get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


## Punto del suelo (y = 0) donde apunta la cámara, entre el alcance mínimo y el máximo.
func aim_point() -> Vector2:
	if player == null or player.game_camera == null:
		return location
	var origin := player.game_camera.global_position
	var direction := -player.game_camera.global_basis.z
	var flat := Vector2(direction.x, direction.z)
	if flat.length() < 0.01:
		flat = Vector2(-player.global_basis.z.x, -player.global_basis.z.z)
	flat = flat.normalized()
	var feet := Vector2(player.global_position.x, player.global_position.z)
	var distance := _max_reach
	if direction.y < -0.01:
		var hit := origin + direction * (-origin.y / direction.y)
		distance = Vector2(hit.x, hit.z).distance_to(feet)
	return feet + flat * clampf(distance, _min_reach, _max_reach)


func rotate_ghost(steps: int) -> void:
	rotation_y = wrapf(rotation_y + ROTATE_STEP * steps, -PI, PI)
	if active:
		_update_ghost()


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event.is_action_pressed("collect"):
		get_viewport().set_input_as_handled()
		if is_valid:
			var placed_id := building_id
			var placed_at := location
			var placed_rotation := rotation_y
			_finish()
			placement_requested.emit(placed_id, placed_at, placed_rotation)
		else:
			placement_rejected.emit(reason)
	elif event.is_action_pressed("toggle_cursor") or event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		cancel()
	elif event.is_action_pressed("build_rotate"):
		get_viewport().set_input_as_handled()
		rotate_ghost(1)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var button := (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN:
			get_viewport().set_input_as_handled()
			rotate_ghost(1 if button == MOUSE_BUTTON_WHEEL_UP else -1)
