class_name CorruptionPipe
extends Area2D

static var _cached_static_tex: ImageTexture = null

var scroll_speed: float = 95.0
var min_x: float = -100.0

func _ready() -> void:
	add_to_group("bullets")

func setup(pipe_size: Vector2, speed: float, left_kill_x: float, custom_tex: Texture2D = null) -> void:
	scroll_speed = speed
	min_x = left_kill_x

	var sprite: Sprite2D = Sprite2D.new()
	sprite.texture = custom_tex if custom_tex != null else _get_corruption_texture()
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	sprite.region_enabled = true
	sprite.region_rect = Rect2(
		float(randi_range(0, 48)),
		float(randi_range(0, 48)),
		pipe_size.x,
		pipe_size.y
	)
	add_child(sprite)

	var col: CollisionShape2D = CollisionShape2D.new()
	var rect_shape: RectangleShape2D = RectangleShape2D.new()
	# Slight 2px inset for fair hitboxes
	rect_shape.size = Vector2(maxf(4.0, pipe_size.x - 4.0), maxf(4.0, pipe_size.y - 4.0))
	col.shape = rect_shape
	add_child(col)

func _physics_process(delta: float) -> void:
	position.x -= scroll_speed * delta
	if global_position.x < min_x:
		queue_free()

static func _get_corruption_texture() -> ImageTexture:
	if _cached_static_tex != null:
		return _cached_static_tex

	# 64x64 tileable grayscale static built from chunky 4x4 pixel blocks
	var img: Image = Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var block: int = 4
	for by: int in range(0, 64, block):
		for bx: int in range(0, 64, block):
			var v: float = randf_range(0.18, 0.92)
			var c: Color = Color(v, v, v, 1.0)
			for py: int in range(block):
				for px: int in range(block):
					img.set_pixel(bx + px, by + py, c)

	_cached_static_tex = ImageTexture.create_from_image(img)
	return _cached_static_tex
