extends Area3D
class_name TrashPickup
## Residuo recogible. Su tipo, recompensa y aspecto vienen de data/waste/waste_types.json.

@export_range(1, 10, 1) var trash_value: int = 1
@export var reward_value: float = 5.0
@export var trash_type: String = "Residuo"

var waste_id: String = ""
## Índice estable: < 1.000.000 = residuo inicial del bioma; desde ahí, residuo que reapareció.
var spawn_index: int = -1
var is_rare: bool = false
## Zona del bioma donde está (los ayudantes no entran a zonas cerradas).
var zone_id: String = ""
## Residuo liviano: el viento del pastizal lo arrastra.
var is_light: bool = false
## Índice del área de agua donde flota, o -1.
var water_index: int = -1
## Entrada en GameState.dynamic_trash (solo residuos que reaparecieron), para guardar su posición.
var save_entry: Dictionary = {}
## Ayudante (voluntario/dron) que va en camino a buscarlo.
var claimed_by: Node = null
var _visual: MeshInstance3D
var _clock: float = 0.0


func _ready() -> void:
	add_to_group("garbage")
	collision_layer = 2
	collision_mask = 0
	monitoring = false
	monitorable = true
	set_process(is_rare)


func _process(delta: float) -> void:
	_clock += delta
	if _visual:
		_visual.rotation.y += delta * 1.6
		_visual.position.y = 0.32 + sin(_clock * 2.4) * 0.08


func configure(waste: Dictionary, material: Material) -> void:
	waste_id = str(waste.get("id", ""))
	trash_type = str(waste.get("name", "Residuo"))
	reward_value = float(waste.get("reward", reward_value))
	trash_value = maxi(1, int(waste.get("bag_space", 1)))
	is_light = bool(waste.get("light", false))
	_visual = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if _visual == null:
		return
	_visual.material_override = material
	var mesh_data: Dictionary = waste.get("mesh", {})
	match str(mesh_data.get("type", "cylinder")):
		"box":
			var box := BoxMesh.new()
			box.size = GameData.to_vector3(mesh_data.get("size", []), Vector3(0.3, 0.3, 0.3))
			_visual.mesh = box
		"sphere":
			var sphere := SphereMesh.new()
			sphere.radius = float(mesh_data.get("radius", 0.2))
			sphere.height = float(mesh_data.get("height", 0.4))
			_visual.mesh = sphere
		_:
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = float(mesh_data.get("top_radius", 0.15))
			cylinder.bottom_radius = float(mesh_data.get("bottom_radius", 0.15))
			cylinder.height = float(mesh_data.get("height", 0.4))
			_visual.mesh = cylinder
	if mesh_data.has("offset_y"):
		_visual.position.y = float(mesh_data["offset_y"])


## Residuo raro: brilla, gira y vale `reward_multiplier` veces más.
func make_rare(reward_multiplier: float) -> void:
	is_rare = true
	reward_value *= reward_multiplier
	scale = Vector3.ONE * 1.3
	set_process(true)


## Mueve el residuo en el plano y actualiza su posición guardada.
func move_to(location: Vector3) -> void:
	position = Vector3(location.x, position.y, location.z)
	if not save_entry.is_empty():
		save_entry["x"] = location.x
		save_entry["z"] = location.z


func is_claimed() -> bool:
	return claimed_by != null and is_instance_valid(claimed_by)


func claim(helper: Node) -> void:
	claimed_by = helper


func release(helper: Node) -> void:
	if claimed_by == helper:
		claimed_by = null
