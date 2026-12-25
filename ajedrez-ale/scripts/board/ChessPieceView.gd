class_name ChessPieceView
extends Control

## Vista de una pieza individual.
## Si existe el PNG en res://assets/pieces/<piece_id>.png lo muestra automáticamente;
## si no existe, dibuja un placeholder circular limpio con la letra de la pieza.

const WHITE_FILL := Color("#FCF8F3")
const WHITE_BORDER := Color("#8D6E71")
const WHITE_TEXT := Color("#3B2B30")

const BLACK_FILL := Color("#261F27")
const BLACK_BORDER := Color("#D8B49E")
const BLACK_TEXT := Color("#FAF4EE")

const SHADOW_COLOR := Color(0.16, 0.10, 0.13, 0.24)

var piece_id: String = ""
var _texture: Texture2D = null
var _sprite: TextureRect
var _letter_label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE

	_sprite = TextureRect.new()
	_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
	_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_sprite.anchor_left = 0.02
	_sprite.anchor_top = 0.02
	_sprite.anchor_right = 0.98
	_sprite.anchor_bottom = 0.98
	_sprite.offset_left = 0.0
	_sprite.offset_top = 0.0
	_sprite.offset_right = 0.0
	_sprite.offset_bottom = 0.0
	add_child(_sprite)

	_letter_label = Label.new()
	_letter_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letter_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_letter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_letter_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_letter_label)


func setup(p_piece_id: String) -> void:
	piece_id = p_piece_id
	_texture = PieceAssets.get_texture(piece_id)

	if _texture != null:
		_sprite.texture = _texture
		_sprite.visible = true
		_letter_label.visible = false
	else:
		_sprite.texture = null
		_sprite.visible = false
		_letter_label.visible = true
		_letter_label.text = PieceAssets.get_placeholder_letter(piece_id)
		var text_color := WHITE_TEXT if PieceAssets.is_white(piece_id) else BLACK_TEXT
		_letter_label.add_theme_color_override("font_color", text_color)
		_update_label_size()

	queue_redraw()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_update_label_size()
		queue_redraw()


func _update_label_size() -> void:
	if _letter_label == null:
		return
	var side := minf(size.x, size.y)
	if side <= 0.0:
		return
	var font_px := maxi(12, int(round(side * 0.42)))
	_letter_label.add_theme_font_size_override("font_size", font_px)


func _draw() -> void:
	# Si ya se cargó el PNG real, no dibujamos el placeholder circular.
	if _texture != null or piece_id == "":
		return

	var side := minf(size.x, size.y)
	if side <= 0.0:
		return

	var center := size * 0.5
	var radius := side * 0.39
	var is_white_piece := PieceAssets.is_white(piece_id)
	var fill_color := WHITE_FILL if is_white_piece else BLACK_FILL
	var border_color := WHITE_BORDER if is_white_piece else BLACK_BORDER
	var border_width := maxf(2.0, side * 0.042)

	# Sombra suave
	draw_circle(center + Vector2(0.0, side * 0.035), radius, SHADOW_COLOR, true, -1.0, true)

	# Círculo principal
	draw_circle(center, radius, fill_color, true, -1.0, true)

	# Borde exterior limpio
	draw_arc(center, radius - border_width * 0.4, 0.0, TAU, 48, border_color, border_width, true)

	# Doble aro delicado para Rey y Dama (fácil distinción visual en modo placeholder)
	var piece_type := PieceAssets.get_piece_type(piece_id)
	if piece_type == "king" or piece_type == "queen":
		var inner_alpha := 0.45 if is_white_piece else 0.55
		var inner_color := Color(border_color.r, border_color.g, border_color.b, inner_alpha)
		draw_arc(center, radius * 0.78, 0.0, TAU, 40, inner_color, maxf(1.2, side * 0.018), true)
