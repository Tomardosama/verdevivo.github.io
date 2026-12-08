extends Node3D
class_name TRushWorldBuilder
## Construye el escenario del bioma activo a partir de data/biomes/*.json: suelo, cielo,
## vegetación (según "visuals.vegetation"), agua, rocas, carteles y barreras de zona,
## estación de reciclaje. También maneja la luz día/noche.

const BARRIER_SEGMENTS: int = 22
const BARRIER_SINK_SECONDS: float = 1.6
const WATER_HEIGHT: float = 0.04
const DEEP_WALL_HEIGHT: float = 4.0

var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var station: Node3D
var planted_root: Node3D
## Barreras físicas por id de zona (troncos o alambrado) mientras la zona está cerrada.
var barriers: Dictionary = {}
var _bark_material: StandardMaterial3D
var _planted_leaves: StandardMaterial3D
var _materials: Dictionary = {}


func build() -> void:
	_bark_material = _material("bark", Color(0.28, 0.16, 0.09))
	_planted_leaves = _material("planted_leaves", Color(0.22, 0.52, 0.20))
	_build_ground()
	_build_lighting()
	_build_water()
	var vegetation := Node3D.new()
	vegetation.name = "Vegetation"
	add_child(vegetation)
	var world_seed := int(GameData.world_param("seed", 74129))
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed
	# Generador aparte para el aspecto: así el color no altera las posiciones.
	var look_rng := RandomNumberGenerator.new()
	look_rng.seed = world_seed + 1
	_populate_vegetation(rng, look_rng, vegetation)
	_populate_ground_detail(rng, vegetation)
	_create_zone_markers()
	_build_barriers()
	_build_station()
	planted_root = Node3D.new()
	planted_root.name = "PlantedTrees"
	add_child(planted_root)


# --- Vegetación ----------------------------------------------------------

func _populate_vegetation(rng: RandomNumberGenerator, look_rng: RandomNumberGenerator, parent: Node3D) -> void:
	var style := str(GameData.visual_param("vegetation", "broadleaf"))
	var min_radius := float(GameData.world_param("tree_min_radius", 19.0))
	var max_radius := float(GameData.world_param("tree_max_radius", 54.0))
	for i in range(int(GameData.world_param("tree_count", 64))):
		var angle := rng.randf_range(0.0, TAU)
		var radius := rng.randf_range(min_radius, max_radius)
		var location := Vector3(cos(angle) * radius, 0, sin(angle) * radius)
		var shade := look_rng.randf()
		var turn := look_rng.randf_range(0.0, TAU)
		if GameData.is_deep_water(location.x, location.z):
			continue
		var plant: Node3D
		match style:
			"reeds":
				plant = _create_reeds(location, shade, look_rng)
			"palms":
				plant = _create_palm(location, shade)
			"shrubs":
				plant = _create_shrub(location, shade, i % 4 == 0)
			_:
				var leaves := _material("leaves_%d" % int(shade * 6.0), Color(0.10 + shade * 0.08, 0.27 + shade * 0.12, 0.12 + shade * 0.07))
				plant = create_tree(location, leaves)
		plant.rotation.y = turn
		parent.add_child(plant)


func create_tree(location: Vector3, leaves: Material) -> Node3D:
	var tree := Node3D.new()
	tree.position = location
	_mesh(tree, _cylinder(0.22, 0.34, 2.4), Vector3(0, 1.2, 0), _bark_material)
	_mesh(tree, _sphere(1.35, 2.7), Vector3(0, 3.0, 0), leaves)
	_mesh(tree, _sphere(0.95, 1.9), Vector3(0.65, 3.25, 0.15), leaves)
	return tree


## Humedal: matas de juncos y totoras, más densas cerca del agua.
func _create_reeds(location: Vector3, shade: float, look_rng: RandomNumberGenerator) -> Node3D:
	var clump := Node3D.new()
	clump.position = location
	var stem := _material("reed_%d" % int(shade * 4.0), Color(0.36 + shade * 0.12, 0.48 + shade * 0.08, 0.22))
	var tip := _material("reed_tip", Color(0.42, 0.28, 0.14))
	for i in range(7):
		var height := look_rng.randf_range(1.2, 2.4)
		var offset := Vector3(look_rng.randf_range(-0.5, 0.5), height * 0.5, look_rng.randf_range(-0.5, 0.5))
		var reed := _mesh(clump, _cylinder(0.025, 0.04, height), offset, stem)
		reed.rotation.z = look_rng.randf_range(-0.12, 0.12)
		if i % 2 == 0:
			_mesh(clump, _cylinder(0.06, 0.06, 0.3), offset + Vector3(0, height * 0.5 - 0.1, 0), tip)
	return clump


## Costa: palmera butiá (Butia odorata), tronco grueso y hojas arqueadas.
func _create_palm(location: Vector3, shade: float) -> Node3D:
	var palm := Node3D.new()
	palm.position = location
	var trunk := _material("palm_trunk", Color(0.42, 0.36, 0.28))
	var leaves := _material("palm_leaves_%d" % int(shade * 3.0), Color(0.42 + shade * 0.1, 0.55, 0.42))
	_mesh(palm, _cylinder(0.32, 0.4, 3.2), Vector3(0, 1.6, 0), trunk)
	for i in range(8):
		var frond := _mesh(palm, _box(Vector3(0.28, 0.04, 2.0)), Vector3(0, 3.25, 0), leaves)
		frond.rotation = Vector3(-0.35, TAU * i / 8.0, 0)
		frond.translate_object_local(Vector3(0, 0, 0.9))
	return palm


## Pastizal: arbustos bajos y, de vez en cuando, un espinillo de copa plana.
func _create_shrub(location: Vector3, shade: float, is_tree: bool) -> Node3D:
	var shrub := Node3D.new()
	shrub.position = location
	var leaves := _material("shrub_%d" % int(shade * 4.0), Color(0.30 + shade * 0.1, 0.40 + shade * 0.08, 0.18))
	if is_tree:
		_mesh(shrub, _cylinder(0.12, 0.18, 1.8), Vector3(0, 0.9, 0), _bark_material)
		_mesh(shrub, _sphere(1.6, 0.9), Vector3(0, 2.0, 0), leaves)
	else:
		_mesh(shrub, _sphere(0.8, 1.0), Vector3(0, 0.4, 0), leaves)
		_mesh(shrub, _sphere(0.6, 0.8), Vector3(0.6, 0.35, 0.2), leaves)
	return shrub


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


# --- Luz -----------------------------------------------------------------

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


# --- Suelo, cielo y agua -------------------------------------------------

func _build_ground() -> void:
	var world_size := float(GameData.world_param("size", 120.0))
	var ground := StaticBody3D.new()
	ground.name = "Ground"
	ground.position.y = -0.5
	add_child(ground)
	_mesh(ground, _box(Vector3(world_size, 1, world_size)), Vector3.ZERO, _material("ground", GameData.to_color(GameData.visual_param("ground_color", []), Color(0.20, 0.32, 0.19))))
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
	sky_material.sky_top_color = GameData.to_color(GameData.visual_param("sky_top", []), Color(0.16, 0.30, 0.43))
	sky_material.sky_horizon_color = GameData.to_color(GameData.visual_param("sky_horizon", []), Color(0.65, 0.73, 0.68))
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = GameData.to_color(GameData.visual_param("ambient", []), Color(0.55, 0.62, 0.52))
	environment.ambient_light_energy = 0.65
	world_environment.environment = environment
	add_child(world_environment)


## Planos de agua; el agua profunda (mar) además lleva un muro invisible.
func _build_water() -> void:
	for area in GameData.water_areas():
		var rect := GameData.water_rect(area)
		var water := MeshInstance3D.new()
		water.name = "Water_" + str(area.get("id", ""))
		var plane := PlaneMesh.new()
		plane.size = rect.size
		water.mesh = plane
		water.position = Vector3(rect.get_center().x, WATER_HEIGHT, rect.get_center().y)
		var material := StandardMaterial3D.new()
		material.albedo_color = GameData.to_color(area.get("color", []), Color(0.2, 0.4, 0.5, 0.85))
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.metallic = 0.3
		material.roughness = 0.15
		water.material_override = material
		add_child(water)
		if bool(area.get("deep", false)):
			var wall := StaticBody3D.new()
			wall.name = "DeepWater_" + str(area.get("id", ""))
			wall.position = Vector3(rect.get_center().x, DEEP_WALL_HEIGHT * 0.5, rect.get_center().y)
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(rect.size.x, DEEP_WALL_HEIGHT, rect.size.y)
			shape.shape = box
			wall.add_child(shape)
			add_child(wall)


func _populate_ground_detail(rng: RandomNumberGenerator, parent: Node3D) -> void:
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var grass_materials: Array[StandardMaterial3D] = []
	var colors: Array = GameData.visual_param("grass_colors", [])
	for i in range(colors.size()):
		grass_materials.append(_material("grass_%d" % i, GameData.to_color(colors[i])))
	if grass_materials.is_empty():
		grass_materials.append(_material("grass_default", Color(0.24, 0.39, 0.18)))
	var rock_material := _material("rock", GameData.to_color(GameData.visual_param("rock_color", []), Color(0.34, 0.36, 0.32)))
	for i in range(int(GameData.world_param("grass_tufts", 360))):
		var tuft := Node3D.new()
		tuft.position = Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var blade_count := rng.randi_range(3, 5)
		for blade in range(blade_count):
			var blade_mesh := _box(Vector3(0.035, rng.randf_range(0.18, 0.42), 0.045))
			var mesh_node := _mesh(tuft, blade_mesh, Vector3(rng.randf_range(-0.12, 0.12), blade_mesh.size.y * 0.5, rng.randf_range(-0.12, 0.12)), grass_materials[rng.randi_range(0, grass_materials.size() - 1)])
			mesh_node.rotation.z = rng.randf_range(-0.35, 0.35)
		if GameData.is_deep_water(tuft.position.x, tuft.position.z):
			tuft.free()
			continue
		parent.add_child(tuft)
	var rock_extent := half_extent - 1.0
	for i in range(int(GameData.world_param("rocks", 95))):
		var rock_mesh := _sphere(rng.randf_range(0.22, 0.72), 1.0)
		rock_mesh.height = rock_mesh.radius * rng.randf_range(0.75, 1.35)
		var rock := MeshInstance3D.new()
		rock.mesh = rock_mesh
		rock.position = Vector3(rng.randf_range(-rock_extent, rock_extent), rock_mesh.radius * 0.34, rng.randf_range(-rock_extent, rock_extent))
		rock.scale = Vector3(rng.randf_range(0.8, 1.6), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.5))
		rock.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0, TAU), rng.randf_range(-0.2, 0.2))
		rock.material_override = rock_material
		if GameData.is_deep_water(rock.position.x, rock.position.z):
			rock.free()
			continue
		parent.add_child(rock)


# --- Zonas y barreras ----------------------------------------------------

func _create_zone_markers() -> void:
	for zone in GameData.zones():
		var sign_root := Node3D.new()
		sign_root.name = "Zone_" + str(zone.get("id", ""))
		sign_root.position = GameData.to_vector3(zone.get("position", []))
		add_child(sign_root)
		_mesh(sign_root, _box(Vector3(0.16, 1.8, 0.16)), Vector3(0, 0.9, 0), _material("sign_post", Color(0.45, 0.32, 0.2)))
		var label := Label3D.new()
		var zone_name := tr(str(zone.get("name", ""))).to_upper()
		var required := int(zone.get("unlock_percent", 0))
		var multiplier := float(zone.get("reward_multiplier", 1.0))
		label.text = zone_name if required <= 0 else tr("%s · %d%% DE RESTAURACIÓN · RESIDUOS ×%s") % [zone_name, required, String.num(multiplier, 1)]
		label.position.y = 2.0
		label.font_size = 32
		label.modulate = GameData.to_color(zone.get("color", []))
		sign_root.add_child(label)


## Rodea cada zona cerrada con troncos o alambrado (con colisión) hasta que se desbloquea.
func _build_barriers() -> void:
	barriers.clear()
	for zone in GameData.zones():
		var zone_id := str(zone.get("id", ""))
		var kind := str(zone.get("barrier", "none"))
		if kind == "none" or int(zone.get("unlock_percent", 0)) <= 0 or ProgressionManager.is_zone_unlocked(zone_id):
			continue
		var center := GameData.to_vector3(zone.get("spawn_center", []))
		var radius := float(zone.get("spawn_radius", 9.0)) + 1.0
		var ring := StaticBody3D.new()
		ring.name = "Barrier_" + zone_id
		ring.position = Vector3(center.x, 0.0, center.z)
		add_child(ring)
		var segment_length := TAU * radius / BARRIER_SEGMENTS
		for i in range(BARRIER_SEGMENTS):
			var angle := TAU * i / BARRIER_SEGMENTS
			var segment := Node3D.new()
			segment.position = Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
			segment.rotation.y = -angle
			ring.add_child(segment)
			if kind == "logs":
				_build_log_segment(segment, segment_length)
			else:
				_build_wire_segment(segment, segment_length)
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.5, 2.4, segment_length + 0.1)
			shape.shape = box
			shape.position = segment.position + Vector3(0, 1.2, 0)
			shape.rotation.y = segment.rotation.y
			ring.add_child(shape)
		barriers[zone_id] = ring


## Troncos apilados (tronquera) para el arroyo.
func _build_log_segment(segment: Node3D, length: float) -> void:
	var log_material := _material("log", Color(0.36, 0.24, 0.14))
	for row in range(3):
		var log_mesh := _mesh(segment, _cylinder(0.22, 0.22, length + 0.2), Vector3(0, 0.25 + row * 0.42, 0), log_material)
		log_mesh.rotation.x = PI * 0.5


## Postes y alambre de púa para el borde salvaje.
func _build_wire_segment(segment: Node3D, length: float) -> void:
	var post_material := _material("fence_post", Color(0.40, 0.30, 0.20))
	var wire_material := _material("wire", Color(0.55, 0.55, 0.58))
	_mesh(segment, _box(Vector3(0.14, 1.6, 0.14)), Vector3(0, 0.8, 0), post_material)
	for row in range(4):
		_mesh(segment, _box(Vector3(0.02, 0.02, length)), Vector3(0, 0.35 + row * 0.35, 0), wire_material)


## La zona se desbloqueó: la barrera se hunde en el suelo y deja de bloquear el paso.
func open_barrier(zone_id: String) -> void:
	var ring := barriers.get(zone_id) as StaticBody3D
	if ring == null:
		return
	barriers.erase(zone_id)
	ring.collision_layer = 0
	ring.collision_mask = 0
	var sink := ring.create_tween()
	sink.tween_property(ring, "position:y", -3.0, BARRIER_SINK_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	sink.tween_callback(ring.queue_free)


func has_barrier(zone_id: String) -> bool:
	return barriers.has(zone_id)


# --- Estación ------------------------------------------------------------

func _build_station() -> void:
	station = Node3D.new()
	station.name = "RecyclingStation"
	station.position = Vector3.ZERO
	station.add_to_group("recycling_station")
	add_child(station)
	var material := _material("station", Color(0.12, 0.48, 0.35))
	_mesh(station, _cylinder(1.0, 1.15, 0.8), Vector3(0, 0.4, 0), material)
	var bin_colors: Array[Color] = [Color(0.15, 0.55, 0.78), Color(0.78, 0.68, 0.18), Color(0.18, 0.62, 0.38)]
	for i in range(bin_colors.size()):
		_mesh(station, _box(Vector3(0.48, 0.78, 0.48)), Vector3(-0.68 + float(i) * 0.68, 0.82, 0.0), _material("bin_%d" % i, bin_colors[i]))
	var ring_mesh := TorusMesh.new()
	ring_mesh.inner_radius = 1.18
	ring_mesh.outer_radius = 1.28
	_mesh(station, ring_mesh, Vector3(0, 0.82, 0), material)
	var station_label := Label3D.new()
	station_label.text = tr("RECICLAJE") + "\n[E]"
	station_label.position.y = 1.6
	station_label.font_size = 48
	station_label.modulate = Color(0.85, 1.0, 0.88)
	station.add_child(station_label)


# --- Utilidades ----------------------------------------------------------

func _material(key: String, color: Color) -> StandardMaterial3D:
	if _materials.has(key):
		return _materials[key]
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	_materials[key] = material
	return material


func _mesh(parent: Node3D, mesh: Mesh, location: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = location
	node.material_override = material
	parent.add_child(node)
	return node


func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	return mesh


func _sphere(radius: float, height: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	return mesh


func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh
