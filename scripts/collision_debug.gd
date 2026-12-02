extends Node2D

## Vista de depuración de colisiones.
##
## Se activa desde AJUSTES y distingue entre terreno, personaje, enemigos y
## ataques. El terreno de los TileMapLayer lo dibuja el propio motor; el resto
## de formas se pintan en este overlay para poder filtrarlas por categoría.

const SETTINGS_PATH: String = "user://settings.cfg"
const SETTINGS_SECTION: StringName = &"colisiones"
const KEY_ENABLED: StringName = &"mostrar"
const KEY_TERRAIN: StringName = &"terreno"
const KEY_PLAYER: StringName = &"personaje"
const KEY_ENEMIES: StringName = &"enemigos"
const KEY_ATTACKS: StringName = &"ataques"

const DEFAULT_ENABLED: bool = false
const DEFAULT_TERRAIN: bool = true
const DEFAULT_PLAYER: bool = true
const DEFAULT_ENEMIES: bool = true
const DEFAULT_ATTACKS: bool = true

const CATEGORY_TERRAIN: int = 0
const CATEGORY_PLAYER: int = 1
const CATEGORY_ENEMIES: int = 2
const CATEGORY_ATTACKS: int = 3

const COLOR_TERRAIN: Color = Color(0.35, 1.0, 0.45)
const COLOR_PLAYER: Color = Color(0.2, 0.9, 1.0)
const COLOR_ENEMIES: Color = Color(1.0, 0.32, 0.22)
const COLOR_ATTACKS: Color = Color(1.0, 0.88, 0.2)

const FILL_ALPHA: float = 0.16
const OUTLINE_WIDTH: float = 2.0
const CIRCLE_SEGMENTS: int = 28

var enabled: bool = DEFAULT_ENABLED:
	set(value):
		enabled = value
		_apply_tilemap_visibility()
		queue_redraw()

var show_terrain: bool = DEFAULT_TERRAIN:
	set(value):
		show_terrain = value
		_apply_tilemap_visibility()
		queue_redraw()

var show_player: bool = DEFAULT_PLAYER:
	set(value):
		show_player = value
		queue_redraw()

var show_enemies: bool = DEFAULT_ENEMIES:
	set(value):
		show_enemies = value
		queue_redraw()

var show_attacks: bool = DEFAULT_ATTACKS:
	set(value):
		show_attacks = value
		queue_redraw()

var _tracked_scene: Node = null
var _tilemaps: Array[TileMapLayer] = []
var _forced_tilemaps: Array[TileMapLayer] = []


func _ready() -> void:
	z_index = 4096
	z_as_relative = false
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_settings()


func _process(_delta: float) -> void:
	var scene: Node = get_tree().current_scene
	if scene != _tracked_scene:
		_tracked_scene = scene
		_refresh_tilemaps()
		_apply_tilemap_visibility()
		queue_redraw()

	if _needs_redraw():
		queue_redraw()


func _needs_redraw() -> bool:
	return enabled and (show_terrain or show_player or show_enemies or show_attacks)


func _refresh_tilemaps() -> void:
	_tilemaps.clear()
	_forced_tilemaps.clear()
	if _tracked_scene == null:
		return
	for node in _tracked_scene.find_children("*", "TileMapLayer", true, false):
		if node is TileMapLayer:
			_tilemaps.append(node as TileMapLayer)


func _apply_tilemap_visibility() -> void:
	if enabled and show_terrain:
		for tilemap in _tilemaps:
			if is_instance_valid(tilemap) and tilemap.collision_visibility_mode != TileMapLayer.DEBUG_VISIBILITY_MODE_FORCE_SHOW:
				tilemap.collision_visibility_mode = TileMapLayer.DEBUG_VISIBILITY_MODE_FORCE_SHOW
				if not _forced_tilemaps.has(tilemap):
					_forced_tilemaps.append(tilemap)
		return

	for tilemap in _forced_tilemaps:
		if is_instance_valid(tilemap) and tilemap.collision_visibility_mode == TileMapLayer.DEBUG_VISIBILITY_MODE_FORCE_SHOW:
			tilemap.collision_visibility_mode = TileMapLayer.DEBUG_VISIBILITY_MODE_FORCE_HIDE
	_forced_tilemaps.clear()


func _draw() -> void:
	if not _needs_redraw() or _tracked_scene == null:
		return
	for node in _tracked_scene.find_children("*", "CollisionShape2D", true, false):
		var collision_shape := node as CollisionShape2D
		if collision_shape == null or collision_shape.disabled or collision_shape.shape == null:
			continue
		var category: int = _classify(collision_shape)
		if not _category_enabled(category):
			continue
		_draw_shape(
			collision_shape.shape,
			collision_shape.global_transform,
			_category_color(category)
		)


func _classify(collision_shape: CollisionShape2D) -> int:
	var node: Node = collision_shape
	while node != null:
		if node is Area2D and String(node.name).to_lower().contains("hitbox"):
			return CATEGORY_ATTACKS
		if node.is_in_group("player"):
			return CATEGORY_PLAYER
		if node.is_in_group("enemy") or node.is_in_group("enemies") or node.is_in_group("boss"):
			return CATEGORY_ENEMIES
		node = node.get_parent()
	return CATEGORY_TERRAIN


func _category_enabled(category: int) -> bool:
	match category:
		CATEGORY_TERRAIN:
			return show_terrain
		CATEGORY_PLAYER:
			return show_player
		CATEGORY_ENEMIES:
			return show_enemies
		CATEGORY_ATTACKS:
			return show_attacks
	return false


func _category_color(category: int) -> Color:
	match category:
		CATEGORY_PLAYER:
			return COLOR_PLAYER
		CATEGORY_ENEMIES:
			return COLOR_ENEMIES
		CATEGORY_ATTACKS:
			return COLOR_ATTACKS
	return COLOR_TERRAIN


func _draw_shape(shape: Shape2D, transform: Transform2D, color: Color) -> void:
	var fill := Color(color.r, color.g, color.b, FILL_ALPHA)

	if shape is RectangleShape2D:
		var half: Vector2 = (shape as RectangleShape2D).size * 0.5
		_fill_and_outline(
			PackedVector2Array([
				transform * Vector2(-half.x, -half.y),
				transform * Vector2(half.x, -half.y),
				transform * Vector2(half.x, half.y),
				transform * Vector2(-half.x, half.y),
			]),
			fill,
			color
		)
	elif shape is CapsuleShape2D:
		var capsule := shape as CapsuleShape2D
		_fill_and_outline(
			_capsule_points(capsule.radius, capsule.height, transform),
			fill,
			color
		)
	elif shape is CircleShape2D:
		var radius: float = (shape as CircleShape2D).radius
		var points := PackedVector2Array()
		for i in CIRCLE_SEGMENTS:
			var angle: float = TAU * float(i) / float(CIRCLE_SEGMENTS)
			points.append(transform * (Vector2(cos(angle), sin(angle)) * radius))
		_fill_and_outline(points, fill, color)
	elif shape is ConvexPolygonShape2D:
		var points := PackedVector2Array()
		for point in (shape as ConvexPolygonShape2D).points:
			points.append(transform * point)
		_fill_and_outline(points, fill, color)
	elif shape is ConcavePolygonShape2D:
		var segments: PackedVector2Array = (shape as ConcavePolygonShape2D).get_segments()
		for i in range(0, segments.size() - 1, 2):
			draw_line(transform * segments[i], transform * segments[i + 1], color, OUTLINE_WIDTH, true)
	elif shape is SegmentShape2D:
		var segment := shape as SegmentShape2D
		draw_line(transform * segment.a, transform * segment.b, color, OUTLINE_WIDTH, true)
	elif shape is SeparationRayShape2D:
		var ray := shape as SeparationRayShape2D
		draw_line(
			transform * Vector2.ZERO,
			transform * Vector2(0.0, ray.length),
			color,
			OUTLINE_WIDTH,
			true
		)


func _capsule_points(radius: float, height: float, transform: Transform2D) -> PackedVector2Array:
	var cap_offset: float = maxf(height * 0.5 - radius, 0.0)
	var steps: int = 10
	var points := PackedVector2Array()
	points.append(transform * Vector2(radius, -cap_offset))

	for i in range(steps + 1):
		var angle: float = PI * float(i) / float(steps)
		points.append(
			transform * (Vector2(0.0, cap_offset) + Vector2(cos(angle), sin(angle)) * radius)
		)

	for i in range(steps + 1):
		var angle: float = PI + PI * float(i) / float(steps)
		points.append(
			transform * (Vector2(0.0, -cap_offset) + Vector2(cos(angle), sin(angle)) * radius)
		)

	if points.size() > 1 and points[points.size() - 1].is_equal_approx(points[0]):
		points.remove_at(points.size() - 1)
	return points


func _fill_and_outline(points: PackedVector2Array, fill: Color, outline: Color) -> void:
	if points.size() < 3:
		return
	draw_colored_polygon(points, fill)
	var closed := PackedVector2Array(points)
	closed.append(points[0])
	draw_polyline(closed, outline, OUTLINE_WIDTH, true)


func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	enabled = bool(config.get_value(SETTINGS_SECTION, KEY_ENABLED, DEFAULT_ENABLED))
	show_terrain = bool(config.get_value(SETTINGS_SECTION, KEY_TERRAIN, DEFAULT_TERRAIN))
	show_player = bool(config.get_value(SETTINGS_SECTION, KEY_PLAYER, DEFAULT_PLAYER))
	show_enemies = bool(config.get_value(SETTINGS_SECTION, KEY_ENEMIES, DEFAULT_ENEMIES))
	show_attacks = bool(config.get_value(SETTINGS_SECTION, KEY_ATTACKS, DEFAULT_ATTACKS))
