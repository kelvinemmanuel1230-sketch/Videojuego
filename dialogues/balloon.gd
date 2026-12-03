class_name PrologoBalloon extends CanvasLayer
## Globo de diálogo del prólogo, con fondo negro a pantalla completa.

signal dialogue_line_shown(index: int, line: DialogueLine)

@export var dialogue_resource: DialogueResource
@export var start_from_cue: String = ""
@export var auto_start: bool = false
@export var will_block_other_input: bool = true
@export var next_action: StringName = &"ui_accept"
@export var skip_action: StringName = &"ui_cancel"

@onready var audio_stream_player: AudioStreamPlayer = %AudioStreamPlayer

var temporary_game_states: Array = []
var is_waiting_for_input: bool = false
var will_hide_balloon: bool = false
var locals: Dictionary = {}
var _locale: String = TranslationServer.get_locale()

var dialogue_line: DialogueLine:
	set(value):
		if value:
			dialogue_line = value
			apply_dialogue_line()
		else:
			dialogue_line = value
			if owner == null:
				queue_free()
			else:
				hide()
	get:
		return dialogue_line

var mutation_cooldown: Timer = Timer.new()

@onready var balloon: Control = %Balloon
@onready var character_label: RichTextLabel = %CharacterLabel
@onready var dialogue_label: DialogueLabel = %DialogueLabel
@onready var responses_menu: DialogueResponsesMenu = %ResponsesMenu
@onready var progress: Polygon2D = %Progress
@onready var skip_button: Button = %SkipButton
@onready var black_background: ColorRect = $BlackBackground

var _skipping: bool = false
var _line_index: int = -1


func _ready() -> void:
	balloon.hide()
	Engine.get_singleton("DialogueManager").mutated.connect(_on_mutated)

	if responses_menu.next_action.is_empty():
		responses_menu.next_action = next_action

	mutation_cooldown.timeout.connect(_on_mutation_cooldown_timeout)
	add_child(mutation_cooldown)
	skip_button.pressed.connect(_on_skip_button_pressed)

	if auto_start:
		if not is_instance_valid(dialogue_resource):
			assert(false, "Falta el recurso de diálogo para el inicio automático.")
		start()


func _process(_delta: float) -> void:
	if is_instance_valid(dialogue_line):
		progress.visible = not dialogue_label.is_typing and dialogue_line.responses.size() == 0 and not dialogue_line.has_tag("voice")


func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	# Tab llega antes a la navegación de foco de la UI, por eso se atrapa aquí.
	# Se miran keycode y physical_keycode para funcionar con cualquier teclado.
	if not event.pressed or event.echo:
		return
	if event.keycode != KEY_TAB and event.physical_keycode != KEY_TAB:
		return
	get_viewport().set_input_as_handled()
	_skip_all()


func _unhandled_input(event: InputEvent) -> void:
	if will_block_other_input:
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and _locale != TranslationServer.get_locale() and is_instance_valid(dialogue_label):
		_locale = TranslationServer.get_locale()
		var visible_ratio: float = dialogue_label.visible_ratio
		await dialogue_line.refresh()
		if visible_ratio < 1:
			dialogue_label.skip_typing()


func start(with_dialogue_resource: DialogueResource = null, cue: String = "", extra_game_states: Array = []) -> void:
	temporary_game_states = [self] + extra_game_states
	is_waiting_for_input = false
	_skipping = false
	_line_index = -1
	skip_button.disabled = false
	if is_instance_valid(with_dialogue_resource):
		dialogue_resource = with_dialogue_resource
	if not cue.is_empty():
		start_from_cue = cue
	dialogue_line = await dialogue_resource.get_next_dialogue_line(start_from_cue, temporary_game_states)
	black_background.visible = _should_show_background()
	show()


func apply_dialogue_line() -> void:
	mutation_cooldown.stop()
	progress.hide()
	is_waiting_for_input = false
	balloon.focus_mode = Control.FOCUS_ALL
	balloon.grab_focus()
	_line_index += 1
	dialogue_line_shown.emit(_line_index, dialogue_line)

	character_label.visible = not dialogue_line.character.is_empty()
	character_label.text = tr(dialogue_line.character, "dialogue")

	dialogue_label.hide()
	dialogue_label.dialogue_line = dialogue_line

	responses_menu.hide()
	responses_menu.responses = dialogue_line.responses

	balloon.show()
	will_hide_balloon = false

	dialogue_label.show()
	if not dialogue_line.text.is_empty():
		dialogue_label.type_out()
		await dialogue_label.finished_typing

	if dialogue_line.has_tag("voice"):
		audio_stream_player.stream = load(dialogue_line.get_tag_value("voice"))
		audio_stream_player.play()
		await audio_stream_player.finished
		next(dialogue_line.next_id)
	elif dialogue_line.responses.size() > 0:
		balloon.focus_mode = Control.FOCUS_NONE
		responses_menu.show()
		responses_menu.focus_first_item()
	elif dialogue_line.time != "":
		var time: float = dialogue_line.text.length() * 0.02 if dialogue_line.time == "auto" else dialogue_line.time.to_float()
		await get_tree().create_timer(time).timeout
		next(dialogue_line.next_id)
	else:
		is_waiting_for_input = true
		balloon.focus_mode = Control.FOCUS_ALL
		balloon.grab_focus()


func next(next_id: String) -> void:
	dialogue_line = await dialogue_resource.get_next_dialogue_line(next_id, temporary_game_states)


func _on_mutation_cooldown_timeout() -> void:
	if will_hide_balloon:
		will_hide_balloon = false
		balloon.hide()


func _on_mutated(mutation: Dictionary) -> void:
	if not mutation.is_inline:
		is_waiting_for_input = false
		will_hide_balloon = true
		mutation_cooldown.start(0.1)


func _on_balloon_gui_input(event: InputEvent) -> void:
	if not is_instance_valid(dialogue_line):
		return
	if dialogue_label.is_typing:
		var mouse_was_clicked: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed()
		var skip_button_was_pressed: bool = event.is_action_pressed(skip_action)
		if mouse_was_clicked or skip_button_was_pressed:
			get_viewport().set_input_as_handled()
			UiSounds.play_click()
			dialogue_label.skip_typing()
			return

	if not is_waiting_for_input:
		return
	if dialogue_line.responses.size() > 0:
		return

	get_viewport().set_input_as_handled()

	if event is InputEventMouseButton and event.is_pressed() and event.button_index == MOUSE_BUTTON_LEFT:
		UiSounds.play_click()
		next(dialogue_line.next_id)
	elif event.is_action_pressed(next_action) and get_viewport().gui_get_focus_owner() == balloon:
		UiSounds.play_click()
		next(dialogue_line.next_id)


func _on_responses_menu_response_selected(response: DialogueResponse) -> void:
	UiSounds.play_click()
	next(response.next_id)


func _on_skip_button_pressed() -> void:
	UiSounds.play_click()
	_skip_all()


func _should_show_background() -> bool:
	if not is_instance_valid(dialogue_resource):
		return false
	return dialogue_resource.resource_path == "res://dialogue/prologo.dialogue"


## Salta todas las líneas restantes y cierra el globo.
func _skip_all() -> void:
	if _skipping or not is_instance_valid(dialogue_line):
		return
	_skipping = true
	skip_button.disabled = true

	var guard: int = 0
	while is_instance_valid(dialogue_line) and guard < 128:
		if dialogue_label.is_typing:
			dialogue_label.skip_typing()
		var next_id: String = dialogue_line.next_id
		guard += 1
		await next(next_id)

	# Si se alcanzó el límite de seguridad, el globo sigue vivo: se rearma.
	if is_instance_valid(dialogue_line):
		_skipping = false
		skip_button.disabled = false
