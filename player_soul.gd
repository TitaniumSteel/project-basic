class_name PlayerSoul
extends Area2D

signal hit_by_bullet(damage: int)
signal flapped

enum MoveMode { FREE_4WAY, FLAPPY, GROUNDED }

@export var speed: float = 180.0

var move_mode: MoveMode = MoveMode.FREE_4WAY
var bounds: Rect2 = Rect2()
var invuln_timer: float = 0.0
var is_active: bool = false
var grounded_speed: float = 225.0

# Flappy mode physics
var flappy_gravity: float = 420.0
var flappy_strength: float = 165.0
var flappy_velocity_y: float = 0.0
var trail_scroll_speed: float = 95.0

# Jagged white CPU-graph trail
var trail_line: Line2D = null
var trail_sample_timer: float = 0.0
const TRAIL_SAMPLE_INTERVAL: float = 0.05

func _ready() -> void:
	z_index = 2
	area_entered.connect(_on_area_entered)
	_ensure_trail.call_deferred()

func _ensure_trail() -> void:
	if trail_line != null or get_parent() == null:
		return
	trail_line = Line2D.new()
	trail_line.name = "flappyTrail"
	trail_line.width = 3.0
	trail_line.default_color = Color.WHITE
	trail_line.joint_mode = Line2D.LINE_JOINT_SHARP
	trail_line.begin_cap_mode = Line2D.LINE_CAP_NONE
	trail_line.end_cap_mode = Line2D.LINE_CAP_NONE
	trail_line.antialiased = false
	# Above arenaPanel's black background (0), below playerSoul (2)
	trail_line.z_index = 1
	trail_line.visible = false
	get_parent().add_child(trail_line)

func start_4way(arena_rect: Rect2) -> void:
	move_mode = MoveMode.FREE_4WAY
	bounds = arena_rect
	invuln_timer = 0.0
	modulate.a = 1.0
	global_position = arena_rect.get_center()
	visible = true
	is_active = true
	clear_trail()

func start_flappy(arena_rect: Rect2, gravity: float, flap_strength: float, scroll_speed: float) -> void:
	_ensure_trail()
	move_mode = MoveMode.FLAPPY
	bounds = arena_rect
	flappy_gravity = gravity
	flappy_strength = flap_strength
	trail_scroll_speed = scroll_speed
	invuln_timer = 0.0
	modulate.a = 1.0

	global_position = Vector2(
		arena_rect.position.x + arena_rect.size.x * 0.45,
		arena_rect.get_center().y
	)
	flappy_velocity_y = -flap_strength * 0.6
	visible = true
	is_active = true
	clear_trail()

	if trail_line != null:
		trail_line.visible = true
		var start_pt: Vector2 = trail_line.to_local(global_position)
		trail_line.add_point(start_pt)
		trail_line.add_point(start_pt)

func start_grounded(arena_rect: Rect2, move_speed: float = 225.0) -> void:
	move_mode = MoveMode.GROUNDED
	bounds = arena_rect
	grounded_speed = move_speed
	invuln_timer = 0.0
	modulate.a = 1.0
	global_position = Vector2(arena_rect.get_center().x, arena_rect.end.y - 16.0)
	visible = true
	is_active = true
	clear_trail()

func stop_movement() -> void:
	is_active = false
	flappy_velocity_y = 0.0
	invuln_timer = 0.0
	modulate.a = 1.0
	clear_trail()

func clear_trail() -> void:
	trail_sample_timer = 0.0
	if trail_line != null:
		trail_line.clear_points()
		trail_line.visible = false

func _input(event: InputEvent) -> void:
	if not is_active or not visible or move_mode != MoveMode.FLAPPY:
		return

	var did_flap: bool = false
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_accept"):
		did_flap = true
	elif event is InputEventKey:
		var key_ev: InputEventKey = event as InputEventKey
		if key_ev.pressed and not key_ev.echo and (key_ev.keycode == KEY_SPACE or key_ev.keycode == KEY_W):
			did_flap = true
	elif event is InputEventMouseButton:
		var mouse_ev: InputEventMouseButton = event as InputEventMouseButton
		if mouse_ev.pressed and mouse_ev.button_index == MOUSE_BUTTON_LEFT:
			did_flap = true

	if did_flap:
		flappy_velocity_y = -flappy_strength
		flapped.emit()
		_lock_trail_vertex()

func _physics_process(delta: float) -> void:
	if not visible or not is_active:
		return

	if invuln_timer > 0.0:
		invuln_timer -= delta
		modulate.a = 0.4 if int(invuln_timer * 20.0) % 2 == 0 else 1.0
	else:
		modulate.a = 1.0

	if move_mode == MoveMode.FREE_4WAY:
		var dir: Vector2 = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
		global_position += dir * speed * delta
		_clamp_to_bounds()
	elif move_mode == MoveMode.FLAPPY:
		flappy_velocity_y += flappy_gravity * delta
		global_position.y += flappy_velocity_y * delta
		_clamp_to_bounds(true)
		_update_flappy_trail(delta)
	elif move_mode == MoveMode.GROUNDED:
		var dir_x: float = Input.get_axis("ui_left", "ui_right")
		if dir_x == 0.0:
			dir_x = float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A))
		global_position.x += dir_x * grounded_speed * delta
		if bounds.size != Vector2.ZERO:
			global_position.x = clampf(global_position.x, bounds.position.x + 14.0, bounds.end.x - 14.0)
			global_position.y = bounds.end.y - 16.0

func _clamp_to_bounds(reset_vy_on_edge: bool = false) -> void:
	if bounds.size == Vector2.ZERO:
		return
	var half: Vector2 = Vector2(12.0, 12.0)
	global_position.x = clampf(global_position.x, bounds.position.x + half.x, bounds.end.x - half.x)
	var min_y: float = bounds.position.y + half.y
	var max_y: float = bounds.end.y - half.y
	if global_position.y <= min_y:
		global_position.y = min_y
		if reset_vy_on_edge and flappy_velocity_y < 0.0:
			flappy_velocity_y = 0.0
	elif global_position.y >= max_y:
		global_position.y = max_y
		if reset_vy_on_edge and flappy_velocity_y > 0.0:
			flappy_velocity_y = 0.0

func _lock_trail_vertex() -> void:
	if trail_line == null or not trail_line.visible:
		return
	trail_line.add_point(trail_line.to_local(global_position))

func _update_flappy_trail(delta: float) -> void:
	if trail_line == null or not trail_line.visible:
		return

	var count: int = trail_line.get_point_count()
	var left_edge_x: float = trail_line.to_local(bounds.position).x + 4.0

	# Scroll previous points left at the same speed as the corruption pipes
	for i: int in range(count - 1):
		var pt: Vector2 = trail_line.get_point_position(i)
		pt.x -= trail_scroll_speed * delta
		trail_line.set_point_position(i, pt)

	# Keep the leading vertex attached to the heart
	var current_local: Vector2 = trail_line.to_local(global_position)
	if count == 0:
		trail_line.add_point(current_local)
	else:
		trail_line.set_point_position(count - 1, current_local)

	trail_sample_timer += delta
	if trail_sample_timer >= TRAIL_SAMPLE_INTERVAL:
		trail_sample_timer = 0.0
		trail_line.add_point(current_local)

	# Trim points that crossed the left edge and snap the tail cleanly to the border
	while trail_line.get_point_count() > 2 and trail_line.get_point_position(1).x <= left_edge_x:
		trail_line.remove_point(0)

	if trail_line.get_point_count() >= 2:
		var p0: Vector2 = trail_line.get_point_position(0)
		var p1: Vector2 = trail_line.get_point_position(1)
		if p0.x < left_edge_x and p1.x > left_edge_x:
			var t: float = (left_edge_x - p0.x) / (p1.x - p0.x)
			trail_line.set_point_position(0, p0.lerp(p1, t))

func _on_area_entered(area: Area2D) -> void:
	if not is_active:
		return
	if invuln_timer <= 0.0 and area.is_in_group("bullets"):
		invuln_timer = 1.0
		hit_by_bullet.emit(10)
