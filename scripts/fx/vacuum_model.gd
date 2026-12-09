extends Node3D
class_name TRushVacuumModel
## Aspiradora en primera persona hecha con primitivas. El tubo y la boquilla cambian
## según el tramo de data/art/vacuum_looks.json que alcanzó cada mejora: color,
## material, segmentos telescópicos, anillos, franja, panel solar, aletas, ventilador
## y aro brillante. El eje del tubo es Z: la boquilla queda hacia −Z (adelante).

const TUBE_LENGTH: float = 0.55
const FAN_IDLE_SPEED: float = 1.5
const FAN_ACTIVE_SPEED: float = 26.0

## Mientras aspira: el ventilador gira rápido y los brillos laten.
var active: bool = false
var tube_look: Dictionary = {}
var nozzle_look: Dictionary = {}
var _fan: Node3D
var _glow_materials: Array[StandardMaterial3D] = []
var _glow_base: Array[float] = []
var _time: float = 0.0


## Arma (o rearma) la aspiradora con el aspecto de cada parte.
func build(tube: Dictionary, nozzle: Dictionary) -> void:
	tube_look = tube
	nozzle_look = nozzle
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_fan = null
	_glow_materials.clear()
	_glow_base.clear()
	_build_tube(tube)
	_build_nozzle(nozzle)


## Z donde termina el tubo y empieza la boquilla.
func nozzle_start() -> float:
	return -TUBE_LENGTH * 0.5


func particle_color() -> Color:
	return _color(nozzle_look.get("particle_color", []), Color(0.85, 0.95, 0.8))


func part_count() -> int:
	return get_child_count()


func has_fan() -> bool:
	return _fan != null


func _process(delta: float) -> void:
	_time += delta
	if _fan != null:
		_fan.rotation.z += delta * (FAN_ACTIVE_SPEED if active else FAN_IDLE_SPEED)
	for i in range(_glow_materials.size()):
		var pulse := 1.0 + (0.35 * sin(_time * 9.0 + i) if active else 0.0)
		_glow_materials[i].emission_energy_multiplier = _glow_base[i] * pulse


# --- Tubo ------------------------------------------------------------------

func _build_tube(look: Dictionary) -> void:
	var radius := float(look.get("radius", 0.055))
	var body := _material(look.get("color", []), Color(0.25, 0.6, 0.45), float(look.get("metallic", 0.0)), float(look.get("roughness", 0.6)))
	var segments := clampi(int(look.get("segments", 1)), 1, 4)
	var segment_length := TUBE_LENGTH / float(segments)
	# Telescópico: cada tramo hacia adelante es un poco más fino y tiene un collar en la unión.
	for i in range(segments):
		var segment_radius := radius * (1.0 - 0.1 * i)
		var center_z := TUBE_LENGTH * 0.5 - segment_length * (i + 0.5)
		_add_cylinder(segment_radius, segment_radius, segment_length + 0.004, center_z, body)
		if i > 0:
			_add_ring(segment_radius + 0.008, 0.012, TUBE_LENGTH * 0.5 - segment_length * i, body)
	# Empuñadura atrás.
	var grip := _material([0.12, 0.12, 0.13], Color(0.12, 0.12, 0.13), 0.0, 0.8)
	_add_cylinder(radius * 1.15, radius * 1.15, 0.08, TUBE_LENGTH * 0.5 - 0.02, grip)
	var handle := MeshInstance3D.new()
	var handle_mesh := BoxMesh.new()
	handle_mesh.size = Vector3(0.035, 0.11, 0.05)
	handle.mesh = handle_mesh
	handle.position = Vector3(0.0, -radius - 0.05, TUBE_LENGTH * 0.5 - 0.06)
	handle.rotation_degrees.x = 15.0
	handle.material_override = grip
	add_child(handle)
	# Anillos repartidos a lo largo.
	var bands := int(look.get("bands", 0))
	if bands > 0:
		var band := _material(look.get("band_color", []), Color(0.15, 0.15, 0.15), 0.6, 0.35, float(look.get("band_glow", 0.0)))
		for i in range(bands):
			# Del medio hacia la boquilla: los anillos pegados a la cámara se verían enormes.
			var z := 0.02 - 0.26 * float(i) / float(maxi(1, bands - 1)) if bands > 1 else -0.1
			var local_radius := radius * (1.0 - 0.1 * floorf((TUBE_LENGTH * 0.5 - z) / segment_length))
			_add_ring(local_radius + 0.004, 0.008, z, band)
	# Franja por arriba del tubo.
	if look.has("stripe"):
		var stripe := MeshInstance3D.new()
		var stripe_mesh := BoxMesh.new()
		stripe_mesh.size = Vector3(0.014, 0.006, TUBE_LENGTH * 0.82)
		stripe.mesh = stripe_mesh
		stripe.position = Vector3(0.0, radius * 0.92, -0.02)
		stripe.material_override = _material(look.get("stripe", []), Color.WHITE, 0.2, 0.4, float(look.get("stripe_glow", 0.0)))
		add_child(stripe)
	# Panel solar sobre el tubo (último tramo): carga la batería, se ve.
	if bool(look.get("solar_panel", false)):
		var frame := MeshInstance3D.new()
		var frame_mesh := BoxMesh.new()
		frame_mesh.size = Vector3(0.09, 0.008, 0.15)
		frame.mesh = frame_mesh
		frame.position = Vector3(0.0, radius + 0.03, 0.08)
		frame.material_override = _material([0.85, 0.85, 0.88], Color.WHITE, 0.9, 0.2)
		add_child(frame)
		var cells := MeshInstance3D.new()
		var cells_mesh := BoxMesh.new()
		cells_mesh.size = Vector3(0.078, 0.004, 0.138)
		cells.mesh = cells_mesh
		cells.position = Vector3(0.0, radius + 0.036, 0.08)
		cells.material_override = _material([0.08, 0.16, 0.42], Color(0.08, 0.16, 0.42), 0.6, 0.15, 0.6)
		add_child(cells)
		var post := MeshInstance3D.new()
		var post_mesh := CylinderMesh.new()
		post_mesh.top_radius = 0.006
		post_mesh.bottom_radius = 0.006
		post_mesh.height = 0.03
		post.mesh = post_mesh
		post.position = Vector3(0.0, radius + 0.015, 0.08)
		post.material_override = frame.material_override
		add_child(post)


# --- Boquilla --------------------------------------------------------------

func _build_nozzle(look: Dictionary) -> void:
	var length := float(look.get("length", 0.14))
	var flare := float(look.get("flare", 0.12))
	var throat := float(tube_look.get("radius", 0.055)) * 0.85
	var start := nozzle_start()
	var center_z := start - length * 0.5
	var shell := _material(look.get("color", []), Color(0.95, 0.78, 0.25), float(look.get("metallic", 0.0)), float(look.get("roughness", 0.5)))
	# Cono que se abre hacia adelante (top hacia +Z = la garganta junto al tubo).
	_add_cylinder(throat, flare, length, center_z, shell)
	var mouth_z := start - length
	# Interior oscuro para que la boca se lea como un hueco.
	var inside := _material(look.get("inner_cone", [0.05, 0.05, 0.06]), Color(0.05, 0.05, 0.06), 0.0, 0.9)
	var hole := MeshInstance3D.new()
	var hole_mesh := CylinderMesh.new()
	hole_mesh.top_radius = flare * 0.86
	hole_mesh.bottom_radius = flare * 0.86
	hole_mesh.height = 0.004
	hole.mesh = hole_mesh
	hole.rotation_degrees.x = 90.0
	hole.position.z = mouth_z + 0.012
	hole.material_override = inside
	add_child(hole)
	if look.has("rim_color"):
		var rim := _material(look.get("rim_color", []), Color.WHITE, 0.7, 0.3, float(look.get("rim_glow", 0.0)))
		_add_ring(flare + 0.003, 0.013, mouth_z, rim)
	var vanes := int(look.get("vanes", 0))
	if vanes > 0:
		var vane_material := _material(look.get("rim_color", look.get("color", [])), Color.WHITE, 0.6, 0.35)
		for i in range(vanes):
			var angle := TAU * float(i) / float(vanes)
			var pivot := Node3D.new()
			pivot.position.z = center_z
			pivot.rotation.z = angle
			add_child(pivot)
			var vane := MeshInstance3D.new()
			var vane_mesh := BoxMesh.new()
			vane_mesh.size = Vector3(0.008, 0.03, length * 0.8)
			vane.mesh = vane_mesh
			vane.position.y = (throat + flare) * 0.5 + 0.012
			# Inclinada como la pared del cono.
			vane.rotation.x = atan2(flare - throat, length)
			vane.material_override = vane_material
			pivot.add_child(vane)
	if look.has("fan_color"):
		# Turbina a la vista: un collar con aspas que gira sobre el tubo, detrás de la boquilla
		# (desde la cámara se ve la espalda del cono, no su interior).
		var blade_material := _material(look.get("fan_color", []), Color.WHITE, 0.8, 0.25, float(look.get("fan_glow", 0.0)))
		var housing_z := start + 0.045
		_add_ring(throat + 0.05, 0.01, housing_z, blade_material)
		_add_cylinder(throat + 0.012, throat + 0.012, 0.05, housing_z, _material([0.1, 0.1, 0.11], Color(0.1, 0.1, 0.11), 0.6, 0.4))
		_fan = Node3D.new()
		_fan.name = "Fan"
		_fan.position.z = housing_z
		add_child(_fan)
		for i in range(6):
			var pivot := Node3D.new()
			pivot.rotation.z = TAU * i / 6.0
			_fan.add_child(pivot)
			var blade := MeshInstance3D.new()
			var blade_mesh := BoxMesh.new()
			blade_mesh.size = Vector3(0.016, 0.034, 0.006)
			blade.mesh = blade_mesh
			blade.position.y = throat + 0.03
			blade.rotation.y = 0.6
			blade.material_override = blade_material
			pivot.add_child(blade)


# --- Piezas ------------------------------------------------------------------

## Cilindro a lo largo de Z: `near_radius` del lado del jugador (+Z), `far_radius` adelante.
func _add_cylinder(near_radius: float, far_radius: float, height: float, center_z: float, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = near_radius
	mesh.bottom_radius = far_radius
	mesh.height = height
	mesh.radial_segments = 24
	node.mesh = mesh
	# +90° en X lleva el +Y del cilindro a +Z.
	node.rotation_degrees.x = 90.0
	node.position.z = center_z
	node.material_override = material
	add_child(node)
	return node


func _add_ring(radius: float, thickness: float, z: float, material: Material) -> void:
	var node := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - thickness * 0.5
	mesh.outer_radius = radius + thickness * 0.5
	mesh.rings = 24
	mesh.ring_segments = 8
	node.mesh = mesh
	node.rotation_degrees.x = 90.0
	node.position.z = z
	node.material_override = material
	add_child(node)


func _material(value: Variant, fallback: Color, metallic: float, roughness: float, glow: float = 0.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	var color := _color(value, fallback)
	material.albedo_color = color
	material.metallic = clampf(metallic, 0.0, 1.0)
	material.roughness = clampf(roughness, 0.0, 1.0)
	if glow > 0.0:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = glow
		_glow_materials.append(material)
		_glow_base.append(glow)
	return material


func _color(value: Variant, fallback: Color) -> Color:
	if value is Array and (value as Array).size() >= 3:
		var array := value as Array
		return Color(float(array[0]), float(array[1]), float(array[2]))
	return fallback
