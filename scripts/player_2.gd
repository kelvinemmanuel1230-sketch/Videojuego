class_name Player2
extends Player

## Segunda jugadora: ataca en horizontal, arriba y abajo según la dirección
## que mira o las teclas de dirección. No tiene combo: cada clic/G es un
## ataque. Conserva su velocidad al atacar y su dash atraviesa enemigos con
## invulnerabilidad y cooldown. La animación special_dash queda reservada para
## un futuro dash cargado.
##
## Hereda de Player la vida, el daño, la muerte, el bloqueo por diálogo, las
## señales y la cámara. Aquí solo vive lo que la diferencia del jugador 1.

enum AttackDir { HORIZONTAL, UP, DOWN }

const P2_MAX_SPEED: float = 300.0
const P2_ATTACK_SPEED_SCALE: float = 1.5
const P2_ATTACK_HIT_START_RATIO: float = 0.25
const P2_ATTACK_HIT_END_RATIO: float = 0.70

const P2_HITBOX_HORIZONTAL: Vector2 = Vector2(56.0, 70.0)
const P2_HITBOX_UP: Vector2 = Vector2(56.0, 46.0)
const P2_HITBOX_DOWN: Vector2 = Vector2(56.0, 40.0)
const P2_HITBOX_HORIZONTAL_X: float = 42.0
const P2_HITBOX_UP_Y: float = -58.0
const P2_HITBOX_DOWN_Y: float = 50.0
const P2_DIVE_SPEED: float = 900.0

const P2_DASH_SPEED: float = 720.0
const P2_DASH_DURATION: float = 0.42
const P2_DASH_COOLDOWN: float = 1.2
const P2_DASH_INVULN_TIME: float = 0.55

const P2_HALF_HEIGHT: float = 30.0

const WALK_ANIMATION: StringName = &"walk"
const NORMAL_DASH_ANIMATION: StringName = &"dash"
# Reservada para un futuro dash cargado.
const SPECIAL_DASH_ANIMATION: StringName = &"special_dash"
const HIT_ANIMATION: StringName = &"hit"
const DEATH_ANIMATION: StringName = &"death"
const HORIZONTAL_ATTACK_ANIMATION: StringName = &"attack1"
const UP_ATTACK_GROUND_ANIMATION: StringName = &"idle_up_attack"
const UP_ATTACK_AIR_ANIMATION: StringName = &"jump_up_attack"
const DOWN_ATTACK_ANIMATION: StringName = &"jump_down_attack"

var _p2_attack_dir: AttackDir = AttackDir.HORIZONTAL


func _ready() -> void:
	super._ready()
	_sprite.speed_scale = 1.0
	_set_animation(IDLE_ANIMATION)


# --- Ataques ---------------------------------------------------------------


func _try_attack() -> void:
	if not Input.is_action_just_pressed("attack"):
		return
	if _attack_time > 0.0:
		return
	_start_directional_attack(_direction_from_input())


func _direction_from_input() -> AttackDir:
	if Input.is_action_pressed("move_up"):
		return AttackDir.UP
	if Input.is_action_pressed("move_down") and not is_on_floor():
		return AttackDir.DOWN
	return AttackDir.HORIZONTAL


func _start_directional_attack(direction: AttackDir) -> void:
	_p2_attack_dir = direction

	var move_dir: float = Input.get_axis("move_left", "move_right")
	if direction == AttackDir.HORIZONTAL and not is_zero_approx(move_dir):
		_facing = int(signf(move_dir))

	var animation: StringName = _current_attack_animation()
	_attack_duration = _get_animation_duration(animation) / P2_ATTACK_SPEED_SCALE
	_attack_time = _attack_duration
	_attack_step = 1
	_attack_queued = false
	_attack_combo_window = 0.0
	_attack_hit_bodies.clear()
	_buffer = 0.0

	_set_attack_hitbox(false)
	_sprite.speed_scale = P2_ATTACK_SPEED_SCALE
	_sprite.rotation = 0.0
	_sprite.position.y = 0.0
	_set_animation(animation)

	if direction == AttackDir.DOWN and not is_on_floor():
		velocity.y = maxf(velocity.y, P2_DIVE_SPEED)

	attack_started.emit(1)


func _current_attack_animation() -> StringName:
	match _p2_attack_dir:
		AttackDir.UP:
			return (
				UP_ATTACK_AIR_ANIMATION
				if not is_on_floor()
				else UP_ATTACK_GROUND_ANIMATION
			)
		AttackDir.DOWN:
			return DOWN_ATTACK_ANIMATION
		_:
			return HORIZONTAL_ATTACK_ANIMATION


func _advance_attack(delta: float) -> void:
	if _attack_time <= 0.0:
		return
	_attack_time = maxf(_attack_time - delta, 0.0)
	_update_attack_hitbox()
	if _attack_time > 0.0:
		return
	_set_attack_hitbox(false)
	_sprite.speed_scale = 1.0
	_attack_step = 0


func _update_attack_hitbox() -> void:
	var elapsed: float = _attack_duration - _attack_time
	var ratio: float = clampf(elapsed / maxf(_attack_duration, 0.001), 0.0, 1.0)
	var active: bool = (
		ratio >= P2_ATTACK_HIT_START_RATIO
		and ratio <= P2_ATTACK_HIT_END_RATIO
	)
	_set_attack_hitbox(active)


func _set_attack_hitbox(active: bool) -> void:
	if active == _attack_hit_active:
		if active:
			_apply_hitbox_shape()
		return
	_attack_hit_active = active
	_attack_hitbox.monitoring = active
	_attack_shape.disabled = not active
	if active:
		_apply_hitbox_shape()
		_attack_hit_bodies.clear()
		_check_attack_overlaps()


func _apply_hitbox_shape() -> void:
	var shape: RectangleShape2D = _attack_shape.shape as RectangleShape2D
	if shape == null:
		return
	match _p2_attack_dir:
		AttackDir.UP:
			_attack_hitbox.position = Vector2(0.0, P2_HITBOX_UP_Y)
			shape.size = P2_HITBOX_UP
		AttackDir.DOWN:
			_attack_hitbox.position = Vector2(0.0, P2_HITBOX_DOWN_Y)
			shape.size = P2_HITBOX_DOWN
		_:
			_attack_hitbox.position = Vector2(
				P2_HITBOX_HORIZONTAL_X * float(_facing), ATTACK_HITBOX_Y
			)
			shape.size = P2_HITBOX_HORIZONTAL


## Mantiene el movimiento normal mientras ataca; si es un ataque descendente
## en el aire, conserva el impulso hacia el suelo.
func _apply_attack_movement(dir: float, delta: float) -> void:
	if _p2_attack_dir == AttackDir.DOWN and not is_on_floor():
		velocity.y = maxf(velocity.y, P2_DIVE_SPEED)
	_apply_horizontal(dir, is_on_floor(), delta)


func _apply_horizontal(dir: float, on_floor: bool, delta: float) -> void:
	var accel: float = GROUND_ACCEL if on_floor else AIR_ACCEL
	var friction: float = GROUND_FRICTION if on_floor else AIR_FRICTION
	if not is_zero_approx(dir):
		velocity.x = move_toward(velocity.x, dir * P2_MAX_SPEED, accel * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)


# --- Dash especial ---------------------------------------------------------


func _try_dash(dir: float, on_floor: bool) -> void:
	if not Input.is_action_just_pressed("spin") or _dash_cd > 0.0:
		return
	if not is_zero_approx(dir):
		_facing = int(signf(dir))
	_cancel_attack()
	_dash_time = P2_DASH_DURATION
	_dash_cd = P2_DASH_COOLDOWN
	_dash_invuln_time = maxf(P2_DASH_INVULN_TIME, P2_DASH_DURATION)
	velocity.x = float(_facing) * P2_DASH_SPEED
	if not on_floor:
		velocity.y = maxf(velocity.y, 0.0)
	_invuln_dash_active = true
	collision_mask = COLLISION_MASK_NO_ENEMIES
	dash_started.emit(true)


func _apply_dash(delta: float) -> void:
	velocity.x = float(_facing) * P2_DASH_SPEED
	if not is_on_floor():
		velocity.y = move_toward(velocity.y, 0.0, 1400.0 * delta)


# --- Daño y muerte ---------------------------------------------------------


func _play_hit_animation() -> void:
	_hit_anim_time = _get_animation_duration(HIT_ANIMATION)
	_sprite.speed_scale = 1.0
	_sprite.rotation = 0.0
	_sprite.position.y = 0.0
	if _sprite.sprite_frames and _sprite.sprite_frames.has_animation(HIT_ANIMATION):
		_sprite.play(HIT_ANIMATION)


func die() -> void:
	if _dead:
		return
	_dead = true
	velocity = Vector2.ZERO
	_cancel_attack()
	_dash_time = 0.0
	_invuln_dash_active = false
	collision_mask = COLLISION_MASK_NORMAL
	set_physics_process(false)
	died.emit()

	_sprite.speed_scale = 1.0
	if _sprite.sprite_frames and _sprite.sprite_frames.has_animation(DEATH_ANIMATION):
		_sprite.play(DEATH_ANIMATION)
		var death_duration: float = _get_animation_duration(DEATH_ANIMATION)
		var tween: Tween = create_tween()
		tween.tween_interval(death_duration)
		tween.tween_property(_sprite, "modulate:a", 0.0, 0.45)
	else:
		var tween: Tween = create_tween().set_parallel(true)
		tween.tween_property(_sprite, "rotation", 1.6, 0.35)
		tween.tween_property(_sprite, "modulate:a", 0.25, 0.7)


# --- Visuales --------------------------------------------------------------


func _update_visuals(now_floor: bool, _delta: float) -> void:
	_sprite.flip_h = _facing < 0

	if _dash_time > 0.0:
		_set_animation(NORMAL_DASH_ANIMATION)
		return

	if _hit_anim_time > 0.0:
		return

	if _attack_time > 0.0:
		_set_animation(_current_attack_animation())
		return

	_sprite.rotation = 0.0
	_sprite.position.y = 0.0

	if not now_floor:
		if velocity.y < 0.0:
			_set_animation(JUMP_ANIMATION)
		else:
			_set_animation(FALL_ANIMATION)
		return

	var speed: float = absf(velocity.x)
	if speed > 25.0:
		_idle_time = 0.0
		_sprite.speed_scale = clampf(speed / P2_MAX_SPEED, 0.55, 1.7)
		_set_animation(WALK_ANIMATION)
	else:
		_sprite.speed_scale = 1.0
		_set_animation(IDLE_ANIMATION)


func get_half_height() -> float:
	return P2_HALF_HEIGHT
