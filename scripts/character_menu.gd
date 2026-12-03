extends CanvasLayer

## Menú del personaje. Se abre con E y se cierra al recibir daño.
## El collar muestra el código obtenido y un editor donde hay que escribirlo a mano.
## Mientras el editor tiene el foco el personaje queda quieto, pero el mundo sigue.

@onready var _obtained_hint: Label = $CodePanel/MarginContainer/VBoxContainer/ObtainedHint
@onready var _obtained_code: CodeEdit = $CodePanel/MarginContainer/VBoxContainer/ObtainedCode
@onready var _editor_hint: Label = $EditorPanel/MarginContainer/VBoxContainer/EditorHint
@onready var _input_code: CodeEdit = $EditorPanel/MarginContainer/VBoxContainer/InputCode
@onready var _status_label: Label = $EditorPanel/MarginContainer/VBoxContainer/StatusLabel
@onready var _apply_button: Button = $EditorPanel/MarginContainer/VBoxContainer/ApplyButton
@onready var _close_button: Button = $EditorPanel/MarginContainer/VBoxContainer/CloseButton

const STATUS_COLOR: Color = Color(0.75, 0.95, 0.95, 1.0)
const ERROR_COLOR: Color = Color(1.0, 0.42, 0.42, 1.0)
const SUCCESS_COLOR: Color = Color(0.47, 0.8, 0.17, 1.0)

var _last_health: int = 0
var _player: Player
var _typing_lock: bool = false


func _ready() -> void:
	_set_menu_visible(false)

	_player = get_tree().get_first_node_in_group("player") as Player
	if _player != null:
		_last_health = _player.get_health()
		_player.health_changed.connect(_on_health_changed)

	_input_code.focus_entered.connect(_on_input_focus_entered)
	_input_code.focus_exited.connect(_on_input_focus_exited)
	ColorSystem.css_unlocked.connect(_refresh)
	ColorSystem.color_restored.connect(_refresh)
	_refresh()


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("collar"):
		return
	# Mientras el editor tiene el foco, la E forma parte del código.
	if visible and _input_code.has_focus():
		return
	UiSounds.play_alert()
	_set_menu_visible(not visible)
	get_viewport().set_input_as_handled()


func _set_menu_visible(show_menu: bool) -> void:
	visible = show_menu
	if not show_menu:
		_input_code.release_focus()
		_release_typing_lock()
		return
	_refresh()


func _on_health_changed(current: int, _maximum: int) -> void:
	if current < _last_health:
		_set_menu_visible(false)
	_last_health = current


## Mientras se escribe el CSS el personaje queda quieto, pero el mundo sigue.
func _on_input_focus_entered() -> void:
	if _player == null or not is_instance_valid(_player) or _player.is_dead():
		return
	# Si ya estaba bloqueado por un diálogo, no nos adueñamos de ese bloqueo.
	if not _player.is_physics_processing():
		return
	_typing_lock = true
	_player.set_dialogue_locked(true)


func _on_input_focus_exited() -> void:
	_release_typing_lock()


func _release_typing_lock() -> void:
	if not _typing_lock:
		return
	_typing_lock = false
	if _player != null and is_instance_valid(_player) and not _player.is_dead():
		_player.set_dialogue_locked(false)


func _on_apply_button_pressed() -> void:
	if ColorSystem.try_insert_css(_input_code.text):
		_input_code.release_focus()
		_refresh()
		_set_status("Código correcto. El color vuelve al mundo.", false, SUCCESS_COLOR)
	else:
		_set_status("El código no coincide. Revisa selectores, llaves y puntos y coma.", true)
		_input_code.grab_focus()


func _on_input_code_text_changed() -> void:
	_apply_button.disabled = not _can_apply()


func _on_close_button_pressed() -> void:
	_set_menu_visible(false)


func _can_apply() -> bool:
	return ColorSystem.css_available \
		and not ColorSystem.has_color \
		and not _input_code.text.strip_edges().is_empty()


func _refresh() -> void:
	if ColorSystem.has_color:
		_obtained_hint.text = "El collar ya está activo. El mundo recuperó su color."
		_obtained_code.text = ColorSystem.CSS_CODE
		_editor_hint.text = "No hace falta insertar nada más."
		_input_code.editable = false
		_input_code.focus_mode = Control.FOCUS_NONE
		_apply_button.disabled = true
		_apply_button.text = "CÓDIGO INSERTADO"
		_set_status("Collar activo. El color está restaurado.", false, SUCCESS_COLOR)
	elif ColorSystem.css_available:
		_obtained_hint.text = "Este es el código que dejó el jefe. Escríbelo a mano en la ventana de la derecha."
		_obtained_code.text = ColorSystem.CSS_CODE
		_editor_hint.text = "Haz clic en el editor para escribir. No se permite pegar."
		_input_code.editable = true
		_input_code.focus_mode = Control.FOCUS_ALL
		_apply_button.text = "APLICAR CÓDIGO"
		_apply_button.disabled = not _can_apply()
		if _input_code.text.strip_edges().is_empty():
			_set_status("Escribe el código y pulsa APLICAR.", false)
	else:
		_obtained_hint.text = "El collar está en blanco. Derrota al virus para obtener el código."
		_obtained_code.text = ""
		_editor_hint.text = "Todavía no hay ningún código que insertar."
		_input_code.editable = false
		_input_code.focus_mode = Control.FOCUS_NONE
		_input_code.text = ""
		_apply_button.disabled = true
		_apply_button.text = "SIN CÓDIGO"
		_set_status("Sin código disponible.", false)


func _set_status(text: String, is_error: bool, color: Color = STATUS_COLOR) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", ERROR_COLOR if is_error else color)
