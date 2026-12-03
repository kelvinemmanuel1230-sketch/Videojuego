class_name MetalScarf
extends Enemy

## IA exclusiva de Metal Scarf: persigue, carga el especial, ataca por fases de
## animación y hace daño por contacto. El diálogo del encuentro lo controla Game.
## Lo común (vida, movimiento, animaciones, muerte) viene de Enemy.

signal phase_two_started
signal rage_impact

const ATTACK_SPEED: float = 260.0
const CONTACT_COOLDOWN: float = 0.8
const CONTACT_DAMAGE: int = 1
const ATTACK_HIT_START_RATIO: float = 0.30
const ATTACK_HIT_END_RATIO: float = 0.80
const ATTACK_HITBOX_X: float = 70.0
const APPROACH_TIME: float = 0.8

const RAGE_TRIGGER_RATIO: float = 0.2
const RAGE_SPEED: float = 420.0
const RAGE_KNOCKBACK: float = 720.0
const RAGE_KNOCKBACK_UP: float = -420.0

const PHASE2_MAX_HEALTH: int = 12
const PHASE2_CHASE_SPEED: float = 95.0
const PHASE2_ATTACK_SPEED: float = 230.0
const PHASE2_ATTACK_COOLDOWN: float = 4.0

const LASER_CHARGE_TIME: float = 3.0
const LASER_FIRE_TIME: float = 7.0
const LASER_RECOVER_TIME: float = 0.35
const LASER_DAMAGE: int = 2
const LASER_TRACK_DEG_PER_SEC: float = 55.0

const ATTACK_ANIMATION: StringName = &"attack"
const SPECIAL_ATTACK_ANIMATION: StringName = &"special_attack"

@onready var _body_shape: CollisionShape2D = $CollisionShape2D
@onready var _contact_hitbox: Area2D = $ContactHitbox
@onready var _attack_hitbox: Area2D = $AttackHitbox
@onready var _attack_shape: CollisionShape2D = $AttackHitbox/CollisionShape2D
@onready var _laser_hitbox: Area2D = $LaserHitbox
@onready var _laser_shape: CollisionShape2D = $LaserHitbox/CollisionShape2D
@onready var _laser_beam: AnimatedSprite2D = $LaserHitbox/Beam

const LASER_SFX := preload("res://sounds/sfx/abilities/laser_beam_sound.mp3")
var _laser_sfx: AudioStreamPlayer2D

var _combat_enabled: bool = false
var _contact_cd: float = 0.0
var _approach_time: float = 0.0
var _attack_time: float = 0.0
var _attack_duration: float = 0.0
var _attack_hit_active: bool = false
var _phase: int = 1
var _rage_active: bool = false
var _rage_done: bool = false
var _laser_active: bool = false
var _laser_angle_deg: float = 90.0

var _laser_hitbox_base_pos: Vector2 = Vector2.ZERO
var _laser_hitbox_base_scale: Vector2 = Vector2.ONE
var _laser_shape_base_pos: Vector2 = Vector2.ZERO
var _laser_beam_base_pos: Vector2 = Vector2.ZERO
var _laser_beam_base_scale: Vector2 = Vector2.ONE


func _ready() -> void:
	super._ready()
	_contact_hitbox.monitoring = true
	_attack_hitbox.monitoring = false
	_attack_shape.disabled = true
	_laser_hitbox_base_pos = _laser_hitbox.position
	_laser_hitbox_base_scale = _laser_hitbox.scale
	_laser_shape_base_pos = _laser_shape.position
	_laser_beam_base_pos = _laser_beam.position
	_laser_beam_base_scale = _laser_beam.scale
	_laser_hitbox.monitoring = false
	_laser_shape.disabled = true
	_laser_beam.visible = false
	_laser_beam.stop()
	_laser_sfx = AudioStreamPlayer2D.new()
	_laser_sfx.bus = &"SFX"
	_laser_sfx.stream = LASER_SFX
	add_child(_laser_sfx)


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

	if _rage_active:
		_do_rage(delta)
		return

	match _state:
		State.IDLE:
			_do_idle(delta)
		State.CHASE:
			_do_chase(delta)
		State.SPECIAL_CHASE:
			_do_special_chase(delta)
		State.WINDUP:
			_do_laser_windup(delta)
		State.ATTACK:
			_do_attack(delta)
		State.LUNGE:
			_do_laser_fire(delta)
		State.RECOVER:
			_do_recover(delta)
		State.DEAD:
			pass


func _after_move(_delta: float) -> void:
	_check_hitboxes()


func _on_pre_damage() -> bool:
	return _rage_active


# --- Persecución y especial -------------------------------------------------


func _do_idle(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1200.0 * delta)
	_set_animation(idle_animation)
	var in_range: bool = _player_in_vertical_range()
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
	_move_toward_player(_current_attack_speed(), delta)
	_set_animation(run_animation)
	if _player_in_vertical_range() and _horizontal_distance() <= attack_range:
		_start_attack()


func _start_attack() -> void:
	if _phase >= 2 and randf() < 0.5:
		_start_laser()
		return
	_start_melee_attack()


func _start_melee_attack() -> void:
	var diff: float = _player.global_position.x - global_position.x
	if not is_zero_approx(diff):
		_set_facing(1 if diff > 0.0 else -1)
	_attack_duration = _get_animation_duration(ATTACK_ANIMATION)
	_attack_time = _attack_duration
	_damage_done = false
	_attack_cd = _current_attack_cooldown()
	_state = State.ATTACK
	_set_animation(ATTACK_ANIMATION)


func _do_attack(delta: float) -> void:
	_attack_time = maxf(_attack_time - delta, 0.0)
	var elapsed: float = _attack_duration - _attack_time
	var ratio: float = clampf(elapsed / maxf(_attack_duration, 0.001), 0.0, 1.0)
	# Se queda en la posición donde ejecutó el ataque para abrir ventana de castigo.
	velocity.x = move_toward(velocity.x, 0.0, 1600.0 * delta)
	if ratio >= ATTACK_HIT_START_RATIO and ratio <= ATTACK_HIT_END_RATIO:
		_set_attack_hitbox(true)
		_attack_hitbox.position = Vector2(ATTACK_HITBOX_X * float(_facing), 6.0)
	else:
		_set_attack_hitbox(false)
	if _attack_time <= 0.0:
		_set_attack_hitbox(false)
		_end_attack()


# --- Rage / Fase 2 -----------------------------------------------------------


func _maybe_trigger_rage() -> void:
	if _phase != 1 or _rage_done or _health <= 0:
		return
	if float(_health) / float(max_health) > RAGE_TRIGGER_RATIO:
		return
	_start_rage()


func _start_rage() -> void:
	_rage_active = true
	_rage_done = true
	_combat_enabled = true
	_state = State.CHASE
	_attack_cd = 999.0
	_set_attack_hitbox(false)
	_set_laser_active(false)
	velocity = Vector2.ZERO
	_set_animation(run_animation)


func _do_rage(delta: float) -> void:
	_move_toward_player(RAGE_SPEED, delta)
	_set_animation(run_animation)
	_check_rage_impact()


func _check_rage_impact() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	for body in _contact_hitbox.get_overlapping_bodies():
		if body is Player and not body.is_dead():
			body.hurt(global_position, 0, RAGE_KNOCKBACK, RAGE_KNOCKBACK_UP)
			_rage_active = false
			_combat_enabled = false
			_state = State.IDLE
			velocity = Vector2.ZERO
			_set_attack_hitbox(false)
			_set_laser_active(false)
			_set_animation(idle_animation)
			rage_impact.emit()
			return


func enter_phase_2() -> void:
	if _phase >= 2 or _dead:
		return
	_phase = 2
	_rage_active = false
	_combat_enabled = true
	_damage_done = false
	_attack_cd = 0.8
	max_health = PHASE2_MAX_HEALTH
	_health = PHASE2_MAX_HEALTH
	chase_speed = PHASE2_CHASE_SPEED
	attack_cooldown = PHASE2_ATTACK_COOLDOWN
	_set_attack_hitbox(false)
	_set_laser_active(false)
	_state = State.IDLE
	velocity = Vector2.ZERO
	_set_animation(idle_animation)
	health_changed.emit(_health, max_health)
	phase_two_started.emit()


func is_phase_two() -> bool:
	return _phase >= 2


func _current_attack_speed() -> float:
	return PHASE2_ATTACK_SPEED if _phase >= 2 else ATTACK_SPEED


func _current_attack_cooldown() -> float:
	return PHASE2_ATTACK_COOLDOWN if _phase >= 2 else attack_cooldown


# --- Laser ------------------------------------------------------------------


func _start_laser() -> void:
	_laser_angle_deg = _get_laser_target_angle()
	_update_laser_facing_from_angle()
	_state = State.WINDUP
	_state_time = LASER_CHARGE_TIME
	_attack_cd = _current_attack_cooldown()
	_damage_done = false
	_set_attack_hitbox(false)
	_set_laser_active(false)
	velocity = Vector2.ZERO
	_set_animation(SPECIAL_ATTACK_ANIMATION)
	_sync_laser_transform()
	_play_laser_sfx()


func _do_laser_windup(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1600.0 * delta)
	_state_time = maxf(_state_time - delta, 0.0)
	_update_laser_aim(delta)
	_set_animation(SPECIAL_ATTACK_ANIMATION)
	if _state_time <= 0.0:
		_state = State.LUNGE
		_state_time = LASER_FIRE_TIME
		_set_laser_active(true)
		_set_animation(SPECIAL_ATTACK_ANIMATION)


func _do_laser_fire(delta: float) -> void:
	velocity.x = move_toward(velocity.x, 0.0, 1600.0 * delta)
	_state_time = maxf(_state_time - delta, 0.0)
	_update_laser_aim(delta)
	_check_laser_hit()
	if _state_time <= 0.0:
		_set_laser_active(false)
		_state = State.RECOVER
		_state_time = LASER_RECOVER_TIME
		_set_animation(idle_animation)
		_stop_laser_sfx()


func _set_laser_active(active: bool) -> void:
	_laser_active = active
	_laser_hitbox.monitoring = active
	_laser_shape.disabled = not active
	_laser_beam.visible = active
	if active:
		_sync_laser_transform()
		_laser_beam.play(&"default")
	else:
		_laser_beam.stop()
		_laser_hitbox.rotation = 0.0
		_laser_hitbox.position = _laser_hitbox_base_pos
		_laser_hitbox.scale = _laser_hitbox_base_scale
		_laser_shape.position = _laser_shape_base_pos
		_laser_beam.position = _laser_beam_base_pos
		_laser_beam.scale = _laser_beam_base_scale


func _get_laser_target_angle() -> float:
	# 0 = arriba, 90 = al frente, 180 = abajo, relativo al facing actual.
	if _player == null or not is_instance_valid(_player):
		return _laser_angle_deg
	var origin := global_position + Vector2(_laser_hitbox_base_pos.x * float(_facing), _laser_hitbox_base_pos.y)
	var to_player := _player.global_position - origin
	var forward_x := to_player.x * float(_facing)
	if forward_x < 0.001:
		forward_x = 0.001
	return clampf(rad_to_deg(atan2(to_player.y, forward_x)) + 90.0, 0.0, 180.0)


func _update_laser_aim(delta: float) -> void:
	_update_laser_facing_from_angle()
	var target := _get_laser_target_angle()
	var max_step := LASER_TRACK_DEG_PER_SEC * delta
	_laser_angle_deg = move_toward(_laser_angle_deg, target, max_step)
	_update_laser_facing_from_angle()
	_sync_laser_transform()


func _update_laser_facing_from_angle() -> void:
	# El jefe solo voltea cuando el rayo cruza la vertical (90°).
	if _player == null or not is_instance_valid(_player):
		return
	var diff: float = _player.global_position.x - global_position.x
	if diff > 0.0 and _facing < 0 and _laser_angle_deg > 90.0:
		_set_facing(1)
		_laser_angle_deg = 180.0 - _laser_angle_deg
	elif diff < 0.0 and _facing > 0 and _laser_angle_deg < 90.0:
		_set_facing(-1)
		_laser_angle_deg = 180.0 - _laser_angle_deg


func _sync_laser_transform() -> void:
	var dir: float = float(_facing)
	_laser_hitbox.position = Vector2(_laser_hitbox_base_pos.x * dir, _laser_hitbox_base_pos.y)
	_laser_hitbox.scale = _laser_hitbox_base_scale
	var rot := _laser_angle_deg - 90.0
	if dir < 0.0:
		rot = 180.0 - rot
	_laser_hitbox.rotation_degrees = rot
	_laser_shape.position = _laser_shape_base_pos
	_laser_beam.position = _laser_beam_base_pos
	_laser_beam.scale = _laser_beam_base_scale


func _check_laser_hit() -> void:
	if not _laser_active or not _laser_hitbox.monitoring:
		return
	for body in _laser_hitbox.get_overlapping_bodies():
		if body is Player and not body.is_invulnerable():
			body.hurt(global_position, LASER_DAMAGE)


func _set_attack_hitbox(active: bool) -> void:
	if active == _attack_hit_active:
		return
	_attack_hit_active = active
	_attack_hitbox.monitoring = active
	_attack_shape.disabled = not active
	if active:
		_attack_hitbox.position = Vector2(ATTACK_HITBOX_X * float(_facing), 6.0)


func _check_hitboxes() -> void:
	if _rage_active:
		_check_rage_impact()
		return

	if _contact_cd <= 0.0 and _state not in [State.ATTACK, State.LUNGE, State.WINDUP]:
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

	_check_laser_hit()


# --- Control del encuentro --------------------------------------------------


func hold_idle() -> void:
	_combat_enabled = false
	_approach_time = 0.0
	_attack_cd = attack_cooldown
	_state = State.IDLE
	_set_attack_hitbox(false)
	_set_laser_active(false)
	_stop_laser_sfx()
	_set_animation(idle_animation)


func begin_approach() -> void:
	_combat_enabled = false
	_approach_time = APPROACH_TIME
	_attack_cd = attack_cooldown
	_state = State.IDLE


func _on_damaged() -> void:
	if _phase == 1 and not _rage_active:
		_maybe_trigger_rage()


func _on_die() -> void:
	_stop_laser_sfx()
	_set_attack_hitbox(false)
	_set_laser_active(false)
	_attack_shape.disabled = true
	_attack_hitbox.monitoring = false
	_contact_hitbox.monitoring = false
	_body_shape.disabled = true


# --- Exclusivo de su muerte -------------------------------------------------




func _play_laser_sfx() -> void:
	if _laser_sfx == null:
		return
	_laser_sfx.stream = LASER_SFX
	_laser_sfx.volume_db = -4.0
	_laser_sfx.play()


func _stop_laser_sfx() -> void:
	if _laser_sfx and _laser_sfx.playing:
		_laser_sfx.stop()
