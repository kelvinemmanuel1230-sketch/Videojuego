extends Node

const CLICK := preload("res://sounds/sfx/ui/click.mp3")
const HOVER := preload("res://sounds/sfx/ui/button-hover.mp3")
const ALERT := preload("res://sounds/sfx/ui/alert.mp3")
const TRANSITION := preload("res://sounds/sfx/ui/transitions-1-ui-swipe-22.mp3")

var _players: Array[AudioStreamPlayer] = []
var _transition_player: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i in 6:
		var p := AudioStreamPlayer.new()
		p.bus = &"UI"
		add_child(p)
		_players.append(p)
	_transition_player = AudioStreamPlayer.new()
	_transition_player.bus = &"UI"
	add_child(_transition_player)
	get_tree().node_added.connect(_on_node_added)
	call_deferred("_connect_existing", get_tree().root)


func play_click() -> void:
	_play(CLICK, -8.0)


func play_hover() -> void:
	_play(HOVER, -12.0)


func play_alert() -> void:
	_play(ALERT, -6.0)


func play_transition() -> void:
	if _transition_player.playing:
		_transition_player.stop()
	_transition_player.stream = TRANSITION
	_transition_player.volume_db = -10.0
	_transition_player.play()


func wire_buttons(root: Node) -> void:
	_connect_existing(root)


func _play(stream: AudioStream, volume_db: float) -> void:
	for p in _players:
		if not p.playing:
			p.stream = stream
			p.volume_db = volume_db
			p.play()
			return
	var p := _players[0]
	p.stop()
	p.stream = stream
	p.volume_db = volume_db
	p.play()


func _connect_existing(root: Node) -> void:
	if root == null:
		return
	_try_connect(root)
	for child in root.get_children():
		_connect_existing(child)


func _on_node_added(node: Node) -> void:
	_try_connect(node)


func _try_connect(node: Node) -> void:
	if not node is BaseButton:
		return
	var btn := node as BaseButton
	if not btn.pressed.is_connected(play_click):
		btn.pressed.connect(play_click)
	if not btn.mouse_entered.is_connected(play_hover):
		btn.mouse_entered.connect(play_hover)
	if not btn.focus_entered.is_connected(play_hover):
		btn.focus_entered.connect(play_hover)


func wire_dialog(dialog: AcceptDialog) -> void:
	if dialog == null:
		return
	if not dialog.confirmed.is_connected(play_click):
		dialog.confirmed.connect(play_click)
	if dialog.has_signal("canceled") and not dialog.canceled.is_connected(play_click):
		dialog.canceled.connect(play_click)
	if not dialog.about_to_popup.is_connected(play_alert):
		dialog.about_to_popup.connect(play_alert)
	var ok_btn: Button = dialog.get_ok_button()
	if ok_btn:
		_try_connect(ok_btn)
	var cancel_btn: Button = dialog.get_cancel_button()
	if cancel_btn:
		_try_connect(cancel_btn)
