class_name CRTQuit
extends RefCounted

const QUIT_SFX_PATH: String = "res://audio/wave_clear.wav"
static var _is_quitting: bool = false

static func run(caller: Node) -> void:
	if _is_quitting or caller == null or not caller.is_inside_tree():
		return
	_is_quitting = true

	var tree: SceneTree = caller.get_tree()
	var vp: Viewport = tree.root.get_viewport()

	# Wait for the current frame to finish rendering before taking the snapshot
	await RenderingServer.frame_post_draw
	var img: Image = vp.get_texture().get_image()
	var screen_tex: ImageTexture = ImageTexture.create_from_image(img)
	var vp_size: Vector2 = vp.get_visible_rect().size

	# Overlay above all UI and pause layers
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 128
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	tree.root.add_child(layer)

	var black_bg: ColorRect = ColorRect.new()
	black_bg.color = Color.BLACK
	black_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(black_bg)

	var screen_rect: TextureRect = TextureRect.new()
	screen_rect.texture = screen_tex
	screen_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen_rect.stretch_mode = TextureRect.STRETCH_SCALE
	screen_rect.size = vp_size
	screen_rect.pivot_offset = vp_size * 0.5
	layer.add_child(screen_rect)

	# Play wave_clear.wav while the screen shuts off
	var sfx: AudioStreamPlayer = AudioStreamPlayer.new()
	sfx.process_mode = Node.PROCESS_MODE_ALWAYS
	if ResourceLoader.exists(QUIT_SFX_PATH):
		sfx.stream = load(QUIT_SFX_PATH) as AudioStream
	layer.add_child(sfx)
	if sfx.stream != null:
		sfx.play()

	tree.paused = true

	# Stage 1: Squash vertically into a bright horizontal CRT beam
	# Stage 2: Collapse horizontally into a pinpoint and vanish
	var tween: Tween = layer.create_tween()
	tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tween.set_parallel(true)
	tween.tween_property(screen_rect, "scale:y", 0.012, 0.17).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tween.tween_property(screen_rect, "modulate", Color(2.4, 2.4, 2.4, 1.0), 0.17)
	tween.set_parallel(false)
	tween.tween_property(screen_rect, "scale:x", 0.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(screen_rect, "modulate:a", 0.0, 0.05)

	await tween.finished
	if sfx.playing:
		await sfx.finished

	tree.quit()
