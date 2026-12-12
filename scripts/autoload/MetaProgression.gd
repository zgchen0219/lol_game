extends Node
## Autoload `MetaProgression`: Persistent lobby progression saved to `user://anima_swarm_save.json`.

signal save_updated

const SAVE_PATH := "user://anima_swarm_save.json"
var active_save_path: String = SAVE_PATH

var gold: int = 260
var selected_champion: String = "yasuo"
var selected_map: String = "warehouse"
var selected_map_tier: int = 1
var selected_difficulty: String = "hard"
var server_url: String = "ws://127.0.0.1:9080"
var player_nickname: String = "幻灵特工"
var upgrades: Dictionary = {
	"meta_exp": 0,
	"meta_haste": 0,
	"meta_damage": 0,
	"meta_health": 0,
	"meta_armor": 0,
	"meta_speed": 0,
	"meta_crit": 0,
	"meta_anima_power": 0,
}
var total_runs: int = 0
var victories: int = 0
var best_kills: int = 0
var tutorial_completed: bool = false


func _ready() -> void:
	var uargs: PackedStringArray = OS.get_cmdline_user_args()
	var p_idx: int = uargs.find("--profile")
	if p_idx >= 0 and uargs.size() > p_idx + 1:
		var clean_prof: String = uargs[p_idx + 1].strip_edges()
		if clean_prof != "":
			active_save_path = "user://anima_swarm_save_%s.json" % clean_prof
			player_nickname = "特工·" + clean_prof.to_upper()
	load_save()


func load_save() -> void:
	if not FileAccess.file_exists(active_save_path):
		return
	var file := FileAccess.open(active_save_path, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var data: Dictionary = parsed
	gold = int(data.get("gold", 260))
	selected_champion = str(data.get("selected_champion", "yasuo"))
	selected_map = str(data.get("selected_map", "warehouse"))
	selected_map_tier = clampi(int(data.get("selected_map_tier", 1)), 1, 3)
	selected_difficulty = str(data.get("selected_difficulty", "hard"))
	if selected_difficulty == "hardcore":
		selected_difficulty = "hard"
	elif selected_difficulty == "nightmare":
		selected_difficulty = "extreme"
	if not GameCatalog.DIFFICULTIES.has(selected_difficulty):
		selected_difficulty = "hard"
	server_url = str(data.get("server_url", "ws://127.0.0.1:9080"))
	player_nickname = str(data.get("player_nickname", "幻灵特工"))
	total_runs = int(data.get("total_runs", 0))
	victories = int(data.get("victories", 0))
	best_kills = int(data.get("best_kills", 0))
	tutorial_completed = bool(data.get("tutorial_completed", false))
	var saved_up: Variant = data.get("upgrades", {})
	if typeof(saved_up) == TYPE_DICTIONARY:
		for k in upgrades.keys():
			if saved_up.has(k):
				upgrades[k] = int(saved_up[k])


func write_save() -> void:
	var file := FileAccess.open(active_save_path, FileAccess.WRITE)
	if file == null:
		return
	var payload := {
		"gold": gold,
		"selected_champion": selected_champion,
		"selected_map": selected_map,
		"selected_map_tier": selected_map_tier,
		"selected_difficulty": selected_difficulty,
		"server_url": server_url,
		"player_nickname": player_nickname,
		"upgrades": upgrades,
		"total_runs": total_runs,
		"victories": victories,
		"best_kills": best_kills,
		"tutorial_completed": tutorial_completed,
	}
	file.store_string(JSON.stringify(payload, "\t"))
	save_updated.emit()


func get_upgrade_level(upgrade_id: String) -> int:
	return int(upgrades.get(upgrade_id, 0))


func get_upgrade_def(upgrade_id: String) -> Dictionary:
	for u in GameCatalog.META_UPGRADES:
		if u["id"] == upgrade_id:
			return u
	return {}


func get_upgrade_cost(upgrade_id: String) -> int:
	var def := get_upgrade_def(upgrade_id)
	if def.is_empty():
		return 999999
	var lvl := get_upgrade_level(upgrade_id)
	return int(def["base_cost"]) + lvl * int(def["cost_step"])


func can_purchase(upgrade_id: String) -> bool:
	var def := get_upgrade_def(upgrade_id)
	if def.is_empty():
		return false
	var lvl := get_upgrade_level(upgrade_id)
	var max_lvl := int(def["max_level"])
	if max_lvl > 0 and lvl >= max_lvl:
		return false
	return gold >= get_upgrade_cost(upgrade_id)


func purchase_upgrade(upgrade_id: String) -> bool:
	if not can_purchase(upgrade_id):
		return false
	var cost := get_upgrade_cost(upgrade_id)
	gold -= cost
	upgrades[upgrade_id] = get_upgrade_level(upgrade_id) + 1
	write_save()
	return true


func select_champion(champion_id: String) -> void:
	if GameCatalog.CHAMPIONS.has(champion_id):
		selected_champion = champion_id
		write_save()


func select_map_tier(tier: int) -> void:
	if GameCatalog.MAP_TIERS.has(tier):
		selected_map_tier = tier
		write_save()


func select_map(map_id: String) -> void:
	if GameCatalog.MAPS.has(map_id):
		selected_map = map_id
		write_save()


func select_difficulty(diff_id: String) -> void:
	if GameCatalog.DIFFICULTIES.has(diff_id):
		selected_difficulty = diff_id
		write_save()


func save_net_prefs(url: String, nickname: String) -> void:
	var clean_url := url.strip_edges()
	var clean_name := nickname.strip_edges()
	if clean_url != "":
		server_url = clean_url
	if clean_name != "":
		player_nickname = clean_name.substr(0, 16)
	write_save()


func record_tutorial_clear(bonus_gold: int = 300) -> int:
	if tutorial_completed:
		return 0
	tutorial_completed = true
	gold += bonus_gold
	write_save()
	return bonus_gold


func record_run_result(earned_gold: int, kills: int, won: bool) -> void:
	gold += earned_gold
	total_runs += 1
	if won:
		victories += 1
	if kills > best_kills:
		best_kills = kills
	write_save()
