extends Node
## Autoload AudioManager: buses Música / Efectos (SFX) / Ambiente, música y ambiente
## por bioma con fundido, y efectos con un grupo de reproductores reutilizables.
## Las rutas están en data/audio/audio.json y data/biomes/*.json. Si un archivo todavía
## no existe (ver docs/ASSETS_NEEDED.md), los efectos usan un tono sintetizado en
## memoria y la música/ambiente simplemente no suenan: nunca hay error.

const CATALOG_PATH := "res://data/audio/audio.json"
const MIX_RATE: int = 22050

var catalog: Dictionary = {}
var music_player: AudioStreamPlayer
var ambient_player: AudioStreamPlayer
var current_music: String = ""
var current_ambient: String = ""
var _sfx_players: Array[AudioStreamPlayer] = []
var _next_player: int = 0
var _stream_cache: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var raw: Variant = GameData.read_json(CATALOG_PATH)
	if raw is Dictionary:
		catalog = raw
	ensure_buses()
	music_player = _make_player("Music")
	ambient_player = _make_player("Ambient")
	for i in range(int(catalog.get("sfx_pool_size", 8))):
		_sfx_players.append(_make_player("SFX"))


## Crea los buses que falten, enviados al Master.
func ensure_buses() -> void:
	for bus_name: Variant in catalog.get("buses", ["Music", "SFX", "Ambient"]):
		if AudioServer.get_bus_index(str(bus_name)) >= 0:
			continue
		AudioServer.add_bus()
		var index := AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, str(bus_name))
		AudioServer.set_bus_send(index, "Master")


## Reproduce un efecto del catálogo. `pitch` permite subir el tono (por ejemplo, con el combo).
func play_sfx(sfx_id: String, pitch: float = 1.0) -> void:
	var stream := sfx_stream(sfx_id)
	if stream == null or _sfx_players.is_empty():
		return
	var entry: Dictionary = (catalog.get("sfx", {}) as Dictionary).get(sfx_id, {})
	var player := _sfx_players[_next_player]
	_next_player = (_next_player + 1) % _sfx_players.size()
	player.stream = stream
	player.volume_db = float(entry.get("volume_db", 0.0))
	player.pitch_scale = clampf(pitch, 0.25, 4.0)
	player.play()


## Archivo del efecto si existe; si no, un tono sintetizado a partir de "fallback".
func sfx_stream(sfx_id: String) -> AudioStream:
	if _stream_cache.has(sfx_id):
		return _stream_cache[sfx_id]
	var entry: Dictionary = (catalog.get("sfx", {}) as Dictionary).get(sfx_id, {})
	if entry.is_empty():
		return null
	var stream := _load_stream(str(entry.get("path", "")))
	if stream == null:
		stream = synthesize(entry.get("fallback", {}))
	_stream_cache[sfx_id] = stream
	return stream


## Música del bioma (o del menú). No hace nada si el archivo no está.
func play_music(path: String) -> void:
	if path == current_music:
		return
	current_music = path
	_crossfade(music_player, _load_stream(path))


func play_ambient(path: String) -> void:
	if path == current_ambient:
		return
	current_ambient = path
	_crossfade(ambient_player, _load_stream(path))


func play_biome_audio(biome: Dictionary) -> void:
	play_music(str(biome.get("music", "")))
	play_ambient(str((catalog.get("ambient", {}) as Dictionary).get(str(biome.get("id", "")), "")))


func play_menu_music() -> void:
	play_music(str(catalog.get("menu_music", "")))
	play_ambient("")


## Genera un sonido corto (seno, cuadrada, triangular o ruido) con envolvente.
func synthesize(fallback: Dictionary) -> AudioStreamWAV:
	var duration := clampf(float(fallback.get("duration", 0.1)), 0.01, 2.0)
	var frequency := float(fallback.get("frequency", 440.0))
	var wave := str(fallback.get("wave", "sine"))
	var samples := int(duration * MIX_RATE)
	var data := PackedByteArray()
	data.resize(samples * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(wave) + int(frequency)
	for i in range(samples):
		var t := float(i) / MIX_RATE
		var phase := fmod(t * frequency, 1.0)
		var value: float
		match wave:
			"square":
				value = 1.0 if phase < 0.5 else -1.0
			"triangle":
				value = 4.0 * absf(phase - 0.5) - 1.0
			"noise":
				value = rng.randf_range(-1.0, 1.0)
			_:
				value = sin(TAU * phase)
		# Ataque corto y caída exponencial: suena a "clic" y no a pitido.
		var envelope := minf(1.0, t / 0.005) * exp(-4.0 * t / duration)
		data.encode_s16(i * 2, int(clampf(value * envelope * 0.6, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream


func _crossfade(player: AudioStreamPlayer, stream: AudioStream) -> void:
	var fade := float(catalog.get("music_fade_seconds", 1.0))
	var tween := create_tween()
	if player.playing:
		tween.tween_property(player, "volume_db", -40.0, fade)
	tween.tween_callback(func() -> void:
		player.stop()
		player.stream = stream
		if stream != null:
			player.volume_db = -40.0
			player.play())
	if stream != null:
		tween.tween_property(player, "volume_db", 0.0, fade)


func _load_stream(path: String) -> AudioStream:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as AudioStream


func _make_player(bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player
