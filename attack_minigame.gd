class_name AttackMinigame
extends Control

signal attack_finished(damage_mult: float, is_crit: bool)

@export_group("Timing & Speed")
@export_range(0.1, 0.9, 0.01) var target_pos_ratio: float = 0.24
@export var speed_towards_target: float = 1.35
@export var speed_away_from_target: float = 0.58
@export var crit_tolerance: float = 0.032
@export var crit_damage_mult: float = 1.65

@export_group("Visuals")
@export_range(1.0, 6.0, 1.0) var pixel_size: float = 3.0
@export_range(0.25, 0.95, 0.05) var curve_power: float = 0.55
@export_range(3, 12, 1) var gradient_bands: int = 6
@export var target_line_color: Color = Color(1.0, 0.12, 0.12, 1.0)
@export var crit_zone_color: Color = Color(1.0, 0.12, 0.12, 0.35)
@export var cursor_line_color: Color = Color(1.0, 1.0, 1.0, 1.0)
@export var outline_color: Color = Color(0.65, 0.65, 0.65, 0.85)

@onready var crit_label: Label = $critLabel

var _active: bool = false
var _locked: bool = false
var _input_armed: bool = false
var _cursor_t: float = 0.0
var _dir: int = 1
var _flash_alpha: float = 0.0
var _flash_color: Color = Color.WHITE

func _ready() -> void:
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	crit_label.visible = false
	crit_label.mouse_filter = Control.MOUSE_FILTER_IGNORE

func start_minigame() -> void:
	visible = true
	_active = true
	_locked = false
	_input_armed = false
	_flash_alpha = 0.0

	crit_label.visible = false
	crit_label.scale = Vector2.ONE
	crit_label.modulate = Color.WHITE

	# Start from either the far left or far right edge
	if randf() < 0.7:
		_cursor_t = 0.0
		_dir = 1
	else:
		_cursor_t = 1.0
		_dir = -1

	queue_redraw()

	# Wait 1 frame so the Space/Click that pressed ATK doesn't fire immediately
	await get_tree().process_frame
	if is_inside_tree() and _active:
		_input_armed = true

func _process(delta: float) -> void:
	if not _active:
		return

	if _flash_alpha > 0.0:
		_flash_alpha = maxf(0.0, _flash_alpha - delta * 2.8)
		queue_redraw()

	if _locked:
		return

	# Move faster when heading toward the red line, slower when moving away
	var moving_towards: bool = (_dir > 0 and _cursor_t < target_pos_ratio) or (_dir < 0 and _cursor_t > target_pos_ratio)
	var dist: float = absf(_cursor_t - target_pos_ratio)
	var speed: float = 0.0
	if moving_towards:
		# Accelerates as it closes in on the red line
		speed = speed_towards_target * lerpf(1.25, 0.85, clampf(dist, 0.0, 1.0))
	else:
		# Decelerates as it drifts away from the red line
		speed = speed_away_from_target * lerpf(0.95, 0.55, clampf(dist, 0.0, 1.0))

	_cursor_t += float(_dir) * speed * delta

	if _cursor_t >= 1.0:
		_cursor_t = 1.0
		_dir = -1
	elif _cursor_t <= 0.0:
		_cursor_t = 0.0
		_dir = 1

	queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
	if not _active or _locked or not _input_armed:
		return

	if _is_strike_key(event):
		get_viewport().set_input_as_handled()
		_resolve_strike()

func _gui_input(event: InputEvent) -> void:
	if not _active or _locked or not _input_armed:
		return

	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			_resolve_strike()

func _is_strike_key(event: InputEvent) -> bool:
	if not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey:
		var key: InputEventKey = event as InputEventKey
		if key.keycode in [KEY_SPACE, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_ENTER, KEY_KP_ENTER]:
			return true
	return event.is_action_pressed("ui_up") \
		or event.is_action_pressed("ui_down") \
		or event.is_action_pressed("ui_left") \
		or event.is_action_pressed("ui_right")

func _resolve_strike() -> void:
	_locked = true

	var dist: float = absf(_cursor_t - target_pos_ratio)
	var is_crit: bool = dist <= crit_tolerance
	var mult: float = 1.0

	if is_crit:
		mult = crit_damage_mult
		_flash_color = Color(1.0, 0.92, 0.25, 1.0)
		_show_crit_popup("CRITICAL!", Color(1.0, 0.92, 0.25, 1.0))
	else:
		# Smooth falloff from 1.25x near the line down to 0.45x at the far tail
		var max_dist: float = maxf(target_pos_ratio, 1.0 - target_pos_ratio)
		var accuracy: float = clampf(1.0 - (dist / max_dist), 0.0, 1.0)
		mult = lerpf(0.45, 1.25, accuracy * accuracy)
		_flash_color = Color(0.65, 1.0, 0.65, 1.0)

	_flash_alpha = 0.85
	queue_redraw()

	await get_tree().create_timer(0.55 if is_crit else 0.32).timeout
	if not is_inside_tree():
		return

	_active = false
	visible = false
	crit_label.visible = false
	attack_finished.emit(mult, is_crit)

func _show_crit_popup(text_str: String, color_tint: Color) -> void:
	crit_label.text = text_str
	crit_label.modulate = color_tint
	crit_label.visible = true
	crit_label.pivot_offset = crit_label.size * 0.5
	crit_label.scale = Vector2(0.4, 0.4)

	var pop_tween: Tween = create_tween()
	pop_tween.tween_property(crit_label, "scale", Vector2(1.2, 1.2), 0.10).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop_tween.tween_property(crit_label, "scale", Vector2.ONE, 0.08)

func _eval_curve(t: float) -> float:
	# Values < 1.0 bulge outward (convex)
	return pow(clampf(t, 0.0, 1.0), curve_power)

func _draw() -> void:
	var px: float = maxf(1.0, pixel_size)
	var pad_x: float = 18.0
	var pad_y: float = 16.0
	var left_x: float = snappedf(pad_x, px)
	var right_x: float = snappedf(size.x - pad_x, px)
	var width: float = maxf(px * 4.0, right_x - left_x)
	var center_y: float = snappedf(size.y * 0.5, px)
	var max_half_h: float = maxf(px * 4.0, snappedf((size.y * 0.5) - pad_y, px))

	# 1. Pixelated outward-curved guide with banded retro gradient + transparent red crit zone
	var x: float = left_x
	while x < right_x:
		var t: float = clampf(((x + px * 0.5) - left_x) / width, 0.0, 1.0)
		var norm: float = 0.0
		if t <= target_pos_ratio:
			norm = t / maxf(0.001, target_pos_ratio)
		else:
			norm = (1.0 - t) / maxf(0.001, 1.0 - target_pos_ratio)

		var half_h: float = maxf(px, snappedf(max_half_h * _eval_curve(norm), px))
		var col_rect: Rect2 = Rect2(x, center_y - half_h, px, half_h * 2.0)

		# Quantize brightness into distinct retro bands
		var band_idx: float = floorf(clampf(norm, 0.0, 0.999) * float(gradient_bands))
		var band_t: float = band_idx / float(maxi(1, gradient_bands - 1))
		var shade: float = lerpf(0.08, 0.68, band_t)
		draw_rect(col_rect, Color(shade, shade, shade, 1.0))

		# Transparent red crit zone matching the exact crit_tolerance window
		if absf(t - target_pos_ratio) <= crit_tolerance:
			draw_rect(col_rect, crit_zone_color)

		# Crisp 1-pixel-step top & bottom outline
		if outline_color.a > 0.0:
			draw_rect(Rect2(x, center_y - half_h, px, px), outline_color)
			draw_rect(Rect2(x, center_y + half_h - px, px, px), outline_color)

		x += px

	# 2. Solid red center target line
	var peak_x: float = left_x + snappedf(width * target_pos_ratio, px)
	var peak_h: float = max_half_h + px
	draw_rect(Rect2(peak_x, center_y - peak_h, px, peak_h * 2.0), target_line_color)

	# 3. Moving cursor line snapped to the pixel grid
	var cur_x: float = left_x + snappedf(width * _cursor_t, px)
	var cur_norm: float = 0.0
	if _cursor_t <= target_pos_ratio:
		cur_norm = _cursor_t / maxf(0.001, target_pos_ratio)
	else:
		cur_norm = (1.0 - _cursor_t) / maxf(0.001, 1.0 - target_pos_ratio)

	var cur_half_h: float = maxf(px * 3.0, snappedf(max_half_h * _eval_curve(cur_norm), px) + px)
	var line_col: Color = _flash_color if _flash_alpha > 0.05 else cursor_line_color
	draw_rect(Rect2(cur_x, center_y - cur_half_h, px, cur_half_h * 2.0), line_col)
