extends Node2D

enum State { STARTUP, PLAYER_TURN, SUBMENU, ENEMY_ACTION, ENEMY_TURN, VICTORY, DEFEAT }
enum Difficulty { SAFE_MODE, STANDARD, OVERCLOCK }

@export var enemy_id: String = "taskman"
@export var difficulty: Difficulty = Difficulty.STANDARD
@export var bgm_volume_db: float = -8.0

const BULLET_SCENE: PackedScene = preload("res://bullet.tscn")
const AUDIO_DIR: String = "res://audio/"
const CRACKED_HP_THRESHOLD: float = 0.4
const POST_WAVE_TAUNT_CHANCE: float = 0.45

const COLOR_HP_BOOST: Color = Color(0.22, 1.0, 0.38, 1.0)
const COLOR_SP_BOOST: Color = Color(0.0, 0.92, 0.85, 1.0)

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
var enemy_obstacle_texture: Texture2D = null

# Per-wave combat modifiers
var enemy_atk_debuff: float = 1.0
var enemy_speed_debuff: float = 1.0
var enemy_atk_buff: float = 1.0
var enemy_speed_buff: float = 1.0
var enemy_enraged: bool = false
var turns_taken: int = 0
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
@onready var sub_menu_list: VBoxContainer = $battleUI/screenMargin/mainLayout/bottomBar/terminalPanel/subMenuList
@onready var attack_minigame: Control = $battleUI/screenMargin/mainLayout/bottomBar/terminalPanel/attackMinigame
@onready var pause_overlay: PauseOverlay = $pauseOverlay
@onready var restart_overlay: PauseOverlay = $restartOverlay

var wave_timer: Timer = Timer.new()
var spawn_timer: Timer = Timer.new()

func _ready() -> void:
	center_stage_base_pos = center_stage.position
	enemy_base_pos = enemy_sprite.position
	_setup_screen_flash()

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
	restart_overlay.confirmed.connect(_restart)
	player_soul.hit_by_bullet.connect(_on_player_hit)
	player_soul.flapped.connect(func() -> void: _play_sfx("flappy_flap", -6.0, 0.08))

	for btn: Button in [atk_button, cmd_button, run_button, esc_button, f5_button]:
		btn.mouse_entered.connect(_on_ui_hover)
		btn.focus_entered.connect(_on_ui_hover)

	arena_panel.clip_contents = true
	attack_minigame.visible = false
	attack_minigame.mouse_filter = Control.MOUSE_FILTER_IGNORE

	terminal_log.bbcode_enabled = true
	terminal_log.scroll_following = true
	terminal_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_menu_list.visible = false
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

# --- SCREEN SHAKE & ITEM COLOR EFFECTS ---
func _setup_screen_flash() -> void:
	_screen_flash = ColorRect.new()
	_screen_flash.name = "itemFlashOverlay"
	_screen_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_screen_flash.color = Color(1.0, 1.0, 1.0, 0.0)
	battle_ui.add_child(_screen_flash)

func _trigger_screen_shake(damage: int) -> void:
	# Scales cleanly with damage: ~4.5px for light hits up to 18px for heavy hits
	var intensity: float = clampf(float(damage) * 0.65, 3.0, 18.0)
	_shake_strength = maxf(_shake_strength, intensity)

func _play_player_item_flash(item_type: String) -> void:
	var tint: Color = COLOR_HP_BOOST if item_type == "heal_hp" else COLOR_SP_BOOST
	var target_bar: ProgressBar = hp_bar if item_type == "heal_hp" else sp_bar

	# Subtle full-screen color flash
	if _screen_flash != null:
		_screen_flash.color = Color(tint.r, tint.g, tint.b, 0.28)
		var screen_tween: Tween = create_tween()
		screen_tween.tween_property(_screen_flash, "color:a", 0.0, 0.42).set_ease(Tween.EASE_OUT)

	# Pulse player stats panel and the boosted bar
	player_stats_panel.modulate = tint.lerp(Color.WHITE, 0.25)
	target_bar.modulate = tint * 1.35

	var ui_tween: Tween = create_tween().set_parallel(true)
	ui_tween.tween_property(player_stats_panel, "modulate", Color.WHITE, 0.48).set_ease(Tween.EASE_OUT)
	ui_tween.tween_property(target_bar, "modulate", Color.WHITE, 0.48).set_ease(Tween.EASE_OUT)

func _play_enemy_item_animation(item_type: String) -> void:
	var c1: Color = COLOR_HP_BOOST if item_type == "heal_hp" else COLOR_SP_BOOST
	var c2: Color = Color(1.0, 0.92, 0.35, 1.0) if item_type == "heal_hp" else Color(0.6, 1.0, 1.0, 1.0)

	# Short color-cycling flash + slight upward energy bounce on the enemy sprite
	var color_tween: Tween = create_tween()
	color_tween.tween_property(enemy_sprite, "modulate", c1, 0.09)
	color_tween.tween_property(enemy_sprite, "modulate", c2, 0.09)
	color_tween.tween_property(enemy_sprite, "modulate", c1, 0.09)
	color_tween.tween_property(enemy_sprite, "modulate", Color.WHITE, 0.14)

	var bounce_tween: Tween = create_tween()
	bounce_tween.tween_property(
		enemy_sprite,
		"scale",
		Vector2(enemy_base_scale.x * 0.94, enemy_base_scale.y * 1.08),
		0.14
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	bounce_tween.tween_property(
		enemy_sprite,
		"scale",
		enemy_base_scale,
		0.18
	).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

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
	player_atk_max = int(p.get("atk_max", 30))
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
	if state == State.PLAYER_TURN or state == State.SUBMENU:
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

	_play_sfx("boot_chime")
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
	enemy_name_label.text = "%s  [%s]" % [enemy_name, str(cfg.get("label", "STANDARD"))]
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
	terminal_log.append_text("[color=#777777]C:\\BL>[/color] %s\n" % msg)

func log_taunt(msg: String) -> void:
	terminal_log.append_text("[color=#777777]stdin :>[/color] [color=%s]%s:[/color] %s\n" % [enemy_accent_color, enemy_name, msg])

func log_stderr(msg: String) -> void:
	terminal_log.append_text("[color=#ff5555]stderr :>[/color] %s\n" % msg)

func log_sys(msg: String) -> void:
	terminal_log.append_text("[color=#55ffff]SYS>[/color] %s\n" % msg)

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

	sub_menu_list.visible = false
	terminal_log.visible = true
	_set_actions_enabled(true)
	atk_button.grab_focus()

func _on_atk_pressed() -> void:
	if state != State.PLAYER_TURN and state != State.SUBMENU:
		return
	_close_submenu()
	turns_taken += 1

	var dmg: int = randi_range(player_atk_min, player_atk_max)
	_apply_damage_to_enemy(dmg, "You fought! Dealt [color=#55ff55]%d DMG[/color]" % dmg)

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
		_play_sfx("enemy_enrage")
		var enrage_msg: String = str(enemy_data.get("enrage_line", "WARN: %s CPU spiking to 99%%!" % enemy_name))
		log_sys("[color=#ff5555]%s[/color]" % enrage_msg)

	if enemy_hp <= 0:
		_win_battle()
	else:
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
		var cost: int = int(skill.get("sp_cost", 0))
		options.append({
			"kind": "skill",
			"id": sid,
			"label": "> %s [%d SP]" % [str(skill.get("name", sid)), cost]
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
	terminal_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub_menu_list.visible = true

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

	if sub_menu_list.get_child_count() > 0:
		var first_btn: Control = sub_menu_list.get_child(0) as Control
		first_btn.grab_focus()

func _close_submenu() -> void:
	sub_menu_list.visible = false
	terminal_log.visible = true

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

func _execute_player_skill(skill_id: String) -> void:
	var skill: Dictionary = GameData.get_skill(skill_id)
	var cost: int = int(skill.get("sp_cost", 0))
	if player_sp < cost:
		_play_sfx("ui_error")
		_close_submenu()
		log_sys("[color=#ff5555]ERR: Insufficient SP![/color]")
		state = State.PLAYER_TURN
		return

	player_sp -= cost
	_close_submenu()
	turns_taken += 1

	var s_type: String = str(skill.get("type", ""))
	var sfx: String = str(skill.get("sfx", "cmd_ping"))
	var tmpl: String = str(skill.get("log_message", "Used {user}'s skill!"))

	match s_type:
		"analyze":
			_play_sfx(sfx)
			var mode_str: String = "FLAPPY CORRUPTION" if enemy_arena_mode == "flappy" else "4-WAY BARRAGE"
			var info: String = "%s | Speed %d%% | SP %d/%d" % [
				mode_str,
				int(round(_get_enrage_multiplier() * 100.0)),
				enemy_sp,
				enemy_max_sp
			]
			log_bl(_format_log(tmpl, player_name, enemy_name, info))
			_update_ui()
			_start_enemy_turn()
		"debuff_enemy":
			_play_sfx(sfx)
			enemy_atk_debuff = float(skill.get("atk_mult", 0.5))
			enemy_speed_debuff = float(skill.get("speed_mult", 0.72))
			log_bl(_format_log(tmpl, player_name, enemy_name, ""))
			_update_ui()
			_start_enemy_turn()
		"damage":
			var dmg: int = int(skill.get("power", 30))
			var msg: String = _format_log(tmpl, player_name, enemy_name, str(dmg))
			_apply_damage_to_enemy(dmg, msg)
		_:
			_play_sfx(sfx)
			log_bl(_format_log(tmpl, player_name, enemy_name, ""))
			_update_ui()
			_start_enemy_turn()

func _execute_player_item(item_id: String) -> void:
	var qty: int = int(player_inventory.get(item_id, 0))
	if qty <= 0:
		_play_sfx("ui_error")
		return

	state = State.ENEMY_ACTION
	_set_actions_enabled(false)

	var item_def: Dictionary = GameData.get_item(item_id)
	player_inventory[item_id] = qty - 1
	_close_submenu()
	turns_taken += 1

	var i_type: String = str(item_def.get("type", ""))
	var val: int = int(item_def.get("value", 0))
	var sfx: String = str(item_def.get("sfx", "item_heal"))
	var tmpl: String = str(item_def.get("log_message", "{user} used item."))

	_play_sfx(sfx)
	match i_type:
		"heal_hp":
			player_hp = mini(player_max_hp, player_hp + val)
			_play_player_item_flash("heal_hp")
		"restore_sp":
			player_sp = mini(player_max_sp, player_sp + val)
			_play_player_item_flash("restore_sp")

	log_bl(_format_log(tmpl, player_name, enemy_name, str(val)))
	_update_ui()

	# Let the item color flash read clearly before starting the enemy phase
	await get_tree().create_timer(0.4).timeout
	if not is_inside_tree():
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

	if enemy_hp <= int(float(enemy_max_hp) * 0.45) and randf() < 0.65:
		for item_id_var: Variant in enemy_inventory.keys():
			var item_id: String = str(item_id_var)
			var qty: int = int(enemy_inventory.get(item_id, 0))
			if qty <= 0:
				continue
			var item_def: Dictionary = GameData.get_item(item_id)
			if str(item_def.get("type", "")) == "heal_hp":
				_execute_enemy_item(item_id, item_def)
				return true

	var chance: float = float(enemy_data.get("skill_chance", 0.35))
	if randf() > chance or enemy_skill_ids.is_empty():
		return false

	var affordable: Array[String] = []
	for sid: String in enemy_skill_ids:
		var s_def: Dictionary = GameData.get_skill(sid)
		if not s_def.is_empty() and enemy_sp >= int(s_def.get("sp_cost", 0)):
			affordable.append(sid)

	if affordable.is_empty():
		return false

	var chosen_id: String = affordable[randi() % affordable.size()]
	_execute_enemy_skill(chosen_id, GameData.get_skill(chosen_id))
	return true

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

	_play_enemy_item_animation(i_type)
	_update_ui()
	log_stderr(_format_log(tmpl, enemy_name, player_name, str(val)))

func _execute_enemy_skill(_skill_id: String, skill: Dictionary) -> void:
	enemy_sp = maxi(0, enemy_sp - int(skill.get("sp_cost", 0)))
	var s_type: String = str(skill.get("type", ""))
	var power: int = int(skill.get("power", 0))
	var sfx: String = str(skill.get("sfx", "enemy_skill"))
	var tmpl: String = str(skill.get("log_message", "{user} used a skill!"))

	_play_sfx(sfx)
	match s_type:
		"damage":
			var final_dmg: int = maxi(1, int(round(float(power) * enemy_atk_debuff)))
			player_hp = maxi(0, player_hp - final_dmg)
			_trigger_screen_shake(final_dmg)
			log_stderr(_format_log(tmpl, enemy_name, player_name, str(final_dmg)))
		"drain_sp":
			var drained: int = mini(player_sp, power)
			player_sp = maxi(0, player_sp - drained)
			log_stderr(_format_log(tmpl, enemy_name, player_name, str(drained)))
		"buff_self":
			enemy_atk_buff = float(skill.get("atk_mult", 1.2))
			enemy_speed_buff = float(skill.get("speed_mult", 1.2))
			log_stderr(_format_log(tmpl, enemy_name, player_name, ""))
		"heal":
			enemy_hp = mini(enemy_max_hp, enemy_hp + power)
			_set_enemy_sprite_state("cracked" if _is_enemy_cracked() else "idle")
			_play_enemy_item_animation("heal_hp")
			log_stderr(_format_log(tmpl, enemy_name, player_name, str(power)))

	_update_ui()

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

	if enemy_arena_mode == "flappy":
		var base_pipe_int: float = float(a_cfg.get("pipe_interval", 1.35)) / float(cfg.get("flappy_speed_mult", 1.0))
		return maxf(0.65, base_pipe_int * lerpf(1.0, 0.78, missing_ratio) / speed_factor)
	else:
		var base_int: float = float(cfg.get("spawn_interval", 0.34)) / float(a_cfg.get("spawn_rate_mult", 1.0))
		return maxf(0.12, base_int * lerpf(1.0, 0.72, missing_ratio) / speed_factor)

func _start_enemy_turn() -> void:
	state = State.ENEMY_ACTION
	_set_actions_enabled(false)
	_release_ui_focus()

	if not enemy_taunts.is_empty():
		log_taunt(enemy_taunts[randi() % enemy_taunts.size()])

	var used_action: bool = _try_enemy_skill_or_item()
	if player_hp <= 0:
		_lose_battle()
		return
	if used_action:
		await get_tree().create_timer(0.65).timeout
		if not is_inside_tree():
			return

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

	if enemy_arena_mode == "flappy":
		last_flappy_gap_y = rect.get_center().y
		var scroll_spd: float = _get_current_flappy_scroll_speed()
		player_soul.start_flappy(
			rect,
			float(a_cfg.get("gravity", 420.0)),
			float(a_cfg.get("flap_strength", 165.0)),
			scroll_spd
		)
		_spawn_flappy_corruption()
	else:
		player_soul.start_4way(rect)

	spawn_timer.wait_time = _get_current_spawn_interval()
	spawn_timer.start()
	wave_timer.start(float(cfg.get("wave_duration", 5.0)))

func _on_spawn_tick() -> void:
	if state != State.ENEMY_TURN:
		return
	if enemy_arena_mode == "flappy":
		_spawn_flappy_corruption()
	else:
		_spawn_bullet()

func _spawn_bullet() -> void:
	var rect: Rect2 = arena_panel.get_global_rect()
	var bounds: Rect2 = rect.grow(-4.0)
	var spawn_pos: Vector2 = rect.get_center()
	var base_dir: Vector2 = Vector2.DOWN

	for _attempt: int in range(5):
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
	_play_sfx("player_hit", 0.0, 0.06)
	_trigger_screen_shake(final_dmg)
	_update_ui()
	log_bl("Struck! [color=#ff5555]-%d HP[/color]" % final_dmg)

	if player_hp <= 0:
		_lose_battle()

func _on_wave_ended() -> void:
	spawn_timer.stop()
	player_soul.stop_movement()
	enemy_atk_debuff = 1.0
	enemy_speed_debuff = 1.0
	enemy_atk_buff = 1.0
	enemy_speed_buff = 1.0
	for b: Node in bullet_container.get_children():
		b.queue_free()

	if player_hp > 0:
		_play_sfx("wave_clear", -3.0)
		if player_hp < player_max_hp:
			player_hp += randi_range(player_hp_regen_min, player_hp_regen_max)
		if player_sp < player_max_sp:
			player_sp += randi_range(player_sp_regen_min, player_sp_regen_max)
		bullet_arena.visible = false
		await _animate_arena_close()
		if not is_inside_tree():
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
