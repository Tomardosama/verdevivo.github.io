extends Node3D
class_name TRushWorldBuilder
## Construye el escenario del bioma activo a partir de data/biomes/*.json: suelo, cielo,
## vegetación (según "visuals.vegetation"), agua, rocas, flores, carteles y barreras de
## zona, estación de reciclaje. Maneja la luz día/noche y el aspecto según la restauración
## (suelo que reverdece, flores que aparecen, niebla que se disipa).
##
## Rendimiento: pasto, rocas, flores y vegetación se dibujan con MultiMeshInstance3D
## (una malla por lote, color por instancia) y materiales compartidos. La densidad de
## detalle depende de la calidad gráfica (Settings). Si data/art/models.json apunta a una
## escena que existe, se usa esa escena en vez de las primitivas.

const BARRIER_SEGMENTS: int = 22
const BARRIER_SINK_SECONDS: float = 1.6
const WATER_HEIGHT: float = 0.04
const DEEP_WALL_HEIGHT: float = 4.0
const STATION_RING_SPEED: float = 0.6

var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var station: Node3D
var planted_root: Node3D
## Barreras físicas por id de zona (troncos o alambrado) mientras la zona está cerrada.
var barriers: Dictionary = {}
var flowers: MultiMeshInstance3D
var restoration_ratio: float = 0.0
var _bark_material: StandardMaterial3D
var _planted_leaves: StandardMaterial3D
var _ground_material: StandardMaterial3D
var _grass_material: StandardMaterial3D
var _materials: Dictionary = {}
## Lotes de instancias: clave → {mesh, material, transforms, colors, shadows}.
var _batches: Dictionary = {}
var _station_ring: Node3D
var _meshes: Dictionary = {}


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
	_batches.clear()
	_populate_vegetation(rng, look_rng, vegetation)
	_populate_ground_detail(rng)
	_flush_batches(vegetation)
	_build_flowers(world_seed + 2)
	_create_zone_markers()
	_build_barriers()
	_build_station()
	planted_root = Node3D.new()
	planted_root.name = "PlantedTrees"
	add_child(planted_root)
	set_restoration(0.0)


func _process(delta: float) -> void:
	if _station_ring:
		_station_ring.rotate_y(delta * STATION_RING_SPEED)


# --- Restauración visible ------------------------------------------------

## 0 = bioma degradado (suelo seco, pasto pálido, niebla), 1 = restaurado (verde, flores).
func set_restoration(ratio: float) -> void:
	restoration_ratio = clampf(ratio, 0.0, 1.0)
	var healthy := GameData.to_color(GameData.visual_param("ground_color", []), Color(0.20, 0.32, 0.19))
	var degraded := GameData.to_color(GameData.visual_param("degraded_ground_color", []), healthy)
	if _ground_material:
		_ground_material.albedo_color = degraded.lerp(healthy, restoration_ratio)
	if _grass_material:
		var tint := GameData.to_color(GameData.visual_param("degraded_grass_tint", []), Color.WHITE)
		_grass_material.albedo_color = tint.lerp(Color.WHITE, restoration_ratio)
	if flowers and flowers.multimesh:
		flowers.multimesh.visible_instance_count = int(round(flowers.multimesh.instance_count * restoration_ratio))
	if world_environment and world_environment.environment:
		var environment := world_environment.environment
		var density := float(GameData.visual_param("fog_density", 0.0)) * (1.0 - restoration_ratio)
		environment.fog_enabled = density > 0.0005
		environment.fog_density = density


# --- Vegetación ----------------------------------------------------------

func _populate_vegetation(rng: RandomNumberGenerator, look_rng: RandomNumberGenerator, parent: Node3D) -> void:
	var style := str(GameData.visual_param("vegetation", "broadleaf"))
	var custom := GameData.model_scene("vegetation", style)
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
		var base := Transform3D(Basis(Vector3.UP, turn), location)
		if custom != null:
			var instance := custom.instantiate() as Node3D
			instance.transform = base
			parent.add_child(instance)
			continue
		match style:
			"reeds":
				_batch_reeds(base, shade, look_rng)
			"palms":
				_batch_palm(base, shade)
			"shrubs":
				_batch_shrub(base, shade, i % 4 == 0)
			_:
				_batch_tree(base, Color(0.10 + shade * 0.08, 0.27 + shade * 0.12, 0.12 + shade * 0.07))


func _batch_tree(base: Transform3D, leaves: Color) -> void:
	_add_instance("trunk", _cylinder(0.22, 0.34, 2.4), _bark_material, base * Transform3D(Basis(), Vector3(0, 1.2, 0)))
	var foliage := _vertex_material("foliage")
	_add_instance("crown", _sphere(1.35, 2.7), foliage, base * Transform3D(Basis(), Vector3(0, 3.0, 0)), leaves)
	_add_instance("crown_small", _sphere(0.95, 1.9), foliage, base * Transform3D(Basis(), Vector3(0.65, 3.25, 0.15)), leaves)


## Humedal: matas de juncos y totoras.
func _batch_reeds(base: Transform3D, shade: float, look_rng: RandomNumberGenerator) -> void:
	var stem := Color(0.36 + shade * 0.12, 0.48 + shade * 0.08, 0.22)
	var foliage := _vertex_material("foliage")
	for i in range(7):
		var height := look_rng.randf_range(1.2, 2.4)
		var offset := Vector3(look_rng.randf_range(-0.5, 0.5), height * 0.5, look_rng.randf_range(-0.5, 0.5))
		var tilt := Basis(Vector3.FORWARD, look_rng.randf_range(-0.12, 0.12)).scaled(Vector3(1.0, height, 1.0))
		_add_instance("reed", _cylinder(0.025, 0.04, 1.0), foliage, base * Transform3D(tilt, offset), stem)
		if i % 2 == 0:
			_add_instance("reed_tip", _cylinder(0.06, 0.06, 0.3), foliage, base * Transform3D(Basis(), offset + Vector3(0, height * 0.5 - 0.1, 0)), Color(0.42, 0.28, 0.14))


## Costa: palmera butiá (Butia odorata), tronco grueso y hojas arqueadas.
func _batch_palm(base: Transform3D, shade: float) -> void:
	_add_instance("palm_trunk", _cylinder(0.32, 0.4, 3.2), _material("palm_trunk", Color(0.42, 0.36, 0.28)), base * Transform3D(Basis(), Vector3(0, 1.6, 0)))
	var leaves := Color(0.42 + shade * 0.1, 0.55, 0.42)
	for i in range(8):
		var frond_basis := Basis(Vector3.UP, TAU * i / 8.0) * Basis(Vector3.RIGHT, -0.35)
		var frond := Transform3D(frond_basis, Vector3(0, 3.25, 0)) * Transform3D(Basis(), Vector3(0, 0, 0.9))
		_add_instance("palm_frond", _box(Vector3(0.28, 0.04, 2.0)), _vertex_material("foliage"), base * frond, leaves)


## Pastizal: arbustos bajos y, de vez en cuando, un espinillo de copa plana.
func _batch_shrub(base: Transform3D, shade: float, is_tree: bool) -> void:
	var leaves := Color(0.30 + shade * 0.1, 0.40 + shade * 0.08, 0.18)
	var foliage := _vertex_material("foliage")
	if is_tree:
		_add_instance("shrub_trunk", _cylinder(0.12, 0.18, 1.8), _bark_material, base * Transform3D(Basis(), Vector3(0, 0.9, 0)))
		_add_instance("shrub_flat", _sphere(1.6, 0.9), foliage, base * Transform3D(Basis(), Vector3(0, 2.0, 0)), leaves)
	else:
		_add_instance("shrub_big", _sphere(0.8, 1.0), foliage, base * Transform3D(Basis(), Vector3(0, 0.4, 0)), leaves)
		_add_instance("shrub_small", _sphere(0.6, 0.8), foliage, base * Transform3D(Basis(), Vector3(0.6, 0.35, 0.2)), leaves)


## Árbol individual (para los árboles que planta el jugador, que crecen con un tween).
func create_tree(location: Vector3, leaves: Material) -> Node3D:
	var tree := Node3D.new()
	tree.position = location
	_mesh(tree, _cylinder(0.22, 0.34, 2.4), Vector3(0, 1.2, 0), _bark_material)
	_mesh(tree, _sphere(1.35, 2.7), Vector3(0, 3.0, 0), leaves)
	_mesh(tree, _sphere(0.95, 1.9), Vector3(0.65, 3.25, 0.15), leaves)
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


func apply_quality() -> void:
	if sun:
		sun.shadow_enabled = Settings.shadows_enabled()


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
	_ground_material = StandardMaterial3D.new()
	_ground_material.roughness = 1.0
	_mesh(ground, _box(Vector3(world_size, 1, world_size)), Vector3.ZERO, _ground_material)
	var ground_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(world_size, 1, world_size)
	ground_shape.shape = box
	ground.add_child(ground_shape)


func _build_lighting() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -28, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = Settings.shadows_enabled()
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
	environment.fog_light_color = GameData.to_color(GameData.visual_param("fog_color", []), Color(0.6, 0.6, 0.6))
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
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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


func _populate_ground_detail(rng: RandomNumberGenerator) -> void:
	var density := Settings.detail_density()
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var colors: Array = GameData.visual_param("grass_colors", [])
	if colors.is_empty():
		colors = [[0.24, 0.39, 0.18]]
	_grass_material = _vertex_material("grass")
	var blade_mesh := _box(Vector3(0.035, 1.0, 0.045))
	for i in range(int(GameData.world_param("grass_tufts", 360) * density)):
		var center := Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var blade_count := rng.randi_range(3, 5)
		var skip := GameData.is_deep_water(center.x, center.z)
		for blade in range(blade_count):
			var height := rng.randf_range(0.18, 0.42)
			var offset := Vector3(rng.randf_range(-0.12, 0.12), height * 0.5, rng.randf_range(-0.12, 0.12))
			var tilt := Basis(Vector3.FORWARD, rng.randf_range(-0.35, 0.35)).scaled(Vector3(1.0, height, 1.0))
			var color := GameData.to_color(colors[rng.randi_range(0, colors.size() - 1)])
			if not skip:
				_add_instance("grass", blade_mesh, _grass_material, Transform3D(tilt, center + offset), color, false)
	var rock_material := _material("rock", GameData.to_color(GameData.visual_param("rock_color", []), Color(0.34, 0.36, 0.32)))
	var rock_extent := half_extent - 1.0
	var rock_mesh := _sphere(1.0, 2.0)
	for i in range(int(GameData.world_param("rocks", 95) * density)):
		var radius := rng.randf_range(0.22, 0.72)
		var height_ratio := rng.randf_range(0.75, 1.35) * 0.5
		var location := Vector3(rng.randf_range(-rock_extent, rock_extent), radius * 0.34, rng.randf_range(-rock_extent, rock_extent))
		var stretch := Vector3(rng.randf_range(0.8, 1.6), rng.randf_range(0.55, 0.9), rng.randf_range(0.8, 1.5))
		var rock_basis := Basis.from_euler(Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(0, TAU), rng.randf_range(-0.2, 0.2)))
		rock_basis = rock_basis.scaled(Vector3(radius * stretch.x, radius * height_ratio * 2.0 * stretch.y, radius * stretch.z))
		if not GameData.is_deep_water(location.x, location.z):
			_add_instance("rock", rock_mesh, rock_material, Transform3D(rock_basis, location))


## Flores que aparecen de a poco a medida que se restaura el bioma.
func _build_flowers(flower_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = flower_seed
	var colors: Array = GameData.visual_param("flower_colors", [])
	var count := int(float(GameData.visual_param("flower_count", 0)) * Settings.detail_density())
	if count <= 0 or colors.is_empty():
		return
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = _sphere(0.09, 0.12)
	multimesh.instance_count = count
	for i in range(count):
		var location := Vector3(rng.randf_range(-half_extent, half_extent), 0.08, rng.randf_range(-half_extent, half_extent))
		if GameData.water_area_index(location.x, location.z) >= 0:
			location.y = -1.0
		multimesh.set_instance_transform(i, Transform3D(Basis(), location))
		multimesh.set_instance_color(i, GameData.to_color(colors[rng.randi_range(0, colors.size() - 1)]))
	flowers = MultiMeshInstance3D.new()
	flowers.name = "Flowers"
	flowers.multimesh = multimesh
	flowers.material_override = _vertex_material("flowers")
	flowers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flowers)


# --- Lotes MultiMesh -----------------------------------------------------

func _add_instance(key: String, mesh: Mesh, material: Material, transform_value: Transform3D, color: Color = Color.WHITE, shadows: bool = true) -> void:
	if not _batches.has(key):
		_batches[key] = {"mesh": mesh, "material": material, "transforms": [], "colors": [], "shadows": shadows}
	var batch: Dictionary = _batches[key]
	(batch["transforms"] as Array).append(transform_value)
	(batch["colors"] as Array).append(color)


func _flush_batches(parent: Node3D) -> void:
	for key: String in _batches:
		var batch: Dictionary = _batches[key]
		var transforms: Array = batch["transforms"]
		var colors: Array = batch["colors"]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.mesh = batch["mesh"]
		multimesh.instance_count = transforms.size()
		for i in range(transforms.size()):
			multimesh.set_instance_transform(i, transforms[i])
			multimesh.set_instance_color(i, colors[i])
		var node := MultiMeshInstance3D.new()
		node.name = "Batch_" + key
		node.multimesh = multimesh
		node.material_override = batch["material"]
		if not bool(batch["shadows"]):
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
	_batches.clear()


## Cuántas instancias dibuja cada lote (lo usan los tests y el perfilado).
func batch_counts() -> Dictionary:
	var counts := {}
	for node in find_children("Batch_*", "MultiMeshInstance3D", true, false):
		counts[str(node.name).trim_prefix("Batch_")] = (node as MultiMeshInstance3D).multimesh.instance_count
	return counts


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


## Troncos apilados (tronquera) para la segunda zona.
func _build_log_segment(segment: Node3D, length: float) -> void:
	var log_material := _material("log", Color(0.36, 0.24, 0.14))
	var log_mesh := _cylinder(0.22, 0.22, length + 0.2)
	for row in range(3):
		var trunk := _mesh(segment, log_mesh, Vector3(0, 0.25 + row * 0.42, 0), log_material)
		trunk.rotation.x = PI * 0.5


## Postes y alambre de púa para la tercera zona.
func _build_wire_segment(segment: Node3D, length: float) -> void:
	var post_material := _material("fence_post", Color(0.40, 0.30, 0.20))
	var wire_material := _material("wire", Color(0.55, 0.55, 0.58))
	_mesh(segment, _box(Vector3(0.14, 1.6, 0.14)), Vector3(0, 0.8, 0), post_material)
	var wire_mesh := _box(Vector3(0.02, 0.02, length))
	for row in range(4):
		_mesh(segment, wire_mesh, Vector3(0, 0.35 + row * 0.35, 0), wire_material)


## La zona se desbloqueó: la barrera se hunde en el suelo y deja de bloquear el paso.
func open_barrier(zone_id: String) -> void:
	var ring := barriers.get(zone_id) as StaticBody3D
	if ring == null:
		return
	barriers.erase(zone_id)
	ring.collision_layer = 0
	ring.collision_mask = 0
	TRushFX.burst(self, ring.position + Vector3(0, 1.0, 0), Color(0.75, 0.6, 0.35), 40, 3.0)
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
	var custom := GameData.model_scene("props", "station")
	if custom != null:
		station.add_child(custom.instantiate())
	else:
		var material := _material("station", Color(0.12, 0.48, 0.35))
		_mesh(station, _cylinder(1.0, 1.15, 0.8), Vector3(0, 0.4, 0), material)
		var bin_colors: Array[Color] = [Color(0.15, 0.55, 0.78), Color(0.78, 0.68, 0.18), Color(0.18, 0.62, 0.38)]
		for i in range(bin_colors.size()):
			_mesh(station, _box(Vector3(0.48, 0.78, 0.48)), Vector3(-0.68 + float(i) * 0.68, 0.82, 0.0), _material("bin_%d" % i, bin_colors[i]))
		_station_ring = Node3D.new()
		station.add_child(_station_ring)
		var ring_mesh := TorusMesh.new()
		ring_mesh.inner_radius = 1.18
		ring_mesh.outer_radius = 1.28
		_mesh(_station_ring, ring_mesh, Vector3(0, 0.82, 0), material)
		for i in range(3):
			var angle := TAU * i / 3.0
			_mesh(_station_ring, _sphere(0.07, 0.14), Vector3(cos(angle) * 1.23, 0.82, sin(angle) * 1.23), _glow_material("station_light", Color(0.5, 1.0, 0.6)))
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


## Material que toma el color de cada instancia del MultiMesh.
func _vertex_material(key: String) -> StandardMaterial3D:
	var material := _material("vertex_" + key, Color.WHITE)
	material.vertex_color_use_as_albedo = true
	return material


func _glow_material(key: String, color: Color) -> StandardMaterial3D:
	var material := _material("glow_" + key, color)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.5
	return material


func _mesh(parent: Node3D, mesh: Mesh, location: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.position = location
	node.material_override = material
	parent.add_child(node)
	return node


## Las mallas primitivas también se comparten (misma forma → mismo recurso).
func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var key := "cyl_%s_%s_%s" % [top, bottom, height]
	if not _meshes.has(key):
		var mesh := CylinderMesh.new()
		mesh.top_radius = top
		mesh.bottom_radius = bottom
		mesh.height = height
		_meshes[key] = mesh
	return _meshes[key]


func _sphere(radius: float, height: float) -> SphereMesh:
	var key := "sph_%s_%s" % [radius, height]
	if not _meshes.has(key):
		var mesh := SphereMesh.new()
		mesh.radius = radius
		mesh.height = height
		_meshes[key] = mesh
	return _meshes[key]


func _box(size: Vector3) -> BoxMesh:
	var key := "box_%s" % size
	if not _meshes.has(key):
		var mesh := BoxMesh.new()
		mesh.size = size
		_meshes[key] = mesh
	return _meshes[key]
