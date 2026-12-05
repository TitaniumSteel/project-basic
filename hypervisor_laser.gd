class_name HypervisorLaser
extends Node2D

signal ping_sound
signal beam_fired
signal hit_player
signal finished

enum Phase { TELEGRAPH, FIRING, DONE }

var _start_pt: Vector2 = Vector2.ZERO
var _end_pt: Vector2 = Vector2.ZERO
var _clip_rect: Rect2 = Rect2()
var _base_width: float = 18.0
var _pixel_size: float = 3.0
var _target_soul: Node2D = null
var _speed_mult: float = 1.0

var _phase: Phase = Phase.TELEGRAPH
var _shadow_alpha: float = 0.0
var _beam_alpha: float = 0.0
var _beam_width_scale: float = 1.0
var _can_damage: bool = false
var _has_hit: bool = false

func setup(
	start_global: Vector2,
	end_global: Vector2,
	clip_rect_global: Rect2,
	width: float,
	soul: Node2D,
	speed_mult: float = 1.0,
	pixel_size: float = 3.0
) -> void:
	z_index = 1
	global_position = Vector2.ZERO
	_start_pt = start_global
	_end_pt = end_global
	_clip_rect = clip_rect_global
	_base_width = width
	_pixel_size = maxf(1.0, pixel_size)
	_target_soul = soul
	_speed_mult = clampf(speed_mult, 0.55, 2.2)
	_run_sequence()

func _run_sequence() -> void:
	var pulse_on: float = clampf(0.16 / _speed_mult, 0.065, 0.24)
	var pulse_off: float = clampf(0.10 / _speed_mult, 0.045, 0.16)
	var pre_fire_gap: float = clampf(0.12 / _speed_mult, 0.055, 0.18)

	# --- TELEGRAPH PULSE 1 ---
	_shadow_alpha = 0.34
	ping_sound.emit()
	queue_redraw()
	await get_tree().create_timer(pulse_on).timeout
	if not is_inside_tree():
		return

	_shadow_alpha = 0.06
	queue_redraw()
	await get_tree().create_timer(pulse_off).timeout
	if not is_inside_tree():
		return

	# --- TELEGRAPH PULSE 2 ---
	_shadow_alpha = 0.42
	ping_sound.emit()
	queue_redraw()
	await get_tree().create_timer(pulse_on).timeout
	if not is_inside_tree():
		return

	_shadow_alpha = 0.12
	queue_redraw()
	await get_tree().create_timer(pre_fire_gap).timeout
	if not is_inside_tree():
		return

	# --- FIRING PHASE (~0.66s total: 0.08s quick snap-in + 0.58s fade & expand) ---
	_phase = Phase.FIRING
	_shadow_alpha = 0.0
	_beam_alpha = 0.0
	_beam_width_scale = 0.85
	_can_damage = true
	beam_fired.emit()

	var snap_tween: Tween = create_tween().set_parallel(true)
	snap_tween.tween_method(_set_beam_alpha, 0.0, 1.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	snap_tween.tween_method(_set_beam_width_scale, 0.85, 1.08, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await snap_tween.finished
	if not is_inside_tree():
		return

	var fade_tween: Tween = create_tween().set_parallel(true)
	fade_tween.tween_method(_set_beam_alpha, 1.0, 0.0, 0.58).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	fade_tween.tween_method(_set_beam_width_scale, 1.08, 1.48, 0.58).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await fade_tween.finished

	_phase = Phase.DONE
	_can_damage = false
	finished.emit()
	if is_inside_tree():
		queue_free()

func _set_beam_alpha(val: float) -> void:
	_beam_alpha = val
	_can_damage = (_phase == Phase.FIRING and _beam_alpha >= 0.35)
	queue_redraw()

func _set_beam_width_scale(val: float) -> void:
	_beam_width_scale = val
	queue_redraw()

func _process(_delta: float) -> void:
	if _phase != Phase.FIRING or not _can_damage or _has_hit:
		return
	if _target_soul == null or not is_instance_valid(_target_soul):
		return

	var closest: Vector2 = Geometry2D.get_closest_point_to_segment(_target_soul.global_position, _start_pt, _end_pt)
	var dist: float = _target_soul.global_position.distance_to(closest)
	var hit_radius: float = (_base_width * 0.45) + 8.0
	if dist <= hit_radius:
		_has_hit = true
		hit_player.emit()

func _draw_pixel_beam(local_a: Vector2, local_b: Vector2, clip_local: Rect2, half_width: float, color: Color) -> void:
	var dir: Vector2 = (local_b - local_a).normalized()
	if dir == Vector2.ZERO or half_width <= 0.0:
		return

	var normal: Vector2 = Vector2(-dir.y, dir.x)
	var px: float = _pixel_size

	if absf(dir.y) >= absf(dir.x):
		# Mostly vertical: step row-by-row from top inner edge to bottom inner edge
		var inv_nx: float = 1.0 / normal.x
		var half_span_x: float = half_width / absf(normal.x)
		var y: float = clip_local.position.y
		while y < clip_local.end.y:
			var slice_h: float = minf(px, clip_local.end.y - y)
			var yc: float = y + slice_h * 0.5
			var cx: float = local_a.x - ((yc - local_a.y) * normal.y) * inv_nx

			var x0: float = snappedf(cx - half_span_x, px)
			var x1: float = snappedf(cx + half_span_x, px)
			if x1 - x0 < px:
				x0 = snappedf(cx - px * 0.5, px)
				x1 = x0 + px

			# Clamp strictly inside the left/right borders so angled ends sit flush
			x0 = maxf(x0, clip_local.position.x)
			x1 = minf(x1, clip_local.end.x)
			if x1 > x0:
				draw_rect(Rect2(x0, y, x1 - x0, slice_h), color)
			y += px
	else:
		# Mostly horizontal: step column-by-column from left inner edge to right inner edge
		var inv_ny: float = 1.0 / normal.y
		var half_span_y: float = half_width / absf(normal.y)
		var x: float = clip_local.position.x
		while x < clip_local.end.x:
			var slice_w: float = minf(px, clip_local.end.x - x)
			var xc: float = x + slice_w * 0.5
			var cy: float = local_a.y - ((xc - local_a.x) * normal.x) * inv_ny

			var y0: float = snappedf(cy - half_span_y, px)
			var y1: float = snappedf(cy + half_span_y, px)
			if y1 - y0 < px:
				y0 = snappedf(cy - px * 0.5, px)
				y1 = y0 + px

			# Clamp strictly inside the top/bottom borders so angled ends sit flush
			y0 = maxf(y0, clip_local.position.y)
			y1 = minf(y1, clip_local.end.y)
			if y1 > y0:
				draw_rect(Rect2(x, y0, slice_w, y1 - y0), color)
			x += px

func _draw() -> void:
	var a: Vector2 = to_local(_start_pt)
	var b: Vector2 = to_local(_end_pt)
	var tl: Vector2 = to_local(_clip_rect.position)
	var br: Vector2 = to_local(_clip_rect.end)
	var clip_local: Rect2 = Rect2(tl, br - tl).abs()

	if _phase == Phase.TELEGRAPH and _shadow_alpha > 0.01:
		_draw_pixel_beam(a, b, clip_local, _base_width * 0.5, Color(1.0, 0.15, 0.25, _shadow_alpha))
		_draw_pixel_beam(a, b, clip_local, _pixel_size * 0.5, Color(1.0, 0.65, 0.70, _shadow_alpha * 1.4))
	elif _phase == Phase.FIRING and _beam_alpha > 0.01:
		var outer_half: float = (_base_width * _beam_width_scale) * 0.5
		var inner_half: float = outer_half * 0.46
		_draw_pixel_beam(a, b, clip_local, outer_half, Color(1.0, 0.14, 0.28, _beam_alpha * 0.85))
		_draw_pixel_beam(a, b, clip_local, inner_half, Color(1.0, 0.96, 0.96, _beam_alpha))
