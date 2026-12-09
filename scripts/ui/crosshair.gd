extends Control
class_name TRushCrosshair
## Mira chiquita en el centro de la pantalla, dibujada con primitivas (sin imágenes).
## - Sin objetivo: un punto con un aro tenue.
## - Apuntando a un residuo al alcance: el aro se abre, se pone verde y aparecen
##   cuatro marcas en diagonal.
## - Residuo pero bolsa llena: naranja. Animal para fotografiar: dorado.
## - Con la aspiradora encendida: el aro se corta en arcos que giran.
## El jugador elige estilo, tamaño, color y opacidad en Opciones (configure()).

enum Aim { NONE, TRASH, BAG_FULL, ANIMAL }
## En el orden de data/settings/defaults.json → crosshair_styles.
enum Style { DYNAMIC, DOT, CROSS, CROSS_DOT, RING, T_DOTS }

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
var style: int = Style.DYNAMIC
var scale_factor: float = 1.0
var opacity: float = 0.9
var idle_color: Color = IDLE_COLOR


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(40, 40)
	set_anchors_preset(Control.PRESET_CENTER)
	offset_left = -20.0
	offset_top = -20.0
	offset_right = 20.0
	offset_bottom = 20.0


## Opciones del jugador: estilo (Style), tamaño (×), color sin objetivo y opacidad.
func configure(new_style: int, new_scale: float, color: Color, new_opacity: float) -> void:
	style = clampi(new_style, 0, Style.size() - 1)
	scale_factor = clampf(new_scale, 0.25, 4.0)
	idle_color = Color(color, 1.0)
	opacity = clampf(new_opacity, 0.05, 1.0)
	queue_redraw()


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
			return idle_color


func _process(delta: float) -> void:
	var weight := clampf(delta * BLEND_SPEED, 0.0, 1.0)
	_focus = lerpf(_focus, 1.0 if aim != Aim.NONE else 0.0, weight)
	_color = _color.lerp(target_color(), weight)
	if vacuum_active:
		_spin = wrapf(_spin + delta * SPIN_SPEED, 0.0, TAU * 2.0)
	queue_redraw()


func _draw() -> void:
	var center := size * 0.5
	var k := scale_factor
	var radius := lerpf(IDLE_RADIUS, TARGET_RADIUS, _focus) * k
	var color := Color(_color, _color.a * opacity)
	var shadow := Color(SHADOW, SHADOW.a * opacity)
	var ring_alpha := lerpf(0.35, 0.95, maxf(_focus, 0.6 if vacuum_active else 0.0)) * opacity
	var ring_color := Color(_color, ring_alpha)
	# Cruz y puntos giran despacio mientras aspira y vuelven derechos al soltar.
	var turn := _spin * 0.5 if vacuum_active else 0.0
	match style:
		Style.DOT:
			_draw_dot(center, k * 1.4, color, shadow)
		Style.CROSS, Style.CROSS_DOT:
			# Las líneas se separan al enfocar y giran con la aspiradora.
			var gap := lerpf(3.0, 6.0, _focus) * k
			var arm := 6.0 * k
			for i in range(4):
				var direction := Vector2.from_angle(PI * 0.5 * i + turn)
				_draw_line(center + direction * gap, center + direction * (gap + arm), maxf(1.2, 1.6 * k), color, shadow)
			if style == Style.CROSS_DOT:
				_draw_dot(center, k, color, shadow)
		Style.RING:
			_draw_ring(center, radius, ring_color, shadow)
		Style.T_DOTS:
			# Tres puntos en T (izquierda, derecha y abajo) que se abren al enfocar.
			var spread := lerpf(7.0, 11.0, _focus) * k
			for direction in [Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN]:
				_draw_dot(center + (direction as Vector2).rotated(turn) * spread, k, color, shadow)
			_draw_dot(center, k * 0.8, color, shadow)
		_:
			_draw_dot(center, k, color, shadow)
			_draw_ring(center, radius, ring_color, shadow)
	if _focus > 0.05 and style != Style.DOT:
		# Marcas en diagonal que se acercan al aro al enfocar.
		var tick_color := Color(_color, _focus * opacity)
		for i in range(4):
			var direction := Vector2.from_angle(PI * 0.25 + PI * 0.5 * i)
			var inner := center + direction * (radius + 2.5 * k)
			var outer := center + direction * (radius + (2.5 + 4.0 * _focus) * k)
			_draw_line(inner, outer, maxf(1.0, 1.5 * k), tick_color, shadow)


## Punto central con sombra para que se lea sobre cielo claro y pasto oscuro.
func _draw_dot(center: Vector2, k: float, color: Color, shadow: Color) -> void:
	draw_circle(center, 2.8 * k, shadow)
	draw_circle(center, 1.8 * k, color)


func _draw_line(from: Vector2, to: Vector2, width: float, color: Color, shadow: Color) -> void:
	draw_line(from, to, shadow, width + 1.6, true)
	draw_line(from, to, color, width, true)


func _draw_ring(center: Vector2, radius: float, ring_color: Color, shadow: Color) -> void:
	var width := maxf(1.0, 1.4 * scale_factor)
	if vacuum_active:
		for i in range(3):
			var start := _spin + TAU * i / 3.0
			draw_arc(center, radius, start, start + TAU / 5.0, 10, shadow, width + 1.8, true)
			draw_arc(center, radius, start, start + TAU / 5.0, 10, ring_color, width + 0.2, true)
	else:
		draw_arc(center, radius, 0.0, TAU, 32, Color(shadow, shadow.a * ring_color.a), width + 1.6, true)
		draw_arc(center, radius, 0.0, TAU, 32, ring_color, width, true)
