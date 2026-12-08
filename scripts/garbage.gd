extends Area3D
class_name TrashPickup
## Residuo recogible. Su tipo, recompensa y aspecto vienen de data/waste/waste_types.json.

@export_range(1, 10, 1) var trash_value: int = 1
@export var reward_value: float = 5.0
@export var trash_type: String = "Residuo"

var waste_id: String = ""
## Índice estable dentro del bioma: permite guardar qué residuos ya se recogieron.
var spawn_index: int = -1


func _ready() -> void:
	add_to_group("garbage")
	collision_layer = 2
	collision_mask = 0
	monitoring = false
	monitorable = true


func configure(waste: Dictionary, material: Material) -> void:
	waste_id = str(waste.get("id", ""))
	trash_type = str(waste.get("name", "Residuo"))
	reward_value = float(waste.get("reward", reward_value))
	trash_value = maxi(1, int(waste.get("bag_space", 1)))
	var visual := get_node_or_null("MeshInstance3D") as MeshInstance3D
	if visual == null:
		return
	visual.material_override = material
	var mesh_data: Dictionary = waste.get("mesh", {})
	match str(mesh_data.get("type", "cylinder")):
		"box":
			var box := BoxMesh.new()
			box.size = GameData.to_vector3(mesh_data.get("size", []), Vector3(0.3, 0.3, 0.3))
			visual.mesh = box
		"sphere":
			var sphere := SphereMesh.new()
			sphere.radius = float(mesh_data.get("radius", 0.2))
			sphere.height = float(mesh_data.get("height", 0.4))
			visual.mesh = sphere
		_:
			var cylinder := CylinderMesh.new()
			cylinder.top_radius = float(mesh_data.get("top_radius", 0.15))
			cylinder.bottom_radius = float(mesh_data.get("bottom_radius", 0.15))
			cylinder.height = float(mesh_data.get("height", 0.4))
			visual.mesh = cylinder
	if mesh_data.has("offset_y"):
		visual.position.y = float(mesh_data["offset_y"])
