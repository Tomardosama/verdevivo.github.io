extends Node3D
class_name TRushWorldBuilder
## Construye el escenario del bioma (suelo, cielo, árboles, detalle, carteles de zona,
## estación de reciclaje) a partir de data/biomes/*.json y maneja la luz día/noche.

var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var station: Node3D
var planted_root: Node3D
var _bark_material: StandardMaterial3D
var _planted_leaves: StandardMaterial3D


func build() -> void:
	_bark_material = StandardMaterial3D.new()
	_bark_material.albedo_color = Color(0.28, 0.16, 0.09)
	_planted_leaves = StandardMaterial3D.new()
	_planted_leaves.albedo_color = Color(0.22, 0.52, 0.20)
	_planted_leaves.roughness = 1.0
	_build_ground()
	_build_lighting()
	var trees := Node3D.new()
	trees.name = "Trees"
	add_child(trees)
	var world_seed := int(GameData.world_param("seed", 74129))
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	# Generador aparte para el aspecto: así el color no altera las posiciones.
	var look_rng := RandomNumberGenerator.new()
	look_rng.seed = world_seed + 1
	var min_radius := float(GameData.world_param("tree_min_radius", 19.0))
	var max_radius := float(GameData.world_param("tree_max_radius", 54.0))
	for i in range(int(GameData.world_param("tree_count", 64))):
		var angle := rng.randf_range(0.0, TAU)
		var radius := rng.randf_range(min_radius, max_radius)
		var leaves := StandardMaterial3D.new()
		leaves.albedo_color = Color(0.10 + look_rng.randf() * 0.08, 0.27 + look_rng.randf() * 0.12, 0.12 + look_rng.randf() * 0.07)
		leaves.roughness = 1.0
		var tree := create_tree(Vector3(cos(angle) * radius, 0, sin(angle) * radius), leaves)
		tree.rotation.y = look_rng.randf_range(0.0, TAU)
		trees.add_child(tree)
	_populate_ground_detail(rng, trees)
	_create_zone_markers()
	_build_station()
	planted_root = Node3D.new()
	planted_root.name = "PlantedTrees"
	add_child(planted_root)


func create_tree(location: Vector3, leaves: Material) -> Node3D:
	var tree := Node3D.new()
	tree.position = location
	var trunk := MeshInstance3D.new()
	var trunk_mesh := CylinderMesh.new()
	trunk_mesh.top_radius = 0.22
	trunk_mesh.bottom_radius = 0.34
	trunk_mesh.height = 2.4
	trunk.mesh = trunk_mesh
	trunk.position.y = 1.2
	trunk.material_override = _bark_material
	tree.add_child(trunk)
	var crown := MeshInstance3D.new()
	var crown_mesh := SphereMesh.new()
	crown_mesh.radius = 1.35
	crown_mesh.height = 2.7
	crown.mesh = crown_mesh
	crown.position.y = 3.0
	crown.material_override = leaves
	tree.add_child(crown)
	var crown_second := MeshInstance3D.new()
	var crown_mesh_second := SphereMesh.new()
	crown_mesh_second.radius = 0.95
	crown_mesh_second.height = 1.9
	crown_second.mesh = crown_mesh_second
	crown_second.position = Vector3(0.65, 3.25, 0.15)
	crown_second.material_override = leaves
	tree.add_child(crown_second)
	return tree


## Árbol nativo plantado por el jugador. Si `grow_seconds` > 0 crece desde un brote.
func add_planted_tree(location: Vector2, grow_seconds: float) -> Node3D:
	var tree := create_tree(Vector3(location.x, 0.0, location.y), _planted_leaves)
	tree.add_to_group("planted_tree")
	planted_root.add_child(tree)
	if grow_seconds > 0.0:
		tree.scale = Vector3.ONE * 0.15
		var grow := tree.create_tween()
		grow.tween_property(tree, "scale", Vector3.ONE * 0.85, grow_seconds).set_trans(Tween.TRANS_SINE)
	else:
		tree.scale = Vector3.ONE * 0.85
	return tree


func update_lighting(is_day: bool, phase_ratio: float) -> void:
	if sun == null:
		return
	if is_day:
		sun.light_energy = lerpf(1.1, 0.65, phase_ratio)
		sun.rotation_degrees.x = lerpf(-48.0, -8.0, phase_ratio)
	else:
		sun.light_energy = 0.12
		sun.rotation_degrees.x = -12.0
	if world_environment and world_environment.environment:
		world_environment.environment.ambient_light_energy = 0.65 if is_day else 0.18


func pulse_station() -> void:
	if station == null:
		return
	var pulse := station.create_tween()
	pulse.tween_property(station, "scale", Vector3.ONE * 1.12, 0.12)
	pulse.tween_property(station, "scale", Vector3.ONE, 0.2)


func _build_ground() -> void:
	var world_size := float(GameData.world_param("size", 120.0))
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.position.y = -0.5
	add_child(ground)
	var ground_mesh := MeshInstance3D.new()
	var plane := BoxMesh.new()
	plane.size = Vector3(world_size, 1, world_size)
	ground_mesh.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.20, 0.32, 0.19)
	ground_mesh.material_override = ground_material
	ground.add_child(ground_mesh)
	var ground_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(world_size, 1, world_size)
	ground_shape.shape = box
	ground.add_child(ground_shape)


func _build_lighting() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)
	world_environment = WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.16, 0.30, 0.43)
	sky_material.sky_horizon_color = Color(0.65, 0.73, 0.68)
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.62, 0.52)
	environment.ambient_light_energy = 0.65
	world_environment.environment = environment
	add_child(world_environment)


func _populate_ground_detail(rng: RandomNumberGenerator, parent: Node3D) -> void:
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var grass_materials: Array[StandardMaterial3D] = []
	for color: Color in [Color(0.24, 0.39, 0.18), Color(0.34, 0.43, 0.20), Color(0.43, 0.42, 0.22)]:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = 1.0
		grass_materials.append(material)
	var rock_material := StandardMaterial3D.new()
	rock_material.albedo_color = Color(0.34, 0.36, 0.32)
	rock_material.roughness = 1.0
	for i in range(int(GameData.world_param("grass_tufts", 360))):
		var tuft := Node3D.new()
		tuft.position = Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var blade_count := rng.randi_range(3, 5)
		for blade in range(blade_count):
			var mesh_node := MeshInstance3D.new()
			var blade_mesh := BoxMesh.new()
			blade_mesh.size = Vector3(0.035, rng.randf_range(0.18, 0.42), 0.045)
			mesh_node.mesh = blade_mesh
			mesh_node.position = Vector3(rng.randf_range(-0.12, 0.12), blade_mesh.size.y * 0.5, rng.randf_range(-0.12, 0.12))
			mesh_node.rotation.z = rng.randf_range(-0.35, 0.35)
			mesh_node.material_override = grass_materials[rng.randi_range(0, grass_materials.size() - 1)]
			tuft.add_child(mesh_node)
		parent.add_child(tuft)
	var rock_extent := half_extent - 1.0
	for i in range(int(GameData.world_param("rocks", 95))):
		var rock := MeshInstance3D.new()
		var rock_mesh := SphereMesh.new()
		rock_mesh.radius = rng.randf_range(0.22, 0.72)
		rock_mesh.height = rock_mesh.radius * rng.randf_range(0.75, 1.35)
		rock.mesh = rock_mesh
		rock.position = Vector3(rng.randf_range(-rock_extent, rock_extent), rock_mesh.radius * 0.34, rng.randf_range(-rock_extent, rock_extent))
		rock.scale = Vector3(rng.randf_range(0.8, 1.6), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.5))
		rock.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0, TAU), rng.randf_range(-0.2, 0.2))
		rock.material_override = rock_material
		parent.add_child(rock)


func _create_zone_markers() -> void:
	for zone in GameData.zones():
		var sign_root := Node3D.new()
		sign_root.name = "Zone_" + str(zone.get("id", ""))
		sign_root.position = GameData.to_vector3(zone.get("position", []))
		add_child(sign_root)
		var post := MeshInstance3D.new()
		var post_mesh := BoxMesh.new()
		post_mesh.size = Vector3(0.16, 1.8, 0.16)
		post.mesh = post_mesh
		post.position.y = 0.9
		sign_root.add_child(post)
		var label := Label3D.new()
		var zone_name := tr(str(zone.get("name", ""))).to_upper()
		var required := int(zone.get("unlock_percent", 0))
		label.text = zone_name if required <= 0 else tr("%s · %d%% DE RESTAURACIÓN") % [zone_name, required]
		label.position.y = 2.0
		label.font_size = 32
		label.modulate = GameData.to_color(zone.get("color", []))
		sign_root.add_child(label)


func _build_station() -> void:
	station = Node3D.new()
	station.name = "RecyclingStation"
	station.position = Vector3.ZERO
	station.add_to_group("recycling_station")
	add_child(station)
	var base := MeshInstance3D.new()
	var base_mesh := CylinderMesh.new()
	base_mesh.top_radius = 1.0
	base_mesh.bottom_radius = 1.15
	base_mesh.height = 0.8
	base.mesh = base_mesh
	base.position.y = 0.4
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.48, 0.35)
	base.material_override = material
	station.add_child(base)
	var bin_colors: Array[Color] = [Color(0.15, 0.55, 0.78), Color(0.78, 0.68, 0.18), Color(0.18, 0.62, 0.38)]
	for i in range(bin_colors.size()):
		var bin := MeshInstance3D.new()
		var bin_mesh := BoxMesh.new()
		bin_mesh.size = Vector3(0.48, 0.78, 0.48)
		bin.mesh = bin_mesh
		bin.position = Vector3(-0.68 + float(i) * 0.68, 0.82, 0.0)
		var bin_material := StandardMaterial3D.new()
		bin_material.albedo_color = bin_colors[i]
		bin.material_override = bin_material
		station.add_child(bin)
	var ring := MeshInstance3D.new()
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.18
	ring_mesh.outer_radius = 1.28
	ring.mesh = ring_mesh
	ring.position.y = 0.82
	ring.material_override = material
	station.add_child(ring)
	var station_label := Label3D.new()
	station_label.text = tr("RECICLAJE") + "\n[E]"
	station_label.position.y = 1.6
	station_label.font_size = 48
	station_label.modulate = Color(0.85, 1.0, 0.88)
	station.add_child(station_label)
