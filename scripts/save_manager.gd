extends Node

## Guarda el progreso de las 3 partidas en archivos separados dentro de
## user://saves. El progreso es por partida: color/CSS, jefes derrotados,
## checkpoint y ultima posicion segura. Los enemigos basicos (Slashers) no se
## guardan: siempre reaparecen al cargar la zona.

signal slot_changed
signal saved

const SAVE_DIR: String = "user://saves"
const SECTION: StringName = &"slot"
const SLOT_COUNT: int = 3
const SAVE_VERSION: int = 1

## 0 significa que no hay ninguna partida cargada (por ejemplo, en el menu).
var active_slot: int = 0

var _data: Dictionary = {}
var _active_started_ms: int = 0
var _respawn_at_checkpoint: bool = false


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(SAVE_DIR))


# --- Consultas ---------------------------------------------------------------


func has_active_game() -> bool:
	return active_slot > 0 and not _data.is_empty()


func get_slot_summary(slot: int) -> Dictionary:
	return _read_slot(slot)


func get_checkpoint() -> String:
	return String(_data.get("checkpoint", "inicio"))


func is_boss_defeated(boss_id: String) -> bool:
	var bosses: PackedStringArray = _data.get("bosses_defeated", PackedStringArray())
	return bosses.has(boss_id)


func is_cave_seen() -> bool:
	return bool(_data.get("cave_seen", false))


func get_css_available() -> bool:
	return bool(_data.get("css_available", false))


func get_has_color() -> bool:
	return bool(_data.get("has_color", false))


## Posicion donde debe aparecer el jugador al cargar la partida. Si se acaba de
## morir, se usa el checkpoint seguro en vez del autoguardado.
func get_spawn_position() -> Vector2:
	if not has_active_game():
		return Vector2.ZERO
	if _respawn_at_checkpoint:
		_respawn_at_checkpoint = false
		return _get_checkpoint_position()
	if bool(_data.get("has_saved_position", false)):
		return _to_vector2(_data.get("saved_position", Vector2.ZERO))
	return _get_checkpoint_position()


func _get_checkpoint_position() -> Vector2:
	return _to_vector2(_data.get("checkpoint_position", Vector2.ZERO))


# --- Ciclo de partida --------------------------------------------------------


func start_new_game(slot: int) -> void:
	if not _is_valid_slot(slot):
		return
	_data = _default_data()
	_data.used = true
	_data.created_at = Time.get_unix_time_from_system()
	_data.last_played = _data.created_at
	_data.checkpoint = "inicio"
	active_slot = slot
	_active_started_ms = Time.get_ticks_msec()
	_respawn_at_checkpoint = false
	_flush()
	slot_changed.emit()


func load_slot(slot: int) -> bool:
	if not _is_valid_slot(slot):
		return false
	var data := _read_slot(slot)
	if not bool(data.used):
		return false
	_data = data
	active_slot = slot
	_active_started_ms = Time.get_ticks_msec()
	_respawn_at_checkpoint = false
	slot_changed.emit()
	return true


## Guarda la partida activa. Lo llaman los eventos clave y el autoguardado.
func save_active() -> void:
	if not has_active_game():
		return
	_accrue_play_time()
	_data.last_played = Time.get_unix_time_from_system()
	_flush()


## Guarda y deja de considerar la partida como activa (al volver al menu).
func leave_active_game() -> void:
	save_active()
	active_slot = 0
	_data = {}
	_active_started_ms = 0
	_respawn_at_checkpoint = false
	slot_changed.emit()


func reset_slot(slot: int) -> void:
	if not _is_valid_slot(slot):
		return
	var path := _slot_path(slot)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var tmp := path + ".tmp"
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	if active_slot == slot:
		active_slot = 0
		_data = {}
		_active_started_ms = 0
		_respawn_at_checkpoint = false
	slot_changed.emit()


func request_checkpoint_respawn() -> void:
	_respawn_at_checkpoint = true


# --- Eventos de progreso -----------------------------------------------------


## Guarda un checkpoint seguro y la posicion donde reaparecer.
func set_checkpoint(checkpoint: String, position: Vector2) -> void:
	if not has_active_game():
		return
	_data.checkpoint = checkpoint
	_data.checkpoint_position = position
	_data.saved_position = position
	_data.has_saved_position = position != Vector2.ZERO
	save_active()


## Los enemigos basicos reaparecen; solo los jefes quedan marcados.
func mark_boss_defeated(boss_id: String, position: Vector2) -> void:
	if not has_active_game():
		return
	var bosses: PackedStringArray = _data.get("bosses_defeated", PackedStringArray())
	if not bosses.has(boss_id):
		bosses.append(boss_id)
	_data.bosses_defeated = bosses
	set_checkpoint("tras_jefe", position)


func record_cave(position: Vector2) -> void:
	if not has_active_game():
		return
	_data.cave_seen = true
	set_checkpoint("cueva", position)


## Posicion del autoguardado temporal, sin mover el checkpoint de respawn.
func set_saved_position(position: Vector2) -> void:
	if not has_active_game():
		return
	_data.saved_position = position
	_data.has_saved_position = position != Vector2.ZERO


func set_color_state(css_available: bool, has_color: bool) -> void:
	if not has_active_game():
		return
	_data.css_available = css_available or has_color
	_data.has_color = has_color


# --- Interno -----------------------------------------------------------------


func _is_valid_slot(slot: int) -> bool:
	return slot >= 1 and slot <= SLOT_COUNT


func _slot_path(slot: int) -> String:
	return "%s/slot_%d.cfg" % [SAVE_DIR, slot]


func _default_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"used": false,
		"created_at": 0,
		"last_played": 0,
		"play_time": 0.0,
		"checkpoint": "inicio",
		"checkpoint_position": Vector2.ZERO,
		"saved_position": Vector2.ZERO,
		"has_saved_position": false,
		"bosses_defeated": PackedStringArray(),
		"css_available": false,
		"has_color": false,
		"cave_seen": false,
	}


func _read_slot(slot: int) -> Dictionary:
	var data := _default_data()
	var config := ConfigFile.new()
	if config.load(_slot_path(slot)) != OK:
		return data
	for key in data.keys():
		data[key] = config.get_value(SECTION, key, data[key])
	data.used = bool(data.used)
	return data


func _accrue_play_time() -> void:
	if _active_started_ms <= 0:
		return
	var now := Time.get_ticks_msec()
	_data.play_time = float(_data.get("play_time", 0.0)) + float(now - _active_started_ms) / 1000.0
	_active_started_ms = now


func _flush() -> void:
	if not _is_valid_slot(active_slot):
		return
	var config := ConfigFile.new()
	for key in _data.keys():
		config.set_value(SECTION, key, _data[key])
	var path := _slot_path(active_slot)
	var tmp := path + ".tmp"
	if config.save(tmp) != OK:
		push_warning("SaveManager: no se pudo escribir %s" % tmp)
		return
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	saved.emit()


func _to_vector2(value) -> Vector2:
	if value is Vector2:
		return value
	if value is String:
		var s := String(value).strip_edges()
		if s.begins_with("(") and s.ends_with(")"):
			s = s.substr(1, s.length() - 2)
		var parts := s.split(",", false)
		if parts.size() == 2:
			return Vector2(float(parts[0].strip_edges()), float(parts[1].strip_edges()))
	if value is Dictionary:
		return Vector2(float(value.get("x", 0.0)), float(value.get("y", 0.0)))
	if value is Array and value.size() >= 2:
		return Vector2(float(value[0]), float(value[1]))
	return Vector2.ZERO
