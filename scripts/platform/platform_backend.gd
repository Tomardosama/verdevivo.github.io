class_name TRushPlatformBackend
extends RefCounted
## Backend de plataforma sin conexión: es el que se usa cuando no hay Steam.
## Todas las llamadas funcionan y no hacen nada visible; guarda lo último que
## se le pidió para que los tests puedan comprobar qué recibiría Steam.
## El backend de Steam (TRushSteamBackend) hereda de este y reemplaza cada método.

## Logros desbloqueados en esta sesión (nombres de API de Steam).
var unlocked: Array[String] = []
## Último Rich Presence enviado (clave → valor).
var presence: Dictionary = {}
## Nube simulada: archivo → bytes. Solo se usa si cloud_enabled es true (tests).
var cloud_files: Dictionary = {}
var cloud_timestamps: Dictionary = {}
var cloud_enabled: bool = false


## Nombre corto para el menú y los logs.
func backend_name() -> String:
	return "offline"


## Devuelve true si el backend quedó listo.
func initialize(_config: Dictionary) -> bool:
	return true


func is_online() -> bool:
	return false


## Se llama cada frame (Steam necesita procesar sus callbacks).
func process() -> void:
	pass


func shutdown() -> void:
	pass


func player_name() -> String:
	return ""


## Devuelve true si el logro quedó marcado (o ya lo estaba).
func unlock_achievement(api_name: String) -> bool:
	if api_name.is_empty():
		return false
	if not unlocked.has(api_name):
		unlocked.append(api_name)
	return true


func is_achievement_unlocked(api_name: String) -> bool:
	return unlocked.has(api_name)


func set_rich_presence(values: Dictionary) -> void:
	presence = values.duplicate()


func clear_rich_presence() -> void:
	presence = {}


func is_cloud_available() -> bool:
	return cloud_enabled


func cloud_write(file_name: String, bytes: PackedByteArray) -> bool:
	if not cloud_enabled:
		return false
	cloud_files[file_name] = bytes
	cloud_timestamps[file_name] = int(Time.get_unix_time_from_system())
	return true


## Bytes del archivo en la nube; vacío si no existe.
func cloud_read(file_name: String) -> PackedByteArray:
	if not cloud_enabled or not cloud_files.has(file_name):
		return PackedByteArray()
	return cloud_files[file_name]
