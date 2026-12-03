class_name Enemy
extends CharacterBody2D

## Lógica básica compartida por todos los enemigos: vida, daño, orientación,
## percepción del jugador y un esqueleto de estados. Cada enemigo pone en su
## propio script solamente su comportamiento exclusivo.

signal health_changed(current: int, maximum: int)
signal defeated

@export var max_health: int = 2
@export var chase_speed: float = 100.0
@export var detect_range: float = 300.0
@export var attack_range: float = 120.0
@export var vertical_tolerance: float = 70.0
@export var attack_cooldown: float = 1.5
@export var attack_duration: float = 0.5
@export var recover_time: float = 0.45
@export var attack_damage: int = 1
@export var knockback: float = 5.0
@export var flash_time: float = 0.12
@export var death_fade_time: float = 0.6
@export var idle_animation: StringName = &"idle"
@export var run_animation: StringName = &"run"
@export var gravity: float = 0.0
@export var max_fall_speed: float = 900.0

# Vocabulario de estados compartido; cada enemigo usa solo los que necesita.
enum State { IDLE, TURN, CHASE, SPECIAL_CHASE, WINDUP, ATTACK, LUNGE, RECOVER, DOWN, DEAD }

@onready var _sprite: AnimatedSprite2D = $AnimatedSprite2D

var _health: int = 0
var _dead: bool = false
var _state: State = State.IDLE
var _player: Player

var _facing: int = -1
var _attack_cd: float = 0.0
var _state_time: float = 0.0
var _flash_time: float = 0.0
var _damage_done: bool = false
var _dialogue_paused: bool = false


func _ready() -> void:
	_player = get_tree().get_first_node_in_group("player") as Player
	_health = maxi(max_health, 1)
	_set_animation(idle_animation)


func _physics_process(delta: float) -> void:
	if _dead or _player == null:
		return
	if _dialogue_paused:
		velocity = Vector2.ZERO
		_sprite.speed_scale = 1.0
		_set_animation(idle_animation)
		move_and_slide()
		return
	_tick_timers(delta)
	_apply_gravity(delta)
	_update_state(delta)
	move_and_slide()
	_after_move(delta)


func set_dialogue_paused(paused: bool) -> void:
	_dialogue_paused = paused
	if paused:
		velocity = Vector2.ZERO
		_set_animation(idle_animation)


# --- Bucle base --------------------------------------------------------------


func _tick_timers(delta: float) -> void:
	if _can_tick_attack_cd():
		_attack_cd = maxf(_attack_cd - delta, 0.0)
	if _flash_time > 0.0:
		_flash_time = maxf(_flash_time - delta, 0.0)
		if _flash_time <= 0.0 and _can_restore_tint():
			_sprite.modulate = Color.WHITE
	_tick_extra_timers(delta)


func _can_tick_attack_cd() -> bool:
	return _state == State.IDLE or _state == State.TURN or _state == State.CHASE or _state == State.RECOVER


func _can_restore_tint() -> bool:
	return true


func _tick_extra_timers(_delta: float) -> void:
	pass


func _apply_gravity(delta: float) -> void:
	if gravity <= 0.0:
		return
	var g: float = gravity if velocity.y > 0.0 else gravity * 0.8
	velocity.y = minf(velocity.y + g * delta, max_fall_speed)


func _update_state(delta: float) -> void:
	match _state:
		State.IDLE:
			_do_idle(delta)
		State.CHASE:
			_do_chase(delta)
		State.ATTACK:
			_do_attack(delta)
		State.RECOVER:
			_do_recover(delta)
		State.DEAD:
			pass


func _after_move(_delta: float) -> void:
	pass


# --- Estados por defecto ----------------------------------------------------


func _do_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
	_set_animation(idle_animation)
	if _can_see_player():
		_start_chase()


func _do_chase(delta: float) -> void:
	_move_toward_player(chase_speed, delta)
	_set_animation(run_animation)
	if _attack_cd <= 0.0 and _player_in_vertical_range() and _horizontal_distance() <= attack_range:
		_start_attack()


func _do_attack(delta: float) -> void:
	_state_time = maxf(_state_time - delta, 0.0)
	_move_toward_player(chase_speed, delta)
	_set_animation(run_animation)
	if _state_time <= 0.0:
		_end_attack()


func _do_recover(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1600.0 * delta)
	_set_animation(idle_animation)
	_state_time = maxf(_state_time - delta, 0.0)
	if _state_time <= 0.0:
		_state = State.CHASE if _can_see_player() else State.IDLE


func _start_chase() -> void:
	_state = State.CHASE


func _start_attack() -> void:
	_state = State.ATTACK
	_state_time = attack_duration
	_attack_cd = attack_cooldown
	_damage_done = false
	_set_animation(run_animation)


func _end_attack() -> void:
	_state = State.RECOVER
	_state_time = recover_time
	_set_animation(idle_animation)


# --- Utilidades compartidas -------------------------------------------------


func _move_toward_player(speed: float, delta: float) -> void:
	var diff: float = _player.global_position.x - global_position.x
	if is_zero_approx(diff):
		return
	_set_facing(1 if diff > 0.0 else -1)
	velocity.x = move_toward(velocity.x, float(_facing) * speed, 1600.0 * delta)


func _can_see_player() -> bool:
	return _horizontal_distance() <= detect_range and _player_in_vertical_range()


func _horizontal_distance() -> float:
	if _player == null:
		return INF
	return absf(global_position.x - _player.global_position.x)


func _player_in_vertical_range() -> bool:
	if _player == null:
		return false
	return absf(global_position.y - _player.global_position.y) <= vertical_tolerance


func _desired_facing() -> int:
	var diff: float = _player.global_position.x - global_position.x
	if is_zero_approx(diff):
		return _facing
	return 1 if diff > 0.0 else -1


func _set_facing(value: int) -> void:
	_facing = value
	_sprite.flip_h = _facing < 0


func _set_animation(animation: StringName) -> void:
	if not _sprite.sprite_frames or not _sprite.sprite_frames.has_animation(animation):
		return
	if _sprite.animation == animation and _sprite.is_playing():
		return
	_sprite.play(animation)


func _get_animation_duration(animation: StringName) -> float:
	if not _sprite.sprite_frames or not _sprite.sprite_frames.has_animation(animation):
		return 1.0
	var frame_count: int = _sprite.sprite_frames.get_frame_count(animation)
	var fps: float = maxf(_sprite.sprite_frames.get_animation_speed(animation), 0.001)
	var duration: float = 0.0
	for i in frame_count:
		duration += _sprite.sprite_frames.get_frame_duration(animation, i) / fps
	return maxf(duration, 0.05)


# --- Vida y muerte ----------------------------------------------------------


func take_damage(amount: int) -> void:
	if _dead or _on_pre_damage():
		return
	_health = maxi(_health - maxi(amount, 0), 0)
	health_changed.emit(_health, max_health)
	_flash_time = flash_time
	_sprite.modulate = Color(1.0, 0.45, 0.45, 1.0)
	global_position.x += float(-_facing) * knockback
	_on_damaged()
	if _health <= 0:
		_die()


## true = el golpe ya fue gestionado por el enemigo; la base no continúa.
func _on_pre_damage() -> bool:
	return false


func _on_damaged() -> void:
	pass


func _on_die() -> void:
	pass


func _die() -> void:
	if _dead:
		return
	_dead = true
	_state = State.DEAD
	_on_die()
	set_physics_process(false)
	defeated.emit()
	var tween: Tween = create_tween()
	tween.tween_property(_sprite, "modulate:a", 0.0, death_fade_time)
	tween.finished.connect(queue_free)


func get_health() -> int:
	return _health


func get_max_health() -> int:
	return max_health


func is_dead() -> bool:
	return _dead
