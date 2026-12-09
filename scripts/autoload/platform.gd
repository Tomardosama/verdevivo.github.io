extends Node
## Autoload Platform: el único punto del juego que habla con Steam.
## Si GodotSteam no está instalado, Steam no corre o se lanza con --no-steam,
## usa el backend sin conexión y el juego funciona igual.
##
## - Logros: cada logro de data/achievements lleva "steam_api_name".
## - Steam Cloud: sube el guardado tras guardar y, al arrancar, baja la copia de
##   la nube si es más nueva que la local (según "saved_at_unix").
## - Rich Presence: tokens de data/platform/platform.json; las frases están en
##   docs/steam/rich_presence.vdf (se suben en Steamworks).

signal backend_changed(backend_name: String)

const CONFIG_PATH := "res://data/platform/platform.json"
const LOCAL_BACKUP_SUFFIX := ".before_cloud"

var config: Dictionary = {}
var backend: TRushPlatformBackend = TRushPlatformBackend.new()

var _last_cloud_push_msec: int = -1
var _cloud_dirty: bool = false


func _ready() -> void:
	var raw: Variant = GameData.read_json(CONFIG_PATH)
	config = raw as Dictionary if raw is Dictionary else {}
	_choose_backend()
	if backend.is_cloud_available():
		pull_cloud_save(GameState.save_path)
	GameState.game_saved.connect(_on_game_saved)
	GameState.game_loaded.connect(sync_achievements)
	ProgressionManager.achievement_unlocked.connect(_on_achievement_unlocked)


func _process(_delta: float) -> void:
	backend.process()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		flush()


## Sube lo pendiente y cierra Steam. Llamar antes de get_tree().quit().
func flush() -> void:
	if _cloud_dirty:
		push_cloud_save(GameState.save_path)
	backend.clear_rich_presence()


func _exit_tree() -> void:
	backend.shutdown()


func _choose_backend() -> void:
	var steam_config := steam_settings()
	var disable_argument := str(config.get("disable_argument", "--no-steam"))
	var disabled := OS.get_cmdline_args().has(disable_argument) or OS.get_cmdline_user_args().has(disable_argument)
	if bool(steam_config.get("enabled", true)) and not disabled and TRushSteamBackend.is_supported():
		var steam := TRushSteamBackend.new()
		if steam.initialize(steam_config):
			set_backend(steam)
			return
	set_backend(TRushPlatformBackend.new())


## Cambia el backend (los tests usan uno sin conexión con nube simulada).
func set_backend(new_backend: TRushPlatformBackend) -> void:
	backend = new_backend
	backend.initialize(steam_settings())
	_last_cloud_push_msec = -1
	_cloud_dirty = false
	backend_changed.emit(backend.backend_name())


func steam_settings() -> Dictionary:
	var value: Variant = config.get("steam", {})
	return value as Dictionary if value is Dictionary else {}


func is_steam() -> bool:
	return backend.is_online()


func backend_name() -> String:
	return backend.backend_name()


# --- Logros --------------------------------------------------------------

func _on_achievement_unlocked(achievement: Dictionary) -> void:
	unlock_achievement(achievement)


func unlock_achievement(achievement: Dictionary) -> bool:
	return backend.unlock_achievement(str(achievement.get("steam_api_name", "")))


## Reenvía todos los logros del guardado (por si se ganaron sin Steam).
func sync_achievements() -> void:
	for achievement in GameData.achievements:
		if GameState.achievements.has(str(achievement.get("id", ""))):
			unlock_achievement(achievement)


# --- Rich Presence -------------------------------------------------------

## state: "menu" o "playing". Para "playing" se agregan bioma y porcentaje.
func set_presence(state: String, biome_id: String = "", percent: int = -1) -> void:
	var presets: Variant = config.get("rich_presence", {})
	var values: Dictionary = {}
	if presets is Dictionary and (presets as Dictionary).get(state, {}) is Dictionary:
		values = ((presets as Dictionary)[state] as Dictionary).duplicate()
	if not biome_id.is_empty():
		values["biome"] = biome_id
	if percent >= 0:
		values["percent"] = str(percent)
	values["status"] = _status_text(state, biome_id, percent)
	if values != backend.presence:
		backend.set_rich_presence(values)


func _status_text(state: String, biome_id: String, percent: int) -> String:
	if state != "playing":
		return tr("En el menú")
	var biome_name := tr(str((GameData.biome_defs.get(biome_id, {}) as Dictionary).get("display_name", "")))
	return tr("Restaurando %s (%d%%)") % [biome_name, maxi(0, percent)]


# --- Steam Cloud ---------------------------------------------------------

func cloud_file_name() -> String:
	return str(steam_settings().get("cloud_file", "trush_save.json"))


func _on_game_saved() -> void:
	_cloud_dirty = true
	var interval_msec := int(float(steam_settings().get("cloud_push_min_interval_seconds", 120.0)) * 1000.0)
	if _last_cloud_push_msec < 0 or Time.get_ticks_msec() - _last_cloud_push_msec >= interval_msec:
		push_cloud_save(GameState.save_path)


## Sube el guardado local a la nube. Devuelve true si se subió.
func push_cloud_save(local_path: String) -> bool:
	if not backend.is_cloud_available() or not FileAccess.file_exists(local_path):
		return false
	var bytes := FileAccess.get_file_as_bytes(local_path)
	if bytes.is_empty() or not backend.cloud_write(cloud_file_name(), bytes):
		return false
	_last_cloud_push_msec = Time.get_ticks_msec()
	_cloud_dirty = false
	return true


## Si la copia de la nube es más nueva, reemplaza la local (que queda como
## respaldo en *.before_cloud). Devuelve true si se usó la de la nube.
func pull_cloud_save(local_path: String) -> bool:
	if not backend.is_cloud_available():
		return false
	var bytes := backend.cloud_read(cloud_file_name())
	var cloud_time := saved_at(bytes)
	if cloud_time <= 0:
		return false
	var local_time := 0
	if FileAccess.file_exists(local_path):
		local_time = saved_at(FileAccess.get_file_as_bytes(local_path))
	if cloud_time <= local_time:
		return false
	if FileAccess.file_exists(local_path):
		var backup := FileAccess.open(local_path + LOCAL_BACKUP_SUFFIX, FileAccess.WRITE)
		if backup != null:
			backup.store_buffer(FileAccess.get_file_as_bytes(local_path))
			backup.close()
	var file := FileAccess.open(local_path, FileAccess.WRITE)
	if file == null:
		push_error("Platform: no se pudo escribir el guardado bajado de la nube en %s." % local_path)
		return false
	file.store_buffer(bytes)
	file.close()
	return true


## Marca de tiempo "saved_at_unix" de un guardado JSON; 0 si no es válido.
static func saved_at(bytes: PackedByteArray) -> int:
	if bytes.is_empty():
		return 0
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return 0
	return int((json.data as Dictionary).get("saved_at_unix", 0))
