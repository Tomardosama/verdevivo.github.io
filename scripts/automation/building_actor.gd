extends Node3D
class_name TRushBuilding
## Construcción colocada por el jugador (por ahora, la depuradora del arroyo).
## Forma procedural: base de hormigón, pileta con agua que se aclara con el nivel,
## dos tanques, un aireador que gira y un caño hacia el agua. Cada `interval_seconds`
## pide residuos cercanos (señal `collect_wanted`) y los absorbe con una animación.
## En modo fantasma (al construir) no tiene colisión y se tiñe de verde o rojo.

signal collect_wanted(building: TRushBuilding)
signal trash_absorbed(building: TRushBuilding, trash: TrashPickup)

const DIRTY_WATER := Color(0.36, 0.33, 0.20)
const CLEAN_WATER := Color(0.22, 0.62, 0.78)
const ABSORB_SECONDS: float = 0.7
const ROTOR_SPEED: float = 2.2
const BODY_RADIUS: float = 1.85
const BODY_HEIGHT: float = 1.9

var building_id: String = ""
## Índice en GameState.buildings (-1 en el fantasma).
var index: int = -1
var level: int = 1
var max_level: int = 1
var ghost: bool = false
var collect_interval: float = 5.0
var collect_radius: float = 9.0

var _label: Label3D
var _rotor: Node3D
var _water_material: StandardMaterial3D
var _lamp_material: StandardMaterial3D
var _ghost_material: StandardMaterial3D
var _meshes: Array[MeshInstance3D] = []
var _timer: float = 0.0
var _body: StaticBody3D

static var _shared_meshes: Dictionary = {}
static var _shared_materials: Dictionary = {}


func configure(definition: Dictionary, building_index: int, building_level: int, as_ghost: bool = false) -> void:
	building_id = str(definition.get("id", ""))
	index = building_index
	ghost = as_ghost
	max_level = maxi(1, int(definition.get("max_level", 1)))
	var collect: Dictionary = definition.get("collect", {})
	collect_interval = maxf(0.5, float(collect.get("interval_seconds", 5.0)))
	collect_radius = float(collect.get("radius", 9.0))
	_build_visual()
	if not ghost:
		_build_collision()
		_timer = randf_range(0.0, collect_interval)
	set_level(building_level)


func _process(delta: float) -> void:
	if _rotor:
		_rotor.rotate_y(delta * ROTOR_SPEED * (1.0 + level * 0.15))
	if ghost:
		return
	_timer += delta
	if _timer >= collect_interval:
		_timer = 0.0
		collect_wanted.emit(self)


func set_level(value: int) -> void:
	level = clampi(value, 1, max_level)
	if _water_material:
		_water_material.albedo_color = DIRTY_WATER.lerp(CLEAN_WATER, float(level) / max_level)
	if _label:
		var text := tr("Depuradora")
		if not ghost:
			text += "\n" + (tr("Nv. %d") % level if level < max_level else tr("Nv. MÁX"))
		_label.text = text


## Tiñe el fantasma: verde si se puede construir ahí, rojo si no.
func set_ghost_valid(valid: bool) -> void:
	if _ghost_material == null:
		return
	_ghost_material.albedo_color = Color(0.25, 0.95, 0.4, 0.42) if valid else Color(1.0, 0.25, 0.2, 0.42)
	if _label:
		_label.modulate = Color(0.6, 1.0, 0.65) if valid else Color(1.0, 0.55, 0.5)


## Vuela el residuo hasta la pileta y avisa al terminar (main lo cobra y lo saca del mundo).
func absorb(trash: TrashPickup) -> void:
	if not is_instance_valid(trash):
		return
	trash.claim(self)
	var target := global_position + Vector3(0, 0.9, 0)
	var tween := trash.create_tween()
	tween.set_parallel(true)
	tween.tween_property(trash, "global_position", target, ABSORB_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(trash, "scale", Vector3.ONE * 0.2, ABSORB_SECONDS)
	tween.chain().tween_callback(func() -> void:
		if is_instance_valid(trash) and is_instance_valid(self):
			trash_absorbed.emit(self, trash))


func pulse() -> void:
	var tween := create_tween()
	tween.tween_property(self, "scale", Vector3.ONE * 1.08, 0.1)
	tween.tween_property(self, "scale", Vector3.ONE, 0.18)


# --- Forma ---------------------------------------------------------------

func _build_visual() -> void:
	var custom := GameData.model_scene("buildings", building_id)
	if ghost:
		_ghost_material = StandardMaterial3D.new()
		_ghost_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ghost_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_ghost_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_ghost_material.no_depth_test = false
	if custom != null and not ghost:
		add_child(custom.instantiate())
	else:
		var concrete := _shared_material("concrete", Color(0.62, 0.62, 0.58))
		var tank := _shared_material("tank", Color(0.86, 0.9, 0.86))
		var band := _shared_material("band", Color(0.2, 0.58, 0.36))
		var pipe := _shared_material("pipe", Color(0.32, 0.38, 0.42))
		_water_material = StandardMaterial3D.new()
		_water_material.roughness = 0.15
		_water_material.metallic_specular = 0.8
		_lamp_material = StandardMaterial3D.new()
		_lamp_material.albedo_color = Color(0.4, 1.0, 0.55)
		_lamp_material.emission_enabled = true
		_lamp_material.emission = Color(0.4, 1.0, 0.55)
		_lamp_material.emission_energy_multiplier = 1.4
		# Base y pileta.
		_part(_cylinder(1.6, 1.7, 0.3), Vector3(0, 0.15, 0), concrete)
		_part(_cylinder(1.25, 1.3, 0.6), Vector3(0, 0.6, 0), concrete)
		_part(_cylinder(1.1, 1.1, 0.04), Vector3(0, 0.88, 0), _water_material)
		# Tanques con franja verde.
		for side: float in [-1.0, 1.0]:
			_part(_cylinder(0.42, 0.42, 1.5), Vector3(side * 1.35, 1.05, 0.85), tank)
			_part(_cylinder(0.44, 0.44, 0.16), Vector3(side * 1.35, 1.25, 0.85), band)
			_part(_sphere(0.42), Vector3(side * 1.35, 1.8, 0.85), tank)
		# Caño hacia el agua (adelante, -Z) y su boca.
		var pipe_node := _part(_cylinder(0.12, 0.12, 2.4), Vector3(0, 0.5, -2.2), pipe)
		pipe_node.rotation.x = PI * 0.5
		_part(_cylinder(0.2, 0.2, 0.18), Vector3(0, 0.5, -3.4), pipe).rotation.x = PI * 0.5
		# Aireador que gira sobre la pileta.
		_rotor = Node3D.new()
		_rotor.position = Vector3(0, 1.05, 0)
		add_child(_rotor)
		_part(_cylinder(0.08, 0.08, 0.5), Vector3(0, 0.1, 0), pipe, _rotor)
		for blade in range(3):
			var arm := _part(_box(Vector3(0.9, 0.04, 0.16)), Vector3.ZERO, band, _rotor)
			arm.rotation.y = TAU * blade / 3.0
			arm.position = Vector3(cos(arm.rotation.y) * 0.45, 0.0, -sin(arm.rotation.y) * 0.45)
		# Luz de "funcionando".
		_part(_sphere(0.12), Vector3(0, 1.55, 0.85), _lamp_material)
	_label = Label3D.new()
	_label.position.y = 2.7
	_label.font_size = 72
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.modulate = Color(0.85, 1.0, 0.9)
	_label.outline_size = 8
	add_child(_label)
	if ghost:
		for mesh in _meshes:
			mesh.material_override = _ghost_material
			mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		set_ghost_valid(true)


func _build_collision() -> void:
	_body = StaticBody3D.new()
	_body.name = "Body"
	add_child(_body)
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = BODY_RADIUS
	cylinder.height = BODY_HEIGHT
	shape.shape = cylinder
	shape.position.y = BODY_HEIGHT * 0.5
	_body.add_child(shape)


func _part(mesh: Mesh, location: Vector3, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = location
	node.material_override = material
	(parent if parent != null else self).add_child(node)
	_meshes.append(node)
	return node


static func _shared_material(key: String, color: Color) -> StandardMaterial3D:
	if not _shared_materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.85
		_shared_materials[key] = material
	return _shared_materials[key]


static func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var key := "cyl_%s_%s_%s" % [top, bottom, height]
	if not _shared_meshes.has(key):
		var mesh := CylinderMesh.new()
		mesh.top_radius = top
		mesh.bottom_radius = bottom
		mesh.height = height
		mesh.radial_segments = 20
		_shared_meshes[key] = mesh
	return _shared_meshes[key]


static func _sphere(radius: float) -> SphereMesh:
	var key := "sph_%s" % radius
	if not _shared_meshes.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = radius * 2.0
		_shared_meshes[key] = mesh
	return _shared_meshes[key]


static func _box(size: Vector3) -> BoxMesh:
	var key := "box_%s" % size
	if not _shared_meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_shared_meshes[key] = mesh
	return _shared_meshes[key]
