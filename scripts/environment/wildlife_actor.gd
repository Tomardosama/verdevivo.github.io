extends Node3D
class_name TRushWildlife
## Animal del bestiario. Se arma con primitivas según su arquetipo ("model" en
## data/species/*.json) y se tiñe con sus "colors"; "scale" ajusta el tamaño.
## Lleva un Area3D en la capa de fotos para que la cámara (F) lo detecte.

## Capa de física de la fauna fotografiable (bit 4 → valor 8).
const PHOTO_LAYER: int = 8
const FLYING_MODELS: Array[String] = ["bat"]
const PERCHED_MODELS: Array[String] = ["owl"]

## Materiales compartidos por color entre todos los animales.
static var _materials: Dictionary = {}

@export var species_id: String = "bird"
## Las especies nocturnas solo se ven de noche (main.gd alterna su visibilidad).
@export var nocturnal: bool = false
@export var wander_radius: float = 3.0
@export var move_speed: float = 0.8

var model: String = "bird"
var primary_color: Color = Color(0.45, 0.32, 0.2)
var secondary_color: Color = Color(0.85, 0.75, 0.55)
var size_scale: float = 1.0
## Límite opcional para deambular (por ejemplo, el área de agua donde nada).
var wander_bounds: Rect2 = Rect2()
var origin: Vector3
var target: Vector3
var wander_timer: float = 0.0
var animation_clock: float = 0.0
var base_height: float = 0.0
var _body: Node3D


## Toma arquetipo, colores, escala y hábitos de la definición de la especie.
func configure(species: Dictionary) -> void:
	species_id = str(species.get("id", species_id))
	model = str(species.get("model", species_id))
	nocturnal = bool(species.get("nocturnal", false))
	size_scale = float(species.get("scale", 1.0))
	var colors: Array = species.get("colors", [])
	if colors.size() > 0:
		primary_color = GameData.to_color(colors[0], primary_color)
	if colors.size() > 1:
		secondary_color = GameData.to_color(colors[1], secondary_color)


func _ready() -> void:
	origin = global_position
	if model in PERCHED_MODELS:
		position.y = 2.4
	elif model in FLYING_MODELS:
		position.y = 4.5
		move_speed = 3.2
		wander_radius = 7.0
	elif model == "cetacean":
		position.y = -0.35 * size_scale
		move_speed = 1.6
		wander_radius = 12.0
	elif model in ["reptile", "turtle", "crab", "frog", "armadillo"]:
		move_speed = 0.5
	base_height = position.y
	if nocturnal:
		add_to_group("nocturnal_wildlife")
	add_to_group("wildlife")
	_body = Node3D.new()
	_body.scale = Vector3.ONE * size_scale
	add_child(_body)
	var custom := GameData.model_scene("species", species_id)
	if custom == null:
		custom = GameData.model_scene("archetypes", model)
	if custom != null:
		_body.add_child(custom.instantiate())
	else:
		_build_creature()
	_build_photo_area()
	_choose_target()


func _process(delta: float) -> void:
	animation_clock += delta
	wander_timer -= delta
	if wander_timer <= 0.0:
		_choose_target()
	var direction := target - global_position
	direction.y = 0.0
	if direction.length() > 0.05:
		global_position += direction.normalized() * move_speed * delta
		look_at(Vector3(target.x, global_position.y, target.z), Vector3.UP)
	rotation.z = sin(animation_clock * 2.0) * 0.025
	match model:
		"bird", "owl":
			position.y = base_height + sin(animation_clock * 3.0) * 0.08
		"bat":
			position.y = base_height + sin(animation_clock * 5.0) * 0.5
		"cetacean":
			position.y = base_height + sin(animation_clock * 0.8) * 0.25 * size_scale
		"swan":
			position.y = base_height + sin(animation_clock * 1.5) * 0.03


func _choose_target() -> void:
	wander_timer = randf_range(2.0, 5.0)
	target = origin + Vector3(randf_range(-wander_radius, wander_radius), 0.0, randf_range(-wander_radius, wander_radius))
	if wander_bounds.has_area():
		target.x = clampf(target.x, wander_bounds.position.x, wander_bounds.end.x)
		target.z = clampf(target.z, wander_bounds.position.y, wander_bounds.end.y)


func _build_photo_area() -> void:
	var area := Area3D.new()
	area.name = "PhotoArea"
	area.collision_layer = PHOTO_LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.set_meta("species_id", species_id)
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = maxf(0.6, 0.9 * size_scale)
	shape.shape = sphere
	shape.position.y = 0.6 * size_scale
	area.add_child(shape)
	add_child(area)


func _build_creature() -> void:
	match model:
		"fox":
			_build_fox()
		"deer":
			_build_deer()
		"owl":
			_build_owl()
		"skunk":
			_build_skunk()
		"bat":
			_build_bat()
		"quadruped":
			_build_quadruped()
		"wader":
			_build_wader()
		"swan":
			_build_swan()
		"reptile":
			_build_reptile()
		"turtle":
			_build_turtle()
		"frog":
			_build_frog()
		"seal":
			_build_seal()
		"cetacean":
			_build_cetacean()
		"penguin":
			_build_penguin()
		"crab":
			_build_crab()
		"armadillo":
			_build_armadillo()
		_:
			_build_bird()


func _part(mesh: Mesh, location: Vector3, color: Color, scale_value: Vector3 = Vector3.ONE, rotation_value: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = location
	node.scale = scale_value
	node.rotation = rotation_value
	var key := color.to_html()
	if not _materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 0.9
		_materials[key] = material
	node.material_override = _materials[key]
	_body.add_child(node)
	return node


func _cone() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = 0.5
	mesh.height = 1.0
	return mesh


func _eyes(height: float, depth: float, spacing: float, size: float = 0.045) -> void:
	for side in [-1.0, 1.0]:
		_part(SphereMesh.new(), Vector3(side * spacing, height, depth), Color(0.03, 0.025, 0.02), Vector3(size, size, size * 0.8))


# --- Arquetipos ----------------------------------------------------------

func _build_bird() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.8, 0), primary_color, Vector3(0.34, 0.25, 0.48))
	_part(SphereMesh.new(), Vector3(0, 0.95, -0.32), primary_color, Vector3(0.2, 0.2, 0.2))
	_part(SphereMesh.new(), Vector3(0, 0.74, -0.08), secondary_color, Vector3(0.26, 0.18, 0.3))
	for side in [-1.0, 1.0]:
		_part(SphereMesh.new(), Vector3(side * 0.27, 0.84, 0), primary_color.darkened(0.15), Vector3(0.28, 0.08, 0.24))
		_part(CylinderMesh.new(), Vector3(side * 0.1, 0.58, 0.02), Color(0.55, 0.38, 0.16), Vector3(0.025, 0.35, 0.025))
	_part(BoxMesh.new(), Vector3(0, 0.95, -0.46), Color(0.85, 0.6, 0.15), Vector3(0.06, 0.05, 0.14))
	_part(BoxMesh.new(), Vector3(0, 0.8, 0.4), primary_color.darkened(0.2), Vector3(0.14, 0.04, 0.24))
	_eyes(1.0, -0.42, 0.11)


func _build_fox() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.62, 0), primary_color, Vector3(0.42, 0.34, 0.72))
	_part(SphereMesh.new(), Vector3(0, 0.78, -0.55), primary_color, Vector3(0.3, 0.3, 0.32))
	_part(SphereMesh.new(), Vector3(0, 0.7, -0.78), secondary_color, Vector3(0.14, 0.12, 0.18))
	for side in [-1.0, 1.0]:
		_part(CylinderMesh.new(), Vector3(side * 0.2, 0.32, -0.28), primary_color.darkened(0.3), Vector3(0.12, 0.55, 0.12))
		_part(CylinderMesh.new(), Vector3(side * 0.18, 0.32, 0.3), primary_color.darkened(0.3), Vector3(0.12, 0.55, 0.12))
		_part(_cone(), Vector3(side * 0.17, 1.08, -0.58), primary_color, Vector3(0.18, 0.28, 0.12))
	_eyes(0.86, -0.8, 0.12)
	var tail := SphereMesh.new()
	tail.radius = 0.28
	tail.height = 1.0
	_part(tail, Vector3(0.0, 0.58, 0.85), secondary_color, Vector3(0.7, 0.7, 1.8))


func _build_deer() -> void:
	var dark := secondary_color
	_part(SphereMesh.new(), Vector3(0, 1.0, 0), primary_color, Vector3(0.42, 0.48, 0.78))
	_part(SphereMesh.new(), Vector3(0, 1.35, -0.62), primary_color, Vector3(0.25, 0.32, 0.28))
	for side in [-1.0, 1.0]:
		_part(CylinderMesh.new(), Vector3(side * 0.2, 0.45, -0.32), dark, Vector3(0.08, 1.0, 0.08))
		_part(CylinderMesh.new(), Vector3(side * 0.18, 0.36, 0.05), dark, Vector3(0.07, 0.75, 0.07))
		_part(SphereMesh.new(), Vector3(side * 0.34, 1.95, -0.62), dark, Vector3(0.06, 0.22, 0.06))
		var antler := CylinderMesh.new()
		antler.top_radius = 0.0
		antler.bottom_radius = 0.07
		antler.height = 0.72
		_part(antler, Vector3(side * 0.23, 1.82, -0.61), Color(0.68, 0.56, 0.38), Vector3(1.0, 1.0, 0.55))
	_eyes(1.42, -0.84, 0.1, 0.04)


func _build_owl() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.55, 0), primary_color, Vector3(0.42, 0.62, 0.38))
	_part(SphereMesh.new(), Vector3(0, 0.98, -0.02), primary_color, Vector3(0.36, 0.32, 0.32))
	# Disco facial claro, típico de lechuzas.
	_part(SphereMesh.new(), Vector3(0, 0.98, -0.16), secondary_color, Vector3(0.3, 0.27, 0.08))
	for side in [-1.0, 1.0]:
		_part(SphereMesh.new(), Vector3(side * 0.22, 0.55, 0.02), primary_color.darkened(0.2), Vector3(0.12, 0.42, 0.28))
	_eyes(1.0, -0.21, 0.07, 0.05)
	_part(BoxMesh.new(), Vector3(0, 0.92, -0.21), Color(0.85, 0.75, 0.6), Vector3(0.03, 0.06, 0.04))


func _build_skunk() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.3, 0), primary_color, Vector3(0.32, 0.28, 0.62))
	_part(SphereMesh.new(), Vector3(0, 0.38, -0.36), primary_color, Vector3(0.2, 0.18, 0.24))
	for side in [-1.0, 1.0]:
		_part(BoxMesh.new(), Vector3(side * 0.07, 0.44, 0.0), secondary_color, Vector3(0.05, 0.03, 0.6))
		_part(CylinderMesh.new(), Vector3(side * 0.12, 0.12, -0.18), primary_color, Vector3(0.06, 0.2, 0.06))
		_part(CylinderMesh.new(), Vector3(side * 0.12, 0.12, 0.2), primary_color, Vector3(0.06, 0.2, 0.06))
	_eyes(0.42, -0.47, 0.07, 0.03)
	var tail := SphereMesh.new()
	tail.radius = 0.25
	tail.height = 0.9
	_part(tail, Vector3(0, 0.58, 0.48), secondary_color, Vector3(0.7, 1.0, 0.7))


func _build_bat() -> void:
	_part(SphereMesh.new(), Vector3.ZERO, primary_color, Vector3(0.14, 0.12, 0.26))
	_part(SphereMesh.new(), Vector3(0, 0.03, -0.15), primary_color, Vector3(0.09, 0.09, 0.09))
	for side in [-1.0, 1.0]:
		_part(BoxMesh.new(), Vector3(side * 0.28, 0.02, 0.0), secondary_color, Vector3(0.45, 0.015, 0.22))
		_part(_cone(), Vector3(side * 0.04, 0.1, -0.15), primary_color, Vector3(0.06, 0.08, 0.04))


## Mamífero genérico de cuatro patas (carpincho, comadreja, felinos, hurón, nutria…).
func _build_quadruped() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.45, 0), primary_color, Vector3(0.4, 0.34, 0.78))
	_part(SphereMesh.new(), Vector3(0, 0.6, -0.5), primary_color, Vector3(0.28, 0.26, 0.3))
	_part(SphereMesh.new(), Vector3(0, 0.55, -0.66), secondary_color, Vector3(0.14, 0.12, 0.14))
	for side in [-1.0, 1.0]:
		_part(CylinderMesh.new(), Vector3(side * 0.16, 0.18, -0.26), primary_color.darkened(0.25), Vector3(0.1, 0.36, 0.1))
		_part(CylinderMesh.new(), Vector3(side * 0.16, 0.18, 0.26), primary_color.darkened(0.25), Vector3(0.1, 0.36, 0.1))
		_part(SphereMesh.new(), Vector3(side * 0.13, 0.78, -0.48), primary_color.darkened(0.1), Vector3(0.08, 0.1, 0.05))
	_eyes(0.66, -0.64, 0.09, 0.035)
	_part(CylinderMesh.new(), Vector3(0, 0.45, 0.62), secondary_color, Vector3(0.06, 0.45, 0.06), Vector3(1.1, 0, 0))


## Ave zancuda: garzas, chajá, espátula, ostrero, tero, ñandú.
func _build_wader() -> void:
	_part(SphereMesh.new(), Vector3(0, 1.0, 0), primary_color, Vector3(0.3, 0.3, 0.5))
	_part(CylinderMesh.new(), Vector3(0, 1.32, -0.2), primary_color, Vector3(0.06, 0.6, 0.06), Vector3(-0.35, 0, 0))
	_part(SphereMesh.new(), Vector3(0, 1.62, -0.32), primary_color, Vector3(0.13, 0.13, 0.16))
	_part(BoxMesh.new(), Vector3(0, 1.6, -0.5), secondary_color, Vector3(0.04, 0.04, 0.26))
	for side in [-1.0, 1.0]:
		_part(CylinderMesh.new(), Vector3(side * 0.08, 0.42, 0.02), secondary_color.darkened(0.2), Vector3(0.025, 0.85, 0.025))
		_part(SphereMesh.new(), Vector3(side * 0.18, 1.04, 0.05), primary_color.darkened(0.1), Vector3(0.12, 0.2, 0.42))
	_eyes(1.66, -0.4, 0.06, 0.03)


func _build_swan() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.25, 0), primary_color, Vector3(0.45, 0.3, 0.8))
	_part(CylinderMesh.new(), Vector3(0, 0.6, -0.34), secondary_color, Vector3(0.08, 0.6, 0.08), Vector3(-0.25, 0, 0))
	_part(SphereMesh.new(), Vector3(0, 0.92, -0.42), secondary_color, Vector3(0.14, 0.13, 0.18))
	_part(BoxMesh.new(), Vector3(0, 0.9, -0.56), Color(0.85, 0.2, 0.2), Vector3(0.06, 0.05, 0.14))
	_eyes(0.95, -0.5, 0.05, 0.03)


## Reptil alargado: yacaré y lagartija.
func _build_reptile() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.18, 0), primary_color, Vector3(0.36, 0.18, 1.0))
	_part(BoxMesh.new(), Vector3(0, 0.18, -0.68), primary_color, Vector3(0.24, 0.12, 0.48))
	_part(CylinderMesh.new(), Vector3(0, 0.15, 0.95), primary_color, Vector3(0.12, 0.9, 0.08), Vector3(PI * 0.5, 0, 0))
	_part(BoxMesh.new(), Vector3(0, 0.27, 0.0), secondary_color, Vector3(0.18, 0.03, 0.8))
	for side in [-1.0, 1.0]:
		for z in [-0.3, 0.3]:
			_part(BoxMesh.new(), Vector3(side * 0.3, 0.08, z), primary_color.darkened(0.2), Vector3(0.2, 0.06, 0.08))
	_eyes(0.28, -0.6, 0.08, 0.04)


func _build_turtle() -> void:
	var shell := SphereMesh.new()
	shell.radius = 0.5
	shell.height = 0.5
	_part(shell, Vector3(0, 0.12, 0), primary_color, Vector3(0.9, 0.7, 1.1))
	_part(SphereMesh.new(), Vector3(0, 0.12, -0.62), secondary_color, Vector3(0.18, 0.15, 0.22))
	for side in [-1.0, 1.0]:
		for z in [-0.3, 0.3]:
			_part(SphereMesh.new(), Vector3(side * 0.4, 0.05, z), secondary_color.darkened(0.2), Vector3(0.2, 0.06, 0.14))
	_eyes(0.18, -0.72, 0.06, 0.03)


func _build_frog() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.12, 0), primary_color, Vector3(0.3, 0.2, 0.36))
	_part(SphereMesh.new(), Vector3(0, 0.08, -0.04), secondary_color, Vector3(0.26, 0.12, 0.3))
	for side in [-1.0, 1.0]:
		_part(SphereMesh.new(), Vector3(side * 0.1, 0.24, -0.14), primary_color, Vector3(0.08, 0.08, 0.08))
		_part(SphereMesh.new(), Vector3(side * 0.2, 0.06, 0.12), primary_color.darkened(0.2), Vector3(0.12, 0.08, 0.2))
	_eyes(0.27, -0.18, 0.1, 0.04)


## Lobos marinos.
func _build_seal() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.32, 0), primary_color, Vector3(0.5, 0.38, 1.1))
	_part(SphereMesh.new(), Vector3(0, 0.7, -0.5), primary_color, Vector3(0.3, 0.42, 0.3), Vector3(-0.4, 0, 0))
	_part(SphereMesh.new(), Vector3(0, 0.88, -0.66), secondary_color, Vector3(0.2, 0.18, 0.24))
	for side in [-1.0, 1.0]:
		_part(BoxMesh.new(), Vector3(side * 0.32, 0.1, -0.3), primary_color.darkened(0.2), Vector3(0.3, 0.04, 0.18))
	_part(BoxMesh.new(), Vector3(0, 0.08, 0.6), primary_color.darkened(0.2), Vector3(0.4, 0.04, 0.2))
	_eyes(0.94, -0.78, 0.07, 0.035)


## Cetáceos: franciscana y ballena franca (asoman el lomo del agua).
func _build_cetacean() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.3, 0), primary_color, Vector3(0.6, 0.45, 1.8))
	_part(SphereMesh.new(), Vector3(0, 0.2, -0.05), secondary_color, Vector3(0.5, 0.3, 1.5))
	_part(_cone(), Vector3(0, 0.62, 0.2), primary_color, Vector3(0.05, 0.3, 0.22))
	_part(BoxMesh.new(), Vector3(0, 0.3, 1.0), primary_color, Vector3(0.8, 0.04, 0.24))
	_eyes(0.32, -0.75, 0.22, 0.04)


func _build_penguin() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.45, 0), primary_color, Vector3(0.3, 0.5, 0.28))
	_part(SphereMesh.new(), Vector3(0, 0.42, -0.08), secondary_color, Vector3(0.22, 0.4, 0.18))
	_part(SphereMesh.new(), Vector3(0, 0.82, 0), primary_color, Vector3(0.18, 0.18, 0.18))
	_part(BoxMesh.new(), Vector3(0, 0.82, -0.17), Color(0.15, 0.15, 0.15), Vector3(0.04, 0.04, 0.1))
	for side in [-1.0, 1.0]:
		_part(BoxMesh.new(), Vector3(side * 0.16, 0.48, 0), primary_color, Vector3(0.03, 0.3, 0.12), Vector3(0, 0, side * 0.25))
		_part(BoxMesh.new(), Vector3(side * 0.07, 0.02, -0.05), Color(0.9, 0.55, 0.5), Vector3(0.08, 0.02, 0.12))
	_eyes(0.86, -0.15, 0.06, 0.03)


func _build_crab() -> void:
	_part(SphereMesh.new(), Vector3(0, 0.12, 0), primary_color, Vector3(0.4, 0.12, 0.28))
	for side in [-1.0, 1.0]:
		_part(SphereMesh.new(), Vector3(side * 0.3, 0.14, -0.22), secondary_color, Vector3(0.12, 0.08, 0.1))
		for i in range(3):
			_part(BoxMesh.new(), Vector3(side * 0.28, 0.06, -0.05 + i * 0.1), secondary_color.darkened(0.2), Vector3(0.22, 0.02, 0.03))
	_eyes(0.22, -0.12, 0.06, 0.025)


func _build_armadillo() -> void:
	var shell := SphereMesh.new()
	shell.radius = 0.5
	shell.height = 0.6
	_part(shell, Vector3(0, 0.22, 0), primary_color, Vector3(0.5, 0.45, 0.8))
	for i in range(5):
		_part(BoxMesh.new(), Vector3(0, 0.36, -0.2 + i * 0.1), secondary_color, Vector3(0.44, 0.03, 0.025))
	_part(SphereMesh.new(), Vector3(0, 0.18, -0.46), secondary_color, Vector3(0.12, 0.1, 0.2))
	_part(CylinderMesh.new(), Vector3(0, 0.15, 0.48), secondary_color, Vector3(0.05, 0.35, 0.05), Vector3(1.2, 0, 0))
	_eyes(0.22, -0.54, 0.05, 0.025)
