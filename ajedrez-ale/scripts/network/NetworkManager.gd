extends Node

## Autoload encargado de toda la comunicación REST con Supabase.
## Usa dos nodos HTTPRequest independientes (_action_http y _poll_http) para que
## el polling periódico cada 2 segundos nunca bloquee ni cancele el envío de jugadas.

# ==============================================================================
# CONFIGURACIÓN DE SUPABASE (OBLIGATORIO PARA MODO ONLINE)
# Obtén estos valores en tu panel de Supabase:
#   1. Project Settings -> API -> Project URL
#   2. Project Settings -> API -> Project API keys -> anon / public
# ==============================================================================
const SUPABASE_URL: String = "https://pjueoeohkkmwuxueixyu.supabase.co"
const SUPABASE_ANON_KEY: String = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InBqdWVvZW9oa2ttd3V4dWVpeHl1Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTgxMzQzMDcsImV4cCI6MjExMzcxMDMwN30.fVyI8gcqU6ztWjughb8zwTwAxzsCzJTUQqI2wj8QovQ"

const TABLE_NAME: String = "chess_games"
const POLL_INTERVAL_SEC: float = 2.0
const CODE_ALPHABET: String = "ABCDEFGHJKLMNPQRSTUVWXYZ" # 24 letras legibles (sin O, 0, I, 1)
const MAX_CREATE_RETRIES: int = 3

signal room_created(game_data: Dictionary)
signal room_joined(game_data: Dictionary)
signal game_state_updated(game_data: Dictionary)
signal move_sent(game_data: Dictionary)
signal game_reset(game_data: Dictionary)
signal request_error(action: String, message: String)

## Estado de la sesión actual (compartido entre MainMenu y GameScreen)
var is_online: bool = false
var room_code: String = ""
var local_player_color: String = "" # "white" (Arya), "black" (Morgana) o "" (local)
var last_known_state: Dictionary = {}

var _action_http: HTTPRequest
var _poll_http: HTTPRequest
var _poll_timer: Timer

var _action_busy: bool = false
var _current_action: String = ""
var _pending_code: String = ""
var _create_retry_count: int = 0

var _poll_busy: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()

	# HTTPRequest #1: exclusivo para acciones (create, join, send_move, reset)
	_action_http = HTTPRequest.new()
	_action_http.name = "ActionHTTPRequest"
	_action_http.timeout = 12.0
	_action_http.request_completed.connect(_on_action_request_completed)
	add_child(_action_http)

	# HTTPRequest #2: exclusivo para polling periódico
	_poll_http = HTTPRequest.new()
	_poll_http.name = "PollHTTPRequest"
	_poll_http.timeout = 8.0
	_poll_http.request_completed.connect(_on_poll_request_completed)
	add_child(_poll_http)

	# Timer de polling cada 2.0 segundos
	_poll_timer = Timer.new()
	_poll_timer.name = "PollTimer"
	_poll_timer.wait_time = POLL_INTERVAL_SEC
	_poll_timer.one_shot = false
	_poll_timer.autostart = false
	_poll_timer.timeout.connect(_on_poll_timer_timeout)
	add_child(_poll_timer)


func is_configured() -> bool:
	var url := SUPABASE_URL.strip_edges()
	var key := SUPABASE_ANON_KEY.strip_edges()
	if url.is_empty() or key.is_empty():
		return false
	if url.contains("TU-PROYECTO") or key.contains("PEGA_AQUI"):
		return false
	return url.begins_with("https://") or url.begins_with("http://")


func is_action_busy() -> bool:
	return _action_busy


func setup_local_session() -> void:
	leave_room()
	is_online = false
	local_player_color = ""


func leave_room() -> void:
	stop_polling()
	if _action_http != null and _action_busy:
		_action_http.cancel_request()
	if _poll_http != null and _poll_busy:
		_poll_http.cancel_request()
	_action_busy = false
	_poll_busy = false
	_current_action = ""
	_pending_code = ""
	_create_retry_count = 0
	is_online = false
	room_code = ""
	local_player_color = ""
	last_known_state = {}


func generate_room_code() -> String:
	var code := ""
	var length := CODE_ALPHABET.length()
	for _i in range(4):
		code += CODE_ALPHABET[_rng.randi_range(0, length - 1)]
	return code


func create_room() -> void:
	if not _ensure_configured("create_room"):
		return
	if _action_busy:
		return

	_create_retry_count = 0
	_send_create_room_request()


func join_room(code: String) -> void:
	if not _ensure_configured("join_room"):
		return
	if _action_busy:
		return

	var clean_code := _sanitize_code(code)
	if clean_code.length() != 4:
		request_error.emit("join_room", "Ingresa un código válido de 4 letras.")
		return

	_pending_code = clean_code
	var url := "%s?room_code=eq.%s&select=*" % [_endpoint(), clean_code.uri_encode()]
	_start_action_request("join_lookup", url, HTTPClient.METHOD_GET, "", false)


func send_move(
	p_room_code: String,
	board_state: String,
	next_turn: String,
	last_move: String,
	p_status: String,
	move_count: int
) -> void:
	if not _ensure_configured("send_move"):
		return
	if _action_busy:
		request_error.emit("send_move", "Espera un momento, aún se está enviando la jugada anterior.")
		return

	var clean_code := _sanitize_code(p_room_code)
	var payload := {
		"board_state": board_state,
		"current_turn": next_turn,
		"last_move": last_move,
		"status": p_status,
		"move_count": move_count,
	}
	var url := "%s?room_code=eq.%s" % [_endpoint(), clean_code.uri_encode()]
	_start_action_request("send_move", url, HTTPClient.METHOD_PATCH, JSON.stringify(payload), true)


func reset_game(p_room_code: String = "", keep_waiting: bool = false) -> void:
	if not _ensure_configured("reset_game"):
		return
	if _action_busy:
		return

	var target_code := _sanitize_code(p_room_code if p_room_code != "" else room_code)
	if target_code.length() != 4:
		request_error.emit("reset_game", "Código de sala inválido.")
		return

	var payload := {
		"board_state": ChessEngine.STARTING_FEN,
		"current_turn": "white",
		"last_move": "",
		"status": "waiting" if keep_waiting else "playing",
		"move_count": 0,
	}
	var url := "%s?room_code=eq.%s" % [_endpoint(), target_code.uri_encode()]
	_start_action_request("reset_game", url, HTTPClient.METHOD_PATCH, JSON.stringify(payload), true)


func poll_game(p_room_code: String = "") -> void:
	if not is_online or not is_configured():
		return
	if _poll_busy or _action_busy:
		return

	var target_code := _sanitize_code(p_room_code if p_room_code != "" else room_code)
	if target_code.length() != 4:
		return

	_poll_busy = true
	var url := "%s?room_code=eq.%s&select=*" % [_endpoint(), target_code.uri_encode()]
	var err := _poll_http.request(url, _build_headers(false), HTTPClient.METHOD_GET)
	if err != OK:
		_poll_busy = false


func start_polling() -> void:
	if not is_online or room_code == "":
		return
	if _poll_timer.is_stopped():
		_poll_timer.start(POLL_INTERVAL_SEC)


func stop_polling() -> void:
	if _poll_timer != null and not _poll_timer.is_stopped():
		_poll_timer.stop()


func _send_create_room_request() -> void:
	var new_code := generate_room_code()
	_pending_code = new_code
	var payload := {
		"room_code": new_code,
		"board_state": ChessEngine.STARTING_FEN,
		"current_turn": "white",
		"last_move": "",
		"status": "waiting",
		"move_count": 0,
	}
	_start_action_request("create_room", _endpoint(), HTTPClient.METHOD_POST, JSON.stringify(payload), true)


func _start_action_request(
	action: String,
	url: String,
	method: int,
	body: String,
	prefer_representation: bool
) -> void:
	_action_busy = true
	_current_action = action
	var headers := _build_headers(prefer_representation)
	var err := _action_http.request(url, headers, method, body)
	if err != OK:
		_action_busy = false
		_current_action = ""
		request_error.emit(action, "No se pudo iniciar la conexión (error %d)." % err)


func _on_poll_timer_timeout() -> void:
	poll_game()


func _on_action_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	var action := _current_action
	var public_action := "join_room" if action in ["join_lookup", "join_activate"] else action
	_action_busy = false
	_current_action = ""

	if result != HTTPRequest.RESULT_SUCCESS:
		request_error.emit(public_action, _friendly_transport_error(result))
		return

	var body_text := body.get_string_from_utf8()

	# Si el código generado ya existía (409 Conflict), reintentar automáticamente
	if action == "create_room" and response_code == 409 and _create_retry_count < MAX_CREATE_RETRIES:
		_create_retry_count += 1
		_send_create_room_request()
		return

	if response_code < 200 or response_code >= 300:
		request_error.emit(public_action, _friendly_http_error(response_code, body_text))
		return

	var rows := _parse_rows(body_text)
	match action:
		"create_room":
			if rows.is_empty():
				request_error.emit("create_room", "Supabase no devolvió los datos de la sala creada.")
				return
			var row: Dictionary = rows[0]
			is_online = true
			room_code = str(row.get("room_code", _pending_code))
			local_player_color = "white"
			last_known_state = row
			room_created.emit(row)

		"join_lookup":
			if rows.is_empty():
				request_error.emit("join_room", "No existe ninguna sala con el código %s." % _pending_code)
				return
			var row: Dictionary = rows[0]
			if str(row.get("status", "waiting")) == "waiting":
				# Marcar la partida como activa ("playing") para avisar a Arya
				var patch_url := "%s?room_code=eq.%s" % [_endpoint(), _pending_code.uri_encode()]
				var patch_body := JSON.stringify({"status": "playing"})
				_start_action_request("join_activate", patch_url, HTTPClient.METHOD_PATCH, patch_body, true)
			else:
				# Si Morgana vuelve a entrar a una sala ya iniciada, reconecta sin alterar el estado
				is_online = true
				room_code = str(row.get("room_code", _pending_code))
				local_player_color = "black"
				last_known_state = row
				room_joined.emit(row)

		"join_activate":
			if rows.is_empty():
				request_error.emit("join_room", "No se pudo activar la sala %s." % _pending_code)
				return
			var row: Dictionary = rows[0]
			is_online = true
			room_code = str(row.get("room_code", _pending_code))
			local_player_color = "black"
			last_known_state = row
			room_joined.emit(row)

		"send_move":
			if rows.is_empty():
				request_error.emit("send_move", "La sala ya no existe en el servidor.")
				return
			var row: Dictionary = rows[0]
			last_known_state = row
			move_sent.emit(row)

		"reset_game":
			if rows.is_empty():
				request_error.emit("reset_game", "No se pudo reiniciar la sala en Supabase.")
				return
			var row: Dictionary = rows[0]
			last_known_state = row
			game_reset.emit(row)


func _on_poll_request_completed(
	result: int,
	response_code: int,
	_headers: PackedStringArray,
	body: PackedByteArray
) -> void:
	_poll_busy = false

	# Descartar respuestas viejas si ya salimos de la sala o hay una acción enviándose
	if not is_online or _action_busy:
		return
	if result != HTTPRequest.RESULT_SUCCESS or response_code < 200 or response_code >= 300:
		return

	var rows := _parse_rows(body.get_string_from_utf8())
	if rows.is_empty():
		return

	var row: Dictionary = rows[0]
	if str(row.get("room_code", "")) != room_code:
		return

	last_known_state = row
	game_state_updated.emit(row)


func _endpoint() -> String:
	return SUPABASE_URL.strip_edges().trim_suffix("/") + "/rest/v1/" + TABLE_NAME


func _build_headers(prefer_representation: bool) -> PackedStringArray:
	var key := SUPABASE_ANON_KEY.strip_edges()
	var headers := PackedStringArray([
		"apikey: " + key,
		"Authorization: Bearer " + key,
		"Content-Type: application/json",
	])
	if prefer_representation:
		headers.append("Prefer: return=representation")
	return headers


func _ensure_configured(action: String) -> bool:
	if is_configured():
		return true
	request_error.emit(
		action,
		"Configura SUPABASE_URL y SUPABASE_ANON_KEY en scripts/network/NetworkManager.gd."
	)
	return false


func _sanitize_code(raw: String) -> String:
	var cleaned := ""
	for ch in raw.strip_edges().to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			cleaned += ch
	return cleaned.substr(0, 4)


func _parse_rows(body_text: String) -> Array:
	if body_text.strip_edges().is_empty():
		return []
	var parsed = JSON.parse_string(body_text)
	if parsed is Array:
		return parsed
	if parsed is Dictionary:
		return [parsed]
	return []


func _friendly_transport_error(result: int) -> String:
	match result:
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CANT_RESOLVE:
			return "Sin conexión a internet o URL de Supabase incorrecta."
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "Error de certificado seguro (TLS) al conectar con Supabase."
		HTTPRequest.RESULT_TIMEOUT:
			return "Tiempo de espera agotado. Revisa tu conexión e inténtalo de nuevo."
		_:
			return "Error de conexión con el servidor (código %d)." % result


func _friendly_http_error(code: int, body_text: String) -> String:
	if code == 401 or code == 403:
		return "Permiso denegado por Supabase (%d). Revisa la ANON KEY y las políticas RLS." % code
	if code == 404:
		return "No se encontró la tabla chess_games en Supabase (404)."
	var parsed = JSON.parse_string(body_text)
	if parsed is Dictionary and parsed.has("message"):
		return "Error de Supabase (%d): %s" % [code, str(parsed["message"])]
	return "Error del servidor Supabase (HTTP %d)." % code
