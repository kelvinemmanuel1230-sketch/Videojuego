class_name Slasher
extends Enemy

## Enemigo con lanza: gira de frente antes de cambiar de dirección, avisa y se
## abalanza. Dos golpes lo abaten; si no se remata en 4 s, se levanta curado.
## Aquí vive solo lo exclusivo del Slasher; lo común viene de Enemy.

const LUNGE_SPEED: float = 340.0
const LUNGE_ACCEL: float = 2400.0
const WINDUP_TIME: float = 0.32
const LUNGE_TIME: float = 0.34
const TURN_TIME: float = 0.18
const TURN_ANIM_SPEED: float = 6.0
const DOWN_TIME: float = 4.0

# La animación de giro es la que muestra al personaje de frente a la pantalla.
const TURN_ANIMATION: StringName = &"turn"

@onready var _spear_hitbox: Area2D = $SpearHitbox
@onready var _spear_shape: CollisionShape2D = $SpearHitbox/CollisionShape2D

const WALK_SFX := preload("res://sounds/sfx/character/walk_1.mp3")
var _walk_sfx: AudioStreamPlayer2D
var _walk_cd: float = 0.0

var _pending_facing: int = -1
var _sprite_base_x: float = 0.0
var _spear_base_x: float = 0.0


func _ready() -> void:
	super._ready()
	# Se toman de la escena para no duplicar los valores que ajustes en el editor.
	_sprite_base_x = _sprite.position.x
	_spear_base_x = _spear_shape.position.x
	_set_spear(false)
	_set_facing(_facing)
	_walk_sfx = AudioStreamPlayer2D.new()
	_walk_sfx.bus = &"SFX"
	_walk_sfx.stream = WALK_SFX
	_walk_sfx.max_distance = 1200.0
	_walk_sfx.attenuation = 1.0
	add_child(_walk_sfx)


func _update_state(delta: float) -> void:
	match _state:
		State.TURN:
			_do_turn(delta)
		State.WINDUP:
			_do_windup(delta)
		State.LUNGE:
			_do_lunge(delta)
		State.DOWN:
			_do_down(delta)
		_:
			super._update_state(delta)


func _can_restore_tint() -> bool:
	return _state != State.DOWN and _state != State.WINDUP


func _after_move(_delta: float) -> void:
	if _state == State.LUNGE and not _damage_done:
		_check_spear_hits()


# --- Persecución, giro y embestida -----------------------------------------


func _do_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
	_set_animation(idle_animation)
	if _can_see_player():
		_begin_chase()


func _do_chase(delta: float) -> void:
	var desired: int = _desired_facing()
	if desired != _facing:
		_start_turn(desired)
		return
	_move_toward_player(chase_speed, delta)
	_set_animation(run_animation)
	_update_walk_sfx(delta)
	if _attack_cd <= 0.0 and _player_in_vertical_range() and _horizontal_distance() <= attack_range:
		_start_windup()


func _start_attack() -> void:
	_start_windup()


func _begin_chase() -> void:
	var desired: int = _desired_facing()
	if desired != _facing:
		_start_turn(desired)
	else:
		_state = State.CHASE


func _start_turn(desired: int) -> void:
	_pending_facing = desired
	_state = State.TURN
	_state_time = TURN_TIME
	velocity.x = 0.0
	_sprite.speed_scale = TURN_ANIM_SPEED
	_set_animation(TURN_ANIMATION)


func _do_turn(delta: float) -> void:
	velocity.x = 0.0
	_state_time = maxf(_state_time - delta, 0.0)
	if _state_time <= 0.0:
		_sprite.speed_scale = 1.0
		_set_facing(_pending_facing)
		_state = State.CHASE


func _start_windup() -> void:
	_state = State.WINDUP
	_state_time = WINDUP_TIME
	_sprite.speed_scale = 1.0
	_sprite.modulate = Color(1.0, 0.55, 0.55, 1.0)
	_set_animation(idle_animation)


func _do_windup(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 2000.0 * delta)
	_state_time = maxf(_state_time - delta, 0.0)
	if _state_time <= 0.0:
		_start_lunge()


func _start_lunge() -> void:
	_state = State.LUNGE
	_state_time = LUNGE_TIME
	_attack_cd = attack_cooldown
	_damage_done = false
	_sprite.modulate = Color.WHITE
	velocity.x = float(_facing) * LUNGE_SPEED
	_set_animation(run_animation)
	_set_spear(true)


func _do_lunge(delta: float) -> void:
	_state_time = maxf(_state_time - delta, 0.0)
	velocity.x = move_toward(velocity.x, float(_facing) * LUNGE_SPEED, LUNGE_ACCEL * delta)
	if _state_time <= 0.0:
		_set_spear(false)
		_end_attack()


# --- Lanza ------------------------------------------------------------------


func _check_spear_hits() -> void:
	# monitoring se activa diferido; hasta el siguiente frame no hay consultas.
	if not _spear_hitbox.monitoring:
		return
	for body in _spear_hitbox.get_overlapping_bodies():
		if body is Player:
			body.hurt(global_position, attack_damage)
			_damage_done = true
			_set_spear(false)
			break


##Detector puro (capa 0) y excepción de colisión para atravesar al jugador.
func _set_spear(active: bool) -> void:
	# Puede llamarse desde body_entered (flushing de consultas físicas).
	_spear_hitbox.set_deferred("monitoring", active)
	_spear_shape.set_deferred("disabled", not active)
	if _player == null or not is_instance_valid(_player):
		return
	if active:
		call_deferred("add_collision_exception_with", _player)
	else:
		call_deferred("remove_collision_exception_with", _player)


func _set_facing(value: int) -> void:
	super._set_facing(value)
	_sprite.position.x = _sprite_base_x * float(_facing)
	_spear_shape.position.x = _spear_base_x * float(_facing)


# --- Caída y remate ---------------------------------------------------------


func _on_pre_damage() -> bool:
	if _state == State.DOWN:
		_die()
		return true
	return false


func _on_damaged() -> void:
	if _health > 0:
		_enter_down()


func _enter_down() -> void:
	_state = State.DOWN
	_state_time = DOWN_TIME
	_attack_cd = 1.0
	_set_spear(false)
	_sprite.speed_scale = 1.0
	_sprite.modulate = Color(0.6, 0.6, 0.7, 1.0)
	_set_animation(idle_animation)


## Si no se remata mientras está caído, se levanta con la vida restaurada.
func _do_down(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
	_state_time = maxf(_state_time - delta, 0.0)
	if _state_time <= 0.0:
		_health = max_health
		health_changed.emit(_health, max_health)
		_sprite.modulate = Color.WHITE
		_state = State.CHASE if _can_see_player() else State.IDLE


func _on_die() -> void:
	_set_spear(false)


func _update_walk_sfx(delta: float) -> void:
	_walk_cd = maxf(_walk_cd - delta, 0.0)
	if is_on_floor() == false or absf(velocity.x) < 20.0 or _walk_cd > 0.0:
		return
	_walk_cd = 0.32
	if _walk_sfx:
		_walk_sfx.stream = WALK_SFX
		_walk_sfx.volume_db = -6.0
		_walk_sfx.play()
