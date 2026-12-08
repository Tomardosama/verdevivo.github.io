class_name TRushSteamBackend
extends TRushPlatformBackend
## Backend de Steam sobre GodotSteam (extensión GDExtension, addons/godotsteam).
## Solo se crea si el singleton "Steam" existe, así que el juego compila y corre
## sin el plugin. Las llamadas van por Object.call() para no depender de que el
## identificador Steam exista al analizar el script.

const SINGLETON := "Steam"
const INIT_OK := 0

var _steam: Object
var _online: bool = false
var _cloud: bool = false


static func is_supported() -> bool:
	return Engine.has_singleton(SINGLETON)


func backend_name() -> String:
	return "steam"


func initialize(config: Dictionary) -> bool:
	if not is_supported():
		return false
	_steam = Engine.get_singleton(SINGLETON)
	var app_id := int(config.get("app_id", 0))
	var result: Variant = _init_steam(app_id)
	var status := INIT_OK
	var verbal := ""
	if result is Dictionary:
		status = int((result as Dictionary).get("status", INIT_OK))
		verbal = str((result as Dictionary).get("verbal", ""))
	elif result is bool:
		status = INIT_OK if bool(result) else -1
	if status != INIT_OK:
		push_warning("Platform: Steam no se inicializó (%d %s); se juega sin Steam." % [status, verbal])
		_steam = null
		return false
	_online = true
	_cloud = bool(_steam.call("isCloudEnabledForAccount")) and bool(_steam.call("isCloudEnabledForApp"))
	return true


## GodotSteam cambió la firma de steamInitEx: antes (retrieve_stats, app_id,
## embed_callbacks) y desde la 4.13 (app_id, embed_callbacks).
func _init_steam(app_id: int) -> Variant:
	if _steam.has_method("steamInitEx"):
		if _steam.get_method_argument_count("steamInitEx") >= 3:
			return _steam.call("steamInitEx", true, app_id, false)
		return _steam.call("steamInitEx", app_id, false)
	if _steam.has_method("steamInit"):
		var legacy: Variant = _steam.call("steamInit", true)
		if legacy is Dictionary:
			# steamInit devolvía status 1 cuando todo iba bien.
			return {"status": INIT_OK if int((legacy as Dictionary).get("status", 0)) == 1 else -1}
		return legacy
	return {"status": -1, "verbal": "GodotSteam sin steamInitEx"}


func is_online() -> bool:
	return _online


func process() -> void:
	if _online:
		_steam.call("run_callbacks")


func shutdown() -> void:
	if _online and _steam.has_method("steamShutdown"):
		_steam.call("steamShutdown")
	_online = false


func player_name() -> String:
	return str(_steam.call("getPersonaName")) if _online else ""


func unlock_achievement(api_name: String) -> bool:
	if not _online or api_name.is_empty():
		return false
	if is_achievement_unlocked(api_name):
		return true
	if not bool(_steam.call("setAchievement", api_name)):
		push_warning("Platform: Steam rechazó el logro %s (¿está creado en Steamworks?)." % api_name)
		return false
	_steam.call("storeStats")
	if not unlocked.has(api_name):
		unlocked.append(api_name)
	return true


func is_achievement_unlocked(api_name: String) -> bool:
	if not _online:
		return false
	var result: Variant = _steam.call("getAchievement", api_name)
	return result is Dictionary and bool((result as Dictionary).get("achieved", false))


func set_rich_presence(values: Dictionary) -> void:
	presence = values.duplicate()
	if not _online:
		return
	for key: Variant in values:
		_steam.call("setRichPresence", str(key), str(values[key]))


func clear_rich_presence() -> void:
	presence = {}
	if _online:
		_steam.call("clearRichPresence")


func is_cloud_available() -> bool:
	return _online and _cloud


func cloud_write(file_name: String, bytes: PackedByteArray) -> bool:
	if not is_cloud_available():
		return false
	return bool(_steam.call("fileWrite", file_name, bytes, bytes.size()))


func cloud_read(file_name: String) -> PackedByteArray:
	if not is_cloud_available() or not bool(_steam.call("fileExists", file_name)):
		return PackedByteArray()
	var size := int(_steam.call("getFileSize", file_name))
	if size <= 0:
		return PackedByteArray()
	var result: Variant = _steam.call("fileRead", file_name, size)
	if result is Dictionary:
		var buffer: Variant = (result as Dictionary).get("buf", PackedByteArray())
		if buffer is PackedByteArray:
			return buffer
	return PackedByteArray()
