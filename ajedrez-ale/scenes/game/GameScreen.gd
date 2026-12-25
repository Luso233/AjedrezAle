extends Control

## Controlador principal de la pantalla de partida.
## Integra Modo Local, Modo Online (Supabase), AudioManager Plug-and-Play,
## pantalla de victoria con Revancha y el Easter Egg romántico (5 toques en el título).

const MAIN_MENU_SCENE := "res://scenes/menu/MainMenu.tscn"
const EASTER_EGG_TAPS := 5
const EASTER_EGG_WINDOW_MS := 2500

const COLOR_TEXT_DARK := Color("#3B2B30")
const COLOR_TEXT_MUTED := Color("#7E656A")
const COLOR_ACCENT_CHECK := Color("#B83B52")
const COLOR_ACCENT_WIN := Color("#9A5B63")

@onready var safe_margin: MarginContainer = %SafeMargin
@onready var header_box: VBoxContainer = %HeaderBox
@onready var footer_controls: VBoxContainer = %FooterControls
@onready var menu_button: Button = %MenuButton
@onready var title_label: Label = %TitleLabel
@onready var mute_button: Button = %MuteButton

@onready var room_bar_wrap: CenterContainer = %RoomBarWrap
@onready var room_bar: PanelContainer = %RoomBar
@onready var room_info_label: Label = %RoomInfoLabel
@onready var copy_code_button: Button = %CopyCodeButton

@onready var turn_card: PanelContainer = %TurnCard
@onready var turn_dot: Panel = %TurnDot
@onready var turn_label: Label = %TurnLabel
@onready var status_banner: Label = %StatusBanner

@onready var top_player_name: Label = %TopPlayerName
@onready var top_captured_label: Label = %TopCapturedLabel
@onready var bottom_player_name: Label = %BottomPlayerName
@onready var bottom_captured_label: Label = %BottomCapturedLabel

@onready var board_frame: PanelContainer = %BoardFrame
@onready var chess_board: ChessBoard = %ChessBoard

@onready var flip_button: Button = %FlipButton
@onready var reset_button: Button = %ResetButton
@onready var mode_label: Label = %ModeLabel

# Modales de Fase 3
var _victory_modal: VictoryModal
var _love_note_modal: LoveNoteModal
var _victory_modal_shown: bool = false

# Detector de 5 toques para el Easter Egg
var _secret_tap_count: int = 0
var _last_secret_tap_ms: int = 0

# Estado de sesión online
var _is_online: bool = false
var _room_code: String = ""
var _local_color: String = ""
var _online_status: String = "playing" # "waiting", "playing", "checkmate", "stalemate", "draw"
var _move_count: int = 0
var _is_syncing_action: bool = false
var _transient_error: String = ""

# Respaldo del último estado confirmado en Supabase (para revertir si falla un PATCH)
var _last_confirmed_fen: String = ChessEngine.STARTING_FEN
var _last_confirmed_last_move: String = ""
var _last_confirmed_move_count: int = 0
var _last_confirmed_status: String = "playing"


func _ready() -> void:
	_apply_romantic_theme()

	# Instanciar modales sobre el tablero (heredan el tema y tipografía del nodo raíz)
	_victory_modal = VictoryModal.new()
	add_child(_victory_modal)
	_victory_modal.rematch_requested.connect(_on_victory_rematch_requested)
	_victory_modal.menu_requested.connect(_on_menu_pressed)

	_love_note_modal = LoveNoteModal.new()
	add_child(_love_note_modal)

	chess_board.move_made.connect(_on_move_made)
	chess_board.piece_selected.connect(_on_piece_selected)
	chess_board.board_synced.connect(_refresh_hud)

	menu_button.pressed.connect(_on_menu_pressed)
	mute_button.pressed.connect(_on_mute_pressed)
	copy_code_button.pressed.connect(_on_copy_code_pressed)
	flip_button.pressed.connect(_on_flip_pressed)
	reset_button.pressed.connect(_on_reset_pressed)
	title_label.gui_input.connect(_on_title_gui_input)

	AudioManager.mute_changed.connect(_on_mute_changed)
	NetworkManager.game_state_updated.connect(_on_remote_state_updated)
	NetworkManager.move_sent.connect(_on_move_sent)
	NetworkManager.game_reset.connect(_on_game_reset_confirmed)
	NetworkManager.request_error.connect(_on_network_error)

	_update_mute_button()

	if NetworkManager.is_online and NetworkManager.room_code != "":
		start_online_game(
			NetworkManager.local_player_color,
			NetworkManager.room_code,
			NetworkManager.last_known_state
		)
	else:
		start_local_game()

	call_deferred("_update_responsive_board_size")


func _exit_tree() -> void:
	if NetworkManager != null:
		NetworkManager.stop_polling()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		call_deferred("_update_responsive_board_size")


func start_local_game() -> void:
	_is_online = false
	_room_code = ""
	_local_color = ""
	_online_status = "playing"
	_move_count = 0
	_is_syncing_action = false
	_transient_error = ""
	_victory_modal_shown = false

	if _victory_modal != null:
		_victory_modal.hide_modal()

	room_bar_wrap.visible = false
	mode_label.text = "Modo Local · 2 Jugadores"
	chess_board.start_new_game("")
	_refresh_hud()
	call_deferred("_update_responsive_board_size")


func start_online_game(local_color: String, code: String, initial_data: Dictionary) -> void:
	_is_online = true
	_room_code = code
	_local_color = local_color
	_is_syncing_action = false
	_transient_error = ""
	_victory_modal_shown = false

	if _victory_modal != null:
		_victory_modal.hide_modal()

	room_bar_wrap.visible = true
	var role_text := "Blancas · Arya 🐾" if _local_color == "white" else "Negras · Morgana 🐈‍⬛"
	mode_label.text = "Modo Online · Sala %s · %s" % [_room_code, role_text]

	# Configura color permitido y voltea automáticamente si eres Morgana ("black")
	chess_board.start_new_game(_local_color)

	var fen := str(initial_data.get("board_state", ChessEngine.STARTING_FEN))
	var remote_last_move := str(initial_data.get("last_move", ""))
	_online_status = str(initial_data.get("status", "playing"))
	_move_count = int(initial_data.get("move_count", 0))

	if fen != "" and fen != ChessEngine.STARTING_FEN:
		chess_board.sync_from_remote(fen, remote_last_move)
	elif remote_last_move != "":
		chess_board.engine.set_last_move_from_algebraic(remote_last_move)

	_save_confirmed_snapshot()
	_sync_interactivity_and_polling()
	_refresh_hud()
	_maybe_show_victory_modal()
	call_deferred("_update_responsive_board_size")


func _on_piece_selected(_sq: Vector2i) -> void:
	AudioManager.play_board("select", true)


func _on_move_made(move_result: Dictionary, fen: String) -> void:
	_transient_error = ""
	AudioManager.play_move_feedback(move_result)

	if not _is_online:
		_refresh_hud()
		_maybe_show_victory_modal()
		return

	# Respuesta optimista local + envío inmediato por PATCH a Supabase
	_move_count += 1
	_online_status = _compute_network_status()
	_is_syncing_action = true
	chess_board.interactive = false
	NetworkManager.stop_polling()

	NetworkManager.send_move(
		_room_code,
		fen,
		chess_board.engine.current_turn,
		chess_board.engine.last_move,
		_online_status,
		_move_count
	)
	_refresh_hud()
	_maybe_show_victory_modal()


func _on_move_sent(game_data: Dictionary) -> void:
	if not _is_online:
		return
	_is_syncing_action = false
	_move_count = int(game_data.get("move_count", _move_count))
	_online_status = str(game_data.get("status", _online_status))
	_transient_error = ""
	_save_confirmed_snapshot()
	_sync_interactivity_and_polling()
	_refresh_hud()
	_maybe_show_victory_modal()


func _on_remote_state_updated(game_data: Dictionary) -> void:
	if not _is_online or _is_syncing_action:
		return

	var remote_move_count := int(game_data.get("move_count", 0))
	var remote_status := str(game_data.get("status", "playing"))
	var remote_fen := str(game_data.get("board_state", ChessEngine.STARTING_FEN))
	var remote_last_move := str(game_data.get("last_move", ""))

	var is_new_move := remote_move_count > _move_count
	var is_remote_reset := (remote_move_count == 0 and _move_count > 0) or (
		remote_move_count == 0
		and remote_status == "playing"
		and _online_status in ["checkmate", "stalemate", "draw"]
	)
	var is_status_change := remote_status != _online_status

	if not (is_new_move or is_remote_reset or is_status_change):
		return

	var prev_counts := _count_pieces_by_color()
	var was_waiting := (_online_status == "waiting")

	_move_count = remote_move_count
	_online_status = remote_status
	_transient_error = ""

	if is_new_move or is_remote_reset:
		chess_board.sync_from_remote(remote_fen, remote_last_move)

	if is_remote_reset:
		_victory_modal_shown = false
		if _victory_modal != null:
			_victory_modal.hide_modal()
		AudioManager.play_board("turn_ping", false)
	elif is_new_move:
		var new_counts := _count_pieces_by_color()
		var captured_color := ""
		if new_counts["white"] < prev_counts["white"]:
			captured_color = "white"
		elif new_counts["black"] < prev_counts["black"]:
			captured_color = "black"

		var eng := chess_board.engine
		var mover_color := ChessEngine.opposite_color(eng.current_turn)
		var eff_status := _effective_game_status()
		AudioManager.play_remote_move_feedback(
			eff_status,
			eng.winner,
			eng.is_in_check(eng.current_turn),
			mover_color,
			captured_color
		)
	elif was_waiting and remote_status == "playing":
		# Morgana se acaba de unir a la sala de Arya
		AudioManager.play_board("turn_ping", false)

	_save_confirmed_snapshot()
	_sync_interactivity_and_polling()
	_refresh_hud()
	_maybe_show_victory_modal()


func _on_game_reset_confirmed(game_data: Dictionary) -> void:
	if not _is_online:
		return
	_is_syncing_action = false
	reset_button.disabled = false
	_move_count = int(game_data.get("move_count", 0))
	_online_status = str(game_data.get("status", "playing"))
	_transient_error = ""
	_victory_modal_shown = false

	if _victory_modal != null:
		_victory_modal.hide_modal()

	var remote_fen := str(game_data.get("board_state", ChessEngine.STARTING_FEN))
	chess_board.sync_from_remote(remote_fen, "")
	_save_confirmed_snapshot()
	_sync_interactivity_and_polling()
	_refresh_hud()


func _on_network_error(action: String, message: String) -> void:
	if not _is_online:
		return

	_is_syncing_action = false
	reset_button.disabled = false
	if _victory_modal != null:
		_victory_modal.set_rematch_loading(false)
	_transient_error = message

	if action == "send_move":
		# Revertir al último estado confirmado para evitar desincronización
		_move_count = _last_confirmed_move_count
		_online_status = _last_confirmed_status
		_victory_modal_shown = false
		if _victory_modal != null:
			_victory_modal.hide_modal()
		chess_board.sync_from_remote(_last_confirmed_fen, _last_confirmed_last_move)

	_sync_interactivity_and_polling()
	_refresh_hud()


func _on_victory_rematch_requested() -> void:
	if not _is_online:
		start_local_game()
		return
	if _victory_modal != null:
		_victory_modal.set_rematch_loading(true)
	_request_online_reset()


func _on_title_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_register_secret_tap()


func _register_secret_tap() -> void:
	var now_ms := Time.get_ticks_msec()
	if now_ms - _last_secret_tap_ms > EASTER_EGG_WINDOW_MS:
		_secret_tap_count = 0
	_last_secret_tap_ms = now_ms
	_secret_tap_count += 1

	if _secret_tap_count >= EASTER_EGG_TAPS:
		_secret_tap_count = 0
		if _love_note_modal != null:
			_love_note_modal.open_note()


func _on_mute_pressed() -> void:
	var muted := AudioManager.toggle_mute()
	if not muted:
		AudioManager.play_ui_click()


func _on_mute_changed(_muted: bool) -> void:
	_update_mute_button()


func _update_mute_button() -> void:
	mute_button.text = "🔇" if AudioManager.is_muted else "🔊"


func _on_menu_pressed() -> void:
	AudioManager.play_ui_click()
	NetworkManager.leave_room()
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)


func _on_copy_code_pressed() -> void:
	if _room_code == "":
		return
	AudioManager.play_ui_click()
	DisplayServer.clipboard_set(_room_code)
	copy_code_button.text = "¡Copiado!"
	var timer := get_tree().create_timer(1.8)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(copy_code_button):
			copy_code_button.text = "Copiar"
	)


func _on_flip_pressed() -> void:
	AudioManager.play_ui_click()
	chess_board.toggle_flip()
	_refresh_hud()


func _on_reset_pressed() -> void:
	AudioManager.play_ui_click()
	if not _is_online:
		start_local_game()
		return
	_request_online_reset()


func _request_online_reset() -> void:
	if NetworkManager.is_action_busy():
		return

	_is_syncing_action = true
	_transient_error = ""
	reset_button.disabled = true
	chess_board.interactive = false
	NetworkManager.stop_polling()
	NetworkManager.reset_game(_room_code, _online_status == "waiting")
	_refresh_hud()


func _maybe_show_victory_modal() -> void:
	if _victory_modal == null:
		return
	var eff := _effective_game_status()
	if eff in ["checkmate", "stalemate", "draw"]:
		if not _victory_modal_shown:
			_victory_modal_shown = true
			var eng := chess_board.engine
			_victory_modal.show_result(eff, eng.winner, eng.draw_reason)
	else:
		_victory_modal_shown = false
		_victory_modal.hide_modal()


func _effective_game_status() -> String:
	var eng := chess_board.engine
	if _is_online and _online_status == "waiting":
		return "waiting"
	if eng.status == "checkmate" or (_is_online and _online_status == "checkmate"):
		return "checkmate"
	if (eng.status == "draw" and eng.draw_reason == "stalemate") or (_is_online and _online_status == "stalemate"):
		return "stalemate"
	if eng.status == "draw" or (_is_online and _online_status == "draw"):
		return "draw"
	return "playing"


func _count_pieces_by_color() -> Dictionary:
	var eng := chess_board.engine
	var counts := {"white": 0, "black": 0}
	for y in range(8):
		for x in range(8):
			var p := eng.get_piece(Vector2i(x, y))
			if p.begins_with("w_"):
				counts["white"] += 1
			elif p.begins_with("b_"):
				counts["black"] += 1
	return counts


func _save_confirmed_snapshot() -> void:
	_last_confirmed_fen = chess_board.engine.to_fen()
	_last_confirmed_last_move = chess_board.engine.last_move
	_last_confirmed_move_count = _move_count
	_last_confirmed_status = _online_status


func _compute_network_status() -> String:
	var eng := chess_board.engine
	if eng.status == "draw" and eng.draw_reason == "stalemate":
		return "stalemate"
	return eng.status


func _sync_interactivity_and_polling() -> void:
	if not _is_online:
		chess_board.interactive = true
		NetworkManager.stop_polling()
		return

	var eng := chess_board.engine
	var is_game_over := _online_status in ["checkmate", "stalemate", "draw"] or eng.status != "playing"
	var is_waiting := _online_status == "waiting"
	var is_my_turn := (eng.current_turn == _local_color)

	chess_board.interactive = (not is_waiting) and (not is_game_over) and is_my_turn and (not _is_syncing_action)

	# Polling cada 2 segundos mientras esperamos a Morgana, cuando NO es nuestro turno o al terminar (para detectar revancha)
	if is_waiting or is_game_over or not is_my_turn:
		NetworkManager.start_polling()
	else:
		NetworkManager.stop_polling()


func _update_responsive_board_size() -> void:
	if board_frame == null or size.x <= 0.0 or size.y <= 0.0:
		return

	var margin_h := safe_margin.get_theme_constant("margin_left") + safe_margin.get_theme_constant("margin_right")
	var margin_v := safe_margin.get_theme_constant("margin_top") + safe_margin.get_theme_constant("margin_bottom")

	# Altura reservada para cabecera (incluye RoomBar si está visible), tiras de jugadores y botones
	var reserved_v := header_box.get_combined_minimum_size().y + footer_controls.get_combined_minimum_size().y + 120.0
	var max_w := size.x - margin_h
	var max_h := size.y - margin_v - reserved_v
	var side := clampf(floorf(minf(max_w, max_h)), 240.0, 672.0)

	board_frame.custom_minimum_size = Vector2(side, side)


func _refresh_hud() -> void:
	var eng := chess_board.engine

	# 0. Barra superior de sala online
	if _is_online:
		if _online_status == "waiting":
			room_info_label.text = "Código: %s · Esperando a Morgana..." % _room_code
		else:
			var my_name := "Arya 🐾" if _local_color == "white" else "Morgana 🐈‍⬛"
			room_info_label.text = "Código: %s · Eres %s" % [_room_code, my_name]

	# 1. Tarjeta superior de turno / resultado
	var effective_status := _effective_game_status()

	match effective_status:
		"waiting":
			_style_turn_card(true)
			turn_label.text = "Sala %s lista 🐾" % _room_code
			status_banner.text = "Comparte el código con Morgana 🐈‍⬛ para empezar"
			status_banner.add_theme_color_override("font_color", COLOR_TEXT_MUTED)

		"playing":
			if eng.current_turn == "white":
				turn_label.text = "Turno de Arya 🐾"
				_style_turn_card(true)
			else:
				turn_label.text = "Turno de Morgana 🐈‍⬛"
				_style_turn_card(false)

			if _transient_error != "":
				status_banner.text = _transient_error
				status_banner.add_theme_color_override("font_color", COLOR_ACCENT_CHECK)
			elif _is_syncing_action:
				status_banner.text = "Sincronizando con Supabase..."
				status_banner.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
			elif eng.is_in_check(eng.current_turn):
				var victim := "Arya" if eng.current_turn == "white" else "Morgana"
				status_banner.text = "¡Jaque a %s!" % victim
				status_banner.add_theme_color_override("font_color", COLOR_ACCENT_CHECK)
			elif _is_online and eng.current_turn != _local_color:
				var rival := "Arya 🐾" if eng.current_turn == "white" else "Morgana 🐈‍⬛"
				if eng.last_move != "":
					status_banner.text = "Último: %s · Esperando a %s" % [eng.last_move.to_upper(), rival]
				else:
					status_banner.text = "Esperando el movimiento de %s..." % rival
				status_banner.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
			elif eng.last_move != "":
				status_banner.text = "Último movimiento: %s" % eng.last_move.to_upper()
				status_banner.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
			else:
				status_banner.text = "Toca una pieza para ver sus movimientos"
				status_banner.add_theme_color_override("font_color", COLOR_TEXT_MUTED)

		"checkmate":
			var white_won := (eng.winner == "white")
			_style_turn_card(white_won)
			turn_label.text = "¡Jaque Mate!"
			status_banner.text = "Gana Arya 🐾" if white_won else "Gana Morgana 🐈‍⬛"
			status_banner.add_theme_color_override("font_color", COLOR_ACCENT_WIN)

		"stalemate", "draw":
			_style_turn_card_draw()
			turn_label.text = "Tablas"
			if effective_status == "stalemate" or eng.draw_reason == "stalemate":
				status_banner.text = "Empate por rey ahogado"
			elif eng.draw_reason == "insufficient_material":
				status_banner.text = "Empate por material insuficiente"
			elif eng.draw_reason == "fifty_move":
				status_banner.text = "Empate por regla de 50 movimientos"
			else:
				status_banner.text = "Partida empatada"
			status_banner.add_theme_color_override("font_color", COLOR_TEXT_MUTED)

	# 2. Franjas de jugadores y piezas capturadas (se ajustan si el tablero está volteado)
	var white_adv := _material_advantage("white")
	var black_adv := _material_advantage("black")

	var arya_captured := _format_captured(eng.captured_by_white, white_adv)
	var morgana_captured := _format_captured(eng.captured_by_black, black_adv)

	if chess_board.is_flipped:
		top_player_name.text = "Arya 🐾  (Blancas)"
		top_captured_label.text = arya_captured
		bottom_player_name.text = "Morgana 🐈‍⬛  (Negras)"
		bottom_captured_label.text = morgana_captured
	else:
		top_player_name.text = "Morgana 🐈‍⬛  (Negras)"
		top_captured_label.text = morgana_captured
		bottom_player_name.text = "Arya 🐾  (Blancas)"
		bottom_captured_label.text = arya_captured


func _material_advantage(color: String) -> int:
	var eng := chess_board.engine
	var white_score := 0
	var black_score := 0
	for p in eng.captured_by_white:
		white_score += PieceAssets.get_piece_value(p)
	for p in eng.captured_by_black:
		black_score += PieceAssets.get_piece_value(p)
	return (white_score - black_score) if color == "white" else (black_score - white_score)


func _format_captured(list: Array[String], advantage: int) -> String:
	var parts: PackedStringArray = []
	for p in list:
		parts.append(PieceAssets.get_placeholder_letter(p))
	var text := " ".join(parts)
	if advantage > 0:
		text = (text + "  " if text != "" else "") + "+%d" % advantage
	return text


func _apply_romantic_theme() -> void:
	var sys_font := SystemFont.new()
	sys_font.font_names = PackedStringArray([
		"Segoe UI",
		"Roboto",
		"Helvetica Neue",
		"Segoe UI Emoji",
		"Noto Color Emoji",
		"Apple Color Emoji",
		"Sans-Serif",
	])

	var custom_theme := Theme.new()
	custom_theme.default_font = sys_font
	custom_theme.default_font_size = 20
	theme = custom_theme

	# Marco del tablero
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color("#5E4348")
	frame_style.set_corner_radius_all(14)
	frame_style.set_content_margin_all(10)
	frame_style.shadow_color = Color(0.24, 0.14, 0.17, 0.18)
	frame_style.shadow_size = 16
	frame_style.shadow_offset = Vector2(0, 6)
	board_frame.add_theme_stylebox_override("panel", frame_style)

	# Píldora de sala online
	var room_style := StyleBoxFlat.new()
	room_style.bg_color = Color("#EFE2DB")
	room_style.border_color = Color("#D3B4A8")
	room_style.set_border_width_all(1)
	room_style.set_corner_radius_all(16)
	room_style.content_margin_left = 14
	room_style.content_margin_right = 10
	room_style.content_margin_top = 6
	room_style.content_margin_bottom = 6
	room_bar.add_theme_stylebox_override("panel", room_style)

	# Botones minimalistas
	_style_button(menu_button, Color("#EFE2DB"), Color("#E5D2C8"), COLOR_TEXT_DARK, Color("#C9A89E"), 12, 12, 6)
	_style_button(mute_button, Color("#EFE2DB"), Color("#E5D2C8"), COLOR_TEXT_DARK, Color("#C9A89E"), 12, 8, 5)
	_style_button(copy_code_button, Color("#C48787"), Color("#B07373"), Color("#FFFBF8"), Color("#A96B6B"), 10, 12, 5)
	_style_button(flip_button, Color("#EFE2DB"), Color("#E5D2C8"), COLOR_TEXT_DARK, Color("#C9A89E"))
	_style_button(reset_button, Color("#C48787"), Color("#B07373"), Color("#FFFBF8"), Color("#A96B6B"))


func _style_turn_card(is_white_turn: bool) -> void:
	var card_style := StyleBoxFlat.new()
	card_style.set_corner_radius_all(24)
	card_style.content_margin_left = 22
	card_style.content_margin_right = 22
	card_style.content_margin_top = 10
	card_style.content_margin_bottom = 10
	card_style.set_border_width_all(2)

	var dot_style := StyleBoxFlat.new()
	dot_style.set_corner_radius_all(12)
	dot_style.set_border_width_all(2)

	if is_white_turn:
		card_style.bg_color = Color("#FFFBF7")
		card_style.border_color = Color("#D7B4A0")
		turn_label.add_theme_color_override("font_color", COLOR_TEXT_DARK)
		dot_style.bg_color = Color("#FCF8F3")
		dot_style.border_color = Color("#8D6E71")
	else:
		card_style.bg_color = Color("#2C222B")
		card_style.border_color = Color("#C99E8C")
		turn_label.add_theme_color_override("font_color", Color("#FAF4EE"))
		dot_style.bg_color = Color("#1F1820")
		dot_style.border_color = Color("#E0BFA8")

	turn_card.add_theme_stylebox_override("panel", card_style)
	turn_dot.add_theme_stylebox_override("panel", dot_style)


func _style_turn_card_draw() -> void:
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#EDE0DA")
	card_style.border_color = Color("#B59691")
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(24)
	card_style.content_margin_left = 22
	card_style.content_margin_right = 22
	card_style.content_margin_top = 10
	card_style.content_margin_bottom = 10
	turn_card.add_theme_stylebox_override("panel", card_style)
	turn_label.add_theme_color_override("font_color", COLOR_TEXT_DARK)

	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = Color("#B59691")
	dot_style.border_color = Color("#7E656A")
	dot_style.set_border_width_all(2)
	dot_style.set_corner_radius_all(12)
	turn_dot.add_theme_stylebox_override("panel", dot_style)


func _style_button(
	btn: Button,
	bg: Color,
	hover_bg: Color,
	text_color: Color,
	border: Color,
	radius: int = 16,
	pad_h: int = 20,
	pad_v: int = 12
) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(radius)
	normal.content_margin_left = pad_h
	normal.content_margin_right = pad_h
	normal.content_margin_top = pad_v
	normal.content_margin_bottom = pad_v

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = hover_bg

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = hover_bg.darkened(0.08)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = bg.lerp(Color("#EFE6E1"), 0.55)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_color_override("font_color", text_color)
	btn.add_theme_color_override("font_hover_color", text_color)
	btn.add_theme_color_override("font_pressed_color", text_color)
	btn.add_theme_color_override("font_disabled_color", text_color.lerp(Color("#9A8488"), 0.45))
