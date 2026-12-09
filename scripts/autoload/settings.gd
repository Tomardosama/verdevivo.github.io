extends Node
## Autoload Settings: opciones del jugador (mouse, FOV, volúmenes, calidad, pantalla,
## idioma) guardadas en user://settings.cfg. Los valores por defecto están en
## data/settings/defaults.json. Emite `settings_changed` al aplicar cambios.

signal settings_changed

const DEFAULTS_PATH := "res://data/settings/defaults.json"
const DEFAULT_SETTINGS_PATH := "user://settings.cfg"
const SECTION := "settings"
const KEYS: Array[String] = [
	"mouse_sensitivity", "gamepad_look_speed", "invert_y", "fov", "master_volume", "music_volume",
	"sfx_volume", "ambient_volume", "quality", "fullscreen", "language", "hide_maxed_upgrades",
	"crosshair_style", "crosshair_size", "crosshair_color", "crosshair_opacity",
]
const BUS_FOR_VOLUME := {"master_volume": "Master", "music_volume": "Music", "sfx_volume": "SFX", "ambient_volume": "Ambient"}

var settings_path: String = DEFAULT_SETTINGS_PATH
var defaults: Dictionary = {}
var values: Dictionary = {}


func _ready() -> void:
	var raw: Variant = GameData.read_json(DEFAULTS_PATH)
	if raw is Dictionary:
		defaults = raw
	_add_gamepad_bindings()
	load_settings()
	apply()


func get_value(key: String) -> Variant:
	return values.get(key, defaults.get(key))


func get_float(key: String) -> float:
	return float(get_value(key))


func get_bool(key: String) -> bool:
	return bool(get_value(key))


## Cambia una opción, la aplica y la guarda.
func set_value(key: String, value: Variant) -> void:
	if not KEYS.has(key):
		push_warning("Settings: opción desconocida '%s'." % key)
		return
	values[key] = _sanitize(key, value)
	apply()
	save_settings()


func reset_to_defaults() -> void:
	values = {}
	for key in KEYS:
		values[key] = defaults.get(key)


func load_settings() -> void:
	reset_to_defaults()
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return
	for key in KEYS:
		if config.has_section_key(SECTION, key):
			values[key] = _sanitize(key, config.get_value(SECTION, key))


func save_settings() -> void:
	var config := ConfigFile.new()
	for key in KEYS:
		config.set_value(SECTION, key, values.get(key))
	var error := config.save(settings_path)
	if error != OK:
		push_error("Settings: no se pudo guardar %s (%s)" % [settings_path, error_string(error)])


## Aplica todo lo que no depende de una escena: volúmenes, pantalla, idioma, antialiasing.
## La cámara, la sensibilidad y la densidad de detalle las lee cada escena.
func apply() -> void:
	for key: String in BUS_FOR_VOLUME:
		var bus := AudioServer.get_bus_index(str(BUS_FOR_VOLUME[key]))
		if bus >= 0:
			var linear := clampf(get_float(key), 0.0, 1.0)
			AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(linear, 0.0001)))
			AudioServer.set_bus_mute(bus, linear <= 0.001)
	TranslationServer.set_locale(str(get_value("language")))
	if DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if get_bool("fullscreen") else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)
	var viewport := get_viewport()
	if viewport:
		viewport.msaa_3d = int(quality_level().get("msaa", 0)) as Viewport.MSAA
	settings_changed.emit()


func quality_level() -> Dictionary:
	var levels: Array = defaults.get("quality_levels", [])
	if levels.is_empty():
		return {}
	return levels[clampi(int(get_value("quality")), 0, levels.size() - 1)]


## Multiplicador de pasto, rocas y vegetación según la calidad gráfica.
func detail_density() -> float:
	return float(quality_level().get("detail_density", 1.0))


func shadows_enabled() -> bool:
	return bool(quality_level().get("shadows", true))


## Color de la mira sin objetivo según la opción elegida.
func crosshair_color() -> Color:
	var colors: Array = defaults.get("crosshair_colors", [])
	if colors.is_empty():
		return Color.WHITE
	var entry: Variant = colors[clampi(int(get_value("crosshair_color")), 0, colors.size() - 1)]
	return GameData.to_color((entry as Dictionary).get("color", []) if entry is Dictionary else [], Color.WHITE)


func range_of(key: String) -> Vector2:
	var ranges: Dictionary = defaults.get("ranges", {})
	var pair: Array = ranges.get(key, [0.0, 1.0])
	return Vector2(float(pair[0]), float(pair[1]))


func _sanitize(key: String, value: Variant) -> Variant:
	match key:
		"invert_y", "fullscreen":
			return bool(value)
		"quality":
			return clampi(int(value), 0, maxi(0, (defaults.get("quality_levels", []) as Array).size() - 1))
		"language":
			var language := str(value)
			for entry: Variant in defaults.get("languages", []):
				if entry is Dictionary and str((entry as Dictionary).get("id", "")) == language:
					return language
			return str(defaults.get("language", "es"))
		"crosshair_style":
			return clampi(int(value), 0, maxi(0, (defaults.get("crosshair_styles", []) as Array).size() - 1))
		"crosshair_color":
			return clampi(int(value), 0, maxi(0, (defaults.get("crosshair_colors", []) as Array).size() - 1))
		"mouse_sensitivity", "fov", "crosshair_size", "crosshair_opacity":
			var bounds := range_of(key)
			return clampf(float(value), bounds.x, bounds.y)
		_:
			return clampf(float(value), 0.0, 10.0) if key == "gamepad_look_speed" else clampf(float(value), 0.0, 1.0)


## Controles de mando, agregados en tiempo de ejecución (los de teclado están en project.godot).
func _add_gamepad_bindings() -> void:
	_bind_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_bind_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_bind_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_bind_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_bind_axis("look_left", JOY_AXIS_RIGHT_X, -1.0)
	_bind_axis("look_right", JOY_AXIS_RIGHT_X, 1.0)
	_bind_axis("look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_bind_axis("look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_bind_axis("collect", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_bind_button("sprint", JOY_BUTTON_LEFT_STICK)
	_bind_key("jump", KEY_SPACE)
	# Espacio es saltar: que no apriete el botón con foco (una mejora de la tienda).
	_unbind_key("ui_accept", KEY_SPACE)
	_unbind_key("ui_select", KEY_SPACE)
	_bind_button("jump", JOY_BUTTON_A)
	_bind_button("deposit", JOY_BUTTON_B)
	_bind_button("photo", JOY_BUTTON_X)
	_bind_button("plant_tree", JOY_BUTTON_Y)
	_bind_button("toggle_cursor", JOY_BUTTON_BACK)
	_bind_button("pause", JOY_BUTTON_START)
	# Modo construir: girar la construcción.
	_bind_key("build_rotate", KEY_R)
	# Linterna (talento): prender/apagar.
	_bind_key("flashlight", KEY_L)
	_bind_button("flashlight", JOY_BUTTON_DPAD_UP)
	_bind_button("build_rotate", JOY_BUTTON_RIGHT_SHOULDER)


func _bind_axis(action: String, axis: JoyAxis, direction: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis == axis:
			return
	var motion := InputEventJoypadMotion.new()
	motion.axis = axis
	motion.axis_value = direction
	InputMap.action_add_event(action, motion)


## Tecla por defecto si la acción no la tiene (por si project.godot quedó sin ella).
func _unbind_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		return
	for event in InputMap.action_get_events(action):
		var key_event := event as InputEventKey
		if key_event and (key_event.keycode == key or key_event.physical_keycode == key):
			InputMap.action_erase_event(action, event)


func _bind_key(action: String, key: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for event in InputMap.action_get_events(action):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == key:
			return
	var press := InputEventKey.new()
	press.physical_keycode = key
	InputMap.action_add_event(action, press)


func _bind_button(action: String, button: JoyButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for event in InputMap.action_get_events(action):
		if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == button:
			return
	var press := InputEventJoypadButton.new()
	press.button_index = button
	InputMap.action_add_event(action, press)
