extends Control
class_name TRushCrosshair
## Mira chiquita en el centro de la pantalla, dibujada con primitivas (sin imágenes).
## - Sin objetivo: un punto con un aro tenue.
## - Apuntando a un residuo al alcance: el aro se abre, se pone verde y aparecen
##   cuatro marcas en diagonal.
## - Residuo pero bolsa llena: naranja. Animal para fotografiar: dorado.
## - Con la aspiradora encendida: el aro se corta en arcos que giran.

enum Aim { NONE, TRASH, BAG_FULL, ANIMAL }

const IDLE_COLOR := Color(1.0, 1.0, 1.0, 0.9)
const TRASH_COLOR := Color(0.45, 1.0, 0.55)
const FULL_COLOR := Color(1.0, 0.6, 0.3)
const ANIMAL_COLOR := Color(1.0, 0.85, 0.4)
const SHADOW := Color(0.0, 0.0, 0.0, 0.45)
const IDLE_RADIUS: float = 6.5
const TARGET_RADIUS: float = 10.0
const BLEND_SPEED: float = 14.0
const SPIN_SPEED: float = 5.0

var aim: int = Aim.NONE
var vacuum_active: bool = false
var _focus: float = 0.0
var _spin: float = 0.0
var _color: Color = IDLE_COLOR


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(40, 40)
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -20.0
	offset_top = -20.0
	offset_right = 20.0
	offset_bottom = 20.0


func set_state(new_aim: int, vacuuming: bool) -> void:
	aim = new_aim
	vacuum_active = vacuuming


func target_color() -> Color:
	match aim:
		Aim.TRASH:
			return TRASH_COLOR
		Aim.BAG_FULL:
			return FULL_COLOR
		Aim.ANIMAL:
			return ANIMAL_COLOR
		_:
			return IDLE_COLOR


func _process(delta: float) -> void:
	var weight := clampf(delta * BLEND_SPEED, 0.0, 1.0)
	_focus = lerpf(_focus, 1.0 if aim != Aim.NONE else 0.0, weight)
	_color = _color.lerp(target_color(), weight)
	if vacuum_active:
		_spin = wrapf(_spin + delta * SPIN_SPEED, 0.0, TAU)
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var radius := lerpf(IDLE_RADIUS, TARGET_RADIUS, _focus)
	var ring_color := Color(_color, lerpf(0.35, 0.95, maxf(_focus, 0.6 if vacuum_active else 0.0)))
	# Punto central con sombra para que se lea sobre cielo claro y pasto oscuro.
	draw_circle(center, 2.8, SHADOW)
	draw_circle(center, 1.8, _color)
	if vacuum_active:
		for i in range(3):
			var start := _spin + TAU * i / 3.0
			draw_arc(center, radius, start, start + TAU / 5.0, 10, SHADOW, 3.2, true)
			draw_arc(center, radius, start, start + TAU / 5.0, 10, ring_color, 1.6, true)
	else:
		draw_arc(center, radius, 0.0, TAU, 32, Color(SHADOW, SHADOW.a * ring_color.a), 3.0, true)
		draw_arc(center, radius, 0.0, TAU, 32, ring_color, 1.4, true)
	if _focus > 0.05:
		# Marcas en diagonal que se acercan al aro al enfocar.
		var tick_color := Color(_color, _focus)
		for i in range(4):
			var direction := Vector2.from_angle(PI * 0.25 + PI * 0.5 * i)
			var inner := center + direction * (radius + 2.5)
			var outer := center + direction * (radius + 2.5 + 4.0 * _focus)
			draw_line(inner, outer, SHADOW, 3.0, true)
			draw_line(inner, outer, tick_color, 1.5, true)
