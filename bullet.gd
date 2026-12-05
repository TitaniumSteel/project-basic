class_name Bullet
extends Area2D

var velocity: Vector2 = Vector2.ZERO
var arena_bounds: Rect2 = Rect2()

func _ready() -> void:
	add_to_group("bullets")

func _physics_process(delta: float) -> void:
	position += velocity * delta
	if arena_bounds.size != Vector2.ZERO:
		if not arena_bounds.has_point(global_position):
			queue_free()
	elif not get_viewport_rect().grow(64.0).has_point(global_position):
		queue_free()
