class_name TRushUI
## Estilo visual compartido por el HUD, el menú principal, la pausa y las opciones.

const TEXT_COLOR := Color(0.91, 0.95, 0.89)
const MUTED_COLOR := Color(0.70, 0.79, 0.72)
const DISABLED_TEXT_COLOR := Color(0.55, 0.60, 0.56)
const GOLD_COLOR := Color(1.0, 0.84, 0.40)
const SEED_COLOR := Color(0.70, 0.92, 0.48)


static func panel(min_size: Vector2 = Vector2.ZERO) -> PanelContainer:
	var node := PanelContainer.new()
	node.custom_minimum_size = min_size
	node.add_theme_stylebox_override("panel", panel_style())
	return node


static func panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.055, 0.105, 0.085, 0.93)
	style.border_color = Color(0.36, 0.57, 0.39, 0.85)
	style.set_border_width_all(1)
	style.set_corner_radius_all(18)
	style.content_margin_left = 15
	style.content_margin_right = 15
	style.content_margin_top = 12
	style.content_margin_bottom = 12
	return style


static func button(value: String) -> Button:
	var node := Button.new()
	node.text = value
	node.custom_minimum_size = Vector2(0, 37)
	node.add_theme_font_size_override("font_size", 14)
	node.add_theme_color_override("font_disabled_color", DISABLED_TEXT_COLOR)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.13, 0.24, 0.18, 0.98)
	normal.border_color = Color(0.32, 0.48, 0.34)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(12)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.19, 0.34, 0.23, 1.0)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.24, 0.45, 0.29, 1.0)
	pressed.border_color = Color(0.62, 0.86, 0.58)
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.09, 0.12, 0.10, 0.8)
	disabled.border_color = Color(0.22, 0.28, 0.23)
	# Foco visible para navegar con teclado o mando.
	var focus := normal.duplicate() as StyleBoxFlat
	focus.draw_center = false
	focus.border_color = GOLD_COLOR
	focus.set_border_width_all(2)
	node.add_theme_stylebox_override("normal", normal)
	node.add_theme_stylebox_override("hover", hover)
	node.add_theme_stylebox_override("pressed", pressed)
	node.add_theme_stylebox_override("hover_pressed", pressed)
	node.add_theme_stylebox_override("disabled", disabled)
	node.add_theme_stylebox_override("focus", focus)
	node.pressed.connect(func() -> void: AudioManager.play_sfx("ui_click"))
	return node


static func label(value: String, font_size: int, color: Color = TEXT_COLOR) -> Label:
	var node := Label.new()
	node.text = value
	node.add_theme_font_size_override("font_size", font_size)
	node.add_theme_color_override("font_color", color)
	return node


static func wrapped_label(value: String, font_size: int, color: Color = TEXT_COLOR) -> Label:
	var node := label(value, font_size, color)
	node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return node


## Centra un panel en pantalla con un ancho fijo.
static func center(node: Control, width: float, top: float) -> void:
	node.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	node.offset_left = -width * 0.5
	node.offset_right = width * 0.5
	node.offset_top = top


## Fondo degradado (recurso generado en memoria, sin archivos de imagen).
static func gradient_background(top: Color, bottom: Color) -> TextureRect:
	var gradient := Gradient.new()
	gradient.set_color(0, top)
	gradient.set_color(1, bottom)
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill_from = Vector2(0, 0)
	texture.fill_to = Vector2(0, 1)
	var rect := TextureRect.new()
	rect.texture = texture
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


## Botón dorado para lo completado (p. ej. un talento al rango máximo): se ve
## destacado aunque ya no se pueda comprar.
static func make_gold(node: Button) -> void:
	var gold := StyleBoxFlat.new()
	gold.bg_color = Color(0.74, 0.56, 0.16, 0.96)
	gold.border_color = Color(1.0, 0.88, 0.5)
	gold.set_border_width_all(2)
	gold.set_corner_radius_all(12)
	gold.content_margin_left = 10
	gold.content_margin_right = 10
	gold.content_margin_top = 4
	gold.content_margin_bottom = 4
	var gold_hover := gold.duplicate() as StyleBoxFlat
	gold_hover.bg_color = Color(0.82, 0.64, 0.2, 1.0)
	for state: String in ["normal", "pressed", "hover_pressed", "disabled"]:
		node.add_theme_stylebox_override(state, gold)
	node.add_theme_stylebox_override("hover", gold_hover)
	var ink := Color(0.16, 0.1, 0.02)
	for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color", "font_focus_color"]:
		node.add_theme_color_override(color_name, ink)
