class_name VictoryModal
extends Control

## Modal elegante de fin de partida (Jaque Mate, Ahogado o Tablas).
## Muestra título personalizado para Arya/Morgana, sprite de la pieza ganadora (si existe),
## botón de Revancha (local u online) y botón para volver al Menú Principal.

signal rematch_requested()
signal menu_requested()

const COLOR_TEXT_DARK := Color("#3B2B30")
const COLOR_TEXT_MUTED := Color("#7E656A")
const COLOR_ACCENT_ROSE := Color("#C48787")

var _backdrop: ColorRect
var _card: PanelContainer
var _art_row: HBoxContainer
var _emblem_label: Label
var _title_label: Label
var _subtitle_label: Label
var _rematch_button: Button
var _menu_button: Button
var _tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 20

	_build_ui()
	call_deferred("_update_card_width")


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		call_deferred("_update_card_width")


func show_result(status: String, winner: String, draw_reason: String = "") -> void:
	_clear_art_row()

	if status == "checkmate":
		if winner == "white":
			_emblem_label.text = "✨  🐾  ✨"
			_title_label.text = "¡Victoria de Arya! 🐾"
			_subtitle_label.text = "Jaque Mate · Las Blancas ganan la partida"
			_add_king_preview("w_king")
		else:
			_emblem_label.text = "✨  🐈‍⬛  ✨"
			_title_label.text = "¡Victoria de Morgana! 🐈‍⬛"
			_subtitle_label.text = "Jaque Mate · Las Negras ganan la partida"
			_add_king_preview("b_king")
	else:
		_emblem_label.text = "🐾  ♥  🐈‍⬛"
		_title_label.text = "¡Empate! 🐾♥🐈‍⬛"
		_add_king_preview("w_king")
		_add_king_preview("b_king")
		if status == "stalemate" or draw_reason == "stalemate":
			_subtitle_label.text = "Tablas por rey ahogado"
		elif draw_reason == "insufficient_material":
			_subtitle_label.text = "Tablas por material insuficiente"
		elif draw_reason == "fifty_move":
			_subtitle_label.text = "Tablas por regla de 50 movimientos"
		else:
			_subtitle_label.text = "La partida terminó en tablas"

	_art_row.visible = _art_row.get_child_count() > 0
	set_rematch_loading(false)
	_update_card_width()

	visible = true
	_animate_open()


func set_rematch_loading(loading: bool) -> void:
	if _rematch_button == null:
		return
	_rematch_button.disabled = loading
	_rematch_button.text = "Reiniciando..." if loading else "Revancha"


func hide_modal() -> void:
	if _tween != null and is_instance_valid(_tween):
		_tween.kill()
	visible = false


func _animate_open() -> void:
	if _tween != null and is_instance_valid(_tween):
		_tween.kill()

	modulate.a = 0.0
	_card.scale = Vector2(0.88, 0.88)
	call_deferred("_center_card_pivot")

	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(self, "modulate:a", 1.0, 0.24).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_card, "scale", Vector2.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _center_card_pivot() -> void:
	if _card != null:
		_card.pivot_offset = _card.size * 0.5


func _update_card_width() -> void:
	if _card == null or size.x <= 0.0:
		return
	_card.custom_minimum_size.x = clampf(size.x - 64.0, 290.0, 440.0)
	_center_card_pivot()


func _clear_art_row() -> void:
	if _art_row == null:
		return
	for child in _art_row.get_children():
		child.queue_free()


func _add_king_preview(piece_id: String) -> void:
	var tex := PieceAssets.get_texture(piece_id)
	if tex == null:
		return
	var tr := TextureRect.new()
	tr.texture = tex
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(86, 86)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_row.add_child(tr)


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.15, 0.09, 0.12, 0.56)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(380, 0)
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#FFFBF7")
	card_style.border_color = COLOR_ACCENT_ROSE
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(26)
	card_style.content_margin_left = 28
	card_style.content_margin_right = 28
	card_style.content_margin_top = 28
	card_style.content_margin_bottom = 26
	card_style.shadow_color = Color(0.18, 0.10, 0.13, 0.28)
	card_style.shadow_size = 24
	card_style.shadow_offset = Vector2(0, 8)
	_card.add_theme_stylebox_override("panel", card_style)
	center.add_child(_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_card.add_child(vbox)

	_art_row = HBoxContainer.new()
	_art_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_art_row.add_theme_constant_override("separation", 16)
	vbox.add_child(_art_row)

	_emblem_label = Label.new()
	_emblem_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_emblem_label.add_theme_font_size_override("font_size", 22)
	_emblem_label.add_theme_color_override("font_color", COLOR_ACCENT_ROSE)
	vbox.add_child(_emblem_label)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.add_theme_font_size_override("font_size", 28)
	_title_label.add_theme_color_override("font_color", COLOR_TEXT_DARK)
	vbox.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 17)
	_subtitle_label.add_theme_color_override("font_color", COLOR_TEXT_MUTED)
	vbox.add_child(_subtitle_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 6)
	vbox.add_child(spacer)

	_rematch_button = Button.new()
	_rematch_button.text = "Revancha"
	_rematch_button.custom_minimum_size = Vector2(0, 52)
	_rematch_button.add_theme_font_size_override("font_size", 20)
	_style_button(_rematch_button, Color("#C48787"), Color("#B07373"), Color("#FFFBF8"), Color("#A96B6B"))
	_rematch_button.pressed.connect(func() -> void:
		_play_ui_click()
		rematch_requested.emit()
	)
	vbox.add_child(_rematch_button)

	_menu_button = Button.new()
	_menu_button.text = "Volver al Menú"
	_menu_button.custom_minimum_size = Vector2(0, 50)
	_menu_button.add_theme_font_size_override("font_size", 18)
	_style_button(_menu_button, Color("#EFE2DB"), Color("#E5D2C8"), COLOR_TEXT_DARK, Color("#C9A89E"))
	_menu_button.pressed.connect(func() -> void:
		_play_ui_click()
		menu_requested.emit()
	)
	vbox.add_child(_menu_button)


func _play_ui_click() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play_ui_click()


func _style_button(btn: Button, bg: Color, hover_bg: Color, text_color: Color, border: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(16)
	normal.content_margin_left = 20
	normal.content_margin_right = 20
	normal.content_margin_top = 12
	normal.content_margin_bottom = 12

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
