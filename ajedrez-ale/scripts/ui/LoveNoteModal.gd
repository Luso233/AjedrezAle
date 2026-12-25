class_name LoveNoteModal
extends Control

## Easter Egg romántico oculto para Ale.
## Se abre al tocar 5 veces seguidas el corazón ♥ o el título "ARYA ♥ MORGANA"
## en el Menú Principal o en la parte superior del tablero, sin interrumpir la partida.

# ==============================================================================
# CARTA ROMÁNTICA PARA ALE — EDITA ESTAS 3 CONSTANTES ANTES DE COMPILAR EL APK
# ==============================================================================
const LETTER_TITLE: String = "Feliz Navidad, Preciosa mujer"

const LETTER_BODY: String = (
	"Si estás leyendo esto, encontraste el secreto del juego. Sé que este último mes ha sido una locura y que esta no es la Navidad que hubiéramos querido pasar, lejos el uno del otro y compartiendo el tiempo entre llamadas en el frío y partidas desde la sala de espera. Aun así, quería que tuvieras algo hecho por mí para recordarte lo muchísimo que te amo.\n\n"
	+ "No me alcanzan las palabras para agradecerte el enorme sacrificio que has hecho yendo todos los días, sin falta, a cuidar a Arya y a Morgana. Saber que ellas están bien y en tus manos me ha dado la paz que tanto necesitaba en estas semanas tan pesadas. Valoro nuestra relación más de lo que te imaginas y estoy profundamente agradecido de tenerte en mi vida, sobre todo cuando las cosas se ponen difíciles.\n\n"
	+ "Te prometo que toda esta tormenta va a pasar y que vamos a recuperar cada momento perdido. Voy a darlo todo para construir un futuro próspero, tranquilo y muy feliz a tu lado, donde nuestra única pelea sea ver quién gana la siguiente partida. Gracias por ser mi apoyo y mi lugar seguro. ¡Muy Feliz Navidad, mi amorcito!"
)

const LETTER_SIGNATURE: String = "Con todo mi amor,\nLuis."
# ==============================================================================

const COLOR_TEXT_DARK := Color("#3B2B30")
const COLOR_BODY_TEXT := Color("#4C383D")
const COLOR_SIGNATURE := Color("#8A6268")
const COLOR_ROSE := Color("#C48787")

var _backdrop: ColorRect
var _outer_card: PanelContainer
var _scroll: ScrollContainer
var _close_button: Button
var _tween: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	z_index = 30

	_build_ui()
	call_deferred("_update_card_bounds")


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		call_deferred("_update_card_bounds")


func open_note() -> void:
	if visible:
		return
	_play_ui_click()
	_update_card_bounds()
	visible = true

	if _tween != null and is_instance_valid(_tween):
		_tween.kill()

	modulate.a = 0.0
	_outer_card.scale = Vector2(0.86, 0.86)
	call_deferred("_center_card_pivot")

	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(self, "modulate:a", 1.0, 0.30).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.tween_property(_outer_card, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func close_note() -> void:
	if not visible:
		return
	_play_ui_click()

	if _tween != null and is_instance_valid(_tween):
		_tween.kill()

	_center_card_pivot()
	_tween = create_tween()
	_tween.set_parallel(true)
	_tween.tween_property(self, "modulate:a", 0.0, 0.20).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	_tween.tween_property(_outer_card, "scale", Vector2(0.92, 0.92), 0.20).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.chain().tween_callback(func() -> void:
		visible = false
	)


func _play_ui_click() -> void:
	var am := get_node_or_null("/root/AudioManager")
	if am != null:
		am.play_ui_click()


func _center_card_pivot() -> void:
	if _outer_card != null:
		_outer_card.pivot_offset = _outer_card.size * 0.5


func _update_card_bounds() -> void:
	if _outer_card == null or size.x <= 0.0 or size.y <= 0.0:
		return
	_outer_card.custom_minimum_size.x = clampf(size.x - 56.0, 300.0, 480.0)
	if _scroll != null:
		_scroll.custom_minimum_size.y = clampf(size.y * 0.44, 220.0, 440.0)
	_center_card_pivot()


func _build_ui() -> void:
	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.color = Color(0.18, 0.10, 0.13, 0.62)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	# Papel crema cálido exterior (sobre / tarjeta romántica)
	_outer_card = PanelContainer.new()
	_outer_card.custom_minimum_size = Vector2(400, 0)
	var outer_style := StyleBoxFlat.new()
	outer_style.bg_color = Color("#FFF9F3")
	outer_style.border_color = Color("#D69CA0")
	outer_style.set_border_width_all(2)
	outer_style.set_corner_radius_all(26)
	outer_style.set_content_margin_all(12)
	outer_style.shadow_color = Color(0.20, 0.10, 0.14, 0.32)
	outer_style.shadow_size = 28
	outer_style.shadow_offset = Vector2(0, 10)
	_outer_card.add_theme_stylebox_override("panel", outer_style)
	center.add_child(_outer_card)

	# Marco interior delicado estilo carta
	var inner_card := PanelContainer.new()
	var inner_style := StyleBoxFlat.new()
	inner_style.bg_color = Color("#FFFDF9")
	inner_style.border_color = Color("#EDD4CE")
	inner_style.set_border_width_all(1)
	inner_style.set_corner_radius_all(18)
	inner_style.content_margin_left = 24
	inner_style.content_margin_right = 24
	inner_style.content_margin_top = 24
	inner_style.content_margin_bottom = 22
	inner_card.add_theme_stylebox_override("panel", inner_style)
	_outer_card.add_child(inner_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	inner_card.add_child(vbox)

	# Ornamento superior de corazones y patitas
	var ornament := Label.new()
	ornament.text = "♥   🐾  ·  🐈‍⬛   ♥"
	ornament.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ornament.add_theme_font_size_override("font_size", 20)
	ornament.add_theme_color_override("font_color", COLOR_ROSE)
	vbox.add_child(ornament)

	# Título de la carta
	var title_label := Label.new()
	title_label.text = LETTER_TITLE
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.add_theme_font_size_override("font_size", 24)
	title_label.add_theme_color_override("font_color", COLOR_TEXT_DARK)
	vbox.add_child(title_label)

	# Línea divisoria rosa empolvado
	var divider := ColorRect.new()
	divider.custom_minimum_size = Vector2(0, 2)
	divider.color = Color("#EAD0CA")
	vbox.add_child(divider)

	# Cuerpo scrollable (por si la carta real es larga en celular)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, 220)
	vbox.add_child(_scroll)

	var body_label := Label.new()
	body_label.text = LETTER_BODY
	body_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.add_theme_font_size_override("font_size", 18)
	body_label.add_theme_color_override("font_color", COLOR_BODY_TEXT)
	body_label.add_theme_constant_override("line_spacing", 5)
	_scroll.add_child(body_label)

	# Firma
	var sig_label := Label.new()
	sig_label.text = LETTER_SIGNATURE
	sig_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sig_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sig_label.add_theme_font_size_override("font_size", 17)
	sig_label.add_theme_color_override("font_color", COLOR_SIGNATURE)
	vbox.add_child(sig_label)

	# Botón Cerrar ♥
	var btn_wrap := CenterContainer.new()
	vbox.add_child(btn_wrap)

	_close_button = Button.new()
	_close_button.text = "Cerrar ♥"
	_close_button.custom_minimum_size = Vector2(180, 48)
	_close_button.add_theme_font_size_override("font_size", 19)
	_style_close_button(_close_button)
	_close_button.pressed.connect(close_note)
	btn_wrap.add_child(_close_button)


func _style_close_button(btn: Button) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = COLOR_ROSE
	normal.border_color = Color("#A96B6B")
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(18)
	normal.content_margin_left = 24
	normal.content_margin_right = 24
	normal.content_margin_top = 10
	normal.content_margin_bottom = 10

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#B07373")

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("#9F6262")

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_color_override("font_color", Color("#FFFBF8"))
	btn.add_theme_color_override("font_hover_color", Color("#FFFBF8"))
	btn.add_theme_color_override("font_pressed_color", Color("#FFFBF8"))
