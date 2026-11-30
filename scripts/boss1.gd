class_name MetalScarf
extends Enemy

## IA exclusiva de Metal Scarf: persigue, carga el especial, ataca por fases de
## animación y hace daño por contacto. El diálogo del encuentro lo controla Game.
## Lo común (vida, movimiento, animaciones, muerte) viene de Enemy.

const ATTACK_SPEED: float = 260.0
const CONTACT_COOLDOWN: float = 0.8
const CONTACT_DAMAGE: int = 1
const ATTACK_HIT_START_RATIO: float = 0.30
const ATTACK_HIT_END_RATIO: float = 0.80
const ATTACK_HITBOX_X: float = 70.0
const APPROACH_TIME: float = 0.8

const ATTACK_ANIMATION: StringName = &"attack"

@onready var _body_shape: CollisionShape2D = $CollisionShape2D
@onready var _contact_hitbox: Area2D = $ContactHitbox
@onready var _attack_hitbox: Area2D = $AttackHitbox
@onready var _attack_shape: CollisionShape2D = $AttackHitbox/CollisionShape2D

var _combat_enabled: bool = false
var _contact_cd: float = 0.0
var _approach_time: float = 0.0
var _attack_time: float = 0.0
var _attack_duration: float = 0.0
var _attack_hit_active: bool = false


func _ready() -> void:
	super._ready()
	_contact_hitbox.monitoring = true
	_attack_hitbox.monitoring = false
	_attack_shape.disabled = true


func _tick_extra_timers(delta: float) -> void:
	_contact_cd = maxf(_contact_cd - delta, 0.0)


func _update_state(delta: float) -> void:
	if not _combat_enabled:
		if _approach_time > 0.0:
			_approach_time -= delta
			_move_toward_player(chase_speed, delta)
			_set_animation(run_animation)
			if _approach_time <= 0.0:
				_combat_enabled = true
				_state = State.IDLE
		else:
			velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
			_set_animation(idle_animation)
		return

	match _state:
		State.IDLE:
			_do_idle(delta)
		State.CHASE:
			_do_chase(delta)
		State.SPECIAL_CHASE:
			_do_special_chase(delta)
		State.ATTACK:
			_do_attack(delta)
		State.RECOVER:
			_do_recover(delta)
		State.DEAD:
			pass


func _after_move(_delta: float) -> void:
	_check_hitboxes()


# --- Persecución y especial -------------------------------------------------


func _do_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
	_set_animation(idle_animation)
	var in_range: bool = _player_in_vertical_range()
	# El especial no depende de la distancia: al vencer el cooldown el jefe
	# corre hacia el jugador hasta poder ejecutarlo.
	if _attack_cd <= 0.0 and in_range:
		_state = State.SPECIAL_CHASE
	elif in_range and _horizontal_distance() <= detect_range:
		_state = State.CHASE


func _do_chase(delta: float) -> void:
	_move_toward_player(chase_speed, delta)
	_set_animation(run_animation)
	if _attack_cd <= 0.0 and _player_in_vertical_range():
		_state = State.SPECIAL_CHASE


func _do_special_chase(delta: float) -> void:
	_move_toward_player(ATTACK_SPEED, delta)
	_set_animation(run_animation)
	if _player_in_vertical_range() and _horizontal_distance() <= attack_range:
		_start_attack()


func _start_attack() -> void:
	var diff: float = _player.global_position.x - global_position.x
	if not is_zero_approx(diff):
		_set_facing(1 if diff > 0.0 else -1)
	_attack_duration = _get_animation_duration(ATTACK_ANIMATION)
	_attack_time = _attack_duration
	_damage_done = false
	_attack_cd = attack_cooldown
	_state = State.ATTACK
	_set_animation(ATTACK_ANIMATION)


func _do_attack(delta: float) -> void:
	_attack_time = maxf(_attack_time - delta, 0.0)
	var elapsed: float = _attack_duration - _attack_time
	var ratio: float = clampf(elapsed / maxf(_attack_duration, 0.001), 0.0, 1.0)
	if ratio >= ATTACK_HIT_START_RATIO and ratio <= ATTACK_HIT_END_RATIO:
		_move_toward_player(ATTACK_SPEED, delta)
		_set_attack_hitbox(true)
		_attack_hitbox.position = Vector2(ATTACK_HITBOX_X * float(_facing), 6.0)
	else:
		velocity.x = move_toward(velocity.x, 0.0, 1600.0 * delta)
		_set_attack_hitbox(false)
	if _attack_time <= 0.0:
		_set_attack_hitbox(false)
		_end_attack()


func _set_attack_hitbox(active: bool) -> void:
	if active == _attack_hit_active:
		return
	_attack_hit_active = active
	_attack_hitbox.monitoring = active
	_attack_shape.disabled = not active
	if active:
		_attack_hitbox.position = Vector2(ATTACK_HITBOX_X * float(_facing), 6.0)


func _check_hitboxes() -> void:
	if _contact_cd <= 0.0 and _state != State.ATTACK:
		for body in _contact_hitbox.get_overlapping_bodies():
			if body is Player:
				body.hurt(global_position, CONTACT_DAMAGE)
				_contact_cd = CONTACT_COOLDOWN
				break

	if _attack_hit_active and not _damage_done:
		for body in _attack_hitbox.get_overlapping_bodies():
			if body is Player:
				body.hurt(global_position, attack_damage)
				_damage_done = true
				break


# --- Control del encuentro --------------------------------------------------


func hold_idle() -> void:
	_combat_enabled = false
	_approach_time = 0.0
	_attack_cd = attack_cooldown
	_state = State.IDLE
	_set_attack_hitbox(false)
	_set_animation(idle_animation)


func begin_approach() -> void:
	_combat_enabled = false
	_approach_time = APPROACH_TIME
	_attack_cd = attack_cooldown
	_state = State.IDLE


# --- Exclusivo de su muerte -------------------------------------------------


func _on_die() -> void:
	_attack_shape.disabled = true
	_attack_hitbox.monitoring = false
	_contact_hitbox.monitoring = false
	_body_shape.disabled = true
