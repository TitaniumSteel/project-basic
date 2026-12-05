class_name GameData
extends RefCounted

static var enemies: Dictionary = {}
static var skills: Dictionary = {}
static var items: Dictionary = {}
static var player: Dictionary = {}
static var difficulties: Dictionary = {}
static var _loaded: bool = false

static func ensure_loaded(force_reload: bool = false) -> void:
	if _loaded and not force_reload:
		return
	enemies = _load_json_dict("res://data/enemies.json")
	skills = _load_json_dict("res://data/skills.json")
	items = _load_json_dict("res://data/items.json")
	player = _load_json_dict("res://data/player.json")
	difficulties = _load_json_dict("res://data/difficulties.json")
	_loaded = true

static func _load_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("GameData: Missing JSON file at " + path)
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("GameData: Failed to open " + path)
		return {}
	var raw_text: String = file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("GameData: Invalid JSON object in " + path)
		return {}
	return parsed as Dictionary

static func get_enemy(enemy_id: String) -> Dictionary:
	ensure_loaded()
	if enemies.has(enemy_id):
		return (enemies[enemy_id] as Dictionary).duplicate(true)
	if enemies.size() > 0:
		var first_key: Variant = enemies.keys()[0]
		return (enemies[first_key] as Dictionary).duplicate(true)
	return {}

static func get_skill(skill_id: String) -> Dictionary:
	ensure_loaded()
	if skills.has(skill_id):
		return skills[skill_id] as Dictionary
	return {}

static func get_item(item_id: String) -> Dictionary:
	ensure_loaded()
	if items.has(item_id):
		return items[item_id] as Dictionary
	return {}

static func get_difficulty(diff_key: String) -> Dictionary:
	ensure_loaded()
	if difficulties.has(diff_key):
		return difficulties[diff_key] as Dictionary
	return {
		"label": "STANDARD",
		"enemy_hp_mult": 1.0,
		"base_speed": 155.0,
		"spawn_interval": 0.34,
		"wave_duration": 5.0,
		"bullet_damage": 10,
		"flappy_speed_mult": 1.0,
		"flappy_gap_bonus": 0.0
	}
