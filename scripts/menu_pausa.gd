extends Control

@onready var _ajustes = $Ajustes


func pause() -> void:
	get_tree().paused = not get_tree().paused
	visible = get_tree().paused
	if visible:
		UiSounds.play_transition()


func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("pause"):
		return
	if _ajustes.is_open():
		_ajustes.close()
		get_viewport().set_input_as_handled()
		return
	pause()


func _on_continue_button_pressed() -> void:
	pause()


func _on_ajustes_button_pressed() -> void:
	UiSounds.play_transition()
	_ajustes.open()


func _on_reset_button_pressed() -> void:
	get_tree().paused = false
	get_tree().reload_current_scene()


func _on_menu_button_pressed() -> void:
	get_tree().paused = false
	# Guarda la posicion y el progreso antes de volver al menu principal.
	var game := get_tree().get_first_node_in_group("game")
	if game != null and game.has_method("save_current_state"):
		game.call("save_current_state")
	SaveManager.leave_active_game()
	get_tree().change_scene_to_file("res://scenes/menu_inicio.tscn")


func _on_exit_button_pressed() -> void:
	# El nivel muestra el dialogo "Guardar y salir".
	var game := get_tree().get_first_node_in_group("game")
	if game != null and game.has_method("show_save_quit_dialog"):
		game.call("show_save_quit_dialog")
		return
	get_tree().quit()
