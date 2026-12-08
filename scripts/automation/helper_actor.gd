extends Node3D
class_name TRushHelper
## Ayudante automático (voluntario que camina o dron que vuela). Busca el residuo
## libre más cercano, lo recoge, y al llenar su carga lo lleva a la estación.
## Su configuración viene de data/automation/automation.json ("helper").

signal trash_picked(trash: TrashPickup)
signal load_delivered(raw_reward: float, items: int, automation_id: String)

enum State { SEEKING, TO_TRASH, PICKING, TO_STATION, WANDERING }

const ARRIVE_DISTANCE: float = 0.9
const STATION_DISTANCE: float = 2.2

static var _shared_materials: Dictionary = {}

var automation_id: String = ""
var spawner: TRushTrashSpawner
var station_position: Vector3 = Vector3.ZERO
var speed: float = 2.4
var capacity: int = 2
var pickup_seconds: float = 0.8
var flying: bool = false
var fly_height: float = 0.0

var _state: State = State.SEEKING
var _target: TrashPickup
var _carried_items: int = 0
var _carried_reward: float = 0.0
var _timer: float = 0.0
var _clock: float = 0.0
var _wander_point: Vector3 = Vector3.ZERO
var _body: Node3D
var _rotors: Array[Node3D] = []
var _rng := RandomNumberGenerator.new()


func configure(id: String, config: Dictionary, trash_spawner: TRushTrashSpawner, station_at: Vector3) -> void:
	automation_id = id
	spawner = trash_spawner
	station_position = station_at
	# Velocidad y carga incluyen los talentos (Botas de trabajo, Bolsas grandes) y las especies.
	speed = AutomationManager.helper_speed(id) if not config.is_empty() else speed
	capacity = AutomationManager.helper_capacity(id) if not config.is_empty() else capacity
	pickup_seconds = float(config.get("pickup_seconds", pickup_seconds))
	flying = bool(config.get("flying", false))
	fly_height = float(config.get("fly_height", 0.0))


func _ready() -> void:
	_rng.randomize()
	_clock = _rng.randf() * TAU
	_body = Node3D.new()
	add_child(_body)
	# Modelo final intercambiable (data/art/models.json → props); si no existe, primitivas.
	var custom := GameData.model_scene("props", "drone" if flying else "volunteer")
	if custom:
		_body.add_child(custom.instantiate())
	elif flying:
		_build_drone()
	else:
		_build_volunteer()


func _exit_tree() -> void:
	_release_target()


func _process(delta: float) -> void:
	_clock += delta
	_animate(delta)
	match _state:
		State.SEEKING:
			_seek()
		State.TO_TRASH:
			if not _target_is_valid():
				_release_target()
				_state = State.SEEKING
			elif _move_towards(_target.global_position, delta) <= ARRIVE_DISTANCE:
				_state = State.PICKING
				_timer = pickup_seconds
		State.PICKING:
			_timer -= delta
			if _timer <= 0.0:
				_pick_target()
		State.TO_STATION:
			if _move_towards(station_position, delta) <= STATION_DISTANCE:
				load_delivered.emit(_carried_reward, _carried_items, automation_id)
				_carried_items = 0
				_carried_reward = 0.0
				_state = State.SEEKING
		State.WANDERING:
			_timer -= delta
			if _move_towards(_wander_point, delta) <= ARRIVE_DISTANCE or _timer <= 0.0:
				_state = State.SEEKING


func carried_items() -> int:
	return _carried_items


func _seek() -> void:
	_target = spawner.nearest_unclaimed(global_position) if spawner else null
	if _target:
		_target.claim(self)
		_state = State.TO_TRASH
	elif _carried_items > 0:
		_state = State.TO_STATION
	else:
		_state = State.WANDERING
		_timer = 3.0
		_wander_point = station_position + Vector3(_rng.randf_range(-8.0, 8.0), 0.0, _rng.randf_range(-8.0, 8.0))


func _pick_target() -> void:
	if _target_is_valid():
		_carried_items += 1
		_carried_reward += _target.reward_value
		var picked := _target
		_target = null
		picked.release(self)
		trash_picked.emit(picked)
	else:
		_release_target()
	_state = State.TO_STATION if _carried_items >= capacity else State.SEEKING


func _target_is_valid() -> bool:
	return _target != null and is_instance_valid(_target) and _target.is_in_group("garbage") and not _target.is_queued_for_deletion()


func _release_target() -> void:
	if _target != null and is_instance_valid(_target):
		_target.release(self)
	_target = null


## Avanza en el plano XZ y devuelve la distancia que falta.
func _move_towards(destination: Vector3, delta: float) -> float:
	var offset := Vector3(destination.x - global_position.x, 0.0, destination.z - global_position.z)
	var distance := offset.length()
	if distance > 0.01:
		var step := minf(distance, speed * delta)
		global_position += offset / distance * step
		_body.rotation.y = lerp_angle(_body.rotation.y, atan2(offset.x, offset.z), minf(1.0, delta * 8.0))
	return distance


func _animate(delta: float) -> void:
	if flying:
		position.y = fly_height + sin(_clock * 2.0) * 0.15
		for rotor in _rotors:
			rotor.rotation.y += delta * 30.0
	else:
		position.y = absf(sin(_clock * 7.0)) * 0.06 if _state in [State.TO_TRASH, State.TO_STATION, State.WANDERING] else 0.0


func _build_volunteer() -> void:
	var body := CapsuleMesh.new()
	body.radius = 0.24
	body.height = 1.15
	_part(body, Vector3(0, 0.8, 0), "vest", Color(0.95, 0.55, 0.12))
	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.34
	_part(head, Vector3(0, 1.55, 0), "skin", Color(0.82, 0.62, 0.46))
	var hat := CylinderMesh.new()
	hat.top_radius = 0.16
	hat.bottom_radius = 0.26
	hat.height = 0.1
	_part(hat, Vector3(0, 1.72, 0), "hat", Color(0.25, 0.42, 0.22))
	var sack := SphereMesh.new()
	sack.radius = 0.2
	sack.height = 0.36
	_part(sack, Vector3(0, 0.9, -0.28), "sack", Color(0.20, 0.30, 0.22))


func _build_drone() -> void:
	var frame := BoxMesh.new()
	frame.size = Vector3(0.55, 0.14, 0.55)
	_part(frame, Vector3.ZERO, "drone", Color(0.88, 0.90, 0.92))
	var light := SphereMesh.new()
	light.radius = 0.07
	light.height = 0.14
	_part(light, Vector3(0, -0.06, 0.28), "drone_light", Color(0.3, 1.0, 0.5), true)
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var arm := BoxMesh.new()
		arm.size = Vector3(0.06, 0.05, 0.06)
		_part(arm, Vector3(corner.x * 0.32, 0.05, corner.y * 0.32), "drone", Color(0.88, 0.90, 0.92))
		var rotor := CylinderMesh.new()
		rotor.top_radius = 0.2
		rotor.bottom_radius = 0.2
		rotor.height = 0.015
		_rotors.append(_part(rotor, Vector3(corner.x * 0.32, 0.1, corner.y * 0.32), "rotor", Color(0.15, 0.16, 0.18)))


func _part(mesh: Mesh, location: Vector3, material_key: String, color: Color, glow: bool = false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = location
	if not _shared_materials.has(material_key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.8
		if glow:
			material.emission_enabled = true
			material.emission = color
			material.emission_energy_multiplier = 2.0
		_shared_materials[material_key] = material
	node.material_override = _shared_materials[material_key]
	_body.add_child(node)
	return node
