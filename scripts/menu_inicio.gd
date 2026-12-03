extends Control

@onready var _menu_panel: PanelContainer = $MenuPanel
@onready var _slots_panel: PanelContainer = $SlotsPanel
@onready var _controls_panel: PanelContainer = $MenuPanel/VBoxContainer/controls_panel
@onready var _play_button: Button = $MenuPanel/VBoxContainer/play_button
@onready var _slot_buttons: Array[Button] = [
	$SlotsPanel/VBoxContainer/slot_1/slot_1_button,
	$SlotsPanel/VBoxContainer/slot_2/slot_2_button,
	$SlotsPanel/VBoxContainer/slot_3/slot_3_button,
]
@onready var _reset_buttons: Array[Button] = [
	$SlotsPanel/VBoxContainer/slot_1/slot_1_reset,
	$SlotsPanel/VBoxContainer/slot_2/slot_2_reset,
	$SlotsPanel/VBoxContainer/slot_3/slot_3_reset,
]
@onready var _reset_confirm: ConfirmationDialog = $ResetConfirm
@onready var _ajustes = $Ajustes
@onready var _embers: Node2D = $Embers
@onready var _music: AudioStreamPlayer = $MenuMusic
@onready var _prologo: DialogueResource = load("res://dialogue/prologo.dialogue")

var _starting: bool = false
var _pending_reset_slot: int = 0


func _ready() -> void:
	get_tree().paused = false
	# En el menu el cierre de ventana es inmediato; el juego intercepta el suyo.
	get_tree().auto_accept_quit = true

	var viewport_rect := get_viewport_rect()
	_embers.position = viewport_rect.size / 2.0
	for emitter in _embers.get_children():
		if emitter is CPUParticles2D:
			emitter.emission_rect_extents = viewport_rect.size / 2.0

	var stream := _music.stream as AudioStreamMP3
	if stream != null:
		stream.loop = true
	if _music:
		_music.bus = &"Music"
	# En headless no hay dispositivo de audio; evitar crear un playback que fugue al salir.
	if DisplayServer.get_name() != "headless":
		_music.play()

	_slots_panel.visible = false
	_refresh_slots()
	UiSounds.wire_dialog(_reset_confirm)
	_play_button.grab_focus()


func _refresh_slots() -> void:
	for i in _slot_buttons.size():
		var slot: int = i + 1
		var data := SaveManager.get_slot_summary(slot)
		_slot_buttons[i].text = _slot_text(slot, data)
		_reset_buttons[i].disabled = not bool(data.used)


func _slot_text(slot: int, data: Dictionary) -> String:
	if not bool(data.used):
		return "PARTIDA %d — VACÍA" % slot
	if bool(data.cave_seen):
		return "PARTIDA %d — COMPLETADA" % slot
	var zone: String = "INICIO"
	match String(data.checkpoint):
		"tras_jefe":
			zone = "TRAS EL JEFE"
		"cueva":
			zone = "CUEVA"
	return "PARTIDA %d — EN CURSO (%s)" % [slot, zone]


# --- Panel de partidas -------------------------------------------------------


func _on_play_button_pressed() -> void:
	if _starting:
		return
	_controls_panel.visible = false
	_menu_panel.visible = false
	_slots_panel.visible = true
	UiSounds.play_transition()
	_refresh_slots()
	_slot_buttons[0].grab_focus()


func _on_slots_back_pressed() -> void:
	_slots_panel.visible = false
	_menu_panel.visible = true
	UiSounds.play_transition()
	_play_button.grab_focus()


func _on_slot_pressed(slot: int) -> void:
	if _starting:
		return
	_starting = true
	_music.stop()
	_slots_panel.visible = false
	_menu_panel.visible = false
	get_tree().paused = false

	var data := SaveManager.get_slot_summary(slot)
	if bool(data.used) and SaveManager.load_slot(slot):
		# Continuar una partida: no se repite el prologo.
		ColorSystem.sync_from_save()
		get_tree().change_scene_to_file("res://scenes/main.tscn")
		return

	# Partida nueva desde cero, con prologo.
	SaveManager.start_new_game(slot)
	ColorSystem.sync_from_save()
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(_prologo, "prologo")


func _on_dialogue_ended(_resource: DialogueResource) -> void:
	SaveManager.save_active()
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _on_reset_slot_pressed(slot: int) -> void:
	if _starting:
		return
	_pending_reset_slot = slot
	_reset_confirm.dialog_text = "¿Borrar todo el progreso de la PARTIDA %d?\nEsta acción no se puede deshacer." % slot
	_reset_confirm.popup_centered()


func _on_reset_confirmed() -> void:
	if _pending_reset_slot <= 0:
		return
	SaveManager.reset_slot(_pending_reset_slot)
	_pending_reset_slot = 0
	_refresh_slots()


func _on_controls_button_pressed() -> void:
	_controls_panel.visible = not _controls_panel.visible
	UiSounds.play_transition()


func _on_ajustes_button_pressed() -> void:
	UiSounds.play_transition()
	_ajustes.open()


func _exit_tree() -> void:
	if _music != null:
		_music.stop()
		_music.stream = null


func _on_exit_button_pressed() -> void:
	get_tree().quit()
