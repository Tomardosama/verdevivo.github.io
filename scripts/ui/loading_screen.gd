class_name TRushLoadingScreen
extends Control
## Pantalla de carga entre el menú y el juego: carga la escena en otro hilo,
## muestra el progreso y un consejo o dato de fauna (data/loading/loading.json).
## Uso: TRushLoadingScreen.go_to(get_tree(), "res://scenes/main/main.tscn")

const SCENE_PATH := "res://scenes/menu/loading_screen.tscn"
const DATA_PATH := "res://data/loading/loading.json"
const FALLBACK_SCENE := "res://scenes/menu/main_menu.tscn"

## Escena que se cargará; la fija go_to() antes de cambiar a esta pantalla.
static var target_path: String = ""

## Escena de esta instancia (si está vacía se usa target_path).
var target: String = ""
var progress_bar: ProgressBar
var tip_label: Label
var _elapsed: float = 0.0
var _min_seconds: float = 0.0
var _requested: bool = false
var _loaded: PackedScene


static func go_to(tree: SceneTree, path: String) -> void:
	target_path = path
	tree.paused = false
	tree.change_scene_to_file(SCENE_PATH)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	add_child(TRushUI.gradient_background(Color(0.10, 0.20, 0.16), Color(0.03, 0.06, 0.05)))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	TRushUI.center(box, 640, 300)
	add_child(box)
	var title := TRushUI.label(tr("Cargando…"), 32, TRushUI.SEED_COLOR)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	progress_bar = ProgressBar.new()
	progress_bar.custom_minimum_size = Vector2(0, 18)
	progress_bar.max_value = 100.0
	progress_bar.show_percentage = false
	box.add_child(progress_bar)
	tip_label = TRushUI.wrapped_label(_random_tip(), 18, TRushUI.MUTED_COLOR)
	tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tip_label)
	if target.is_empty():
		target = target_path
	if target.is_empty() or not ResourceLoader.exists(target):
		push_error("TRushLoadingScreen: no hay escena para cargar (%s)." % target)
		return
	_requested = ResourceLoader.load_threaded_request(target) == OK


func _random_tip() -> String:
	# Se lee directo (sin el autoload GameData) para poder usar la clase desde scripts de SceneTree.
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(DATA_PATH)) != OK:
		return ""
	var data: Variant = json.data
	if not data is Dictionary:
		return ""
	_min_seconds = float((data as Dictionary).get("min_seconds", 0.0))
	var tips: Variant = (data as Dictionary).get("tips", [])
	if not tips is Array or (tips as Array).is_empty():
		return ""
	var tip: Variant = (tips as Array).pick_random()
	return tr(str((tip as Dictionary).get("text", ""))) if tip is Dictionary else ""


func _process(delta: float) -> void:
	_elapsed += delta
	if not _requested:
		return
	if _loaded == null:
		var progress: Array = []
		match ResourceLoader.load_threaded_get_status(target, progress):
			ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				if not progress.is_empty():
					progress_bar.value = float(progress[0]) * 100.0
				return
			ResourceLoader.THREAD_LOAD_LOADED:
				_loaded = ResourceLoader.load_threaded_get(target) as PackedScene
				progress_bar.value = 100.0
			_:
				push_error("TRushLoadingScreen: falló la carga de %s; se vuelve al menú." % target)
				_requested = false
				get_tree().change_scene_to_file(FALLBACK_SCENE)
				return
	if _loaded != null and _elapsed >= _min_seconds:
		_requested = false
		get_tree().change_scene_to_packed(_loaded)
