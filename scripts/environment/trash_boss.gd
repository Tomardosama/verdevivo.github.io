class_name TRushTrashBoss
extends Node3D
## Jefe de basura («montaña de basura») o uno de sus fragmentos.
## Persigue al jugador sin alejarse demasiado de su casa, avisa con un cono rojo
## en el suelo y lanza una onda que lo lastima si lo alcanza con los pies en el piso
## (se esquiva saltando o saliendo del cono). La aspiradora le baja la vida; cada 10%
## suelta residuos y al llegar a 0 se divide en fragmentos (data/bosses/bosses.json).

signal health_changed(boss: TRushTrashBoss)
## Pide residuos alrededor del jefe (main.gd usa el generador de residuos).
signal drops_requested(location: Vector3, count: int)
signal attack_started(boss: TRushTrashBoss)
signal wave_started(boss: TRushTrashBoss)
signal player_hit(damage: float)
signal defeated(boss: TRushTrashBoss)

enum AttackState { READY, TELEGRAPH, WAVE }

const BASE_SCALE: float = 2.4
const WAVE_COLOR := Color(1.0, 0.45, 0.2, 0.55)
const TELEGRAPH_COLOR := Color(1.0, 0.15, 0.1, 0.12)

var boss_id: String = ""
var definition: Dictionary = {}
var max_health: float = 100.0
var health: float = 100.0
var home: Vector3 = Vector3.ZERO
var target: Node3D
var attack_state: AttackState = AttackState.READY
var is_defeated: bool = false

var _speed: float = 1.5
var _aggro_radius: float = 24.0
var _leash_radius: float = 22.0
var _preferred_range: float = 6.0
var _attack: Dictionary = {}
var _attack_timer: float = 2.0
var _state_timer: float = 0.0
var _wave_front: float = 0.0
var _attack_origin: Vector3 = Vector3.ZERO
var _attack_direction: Vector3 = Vector3.FORWARD
var _hit_this_wave: bool = false
var _drop_marks_left: int = 10
var _clock: float = 0.0
var _flash: float = 0.0

var _body: Node3D
var _telegraph: MeshInstance3D
var _wave: MeshInstance3D
var _telegraph_material: StandardMaterial3D
var _label: Label3D
var _body_materials: Array[StandardMaterial3D] = []


func configure(boss_definition: Dictionary, saved: Dictionary, spawn_position: Vector3) -> void:
	definition = boss_definition
	boss_id = str(definition.get("id", ""))
	max_health = maxf(1.0, float(definition.get("health", 100.0)))
	health = clampf(float(saved.get("health", max_health)), 0.0, max_health)
	_speed = float(definition.get("speed", 1.5))
	_aggro_radius = float(definition.get("aggro_radius", 24.0))
	_leash_radius = float(definition.get("leash_radius", 22.0))
	_preferred_range = float(definition.get("preferred_range", 6.0))
	_attack = definition.get("attack", {}) as Dictionary
	_attack_timer = float(_attack.get("interval", 4.0)) * 0.6
	home = spawn_position
	position = spawn_position
	_drop_marks_left = int(floor(health / max_health * 10.0))


func _ready() -> void:
	add_to_group("trash_boss")
	_build_visual()
	_update_label()


func size_factor() -> float:
	return float(definition.get("size", 1.0))


## Radio aproximado del cuerpo (para que la aspiradora lo alcance desde el borde).
func body_radius() -> float:
	return BASE_SCALE * 0.6 * size_factor()


func health_ratio() -> float:
	return health / max_health


func display_name() -> String:
	return tr(str(definition.get("name", boss_id)))


# --- Comportamiento ------------------------------------------------------

func _physics_process(delta: float) -> void:
	if is_defeated:
		return
	_clock += delta
	match attack_state:
		AttackState.READY:
			_move_and_maybe_attack(delta)
		AttackState.TELEGRAPH:
			_state_timer -= delta
			var progress := 1.0 - clampf(_state_timer / maxf(0.01, float(_attack.get("telegraph", 1.2))), 0.0, 1.0)
			_telegraph_material.albedo_color.a = lerpf(0.12, 0.45, progress)
			_body.position.y = sin(_clock * 30.0) * 0.06 * progress
			if _state_timer <= 0.0:
				_start_wave()
		AttackState.WAVE:
			_advance_wave(delta)
	_animate(delta)


func _move_and_maybe_attack(delta: float) -> void:
	var movement := Vector3.ZERO
	var to_target := Vector3.ZERO
	var engaged := is_engaged()
	if engaged:
		to_target = target.global_position - global_position
		to_target.y = 0.0
		if to_target.length() > _preferred_range:
			movement = to_target.normalized() * _speed
	else:
		var to_home := home - global_position
		to_home.y = 0.0
		if to_home.length() > 0.5:
			movement = to_home.normalized() * _speed * 0.7
	var next := global_position + movement * delta
	var from_home := next - home
	from_home.y = 0.0
	if from_home.length() > _leash_radius:
		next = home + from_home.normalized() * _leash_radius
	global_position = Vector3(next.x, home.y, next.z)
	if to_target.length_squared() > 0.01:
		var facing := atan2(-to_target.x, -to_target.z)
		rotation.y = lerp_angle(rotation.y, facing, minf(1.0, delta * 4.0))
	if not engaged:
		return
	_attack_timer -= delta
	if _attack_timer <= 0.0 and to_target.length() <= float(_attack.get("range", 15.0)):
		_begin_attack(to_target)


## El jugador está cerca de la casa del jefe y vivo para pelear.
func is_engaged() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	var offset := target.global_position - home
	offset.y = 0.0
	return offset.length() <= _leash_radius + _aggro_radius * 0.5 and global_position.distance_to(target.global_position) <= _aggro_radius


func _begin_attack(to_target: Vector3) -> void:
	attack_state = AttackState.TELEGRAPH
	_state_timer = float(_attack.get("telegraph", 1.2))
	_attack_origin = global_position
	_attack_direction = to_target.normalized()
	_telegraph.global_position = Vector3(_attack_origin.x, home.y + 0.05, _attack_origin.z)
	_telegraph.rotation.y = atan2(-_attack_direction.x, -_attack_direction.z)
	_telegraph.visible = true
	_wave.global_transform = _telegraph.global_transform
	attack_started.emit(self)


func _start_wave() -> void:
	attack_state = AttackState.WAVE
	_wave_front = 0.0
	_hit_this_wave = false
	_telegraph.visible = false
	_wave.visible = true
	_wave.scale = Vector3(0.01, 1.0, 0.01)
	_body.position.y = 0.0
	wave_started.emit(self)


func _advance_wave(delta: float) -> void:
	var attack_range := float(_attack.get("range", 15.0))
	var previous := _wave_front
	_wave_front = minf(attack_range, _wave_front + float(_attack.get("wave_speed", 12.0)) * delta)
	var ratio := _wave_front / attack_range
	_wave.scale = Vector3(ratio, 1.0, ratio)
	_check_hit(previous, _wave_front)
	if _wave_front >= attack_range:
		attack_state = AttackState.READY
		_attack_timer = float(_attack.get("interval", 4.0))
		_wave.visible = false


## La onda lastima si su frente pasa por el jugador dentro del cono y él está en el piso.
func _check_hit(previous_front: float, front: float) -> void:
	if _hit_this_wave or target == null or not is_instance_valid(target):
		return
	var offset := target.global_position - _attack_origin
	offset.y = 0.0
	var distance := offset.length()
	if distance < previous_front - 0.3 or distance > front + 0.3:
		return
	if distance > 0.5 and _attack_direction.dot(offset.normalized()) < cos(deg_to_rad(float(_attack.get("cone_degrees", 60.0)) * 0.5)):
		return
	_hit_this_wave = true
	if target.has_method("is_airborne") and bool(target.call("is_airborne")):
		return
	player_hit.emit(float(_attack.get("damage", 20.0)))


# --- Daño ----------------------------------------------------------------

## Lo llama main.gd mientras la aspiradora lo apunta. Cada 10% de vida suelta residuos.
func apply_vacuum_damage(amount: float) -> void:
	if is_defeated or amount <= 0.0:
		return
	health = maxf(0.0, health - amount)
	_flash = 0.15
	var marks := int(floor(health / max_health * 10.0))
	if marks < _drop_marks_left:
		var count := (_drop_marks_left - marks) * int(definition.get("drops_per_10_percent", 1))
		_drop_marks_left = marks
		drops_requested.emit(global_position, count)
	_update_label()
	health_changed.emit(self)
	if health <= 0.0:
		_defeat()


func _defeat() -> void:
	is_defeated = true
	_telegraph.visible = false
	_wave.visible = false
	defeated.emit(self)
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3(1.3, 0.05, 1.3), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.tween_callback(queue_free)


# --- Aspecto -------------------------------------------------------------

func _animate(delta: float) -> void:
	if attack_state == AttackState.READY:
		_body.position.y = absf(sin(_clock * _speed * 2.2)) * 0.12
		_body.rotation.z = sin(_clock * _speed * 1.1) * 0.05
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
	for material in _body_materials:
		material.emission_energy_multiplier = _flash * 8.0
	if _label:
		_label.visible = health < max_health or is_engaged()


func _update_label() -> void:
	if _label == null:
		return
	var filled := int(ceil(health_ratio() * 12.0))
	_label.text = "%s\n%s%s" % [display_name(), "█".repeat(filled), "░".repeat(12 - filled)]


## Montículo de primitivas con los colores del jefe (o un .glb de data/art/models.json).
func _build_visual() -> void:
	scale = Vector3.ONE
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	var size := BASE_SCALE * size_factor()
	var custom := GameData.model_scene("bosses", boss_id)
	if custom == null:
		custom = GameData.model_scene("bosses", str(definition.get("root", boss_id)))
	if custom != null:
		var model := custom.instantiate() as Node3D
		model.scale = Vector3.ONE * size_factor()
		_body.add_child(model)
	else:
		_build_mound(size)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position.y = size * 1.25 + 0.4
	_label.font_size = 48
	_label.outline_size = 10
	_label.modulate = Color(1.0, 0.85, 0.7)
	_label.no_depth_test = true
	add_child(_label)
	_telegraph_material = StandardMaterial3D.new()
	_telegraph_material.albedo_color = TELEGRAPH_COLOR
	_telegraph_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_telegraph_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_telegraph_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sector := _sector_mesh(float(_attack.get("range", 15.0)), float(_attack.get("cone_degrees", 60.0)))
	_telegraph = MeshInstance3D.new()
	_telegraph.mesh = sector
	_telegraph.material_override = _telegraph_material
	_telegraph.top_level = true
	_telegraph.visible = false
	add_child(_telegraph)
	var wave_material := _telegraph_material.duplicate() as StandardMaterial3D
	wave_material.albedo_color = WAVE_COLOR
	_wave = MeshInstance3D.new()
	_wave.mesh = sector
	_wave.material_override = wave_material
	_wave.top_level = true
	_wave.visible = false
	add_child(_wave)


func _build_mound(size: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(boss_id)
	var colors: Array[Color] = []
	for entry: Variant in definition.get("colors", []):
		if entry is Array and (entry as Array).size() >= 3:
			colors.append(Color(float(entry[0]), float(entry[1]), float(entry[2])))
	if colors.is_empty():
		colors.append(Color(0.4, 0.35, 0.3))
	for color in colors:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.85
		material.emission_enabled = true
		material.emission = Color(1.0, 0.9, 0.8)
		material.emission_energy_multiplier = 0.0
		_body_materials.append(material)
	var core := MeshInstance3D.new()
	var core_mesh := SphereMesh.new()
	core_mesh.radius = size * 0.55
	core_mesh.height = size * 0.9
	core.mesh = core_mesh
	core.position.y = size * 0.4
	core.material_override = _body_materials[0]
	_body.add_child(core)
	for index in range(18):
		var piece := MeshInstance3D.new()
		match index % 3:
			0:
				var box := BoxMesh.new()
				box.size = Vector3(rng.randf_range(0.3, 0.7), rng.randf_range(0.2, 0.5), rng.randf_range(0.3, 0.6)) * size * 0.6
				piece.mesh = box
			1:
				var can := CylinderMesh.new()
				can.top_radius = size * 0.09
				can.bottom_radius = size * 0.09
				can.height = size * 0.3
				piece.mesh = can
			_:
				var bag := SphereMesh.new()
				bag.radius = size * 0.16
				bag.height = size * 0.26
				piece.mesh = bag
		var angle := rng.randf() * TAU
		var height := rng.randf_range(0.1, 0.85)
		var spread := size * 0.55 * sqrt(1.0 - height * 0.8)
		piece.position = Vector3(cos(angle) * spread, height * size * 0.95, sin(angle) * spread)
		piece.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
		piece.material_override = _body_materials[index % _body_materials.size()]
		_body.add_child(piece)
	var eye_material := StandardMaterial3D.new()
	eye_material.albedo_color = Color(1.0, 0.85, 0.2)
	eye_material.emission_enabled = true
	eye_material.emission = Color(1.0, 0.6, 0.1)
	eye_material.emission_energy_multiplier = 2.5
	for side in [-1.0, 1.0]:
		var eye := MeshInstance3D.new()
		var eye_mesh := SphereMesh.new()
		eye_mesh.radius = size * 0.07
		eye_mesh.height = size * 0.14
		eye.mesh = eye_mesh
		eye.position = Vector3(side * size * 0.17, size * 0.62, -size * 0.45)
		eye.material_override = eye_material
		_body.add_child(eye)


## Sector circular plano (cono de ataque) que apunta hacia -Z.
static func _sector_mesh(radius: float, degrees: float) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var segments := 16
	var half := deg_to_rad(degrees) * 0.5
	for index in range(segments):
		var a0 := -half + (half * 2.0) * float(index) / float(segments)
		var a1 := -half + (half * 2.0) * float(index + 1) / float(segments)
		vertices.append(Vector3.ZERO)
		vertices.append(Vector3(sin(a0), 0.0, -cos(a0)) * radius)
		vertices.append(Vector3(sin(a1), 0.0, -cos(a1)) * radius)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
