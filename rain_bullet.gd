class_name RainBullet
extends Node2D

signal caught
signal missed

const BULLET_TEX: Texture2D = preload("res://sprites/bulletSprite.png")

var _fall_speed: float = 125.0
var _ground_y: float = 300.0
var _target_soul: Node2D = null
var _catch_radius: float = 17.0
var _resolved: bool = false
var _sprite: Sprite2D = null

func setup(spawn_global: Vector2, fall_speed: float, ground_y: float, soul: Node2D) -> void:
	global_position = spawn_global
	_fall_speed = fall_speed
	_ground_y = ground_y
	_target_soul = soul

	_sprite = Sprite2D.new()
	_sprite.texture = BULLET_TEX
	_sprite.modulate = Color(0.35, 1.0, 0.95, 1.0)
	add_child(_sprite)

func _process(delta: float) -> void:
	if _resolved:
		return

	global_position.y += _fall_speed * delta

	# Check if the grounded heart caught the bullet
	if _target_soul != null and is_instance_valid(_target_soul):
		if global_position.distance_to(_target_soul.global_position) <= _catch_radius:
			_resolved = true
			caught.emit()
			_play_catch_pop()
			return

	# Bullet hit the ground -> deal damage
	if global_position.y >= _ground_y:
		_resolved = true
		missed.emit()
		queue_free()

func _play_catch_pop() -> void:
	if _sprite == null:
		queue_free()
		return
	var pop_tween: Tween = create_tween().set_parallel(true)
	pop_tween.tween_property(_sprite, "scale", Vector2(1.7, 1.7), 0.09).set_ease(Tween.EASE_OUT)
	pop_tween.tween_property(_sprite, "modulate:a", 0.0, 0.09)
	pop_tween.chain().tween_callback(queue_free)
