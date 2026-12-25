class_name PieceAssets
extends RefCounted

## Diccionario centralizado que mapea cada pieza a su textura PNG en res://assets/pieces/.
## Si el archivo no existe todavía, ChessPieceView dibuja un placeholder limpio automáticamente.
const PIECE_TEXTURES: Dictionary = {
	"w_pawn": "res://assets/pieces/w_pawn.png",
	"w_rook": "res://assets/pieces/w_rook.png",
	"w_knight": "res://assets/pieces/w_knight.png",
	"w_bishop": "res://assets/pieces/w_bishop.png",
	"w_queen": "res://assets/pieces/w_queen.png",
	"w_king": "res://assets/pieces/w_king.png",
	"b_pawn": "res://assets/pieces/b_pawn.png",
	"b_rook": "res://assets/pieces/b_rook.png",
	"b_knight": "res://assets/pieces/b_knight.png",
	"b_bishop": "res://assets/pieces/b_bishop.png",
	"b_queen": "res://assets/pieces/b_queen.png",
	"b_king": "res://assets/pieces/b_king.png",
}

## Letras mostradas en los placeholders circulares (notación en español sin ambigüedad: D = Dama, R = Rey).
const PLACEHOLDER_LETTERS: Dictionary = {
	"pawn": "P",
	"rook": "T",
	"knight": "C",
	"bishop": "A",
	"queen": "D",
	"king": "R",
}

const PIECE_VALUES: Dictionary = {
	"pawn": 1,
	"knight": 3,
	"bishop": 3,
	"rook": 5,
	"queen": 9,
	"king": 0,
}

static var _texture_cache: Dictionary = {}


static func get_texture(piece_id: String) -> Texture2D:
	if not PIECE_TEXTURES.has(piece_id):
		return null
	if _texture_cache.has(piece_id):
		return _texture_cache[piece_id]

	var path: String = PIECE_TEXTURES[piece_id]
	if ResourceLoader.exists(path):
		var resource := ResourceLoader.load(path)
		if resource is Texture2D:
			_texture_cache[piece_id] = resource
			return resource
	return null


static func clear_cache() -> void:
	_texture_cache.clear()


static func is_white(piece_id: String) -> bool:
	return piece_id.begins_with("w_")


static func is_black(piece_id: String) -> bool:
	return piece_id.begins_with("b_")


static func get_color(piece_id: String) -> String:
	if piece_id.begins_with("w_"):
		return "white"
	if piece_id.begins_with("b_"):
		return "black"
	return ""


static func get_piece_type(piece_id: String) -> String:
	if piece_id.length() <= 2:
		return ""
	return piece_id.substr(2)


static func get_placeholder_letter(piece_id: String) -> String:
	var piece_type := get_piece_type(piece_id)
	return PLACEHOLDER_LETTERS.get(piece_type, "?")


static func get_piece_value(piece_id: String) -> int:
	var piece_type := get_piece_type(piece_id)
	return PIECE_VALUES.get(piece_type, 0)
