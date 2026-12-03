class_name Game
extends Node2D

## Level coordinator: respawns the player after a fall, shows the health bar and
## controls the Metal Scarf encounter.

const BOSS_DIALOGUE = preload("res://dialogue/boss1.dialogue")
const BOSS_INTRO_CUE: String = "boss1_encuentro"
const BOSS_DEFEAT_CUE: String = "boss1_derrota"
const BOSS_OVERLOAD_CUE: String = "boss1_sobrecarga"
const SLASHER_DIALOGUE = preload("res://dialogue/slasher.dialogue")
const SLASHER_INTRO_CUE: String = "slasher_encuentro"
const SLASHER_DEFEAT_CUE: String = "slasher_derrota"
const CAVE_DIALOGUE = preload("res://dialogue/cueva.dialogue")
const CAVE_CUE: String = "cueva_temblor"
const SLASHER_INTRO_RANGE: float = 300.0
const COMBO_DAMAGE: Array[int] = [1, 1, 1, 2]
const BOSS_ID: String = "metal_scarf"
## Autoguardado temporal de posicion y progreso.
const AUTOSAVE_INTERVAL: float = 600.0

@onready var _player: Player = $Player
@onready var _death_zone: Area2D = $DeathZone
@onready var _health_bar: ProgressBar = $HUD/HealthBar
@onready var _slasher: Slasher = $Enemies/slasher_1
@onready var _boss: MetalScarf = $Enemies/metal_scarf
@onready var _cave_trigger: Area2D = $CaveTrigger
@onready var _boss_panel: Control = $HUD/BossPanel
@onready var _boss_name: Label = $HUD/BossPanel/BossName
@onready var _boss_bar: ProgressBar = $HUD/BossPanel/BossBar

var _spawn_point: Vector2
var _game_over: bool = false
var _slasher_intro_started: bool = false
var _slasher_defeat_started: bool = false
var _boss_intro_started: bool = false
var _boss_defeat_started: bool = false
var _boss_defeat_ended: bool = false
var _boss_overload_started: bool = false
var _boss_overload_active: bool = false
var _boss_prev_camera: Camera2D = null
var _cave_started: bool = false
var _attack_damage: int = 1
var _autosave_timer: Timer
var _quit_dialog: ConfirmationDialog


func _ready() -> void:
	add_to_group("game")
	get_tree().auto_accept_quit = false
	_setup_quit_dialog()

	_spawn_point = _player.global_position
	var saved_spawn := SaveManager.get_spawn_position()
	if saved_spawn != Vector2.ZERO:
		_spawn_point = saved_spawn
		_player.global_position = saved_spawn
	ColorSystem.sync_from_save()

	_death_zone.body_entered.connect(_on_death_zone_body_entered)
	_player.health_changed.connect(_on_health_changed)
	_player.died.connect(_on_player_died)
	_player.attack_started.connect(_on_player_attack_started)
	_player.attack_hit.connect(_on_player_attack_hit)

	_slasher.defeated.connect(_on_slasher_defeated)
	_cave_trigger.body_entered.connect(_on_cave_trigger_body_entered)

	_boss_panel.visible = false
	if SaveManager.is_boss_defeated(BOSS_ID):
		# El jefe ya cayo en esta partida: no vuelve a aparecer.
		_boss.queue_free()
		_boss_defeat_started = true
		_boss_defeat_ended = true
	else:
		_boss.hold_idle()
		_boss_name.text = "METAL SCARF"
		_boss.health_changed.connect(_on_boss_health_changed)
		_boss.defeated.connect(_on_boss_defeated)
		if _boss.has_signal("rage_impact"):
			_boss.rage_impact.connect(_on_boss_rage_impact)
		if _boss.has_signal("phase_two_started"):
			_boss.phase_two_started.connect(_on_boss_phase_two_started)
		_update_boss_bar(_boss.get_health(), _boss.get_max_health())

	_cave_started = SaveManager.is_cave_seen()

	_update_health_bar(_player.get_health(), _player.get_max_health())
	_start_autosave()


func _start_autosave() -> void:
	if not SaveManager.has_active_game():
		return
	_autosave_timer = Timer.new()
	_autosave_timer.wait_time = AUTOSAVE_INTERVAL
	_autosave_timer.autostart = true
	_autosave_timer.timeout.connect(_on_autosave_timeout)
	add_child(_autosave_timer)


func _on_autosave_timeout() -> void:
	if _game_over or not is_instance_valid(_player) or _player.is_dead():
		return
	# Solo se guarda una posicion segura, nunca en el aire o en una caida.
	if not _player.is_on_floor():
		return
	SaveManager.set_saved_position(_player.global_position)
	SaveManager.save_active()


# --- Guardar y salir ---------------------------------------------------------


func _setup_quit_dialog() -> void:
	_quit_dialog = ConfirmationDialog.new()
	_quit_dialog.title = "GUARDAR Y SALIR"
	_quit_dialog.dialog_text = "¿Quieres guardar la partida antes de salir?"
	_quit_dialog.ok_button_text = "GUARDAR Y SALIR"
	_quit_dialog.cancel_button_text = "CANCELAR"
	_quit_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_quit_dialog.confirmed.connect(_on_save_and_quit_confirmed)
	add_child(_quit_dialog)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		show_save_quit_dialog()


## Tambien lo usa el menu de pausa para el boton "SALIR DEL JUEGO".
func show_save_quit_dialog() -> void:
	if _quit_dialog == null:
		get_tree().quit()
		return
	if _quit_dialog.visible:
		return
	_quit_dialog.popup_centered()


func _on_save_and_quit_confirmed() -> void:
	save_current_state()
	SaveManager.leave_active_game()
	get_tree().quit()


## Guarda la posicion actual (si es segura) y el progreso de la partida.
func save_current_state() -> void:
	if not _game_over and is_instance_valid(_player) and not _player.is_dead() and _player.is_on_floor():
		SaveManager.set_saved_position(_player.global_position)
	SaveManager.save_active()


func _physics_process(_delta: float) -> void:
	if _game_over or _player.is_dead():
		return

	_check_slasher_intro()

	if _boss_intro_started or _boss_defeat_started:
		return
	if not is_instance_valid(_boss) or _boss.is_dead():
		return

	var distance_x: float = absf(_player.global_position.x - _boss.global_position.x)
	var distance_y: float = absf(_player.global_position.y - _boss.global_position.y)
	if distance_x <= _boss.detect_range and distance_y <= 140.0:
		_start_boss_intro()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		get_tree().reload_current_scene()


func _on_health_changed(current: int, maximum: int) -> void:
	_update_health_bar(current, maximum)


func _on_player_died() -> void:
	if _game_over:
		return
	_game_over = true
	_player.set_dialogue_locked(false)
	# Al morir se reaparece en el ultimo checkpoint seguro, no en el autoguardado.
	SaveManager.request_checkpoint_respawn()
	await get_tree().create_timer(1.4).timeout
	get_tree().reload_current_scene()


func _on_death_zone_body_entered(body: Node2D) -> void:
	if body is Player and not _player.is_dead():
		_player.velocity = Vector2.ZERO
		_player.global_position = _spawn_point


func _update_health_bar(current: int, maximum: int) -> void:
	_health_bar.max_value = float(maximum)
	_health_bar.value = float(current)


# --- Primer Slasher ----------------------------------------------------------


func _check_slasher_intro() -> void:
	if _slasher_intro_started or not is_instance_valid(_slasher) or _slasher.is_dead():
		return
	var distance_x: float = absf(_player.global_position.x - _slasher.global_position.x)
	var distance_y: float = absf(_player.global_position.y - _slasher.global_position.y)
	if distance_x <= SLASHER_INTRO_RANGE and distance_y <= 140.0:
		_start_slasher_intro()


func _start_slasher_intro() -> void:
	_slasher_intro_started = true
	_set_enemies_dialogue_paused(true)
	_player.set_dialogue_locked(true)
	DialogueManager.dialogue_ended.connect(_on_slasher_intro_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(SLASHER_DIALOGUE, SLASHER_INTRO_CUE)


func _on_slasher_intro_ended(_resource: DialogueResource) -> void:
	_set_enemies_dialogue_paused(false)
	if not _game_over:
		_player.set_dialogue_locked(false)


func _on_slasher_defeated() -> void:
	if _slasher_defeat_started or _game_over:
		return
	_slasher_defeat_started = true
	_set_enemies_dialogue_paused(true)
	_player.set_dialogue_locked(true)
	DialogueManager.dialogue_ended.connect(_on_slasher_defeat_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(SLASHER_DIALOGUE, SLASHER_DEFEAT_CUE)


func _on_slasher_defeat_ended(_resource: DialogueResource) -> void:
	_set_enemies_dialogue_paused(false)
	if not _game_over:
		_player.set_dialogue_locked(false)


# --- Encuentro con Metal Scarf ----------------------------------------------


func _start_boss_intro() -> void:
	_boss_intro_started = true
	_set_enemies_dialogue_paused(true)
	_player.set_dialogue_locked(true)
	_boss_panel.visible = true
	DialogueManager.dialogue_ended.connect(_on_boss_intro_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(BOSS_DIALOGUE, BOSS_INTRO_CUE)


func _on_boss_intro_ended(_resource: DialogueResource) -> void:
	_set_enemies_dialogue_paused(false)
	if _game_over:
		return
	_player.set_dialogue_locked(false)
	_boss.begin_approach()


func _on_boss_rage_impact() -> void:
	if _boss_overload_started or _boss_defeat_started or _game_over:
		return
	_start_boss_overload()


func _start_boss_overload() -> void:
	_boss_overload_started = true
	_boss_overload_active = true
	_set_enemies_dialogue_paused(true)
	_player.set_dialogue_locked(true)
	_focus_camera_on_boss(true)
	DialogueManager.dialogue_ended.connect(_on_boss_overload_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(BOSS_DIALOGUE, BOSS_OVERLOAD_CUE)


func _on_boss_overload_ended(_resource: DialogueResource) -> void:
	_boss_overload_active = false
	_focus_camera_on_boss(false)
	_set_enemies_dialogue_paused(false)
	if _game_over:
		return
	if is_instance_valid(_boss) and not _boss.is_dead():
		if _boss.has_method("enter_phase_2"):
			_boss.call("enter_phase_2")
		_boss_name.text = "METAL SCARF - FASE 2"
		_update_boss_bar(_boss.get_health(), _boss.get_max_health())
	_player.set_dialogue_locked(false)


func _on_boss_phase_two_started() -> void:
	_boss_name.text = "METAL SCARF - FASE 2"
	_boss_panel.visible = true


func _focus_camera_on_boss(focus: bool) -> void:
	if focus:
		_boss_prev_camera = get_viewport().get_camera_2d()
		if is_instance_valid(_boss):
			var cam := _boss.get_node_or_null("Camera2D") as Camera2D
			if cam:
				cam.enabled = true
				cam.make_current()
		return

	if is_instance_valid(_boss):
		var cam := _boss.get_node_or_null("Camera2D") as Camera2D
		if cam:
			cam.enabled = false
	var player_cam := _player.get_node_or_null("Camera2D") as Camera2D
	if player_cam:
		player_cam.enabled = true
		player_cam.make_current()
	elif is_instance_valid(_boss_prev_camera):
		_boss_prev_camera.make_current()
	_boss_prev_camera = null


func _on_player_attack_started(step: int) -> void:
	_attack_damage = COMBO_DAMAGE[clampi(step, 1, COMBO_DAMAGE.size()) - 1]


func _on_player_attack_hit(body: Node2D) -> void:
	if not is_instance_valid(body):
		return
	# Vale para Metal Scarf y para cualquier enemigo (p. ej. Slasher) que
	# exponga take_damage y pertenezca al grupo "enemy".
	if body.is_in_group("enemy") and body.has_method("take_damage"):
		body.call("take_damage", _attack_damage)


func _on_boss_health_changed(current: int, maximum: int) -> void:
	_update_boss_bar(current, maximum)


func _update_boss_bar(current: int, maximum: int) -> void:
	_boss_bar.max_value = float(maximum)
	_boss_bar.value = float(current)


func _on_boss_defeated() -> void:
	if _boss_defeat_started or _game_over:
		return
	_boss_defeat_started = true
	_boss_overload_active = false
	_focus_camera_on_boss(false)
	_set_enemies_dialogue_paused(true)
	_player.set_dialogue_locked(true)
	ColorSystem.unlock_css()
	SaveManager.mark_boss_defeated(BOSS_ID, _player.global_position)
	DialogueManager.dialogue_ended.connect(_on_boss_defeat_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(BOSS_DIALOGUE, BOSS_DEFEAT_CUE)


func _on_boss_defeat_ended(_resource: DialogueResource) -> void:
	_boss_panel.visible = false
	_boss_defeat_ended = true
	_set_enemies_dialogue_paused(false)
	if not _game_over:
		_player.set_dialogue_locked(false)
	# Por si el temblor se dispara justo al cerrar el diálogo del jefe.
	call_deferred("_check_cave_trigger")


# --- Entrada de la cueva -----------------------------------------------------


func _on_cave_trigger_body_entered(body: Node2D) -> void:
	if body is Player:
		_start_cave_dialogue()


func _start_cave_dialogue() -> void:
	if _cave_started or _game_over or not _boss_defeat_ended:
		return
	_cave_started = true
	_set_enemies_dialogue_paused(true)
	_player.set_dialogue_locked(true)
	# Nueva zona: se guarda aqui para reaparecer en la cueva al volver.
	SaveManager.record_cave(_player.global_position)
	DialogueManager.dialogue_ended.connect(_on_cave_dialogue_ended, CONNECT_ONE_SHOT)
	DialogueManager.show_dialogue_balloon(CAVE_DIALOGUE, CAVE_CUE)


func _on_cave_dialogue_ended(_resource: DialogueResource) -> void:
	_set_enemies_dialogue_paused(false)
	if not _game_over:
		_player.set_dialogue_locked(false)


func _check_cave_trigger() -> void:
	if _cave_started or _game_over or not _boss_defeat_ended:
		return
	for body in _cave_trigger.get_overlapping_bodies():
		if body is Player:
			_start_cave_dialogue()
			return


func _set_enemies_dialogue_paused(paused: bool) -> void:
	for node in get_tree().get_nodes_in_group("enemy"):
		if is_instance_valid(node) and node.has_method("set_dialogue_paused"):
			node.call("set_dialogue_paused", paused)
