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
static var _shared_meshes: Dictionary = {}
## Variedad de voluntarios: tonos de piel, pelo y remera.
const SKIN_TONES: Array[Color] = [Color(0.93, 0.76, 0.62), Color(0.82, 0.62, 0.46), Color(0.65, 0.46, 0.32), Color(0.45, 0.31, 0.21)]
const HAIR_COLORS: Array[Color] = [Color(0.12, 0.09, 0.07), Color(0.35, 0.22, 0.12), Color(0.62, 0.45, 0.22), Color(0.55, 0.53, 0.5)]
const SHIRT_COLORS: Array[Color] = [Color(0.22, 0.45, 0.3), Color(0.2, 0.32, 0.55), Color(0.6, 0.6, 0.58), Color(0.5, 0.22, 0.22)]
const WALK_SWING: float = 0.55
const BLINK_EVERY: float = 3.4
const BLINK_SECONDS: float = 0.13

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
## Piernas y brazos (se balancean al caminar) y ojos (parpadean).
var _legs: Array[Node3D] = []
var _arms: Array[Node3D] = []
var _eyes: Array[Node3D] = []
var _blink_timer: float = 0.0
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
	# Si el jugador se lo aspiró (lo reclamó otro), el voluntario busca otro.
	return _target != null and is_instance_valid(_target) and _target.is_in_group("garbage") and not _target.is_queued_for_deletion() and _target.claimed_by == self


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
		var walking := _state in [State.TO_TRASH, State.TO_STATION, State.WANDERING]
		position.y = absf(sin(_clock * 7.0)) * 0.05 if walking else 0.0
		var swing := sin(_clock * 7.0) * WALK_SWING if walking else 0.0
		for i in range(_legs.size()):
			_legs[i].rotation.x = swing * (1.0 if i == 0 else -1.0)
		for i in range(_arms.size()):
			# Los brazos van al revés que las piernas; agachado al juntar.
			_arms[i].rotation.x = -swing * 0.8 * (1.0 if i == 0 else -1.0) - (0.9 if _state == State.PICKING else 0.0)
	_blink(delta)


func _blink(delta: float) -> void:
	if _eyes.is_empty():
		return
	_blink_timer -= delta
	if _blink_timer <= 0.0:
		_blink_timer = BLINK_EVERY + _rng.randf_range(-1.2, 1.2)
	var closed := _blink_timer > BLINK_EVERY * 2.0 or _blink_timer < BLINK_SECONDS
	for eye in _eyes:
		eye.scale.y = 0.12 if closed else 1.0


## Voluntario de la limpieza: botas, jean, remera, chaleco reflectivo, gorra, cara con
## ojos que parpadean y una bolsa de residuos a la espalda. Mira hacia +Z.
func _build_volunteer() -> void:
	var skin := SKIN_TONES[_rng.randi_range(0, SKIN_TONES.size() - 1)]
	var hair := HAIR_COLORS[_rng.randi_range(0, HAIR_COLORS.size() - 1)]
	var shirt := SHIRT_COLORS[_rng.randi_range(0, SHIRT_COLORS.size() - 1)]
	var skin_key := "skin_%s" % skin.to_html()
	# Piernas con cadera como pivote (para el balanceo) y botas.
	for side: float in [-1.0, 1.0]:
		var hip := Node3D.new()
		hip.position = Vector3(side * 0.1, 0.78, 0)
		_body.add_child(hip)
		_part(_capsule(0.085, 0.72), Vector3(0, -0.36, 0), "jeans", Color(0.2, 0.27, 0.42), false, hip)
		_part(_box(Vector3(0.13, 0.1, 0.24)), Vector3(0, -0.74, 0.04), "boots", Color(0.25, 0.17, 0.1), false, hip)
		_legs.append(hip)
	# Torso: remera, chaleco naranja con dos franjas reflectivas.
	_part(_capsule(0.2, 0.72), Vector3(0, 1.08, 0), "shirt_%s" % shirt.to_html(), shirt)
	_part(_cylinder(0.215, 0.225, 0.46), Vector3(0, 1.02, 0), "vest", Color(0.98, 0.5, 0.1))
	for stripe_y: float in [0.92, 1.1]:
		_part(_cylinder(0.228, 0.228, 0.04), Vector3(0, stripe_y, 0), "reflective", Color(0.85, 0.88, 0.85), true)
	# Brazos con hombro como pivote y guantes.
	for side: float in [-1.0, 1.0]:
		var shoulder := Node3D.new()
		shoulder.position = Vector3(side * 0.28, 1.32, 0)
		_body.add_child(shoulder)
		_part(_capsule(0.065, 0.36), Vector3(0, -0.14, 0), "shirt_%s" % shirt.to_html(), shirt, false, shoulder)
		_part(_capsule(0.055, 0.3), Vector3(0, -0.4, 0), skin_key, skin, false, shoulder)
		_part(_sphere(0.065), Vector3(0, -0.58, 0), "gloves", Color(0.95, 0.8, 0.2), false, shoulder)
		_arms.append(shoulder)
	# Cuello y cabeza.
	_part(_cylinder(0.06, 0.07, 0.12), Vector3(0, 1.48, 0), skin_key, skin)
	_part(_sphere(0.16), Vector3(0, 1.66, 0), skin_key, skin)
	_part(_sphere(0.163), Vector3(0, 1.69, -0.02), "hair_%s" % hair.to_html(), hair)
	# Cara: ojos (blanco + pupila), cejas, nariz y boca.
	for side: float in [-1.0, 1.0]:
		var eye := Node3D.new()
		eye.position = Vector3(side * 0.056, 1.69, 0.135)
		_body.add_child(eye)
		_part(_sphere(0.025), Vector3.ZERO, "eye_white", Color(0.97, 0.97, 0.95), false, eye)
		_part(_sphere(0.014), Vector3(0, 0, 0.016), "pupil", Color(0.08, 0.06, 0.05), false, eye)
		_eyes.append(eye)
		var brow := _part(_box(Vector3(0.05, 0.012, 0.015)), Vector3(side * 0.058, 1.735, 0.147), "hair_%s" % hair.to_html(), hair)
		brow.rotation.z = side * -0.15
	_part(_sphere(0.025), Vector3(0, 1.65, 0.16), skin_key, skin.darkened(0.08))
	_part(_box(Vector3(0.06, 0.012, 0.01)), Vector3(0, 1.6, 0.152), "mouth", Color(0.45, 0.15, 0.15))
	# Gorra con visera hacia adelante.
	_part(_cylinder(0.15, 0.168, 0.09), Vector3(0, 1.79, -0.01), "cap", Color(0.22, 0.42, 0.22))
	var brim := _part(_box(Vector3(0.24, 0.018, 0.14)), Vector3(0, 1.755, 0.17), "cap", Color(0.22, 0.42, 0.22))
	brim.rotation.x = 0.12
	# Bolsa de residuos a la espalda, atada arriba.
	var sack := _part(_sphere(0.22), Vector3(0, 1.0, -0.33), "sack", Color(0.16, 0.24, 0.18))
	sack.scale = Vector3(1.0, 1.25, 0.85)
	_part(_cylinder(0.04, 0.07, 0.08), Vector3(0, 1.3, -0.33), "sack", Color(0.16, 0.24, 0.18))


## Dron de recolección: cuerpo redondeado, cámara, dos ojos de luz al frente, brazos y
## hélices con protector.
func _build_drone() -> void:
	var shell := _part(_sphere(0.26), Vector3.ZERO, "drone", Color(0.88, 0.90, 0.92))
	shell.scale = Vector3(1.0, 0.45, 1.15)
	_part(_cylinder(0.12, 0.16, 0.08), Vector3(0, -0.1, 0), "drone_dark", Color(0.18, 0.2, 0.22))
	_part(_sphere(0.06), Vector3(0, -0.13, 0.12), "drone_lens", Color(0.1, 0.25, 0.35))
	for side: float in [-1.0, 1.0]:
		var eye := Node3D.new()
		eye.position = Vector3(side * 0.08, 0.03, 0.27)
		_body.add_child(eye)
		_part(_sphere(0.04), Vector3.ZERO, "drone_light", Color(0.3, 1.0, 0.5), true, eye)
		_eyes.append(eye)
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var arm := _part(_box(Vector3(0.05, 0.04, 0.36)), Vector3(corner.x * 0.2, 0.02, corner.y * 0.2), "drone_dark", Color(0.18, 0.2, 0.22))
		arm.rotation.y = atan2(corner.x, corner.y)
		_part(_cylinder(0.03, 0.03, 0.08), Vector3(corner.x * 0.34, 0.06, corner.y * 0.34), "drone_dark", Color(0.18, 0.2, 0.22))
		var guard := TorusMesh.new()
		guard.inner_radius = 0.19
		guard.outer_radius = 0.215
		_part(guard, Vector3(corner.x * 0.34, 0.1, corner.y * 0.34), "drone", Color(0.88, 0.90, 0.92))
		_rotors.append(_part(_box(Vector3(0.36, 0.008, 0.04)), Vector3(corner.x * 0.34, 0.11, corner.y * 0.34), "rotor", Color(0.15, 0.16, 0.18)))


func _capsule(radius: float, height: float) -> CapsuleMesh:
	var key := "cap_%s_%s" % [radius, height]
	if not _shared_meshes.has(key):
		var mesh := CapsuleMesh.new()
		mesh.radius = radius
		mesh.height = height
		mesh.radial_segments = 24
		mesh.rings = 6
		_shared_meshes[key] = mesh
	return _shared_meshes[key]


func _sphere(radius: float) -> SphereMesh:
	var key := "sph_%s" % radius
	if not _shared_meshes.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		mesh.radial_segments = 24
		mesh.rings = 12
		_shared_meshes[key] = mesh
	return _shared_meshes[key]


func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var key := "cyl_%s_%s_%s" % [top, bottom, height]
	if not _shared_meshes.has(key):
		var mesh := CylinderMesh.new()
		mesh.top_radius = top
		mesh.bottom_radius = bottom
		mesh.height = height
		mesh.radial_segments = 24
		_shared_meshes[key] = mesh
	return _shared_meshes[key]


func _box(size: Vector3) -> BoxMesh:
	var key := "box_%s" % size
	if not _shared_meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_shared_meshes[key] = mesh
	return _shared_meshes[key]


func _part(mesh: Mesh, location: Vector3, material_key: String, color: Color, glow: bool = false, parent: Node3D = null) -> MeshInstance3D:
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
	(parent if parent != null else _body).add_child(node)
	return node
