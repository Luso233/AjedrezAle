class_name ChessEngine
extends RefCounted

## Motor puro de reglas de ajedrez (sin dependencias de UI).
## Coordenadas internas: Vector2i(x, y) donde x = columna 0..7 (a..h) y y = fila 0..7 (8..1).
## (0, 0) = a8 (esquina superior izquierda desde la vista de Blancas / Arya)
## (7, 7) = h1 (esquina inferior derecha desde la vista de Blancas / Arya)

const STARTING_FEN := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
const FILES := "abcdefgh"

const FEN_TO_PIECE: Dictionary = {
	"P": "w_pawn",
	"R": "w_rook",
	"N": "w_knight",
	"B": "w_bishop",
	"Q": "w_queen",
	"K": "w_king",
	"p": "b_pawn",
	"r": "b_rook",
	"n": "b_knight",
	"b": "b_bishop",
	"q": "b_queen",
	"k": "b_king",
}

const PIECE_TO_FEN: Dictionary = {
	"w_pawn": "P",
	"w_rook": "R",
	"w_knight": "N",
	"w_bishop": "B",
	"w_queen": "Q",
	"w_king": "K",
	"b_pawn": "p",
	"b_rook": "r",
	"b_knight": "n",
	"b_bishop": "b",
	"b_queen": "q",
	"b_king": "k",
}

const KNIGHT_OFFSETS: Array[Vector2i] = [
	Vector2i(-2, -1), Vector2i(-2, 1),
	Vector2i(-1, -2), Vector2i(-1, 2),
	Vector2i(1, -2), Vector2i(1, 2),
	Vector2i(2, -1), Vector2i(2, 1),
]

const KING_OFFSETS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
	Vector2i(-1, 0),                   Vector2i(1, 0),
	Vector2i(-1, 1),  Vector2i(0, 1),  Vector2i(1, 1),
]

const ORTHOGONAL_DIRS: Array[Vector2i] = [
	Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0),
]

const DIAGONAL_DIRS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1),
]

var _board: Array = []
var current_turn: String = "white"
var castling_rights: Dictionary = {"K": true, "Q": true, "k": true, "q": true}
var en_passant_target: Vector2i = Vector2i(-1, -1)
var halfmove_clock: int = 0
var fullmove_number: int = 1

var last_move: String = ""
var last_move_from: Vector2i = Vector2i(-1, -1)
var last_move_to: Vector2i = Vector2i(-1, -1)

## Estados alineados con Fase 2 (Supabase): "playing", "checkmate", "draw"
var status: String = "playing"
var winner: String = ""
var draw_reason: String = ""

var captured_by_white: Array[String] = []
var captured_by_black: Array[String] = []


func _init() -> void:
	reset()


func reset() -> void:
	load_fen(STARTING_FEN)
	last_move = ""
	last_move_from = Vector2i(-1, -1)
	last_move_to = Vector2i(-1, -1)
	captured_by_white.clear()
	captured_by_black.clear()


func is_valid_square(sq: Vector2i) -> bool:
	return sq.x >= 0 and sq.x < 8 and sq.y >= 0 and sq.y < 8


func get_piece(sq: Vector2i) -> String:
	if not is_valid_square(sq):
		return ""
	return _board[sq.y][sq.x]


func set_piece(sq: Vector2i, piece_id: String) -> void:
	if is_valid_square(sq):
		_board[sq.y][sq.x] = piece_id


static func opposite_color(color: String) -> String:
	return "black" if color == "white" else "white"


static func coords_to_algebraic(sq: Vector2i) -> String:
	if sq.x < 0 or sq.x > 7 or sq.y < 0 or sq.y > 7:
		return ""
	return FILES[sq.x] + str(8 - sq.y)


static func algebraic_to_coords(text: String) -> Vector2i:
	if text.length() != 2:
		return Vector2i(-1, -1)
	var file_idx := FILES.find(text[0].to_lower())
	var rank_num := int(text[1])
	if file_idx == -1 or rank_num < 1 or rank_num > 8:
		return Vector2i(-1, -1)
	return Vector2i(file_idx, 8 - rank_num)


func set_last_move_from_algebraic(move_str: String) -> void:
	last_move = move_str
	if move_str.length() >= 4:
		last_move_from = algebraic_to_coords(move_str.substr(0, 2))
		last_move_to = algebraic_to_coords(move_str.substr(2, 2))
	else:
		last_move_from = Vector2i(-1, -1)
		last_move_to = Vector2i(-1, -1)


func find_king(color: String) -> Vector2i:
	var target := "w_king" if color == "white" else "b_king"
	for y in range(8):
		for x in range(8):
			if _board[y][x] == target:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func is_in_check(color: String) -> bool:
	var king_sq := find_king(color)
	if king_sq == Vector2i(-1, -1):
		return false
	return is_square_attacked(king_sq, opposite_color(color))


func is_square_attacked(sq: Vector2i, by_color: String) -> bool:
	var prefix := "w_" if by_color == "white" else "b_"

	# Ataques de peón: los peones blancos atacan hacia arriba (y - 1), así que vienen de y + 1.
	var pawn_source_y := sq.y + (1 if by_color == "white" else -1)
	for dx in [-1, 1]:
		var p_sq := Vector2i(sq.x + dx, pawn_source_y)
		if is_valid_square(p_sq) and _board[p_sq.y][p_sq.x] == prefix + "pawn":
			return true

	# Ataques de caballo
	for offset in KNIGHT_OFFSETS:
		var n_sq := sq + offset
		if is_valid_square(n_sq) and _board[n_sq.y][n_sq.x] == prefix + "knight":
			return true

	# Ataques de rey
	for offset in KING_OFFSETS:
		var k_sq := sq + offset
		if is_valid_square(k_sq) and _board[k_sq.y][k_sq.x] == prefix + "king":
			return true

	# Rayos ortogonales (Torre / Reina)
	for dir in ORTHOGONAL_DIRS:
		var cur := sq + dir
		while is_valid_square(cur):
			var p: String = _board[cur.y][cur.x]
			if p != "":
				if p == prefix + "rook" or p == prefix + "queen":
					return true
				break
			cur += dir

	# Rayos diagonales (Alfil / Reina)
	for dir in DIAGONAL_DIRS:
		var cur := sq + dir
		while is_valid_square(cur):
			var p: String = _board[cur.y][cur.x]
			if p != "":
				if p == prefix + "bishop" or p == prefix + "queen":
					return true
				break
			cur += dir

	return false


func get_legal_moves_for_square(sq: Vector2i) -> Array[Vector2i]:
	var legal_moves: Array[Vector2i] = []
	if status != "playing" or not is_valid_square(sq):
		return legal_moves

	var piece := get_piece(sq)
	if piece == "" or PieceAssets.get_color(piece) != current_turn:
		return legal_moves

	var pseudo_moves := _generate_pseudo_legal_moves(sq, piece)
	for target in pseudo_moves:
		if not _leaves_king_in_check(sq, target, current_turn):
			legal_moves.append(target)

	return legal_moves


func has_any_legal_move(color: String) -> bool:
	var saved_turn := current_turn
	current_turn = color
	var found := false

	for y in range(8):
		for x in range(8):
			var piece: String = _board[y][x]
			if piece != "" and PieceAssets.get_color(piece) == color:
				var sq := Vector2i(x, y)
				var pseudo := _generate_pseudo_legal_moves(sq, piece)
				for target in pseudo:
					if not _leaves_king_in_check(sq, target, color):
						found = true
						break
			if found:
				break
		if found:
			break

	current_turn = saved_turn
	return found


func make_move(from_sq: Vector2i, to_sq: Vector2i, promotion_type: String = "queen") -> Dictionary:
	if status != "playing":
		return {"ok": false}

	var legal_moves := get_legal_moves_for_square(from_sq)
	if not legal_moves.has(to_sq):
		return {"ok": false}

	var piece := get_piece(from_sq)
	var piece_type := PieceAssets.get_piece_type(piece)
	var color := PieceAssets.get_color(piece)
	var target_piece := get_piece(to_sq)

	var is_en_passant := false
	var captured_piece := target_piece
	var is_castling := false
	var rook_from := Vector2i(-1, -1)
	var rook_to := Vector2i(-1, -1)
	var is_promotion := false

	# Captura al paso (en passant)
	if piece_type == "pawn" and to_sq == en_passant_target and target_piece == "":
		is_en_passant = true
		var captured_pawn_sq := Vector2i(to_sq.x, from_sq.y)
		captured_piece = get_piece(captured_pawn_sq)
		set_piece(captured_pawn_sq, "")

	# Mover pieza principal
	set_piece(from_sq, "")
	var final_piece := piece

	# Coronación automática a Reina al llegar a la última fila
	if piece_type == "pawn" and (to_sq.y == 0 or to_sq.y == 7):
		is_promotion = true
		var valid_promo := promotion_type if promotion_type in ["queen", "rook", "bishop", "knight"] else "queen"
		final_piece = ("w_" if color == "white" else "b_") + valid_promo

	set_piece(to_sq, final_piece)

	# Enroque (mover la torre correspondiente)
	if piece_type == "king" and absi(to_sq.x - from_sq.x) == 2:
		is_castling = true
		if to_sq.x == 6:
			rook_from = Vector2i(7, from_sq.y)
			rook_to = Vector2i(5, from_sq.y)
		else:
			rook_from = Vector2i(0, from_sq.y)
			rook_to = Vector2i(3, from_sq.y)
		var rook_piece := get_piece(rook_from)
		set_piece(rook_from, "")
		set_piece(rook_to, rook_piece)

	# Registrar captura
	if captured_piece != "":
		if color == "white":
			captured_by_white.append(captured_piece)
			_sort_captured(captured_by_white)
		else:
			captured_by_black.append(captured_piece)
			_sort_captured(captured_by_black)

	# Actualizar derechos de enroque
	_update_castling_rights(piece, from_sq, to_sq)

	# Actualizar casilla de captura al paso
	if piece_type == "pawn" and absi(to_sq.y - from_sq.y) == 2:
		en_passant_target = Vector2i(from_sq.x, (from_sq.y + to_sq.y) / 2)
	else:
		en_passant_target = Vector2i(-1, -1)

	# Contadores FEN
	if piece_type == "pawn" or captured_piece != "":
		halfmove_clock = 0
	else:
		halfmove_clock += 1

	if color == "black":
		fullmove_number += 1

	# Registrar último movimiento
	last_move_from = from_sq
	last_move_to = to_sq
	var promo_suffix := ""
	if is_promotion:
		var promo_map := {"queen": "q", "rook": "r", "bishop": "b", "knight": "n"}
		promo_suffix = promo_map.get(PieceAssets.get_piece_type(final_piece), "q")
	last_move = coords_to_algebraic(from_sq) + coords_to_algebraic(to_sq) + promo_suffix

	# Cambiar turno y evaluar estado de partida
	current_turn = opposite_color(color)
	_evaluate_game_status()

	return {
		"ok": true,
		"from": from_sq,
		"to": to_sq,
		"piece": piece,
		"captured": captured_piece,
		"is_capture": captured_piece != "",
		"is_en_passant": is_en_passant,
		"is_castling": is_castling,
		"rook_from": rook_from,
		"rook_to": rook_to,
		"is_promotion": is_promotion,
		"promoted_to": final_piece,
		"algebraic": last_move,
		"in_check": is_in_check(current_turn),
		"status": status,
		"winner": winner,
		"draw_reason": draw_reason,
	}


func make_move_algebraic(move_str: String) -> Dictionary:
	if move_str.length() < 4:
		return {"ok": false}
	var from_sq := algebraic_to_coords(move_str.substr(0, 2))
	var to_sq := algebraic_to_coords(move_str.substr(2, 2))
	var promo := "queen"
	if move_str.length() >= 5:
		var promo_map := {"q": "queen", "r": "rook", "b": "bishop", "n": "knight"}
		promo = promo_map.get(move_str[4].to_lower(), "queen")
	return make_move(from_sq, to_sq, promo)


func to_fen() -> String:
	var rows: PackedStringArray = []
	for y in range(8):
		var row_str := ""
		var empty_count := 0
		for x in range(8):
			var piece: String = _board[y][x]
			if piece == "":
				empty_count += 1
			else:
				if empty_count > 0:
					row_str += str(empty_count)
					empty_count = 0
				row_str += PIECE_TO_FEN.get(piece, "")
		if empty_count > 0:
			row_str += str(empty_count)
		rows.append(row_str)

	var placement := "/".join(rows)
	var turn_char := "w" if current_turn == "white" else "b"

	var castling_str := ""
	for key in ["K", "Q", "k", "q"]:
		if castling_rights.get(key, false):
			castling_str += key
	if castling_str == "":
		castling_str = "-"

	var ep_str := "-"
	if en_passant_target != Vector2i(-1, -1):
		ep_str = coords_to_algebraic(en_passant_target)

	return "%s %s %s %s %d %d" % [
		placement,
		turn_char,
		castling_str,
		ep_str,
		halfmove_clock,
		fullmove_number,
	]


func load_fen(fen: String) -> bool:
	var parts := fen.strip_edges().split(" ", false)
	if parts.size() < 2:
		return false

	var ranks := parts[0].split("/")
	if ranks.size() != 8:
		return false

	var new_board: Array = []
	for y in range(8):
		var row: Array = []
		var rank_str: String = ranks[y]
		for i in range(rank_str.length()):
			var ch := rank_str[i]
			if ch >= "1" and ch <= "8":
				for _k in range(int(ch)):
					row.append("")
			elif FEN_TO_PIECE.has(ch):
				row.append(FEN_TO_PIECE[ch])
			else:
				return false
		if row.size() != 8:
			return false
		new_board.append(row)

	_board = new_board
	current_turn = "white" if parts[1] == "w" else "black"

	castling_rights = {"K": false, "Q": false, "k": false, "q": false}
	if parts.size() >= 3 and parts[2] != "-":
		for key in ["K", "Q", "k", "q"]:
			castling_rights[key] = parts[2].contains(key)

	if parts.size() >= 4 and parts[3] != "-":
		en_passant_target = algebraic_to_coords(parts[3])
	else:
		en_passant_target = Vector2i(-1, -1)

	halfmove_clock = int(parts[4]) if parts.size() >= 5 else 0
	fullmove_number = int(parts[5]) if parts.size() >= 6 else 1

	_rebuild_captured_from_board()
	_evaluate_game_status()
	return true


func _generate_pseudo_legal_moves(sq: Vector2i, piece: String) -> Array[Vector2i]:
	var moves: Array[Vector2i] = []
	var color := PieceAssets.get_color(piece)
	var piece_type := PieceAssets.get_piece_type(piece)

	match piece_type:
		"pawn":
			_add_pawn_moves(sq, color, moves)
		"knight":
			_add_step_moves(sq, color, KNIGHT_OFFSETS, moves)
		"bishop":
			_add_ray_moves(sq, color, DIAGONAL_DIRS, moves)
		"rook":
			_add_ray_moves(sq, color, ORTHOGONAL_DIRS, moves)
		"queen":
			_add_ray_moves(sq, color, ORTHOGONAL_DIRS, moves)
			_add_ray_moves(sq, color, DIAGONAL_DIRS, moves)
		"king":
			_add_step_moves(sq, color, KING_OFFSETS, moves)
			_add_castling_moves(sq, color, moves)

	return moves


func _add_pawn_moves(sq: Vector2i, color: String, moves: Array[Vector2i]) -> void:
	var dir := -1 if color == "white" else 1
	var start_rank := 6 if color == "white" else 1
	var enemy := opposite_color(color)

	# Avance de 1 casilla
	var one_step := Vector2i(sq.x, sq.y + dir)
	if is_valid_square(one_step) and get_piece(one_step) == "":
		moves.append(one_step)
		# Avance doble desde fila inicial
		if sq.y == start_rank:
			var two_step := Vector2i(sq.x, sq.y + dir * 2)
			if is_valid_square(two_step) and get_piece(two_step) == "":
				moves.append(two_step)

	# Capturas diagonales (y captura al paso)
	for dx in [-1, 1]:
		var diag := Vector2i(sq.x + dx, sq.y + dir)
		if not is_valid_square(diag):
			continue
		var target := get_piece(diag)
		if target != "" and PieceAssets.get_color(target) == enemy:
			moves.append(diag)
		elif diag == en_passant_target:
			moves.append(diag)


func _add_step_moves(sq: Vector2i, color: String, offsets: Array[Vector2i], moves: Array[Vector2i]) -> void:
	for offset in offsets:
		var target := sq + offset
		if not is_valid_square(target):
			continue
		var occupant := get_piece(target)
		if occupant == "" or PieceAssets.get_color(occupant) != color:
			moves.append(target)


func _add_ray_moves(sq: Vector2i, color: String, dirs: Array[Vector2i], moves: Array[Vector2i]) -> void:
	for dir in dirs:
		var cur := sq + dir
		while is_valid_square(cur):
			var occupant := get_piece(cur)
			if occupant == "":
				moves.append(cur)
			else:
				if PieceAssets.get_color(occupant) != color:
					moves.append(cur)
				break
			cur += dir


func _add_castling_moves(sq: Vector2i, color: String, moves: Array[Vector2i]) -> void:
	var home_y := 7 if color == "white" else 0
	if sq != Vector2i(4, home_y):
		return

	var enemy := opposite_color(color)
	if is_square_attacked(sq, enemy):
		return

	var rook_id := "w_rook" if color == "white" else "b_rook"
	var king_side_key := "K" if color == "white" else "k"
	var queen_side_key := "Q" if color == "white" else "q"

	# Enroque corto (flanco de rey)
	if castling_rights.get(king_side_key, false) and get_piece(Vector2i(7, home_y)) == rook_id:
		if get_piece(Vector2i(5, home_y)) == "" and get_piece(Vector2i(6, home_y)) == "":
			if not is_square_attacked(Vector2i(5, home_y), enemy) and not is_square_attacked(Vector2i(6, home_y), enemy):
				moves.append(Vector2i(6, home_y))

	# Enroque largo (flanco de dama)
	if castling_rights.get(queen_side_key, false) and get_piece(Vector2i(0, home_y)) == rook_id:
		if get_piece(Vector2i(1, home_y)) == "" and get_piece(Vector2i(2, home_y)) == "" and get_piece(Vector2i(3, home_y)) == "":
			if not is_square_attacked(Vector2i(3, home_y), enemy) and not is_square_attacked(Vector2i(2, home_y), enemy):
				moves.append(Vector2i(2, home_y))


func _leaves_king_in_check(from_sq: Vector2i, to_sq: Vector2i, color: String) -> bool:
	var moving_piece := get_piece(from_sq)
	var target_piece := get_piece(to_sq)
	var piece_type := PieceAssets.get_piece_type(moving_piece)

	var ep_captured_sq := Vector2i(-1, -1)
	var ep_captured_piece := ""

	# Simular movimiento temporalmente
	set_piece(from_sq, "")
	set_piece(to_sq, moving_piece)

	if piece_type == "pawn" and to_sq == en_passant_target and target_piece == "":
		ep_captured_sq = Vector2i(to_sq.x, from_sq.y)
		ep_captured_piece = get_piece(ep_captured_sq)
		set_piece(ep_captured_sq, "")

	var in_check := is_in_check(color)

	# Restaurar tablero
	set_piece(from_sq, moving_piece)
	set_piece(to_sq, target_piece)
	if ep_captured_sq != Vector2i(-1, -1):
		set_piece(ep_captured_sq, ep_captured_piece)

	return in_check


func _update_castling_rights(piece: String, from_sq: Vector2i, to_sq: Vector2i) -> void:
	if piece == "w_king":
		castling_rights["K"] = false
		castling_rights["Q"] = false
	elif piece == "b_king":
		castling_rights["k"] = false
		castling_rights["q"] = false

	# Si una torre se mueve o es capturada en su esquina original
	if from_sq == Vector2i(0, 7) or to_sq == Vector2i(0, 7):
		castling_rights["Q"] = false
	if from_sq == Vector2i(7, 7) or to_sq == Vector2i(7, 7):
		castling_rights["K"] = false
	if from_sq == Vector2i(0, 0) or to_sq == Vector2i(0, 0):
		castling_rights["q"] = false
	if from_sq == Vector2i(7, 0) or to_sq == Vector2i(7, 0):
		castling_rights["k"] = false


func _evaluate_game_status() -> void:
	winner = ""
	draw_reason = ""

	if not has_any_legal_move(current_turn):
		if is_in_check(current_turn):
			status = "checkmate"
			winner = opposite_color(current_turn)
		else:
			status = "draw"
			draw_reason = "stalemate"
		return

	if _is_insufficient_material():
		status = "draw"
		draw_reason = "insufficient_material"
		return

	if halfmove_clock >= 100:
		status = "draw"
		draw_reason = "fifty_move"
		return

	status = "playing"


func _is_insufficient_material() -> bool:
	var non_kings: Array[Dictionary] = []
	for y in range(8):
		for x in range(8):
			var p: String = _board[y][x]
			if p == "":
				continue
			var t := PieceAssets.get_piece_type(p)
			if t == "king":
				continue
			non_kings.append({
				"color": PieceAssets.get_color(p),
				"type": t,
				"square_color": (x + y) % 2,
			})

	# Rey contra Rey
	if non_kings.is_empty():
		return true

	# Rey + Alfil o Caballo contra Rey
	if non_kings.size() == 1:
		var t: String = non_kings[0]["type"]
		return t == "bishop" or t == "knight"

	# Rey + Alfil contra Rey + Alfil en casillas del mismo color
	if non_kings.size() == 2:
		var a := non_kings[0]
		var b := non_kings[1]
		if a["type"] == "bishop" and b["type"] == "bishop" and a["color"] != b["color"]:
			return a["square_color"] == b["square_color"]

	return false


func _rebuild_captured_from_board() -> void:
	var standard := {
		"w_pawn": 8, "w_rook": 2, "w_knight": 2, "w_bishop": 2, "w_queen": 1,
		"b_pawn": 8, "b_rook": 2, "b_knight": 2, "b_bishop": 2, "b_queen": 1,
	}
	var current_counts: Dictionary = {}
	for y in range(8):
		for x in range(8):
			var p: String = _board[y][x]
			if p != "":
				current_counts[p] = current_counts.get(p, 0) + 1

	captured_by_white.clear()
	captured_by_black.clear()

	for piece_id in standard.keys():
		var missing: int = max(0, standard[piece_id] - current_counts.get(piece_id, 0))
		for _i in range(missing):
			if PieceAssets.is_black(piece_id):
				captured_by_white.append(piece_id)
			else:
				captured_by_black.append(piece_id)

	_sort_captured(captured_by_white)
	_sort_captured(captured_by_black)


func _sort_captured(list: Array[String]) -> void:
	list.sort_custom(func(a: String, b: String) -> bool:
		return PieceAssets.get_piece_value(a) > PieceAssets.get_piece_value(b)
	)
