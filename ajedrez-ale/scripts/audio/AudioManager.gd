extends Node

## Sistema de audio Plug-and-Play (Autoload).
## Si un archivo .wav o .ogg no existe todavía en res://assets/audio/, se ignora silenciosamente
## sin errores ni crasheos. Al arrastrar el audio con el nombre correcto, funciona al instante.

const AUDIO_ROOT := "res://assets/audio"
const PREFS_PATH := "user://audio_prefs.cfg"
const RANDOM_PET_MOVE_CHANCE := 0.15
const VOICE_BUS_NAME := &"Voice"
const MUSIC_BUS_NAME := &"Music"
const DEFAULT_VOICE_GAIN_DB := -3.0
const BGM_TARGET_DB := -12.0

## Ajuste de volumen por archivo para equilibrar voces/memes y evitar earrape
const VOICE_GAIN_DB: Dictionary = {
	"morgana/capture_die": -9.5,
	"arya/capture_die": -4.5,
}

const ARYA_VARIANTS: PackedStringArray = ["bark_1", "bark_2", "bark_3"]
const MORGANA_VARIANTS: PackedStringArray = ["meow_1", "meow_2", "meow_3"]

signal mute_changed(muted: bool)

var is_muted: bool = false

## Canal 1: Sonidos de tablero y UI (con variación de tono en jugadas normales)
var sfx_board: AudioStreamPlayer
## Canal 2: Voces y memes de Arya y Morgana (bus dedicado con compresor + limitador anti-earrape)
var sfx_voice: AudioStreamPlayer
## Canal 3: Música de fondo continua en loop suave entre Menú y Partida
var bgm_player: AudioStreamPlayer

var _stream_cache: Dictionary = {} # "category/name" -> AudioStream
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _bgm_tween: Tween


func _ready() -> void:
	_rng.randomize()
	_setup_voice_bus()
	_setup_music_bus()

	sfx_board = AudioStreamPlayer.new()
	sfx_board.name = "SfxBoard"
	sfx_board.volume_db = -1.5
	add_child(sfx_board)

	sfx_voice = AudioStreamPlayer.new()
	sfx_voice.name = "SfxVoice"
	sfx_voice.bus = VOICE_BUS_NAME
	add_child(sfx_voice)

	bgm_player = AudioStreamPlayer.new()
	bgm_player.name = "BgmPlayer"
	bgm_player.bus = MUSIC_BUS_NAME
	bgm_player.volume_db = BGM_TARGET_DB
	bgm_player.finished.connect(_on_bgm_finished)
	add_child(bgm_player)

	_load_mute_pref()
	call_deferred("start_bgm")


func _setup_music_bus() -> void:
	var bus_idx := AudioServer.get_bus_index(MUSIC_BUS_NAME)
	if bus_idx == -1:
		AudioServer.add_bus()
		bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_idx, MUSIC_BUS_NAME)
		AudioServer.set_bus_send(bus_idx, &"Master")

		# Limitador suave para que el soundtrack nunca sature ni tape las piezas
		var limiter := AudioEffectLimiter.new()
		limiter.ceiling_db = -6.0
		limiter.threshold_db = -10.0
		AudioServer.add_bus_effect(bus_idx, limiter)


func start_bgm() -> void:
	if bgm_player == null:
		return
	var stream := _resolve_stream("music", "bgm")
	if stream == null:
		return

	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true

	if bgm_player.stream != stream:
		bgm_player.stream = stream

	if is_muted:
		bgm_player.stream_paused = true
		return

	if not bgm_player.playing:
		bgm_player.volume_db = -34.0
		bgm_player.stream_paused = false
		bgm_player.play()
		_fade_bgm_to(BGM_TARGET_DB, 1.2)
	elif bgm_player.stream_paused:
		bgm_player.stream_paused = false
		_fade_bgm_to(BGM_TARGET_DB, 0.45)


func _on_bgm_finished() -> void:
	if not is_muted and bgm_player != null and bgm_player.stream != null:
		bgm_player.play()


func _fade_bgm_to(target_db: float, duration: float) -> void:
	if _bgm_tween != null and is_instance_valid(_bgm_tween):
		_bgm_tween.kill()
	_bgm_tween = create_tween()
	_bgm_tween.tween_property(bgm_player, "volume_db", target_db, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _setup_voice_bus() -> void:
	var bus_idx := AudioServer.get_bus_index(VOICE_BUS_NAME)
	if bus_idx == -1:
		AudioServer.add_bus()
		bus_idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(bus_idx, VOICE_BUS_NAME)
		AudioServer.set_bus_send(bus_idx, &"Master")

		# 1. Compresor suave para domar picos fuertes (ej. screaming cat)
		var comp := AudioEffectCompressor.new()
		comp.threshold = -16.0
		comp.ratio = 5.0
		comp.attack_us = 2000.0
		comp.release_ms = 120.0
		comp.gain = 0.0
		AudioServer.add_bus_effect(bus_idx, comp)

		# 2. Filtro paso-bajo suave para redondear agudos estridentes
		var lp := AudioEffectLowPassFilter.new()
		lp.cutoff_hz = 5800.0
		lp.resonance = 0.5
		AudioServer.add_bus_effect(bus_idx, lp)

		# 3. Limitador final que impide saturación/earrape en celular
		var limiter := AudioEffectLimiter.new()
		limiter.ceiling_db = -3.0
		limiter.threshold_db = -6.0
		AudioServer.add_bus_effect(bus_idx, limiter)


func toggle_mute() -> bool:
	set_muted(not is_muted)
	return is_muted


func set_muted(muted: bool) -> void:
	if is_muted == muted:
		return
	is_muted = muted
	if is_muted:
		if sfx_board != null:
			sfx_board.stop()
		if sfx_voice != null:
			sfx_voice.stop()
		if bgm_player != null:
			bgm_player.stream_paused = true
	else:
		start_bgm()
	_save_mute_pref()
	mute_changed.emit(is_muted)


func clear_cache() -> void:
	_stream_cache.clear()


func play_ui_click() -> void:
	play_board("ui_click", false)


func play_board(sound_name: String, vary_pitch: bool = false) -> bool:
	if is_muted or sfx_board == null:
		return false
	var stream := _resolve_stream("board", sound_name)
	if stream == null:
		return false
	sfx_board.stream = stream
	sfx_board.pitch_scale = _rng.randf_range(0.95, 1.05) if vary_pitch else 1.0
	sfx_board.play()
	return true


func play_voice(character: String, sound_name: String) -> bool:
	if is_muted or sfx_voice == null:
		return false
	var stream := _resolve_stream(character, sound_name)
	if stream == null:
		return false
	var key := "%s/%s" % [character, sound_name]
	sfx_voice.stream = stream
	sfx_voice.volume_db = float(VOICE_GAIN_DB.get(key, DEFAULT_VOICE_GAIN_DB))
	sfx_voice.pitch_scale = 1.0
	sfx_voice.play()
	return true


func play_random_pet_sfx(character: String) -> bool:
	if is_muted or sfx_voice == null:
		return false
	var variants := ARYA_VARIANTS if character == "arya" else MORGANA_VARIANTS
	var available: Array[AudioStream] = []
	for sound_name in variants:
		var stream := _resolve_stream(character, sound_name)
		if stream != null:
			available.append(stream)
	if available.is_empty():
		return false
	var chosen := available[_rng.randi_range(0, available.size() - 1)]
	sfx_voice.stream = chosen
	sfx_voice.volume_db = DEFAULT_VOICE_GAIN_DB
	sfx_voice.pitch_scale = 1.0
	sfx_voice.play()
	return true


## Reproduce el feedback completo (tablero + voz independiente) tras un movimiento local.
func play_move_feedback(move_result: Dictionary) -> void:
	if is_muted:
		return

	var status: String = str(move_result.get("status", "playing"))
	var winner: String = str(move_result.get("winner", ""))
	var in_check: bool = bool(move_result.get("in_check", false))
	var is_capture: bool = bool(move_result.get("is_capture", false))
	var is_castling: bool = bool(move_result.get("is_castling", false))
	var is_promotion: bool = bool(move_result.get("is_promotion", false))

	var mover_color := PieceAssets.get_color(str(move_result.get("piece", "")))
	var mover_pet := _color_to_pet(mover_color)
	var victim_color := PieceAssets.get_color(str(move_result.get("captured", "")))
	var victim_pet := _color_to_pet(victim_color)

	# 1. Canal del tablero (sfx_board)
	if status == "checkmate":
		play_board("win", false)
	elif status == "draw" or status == "stalemate":
		play_board("draw", false)
	elif in_check:
		play_board("check", false)
	elif is_promotion:
		play_board("promote", false)
	elif is_castling:
		play_board("castle", false)
	elif is_capture:
		play_board("capture", true)
	else:
		play_board("move", true)

	# 2. Canal de voces de Arya / Morgana (sfx_voice)
	if status == "checkmate" and winner != "":
		play_voice(_color_to_pet(winner), "win")
	elif in_check and mover_pet != "":
		play_voice(mover_pet, "check")
	elif is_capture and victim_pet != "":
		play_voice(victim_pet, "capture_die")
	elif (is_castling or is_promotion) and mover_pet != "":
		play_random_pet_sfx(mover_pet)
	elif mover_pet != "" and _rng.randf() < RANDOM_PET_MOVE_CHANCE:
		play_random_pet_sfx(mover_pet)


## Reproduce feedback cuando llega una jugada del rival por polling online.
func play_remote_move_feedback(
	status: String,
	winner: String,
	in_check: bool,
	mover_color: String,
	captured_color: String
) -> void:
	if is_muted:
		return

	var mover_pet := _color_to_pet(mover_color)
	var victim_pet := _color_to_pet(captured_color)

	# 1. Canal del tablero
	if status == "checkmate":
		play_board("win", false)
	elif status == "draw" or status == "stalemate":
		play_board("draw", false)
	elif in_check:
		play_board("check", false)
	else:
		if not play_board("turn_ping", false):
			play_board("capture" if captured_color != "" else "move", true)

	# 2. Canal de voces
	if status == "checkmate" and winner != "":
		play_voice(_color_to_pet(winner), "win")
	elif in_check and mover_pet != "":
		play_voice(mover_pet, "check")
	elif victim_pet != "":
		play_voice(victim_pet, "capture_die")
	elif mover_pet != "" and _rng.randf() < RANDOM_PET_MOVE_CHANCE:
		play_random_pet_sfx(mover_pet)


func _color_to_pet(color: String) -> String:
	if color == "white":
		return "arya"
	if color == "black":
		return "morgana"
	return ""


func _resolve_stream(category: String, sound_name: String) -> AudioStream:
	var cache_key := "%s/%s" % [category, sound_name]
	if _stream_cache.has(cache_key):
		return _stream_cache[cache_key]

	for ext in ["ogg", "wav", "mp3"]:
		var path := "%s/%s/%s.%s" % [AUDIO_ROOT, category, sound_name, ext]
		if ResourceLoader.exists(path):
			var loaded := ResourceLoader.load(path)
			if loaded is AudioStream:
				_stream_cache[cache_key] = loaded
				return loaded
	return null


func _load_mute_pref() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(PREFS_PATH) == OK:
		is_muted = bool(cfg.get_value("audio", "muted", false))


func _save_mute_pref() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "muted", is_muted)
	cfg.save(PREFS_PATH)
