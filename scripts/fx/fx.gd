class_name TRushFX
## Efectos visuales cortos: números flotantes y estallidos de partículas.
## Se autodestruyen al terminar; los materiales se comparten por color.

const FLOAT_RISE: float = 1.5
const FLOAT_SECONDS: float = 1.1
const BURST_LIFETIME: float = 0.8

static var _particle_materials: Dictionary = {}
static var _particle_mesh: BoxMesh


## Texto que sube y se desvanece (por ejemplo "+$12" al recoger).
static func floating_text(parent: Node, location: Vector3, text: String, color: Color, font_size: int = 56) -> Label3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var label := Label3D.new()
	label.text = text
	label.font_size = font_size
	label.outline_size = 12
	label.modulate = color
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = false
	label.pixel_size = 0.006
	parent.add_child(label)
	label.global_position = location
	var tween := label.create_tween()
	tween.set_parallel(true)
	tween.tween_property(label, "global_position", location + Vector3(0, FLOAT_RISE, 0), FLOAT_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, FLOAT_SECONDS).set_delay(FLOAT_SECONDS * 0.4)
	tween.chain().tween_callback(label.queue_free)
	return label


## Estallido de partículas de un color (hojas, chispas, polvo).
static func burst(parent: Node, location: Vector3, color: Color, amount: int = 16, spread: float = 1.0) -> CPUParticles3D:
	if parent == null or not parent.is_inside_tree():
		return null
	var particles := CPUParticles3D.new()
	particles.one_shot = true
	particles.emitting = false
	particles.amount = maxi(1, amount)
	particles.lifetime = BURST_LIFETIME
	particles.explosiveness = 0.9
	particles.direction = Vector3.UP
	particles.spread = 70.0
	particles.initial_velocity_min = 1.5 * spread
	particles.initial_velocity_max = 3.5 * spread
	particles.gravity = Vector3(0, -6.0, 0)
	particles.scale_amount_min = 0.6
	particles.scale_amount_max = 1.2
	particles.mesh = _mesh()
	particles.material_override = _material(color)
	parent.add_child(particles)
	particles.global_position = location
	particles.emitting = true
	var timer := particles.get_tree().create_timer(BURST_LIFETIME + 0.3)
	timer.timeout.connect(particles.queue_free)
	return particles


static func _mesh() -> BoxMesh:
	if _particle_mesh == null:
		_particle_mesh = BoxMesh.new()
		_particle_mesh.size = Vector3(0.08, 0.08, 0.08)
	return _particle_mesh


static func _material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _particle_materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.6
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_particle_materials[key] = material
	return _particle_materials[key]
