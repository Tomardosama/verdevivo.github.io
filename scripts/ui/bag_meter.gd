extends Control
class_name TRushBagMeter
## Bolsa de residuos dibujada (abajo a la derecha del HUD). Se llena de a poco hasta
## lo que carga el jugador y cambia de aspecto por etapas: al 25%, 50% y 75% asoman
## más residuos por la boca y al 100% se ata y se pone naranja (hay que reciclar).
## No usa imágenes: todo se dibuja con polígonos.

const SACK_COLOR := Color(0.18, 0.32, 0.22)
const SACK_EDGE := Color(0.55, 0.78, 0.55)
const FILL_COLOR := Color(0.36, 0.62, 0.38)
const FULL_COLOR := Color(1.0, 0.55, 0.32)
const TIE_COLOR := Color(0.85, 0.72, 0.42)
const TEXT_COLOR := Color(0.91, 0.95, 0.89)
const FILL_SECONDS: float = 0.35
## Colores de los residuos que asoman por la boca de la bolsa.
const ITEM_COLORS: Array[Color] = [Color(0.25, 0.6, 0.8), Color(0.75, 0.78, 0.8), Color(0.75, 0.58, 0.32), Color(0.3, 0.65, 0.5)]

## 0..1 que se dibuja (se anima hacia `target_ratio`).
var fill_ratio: float = 0.0
var target_ratio: float = 0.0
var current: int = 0
var capacity: int = 5
var count_label: Label
var _tween: Tween


func _init() -> void:
	custom_minimum_size = Vector2(200, 190)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	count_label = Label.new()
	count_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	count_label.add_theme_font_size_override("font_size", 18)
	count_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	count_label.add_theme_constant_override("outline_size", 6)
	count_label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	count_label.offset_top = -30
	count_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(count_label)


## Etapa visible: 0 vacía, 1 = 25%, 2 = 50%, 3 = 75%, 4 = llena.
static func stage_for(ratio: float) -> int:
	if ratio >= 1.0:
		return 4
	return clampi(int(floor(ratio * 4.0 + 0.0001)), 0, 3)


func set_load(new_current: int, new_capacity: int) -> void:
	var grew := new_current > current
	current = maxi(0, new_current)
	capacity = maxi(1, new_capacity)
	target_ratio = clampf(float(current) / float(capacity), 0.0, 1.0)
	var full := current >= capacity
	if full:
		count_label.text = tr("¡Llena! E para reciclar")
	else:
		count_label.text = tr("Bolsa %d / %d") % [current, capacity]
	count_label.add_theme_color_override("font_color", FULL_COLOR if full else TEXT_COLOR)
	if _tween:
		_tween.kill()
	if not is_inside_tree():
		fill_ratio = target_ratio
		queue_redraw()
		return
	_tween = create_tween()
	_tween.tween_method(_set_fill, fill_ratio, target_ratio, FILL_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if grew:
		# Rebote corto al meter un residuo.
		pivot_offset = size * Vector2(0.5, 0.9)
		var bounce := create_tween()
		bounce.tween_property(self, "scale", Vector2(1.08, 0.94), 0.07)
		bounce.tween_property(self, "scale", Vector2.ONE, 0.16)


func _set_fill(value: float) -> void:
	fill_ratio = value
	queue_redraw()


func _draw() -> void:
	var area := Rect2(Vector2(26, 6), Vector2(size.x - 52, size.y - 42))
	var sack := _sack_polygon(area, fill_ratio)
	var full := stage_for(target_ratio) == 4
	var neck := _neck(area)
	# Boca: abierta (dos solapas) o atada con nudo y orejas cuando está llena.
	if full:
		draw_colored_polygon(PackedVector2Array([neck + Vector2(-4, -2), neck + Vector2(-22, -20), neck + Vector2(-8, -22)]), SACK_COLOR.lightened(0.1))
		draw_colored_polygon(PackedVector2Array([neck + Vector2(4, -2), neck + Vector2(22, -20), neck + Vector2(8, -22)]), SACK_COLOR.lightened(0.1))
	else:
		draw_colored_polygon(PackedVector2Array([neck + Vector2(-area.size.x * 0.13, 0), neck + Vector2(-area.size.x * 0.24, -12), neck + Vector2(-2, -6)]), SACK_COLOR.lightened(0.05))
		draw_colored_polygon(PackedVector2Array([neck + Vector2(area.size.x * 0.13, 0), neck + Vector2(area.size.x * 0.24, -12), neck + Vector2(2, -6)]), SACK_COLOR.lightened(0.05))
	draw_colored_polygon(sack, SACK_COLOR)
	# Contenido: la parte de la bolsa por debajo del nivel de llenado.
	var body_top := neck.y
	var top := area.end.y - (area.end.y - body_top) * fill_ratio
	var level := PackedVector2Array([Vector2(area.position.x - 10, top), Vector2(area.end.x + 10, top), Vector2(area.end.x + 10, area.end.y + 10), Vector2(area.position.x - 10, area.end.y + 10)])
	var fill_color := FULL_COLOR.darkened(0.15) if full else FILL_COLOR
	for piece in Geometry2D.intersect_polygons(sack, level):
		draw_colored_polygon(piece, fill_color)
	# Pliegues de la bolsa.
	for fold: float in [-0.18, 0.12]:
		var x := area.get_center().x + area.size.x * fold
		draw_line(Vector2(x, body_top + 18), Vector2(x + 4, area.end.y - 14), SACK_EDGE.darkened(0.45), 1.5, true)
	_draw_items(area, stage_for(target_ratio))
	var outline := sack.duplicate()
	outline.append(sack[0])
	draw_polyline(outline, FULL_COLOR if full else SACK_EDGE, 2.5, true)
	if full:
		draw_circle(neck + Vector2(0, -6), 7.0, TIE_COLOR)
	# Marcas de 25%, 50% y 75% al costado.
	for mark: float in [0.25, 0.5, 0.75]:
		var y := area.end.y - (area.end.y - body_top) * mark
		draw_line(Vector2(area.end.x + 4, y), Vector2(area.end.x + 14, y), SACK_EDGE.darkened(0.1) if fill_ratio >= mark else SACK_EDGE.darkened(0.55), 3.0)


func _neck(area: Rect2) -> Vector2:
	return Vector2(area.get_center().x, area.position.y + area.size.y * 0.16)


## Residuos que asoman por la boca: uno más por etapa (al llenarse se ata).
func _draw_items(area: Rect2, stage: int) -> void:
	if stage <= 0 or stage >= 4:
		return
	var mouth := _neck(area) + Vector2(0, -4)
	for i in range(stage):
		var offset := Vector2((float(i) - float(stage - 1) * 0.5) * 14.0, -float(i % 2) * 5.0)
		var color := ITEM_COLORS[i % ITEM_COLORS.size()]
		match i % 3:
			0:
				draw_rect(Rect2(mouth + offset - Vector2(5, 14), Vector2(10, 18)), color)
				draw_rect(Rect2(mouth + offset - Vector2(3, 18), Vector2(6, 4)), color.lightened(0.3))
			1:
				draw_circle(mouth + offset + Vector2(0, -4), 7.0, color)
			_:
				draw_colored_polygon(PackedVector2Array([mouth + offset + Vector2(-9, 2), mouth + offset + Vector2(6, -12), mouth + offset + Vector2(10, 3)]), color)


## Silueta de bolsa de residuos: cuello fruncido, hombros, panza y base plana con
## esquinas redondeadas. Se infla un poco a medida que se llena.
func _sack_polygon(area: Rect2, ratio: float) -> PackedVector2Array:
	var center_x := area.get_center().x
	var half := area.size.x * 0.5 * lerpf(0.86, 1.0, clampf(ratio, 0.0, 1.0))
	var neck := _neck(area)
	var shoulder_y := area.position.y + area.size.y * 0.34
	var bottom := area.end.y
	var corner := area.size.x * 0.16
	var points := PackedVector2Array()
	points.append(Vector2(center_x - area.size.x * 0.1, neck.y))
	points.append(Vector2(center_x - half * 0.7, shoulder_y - 6))
	points.append(Vector2(center_x - half * 0.95, shoulder_y + 14))
	points.append(Vector2(center_x - half, bottom - corner - 6))
	for i in range(7):
		var angle := PI - PI * 0.5 * float(i) / 6.0
		points.append(Vector2(center_x - half + corner, bottom - corner) + Vector2(cos(angle), sin(angle)) * corner)
	for i in range(7):
		var angle := PI * 0.5 - PI * 0.5 * float(i) / 6.0
		points.append(Vector2(center_x + half - corner, bottom - corner) + Vector2(cos(angle), sin(angle)) * corner)
	points.append(Vector2(center_x + half, bottom - corner - 6))
	points.append(Vector2(center_x + half * 0.95, shoulder_y + 14))
	points.append(Vector2(center_x + half * 0.7, shoulder_y - 6))
	points.append(Vector2(center_x + area.size.x * 0.1, neck.y))
	return points
