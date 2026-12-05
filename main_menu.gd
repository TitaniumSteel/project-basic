extends Node2D

@export_file("*.tscn") var battle_scene: String = "res://battle.tscn"
@export_file("*.tscn") var settings_scene: String = "res://settings.tscn"

@export_group("Audio")
@export_file("*.mp3", "*.ogg", "*.wav") var bgm_path: String = "res://audio/music/17. The Quiet Spy.mp3"
@export var bgm_volume_db: float = -8.0

@export_group("Title Parallax")
@export var logo_parallax_px: float = 8.0
@export var glitch_parallax_px: float = 6.0
@export var parallax_smoothness: float = 10.0

@export_group("Menu Buttons Parallax")
@export var buttons_parallax_px: float = 4.0
@export var buttons_parallax_speed: float = 8.0

@export_group("Logo Frame Animation")
@export var logo_dir: String = "res://sprites/logo/"
@export var logo_anim_fps: float = 6.0

@export_group("Binary Background")
@export var binary_rain_fps: float = 0.5
@export_range(0.0, 0.9, 0.05) var binary_rain_start_y: float = 0.55
@export var binary_font_size: int = 13

const AUDIO_DIR: String = "res://audio/"

@onready var background: ColorRect = $background
@onready var title_stack: CenterContainer = $screenMargin/mainLayout/titleStack
@onready var glitch_rect: TextureRect = $screenMargin/mainLayout/titleStack/glitch
@onready var logo_rect: TextureRect = $screenMargin/mainLayout/titleStack/logo

@onready var menu_container: CenterContainer = $screenMargin/mainLayout/CenterContainer
@onready var menu_box: VBoxContainer = $screenMargin/mainLayout/CenterContainer/VBoxContainer
@onready var new_session_btn: Button = $screenMargin/mainLayout/CenterContainer/VBoxContainer/newSessionButton
@onready var tutorial_btn: Button = $screenMargin/mainLayout/CenterContainer/VBoxContainer/tutorialButton
@onready var settings_btn: Button = $screenMargin/mainLayout/CenterContainer/VBoxContainer/settingsButton
@onready var quit_btn: Button = $screenMargin/mainLayout/CenterContainer/VBoxContainer/quitButton

var _menu_buttons: Array[Button] = []
var _base_button_labels: Dictionary = {}
var _selected_btn: Button = null

var _logo_frames: Array[Texture2D] = []
var _current_logo_idx: int = -1
var _logo_anim_timer: float = 0.0

var _logo_base_pos: Vector2 = Vector2.ZERO
var _glitch_base_pos: Vector2 = Vector2.ZERO
var _menu_base_pos: Vector2 = Vector2.ZERO
var _current_logo_offset: Vector2 = Vector2.ZERO
var _current_glitch_offset: Vector2 = Vector2.ZERO
var _current_menu_offset: Vector2 = Vector2.ZERO

var _rain_layer: BinaryRainLayer = null
var _sfx_cache: Dictionary = {}
var _bgm_player: AudioStreamPlayer = AudioStreamPlayer.new()

func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	add_child(_bgm_player)
	_play_bgm(bgm_path)

	_setup_binary_rain()
	_load_logo_frames()
	_setup_buttons()

	title_stack.sort_children.connect(_on_title_stack_sorted)
	menu_container.sort_children.connect(_on_menu_container_sorted)
	_on_title_stack_sorted.call_deferred()
	_on_menu_container_sorted.call_deferred()

func _process(delta: float) -> void:
	_update_parallax(delta)
	_update_logo_animation(delta)
	if _rain_layer != null:
		_rain_layer.step_fps = binary_rain_fps

# --- PARALLAX (Title + Menu Buttons) ---
func _on_title_stack_sorted() -> void:
	_logo_base_pos = (title_stack.size - logo_rect.size) * 0.5
	_glitch_base_pos = (title_stack.size - glitch_rect.size) * 0.5
	_apply_parallax_positions()

func _on_menu_container_sorted() -> void:
	_menu_base_pos = (menu_container.size - menu_box.size) * 0.5
	_apply_parallax_positions()

func _update_parallax(delta: float) -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	var half_vp: Vector2 = Vector2(maxf(1.0, vp_size.x * 0.5), maxf(1.0, vp_size.y * 0.5))
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()

	# Title parallax relative to titleStack center
	var stack_center: Vector2 = title_stack.global_position + title_stack.size * 0.5
	var title_norm: Vector2 = Vector2(
		clampf((mouse_pos.x - stack_center.x) / half_vp.x, -1.0, 1.0),
		clampf((mouse_pos.y - stack_center.y) / half_vp.y, -1.0, 1.0)
	)
	var title_weight: float = 1.0 - exp(-parallax_smoothness * delta)
	_current_logo_offset = _current_logo_offset.lerp(title_norm * logo_parallax_px, title_weight)
	_current_glitch_offset = _current_glitch_offset.lerp(-title_norm * glitch_parallax_px, title_weight)

	# Menu buttons parallax relative to CenterContainer center (settles at 0 offset when hovering over buttons)
	var menu_center: Vector2 = menu_container.global_position + menu_container.size * 0.5
	var menu_norm: Vector2 = Vector2(
		clampf((mouse_pos.x - menu_center.x) / half_vp.x, -1.0, 1.0),
		clampf((mouse_pos.y - menu_center.y) / half_vp.y, -1.0, 1.0)
	)
	var menu_weight: float = 1.0 - exp(-buttons_parallax_speed * delta)
	_current_menu_offset = _current_menu_offset.lerp(menu_norm * buttons_parallax_px, menu_weight)

	_apply_parallax_positions()

func _apply_parallax_positions() -> void:
	logo_rect.position = _logo_base_pos + _current_logo_offset
	glitch_rect.position = _glitch_base_pos + _current_glitch_offset
	menu_box.position = _menu_base_pos + _current_menu_offset

# --- RANDOM LOGO FRAME CYCLING (logo1.png .. logo5.png, no repeats) ---
func _load_logo_frames() -> void:
	_logo_frames.clear()
	for i: int in range(1, 6):
		var path: String = "%slogo%d.png" % [logo_dir, i]
		if ResourceLoader.exists(path):
			var tex: Texture2D = load(path) as Texture2D
			if tex != null:
				_logo_frames.append(tex)
		else:
			push_warning("MainMenu: Missing logo frame at " + path)

	if not _logo_frames.is_empty():
		_current_logo_idx = randi() % _logo_frames.size()
		logo_rect.texture = _logo_frames[_current_logo_idx]

func _update_logo_animation(delta: float) -> void:
	if _logo_frames.size() < 2 or logo_anim_fps <= 0.0:
		return
	var frame_interval: float = 1.0 / logo_anim_fps
	_logo_anim_timer += delta
	if _logo_anim_timer >= frame_interval:
		_logo_anim_timer -= frame_interval
		var next_idx: int = randi() % (_logo_frames.size() - 1)
		if next_idx >= _current_logo_idx:
			next_idx += 1
		_current_logo_idx = next_idx
		logo_rect.texture = _logo_frames[_current_logo_idx]
		_apply_parallax_positions()

# --- MENU BUTTONS & '>' POINTER ---
func _setup_buttons() -> void:
	_menu_buttons = [new_session_btn, tutorial_btn, settings_btn, quit_btn]

	for i: int in range(_menu_buttons.size()):
		var btn: Button = _menu_buttons[i]
		var clean_text: String = btn.text.strip_edges()
		if clean_text.begins_with(">"):
			clean_text = clean_text.substr(1).strip_edges()
		_base_button_labels[btn] = clean_text

		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.mouse_entered.connect(_on_button_hovered.bind(btn))
		btn.focus_entered.connect(_on_button_focused.bind(btn))

		var prev_btn: Button = _menu_buttons[(i - 1 + _menu_buttons.size()) % _menu_buttons.size()]
		var next_btn: Button = _menu_buttons[(i + 1) % _menu_buttons.size()]
		btn.focus_neighbor_top = btn.get_path_to(prev_btn)
		btn.focus_neighbor_bottom = btn.get_path_to(next_btn)

	new_session_btn.pressed.connect(_on_new_session_pressed)
	tutorial_btn.pressed.connect(_on_tutorial_pressed)
	settings_btn.pressed.connect(_on_settings_pressed)
	quit_btn.pressed.connect(_on_quit_pressed)

	_update_button_pointers(new_session_btn)
	new_session_btn.grab_focus()

func _on_button_hovered(btn: Button) -> void:
	if not btn.has_focus():
		btn.grab_focus()
	else:
		_update_button_pointers(btn)

func _on_button_focused(btn: Button) -> void:
	if _selected_btn != null and _selected_btn != btn:
		_play_sfx("ui_move", -4.0, 0.05)
	_update_button_pointers(btn)

func _update_button_pointers(active_btn: Button) -> void:
	_selected_btn = active_btn
	for btn: Button in _menu_buttons:
		var base_label: String = str(_base_button_labels.get(btn, btn.text))
		if btn == active_btn:
			btn.text = ">" + base_label
		else:
			btn.text = " " + base_label
	_on_menu_container_sorted.call_deferred()

func _on_new_session_pressed() -> void:
	_play_sfx("ui_select")
	if ResourceLoader.exists(battle_scene):
		get_tree().change_scene_to_file(battle_scene)
	else:
		push_warning("MainMenu: Battle scene not found at " + battle_scene)

func _on_tutorial_pressed() -> void:
	pass

func _on_settings_pressed() -> void:
	_play_sfx("ui_select")
	if ResourceLoader.exists(settings_scene):
		get_tree().change_scene_to_file(settings_scene)
	else:
		push_warning("MainMenu: Settings scene not found at " + settings_scene)

func _on_quit_pressed() -> void:
	_play_sfx("ui_back")
	CRTQuit.run(self)

# --- PROCEDURAL BINARY BACKGROUND ---
func _setup_binary_rain() -> void:
	var font: Font = ThemeDB.fallback_font
	if ResourceLoader.exists("res://fonts/VT323-Regular.ttf"):
		var loaded_font: Font = load("res://fonts/VT323-Regular.ttf") as Font
		if loaded_font != null:
			font = loaded_font

	_rain_layer = BinaryRainLayer.new()
	_rain_layer.name = "binaryRain"
	_rain_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rain_layer.step_fps = binary_rain_fps
	_rain_layer.start_y_ratio = binary_rain_start_y
	_rain_layer.rain_font = font
	_rain_layer.rain_font_size = binary_font_size
	_rain_layer.size = get_viewport_rect().size

	add_child(_rain_layer)
	move_child(_rain_layer, background.get_index() + 1)
	_rain_layer.rebuild_grid()

# --- BGM & SFX HELPERS ---
func _play_bgm(track_path: String) -> void:
	if track_path == "" or not ResourceLoader.exists(track_path):
		push_warning("MainMenu: BGM track not found at " + track_path)
		return
	var stream: AudioStream = load(track_path) as AudioStream
	if stream == null:
		return

	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true

	_bgm_player.stream = stream
	_bgm_player.volume_db = bgm_volume_db
	_bgm_player.play()

func _play_sfx(sfx_name: String, volume_db: float = 0.0, pitch_jitter: float = 0.0) -> void:
	var stream: AudioStream = null
	if _sfx_cache.has(sfx_name):
		stream = _sfx_cache[sfx_name] as AudioStream
	else:
		for ext: String in [".wav", ".ogg", ".mp3"]:
			var path: String = AUDIO_DIR + sfx_name + ext
			if ResourceLoader.exists(path):
				stream = load(path) as AudioStream
				break
		_sfx_cache[sfx_name] = stream

	if stream == null:
		return

	var player: AudioStreamPlayer = AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	if pitch_jitter > 0.0:
		player.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter)
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()


class BinaryRainLayer extends Control:
	var step_fps: float = 0.5
	var start_y_ratio: float = 0.55
	var rain_font: Font = ThemeDB.fallback_font
	var rain_font_size: int = 13

	var _cell_w: float = 12.0
	var _cell_h: float = 12.0
	var _cols: int = 0
	var _rows: int = 0
	var _col_top_rows: Array[int] = []
	var _grid: Array = []
	var _timer: float = 0.0

	func rebuild_grid() -> void:
		_cell_w = maxf(8.0, float(rain_font_size) * 0.85)
		_cell_h = maxf(9.0, float(rain_font_size) * 0.92)
		_cols = maxi(1, int(ceil(size.x / _cell_w)))
		_rows = maxi(1, int(ceil(size.y / _cell_h)))

		_col_top_rows.clear()
		_grid.clear()

		var base_top: int = int(float(_rows) * start_y_ratio)
		for c: int in range(_cols):
			var col_top: int = clampi(base_top + randi_range(-3, int(float(_rows) * 0.25)), 0, _rows - 2)
			if randf() < 0.14:
				col_top = clampi(base_top - randi_range(3, 8), 0, _rows - 2)
			_col_top_rows.append(col_top)

			var col_chars: Array[String] = []
			for r: int in range(_rows):
				if r < col_top:
					col_chars.append("")
				else:
					var depth_t: float = float(r - col_top) / float(maxi(1, _rows - col_top))
					var spawn_prob: float = lerpf(0.28, 0.72, depth_t)
					col_chars.append(_random_bit() if randf() < spawn_prob else "")
			_grid.append(col_chars)

		queue_redraw()

	func _process(delta: float) -> void:
		if step_fps <= 0.0 or _cols == 0:
			return
		var interval: float = 1.0 / step_fps
		_timer += delta
		if _timer >= interval:
			_timer -= interval
			_step_down()
			queue_redraw()

	func _step_down() -> void:
		for c: int in range(_cols):
			var col_chars: Array[String] = _grid[c] as Array[String]
			var top_r: int = _col_top_rows[c]

			for r: int in range(_rows - 1, top_r, -1):
				col_chars[r] = col_chars[r - 1]
				if col_chars[r] != "" and randf() < 0.08:
					col_chars[r] = "1" if col_chars[r] == "0" else "0"

			col_chars[top_r] = _random_bit() if randf() < 0.45 else ""

	func _random_bit() -> String:
		return "0" if randf() < 0.5 else "1"

	func _draw() -> void:
		if rain_font == null or _cols == 0:
			return
		for c: int in range(_cols):
			var col_chars: Array[String] = _grid[c] as Array[String]
			var top_r: int = _col_top_rows[c]
			var x: float = float(c) * _cell_w
			for r: int in range(top_r, _rows):
				var ch: String = col_chars[r]
				if ch == "":
					continue
				var depth_t: float = float(r - top_r) / float(maxi(1, _rows - top_r))
				var alpha: float = lerpf(0.10, 0.52, depth_t)
				var y: float = float(r + 1) * _cell_h
				draw_string(
					rain_font,
					Vector2(x, y),
					ch,
					HORIZONTAL_ALIGNMENT_LEFT,
					-1.0,
					rain_font_size,
					Color(0.85, 0.85, 0.85, alpha)
				)
