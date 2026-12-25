extends Control

## Menú Principal minimalista y romántico (Arya ♥ Morgana).
## Permite crear una partida online (Arya / Blancas), unirse por código (Morgana / Negras),
## jugar en modo local, silenciar/activar audio y abrir el easter egg romántico (5 toques).

const GAME_SCENE_PATH := "res://scenes/game/GameScreen.tscn"
const EASTER_EGG_TAPS := 5
const EASTER_EGG_WINDOW_MS := 2500

const COLOR_TEXT_DARK := Color("#3B2B30")
const COLOR_TEXT_MUTED := Color("#7E656A")
const COLOR_ERROR := Color("#B83B52")
const COLOR_INFO := Color("#8C6268")

@onready var mute_button: Button = %MuteButton
@onready var content_column: VBoxContainer = %ContentColumn
@onready var emblem_label: Label = %EmblemLabel
@onready var title_label: Label = %TitleLabel
@onready var online_card: PanelContainer = %OnlineCard
@onready var create_button: Button = %CreateButton
@onready var code_input: LineEdit = %CodeInput
@onready var join_button: Button = %JoinButton
@onready var local_button: Button = %LocalButton
@onready var feedback_label: Label = %FeedbackLabel

var _is_sanitizing_input: bool = false
var _love_note_modal: LoveNoteModal
var _secret_tap_count: int = 0
var _last_secret_tap_ms: int = 0


func _ready() -> void:
	_apply_romantic_theme()

	# Asegurar que al volver al menú no quede ningún polling activo
	NetworkManager.leave_room()

	# Modal oculto del Easter Egg romántico
	_love_note_modal = LoveNoteModal.new()
	add_child(_love_note_modal)

	mute_button.pressed.connect(_on_mute_pressed)
	create_button.pressed.connect(_on_create_pressed)
	join_button.pressed.connect(_on_join_pressed)
	local_button.pressed.connect(_on_local_pressed)
	code_input.text_changed.connect(_on_code_text_changed)
	code_input.text_submitted.connect(_on_code_submitted)

	emblem_label.gui_input.connect(_on_secret_area_input)
	title_label.gui_input.connect(_on_secret_area_input)

	AudioManager.mute_changed.connect(_on_mute_changed)
	NetworkManager.room_created.connect(_on_room_created)
	NetworkManager.room_joined.connect(_on_room_joined)
	NetworkManager.request_error.connect(_on_request_error)

	_update_mute_button()
	_set_feedback("", false)
	call_deferred("_update_responsive_width")


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED and is_node_ready():
		call_deferred("_update_responsive_width")


func _update_responsive_width() -> void:
	if content_column == null or size.x <= 0.0:
		return
	var target_w := clampf(size.x - 56.0, 280.0, 500.0)
	content_column.custom_minimum_size.x = target_w


func _on_secret_area_input(event: InputEvent) -> void:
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


func _on_create_pressed() -> void:
	if NetworkManager.is_action_busy():
		return
	AudioManager.play_ui_click()
	_set_loading(true, "Creando sala para Arya 🐾...")
	NetworkManager.create_room()


func _on_join_pressed() -> void:
	if NetworkManager.is_action_busy():
		return
	AudioManager.play_ui_click()
	var code := code_input.text.strip_edges().to_upper()
	if code.length() != 4:
		_set_feedback("Escribe el código de 4 letras para unirte.", true)
		code_input.grab_focus()
		return
	_set_loading(true, "Buscando sala %s para Morgana 🐈‍⬛..." % code)
	NetworkManager.join_room(code)


func _on_local_pressed() -> void:
	AudioManager.play_ui_click()
	NetworkManager.setup_local_session()
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_code_text_changed(new_text: String) -> void:
	if _is_sanitizing_input:
		return
	_is_sanitizing_input = true

	var caret := code_input.caret_column
	var filtered := ""
	for ch in new_text.to_upper():
		if (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9"):
			filtered += ch
	filtered = filtered.substr(0, 4)

	if filtered != new_text:
		code_input.text = filtered
		code_input.caret_column = mini(caret, filtered.length())

	_is_sanitizing_input = false


func _on_code_submitted(_text: String) -> void:
	_on_join_pressed()


func _on_room_created(_game_data: Dictionary) -> void:
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_room_joined(_game_data: Dictionary) -> void:
	get_tree().change_scene_to_file(GAME_SCENE_PATH)


func _on_request_error(_action: String, message: String) -> void:
	_set_loading(false, "")
	_set_feedback(message, true)


func _set_loading(loading: bool, status_text: String) -> void:
	create_button.disabled = loading
	join_button.disabled = loading
	local_button.disabled = loading
	code_input.editable = not loading
	if loading:
		_set_feedback(status_text, false)


func _set_feedback(message: String, is_error: bool) -> void:
	feedback_label.text = message
	feedback_label.visible = not message.is_empty()
	feedback_label.add_theme_color_override("font_color", COLOR_ERROR if is_error else COLOR_INFO)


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

	# Tarjeta central para modo online
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = Color("#FFFBF7")
	card_style.border_color = Color("#DFC2B5")
	card_style.set_border_width_all(2)
	card_style.set_corner_radius_all(22)
	card_style.content_margin_left = 24
	card_style.content_margin_right = 24
	card_style.content_margin_top = 24
	card_style.content_margin_bottom = 24
	card_style.shadow_color = Color(0.28, 0.16, 0.19, 0.10)
	card_style.shadow_size = 18
	card_style.shadow_offset = Vector2(0, 6)
	online_card.add_theme_stylebox_override("panel", card_style)

	# Campo de código (4 letras)
	var input_normal := StyleBoxFlat.new()
	input_normal.bg_color = Color("#F9F1EC")
	input_normal.border_color = Color("#CFAEA2")
	input_normal.set_border_width_all(2)
	input_normal.set_corner_radius_all(14)
	input_normal.content_margin_left = 14
	input_normal.content_margin_right = 14
	input_normal.content_margin_top = 10
	input_normal.content_margin_bottom = 10

	var input_focus := input_normal.duplicate() as StyleBoxFlat
	input_focus.border_color = Color("#B87A7C")
	input_focus.bg_color = Color("#FFFDFB")

	code_input.add_theme_stylebox_override("normal", input_normal)
	code_input.add_theme_stylebox_override("focus", input_focus)
	code_input.add_theme_stylebox_override("read_only", input_normal)
	code_input.add_theme_color_override("font_color", COLOR_TEXT_DARK)
	code_input.add_theme_color_override("font_placeholder_color", Color("#AE9498"))
	code_input.add_theme_color_override("caret_color", COLOR_TEXT_DARK)

	# Botones con la misma paleta de Fase 1
	_style_button(mute_button, Color("#EFE2DB"), Color("#E5D2C8"), COLOR_TEXT_DARK, Color("#C9A89E"), 14, 10, 6)
	_style_button(create_button, Color("#C48787"), Color("#B07373"), Color("#FFFBF8"), Color("#A96B6B"))
	_style_button(join_button, Color("#2C222B"), Color("#3E303D"), Color("#FAF4EE"), Color("#56414F"))
	_style_button(local_button, Color("#EFE2DB"), Color("#E5D2C8"), COLOR_TEXT_DARK, Color("#C9A89E"))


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
