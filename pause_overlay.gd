class_name PauseOverlay
extends CanvasLayer

signal confirmed
signal closed

@export_file("*.tscn") var main_menu_scene: String = "res://main_menu.tscn"
@export var warning_title: String = "** WARNING **"
@export_multiline var confirm_message: String = "Are you sure you want to leave the game?\nAll progress will be lost."
@export var change_scene_on_confirm: bool = true
@export var allow_esc_toggle: bool = true

@onready var pause_panel: PanelContainer = $pausePanel
@onready var warning_label: Label = $pausePanel/VBoxContainer/warningLabel
@onready var confirm_label: Label = $pausePanel/VBoxContainer/confirmLabel
@onready var yes_button: Button = $pausePanel/VBoxContainer/buttonContainer/yesButton
@onready var no_button: Button = $pausePanel/VBoxContainer/buttonContainer/noButton

var is_open: bool = false
var is_animating: bool = false
var _saved_mouse_mode: Input.MouseMode = Input.MOUSE_MODE_VISIBLE
var _saved_focus_owner: Control = null

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	warning_label.text = warning_title
	confirm_label.text = confirm_message

	yes_button.pressed.connect(_on_confirm_pressed)
	no_button.pressed.connect(_on_cancel_pressed)

func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	if is_open:
		get_viewport().set_input_as_handled()
		close_pause()
	elif allow_esc_toggle and not get_tree().paused:
		get_viewport().set_input_as_handled()
		open_pause()

func toggle_pause() -> void:
	if is_animating:
		return
	if is_open:
		close_pause()
	else:
		open_pause()

func open_pause() -> void:
	if is_open or is_animating:
		return

	is_open = true
	is_animating = true

	_saved_mouse_mode = Input.mouse_mode
	_saved_focus_owner = get_viewport().gui_get_focus_owner()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true

	visible = true
	pause_panel.visible = true
	pause_panel.scale = Vector2.ONE

	await get_tree().process_frame
	if not is_inside_tree():
		return

	pause_panel.pivot_offset = pause_panel.size * 0.5
	pause_panel.scale = Vector2(0.02, 0.04)

	var open_tween: Tween = create_tween()
	open_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	open_tween.tween_property(pause_panel, "scale:x", 1.0, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	open_tween.tween_property(pause_panel, "scale:y", 1.0, 0.14).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	await open_tween.finished

	is_animating = false
	no_button.grab_focus()

func close_pause() -> void:
	if not is_open or is_animating:
		return

	is_animating = true
	pause_panel.pivot_offset = pause_panel.size * 0.5

	var close_tween: Tween = create_tween()
	close_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	close_tween.tween_property(pause_panel, "scale:y", 0.04, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	close_tween.tween_property(pause_panel, "scale:x", 0.0, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await close_tween.finished

	visible = false
	pause_panel.scale = Vector2.ONE
	is_open = false
	is_animating = false

	get_tree().paused = false
	Input.mouse_mode = _saved_mouse_mode

	if _saved_focus_owner != null and is_instance_valid(_saved_focus_owner) and _saved_focus_owner.is_visible_in_tree():
		_saved_focus_owner.grab_focus()
	_saved_focus_owner = null

	closed.emit()

func _on_cancel_pressed() -> void:
	close_pause()

func _on_confirm_pressed() -> void:
	if is_animating:
		return
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_saved_focus_owner = null
	confirmed.emit()

	if change_scene_on_confirm and main_menu_scene != "" and ResourceLoader.exists(main_menu_scene):
		get_tree().change_scene_to_file(main_menu_scene)
