extends Node

## Controla el estado del color del mundo. El shader se aplica solo a los
## CanvasItem del grupo "monochrome" (mundo corrupto: fondo y tiles).
## Scarf no fue afectado por el virus; las arañas y el futuro mini jefe son
## creaciones del virus: ninguno lleva el grupo, por eso se ven a color.
## HUD, menús y diálogos tampoco se grisean.

signal color_restored
signal css_unlocked

## Código que deja el jefe al morir. El jugador debe escribirlo en el collar.
const CSS_CODE: String = "/* Collar v1.0 — restauración de color */\n" + \
	"body {\n" + \
	"  background-color: #2FBDFF;\n" + \
	"  color: #222034;\n" + \
	"}\n\n" + \
	".cielo  { background-color: #2FBDFF; }\n" + \
	".pasto  { background-color: #78CB2C; }\n" + \
	".tierra { background-color: #874920; }"

var has_color: bool = false
var css_available: bool = false

var _material: ShaderMaterial
var _saturation: float = 0.0


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = load("res://shaders/monochrome.gdshader")
	sync_from_save()
	_saturation = 1.0 if has_color else 0.0
	_material.set_shader_parameter("saturation", _saturation)

	get_tree().node_added.connect(_on_node_added)
	get_tree().scene_changed.connect(_on_scene_changed)
	call_deferred("_apply_to_world")


func _on_scene_changed() -> void:
	call_deferred("_apply_to_world")


func _on_node_added(node: Node) -> void:
	if _material == null or node == null:
		return
	if node.is_in_group("monochrome"):
		_apply_recursive(node)
		return
	var p := node.get_parent()
	while p != null:
		if p.is_in_group("monochrome"):
			_apply_recursive(node)
			return
		p = p.get_parent()


func _apply_to_world() -> void:
	if _material == null:
		return
	for root in get_tree().get_nodes_in_group("monochrome"):
		_apply_recursive(root)


func _apply_recursive(node: Node) -> void:
	if node is CanvasItem:
		node.material = _material
	for child in node.get_children():
		_apply_recursive(child)


## El mini jefe llama a esto al morir: deja el código disponible en el collar.
func unlock_css() -> void:
	if css_available:
		return
	css_available = true
	SaveManager.set_color_state(css_available, has_color)
	SaveManager.save_active()
	css_unlocked.emit()


## Comprueba el código escrito a mano. La comparación ignora comentarios,
## espacios, saltos de línea y mayúsculas, para no castigar el formato.
func try_insert_css(text: String) -> bool:
	if not css_available or has_color:
		return false
	if _normalize_css(text) != _normalize_css(CSS_CODE):
		return false
	insert_css()
	return true


## El jugador inserta el código desde el menú del collar con la tecla E.
func insert_css() -> void:
	if not css_available or has_color:
		return
	has_color = true
	SaveManager.set_color_state(css_available, has_color)
	SaveManager.save_active()

	var tween: Tween = create_tween()
	tween.tween_method(_set_saturation, _saturation, 1.0, 1.2)
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	color_restored.emit()


func _set_saturation(value: float) -> void:
	_saturation = value
	if _material != null:
		_material.set_shader_parameter("saturation", value)


func _normalize_css(text: String) -> String:
	var normalized := text.replace("\r\n", "\n").replace("\r", "\n")
	var comments := RegEx.new()
	comments.compile("(?s)/\\*.*?\\*/")
	normalized = comments.sub(normalized, "", true)
	var spaces := RegEx.new()
	spaces.compile("\\s+")
	normalized = spaces.sub(normalized, "", true)
	# El punto y coma final antes de "}" es opcional en CSS.
	normalized = normalized.replace(";}", "}")
	return normalized.to_lower()


## Aplica el estado de color de la partida activa. Se llama al cargar un slot.
func sync_from_save() -> void:
	if SaveManager.has_active_game():
		css_available = SaveManager.get_css_available()
		has_color = SaveManager.get_has_color()
	else:
		css_available = false
		has_color = false
	_saturation = 1.0 if has_color else 0.0
	if _material != null:
		_material.set_shader_parameter("saturation", _saturation)
	call_deferred("_apply_to_world")
