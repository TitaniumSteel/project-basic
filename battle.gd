extends Node2D

enum State { STARTUP, PLAYER_TURN, SUBMENU, ENEMY_ACTION, ENEMY_TURN, VICTORY, DEFEAT }
enum Difficulty { SAFE_MODE, STANDARD, OVERCLOCK }

@export var enemy_id: String = "hypervisor"
@export var difficulty: Difficulty = Difficulty.STANDARD
@export var bgm_volume_db: float = -8.0
@export_file("*.tscn") var main_menu_scene: String = "res://main_menu.tscn"

@export_group("Turn Pacing")
@export_range(0.0, 2.5, 0.05) var player_turn_end_pause: float = 0.55
@export_range(0.0, 2.5, 0.05) var enemy_turn_end_pause: float = 0.70
@export_range(0.3, 2.0, 0.05) var enemy_action_flare_duration: float = 0.85

@export_group("Bullet Anti-Spawnkill")
@export var wall_camp_margin: float = 34.0
@export var anti_spawnkill_grace_time: float = 2.0

var _wall_camp_timer: float = 0.0
var _anti_spawnkill_disabled: bool = false

const BULLET_SCENE: PackedScene = preload("res://bullet.tscn")
const AUDIO_DIR: String = "res://audio/"
const HIGHSCORE_PATH: String = "user://highscores.cfg"
const CRACKED_HP_THRESHOLD: float = 0.4
const POST_WAVE_TAUNT_CHANCE: float = 0.45

const COLOR_HP_BOOST: Color = Color(0.22, 1.0, 0.38, 1.0)
const COLOR_SP_BOOST: Color = Color(0.0, 0.92, 0.85, 1.0)
const COLOR_HP_DAMAGE: Color = Color(1.0, 0.2, 0.24, 1.0)
const COLOR_SP_DRAIN: Color = Color(0.72, 0.24, 1.0, 1.0)
const COLOR_ENEMY_BUFF: Color = Color(1.0, 0.75, 0.18, 1.0)

var state: State = State.STARTUP

# Player runtime state (loaded from player.json)
var player_name: String = "USER"
var player_hp: int = 100
var player_max_hp: int = 100
var player_sp: int = 50
var player_max_sp: int = 50
var player_hp_regen_min: int = 1
var player_hp_regen_max: int = 3
var player_sp_regen_min: int = 1
var player_sp_regen_max: int = 3
var player_atk_min: int = 22
var player_atk_max: int = 30
var player_skill_ids: Array[String] = []
var player_inventory: Dictionary = {}

# Enemy runtime state (loaded from enemies.json)
var enemy_data: Dictionary = {}
var enemy_meta: Dictionary = {}
var enemy_stats: Dictionary = {}
var enemy_sprites: Dictionary = {}
var enemy_name: String = "Unknown.exe"
var enemy_accent_color: String = "#ffaa00"
var enemy_hp: int = 200
var enemy_max_hp: int = 200
var enemy_sp: int = 40
var enemy_max_sp: int = 40
var enemy_sp_regen: int = 5
var enemy_skill_ids: Array[String] = []
var enemy_inventory: Dictionary = {}
var enemy_taunts: Array[String] = []
var enemy_arena_mode: String = "bullet_hell"
var enemy_arena_modes: Array[String] = []
var arena_mode_index: int = 0
var last_rain_x: float = -1.0
var enemy_obstacle_texture: Texture2D = null

# Per-wave combat modifiers & match score tracking
var enemy_atk_debuff: float = 1.0
var enemy_speed_debuff: float = 1.0
var enemy_debuff_turns: int = 0
var enemy_atk_buff: float = 1.0
var enemy_speed_buff: float = 1.0
var enemy_enraged: bool = false
var turns_taken: int = 0
var enemy_turns_taken: int = 0
var enemy_action_cooldown: int = 0
var hits_taken: int = 0
var items_used: int = 0
var skills_used: int = 0
var last_flappy_gap_y: float = -1.0

var enemy_base_scale: Vector2 = Vector2.ONE
var enemy_base_pos: Vector2 = Vector2.ZERO
var center_stage_base_pos: Vector2 = Vector2.ZERO
var _shake_strength: float = 0.0
var _screen_flash: ColorRect = null

var sfx_cache: Dictionary = {}
var bgm_player: AudioStreamPlayer = AudioStreamPlayer.new()

# Node references matched to battle.tscn
@onready var center_stage: Node2D = $centerStage
@onready var enemy_sprite: Sprite2D = $centerStage/enemySprite
@onready var battle_ui: CanvasLayer = $battleUI
@onready var bullet_arena: Node2D = $battleUI/screenMargin/mainLayout/arenaPanel/bulletArena
@onready var bullet_container: Node2D = $battleUI/screenMargin/mainLayout/arenaPanel/bulletArena/bulletContainer
@onready var player_soul: PlayerSoul = $battleUI/screenMargin/mainLayout/arenaPanel/bulletArena/playerSoul

@onready var enemy_name_label: Label = $battleUI/screenMargin/mainLayout/enemyNameLabel
@onready var top_bar: HBoxContainer = $battleUI/screenMargin/mainLayout/topBar
@onready var enemy_hp_label: Label = $battleUI/screenMargin/mainLayout/topBar/enemySection/enemyHPPanel/VBoxContainer/enemyHPLabel
@onready var enemy_hp_bar: ProgressBar = $battleUI/screenMargin/mainLayout/topBar/enemySection/enemyHPPanel/VBoxContainer/enemyHPBar

@onready var esc_button: Button = $battleUI/screenMargin/mainLayout/topBar/buttons/escButton
@onready var f5_button: Button = $battleUI/screenMargin/mainLayout/topBar/buttons/F5Button

@onready var center_spacer: Control = $battleUI/screenMargin/mainLayout/center
@onready var arena_panel: PanelContainer = $battleUI/screenMargin/mainLayout/arenaPanel
@onready var bottom_bar: HBoxContainer = $battleUI/screenMargin/mainLayout/bottomBar

@onready var atk_button: Button = $battleUI/screenMargin/mainLayout/bottomBar/actionColumn/atkButton
@onready var cmd_button: Button = $battleUI/screenMargin/mainLayout/bottomBar/actionColumn/cmdButton
@onready var run_button: Button = $battleUI/screenMargin/mainLayout/bottomBar/actionColumn/runButton

@onready var player_stats_panel: PanelContainer = $battleUI/screenMargin/mainLayout/bottomBar/playerStatsPanel
@onready var hp_label: Label = $battleUI/screenMargin/mainLayout/bottomBar/playerStatsPanel/VBoxContainer/HPLabel
@onready var hp_bar: ProgressBar = $battleUI/screenMargin/mainLayout/bottomBar/playerStatsPanel/VBoxContainer/HPBar
@onready var sp_label: Label = $battleUI/screenMargin/mainLayout/bottomBar/playerStatsPanel/VBoxContainer/SPLabel
@onready var sp_bar: ProgressBar = $battleUI/screenMargin/mainLayout/bottomBar/playerStatsPanel/VBoxContainer/SPBar

@onready var terminal_log: RichTextLabel = $battleUI/screenMargin/mainLayout/bottomBar/terminalPanel/terminalLog
@onready var sub_menu_scroll: ScrollContainer = $battleUI/screenMargin/mainLayout/bottomBar/terminalPanel/subMenuScroll
@onready var sub_menu_list: VBoxContainer = $battleUI/screenMargin/mainLayout/bottomBar/terminalPanel/subMenuScroll/subMenuList
@onready var attack_minigame: AttackMinigame = $battleUI/screenMargin/mainLayout/bottomBar/terminalPanel/attackMinigame
@onready var pause_overlay: PauseOverlay = $pauseOverlay
@onready var restart_overlay: PauseOverlay = $restartOverlay

# Win / Lose results screen nodes
@onready var win_screen: CanvasLayer = $winScreen
@onready var win_panel: PanelContainer = $winScreen/screenMargin/winPanel
@onready var win_title_label: Label = $winScreen/screenMargin/winPanel/mainOverlay/winLabel
@onready var win_points_col: RichTextLabel = $winScreen/screenMargin/winPanel/mainOverlay/pointTallyLabel/point
@onready var win_reason_col: RichTextLabel = $winScreen/screenMargin/winPanel/mainOverlay/pointTallyLabel/reason
@onready var win_total_points_label: Label = $winScreen/screenMargin/winPanel/mainOverlay/totalPointsLabel
@onready var win_retry_button: Button = $winScreen/screenMargin/winPanel/mainOverlay/buttonContainer/retryButton
@onready var win_quit_button: Button = $winScreen/screenMargin/winPanel/mainOverlay/buttonContainer/quitButton

var wave_timer: Timer = Timer.new()
var spawn_timer: Timer = Timer.new()

func _ready() -> void:
	center_stage_base_pos = center_stage.position
	enemy_base_pos = enemy_sprite.position
	_setup_screen_flash()
	_setup_win_screen()

	GameData.ensure_loaded(true)
	_load_player_from_json()
	_load_enemy_from_json(enemy_id)

	add_child(bgm_player)

	wave_timer.one_shot = true
	wave_timer.timeout.connect(_on_wave_ended)
	add_child(wave_timer)

	spawn_timer.timeout.connect(_on_spawn_tick)
	add_child(spawn_timer)

	atk_button.pressed.connect(_on_atk_pressed)
	cmd_button.pressed.connect(_on_cmd_pressed)
	run_button.pressed.connect(_on_run_pressed)
	f5_button.pressed.connect(_on_f5_pressed)
	esc_button.pressed.connect(_on_esc_pressed)
	pause_overlay.closed.connect(_restore_ui_focus)
	restart_overlay.closed.connect(_restore_ui_focus)
	restart_overlay.confirmed.connect(_restart)
	player_soul.hit_by_bullet.connect(_on_player_hit)
	player_soul.flapped.connect(func() -> void: _play_sfx("flappy_flap", -6.0, 0.08))

	for btn: Button in [atk_button, cmd_button, run_button, esc_button, f5_button, win_retry_button, win_quit_button]:
		btn.mouse_entered.connect(_on_ui_hover)
		btn.focus_entered.connect(_on_ui_hover)

	arena_panel.clip_contents = true
	attack_minigame.visible = false
	arena_panel.clip_contents = true
	attack_minigame.visible = false

	terminal_log.bbcode_enabled = true
	terminal_log.scroll_following = true
	terminal_log.mouse_filter = Control.MOUSE_FILTER_STOP
	sub_menu_scroll.visible = false
	bullet_arena.visible = false
	arena_panel.visible = false
	center_spacer.visible = true

	_update_ui()
	_play_startup_animation()

func _process(delta: float) -> void:
	if _shake_strength > 0.05:
		var shake_offset: Vector2 = Vector2(
			randf_range(-_shake_strength, _shake_strength),
			randf_range(-_shake_strength, _shake_strength)
		)
		battle_ui.offset = shake_offset
		center_stage.position = center_stage_base_pos + shake_offset
		_shake_strength = lerpf(_shake_strength, 0.0, minf(1.0, 14.0 * delta))
	elif _shake_strength > 0.0 or battle_ui.offset != Vector2.ZERO:
		_shake_strength = 0.0
		battle_ui.offset = Vector2.ZERO
		center_stage.position = center_stage_base_pos
	if state == State.ENEMY_TURN and enemy_arena_mode == "bullet_hell" and not _anti_spawnkill_disabled:
		_update_wall_camp_timer(delta)

func _update_wall_camp_timer(delta: float) -> void:
	var rect: Rect2 = arena_panel.get_global_rect()
	var pos: Vector2 = player_soul.global_position

	var near_wall: bool = (
		(pos.x - rect.position.x) <= wall_camp_margin
		or (rect.end.x - pos.x) <= wall_camp_margin
		or (pos.y - rect.position.y) <= wall_camp_margin
		or (rect.end.y - pos.y) <= wall_camp_margin
	)

	if near_wall:
		_wall_camp_timer += delta
		if _wall_camp_timer >= anti_spawnkill_grace_time:
			_anti_spawnkill_disabled = true
			log_sys("[color=#ffaa55]WARN: Edge safety disabled — stop hugging the walls![/color]")
	else:
		# Slow decay so oscillating slightly off the wall can't reset the timer infinitely
		_wall_camp_timer = maxf(0.0, _wall_camp_timer - delta * 0.5)

# --- FOCUS & PACING HELPERS ---
func _restore_ui_focus(preferred: Control = null) -> void:
	if state == State.ENEMY_TURN or state == State.ENEMY_ACTION or state == State.STARTUP:
		_release_ui_focus()
		return

	if preferred != null and is_instance_valid(preferred) and preferred.is_visible_in_tree():
		if not (preferred is BaseButton and (preferred as BaseButton).disabled):
			preferred.grab_focus()
			return

	var current: Control = get_viewport().gui_get_focus_owner()
	if state == State.PLAYER_TURN:
		if current in [atk_button, cmd_button, run_button] and current.is_visible_in_tree() and not (current as BaseButton).disabled:
			return
		atk_button.grab_focus()
	elif state == State.SUBMENU:
		if current != null and current.get_parent() == sub_menu_list and current.is_visible_in_tree():
			return
		for child: Node in sub_menu_list.get_children():
			if child is Button and not (child as Button).disabled:
				(child as Button).grab_focus()
				return
		atk_button.grab_focus()
	elif state == State.VICTORY or state == State.DEFEAT:
		if win_screen.visible:
			if current in [win_retry_button, win_quit_button]:
				return
			win_retry_button.grab_focus()

func _wait_turn_pause(duration: float) -> bool:
	if duration <= 0.0:
		return is_inside_tree()
	await get_tree().create_timer(duration).timeout
	return is_inside_tree()

# --- WIN / LOSE SCREEN & SCORE CALCULATION ---
func _setup_win_screen() -> void:
	win_screen.layer = 5
	win_screen.visible = false

	win_points_col.bbcode_enabled = true
	win_reason_col.bbcode_enabled = true
	win_points_col.fit_content = true
	win_reason_col.fit_content = true
	win_points_col.autowrap_mode = TextServer.AUTOWRAP_OFF
	win_reason_col.autowrap_mode = TextServer.AUTOWRAP_OFF

	win_retry_button.pressed.connect(_on_win_retry_pressed)
	win_quit_button.pressed.connect(_on_win_quit_pressed)

func _on_win_retry_pressed() -> void:
	_play_sfx("ui_select")
	get_tree().paused = false
	get_tree().reload_current_scene()

func _on_win_quit_pressed() -> void:
	_play_sfx("ui_back")
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if main_menu_scene != "" and ResourceLoader.exists(main_menu_scene):
		get_tree().change_scene_to_file(main_menu_scene)
	else:
		push_warning("Battle: Main menu scene not found at " + main_menu_scene)

func _calculate_expected_turns() -> int:
	var avg_atk: float = maxf(1.0, float(player_atk_min + player_atk_max) * 0.5)
	var hp_turns: float = float(enemy_max_hp) / (avg_atk * 0.88)
	var sp_turns: float = float(enemy_max_sp) / 45.0

	var diff_mult: float = 1.0
	match difficulty:
		Difficulty.SAFE_MODE:
			diff_mult = 0.90
		Difficulty.OVERCLOCK:
			diff_mult = 1.15

	return maxi(3, int(round((hp_turns + sp_turns) * diff_mult)))

func _calculate_match_score(did_win: bool) -> Dictionary:
	var expected_turns: int = _calculate_expected_turns()
	var breakdown: Array[Dictionary] = []

	if did_win:
		breakdown.append({"pts": 1000, "desc": "Terminated %s" % enemy_name})
	else:
		var dmg_ratio: float = clampf(1.0 - (float(enemy_hp) / float(maxi(1, enemy_max_hp))), 0.0, 1.0)
		var dmg_pct: int = int(round(dmg_ratio * 100.0))
		breakdown.append({"pts": int(round(dmg_ratio * 400.0)), "desc": "Boss HP depleted (%d%%)" % dmg_pct})
		breakdown.append({"pts": -200, "desc": "System crashed"})

	if hits_taken == 0:
		breakdown.append({"pts": 1000 if did_win else 0, "desc": "No hits"})
	else:
		var hit_word: String = "time" if hits_taken == 1 else "times"
		breakdown.append({"pts": -hits_taken * 25, "desc": "Hit %d %s" % [hits_taken, hit_word]})

	if items_used == 0:
		breakdown.append({"pts": 500 if did_win else 0, "desc": "No items used"})
	else:
		var item_word: String = "item" if items_used == 1 else "items"
		breakdown.append({"pts": -items_used * 50, "desc": "Used %d %s" % [items_used, item_word]})

	if skills_used == 0:
		breakdown.append({"pts": 200 if did_win else 0, "desc": "Basic attacks only" if did_win else "No skills used"})
	else:
		var skill_pts: int = mini(300, skills_used * 50)
		var skill_word: String = "skill" if skills_used == 1 else "skills"
		breakdown.append({"pts": skill_pts, "desc": "Tactical commands (%d %s)" % [skills_used, skill_word]})

	var turn_word: String = "turn" if turns_taken == 1 else "turns"
	if did_win:
		var diff_turns: int = expected_turns - turns_taken
		if diff_turns > 0:
			breakdown.append({
				"pts": diff_turns * 150,
				"desc": "Won in %d %s (expected turns: %d)" % [turns_taken, turn_word, expected_turns]
			})
		elif diff_turns == 0:
			breakdown.append({
				"pts": 100,
				"desc": "Won on par in %d %s (expected turns: %d)" % [turns_taken, turn_word, expected_turns]
			})
		else:
			var over_penalty: int = maxi(-300, diff_turns * 30)
			breakdown.append({
				"pts": over_penalty,
				"desc": "Won in %d %s (expected turns: %d)" % [turns_taken, turn_word, expected_turns]
			})
	else:
		breakdown.append({
			"pts": turns_taken * 25,
			"desc": "Survived %d %s (expected turns: %d)" % [turns_taken, turn_word, expected_turns]
		})

	match difficulty:
		Difficulty.SAFE_MODE:
			breakdown.append({"pts": -200, "desc": "Safe mode"})
		Difficulty.STANDARD:
			breakdown.append({"pts": 0, "desc": "Standard mode"})
		Difficulty.OVERCLOCK:
			breakdown.append({"pts": 500, "desc": "Overclock mode"})

	if did_win:
		if player_hp >= player_max_hp:
			breakdown.append({"pts": 300, "desc": "Full HP finish"})
		elif player_hp <= int(float(player_max_hp) * 0.2):
			breakdown.append({"pts": 200, "desc": "Clutch survival (%d HP left)" % player_hp})

	breakdown.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["pts"]) > int(b["pts"])
	)

	var total: int = 0
	for row: Dictionary in breakdown:
		total += int(row["pts"])
	total = maxi(100 if did_win else 0, total)

	var hs_result: Dictionary = _check_and_save_highscore(total)
	return {
		"total": total,
		"breakdown": breakdown,
		"is_new_hs": bool(hs_result["is_new"]),
		"best_hs": int(hs_result["best"])
	}

func _check_and_save_highscore(score: int) -> Dictionary:
	var cfg: ConfigFile = ConfigFile.new()
	cfg.load(HIGHSCORE_PATH)
	var key: String = enemy_id
	var prev_best: int = int(cfg.get_value("highscores", key, 0))
	var is_new: bool = score > prev_best and score > 0
	var best: int = maxi(prev_best, score)
	if is_new:
		cfg.set_value("highscores", key, best)
		cfg.save(HIGHSCORE_PATH)
	return {"is_new": is_new, "best": best}

func _render_score_columns(rows: Array[Dictionary], count: int) -> void:
	var pts_lines: PackedStringArray = PackedStringArray()
	var reason_lines: PackedStringArray = PackedStringArray()

	for i: int in range(mini(count, rows.size())):
		var row: Dictionary = rows[i]
		var pts: int = int(row["pts"])
		var desc: String = str(row["desc"])
		var pts_str: String = ""
		var color_hex: String = "#cccccc"
		if pts > 0:
			pts_str = "+%d" % pts
			color_hex = "#55ff55"
		elif pts < 0:
			pts_str = "%d" % pts
			color_hex = "#ff5555"
		else:
			pts_str = "0"

		pts_lines.append("[color=%s]%s[/color]" % [color_hex, pts_str])
		reason_lines.append(desc)

	win_points_col.text = "\n".join(pts_lines)
	win_reason_col.text = "\n".join(reason_lines)

func _show_results_screen(did_win: bool) -> void:
	var result: Dictionary = _calculate_match_score(did_win)
	var rows: Array[Dictionary] = result["breakdown"] as Array[Dictionary]
	var total_pts: int = int(result["total"])
	var is_new_hs: bool = bool(result["is_new_hs"])
	var best_hs: int = int(result["best_hs"])

	win_title_label.text = "\n** VICTORY **" if did_win else "\n** DEFEAT **"
	win_title_label.modulate = Color(0.55, 1.0, 0.55, 1.0) if did_win else Color(1.0, 0.4, 0.4, 1.0)
	win_points_col.text = ""
	win_reason_col.text = ""
	win_total_points_label.text = ""
	win_total_points_label.modulate = Color.WHITE

	win_screen.visible = true
	win_panel.visible = true
	win_panel.scale = Vector2.ONE

	await get_tree().process_frame
	if not is_inside_tree():
		return

	_play_sfx("arena_open")
	win_panel.pivot_offset = win_panel.size * 0.5
	win_panel.scale = Vector2(0.02, 0.04)

	var open_tween: Tween = create_tween()
	open_tween.tween_property(win_panel, "scale:x", 1.0, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	open_tween.tween_property(win_panel, "scale:y", 1.0, 0.16).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	await open_tween.finished
	if not is_inside_tree():
		return

	win_retry_button.grab_focus()

	for i: int in range(rows.size()):
		_render_score_columns(rows, i + 1)
		_play_sfx("boot_beep", -5.0, 0.05)
		await get_tree().create_timer(0.14).timeout
		if not is_inside_tree():
			return

	var suffix: String = " (New HS!)" if is_new_hs else " (HS: %d)" % best_hs
	if total_pts > 0:
		_play_sfx("hp_fill", -4.0)
		var count_tween: Tween = create_tween()
		count_tween.tween_method(
			func(val: int) -> void: win_total_points_label.text = "Points: %d" % val,
			0,
			total_pts,
			0.45
		).set_ease(Tween.EASE_OUT)
		await count_tween.finished
		if not is_inside_tree():
			return
	win_total_points_label.text = "Points: %d%s" % [total_pts, suffix]
	if is_new_hs:
		win_total_points_label.modulate = Color(1.0, 0.92, 0.35, 1.0)
		_play_sfx("ui_select")

# --- SCREEN SHAKE & COLOR FLARE EFFECTS ---
func _setup_screen_flash() -> void:
	_screen_flash = ColorRect.new()
	_screen_flash.name = "itemFlashOverlay"
	_screen_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_flash.color = Color(1.0, 1.0, 1.0, 0.0)
	battle_ui.add_child(_screen_flash)

func _trigger_screen_shake(damage: int) -> void:
	var intensity: float = clampf(float(damage) * 0.65, 3.0, 18.0)
	_shake_strength = maxf(_shake_strength, intensity)

func _play_quick_damage_flash(tint: Color, target_bar: ProgressBar) -> void:
	if _screen_flash != null:
		_screen_flash.color = Color(tint.r, tint.g, tint.b, 0.28)
		var screen_tween: Tween = create_tween()
		screen_tween.tween_property(_screen_flash, "color:a", 0.0, 0.28).set_ease(Tween.EASE_OUT)

	player_stats_panel.modulate = tint.lerp(Color.WHITE, 0.35)
	if target_bar != null:
		target_bar.modulate = tint * 1.3

	var ui_tween: Tween = create_tween().set_parallel(true)
	ui_tween.tween_property(player_stats_panel, "modulate", Color.WHITE, 0.30).set_ease(Tween.EASE_OUT)
	if target_bar != null:
		ui_tween.tween_property(target_bar, "modulate", Color.WHITE, 0.30).set_ease(Tween.EASE_OUT)

func _play_player_item_flash(item_type: String) -> void:
	var tint: Color = COLOR_HP_BOOST if item_type == "heal_hp" else COLOR_SP_BOOST
	var target_bar: ProgressBar = hp_bar if item_type == "heal_hp" else sp_bar

	if _screen_flash != null:
		_screen_flash.color = Color(tint.r, tint.g, tint.b, 0.28)
		var screen_tween: Tween = create_tween()
		screen_tween.tween_property(_screen_flash, "color:a", 0.0, 0.42).set_ease(Tween.EASE_OUT)

	player_stats_panel.modulate = tint.lerp(Color.WHITE, 0.25)
	target_bar.modulate = tint * 1.35

	var ui_tween: Tween = create_tween().set_parallel(true)
	ui_tween.tween_property(player_stats_panel, "modulate", Color.WHITE, 0.48).set_ease(Tween.EASE_OUT)
	ui_tween.tween_property(target_bar, "modulate", Color.WHITE, 0.48).set_ease(Tween.EASE_OUT)

# M-shaped double-flare curve: 0.0 -> 1.0 (peak 1) -> 0.35 (blended dip) -> 1.0 (peak 2) -> 0.0
func _play_enemy_action_flare(flare_color: Color, flash_screen: bool = false, target_bar: ProgressBar = null) -> void:
	var dur: float = maxf(0.3, enemy_action_flare_duration)
	var bright_color: Color = Color(
		minf(1.45, flare_color.r * 1.25),
		minf(1.45, flare_color.g * 1.25),
		minf(1.45, flare_color.b * 1.25),
		1.0
	)

	var apply_intensity: Callable = func(intensity: float) -> void:
		enemy_sprite.modulate = Color.WHITE.lerp(bright_color, intensity)
		enemy_sprite.scale = Vector2(
			enemy_base_scale.x * (1.0 - 0.04 * intensity),
			enemy_base_scale.y * (1.0 + 0.07 * intensity)
		)
		if flash_screen and _screen_flash != null:
			_screen_flash.color = Color(flare_color.r, flare_color.g, flare_color.b, 0.32 * intensity)
		if target_bar != null:
			player_stats_panel.modulate = Color.WHITE.lerp(flare_color, 0.55 * intensity)
			target_bar.modulate = Color.WHITE.lerp(bright_color, intensity)

	var flare_tween: Tween = create_tween()
	flare_tween.tween_method(apply_intensity, 0.0, 1.0, dur * 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	flare_tween.tween_method(apply_intensity, 1.0, 0.35, dur * 0.20).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	flare_tween.tween_method(apply_intensity, 0.35, 1.0, dur * 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	flare_tween.tween_method(apply_intensity, 1.0, 0.0, dur * 0.36).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await flare_tween.finished

	if not is_inside_tree():
		return
	enemy_sprite.modulate = Color.WHITE
	enemy_sprite.scale = enemy_base_scale
	if _screen_flash != null:
		_screen_flash.color.a = 0.0
	player_stats_panel.modulate = Color.WHITE
	if target_bar != null:
		target_bar.modulate = Color.WHITE

# --- JSON LOADING ---
func _get_diff_key() -> String:
	match difficulty:
		Difficulty.SAFE_MODE:
			return "SAFE_MODE"
		Difficulty.OVERCLOCK:
			return "OVERCLOCK"
		_:
			return "STANDARD"

func _get_diff_cfg() -> Dictionary:
	return GameData.get_difficulty(_get_diff_key())

func _load_player_from_json() -> void:
	var p: Dictionary = GameData.player
	player_name = str(p.get("name", "USER"))
	player_max_hp = int(p.get("max_hp", 100))
	player_hp = player_max_hp
	player_max_sp = int(p.get("max_sp", 50))
	player_sp = player_max_sp
	player_hp_regen_min = int(p.get("hp_regen_min", 1))
	player_hp_regen_max = int(p.get("hp_regen_max", 3))
	player_sp_regen_min = int(p.get("sp_regen_min", 1))
	player_sp_regen_max = int(p.get("sp_regen_max", 3))
	player_atk_min = int(p.get("atk_min", 22))
	player_atk_max = int(p.get("atk_max", 30))

	player_skill_ids.clear()
	var raw_skills: Variant = p.get("skills", [])
	if raw_skills is Array:
		for s: Variant in (raw_skills as Array):
			player_skill_ids.append(str(s))

	player_inventory.clear()
	var raw_items: Variant = p.get("items", {})
	if raw_items is Dictionary:
		for k: Variant in (raw_items as Dictionary).keys():
			player_inventory[str(k)] = int((raw_items as Dictionary)[k])

func _load_enemy_from_json(id: String) -> void:
	enemy_data = GameData.get_enemy(id)
	enemy_meta = enemy_data.get("meta", {}) as Dictionary
	enemy_stats = enemy_data.get("stats", {}) as Dictionary
	enemy_name = str(enemy_data.get("name", "Unknown.exe"))
	enemy_accent_color = str(enemy_meta.get("accent_color", "#ffaa00"))
	enemy_arena_mode = str(enemy_meta.get("arena_mode", "bullet_hell"))
	
	enemy_arena_modes.clear()
	arena_mode_index = 0
	var raw_modes: Variant = enemy_meta.get("arena_modes", [])
	if raw_modes is Array and not (raw_modes as Array).is_empty():
		for m: Variant in (raw_modes as Array):
			enemy_arena_modes.append(str(m))
	else:
		enemy_arena_modes.append(enemy_arena_mode)
	enemy_arena_mode = enemy_arena_modes[0]

	var cfg: Dictionary = _get_diff_cfg()
	var base_hp: int = int(enemy_stats.get("max_hp", 200))
	enemy_max_hp = int(round(float(base_hp) * float(cfg.get("enemy_hp_mult", 1.0))))
	enemy_hp = enemy_max_hp
	enemy_max_sp = int(enemy_stats.get("max_sp", 40))
	enemy_sp = enemy_max_sp
	enemy_sp_regen = int(enemy_stats.get("sp_regen", 5))

	enemy_sprites.clear()
	var raw_sprites: Variant = enemy_meta.get("sprites", {})
	if raw_sprites is Dictionary:
		for key_var: Variant in (raw_sprites as Dictionary).keys():
			var state_key: String = str(key_var)
			var path: String = str((raw_sprites as Dictionary)[key_var])
			if path != "" and ResourceLoader.exists(path):
				var loaded_tex: Texture2D = load(path) as Texture2D
				if loaded_tex != null:
					enemy_sprites[state_key] = loaded_tex

	if not enemy_sprites.has("idle"):
		var fallback_path: String = str(enemy_meta.get("sprite_path", ""))
		if fallback_path != "" and ResourceLoader.exists(fallback_path):
			var tex: Texture2D = load(fallback_path) as Texture2D
			if tex != null:
				enemy_sprites["idle"] = tex
		elif enemy_sprite.texture != null:
			enemy_sprites["idle"] = enemy_sprite.texture

	_set_enemy_sprite_state("idle")

	var scale_arr: Variant = enemy_meta.get("sprite_scale", [1.0, 1.0])
	if scale_arr is Array and (scale_arr as Array).size() >= 2:
		var arr: Array = scale_arr as Array
		enemy_base_scale = Vector2(float(arr[0]), float(arr[1]))
	else:
		enemy_base_scale = enemy_sprite.scale
	enemy_sprite.scale = enemy_base_scale

	enemy_obstacle_texture = null
	var obs_path: String = str(enemy_meta.get("obstacle_texture", ""))
	if obs_path != "" and ResourceLoader.exists(obs_path):
		enemy_obstacle_texture = load(obs_path) as Texture2D

	enemy_taunts.clear()
	var raw_taunts: Variant = enemy_data.get("taunts", ["..."])
	if raw_taunts is Array:
		for t: Variant in (raw_taunts as Array):
			enemy_taunts.append(str(t))

	enemy_skill_ids.clear()
	var raw_skills: Variant = enemy_data.get("skills", [])
	if raw_skills is Array:
		for s: Variant in (raw_skills as Array):
			enemy_skill_ids.append(str(s))

	enemy_inventory.clear()
	var raw_items: Variant = enemy_data.get("items", {})
	if raw_items is Dictionary:
		for k: Variant in (raw_items as Dictionary).keys():
			enemy_inventory[str(k)] = int((raw_items as Dictionary)[k])

# --- ENEMY SPRITE STATE & HURT ANIMATION ---
func _is_enemy_cracked() -> bool:
	return enemy_hp > 0 and (float(enemy_hp) / float(maxi(1, enemy_max_hp))) < CRACKED_HP_THRESHOLD

func _get_enemy_sprite_texture(state_key: String) -> Texture2D:
	if enemy_sprites.has(state_key):
		return enemy_sprites[state_key] as Texture2D
	if state_key == "hurt_cracked":
		if enemy_sprites.has("hurt"):
			return enemy_sprites["hurt"] as Texture2D
		if enemy_sprites.has("cracked"):
			return enemy_sprites["cracked"] as Texture2D
	if enemy_sprites.has("idle"):
		return enemy_sprites["idle"] as Texture2D
	return enemy_sprite.texture

func _set_enemy_sprite_state(state_key: String) -> void:
	var tex: Texture2D = _get_enemy_sprite_texture(state_key)
	if tex != null:
		enemy_sprite.texture = tex

func _play_enemy_hurt_animation(use_cracked_hurt: bool) -> void:
	var hurt_key: String = "hurt_cracked" if use_cracked_hurt else "hurt"
	_set_enemy_sprite_state(hurt_key)

	enemy_sprite.position = enemy_base_pos
	enemy_sprite.scale = enemy_base_scale

	var impact_tween: Tween = create_tween().set_parallel(true)
	impact_tween.tween_property(enemy_sprite, "modulate", Color(1.0, 0.35, 0.35, 1.0), 0.05)
	impact_tween.tween_property(
		enemy_sprite,
		"scale",
		Vector2(enemy_base_scale.x * 1.12, enemy_base_scale.y * 0.88),
		0.06
	)

	var shake_tween: Tween = create_tween()
	shake_tween.tween_property(enemy_sprite, "position", enemy_base_pos + Vector2(12.0, -3.0), 0.04)
	shake_tween.tween_property(enemy_sprite, "position", enemy_base_pos + Vector2(-10.0, 2.0), 0.05)
	shake_tween.tween_property(enemy_sprite, "position", enemy_base_pos + Vector2(7.0, -1.0), 0.05)
	shake_tween.tween_property(enemy_sprite, "position", enemy_base_pos + Vector2(-4.0, 0.0), 0.05)
	shake_tween.tween_property(enemy_sprite, "position", enemy_base_pos, 0.05)

	await shake_tween.finished
	if not is_inside_tree():
		return

	var recover_tween: Tween = create_tween().set_parallel(true)
	recover_tween.tween_property(enemy_sprite, "modulate", Color.WHITE, 0.12)
	recover_tween.tween_property(enemy_sprite, "scale", enemy_base_scale, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await recover_tween.finished

	if enemy_hp > 0:
		_set_enemy_sprite_state("cracked" if _is_enemy_cracked() else "idle")

# --- BGM & AUDIO HELPERS ---
func _play_bgm(track_path: String) -> void:
	if track_path == "" or not ResourceLoader.exists(track_path):
		push_warning("BGM track not found: " + track_path)
		return
	var stream: AudioStream = load(track_path) as AudioStream
	if stream == null:
		return

	if stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true

	bgm_player.stream = stream
	bgm_player.volume_db = bgm_volume_db
	bgm_player.play()

func _stop_bgm(fade_time: float = 0.4) -> void:
	if not bgm_player.playing:
		return
	if fade_time <= 0.0:
		bgm_player.stop()
		return
	var fade_tween: Tween = create_tween()
	fade_tween.tween_property(bgm_player, "volume_db", -40.0, fade_time)
	fade_tween.tween_callback(bgm_player.stop)

func _load_sfx_stream(sfx_name: String) -> AudioStream:
	if sfx_name == "":
		return null
	if sfx_cache.has(sfx_name):
		return sfx_cache[sfx_name] as AudioStream
	var stream: AudioStream = null
	for ext: String in [".wav", ".ogg", ".mp3"]:
		var path: String = AUDIO_DIR + sfx_name + ext
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			break
	sfx_cache[sfx_name] = stream
	return stream

func _play_sfx(sfx_name: String, volume_db: float = 0.0, pitch_jitter: float = 0.0, fallback_sfx: String = "") -> void:
	var stream: AudioStream = _load_sfx_stream(sfx_name)
	if stream == null and fallback_sfx != "":
		stream = _load_sfx_stream(fallback_sfx)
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

func _on_ui_hover() -> void:
	if state in [State.PLAYER_TURN, State.SUBMENU, State.VICTORY, State.DEFEAT]:
		_play_sfx("ui_move", -4.0, 0.05)

func _on_f5_pressed() -> void:
	_play_sfx("ui_select")
	restart_overlay.open_pause()

func _on_esc_pressed() -> void:
	_play_sfx("ui_select")
	if pause_overlay != null:
		pause_overlay.open_pause()

func _restart() -> void:
	_play_sfx("ui_select")
	get_tree().reload_current_scene()

# --- STARTUP ANIMATION ---
func _play_startup_animation() -> void:
	state = State.STARTUP
	_set_actions_enabled(false)

	var cfg: Dictionary = _get_diff_cfg()
	var diff_label: String = str(cfg.get("label", "STANDARD"))

	enemy_name_label.modulate.a = 0.0
	top_bar.modulate.a = 0.0
	bottom_bar.modulate.a = 0.0
	enemy_sprite.modulate.a = 0.0
	enemy_sprite.scale = Vector2(enemy_base_scale.x * 1.8, 0.05)
	enemy_hp_bar.value = 0
	enemy_hp_label.text = "0/%d" % enemy_max_hp

	_play_sfx("boot_chime", 0.0, 0.0, "boot_beep")
	var bottom_tween: Tween = create_tween()
	bottom_tween.tween_property(bottom_bar, "modulate:a", 1.0, 0.25)
	await bottom_tween.finished

	var boot_lines: Array[String] = [
		"BIOS OK... Mounting C:\\BL\\",
		"Mode: [color=#ffff55]%s[/color]" % diff_label,
		"ALERT: Rogue process [color=%s]%s[/color] detected!" % [enemy_accent_color, enemy_name]
	]
	for line: String in boot_lines:
		log_sys(line)
		_play_sfx("boot_beep", -4.0, 0.04)
		await get_tree().create_timer(0.28).timeout

	_play_sfx("boss_appear")
	enemy_sprite.visible = true
	var boss_tween: Tween = create_tween().set_parallel(true)
	boss_tween.tween_property(enemy_sprite, "modulate:a", 1.0, 0.12)
	boss_tween.tween_property(enemy_sprite, "scale", enemy_base_scale, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	await boss_tween.finished

	var top_tween: Tween = create_tween().set_parallel(true)
	top_tween.tween_property(enemy_name_label, "modulate:a", 1.0, 0.2)
	top_tween.tween_property(top_bar, "modulate:a", 1.0, 0.2)
	top_tween.tween_method(_animate_enemy_hp_fill, 0, enemy_max_hp, 0.55).set_ease(Tween.EASE_OUT)
	_play_sfx("hp_fill")
	await top_tween.finished

	_update_ui()
	_play_bgm(str(enemy_meta.get("bgm_path", "")))
	log_sys("The fight begins! %s vs %s" % [player_name, enemy_name])
	_start_player_turn(false)

func _animate_enemy_hp_fill(val: int) -> void:
	enemy_hp_bar.value = val
	enemy_hp_label.text = "%d/%d" % [val, enemy_max_hp]

# --- ARENA STRETCH IN / OUT ---
func _animate_arena_open() -> void:
	arena_panel.pivot_offset = arena_panel.size * 0.5
	arena_panel.scale = Vector2(0.02, 0.04)

	var open_tween: Tween = create_tween()
	open_tween.tween_property(arena_panel, "scale:x", 1.0, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	open_tween.tween_property(arena_panel, "scale:y", 1.0, 0.14).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	await open_tween.finished

func _animate_arena_close() -> void:
	if not arena_panel.visible:
		return
	arena_panel.pivot_offset = arena_panel.size * 0.5

	var close_tween: Tween = create_tween()
	close_tween.tween_property(arena_panel, "scale:y", 0.04, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	close_tween.tween_property(arena_panel, "scale:x", 0.0, 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await close_tween.finished

	arena_panel.visible = false
	arena_panel.scale = Vector2.ONE

# --- UI UPDATES ---
func _update_ui() -> void:
	var cfg: Dictionary = _get_diff_cfg()
	var throttle_tag: String = "  [THROTTLED: %dT]" % enemy_debuff_turns if enemy_debuff_turns > 0 else ""
	enemy_name_label.text = "%s  [%s]%s" % [enemy_name, str(cfg.get("label", "STANDARD")), throttle_tag]
	enemy_hp_label.text = "%d/%d" % [enemy_hp, enemy_max_hp]
	enemy_hp_bar.max_value = enemy_max_hp
	enemy_hp_bar.value = enemy_hp

	hp_label.text = "HP %d/%d" % [player_hp, player_max_hp]
	hp_bar.max_value = player_max_hp
	hp_bar.value = player_hp

	sp_label.text = "SP %d/%d" % [player_sp, player_max_sp]
	sp_bar.max_value = player_max_sp
	sp_bar.value = player_sp

func _set_actions_enabled(enabled: bool) -> void:
	atk_button.disabled = not enabled
	cmd_button.disabled = not enabled
	run_button.disabled = not enabled

# --- LOGGING HELPERS ---
func log_bl(msg: String) -> void:
	_append_terminal_line("[color=#777777]C:\\BL>[/color] %s\n" % msg)

func log_taunt(msg: String) -> void:
	_append_terminal_line("[color=#777777]stdin :>[/color] [color=%s]%s:[/color] %s\n" % [enemy_accent_color, enemy_name, msg])

func log_stderr(msg: String) -> void:
	_append_terminal_line("[color=#ff5555]stderr :>[/color] %s\n" % msg)

func log_sys(msg: String) -> void:
	_append_terminal_line("[color=#55ffff]SYS>[/color] %s\n" % msg)

func _append_terminal_line(bbcode_line: String) -> void:
	terminal_log.append_text(bbcode_line)
	terminal_log.scroll_following = true
	_scroll_terminal_to_bottom.call_deferred()

func _scroll_terminal_to_bottom() -> void:
	if not is_instance_valid(terminal_log):
		return
	var line_count: int = terminal_log.get_line_count()
	if line_count > 0:
		terminal_log.scroll_to_line(line_count - 1)
	var vbar: VScrollBar = terminal_log.get_v_scroll_bar()
	if vbar != null:
		vbar.value = vbar.max_value

func _format_log(template: String, user_str: String, target_str: String, val_str: String) -> String:
	return template.replace("{user}", user_str).replace("{target}", target_str).replace("{value}", val_str)

# --- PLAYER TURN ---
func _start_player_turn(after_wave: bool = false) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	state = State.PLAYER_TURN
	bullet_arena.visible = false
	arena_panel.visible = false
	arena_panel.scale = Vector2.ONE
	center_spacer.visible = true

	if _is_enemy_cracked():
		_set_enemy_sprite_state("cracked")
	elif after_wave and enemy_sprites.has("taunt") and randf() < POST_WAVE_TAUNT_CHANCE:
		_set_enemy_sprite_state("taunt")
	else:
		_set_enemy_sprite_state("idle")

	if not enemy_sprite.visible:
		enemy_sprite.modulate.a = 0.0
		enemy_sprite.visible = true
		var sprite_tween: Tween = create_tween()
		sprite_tween.tween_property(enemy_sprite, "modulate:a", 1.0, 0.15)

	sub_menu_scroll.visible = false
	terminal_log.visible = true
	_set_actions_enabled(true)
	atk_button.grab_focus()

func _on_atk_pressed() -> void:
	if state != State.PLAYER_TURN and state != State.SUBMENU:
		return

	state = State.ENEMY_ACTION
	_set_actions_enabled(false)
	_close_submenu()
	_release_ui_focus()

	terminal_log.visible = false
	_play_sfx("ui_select")
	attack_minigame.start_minigame()

	var result: Array = await attack_minigame.attack_finished
	if not is_inside_tree():
		return

	terminal_log.visible = true
	turns_taken += 1

	var dmg_mult: float = float(result[0])
	var is_crit: bool = bool(result[1])
	var base_dmg: int = randi_range(player_atk_min, player_atk_max)
	var final_dmg: int = maxi(1, int(round(float(base_dmg) * dmg_mult)))

	if is_crit:
		_trigger_screen_shake(final_dmg)
		_apply_damage_to_enemy(final_dmg, "[color=#ffff55]CRITICAL![/color] Dealt [color=#55ff55]%d DMG[/color]" % final_dmg)
	else:
		_apply_damage_to_enemy(final_dmg, "You fought! Dealt [color=#55ff55]%d DMG[/color]" % final_dmg)

func _apply_damage_to_enemy(dmg: int, log_text: String) -> void:
	state = State.ENEMY_ACTION
	_set_actions_enabled(false)

	enemy_hp = maxi(0, enemy_hp - dmg)
	var cracked_now: bool = (float(enemy_hp) / float(maxi(1, enemy_max_hp))) < CRACKED_HP_THRESHOLD

	_play_sfx("player_atk", 0.0, 0.08)
	_update_ui()
	log_bl(log_text)

	await _play_enemy_hurt_animation(cracked_now)
	if not is_inside_tree():
		return

	var threshold: float = float(enemy_stats.get("enrage_threshold", 0.5))
	if not enemy_enraged and enemy_hp > 0 and enemy_hp <= int(float(enemy_max_hp) * threshold):
		enemy_enraged = true
		_play_sfx("enemy_enrage", 0.0, 0.0, "boss_appear")
		var enrage_msg: String = str(enemy_data.get("enrage_line", "WARN: %s CPU spiking to 99%%!" % enemy_name))
		log_sys("[color=#ff5555]%s[/color]" % enrage_msg)

	if enemy_hp <= 0:
		_win_battle()
	else:
		if not await _wait_turn_pause(player_turn_end_pause):
			return
		_start_enemy_turn()

func _on_cmd_pressed() -> void:
	if state != State.PLAYER_TURN and state != State.SUBMENU:
		return
	_play_sfx("ui_select")

	var options: Array[Dictionary] = []
	for sid: String in player_skill_ids:
		var skill: Dictionary = GameData.get_skill(sid)
		if skill.is_empty():
			continue

		var s_type: String = str(skill.get("type", ""))
		var display_name: String = str(skill.get("name", sid))

		# Automatically show 5T / 3T / 2T on debuff skills based on current difficulty
		if s_type == "debuff_enemy":
			display_name = "%s (%dT)" % [display_name, _get_debuff_duration(skill)]

		# Show [FREE] for Ping (analyze) and [XX SP] for everything else
		var cost_text: String = "FREE" if s_type == "analyze" else "%d SP" % int(skill.get("sp_cost", 0))

		options.append({
			"kind": "skill",
			"id": sid,
			"label": "> %s [%s]" % [display_name, cost_text]
		})
	options.append({"kind": "back", "id": "", "label": "< BACK"})
	_open_submenu(options)

func _on_run_pressed() -> void:
	if state != State.PLAYER_TURN and state != State.SUBMENU:
		return
	_play_sfx("ui_select")

	var options: Array[Dictionary] = []
	for item_id_var: Variant in player_inventory.keys():
		var item_id: String = str(item_id_var)
		var qty: int = int(player_inventory.get(item_id, 0))
		if qty <= 0:
			continue
		var item_def: Dictionary = GameData.get_item(item_id)
		if item_def.is_empty():
			continue
		options.append({
			"kind": "item",
			"id": item_id,
			"label": "> %s (%s) [x%d]" % [
				str(item_def.get("name", item_id)),
				str(item_def.get("description", "")),
				qty
			]
		})
	if options.is_empty():
		options.append({"kind": "none", "id": "", "label": "  (No executables remaining)"})
	options.append({"kind": "back", "id": "", "label": "< BACK"})
	_open_submenu(options)

func _open_submenu(options: Array[Dictionary]) -> void:
	state = State.SUBMENU
	terminal_log.visible = false
	sub_menu_scroll.visible = true
	sub_menu_scroll.scroll_vertical = 0
	terminal_log.mouse_filter = Control.MOUSE_FILTER_STOP

	for child: Node in sub_menu_list.get_children():
		sub_menu_list.remove_child(child)
		child.queue_free()

	var term_font: Font = terminal_log.get_theme_font("normal_font")
	var term_size: int = terminal_log.get_theme_font_size("normal_font_size")

	for opt: Dictionary in options:
		var btn: Button = Button.new()
		btn.text = str(opt["label"])
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.flat = true
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		if str(opt["kind"]) == "none":
			btn.disabled = true
		if term_font:
			btn.add_theme_font_override("font", term_font)
		if term_size > 0:
			btn.add_theme_font_size_override("font_size", term_size)
		btn.mouse_entered.connect(_on_ui_hover)
		btn.focus_entered.connect(_on_ui_hover)
		btn.pressed.connect(_on_submenu_choice.bind(opt))
		sub_menu_list.add_child(btn)

	for child: Node in sub_menu_list.get_children():
		if child is Button and not (child as Button).disabled:
			(child as Button).grab_focus()
			break

func _close_submenu() -> void:
	sub_menu_scroll.visible = false
	terminal_log.visible = true
	terminal_log.mouse_filter = Control.MOUSE_FILTER_STOP

func _on_submenu_choice(opt: Dictionary) -> void:
	var kind: String = str(opt.get("kind", "back"))
	var id: String = str(opt.get("id", ""))

	if kind == "back" or kind == "none":
		_play_sfx("ui_back")
		_close_submenu()
		state = State.PLAYER_TURN
		atk_button.grab_focus()
		return

	if kind == "skill":
		_execute_player_skill(id)
	elif kind == "item":
		_execute_player_item(id)

func _get_debuff_duration(skill: Dictionary) -> int:
	var base_turns: int = maxi(1, int(skill.get("turns", 3)))
	match difficulty:
		Difficulty.SAFE_MODE:
			return base_turns + 2
		Difficulty.OVERCLOCK:
			return maxi(1, base_turns - 1)
		_:
			return base_turns

func _tick_enemy_debuff() -> void:
	if enemy_debuff_turns <= 0:
		return
	enemy_debuff_turns -= 1
	if enemy_debuff_turns <= 0:
		enemy_atk_debuff = 1.0
		enemy_speed_debuff = 1.0
		log_sys("%s CPU throttle expired — speed & damage restored." % enemy_name)

func _execute_player_skill(skill_id: String) -> void:
	var skill: Dictionary = GameData.get_skill(skill_id)
	var s_type: String = str(skill.get("type", ""))
	var sfx: String = str(skill.get("sfx", "cmd_ping"))
	var tmpl: String = str(skill.get("log_message", "Used {user}'s skill!"))

	# Ping / analyze is completely free: 0 SP, no turn consumed, no skill-count farm
	if s_type == "analyze":
		_close_submenu()
		_play_sfx(sfx, 0.0, 0.0, "cmd_ping")
		var mode_str: String = "4-WAY BARRAGE"
		if enemy_arena_modes.size() > 1:
			mode_str = "DUAL CYCLE (LASERS / PACKET RAIN)"
		elif enemy_arena_mode == "flappy":
			mode_str = "FLAPPY CORRUPTION"
		var info: String = "%s | Speed %d%% | SP %d/%d" % [
			mode_str,
			int(round(_get_enrage_multiplier() * 100.0)),
			enemy_sp,
			enemy_max_sp
		]
		log_bl(_format_log(tmpl, player_name, enemy_name, info))
		state = State.PLAYER_TURN
		_restore_ui_focus(cmd_button)
		return

	var cost: int = int(skill.get("sp_cost", 0))
	if player_sp < cost:
		_play_sfx("ui_error", 0.0, 0.0, "ui_back")
		_close_submenu()
		log_sys("[color=#ff5555]ERR: Insufficient SP![/color]")
		state = State.PLAYER_TURN
		_restore_ui_focus(cmd_button)
		return

	player_sp -= cost
	_close_submenu()
	turns_taken += 1
	skills_used += 1

	if s_type == "damage":
		var dmg: int = int(skill.get("power", 30))
		var msg: String = _format_log(tmpl, player_name, enemy_name, str(dmg))
		_apply_damage_to_enemy(dmg, msg)
		return

	state = State.ENEMY_ACTION
	_set_actions_enabled(false)

	match s_type:
		"debuff_enemy":
			_play_sfx(sfx, 0.0, 0.0, "cmd_ping")
			var dur: int = _get_debuff_duration(skill)
			enemy_atk_debuff = float(skill.get("atk_mult", 0.5))
			enemy_speed_debuff = float(skill.get("speed_mult", 0.72))
			enemy_debuff_turns = dur
			log_bl(_format_log(tmpl, player_name, enemy_name, str(dur)))
		_:
			_play_sfx(sfx, 0.0, 0.0, "cmd_ping")
			log_bl(_format_log(tmpl, player_name, enemy_name, ""))

	_update_ui()
	if not await _wait_turn_pause(player_turn_end_pause):
		return
	_start_enemy_turn()

func _execute_player_item(item_id: String) -> void:
	var qty: int = int(player_inventory.get(item_id, 0))
	if qty <= 0:
		_play_sfx("ui_error", 0.0, 0.0, "ui_back")
		_close_submenu()
		state = State.PLAYER_TURN
		_restore_ui_focus(run_button)
		return

	state = State.ENEMY_ACTION
	_set_actions_enabled(false)

	var item_def: Dictionary = GameData.get_item(item_id)
	player_inventory[item_id] = qty - 1
	_close_submenu()
	turns_taken += 1
	items_used += 1

	var i_type: String = str(item_def.get("type", ""))
	var val: int = int(item_def.get("value", 0))
	var sfx: String = str(item_def.get("sfx", "item_heal"))
	var tmpl: String = str(item_def.get("log_message", "{user} used item."))

	_play_sfx(sfx, 0.0, 0.0, "item_heal" if i_type == "heal_hp" else "item_sp")
	match i_type:
		"heal_hp":
			player_hp = mini(player_max_hp, player_hp + val)
			_play_player_item_flash("heal_hp")
		"restore_sp":
			player_sp = mini(player_max_sp, player_sp + val)
			_play_player_item_flash("restore_sp")

	log_bl(_format_log(tmpl, player_name, enemy_name, str(val)))
	_update_ui()

	if not await _wait_turn_pause(player_turn_end_pause):
		return
	_start_enemy_turn()

func _release_ui_focus() -> void:
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN

# --- ENEMY SKILLS & ITEMS AI ---
func _try_enemy_skill_or_item() -> bool:
	enemy_sp = mini(enemy_max_sp, enemy_sp + enemy_sp_regen)

	# Turn 1 is always a guaranteed minigame wave
	if enemy_turns_taken <= 1:
		return false

	var enemy_hp_ratio: float = float(enemy_hp) / float(maxi(1, enemy_max_hp))
	var player_sp_ratio: float = float(player_sp) / float(maxi(1, player_max_sp))
	var is_debuffed: bool = enemy_atk_debuff < 0.99 or enemy_speed_debuff < 0.99
	var is_buffed: bool = enemy_atk_buff > 1.01 or enemy_speed_buff > 1.01

	# Collect available heal items and affordable skills by tactical role
	var heal_item_id: String = ""
	var sp_item_id: String = ""
	for item_id_var: Variant in enemy_inventory.keys():
		var item_id: String = str(item_id_var)
		if int(enemy_inventory.get(item_id, 0)) <= 0:
			continue
		var item_def: Dictionary = GameData.get_item(item_id)
		var i_type: String = str(item_def.get("type", ""))
		if i_type == "heal_hp" and heal_item_id == "":
			heal_item_id = item_id
		elif i_type == "restore_sp" and sp_item_id == "":
			sp_item_id = item_id

	var damage_skills: Array[String] = []
	var drain_skills: Array[String] = []
	var buff_skills: Array[String] = []
	var heal_skills: Array[String] = []
	var min_skill_cost: int = 9999

	for sid: String in enemy_skill_ids:
		var s_def: Dictionary = GameData.get_skill(sid)
		if s_def.is_empty():
			continue
		var cost: int = int(s_def.get("sp_cost", 0))
		min_skill_cost = mini(min_skill_cost, cost)
		if enemy_sp < cost:
			continue
		match str(s_def.get("type", "")):
			"damage":
				damage_skills.append(sid)
			"drain_sp":
				drain_skills.append(sid)
			"buff_self":
				buff_skills.append(sid)
			"heal":
				heal_skills.append(sid)

	# Respect cooldown between specials unless critically low and able to heal
	var emergency_heal_ready: bool = enemy_hp_ratio <= 0.22 and (heal_item_id != "" or not heal_skills.is_empty())
	if enemy_action_cooldown > 0 and not emergency_heal_ready:
		enemy_action_cooldown -= 1
		return false

	# 1. Survival: heal only when genuinely low (<= 32% HP)
	if enemy_hp_ratio <= 0.32 and (heal_item_id != "" or not heal_skills.is_empty()):
		var heal_chance: float = 0.80 if enemy_hp_ratio <= 0.20 else 0.50
		if randf() < heal_chance:
			enemy_action_cooldown = 2
			if heal_item_id != "":
				await _execute_enemy_item(heal_item_id, GameData.get_item(heal_item_id))
			else:
				var h_sid: String = heal_skills[randi() % heal_skills.size()]
				await _execute_enemy_skill(h_sid, GameData.get_skill(h_sid))
			return true

	# 2. Lethal check: finish off a low-HP player if a damage skill can kill right now
	for sid: String in damage_skills:
		var s_def: Dictionary = GameData.get_skill(sid)
		var est_dmg: int = maxi(1, int(round(float(int(s_def.get("power", 0))) * enemy_atk_debuff)))
		if est_dmg >= player_hp and randf() < 0.80:
			enemy_action_cooldown = 2
			await _execute_enemy_skill(sid, s_def)
			return true

	# 3. Counter-play: buff to offset a player debuff or power up below 55% HP
	if not buff_skills.is_empty() and not is_buffed:
		var buff_chance: float = 0.55 if is_debuffed else (0.28 if enemy_hp_ratio <= 0.55 else 0.0)
		if buff_chance > 0.0 and randf() < buff_chance:
			var b_sid: String = buff_skills[randi() % buff_skills.size()]
			enemy_action_cooldown = 2
			await _execute_enemy_skill(b_sid, GameData.get_skill(b_sid))
			return true

	# 4. Disruption: drain SP only when the player actually has meaningful SP stockpiled
	if not drain_skills.is_empty() and player_sp >= 20 and player_sp_ratio >= 0.45:
		if randf() < 0.28:
			var d_sid: String = drain_skills[randi() % drain_skills.size()]
			enemy_action_cooldown = 2
			await _execute_enemy_skill(d_sid, GameData.get_skill(d_sid))
			return true

	# 5. Anti-cap pressure: occasionally use a damage skill when SP is nearly full
	if not damage_skills.is_empty() and not is_debuffed and enemy_sp >= int(float(enemy_max_sp) * 0.75):
		if randf() < 0.25:
			var atk_sid: String = damage_skills[randi() % damage_skills.size()]
			enemy_action_cooldown = 2
			await _execute_enemy_skill(atk_sid, GameData.get_skill(atk_sid))
			return true

	# 6. SP recovery: only if unable to afford any skill and safely above critical HP
	if sp_item_id != "" and min_skill_cost < 9999 and enemy_sp < min_skill_cost and enemy_hp_ratio > 0.35:
		if randf() < 0.35:
			enemy_action_cooldown = 2
			await _execute_enemy_item(sp_item_id, GameData.get_item(sp_item_id))
			return true

	return false

func _execute_enemy_item(item_id: String, item_def: Dictionary) -> void:
	enemy_inventory[item_id] = maxi(0, int(enemy_inventory.get(item_id, 0)) - 1)
	var i_type: String = str(item_def.get("type", ""))
	var val: int = int(item_def.get("value", 0))
	var sfx: String = str(item_def.get("sfx", "enemy_item"))
	var tmpl: String = str(item_def.get("log_message", "{user} used an item!"))
	var fallback: String = "item_heal" if i_type == "heal_hp" else "item_sp"

	_play_sfx(sfx, 0.0, 0.05, fallback)
	if i_type == "heal_hp":
		enemy_hp = mini(enemy_max_hp, enemy_hp + val)
		_set_enemy_sprite_state("cracked" if _is_enemy_cracked() else "idle")
	elif i_type == "restore_sp":
		enemy_sp = mini(enemy_max_sp, enemy_sp + val)

	_update_ui()
	log_stderr(_format_log(tmpl, enemy_name, player_name, str(val)))

	var flare_color: Color = COLOR_HP_BOOST if i_type == "heal_hp" else COLOR_SP_BOOST
	await _play_enemy_action_flare(flare_color, false, null)

func _execute_enemy_skill(_skill_id: String, skill: Dictionary) -> void:
	enemy_sp = maxi(0, enemy_sp - int(skill.get("sp_cost", 0)))
	var s_type: String = str(skill.get("type", ""))
	var power: int = int(skill.get("power", 0))
	var sfx: String = str(skill.get("sfx", "enemy_skill"))
	var tmpl: String = str(skill.get("log_message", "{user} used a skill!"))

	match s_type:
		"damage":
			var final_dmg: int = maxi(1, int(round(float(power) * enemy_atk_debuff)))
			player_hp = maxi(0, player_hp - final_dmg)
			hits_taken += 1
			_play_sfx(sfx, 0.0, 0.06, "player_hit")
			_trigger_screen_shake(final_dmg)
			_update_ui()
			log_stderr(_format_log(tmpl, enemy_name, player_name, str(final_dmg)))
			await _play_enemy_action_flare(COLOR_HP_DAMAGE, true, hp_bar)
		"drain_sp":
			var drained: int = mini(player_sp, power)
			player_sp = maxi(0, player_sp - drained)
			_play_sfx(sfx, 0.0, 0.06, "cmd_ping")
			_trigger_screen_shake(maxi(5, drained / 2))
			_update_ui()
			log_stderr(_format_log(tmpl, enemy_name, player_name, str(drained)))
			await _play_enemy_action_flare(COLOR_SP_DRAIN, true, sp_bar)
		"buff_self":
			enemy_atk_buff = float(skill.get("atk_mult", 1.2))
			enemy_speed_buff = float(skill.get("speed_mult", 1.2))
			_play_sfx(sfx, 0.0, 0.05, "boss_appear")
			_update_ui()
			log_stderr(_format_log(tmpl, enemy_name, player_name, ""))
			await _play_enemy_action_flare(COLOR_ENEMY_BUFF, false, null)
		"heal":
			enemy_hp = mini(enemy_max_hp, enemy_hp + power)
			_set_enemy_sprite_state("cracked" if _is_enemy_cracked() else "idle")
			_play_sfx(sfx, 0.0, 0.05, "item_heal")
			_update_ui()
			log_stderr(_format_log(tmpl, enemy_name, player_name, str(power)))
			await _play_enemy_action_flare(COLOR_HP_BOOST, false, null)
		_:
			_play_sfx(sfx, 0.0, 0.05, "cmd_ping")
			_update_ui()
			log_stderr(_format_log(tmpl, enemy_name, player_name, ""))
			await _play_enemy_action_flare(COLOR_ENEMY_BUFF, false, null)

# --- ENEMY ARENA PHASE ---
func _get_enrage_multiplier() -> float:
	var hp_ratio: float = clampf(float(enemy_hp) / float(maxi(1, enemy_max_hp)), 0.0, 1.0)
	var missing_ratio: float = 1.0 - hp_ratio
	var max_bonus: float = float(enemy_stats.get("enrage_speed_bonus", 0.55))
	return 1.0 + (missing_ratio * max_bonus)

func _get_arena_cfg() -> Dictionary:
	return enemy_meta.get("arena_config", {}) as Dictionary

func _get_current_bullet_speed() -> float:
	var cfg: Dictionary = _get_diff_cfg()
	var a_cfg: Dictionary = _get_arena_cfg()
	var base_spd: float = float(cfg.get("base_speed", 155.0)) * float(a_cfg.get("speed_mult", 1.0))
	return base_spd * _get_enrage_multiplier() * enemy_speed_debuff * enemy_speed_buff

func _get_current_flappy_scroll_speed() -> float:
	var cfg: Dictionary = _get_diff_cfg()
	var a_cfg: Dictionary = _get_arena_cfg()
	var base_spd: float = float(a_cfg.get("scroll_speed", 95.0)) * float(cfg.get("flappy_speed_mult", 1.0))
	return base_spd * _get_enrage_multiplier() * enemy_speed_debuff * enemy_speed_buff

func _get_current_spawn_interval() -> float:
	var cfg: Dictionary = _get_diff_cfg()
	var a_cfg: Dictionary = _get_arena_cfg()
	var hp_ratio: float = clampf(float(enemy_hp) / float(maxi(1, enemy_max_hp)), 0.0, 1.0)
	var missing_ratio: float = 1.0 - hp_ratio
	var speed_factor: float = maxf(0.4, enemy_speed_debuff * enemy_speed_buff)
	var diff_rate: float = float(cfg.get("base_speed", 155.0)) / 155.0
	var is_throttled: bool = enemy_debuff_turns > 0

	match enemy_arena_mode:
		"flappy":
			var base_pipe_int: float = float(a_cfg.get("pipe_interval", 1.35)) / float(cfg.get("flappy_speed_mult", 1.0))
			return maxf(0.65, base_pipe_int * lerpf(1.0, 0.78, missing_ratio) / speed_factor)
		"laser_dodge":
			var base_laser_int: float = float(a_cfg.get("laser_interval", 1.15)) / maxf(0.75, diff_rate)
			var enrage_scale: float = _get_enrage_multiplier()
			var throttle_delay: float = 1.35 if is_throttled else 1.0
			return maxf(0.32, (base_laser_int / (enrage_scale * speed_factor)) * throttle_delay)
		"rain_catch":
			var base_rain_int: float = float(a_cfg.get("rain_interval", 0.62)) / maxf(0.8, diff_rate)
			var throttle_delay: float = 1.25 if is_throttled else 1.0
			return maxf(0.36, base_rain_int * lerpf(1.0, 0.78, missing_ratio) / speed_factor * throttle_delay)
		_:
			var base_int: float = float(cfg.get("spawn_interval", 0.34)) / float(a_cfg.get("spawn_rate_mult", 1.0))
			return maxf(0.12, base_int * lerpf(1.0, 0.72, missing_ratio) / speed_factor)

func _start_enemy_turn() -> void:
	state = State.ENEMY_ACTION
	_set_actions_enabled(false)
	_release_ui_focus()
	enemy_turns_taken += 1

	if not enemy_taunts.is_empty():
		log_taunt(enemy_taunts[randi() % enemy_taunts.size()])

	var used_action: bool = await _try_enemy_skill_or_item()
	if not is_inside_tree():
		return
	if player_hp <= 0:
		_lose_battle()
		return

	# Enemy used an item or skill -> skip the minigame and return to player turn after pause
	if used_action:
		_tick_enemy_debuff()
		_update_ui()
		if not await _wait_turn_pause(enemy_turn_end_pause):
			return
		_start_player_turn(false)
		return
	
	# Cycle to the next minigame if the boss has multiple arena modes
	if not enemy_arena_modes.is_empty():
		enemy_arena_mode = enemy_arena_modes[arena_mode_index % enemy_arena_modes.size()]
		arena_mode_index += 1
		if enemy_arena_modes.size() > 1:
			if enemy_arena_mode == "laser_dodge":
				log_sys("[color=#ff5577]PHASE: LASER GRID — Dodge the beams![/color]")
			elif enemy_arena_mode == "rain_catch":
				log_sys("[color=#55ffff]PHASE: PACKET RAIN — Catch every falling bullet![/color]")

	state = State.ENEMY_TURN
	_play_sfx("arena_open")
	center_spacer.visible = false
	arena_panel.visible = true
	arena_panel.scale = Vector2.ONE
	enemy_sprite.visible = false
	bullet_arena.visible = false

	await get_tree().process_frame
	if not is_inside_tree():
		return
	var rect: Rect2 = arena_panel.get_global_rect()

	await _animate_arena_open()
	if not is_inside_tree() or state != State.ENEMY_TURN:
		return

	bullet_arena.visible = true
	var cfg: Dictionary = _get_diff_cfg()
	var a_cfg: Dictionary = _get_arena_cfg()

	match enemy_arena_mode:
		"flappy":
			last_flappy_gap_y = rect.get_center().y
			var scroll_spd: float = _get_current_flappy_scroll_speed()
			player_soul.start_flappy(
				rect,
				float(a_cfg.get("gravity", 420.0)),
				float(a_cfg.get("flap_strength", 165.0)),
				scroll_spd
			)
			_spawn_flappy_corruption()
		"laser_dodge":
			player_soul.start_4way(rect)
			var prep_pause: float = 0.25 if difficulty == Difficulty.OVERCLOCK else 0.50
			await get_tree().create_timer(prep_pause).timeout
			if not is_inside_tree() or state != State.ENEMY_TURN:
				return
			_spawn_hypervisor_laser()
		"rain_catch":
			last_rain_x = rect.get_center().x
			var move_spd: float = float(a_cfg.get("rain_soul_speed", 225.0))
			player_soul.start_grounded(rect, move_spd)
			_spawn_rain_bullet()
		_:
			player_soul.start_4way(rect)

	_wall_camp_timer = 0.0
	_anti_spawnkill_disabled = false

	spawn_timer.wait_time = _get_current_spawn_interval()
	if enemy_arena_mode != "laser_dodge" or _can_lasers_overlap():
		spawn_timer.start()
	else:
		spawn_timer.stop()
	wave_timer.start(float(cfg.get("wave_duration", 5.0)))

func _on_spawn_tick() -> void:
	if state != State.ENEMY_TURN:
		return
	match enemy_arena_mode:
		"flappy":
			_spawn_flappy_corruption()
		"laser_dodge":
			_spawn_hypervisor_laser()
		"rain_catch":
			_spawn_rain_bullet()
		_:
			_spawn_bullet()

func _on_laser_hit() -> void:
	if state != State.ENEMY_TURN or player_soul.invuln_timer > 0.0:
		return
	player_soul.invuln_timer = 0.75
	_on_player_hit(1)

func _clip_ray_to_rect(origin: Vector2, dir: Vector2, bounds: Rect2) -> Vector2:
	var min_t: float = 99999.0
	if dir.x > 0.0001:
		var t: float = (bounds.end.x - origin.x) / dir.x
		if t > 0.001:
			min_t = minf(min_t, t)
	elif dir.x < -0.0001:
		var t: float = (bounds.position.x - origin.x) / dir.x
		if t > 0.001:
			min_t = minf(min_t, t)

	if dir.y > 0.0001:
		var t: float = (bounds.end.y - origin.y) / dir.y
		if t > 0.001:
			min_t = minf(min_t, t)
	elif dir.y < -0.0001:
		var t: float = (bounds.position.y - origin.y) / dir.y
		if t > 0.001:
			min_t = minf(min_t, t)

	return origin + dir * min_t

func _can_lasers_overlap() -> bool:
	if difficulty == Difficulty.SAFE_MODE:
		return false
	if difficulty == Difficulty.OVERCLOCK:
		return true
	return enemy_enraged

func _get_arena_inner_rect() -> Rect2:
	var rect: Rect2 = arena_panel.get_global_rect()
	var sb: StyleBox = arena_panel.get_theme_stylebox("panel")
	if sb is StyleBoxFlat:
		var flat: StyleBoxFlat = sb as StyleBoxFlat
		var ml: float = maxf(0.0, float(flat.border_width_left) - flat.expand_margin_left)
		var mt: float = maxf(0.0, float(flat.border_width_top) - flat.expand_margin_top)
		var mr: float = maxf(0.0, float(flat.border_width_right) - flat.expand_margin_right)
		var mb: float = maxf(0.0, float(flat.border_width_bottom) - flat.expand_margin_bottom)
		return Rect2(
			rect.position.x + ml,
			rect.position.y + mt,
			maxf(1.0, rect.size.x - ml - mr),
			maxf(1.0, rect.size.y - mt - mb)
		)
	elif sb is StyleBoxTexture:
		var tex_sb: StyleBoxTexture = sb as StyleBoxTexture
		return Rect2(
			rect.position.x + tex_sb.texture_margin_left,
			rect.position.y + tex_sb.texture_margin_top,
			maxf(1.0, rect.size.x - tex_sb.texture_margin_left - tex_sb.texture_margin_right),
			maxf(1.0, rect.size.y - tex_sb.texture_margin_top - tex_sb.texture_margin_bottom)
		)
	return rect.grow(-4.0)

func _spawn_hypervisor_laser() -> void:
	var inner_rect: Rect2 = _get_arena_inner_rect()
	var a_cfg: Dictionary = _get_arena_cfg()
	var laser_width: float = float(a_cfg.get("laser_width", 18.0))

	var speed_mult: float = _get_enrage_multiplier() * enemy_speed_debuff * enemy_speed_buff
	if enemy_debuff_turns > 0:
		speed_mult *= 0.80

	var side: int = randi() % 4
	var start_pt: Vector2 = Vector2.ZERO
	var inward_normal: Vector2 = Vector2.DOWN

	match side:
		0: # Top wall
			start_pt = Vector2(randf_range(inner_rect.position.x + 18.0, inner_rect.end.x - 18.0), inner_rect.position.y)
			inward_normal = Vector2.DOWN
		1: # Bottom wall
			start_pt = Vector2(randf_range(inner_rect.position.x + 18.0, inner_rect.end.x - 18.0), inner_rect.end.y)
			inward_normal = Vector2.UP
		2: # Left wall
			start_pt = Vector2(inner_rect.position.x, randf_range(inner_rect.position.y + 18.0, inner_rect.end.y - 18.0))
			inward_normal = Vector2.RIGHT
		3: # Right wall
			start_pt = Vector2(inner_rect.end.x, randf_range(inner_rect.position.y + 18.0, inner_rect.end.y - 18.0))
			inward_normal = Vector2.LEFT

	var aim_at_player: bool = randf() < 0.65
	var target_pt: Vector2 = Vector2.ZERO
	if aim_at_player:
		target_pt = player_soul.global_position + Vector2(randf_range(-18.0, 18.0), randf_range(-18.0, 18.0))
	else:
		target_pt = Vector2(
			randf_range(inner_rect.position.x + 28.0, inner_rect.end.x - 28.0),
			randf_range(inner_rect.position.y + 28.0, inner_rect.end.y - 28.0)
		)

	var dir: Vector2 = (target_pt - start_pt).normalized()
	if start_pt.distance_to(target_pt) < 36.0 or dir.dot(inward_normal) < 0.35:
		dir = (inner_rect.get_center() - start_pt).normalized().rotated(deg_to_rad(randf_range(-22.0, 22.0)))

	var end_pt: Vector2 = _clip_ray_to_rect(start_pt, dir, inner_rect)

	var laser: HypervisorLaser = HypervisorLaser.new()
	bullet_container.add_child(laser)
	laser.ping_sound.connect(func() -> void: _play_sfx("cmd_ping", -6.0, 0.05))
	laser.beam_fired.connect(func() -> void: _play_sfx("laser_fire", -2.0, 0.04, "player_atk"))
	laser.hit_player.connect(_on_laser_hit)
	laser.finished.connect(_on_laser_finished)
	laser.setup(start_pt, end_pt, inner_rect, laser_width, player_soul, speed_mult, 3.0)

func _on_laser_finished() -> void:
	if state != State.ENEMY_TURN or enemy_arena_mode != "laser_dodge" or _can_lasers_overlap():
		return

	var gap: float = 0.35 if difficulty == Difficulty.SAFE_MODE else 0.22
	if enemy_debuff_turns > 0:
		gap *= 1.45

	await get_tree().create_timer(gap).timeout
	if not is_inside_tree() or state != State.ENEMY_TURN or enemy_arena_mode != "laser_dodge":
		return
	_spawn_hypervisor_laser()

func _spawn_rain_bullet() -> void:
	var rect: Rect2 = arena_panel.get_global_rect()
	var cfg: Dictionary = _get_diff_cfg()
	var a_cfg: Dictionary = _get_arena_cfg()

	var min_x: float = rect.position.x + 18.0
	var max_x: float = rect.end.x - 18.0
	var move_spd: float = float(a_cfg.get("rain_soul_speed", 225.0))
	var interval: float = maxf(0.35, spawn_timer.wait_time)

	# Keep each falling bullet within fair horizontal reach of the previous one
	var max_step: float = move_spd * interval * 0.72
	var spawn_x: float = randf_range(
		maxf(min_x, last_rain_x - max_step),
		minf(max_x, last_rain_x + max_step)
	)
	last_rain_x = spawn_x

	var diff_speed: float = float(cfg.get("base_speed", 155.0)) / 155.0
	var base_fall: float = float(a_cfg.get("rain_fall_speed", 125.0)) * maxf(0.85, diff_speed)
	var throttle_fall_mult: float = 0.75 if enemy_debuff_turns > 0 else 1.0
	var final_fall: float = base_fall * lerpf(1.0, 1.35, _get_enrage_multiplier() - 1.0) * enemy_speed_debuff * enemy_speed_buff * throttle_fall_mult

	var drop: RainBullet = RainBullet.new()
	bullet_container.add_child(drop)
	drop.caught.connect(_on_rain_bullet_caught)
	drop.missed.connect(_on_rain_bullet_missed)
	drop.setup(Vector2(spawn_x, rect.position.y + 8.0), final_fall, rect.end.y - 6.0, player_soul)
	_play_sfx("bullet_spawn", -14.0, 0.12)

func _on_rain_bullet_caught() -> void:
	if state != State.ENEMY_TURN:
		return
	_play_sfx("boot_beep", -8.0, 0.1)

func _on_rain_bullet_missed() -> void:
	if state != State.ENEMY_TURN:
		return
	var cfg: Dictionary = _get_diff_cfg()
	var base_dmg: int = int(cfg.get("bullet_damage", 10))
	var final_dmg: int = maxi(1, int(round(float(base_dmg) * enemy_atk_debuff * enemy_atk_buff)))
	player_hp = maxi(0, player_hp - final_dmg)
	hits_taken += 1
	_play_sfx("player_hit", 0.0, 0.06)
	_trigger_screen_shake(final_dmg)
	_play_quick_damage_flash(COLOR_HP_DAMAGE, hp_bar)
	_update_ui()
	log_bl("Dropped packet! [color=#ff5555]-%d HP[/color]" % final_dmg)

	if player_hp <= 0:
		_lose_battle()

func _spawn_bullet() -> void:
	var rect: Rect2 = arena_panel.get_global_rect()
	var bounds: Rect2 = rect.grow(-4.0)
	var spawn_pos: Vector2 = rect.get_center()
	var base_dir: Vector2 = Vector2.DOWN

	var max_attempts: int = 1 if _anti_spawnkill_disabled else 5
	for _attempt: int in range(max_attempts):
		var side: int = randi() % 4
		match side:
			0:
				spawn_pos = Vector2(randf_range(rect.position.x + 16.0, rect.end.x - 16.0), rect.position.y + 10.0)
				base_dir = Vector2.DOWN
			1:
				spawn_pos = Vector2(randf_range(rect.position.x + 16.0, rect.end.x - 16.0), rect.end.y - 10.0)
				base_dir = Vector2.UP
			2:
				spawn_pos = Vector2(rect.position.x + 10.0, randf_range(rect.position.y + 16.0, rect.end.y - 16.0))
				base_dir = Vector2.RIGHT
			3:
				spawn_pos = Vector2(rect.end.x - 10.0, randf_range(rect.position.y + 16.0, rect.end.y - 16.0))
				base_dir = Vector2.LEFT

		if _anti_spawnkill_disabled or spawn_pos.distance_to(player_soul.global_position) >= 48.0:
			break

		if spawn_pos.distance_to(player_soul.global_position) >= 48.0:
			break

	var b: Bullet = BULLET_SCENE.instantiate() as Bullet
	bullet_container.add_child(b)
	b.global_position = spawn_pos

	var a_cfg: Dictionary = _get_arena_cfg()
	var max_spread: float = float(a_cfg.get("spread_deg", 14.0))
	var spread: float = deg_to_rad(randf_range(-max_spread, max_spread))
	var final_speed: float = _get_current_bullet_speed() * randf_range(0.88, 1.12)
	b.velocity = base_dir.rotated(spread) * final_speed
	b.arena_bounds = bounds

	_play_sfx("bullet_spawn", -12.0, 0.15)

func _spawn_flappy_corruption() -> void:
	var rect: Rect2 = arena_panel.get_global_rect()
	var cfg: Dictionary = _get_diff_cfg()
	var a_cfg: Dictionary = _get_arena_cfg()

	var inner_top: float = rect.position.y + 4.0
	var inner_bottom: float = rect.end.y - 4.0
	var inner_height: float = inner_bottom - inner_top

	var pipe_width: float = float(a_cfg.get("pipe_width", 26.0))
	var gap_height: float = clampf(
		float(a_cfg.get("gap_height", 68.0)) + float(cfg.get("flappy_gap_bonus", 0.0)),
		46.0,
		inner_height - 32.0
	)

	var min_gap_y: float = inner_top + gap_height * 0.5 + 14.0
	var max_gap_y: float = inner_bottom - gap_height * 0.5 - 14.0

	var step_min: float = maxf(min_gap_y, last_flappy_gap_y - 54.0)
	var step_max: float = minf(max_gap_y, last_flappy_gap_y + 54.0)
	var gap_y: float = randf_range(step_min, step_max)
	last_flappy_gap_y = gap_y

	var spawn_x: float = rect.end.x + pipe_width * 0.5
	var kill_x: float = rect.position.x - pipe_width
	var scroll_spd: float = _get_current_flappy_scroll_speed()

	var top_h: float = (gap_y - gap_height * 0.5) - inner_top
	var bot_h: float = inner_bottom - (gap_y + gap_height * 0.5)

	if top_h > 6.0:
		var top_pipe: CorruptionPipe = CorruptionPipe.new()
		bullet_container.add_child(top_pipe)
		top_pipe.setup(Vector2(pipe_width, top_h), scroll_spd, kill_x, enemy_obstacle_texture)
		top_pipe.global_position = Vector2(spawn_x, inner_top + top_h * 0.5)

	if bot_h > 6.0:
		var bot_pipe: CorruptionPipe = CorruptionPipe.new()
		bullet_container.add_child(bot_pipe)
		bot_pipe.setup(Vector2(pipe_width, bot_h), scroll_spd, kill_x, enemy_obstacle_texture)
		bot_pipe.global_position = Vector2(spawn_x, inner_bottom - bot_h * 0.5)

	_play_sfx("bullet_spawn", -14.0, 0.1)

func _on_player_hit(_raw_dmg: int) -> void:
	if state != State.ENEMY_TURN:
		return
	var cfg: Dictionary = _get_diff_cfg()
	var base_dmg: int = int(cfg.get("bullet_damage", 10))
	var final_dmg: int = maxi(1, int(round(float(base_dmg) * enemy_atk_debuff * enemy_atk_buff)))
	player_hp = maxi(0, player_hp - final_dmg)
	hits_taken += 1
	_play_sfx("player_hit", 0.0, 0.06)
	_trigger_screen_shake(final_dmg)
	_play_quick_damage_flash(COLOR_HP_DAMAGE, hp_bar)
	_update_ui()
	log_bl("Struck! [color=#ff5555]-%d HP[/color]" % final_dmg)

	if player_hp <= 0:
		_lose_battle()

func _on_wave_ended() -> void:
	spawn_timer.stop()
	player_soul.stop_movement()
	enemy_atk_buff = 1.0
	enemy_speed_buff = 1.0
	_tick_enemy_debuff()
	for b: Node in bullet_container.get_children():
		b.queue_free()

	if player_hp > 0:
		state = State.ENEMY_ACTION
		_play_sfx("wave_clear", -3.0)
		if player_hp < player_max_hp:
			player_hp = mini(player_max_hp, player_hp + randi_range(player_hp_regen_min, player_hp_regen_max))
		if player_sp < player_max_sp:
			player_sp = mini(player_max_sp, player_sp + randi_range(player_sp_regen_min, player_sp_regen_max))
		_update_ui()
		bullet_arena.visible = false
		await _animate_arena_close()
		if not is_inside_tree():
			return
		center_spacer.visible = true
		if not await _wait_turn_pause(enemy_turn_end_pause):
			return
		_start_player_turn(true)

func _win_battle() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	state = State.VICTORY
	player_soul.stop_movement()
	_set_actions_enabled(false)
	_stop_bgm(0.4)
	_play_sfx("victory")

	if enemy_sprites.has("dead"):
		_set_enemy_sprite_state("dead")
		enemy_sprite.visible = true
		var dead_tween: Tween = create_tween().set_parallel(true)
		dead_tween.tween_property(enemy_sprite, "position", enemy_base_pos + Vector2(0.0, 10.0), 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		dead_tween.tween_property(enemy_sprite, "modulate", Color(0.65, 0.65, 0.65, 1.0), 0.35)
	else:
		enemy_sprite.visible = false

	log_sys("[color=#55ff55]Process %s terminated in %d turns![/color]" % [enemy_name, turns_taken])

	await get_tree().create_timer(0.85).timeout
	if not is_inside_tree():
		return
	_show_results_screen(true)

func _lose_battle() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	state = State.DEFEAT
	spawn_timer.stop()
	wave_timer.stop()
	player_soul.stop_movement()
	for b: Node in bullet_container.get_children():
		b.queue_free()
	_stop_bgm(0.25)
	_play_sfx("defeat")
	bullet_arena.visible = false
	_set_actions_enabled(false)
	await _animate_arena_close()
	if not is_inside_tree():
		return
	center_spacer.visible = true
	log_sys("[color=#ff5555]FATAL EXCEPTION: %s crashed. Press F5 to reboot.[/color]" % player_name)

	await get_tree().create_timer(0.65).timeout
	if not is_inside_tree():
		return
	_show_results_screen(false)
