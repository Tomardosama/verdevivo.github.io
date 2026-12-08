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
const BARRIER_STEP: float = 3.0
const BARRIER_WALL_HEIGHT: float = 30.0
const WATER_HEIGHT: float = 0.04
## Paredes invisibles del mar y del borde: más altas que cualquier salto (doble salto incluido).
const DEEP_WALL_HEIGHT: float = 30.0
const STATION_RING_SPEED: float = 0.6
const GRASS_SHADER := preload("res://shaders/grass.gdshader")
## Borde del mundo: muro invisible un poco más allá del suelo jugable.
const EDGE_WALL_HEIGHT: float = 30.0
const EDGE_WALL_THICKNESS: float = 4.0
## Franja de árboles que cierra el mapa (metros desde el borde hacia afuera).
const TREELINE_DEPTH: float = 24.0
## Rocas: alto máximo del montículo de colisión (se suben caminando, no frenan).
const ROCK_STEP_HEIGHT: float = 0.32
const COMPOST_BIN_POSITION := Vector3(-4.6, 0.0, -1.6)
## Niebla mínima que siempre queda (perspectiva aérea para cerros y montañas).
const HAZE_DENSITY: float = 0.0016

var sun: DirectionalLight3D
var world_environment: WorldEnvironment
var _sky_material: ProceduralSkyMaterial
var _day_sky_top := Color.WHITE
var _day_sky_horizon := Color.WHITE
var _day_fog := Color.WHITE
var station: Node3D
var planted_root: Node3D
## Barreras físicas por id de zona (troncos o alambrado) mientras la zona está cerrada.
var barriers: Dictionary = {}
var flowers: MultiMeshInstance3D
## Tallos de las flores (mismo orden que `flowers`, aparecen juntos).
var flower_stems: MultiMeshInstance3D
var restoration_ratio: float = 0.0
var _bark_material: StandardMaterial3D
var _ground_material: StandardMaterial3D
var _grass_material: ShaderMaterial
var _materials: Dictionary = {}
## Lotes de instancias: clave → {mesh, material, transforms, colors, shadows}.
var _batches: Dictionary = {}
var _station_ring: Node3D
var _meshes: Dictionary = {}
## Cuerpo estático con los troncos (bloquean) y las rocas (montículos que se pisan).
var obstacles: StaticBody3D
## Compostera junto a la estación: el montón crece con el material y el cartel lo explica.
var compost_bin: Node3D
var _compost_pile: MeshInstance3D
var _compost_label: Label3D
var _compost_lid: MeshInstance3D


func build() -> void:
	_bark_material = _material("bark", Color(0.28, 0.16, 0.09))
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
	obstacles = StaticBody3D.new()
	obstacles.name = "Obstacles"
	add_child(obstacles)
	_populate_vegetation(rng, look_rng, vegetation)
	_populate_ground_detail(rng)
	_populate_treeline(look_rng)
	_flush_batches(vegetation)
	_build_horizon(world_seed + 3)
	_build_edge_walls()
	_build_flowers(world_seed + 2)
	_create_zone_markers()
	_build_barriers()
	_build_station()
	_build_compost_bin()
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
		_grass_material.set_shader_parameter("tint", tint.lerp(Color.WHITE, restoration_ratio))
	if flowers and flowers.multimesh:
		flowers.multimesh.visible_instance_count = int(round(flowers.multimesh.instance_count * restoration_ratio))
		if flower_stems and flower_stems.multimesh:
			flower_stems.multimesh.visible_instance_count = flowers.multimesh.visible_instance_count
	if world_environment and world_environment.environment:
		var environment := world_environment.environment
		var density := HAZE_DENSITY + float(GameData.visual_param("fog_density", 0.0)) * (1.0 - restoration_ratio)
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
				_add_trunk_collider(location, 0.4, 3.4)
			"shrubs":
				_batch_shrub(base, shade, i % 4 == 0)
				if i % 4 == 0:
					_add_trunk_collider(location, 0.2, 1.9)
			_:
				_batch_tree(base, Color(0.10 + shade * 0.08, 0.27 + shade * 0.12, 0.12 + shade * 0.07))
				_add_trunk_collider(location, 0.38, 3.0)


## Árbol de copa redondeada: tronco con base ensanchada, dos ramas y una copa de
## varios volúmenes con tonos distintos (más luz arriba, más sombra abajo).
func _batch_tree(base: Transform3D, leaves: Color) -> void:
	_add_instance("trunk", _cylinder(0.2, 0.36, 2.6), _bark_material, base * Transform3D(Basis(), Vector3(0, 1.3, 0)))
	_add_instance("trunk_flare", _cylinder(0.36, 0.5, 0.35), _bark_material, base * Transform3D(Basis(), Vector3(0, 0.17, 0)))
	_add_instance("branch", _cylinder(0.07, 0.11, 1.2), _bark_material, base * Transform3D(Basis(Vector3.FORWARD, -0.7), Vector3(0.35, 2.4, 0)))
	_add_instance("branch", _cylinder(0.07, 0.11, 1.2), _bark_material, base * Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0, 2.3, 0.35)))
	var foliage := _vertex_material("foliage")
	_add_instance("crown", _sphere(1.35, 2.5), foliage, base * Transform3D(Basis(), Vector3(0, 3.2, 0)), leaves)
	_add_instance("crown_small", _sphere(0.95, 1.8), foliage, base * Transform3D(Basis(), Vector3(0.8, 3.0, 0.2)), leaves.darkened(0.12))
	_add_instance("crown_small", _sphere(0.95, 1.8), foliage, base * Transform3D(Basis(), Vector3(-0.7, 3.1, -0.35)), leaves.darkened(0.08))
	_add_instance("crown_top", _sphere(0.8, 1.4), foliage, base * Transform3D(Basis(), Vector3(0.1, 4.1, 0.1)), leaves.lightened(0.12))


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


## Tronco que bloquea el paso (cilindro desde el suelo).
func _add_trunk_collider(location: Vector3, radius: float, height: float) -> void:
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = radius
	cylinder.height = height
	shape.shape = cylinder
	shape.position = Vector3(location.x, height * 0.5, location.z)
	obstacles.add_child(shape)


## Roca: un montículo bajo y de pendiente suave con la huella de la roca. La cápsula del
## jugador se sube por encima (camina un poco más alto) en vez de chocar.
func _add_rock_collider(rock: Transform3D) -> void:
	var extent_x := rock.basis.x.length()
	var extent_z := rock.basis.z.length()
	var height := clampf(rock.origin.y + rock.basis.y.length(), 0.05, ROCK_STEP_HEIGHT)
	var flat := Basis(rock.basis.x.normalized(), Vector3.UP, rock.basis.z.normalized())
	var points := PackedVector3Array()
	for i in range(10):
		var angle := TAU * float(i) / 10.0
		var edge := Vector3(cos(angle) * extent_x * 1.25, 0.0, sin(angle) * extent_z * 1.25)
		points.append(flat * edge + Vector3(0, -0.05, 0))
		points.append(flat * (edge * 0.3) + Vector3(0, height, 0))
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var shape := CollisionShape3D.new()
	shape.shape = hull
	shape.position = Vector3(rock.origin.x, 0.0, rock.origin.z)
	obstacles.add_child(shape)


## Árbol individual con la forma del árbol nativo del bioma (para los que planta el
## jugador, que crecen con un tween). `style` es "visuals.vegetation": broadleaf (bosque),
## palms (butiá), shrubs (espinillo) o reeds (en el bañado se planta un ceibo).
func create_tree(location: Vector3, style: String = "") -> Node3D:
	var tree := Node3D.new()
	tree.position = location
	if style.is_empty():
		style = str(GameData.visual_param("vegetation", "broadleaf"))
	var custom: PackedScene = null if style == "reeds" else GameData.model_scene("vegetation", style)
	if custom != null:
		tree.add_child(custom.instantiate())
		return tree
	match style:
		"palms":
			_mesh(tree, _cylinder(0.32, 0.4, 3.2), Vector3(0, 1.6, 0), _material("palm_trunk", Color(0.42, 0.36, 0.28)))
			var fronds := _material("planted_palm", Color(0.47, 0.55, 0.42))
			for i in range(8):
				var frond_basis := Basis(Vector3.UP, TAU * i / 8.0) * Basis(Vector3.RIGHT, -0.35)
				var frond := _mesh(tree, _box(Vector3(0.28, 0.04, 2.0)), Vector3.ZERO, fronds)
				frond.transform = Transform3D(frond_basis, Vector3(0, 3.25, 0)) * Transform3D(Basis(), Vector3(0, 0, 0.9))
		"shrubs":
			_mesh(tree, _cylinder(0.12, 0.18, 1.8), Vector3(0, 0.9, 0), _bark_material)
			_mesh(tree, _sphere(1.6, 0.9), Vector3(0, 2.0, 0), _material("planted_espinillo", Color(0.35, 0.44, 0.18)))
		_:
			var leaves := Color(0.14, 0.33, 0.15) if style != "reeds" else Color(0.2, 0.42, 0.18)
			_broadleaf(tree, leaves)
			if style == "reeds":
				# Ceibo: la flor nacional, roja, salpicando la copa.
				var flower := _material("ceibo_flower", Color(0.86, 0.1, 0.12))
				for i in range(9):
					var angle := TAU * i / 9.0
					var spot := Vector3(cos(angle) * 1.15, 3.2 + sin(angle * 3.0) * 0.45, sin(angle) * 1.15)
					_mesh(tree, _sphere(0.16, 0.32), spot, flower)
	return tree


## Misma forma que `_batch_tree` (bosque), pero con nodos propios para poder crecer.
func _broadleaf(tree: Node3D, leaves: Color) -> void:
	_mesh(tree, _cylinder(0.2, 0.36, 2.6), Vector3(0, 1.3, 0), _bark_material)
	_mesh(tree, _cylinder(0.36, 0.5, 0.35), Vector3(0, 0.17, 0), _bark_material)
	_mesh(tree, _cylinder(0.07, 0.11, 1.2), Vector3.ZERO, _bark_material).transform = Transform3D(Basis(Vector3.FORWARD, -0.7), Vector3(0.35, 2.4, 0))
	_mesh(tree, _cylinder(0.07, 0.11, 1.2), Vector3.ZERO, _bark_material).transform = Transform3D(Basis(Vector3.RIGHT, 0.7), Vector3(0, 2.3, 0.35))
	var key := "planted_leaves_%s" % leaves.to_html(false)
	_mesh(tree, _sphere(1.35, 2.5), Vector3(0, 3.2, 0), _material(key, leaves))
	_mesh(tree, _sphere(0.95, 1.8), Vector3(0.8, 3.0, 0.2), _material(key + "_d1", leaves.darkened(0.12)))
	_mesh(tree, _sphere(0.95, 1.8), Vector3(-0.7, 3.1, -0.35), _material(key + "_d2", leaves.darkened(0.08)))
	_mesh(tree, _sphere(0.8, 1.4), Vector3(0.1, 4.1, 0.1), _material(key + "_l", leaves.lightened(0.12)))


## Árbol nativo plantado por el jugador. Si `grow_seconds` > 0 crece desde un brote.
func add_planted_tree(location: Vector2, grow_seconds: float) -> Node3D:
	var style := str(GameData.visual_param("vegetation", "broadleaf"))
	var tree := create_tree(Vector3(location.x, 0.0, location.y), style)
	tree.add_to_group("planted_tree")
	tree.set_meta("style", style)
	var trunk := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cylinder := CylinderShape3D.new()
	cylinder.radius = 0.38 if style == "palms" else (0.2 if style == "shrubs" else 0.3)
	cylinder.height = 3.4 if style == "palms" else (1.9 if style == "shrubs" else 2.6)
	shape.shape = cylinder
	shape.position.y = cylinder.height * 0.5
	trunk.add_child(shape)
	tree.add_child(trunk)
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
	var night := night_amount(is_day, phase_ratio)
	var day_energy := lerpf(1.1, 0.65, phase_ratio) if is_day else 0.65
	sun.light_energy = lerpf(day_energy, float(GameData.balance("lighting.night_sun_energy", 0.04)), night)
	sun.light_color = Color.WHITE.lerp(GameData.to_color(GameData.balance("lighting.moon_color", []), Color(0.6, 0.7, 1.0)), night)
	sun.rotation_degrees.x = lerpf(-48.0, -8.0, phase_ratio) if is_day else -20.0
	if world_environment and world_environment.environment:
		var environment := world_environment.environment
		environment.ambient_light_energy = lerpf(0.65, float(GameData.balance("lighting.night_ambient_energy", 0.06)), night)
		environment.fog_light_color = _day_fog.lerp(GameData.to_color(GameData.balance("lighting.night_fog", []), Color(0.03, 0.035, 0.06)), night)
	if _sky_material:
		_sky_material.sky_top_color = _day_sky_top.lerp(GameData.to_color(GameData.balance("lighting.night_sky_top", []), Color(0.01, 0.015, 0.045)), night)
		var horizon := _day_sky_horizon.lerp(GameData.to_color(GameData.balance("lighting.night_sky_horizon", []), Color(0.035, 0.045, 0.085)), night)
		_sky_material.sky_horizon_color = horizon
		_sky_material.ground_horizon_color = horizon
		_sky_material.ground_bottom_color = horizon.darkened(0.4)


## 0 = pleno día, 1 = plena noche; al final del día anochece y al final de la noche amanece.
static func night_amount(is_day: bool, phase_ratio: float) -> float:
	if is_day:
		var dusk := clampf(float(GameData.balance("lighting.dusk_fraction", 0.12)), 0.01, 1.0)
		return smoothstep(1.0 - dusk, 1.0, phase_ratio)
	var dawn := clampf(float(GameData.balance("lighting.dawn_fraction", 0.1)), 0.01, 1.0)
	return 1.0 - smoothstep(1.0 - dawn, 1.0, phase_ratio)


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
	_ground_material.albedo_texture = _ground_texture()
	_ground_material.uv1_triplanar = true
	_ground_material.uv1_world_triplanar = true
	_ground_material.uv1_scale = Vector3.ONE * 0.07
	_mesh(ground, _box(Vector3(world_size, 1, world_size)), Vector3.ZERO, _ground_material)
	# Suelo que sigue más allá del mapa hasta el horizonte (sin colisión).
	var skirt := PlaneMesh.new()
	skirt.size = Vector2.ONE * 900.0
	var outside := _mesh(self, skirt, Vector3(0, -0.06, 0), _ground_material)
	outside.name = "GroundSkirt"
	outside.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	_sky_material = sky_material
	_day_sky_top = sky_material.sky_top_color
	_day_sky_horizon = sky_material.sky_horizon_color
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = GameData.to_color(GameData.visual_param("ambient", []), Color(0.55, 0.62, 0.52))
	environment.ambient_light_energy = 0.65
	environment.fog_light_color = GameData.to_color(GameData.visual_param("fog_color", []), Color(0.6, 0.6, 0.6))
	environment.fog_sky_affect = 0.2
	_day_fog = environment.fog_light_color
	world_environment.environment = environment
	add_child(world_environment)


## Planos de agua; el agua profunda (mar) además lleva un muro invisible.
func _build_water() -> void:
	var areas := GameData.water_areas()
	for index in range(areas.size()):
		var area := areas[index]
		var rect := GameData.water_rect(area)
		var water := MeshInstance3D.new()
		water.name = "Water_" + str(area.get("id", ""))
		water.mesh = _water_mesh(GameData.water_polygon(index))
		water.position = Vector3(0.0, WATER_HEIGHT, 0.0)
		var material := StandardMaterial3D.new()
		material.albedo_color = GameData.to_color(area.get("color", []), Color(0.2, 0.4, 0.5, 0.85))
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.metallic = 0.3
		material.roughness = 0.15
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		water.material_override = material
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(water)
		if bool(area.get("deep", false)):
			# El muro empieza donde la ola más alta: se puede pisar la orilla mojada.
			var toward := rect.get_center().normalized()
			var wall_rect := rect.grow_individual(
				-GameData.SHORE_WAVE if toward.x > 0.9 else 0.0, -GameData.SHORE_WAVE if toward.y > 0.9 else 0.0,
				-GameData.SHORE_WAVE if toward.x < -0.9 else 0.0, -GameData.SHORE_WAVE if toward.y < -0.9 else 0.0)
			var wall := StaticBody3D.new()
			wall.name = "DeepWater_" + str(area.get("id", ""))
			wall.position = Vector3(wall_rect.get_center().x, DEEP_WALL_HEIGHT * 0.5, wall_rect.get_center().y)
			var shape := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(wall_rect.size.x, DEEP_WALL_HEIGHT, wall_rect.size.y)
			shape.shape = box
			wall.add_child(shape)
			add_child(wall)


## Malla plana con el contorno curvo del agua (en coordenadas del mundo).
func _water_mesh(polygon: PackedVector2Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var indices := Geometry2D.triangulate_polygon(polygon)
	if indices.is_empty():
		return mesh
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	for point in polygon:
		vertices.append(Vector3(point.x, 0.0, point.y))
		normals.append(Vector3.UP)
		uvs.append(point * 0.1)
	# Cara frontal hacia arriba: el contorno es antihorario en XZ, que visto desde +Y
	# queda horario, como Godot espera para la cara de adelante.
	var front := indices
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = front
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _populate_ground_detail(rng: RandomNumberGenerator) -> void:
	var density := Settings.detail_density()
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var colors: Array = GameData.visual_param("grass_colors", [])
	if colors.is_empty():
		colors = [[0.24, 0.39, 0.18]]
	_grass_material = ShaderMaterial.new()
	_grass_material.shader = GRASS_SHADER
	var blade_mesh := PrismMesh.new()
	blade_mesh.size = Vector3(0.07, 1.0, 0.02)
	for i in range(int(GameData.world_param("grass_tufts", 360) * density)):
		var center := Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var blade_count := rng.randi_range(4, 7)
		var skip := GameData.is_deep_water(center.x, center.z)
		for blade in range(blade_count):
			var height := rng.randf_range(0.22, 0.55)
			var offset := Vector3(rng.randf_range(-0.16, 0.16), height * 0.5, rng.randf_range(-0.16, 0.16))
			var tilt := (Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis(Vector3.FORWARD, rng.randf_range(-0.3, 0.3))).scaled(Vector3(1.0, height, 1.0))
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
			_add_rock_collider(Transform3D(rock_basis, location))


## Textura de manchas para el suelo (ruido generado: no hace falta un archivo de imagen).
## Es casi blanca: el color lo pone albedo_color, que cambia con la restauración.
func _ground_texture() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.012
	noise.fractal_octaves = 5
	noise.seed = int(GameData.world_param("seed", 74129))
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.68, 0.66, 0.6))
	ramp.set_color(1, Color(1.0, 1.0, 0.96))
	ramp.add_point(0.55, Color(0.9, 0.93, 0.86))
	var texture := NoiseTexture2D.new()
	texture.width = 512
	texture.height = 512
	texture.seamless = true
	texture.noise = noise
	texture.color_ramp = ramp
	texture.generate_mipmaps = true
	return texture


## Franja espesa de vegetación justo afuera del mapa: cierra el mundo en vez de un borde vacío.
func _populate_treeline(look_rng: RandomNumberGenerator) -> void:
	var style := str(GameData.visual_param("vegetation", "broadleaf"))
	var inner := GameData.map_half_size() + 1.5
	var outer := inner + TREELINE_DEPTH
	var count := int(float(GameData.world_param("treeline_count", 320)) * maxf(0.5, Settings.detail_density()))
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 6:
		attempts += 1
		var location := Vector3(look_rng.randf_range(-outer, outer), 0.0, look_rng.randf_range(-outer, outer))
		if maxf(absf(location.x), absf(location.z)) < inner or GameData.water_area_index(location.x, location.z) >= 0:
			continue
		placed += 1
		var shade := look_rng.randf()
		var size := look_rng.randf_range(1.1, 1.9)
		var base := Transform3D(Basis(Vector3.UP, look_rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size), location)
		match style:
			"reeds":
				if placed % 3 == 0:
					_batch_tree(base, Color(0.14 + shade * 0.06, 0.3 + shade * 0.1, 0.14))
				else:
					_batch_reeds(base, shade, look_rng)
			"palms":
				if placed % 2 == 0:
					_batch_palm(base, shade)
				else:
					_batch_shrub(base, shade, false)
			"shrubs":
				_batch_shrub(base, shade, placed % 3 == 0)
			_:
				_batch_tree(base, Color(0.08 + shade * 0.08, 0.22 + shade * 0.12, 0.1 + shade * 0.06))


## Cerros alrededor y montañas lejanas (más claras, como vistas a través del aire).
## Donde el bioma tiene agua profunda (el mar) el horizonte queda abierto y el agua sigue.
func _build_horizon(horizon_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = horizon_seed
	var horizon := Node3D.new()
	horizon.name = "Horizon"
	add_child(horizon)
	var healthy := GameData.to_color(GameData.visual_param("ground_color", []), Color(0.2, 0.32, 0.19))
	var hill_color := GameData.to_color(GameData.visual_param("hill_color", []), healthy.darkened(0.2))
	var sky_horizon := GameData.to_color(GameData.visual_param("sky_horizon", []), Color(0.65, 0.73, 0.68))
	var mountain_color := GameData.to_color(GameData.visual_param("mountain_color", []), hill_color.lerp(sky_horizon, 0.5))
	var hill_mesh := _sphere(1.0, 2.0)
	var hills := MultiMesh.new()
	hills.transform_format = MultiMesh.TRANSFORM_3D
	hills.use_colors = true
	hills.mesh = hill_mesh
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	# Anillo de cerros (lomadas) y, detrás, montañas.
	for ring: Dictionary in [
		{"count": 34, "distance": [95.0, 150.0], "radius": [22.0, 42.0], "height": [10.0, 26.0], "color": hill_color, "mix": 0.12},
		{"count": 22, "distance": [230.0, 320.0], "radius": [45.0, 80.0], "height": [45.0, 95.0], "color": mountain_color, "mix": 0.2},
	]:
		var distance_range: Array = ring["distance"]
		var radius_range: Array = ring["radius"]
		var height_range: Array = ring["height"]
		for i in range(int(ring["count"])):
			var angle := TAU * (float(i) + rng.randf_range(-0.35, 0.35)) / float(ring["count"])
			var distance := rng.randf_range(float(distance_range[0]), float(distance_range[1]))
			var location := Vector3(cos(angle) * distance, 0.0, sin(angle) * distance)
			if _faces_open_sea(location):
				continue
			var radius := rng.randf_range(float(radius_range[0]), float(radius_range[1]))
			var height := rng.randf_range(float(height_range[0]), float(height_range[1]))
			location.y = -height * 0.25
			var hill_basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(radius, height, radius * rng.randf_range(0.7, 1.2)))
			transforms.append(Transform3D(hill_basis, location))
			var ring_color: Color = ring["color"]
			var color := ring_color.lightened(rng.randf_range(-0.08, 0.08))
			colors.append(color.lerp(sky_horizon, float(ring["mix"])))
	hills.instance_count = transforms.size()
	for i in range(transforms.size()):
		hills.set_instance_transform(i, transforms[i])
		hills.set_instance_color(i, colors[i])
	var node := MultiMeshInstance3D.new()
	node.name = "Hills"
	node.multimesh = hills
	# Sin niebla: la perspectiva aérea ya va en el color (más lejos, más parecido al cielo).
	var hills_material := _vertex_material("hills")
	if "disable_fog" in hills_material:
		hills_material.set("disable_fog", true)
	node.material_override = hills_material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	horizon.add_child(node)
	_extend_deep_water(horizon)


## ¿El punto está del lado del mar (agua profunda que llega al borde del mapa)?
func _faces_open_sea(location: Vector3) -> bool:
	for area in GameData.water_areas():
		if not bool(area.get("deep", false)):
			continue
		var center := GameData.water_rect(area).get_center()
		if center.length() < 1.0:
			continue
		var toward_sea := center.normalized()
		if Vector2(location.x, location.z).normalized().dot(toward_sea) > 0.35:
			return true
	return false


## El mar sigue hasta el horizonte (sin colisión; el muro del agua profunda ya está).
func _extend_deep_water(parent: Node3D) -> void:
	for area in GameData.water_areas():
		if not bool(area.get("deep", false)):
			continue
		var rect := GameData.water_rect(area)
		var center := rect.get_center()
		if center.length() < 1.0:
			continue
		var sea := PlaneMesh.new()
		sea.size = Vector2(900.0, 900.0)
		var offset := center.normalized() * 450.0
		var water := _mesh(parent, sea, Vector3(center.x + offset.x * 0.98, WATER_HEIGHT - 0.01, center.y + offset.y * 0.98), _material("open_sea", GameData.to_color(area.get("color", []), Color(0.2, 0.4, 0.5)).darkened(0.1)))
		water.name = "OpenSea_" + str(area.get("id", ""))
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Muros invisibles en el borde del suelo: no se puede caer del mundo.
func _build_edge_walls() -> void:
	var half := GameData.map_half_size()
	var walls := StaticBody3D.new()
	walls.name = "EdgeWalls"
	add_child(walls)
	for side: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		var along_x := absf(side.z) > 0.5
		var length := half * 2.0 + EDGE_WALL_THICKNESS * 2.0
		box.size = Vector3(length if along_x else EDGE_WALL_THICKNESS, EDGE_WALL_HEIGHT, EDGE_WALL_THICKNESS if along_x else length)
		shape.shape = box
		shape.position = side * (half + EDGE_WALL_THICKNESS * 0.5) + Vector3(0, EDGE_WALL_HEIGHT * 0.5 - 1.0, 0)
		walls.add_child(shape)


## Flores que aparecen de a poco a medida que se restaura el bioma: tallo verde y una
## corola de cinco pétalos abierta hacia arriba (antes eran esferitas y se confundían
## con basura).
func _build_flowers(flower_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = flower_seed
	var colors: Array = GameData.visual_param("flower_colors", [])
	var count := int(float(GameData.visual_param("flower_count", 0)) * Settings.detail_density())
	if count <= 0 or colors.is_empty():
		return
	var half_extent := float(GameData.world_param("detail_half_extent", 57.0))
	var blossoms := MultiMesh.new()
	blossoms.transform_format = MultiMesh.TRANSFORM_3D
	blossoms.use_colors = true
	blossoms.mesh = _flower_mesh()
	blossoms.instance_count = count
	var stems := MultiMesh.new()
	stems.transform_format = MultiMesh.TRANSFORM_3D
	stems.mesh = _cylinder(0.008, 0.012, 1.0)
	stems.instance_count = count
	for i in range(count):
		var location := Vector3(rng.randf_range(-half_extent, half_extent), 0.0, rng.randf_range(-half_extent, half_extent))
		var height := rng.randf_range(0.18, 0.34)
		var size := rng.randf_range(1.5, 2.2)
		if GameData.water_area_index(location.x, location.z) >= 0:
			location.y = -2.0
		var lean := Basis(Vector3.UP, rng.randf_range(0.0, TAU)) * Basis(Vector3.RIGHT, rng.randf_range(-0.2, 0.2))
		blossoms.set_instance_transform(i, Transform3D(lean.scaled(Vector3.ONE * size), location + lean * Vector3(0, height, 0)))
		blossoms.set_instance_color(i, GameData.to_color(colors[rng.randi_range(0, colors.size() - 1)]))
		stems.set_instance_transform(i, Transform3D(lean.scaled(Vector3(1.0, height, 1.0)), location + lean * Vector3(0, height * 0.5, 0)))
	flowers = MultiMeshInstance3D.new()
	flowers.name = "Flowers"
	flowers.multimesh = blossoms
	var petal_material := _vertex_material("flowers")
	petal_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	flowers.material_override = petal_material
	flowers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flowers)
	flower_stems = MultiMeshInstance3D.new()
	flower_stems.name = "FlowerStems"
	flower_stems.multimesh = stems
	flower_stems.material_override = _material("flower_stem", Color(0.24, 0.42, 0.18))
	flower_stems.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(flower_stems)


## Corola: cinco pétalos en copa alrededor de un centro amarillo (el color de cada flor
## multiplica a los pétalos; el centro queda dorado porque su color de vértice es oscuro
## y cálido).
func _flower_mesh() -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var petals := 5
	for i in range(petals):
		var angle := TAU * float(i) / float(petals)
		var side := TAU * 0.5 / float(petals)
		var base_left := Vector3(cos(angle - side * 0.5), 0.0, sin(angle - side * 0.5)) * 0.015
		var base_right := Vector3(cos(angle + side * 0.5), 0.0, sin(angle + side * 0.5)) * 0.015
		var mid_left := Vector3(cos(angle - side * 0.9), 0.35, sin(angle - side * 0.9)) * Vector3(0.05, 0.05, 0.05) + Vector3(0, 0.008, 0)
		var mid_right := Vector3(cos(angle + side * 0.9), 0.35, sin(angle + side * 0.9)) * Vector3(0.05, 0.05, 0.05) + Vector3(0, 0.008, 0)
		var tip := Vector3(cos(angle), 0.0, sin(angle)) * 0.085 + Vector3(0, 0.03, 0)
		for vertex in [base_left, mid_left, tip, base_left, tip, base_right, base_right, tip, mid_right]:
			tool.set_color(Color.WHITE)
			tool.set_normal(Vector3.UP)
			tool.add_vertex(vertex)
	# Centro de la flor.
	var center_color := Color(1.0, 0.78, 0.2)
	for i in range(6):
		var a := TAU * float(i) / 6.0
		var b := TAU * float(i + 1) / 6.0
		for vertex in [Vector3(0, 0.022, 0), Vector3(cos(a), 0.0, sin(a)) * 0.022 + Vector3(0, 0.012, 0), Vector3(cos(b), 0.0, sin(b)) * 0.022 + Vector3(0, 0.012, 0)]:
			tool.set_color(center_color)
			tool.set_normal(Vector3.UP)
			tool.add_vertex(vertex)
	return tool.commit()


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


## Cierra cada sector con una línea de troncos o alambrado (con colisión) en los bordes
## que dan al resto del mapa, hasta que se desbloquea.
func _build_barriers() -> void:
	barriers.clear()
	for zone in GameData.zones():
		var zone_id := str(zone.get("id", ""))
		var kind := str(zone.get("barrier", "none"))
		if kind == "none" or int(zone.get("unlock_percent", 0)) <= 0 or ProgressionManager.is_zone_unlocked(zone_id):
			continue
		var rect := GameData.zone_rect(zone)
		var wall := StaticBody3D.new()
		wall.name = "Barrier_" + zone_id
		add_child(wall)
		if rect.has_area():
			wall.position = Vector3(rect.get_center().x, 0.0, rect.get_center().y)
			for edge in _interior_edges(rect):
				_build_barrier_line(wall, edge[0] - wall.position, edge[1] - wall.position, kind)
		else:
			var center := GameData.to_vector3(zone.get("spawn_center", []))
			var radius := float(zone.get("spawn_radius", 9.0)) + 1.0
			wall.position = Vector3(center.x, 0.0, center.z)
			for i in range(BARRIER_SEGMENTS):
				var from := Vector3(cos(TAU * i / BARRIER_SEGMENTS), 0.0, sin(TAU * i / BARRIER_SEGMENTS)) * radius
				var to := Vector3(cos(TAU * (i + 1) / BARRIER_SEGMENTS), 0.0, sin(TAU * (i + 1) / BARRIER_SEGMENTS)) * radius
				_build_barrier_line(wall, from, to, kind)
		barriers[zone_id] = wall


## Bordes del rectángulo que no coinciden con el borde del mapa (pares [desde, hasta]).
func _interior_edges(rect: Rect2) -> Array:
	var limit := GameData.map_half_size() - 0.5
	var x0 := rect.position.x
	var z0 := rect.position.y
	var x1 := rect.end.x
	var z1 := rect.end.y
	var edges := []
	if x0 > -limit:
		edges.append([Vector3(x0, 0, z0), Vector3(x0, 0, z1)])
	if x1 < limit:
		edges.append([Vector3(x1, 0, z0), Vector3(x1, 0, z1)])
	if z0 > -limit:
		edges.append([Vector3(x0, 0, z0), Vector3(x1, 0, z0)])
	if z1 < limit:
		edges.append([Vector3(x0, 0, z1), Vector3(x1, 0, z1)])
	return edges


## Una línea de barrera de `from` a `to`: tramos visibles cada ~BARRIER_STEP m y una sola
## colisión alta (no se puede saltar ni con doble salto).
func _build_barrier_line(wall: StaticBody3D, from: Vector3, to: Vector3, kind: String) -> void:
	var length := from.distance_to(to)
	if length < 0.1:
		return
	var direction := (to - from) / length
	var yaw := atan2(direction.x, direction.z)
	var pieces := maxi(1, int(ceil(length / BARRIER_STEP)))
	var piece_length := length / pieces
	for i in range(pieces):
		var segment := Node3D.new()
		segment.position = from + direction * piece_length * (i + 0.5)
		segment.rotation.y = yaw
		wall.add_child(segment)
		if kind == "logs":
			_build_log_segment(segment, piece_length)
		else:
			_build_wire_segment(segment, piece_length)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.6, BARRIER_WALL_HEIGHT, length + 0.4)
	shape.shape = box
	shape.position = (from + to) * 0.5 + Vector3(0, BARRIER_WALL_HEIGHT * 0.5, 0)
	shape.rotation.y = yaw
	wall.add_child(shape)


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


## Cajón de madera con abono adentro, a un costado de la estación.
func _build_compost_bin() -> void:
	compost_bin = Node3D.new()
	compost_bin.name = "CompostBin"
	compost_bin.position = COMPOST_BIN_POSITION
	compost_bin.rotation.y = 0.5
	add_child(compost_bin)
	_add_trunk_collider(COMPOST_BIN_POSITION, 0.95, 1.1)
	var custom := GameData.model_scene("props", "compost_bin")
	if custom != null:
		compost_bin.add_child(custom.instantiate())
	else:
		var wood := _material("compost_wood", Color(0.45, 0.30, 0.16))
		var dark_wood := _material("compost_wood_dark", Color(0.33, 0.21, 0.11))
		# Cuatro paredes de tablas con separaciones (se ve el abono entre las tablas).
		for side in range(4):
			var wall := Node3D.new()
			wall.rotation.y = side * PI * 0.5
			compost_bin.add_child(wall)
			for plank in range(3):
				_mesh(wall, _box(Vector3(1.5, 0.22, 0.07)), Vector3(0, 0.16 + plank * 0.3, 0.72), wood if plank % 2 == 0 else dark_wood)
		for corner in range(4):
			var angle := corner * PI * 0.5 + PI * 0.25
			_mesh(compost_bin, _box(Vector3(0.12, 0.95, 0.12)), Vector3(cos(angle) * 1.02, 0.47, sin(angle) * 1.02), dark_wood)
		_compost_pile = _mesh(compost_bin, _sphere(0.7, 0.9), Vector3(0, 0.1, 0), _material("compost_soil", Color(0.24, 0.16, 0.09)))
		_compost_lid = _mesh(compost_bin, _box(Vector3(1.55, 0.06, 0.8)), Vector3(0, 0.98, -0.4), wood)
		_compost_lid.rotation.x = -0.9
		# Brotes encima: el abono "vivo".
		for sprout in range(4):
			var angle := TAU * sprout / 4.0 + 0.4
			_mesh(_compost_pile, _box(Vector3(0.05, 0.22, 0.05)), Vector3(cos(angle) * 0.28, 0.4, sin(angle) * 0.28), _material("compost_sprout", Color(0.35, 0.68, 0.25)))
	_compost_label = Label3D.new()
	_compost_label.position.y = 2.1
	_compost_label.font_size = 44
	_compost_label.outline_size = 8
	_compost_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_compost_label.modulate = Color(0.95, 0.88, 0.7)
	compost_bin.add_child(_compost_label)
	update_compost_bin(tr("COMPOSTERA"), 0.0, false)


## `fill` 0..1: el montón sube; `working`: la tapa se abre cuando la compostadora funciona.
func update_compost_bin(text: String, fill: float, working: bool) -> void:
	if _compost_label:
		_compost_label.text = text
	if _compost_pile:
		var ratio := clampf(fill, 0.0, 1.0)
		_compost_pile.scale = Vector3(1.0, 0.4 + ratio * 1.2, 1.0)
		_compost_pile.position.y = 0.1 + ratio * 0.45
	if _compost_lid:
		_compost_lid.rotation.x = -0.9 if working else 0.0
		_compost_lid.position = Vector3(0, 0.98, -0.4) if working else Vector3(0, 0.96, 0)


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
