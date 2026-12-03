extends ParallaxBackground

func _process(delta: float) -> void:
	var speed = 2
	scroll_offset.x -= speed * delta
