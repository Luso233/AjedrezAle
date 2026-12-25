class_name ChessBoard
extends Control

## Tablero 8x8 interactivo, responsive y listo para modo local (Fase 1) y online (Fase 2).
## Soporta volteo automático para Negras (Morgana), resaltado de movimientos legales,
## último movimiento, jaque y animaciones suaves de piezas.

signal move_made(move_result: Dictionary, fen: String)
signal piece_selected(sq: Vector2i)
signal board_synced()

# Paleta minimalista y romántica (crema cálido + rosa viejo)
const COLOR_LIGHT_SQ := Color("#F4E9DF")
const COLOR_DARK_SQ := Color("#BC8F86")
const COLOR_SELECTED := Color(0.95, 0.78, 0.42, 0.62)
const COLOR_SELECTED_BORDER := Color("#C98A4B")
const COLOR_LAST_MOVE := Color(0.92, 0.74, 0.48, 0.46)
const COLOR_CHECK := Color(0.84, 0.25, 0.35, 0.55)
const COLOR_LEGAL_DOT := Color(0.26, 0.18, 0.21, 0.30)
const COLOR_CAPTURE_RING := Color(0.76, 0.24, 0.35, 0.68)

var engine: ChessEngine = ChessEngine.new()

## Si es true, las piezas Negras (Morgana) quedan abajo y las Blancas (Arya) arriba.
var is_flipped: bool = false

## Restringe el color controlable en modo online ("white" / "black"). Vacío ("") = modo local (ambos).
var allowed_color: String = ""

## Permite bloquear la entrada cuando se espera el turno del rival en Fase 2.
var interactive: bool = true

var _selected_square: Vector2i = Vector2i(-1, -1)
var _legal_moves: Array[Vector2i] = []
var _piece_views: Dictionary = {} # Vector2i -> ChessPieceView
var _active_tweens: Array[Tween] = []

var _pieces_layer: Control
var _hints_layer: Control


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP

	_pieces_layer = Control.new()
	_pieces_layer.name = "PiecesLayer"
	_pieces_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pieces_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_pieces_layer)

	_hints_layer = Control.new()
	_hints_layer.name = "HintsLayer"
	_hints_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hints_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hints_layer.draw.connect(_draw_legal_move_hints)
	add_child(_hints_layer)

	_rebuild_piece_views()


func start_new_game(local_color: String = "") -> void:
	_kill_active_tweens()
	allowed_color = local_color
	is_flipped = (local_color == "black")
	interactive = true
	_clear_selection()
	engine.reset()
	_rebuild_piece_views()
	_redraw_all()
	board_synced.emit()


func set_perspective(color: String) -> void:
	var should_flip := (color == "black")
	if is_flipped == should_flip:
		return
	_kill_active_tweens()
	is_flipped = should_flip
	_layout_all_pieces()
	_redraw_all()


func toggle_flip() -> void:
	_kill_active_tweens()
	is_flipped = not is_flipped
	_layout_all_pieces()
	_redraw_all()


## Preparado para Fase 2: aplica un estado remoto (FEN + último movimiento) desde Supabase.
func sync_from_remote(fen: String, last_move_str: String = "") -> void:
	_kill_active_tweens()
	_clear_selection()
	if engine.load_fen(fen):
		engine.set_last_move_from_algebraic(last_move_str)
		_rebuild_piece_views()
		_redraw_all()
		board_synced.emit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_kill_active_tweens()
		_layout_all_pieces()
		_redraw_all()


func _gui_input(event: InputEvent) -> void:
	if not interactive or engine.status != "playing":
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var sq := _local_pos_to_board(mb.position)
			if engine.is_valid_square(sq):
				_handle_square_tap(sq)


func _handle_square_tap(sq: Vector2i) -> void:
	# En modo online (Fase 2), solo puedes interactuar durante tu turno.
	if allowed_color != "" and engine.current_turn != allowed_color:
		return

	if _selected_square != Vector2i(-1, -1):
		if _legal_moves.has(sq):
			_execute_move(_selected_square, sq)
			return
		if sq == _selected_square:
			_clear_selection()
			_redraw_all()
			return

	var piece := engine.get_piece(sq)
	if piece != "" and PieceAssets.get_color(piece) == engine.current_turn:
		_selected_square = sq
		_legal_moves = engine.get_legal_moves_for_square(sq)
		piece_selected.emit(sq)
	else:
		_clear_selection()

	_redraw_all()


func _execute_move(from_sq: Vector2i, to_sq: Vector2i) -> void:
	var result := engine.make_move(from_sq, to_sq)
	if not result.get("ok", false):
		return

	_clear_selection()
	_animate_move_views(result)
	_redraw_all()
	move_made.emit(result, engine.to_fen())


func _animate_move_views(result: Dictionary) -> void:
	_kill_active_tweens()

	var from_sq: Vector2i = result["from"]
	var to_sq: Vector2i = result["to"]

	# Eliminar pieza capturada (normal o al paso)
	if result["is_en_passant"]:
		var ep_sq := Vector2i(to_sq.x, from_sq.y)
		_remove_piece_view(ep_sq)
	elif result["is_capture"]:
		_remove_piece_view(to_sq)

	# Mover nodo de la pieza principal con transición suave
	var moving_view: ChessPieceView = _piece_views.get(from_sq, null)
	if moving_view != null:
		_piece_views.erase(from_sq)
		_piece_views[to_sq] = moving_view
		if result["is_promotion"]:
			moving_view.setup(result["promoted_to"])
		_pieces_layer.move_child(moving_view, _pieces_layer.get_child_count() - 1)
		_tween_piece_to_square(moving_view, to_sq)
	else:
		_rebuild_piece_views()
		return

	# Si fue enroque, deslizar también la torre
	if result["is_castling"]:
		var rook_from: Vector2i = result["rook_from"]
		var rook_to: Vector2i = result["rook_to"]
		var rook_view: ChessPieceView = _piece_views.get(rook_from, null)
		if rook_view != null:
			_piece_views.erase(rook_from)
			_piece_views[rook_to] = rook_view
			_tween_piece_to_square(rook_view, rook_to)


func _tween_piece_to_square(view: ChessPieceView, sq: Vector2i) -> void:
	var target_rect := _get_square_rect(sq)
	view.size = target_rect.size
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC)
	tween.set_ease(Tween.EASE_OUT)
	tween.tween_property(view, "position", target_rect.position, 0.15)
	_active_tweens.append(tween)


func _kill_active_tweens() -> void:
	for t in _active_tweens:
		if is_instance_valid(t):
			t.kill()
	_active_tweens.clear()


func _remove_piece_view(sq: Vector2i) -> void:
	if _piece_views.has(sq):
		var view: ChessPieceView = _piece_views[sq]
		_piece_views.erase(sq)
		if is_instance_valid(view):
			view.queue_free()


func _rebuild_piece_views() -> void:
	if _pieces_layer == null:
		return

	for child in _pieces_layer.get_children():
		child.queue_free()
	_piece_views.clear()

	for y in range(8):
		for x in range(8):
			var sq := Vector2i(x, y)
			var piece_id := engine.get_piece(sq)
			if piece_id == "":
				continue
			var view := ChessPieceView.new()
			_pieces_layer.add_child(view)
			view.setup(piece_id)
			_piece_views[sq] = view

	_layout_all_pieces()


func _layout_all_pieces() -> void:
	if _pieces_layer == null:
		return
	for sq in _piece_views.keys():
		var view: ChessPieceView = _piece_views[sq]
		if is_instance_valid(view):
			var rect := _get_square_rect(sq)
			view.position = rect.position
			view.size = rect.size


func _clear_selection() -> void:
	_selected_square = Vector2i(-1, -1)
	_legal_moves.clear()


func _redraw_all() -> void:
	queue_redraw()
	if _hints_layer != null:
		_hints_layer.queue_redraw()


func _get_board_metrics() -> Dictionary:
	var board_px := minf(size.x, size.y)
	var offset := (size - Vector2(board_px, board_px)) * 0.5
	return {
		"board_px": board_px,
		"sq_size": board_px / 8.0,
		"offset": offset,
	}


func _board_to_visual(sq: Vector2i) -> Vector2i:
	if is_flipped:
		return Vector2i(7 - sq.x, 7 - sq.y)
	return sq


func _visual_to_board(vis: Vector2i) -> Vector2i:
	if is_flipped:
		return Vector2i(7 - vis.x, 7 - vis.y)
	return vis


func _get_square_rect(sq: Vector2i) -> Rect2:
	var m := _get_board_metrics()
	var vis := _board_to_visual(sq)
	var sq_size: float = m["sq_size"]
	var pos: Vector2 = m["offset"] + Vector2(vis.x * sq_size, vis.y * sq_size)
	return Rect2(pos, Vector2(sq_size, sq_size))


func _local_pos_to_board(local_pos: Vector2) -> Vector2i:
	var m := _get_board_metrics()
	var sq_size: float = m["sq_size"]
	if sq_size <= 0.0:
		return Vector2i(-1, -1)
	var rel: Vector2 = local_pos - m["offset"]
	var vx := int(floor(rel.x / sq_size))
	var vy := int(floor(rel.y / sq_size))
	if vx < 0 or vx > 7 or vy < 0 or vy > 7:
		return Vector2i(-1, -1)
	return _visual_to_board(Vector2i(vx, vy))


func _draw() -> void:
	var m := _get_board_metrics()
	var sq_size: float = m["sq_size"]
	if sq_size <= 0.0:
		return

	var font := get_theme_default_font()
	var coord_font_size := maxi(10, int(round(sq_size * 0.19)))

	# 1. Casillas del tablero 8x8 + coordenadas sutiles en los bordes
	for vy in range(8):
		for vx in range(8):
			var sq := _visual_to_board(Vector2i(vx, vy))
			var is_light := (sq.x + sq.y) % 2 == 0
			var rect := Rect2(
				m["offset"] + Vector2(vx * sq_size, vy * sq_size),
				Vector2(sq_size, sq_size)
			)
			draw_rect(rect, COLOR_LIGHT_SQ if is_light else COLOR_DARK_SQ)

			var coord_color := COLOR_DARK_SQ if is_light else COLOR_LIGHT_SQ
			coord_color.a = 0.85

			if vx == 0 and font != null:
				var rank_text := str(8 - sq.y)
				var ascent := font.get_ascent(coord_font_size)
				var pad := sq_size * 0.07
				draw_string(
					font,
					rect.position + Vector2(pad, pad + ascent * 0.9),
					rank_text,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					coord_font_size,
					coord_color
				)

			if vy == 7 and font != null:
				var file_text := ChessEngine.FILES[sq.x]
				var text_size := font.get_string_size(file_text, HORIZONTAL_ALIGNMENT_LEFT, -1, coord_font_size)
				var pad := sq_size * 0.07
				draw_string(
					font,
					Vector2(rect.end.x - text_size.x - pad, rect.end.y - pad),
					file_text,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1,
					coord_font_size,
					coord_color
				)

	# 2. Resaltado del último movimiento
	if engine.is_valid_square(engine.last_move_from):
		draw_rect(_get_square_rect(engine.last_move_from), COLOR_LAST_MOVE)
	if engine.is_valid_square(engine.last_move_to):
		draw_rect(_get_square_rect(engine.last_move_to), COLOR_LAST_MOVE)

	# 3. Resaltado de Jaque en la casilla del rey amenazado
	if engine.is_in_check(engine.current_turn):
		var king_sq := engine.find_king(engine.current_turn)
		if engine.is_valid_square(king_sq):
			draw_rect(_get_square_rect(king_sq), COLOR_CHECK)

	# 4. Resaltado de la casilla seleccionada
	if engine.is_valid_square(_selected_square):
		var sel_rect := _get_square_rect(_selected_square)
		draw_rect(sel_rect, COLOR_SELECTED)
		draw_rect(sel_rect.grow(-1.5), COLOR_SELECTED_BORDER, false, 3.0)


func _draw_legal_move_hints() -> void:
	if _legal_moves.is_empty():
		return

	var m := _get_board_metrics()
	var sq_size: float = m["sq_size"]
	if sq_size <= 0.0:
		return

	var selected_piece := engine.get_piece(_selected_square)
	var is_pawn_selected := PieceAssets.get_piece_type(selected_piece) == "pawn"

	for target_sq in _legal_moves:
		var rect := _get_square_rect(target_sq)
		var center := rect.get_center()
		var is_capture := engine.get_piece(target_sq) != "" or (is_pawn_selected and target_sq == engine.en_passant_target)

		if is_capture:
			var ring_width := maxf(3.0, sq_size * 0.085)
			var ring_radius := sq_size * 0.44
			_hints_layer.draw_arc(center, ring_radius, 0.0, TAU, 48, COLOR_CAPTURE_RING, ring_width, true)
		else:
			var dot_radius := sq_size * 0.155
			_hints_layer.draw_circle(center, dot_radius, COLOR_LEGAL_DOT, true, -1.0, true)
