extends Node
## Autoload `MetaProgression`: Persistent lobby progression saved to `user://anima_swarm_save.json`.

signal save_updated

const SAVE_PATH := "user://anima_swarm_save.json"
const HERO_FIRST_WIN := 120
var active_save_path: String = SAVE_PATH

var gold: int = 260
var selected_champion: String = "yasuo"
var selected_map: String = "warehouse"
var selected_map_tier: int = 1
var selected_difficulty: String = "story"
var server_url: String = "ws://127.0.0.1:9080"
var player_nickname: String = "星糖队员"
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

# These records are local, never part of a peer's combat stats or RNG. Stamp
# ownership is derived from monotone records, not a second mutable claim list.
var career_kills: int = 0
var best_combo: int = 0
var most_evolutions: int = 0
var hero_wins: Dictionary = {}
var hero_bests: Dictionary = {}
var cleared_maps: Dictionary = {}
var best_clear_tier: int = 0
var best_clear_difficulty: int = 0
var last_stamp_bonus: int = 0
var last_stamp_count: int = 0
var _new_stamps: PackedStringArray = []


func _ready() -> void:
	var uargs: PackedStringArray = OS.get_cmdline_user_args()
	var p_idx: int = uargs.find("--profile")
	if p_idx >= 0 and uargs.size() > p_idx + 1:
		var clean_prof: String = uargs[p_idx + 1].strip_edges()
		if clean_prof != "":
			active_save_path = "user://anima_swarm_save_%s.json" % clean_prof
			player_nickname = "队员·" + clean_prof.to_upper()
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
	gold = maxi(0, int(data.get("gold", 260)))
	selected_champion = str(data.get("selected_champion", "yasuo"))
	selected_map = str(data.get("selected_map", "warehouse"))
	if not GameCatalog.CHAMPIONS.has(selected_champion):
		selected_champion = "yasuo"
	if not GameCatalog.MAPS.has(selected_map):
		selected_map = "warehouse"
	selected_map_tier = clampi(int(data.get("selected_map_tier", 1)), 1, 3)
	selected_difficulty = str(data.get("selected_difficulty", "story"))
	if selected_difficulty == "hardcore":
		selected_difficulty = "hard"
	elif selected_difficulty == "nightmare":
		selected_difficulty = "extreme"
	if not GameCatalog.DIFFICULTIES.has(selected_difficulty):
		selected_difficulty = "story"
	server_url = str(data.get("server_url", "ws://127.0.0.1:9080"))
	player_nickname = str(data.get("player_nickname", "星糖队员"))
	total_runs = maxi(0, int(data.get("total_runs", 0)))
	victories = maxi(0, int(data.get("victories", 0)))
	best_kills = maxi(0, int(data.get("best_kills", 0)))
	tutorial_completed = bool(data.get("tutorial_completed", false))
	# A legacy profile knows at least its best single run; never guess which
	# character/map was used by attributing historical wins to today's pick.
	career_kills = maxi(best_kills, int(data.get("career_kills", 0)))
	best_combo = maxi(0, int(data.get("best_combo", 0)))
	most_evolutions = maxi(0, int(data.get("most_evolutions", 0)))
	hero_wins = _read_records(data.get("hero_wins"), GameCatalog.CHAMPION_ORDER)
	hero_bests = _read_records(data.get("hero_bests"), GameCatalog.CHAMPION_ORDER)
	cleared_maps = _read_records(data.get("cleared_maps"), GameCatalog.MAP_ORDER)
	best_clear_tier = clampi(int(data.get("best_clear_tier", 0)), 0, GameCatalog.MAP_TIER_ORDER.size())
	best_clear_difficulty = clampi(int(data.get("best_clear_difficulty", 0)), 0, GameCatalog.DIFFICULTY_ORDER.size())
	var saved_up: Variant = data.get("upgrades", {})
	for upgrade in GameCatalog.META_UPGRADES:
		var id: String = upgrade["id"]
		var level: Variant = saved_up.get(id, 0) if saved_up is Dictionary else 0
		upgrades[id] = clampi(int(level), 0, int(upgrade["max_level"])) if level is int or level is float else 0


func _read_records(saved: Variant, ids: Array[String]) -> Dictionary:
	var records: Dictionary = {}
	if saved is Dictionary:
		for id in ids:
			var value: Variant = saved.get(id)
			if (value is int or value is float) and value > 0:
				records[id] = int(value)
	return records


func write_save() -> void:
	# Commit the wallet and the records used to award stamps together.
	var temp_path := active_save_path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		push_warning("无法写入星糖存档。")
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
		"career_kills": career_kills,
		"best_combo": best_combo,
		"most_evolutions": most_evolutions,
		"hero_wins": hero_wins,
		"hero_bests": hero_bests,
		"cleared_maps": cleared_maps,
		"best_clear_tier": best_clear_tier,
		"best_clear_difficulty": best_clear_difficulty,
	}
	var written := file.store_string(JSON.stringify(payload, "\t"))
	file.close()
	if not written or DirAccess.rename_absolute(temp_path, active_save_path) != OK:
		push_warning("星糖存档保存失败，已保留上次记录。")
		return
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


func record_run_result(earned_gold: int, kills: int, won: bool, champion_id: String = "",
		map_id: String = "", tier: int = 0, difficulty_id: String = "", finished: bool = true,
		player: Dictionary = {}) -> void:
	gold += maxi(0, earned_gold)
	last_stamp_bonus = 0
	last_stamp_count = 0
	_new_stamps.clear()
	# Retiring still banks the gold already earned but cannot farm stamp rewards.
	if not finished:
		write_save()
		return
	var before := get_stamp_rows()
	var cid := champion_id if GameCatalog.CHAMPIONS.has(champion_id) else selected_champion
	var mid := map_id if GameCatalog.MAPS.has(map_id) else selected_map
	var diff := difficulty_id if GameCatalog.DIFFICULTIES.has(difficulty_id) else selected_difficulty
	total_runs += 1
	career_kills += maxi(0, kills)
	best_kills = maxi(best_kills, kills)
	best_combo = maxi(best_combo, int(player.get("best_combo", 0)))
	var evolutions := 0
	for slot in player.get("weapons", []):
		if slot.get("evolved", false):
			evolutions += 1
	most_evolutions = maxi(most_evolutions, evolutions)
	hero_bests[cid] = maxi(int(hero_bests.get(cid, 0)), kills)
	if won:
		victories += 1
		hero_wins[cid] = int(hero_wins.get(cid, 0)) + 1
		cleared_maps[mid] = 1
		best_clear_tier = maxi(best_clear_tier, tier if GameCatalog.MAP_TIERS.has(tier) else selected_map_tier)
		best_clear_difficulty = maxi(best_clear_difficulty, GameCatalog.DIFFICULTY_ORDER.find(diff) + 1)
	var after := get_stamp_rows()
	for i in after.size():
		if before[i]["current"] < after[i]["target"] and after[i]["current"] == after[i]["target"]:
			_new_stamps.append(str(after[i]["title"]))
			last_stamp_bonus += int(after[i]["bonus"])
	last_stamp_count = _new_stamps.size()
	gold += last_stamp_bonus
	write_save()


func _goal(section: String, title: String, current: int, target: int, bonus: int, featured: bool = false) -> Dictionary:
	return {"section": section, "title": title, "current": mini(current, target),
		"target": target, "bonus": bonus, "featured": featured}


func get_stamp_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = [
		_goal("冒险手记", "单局击破", best_kills, 50, 60, true),
		_goal("冒险手记", "最高连击", best_combo, 25, 100),
		_goal("冒险手记", "同局进化超武", most_evolutions, 2, 120),
		_goal("冒险手记", "累计胜利", victories, 3, 160),
		_goal("冒险手记", "累计击破", career_kills, 5000, 240),
	]
	for cid in GameCatalog.CHAMPION_ORDER:
		var hero := str(GameCatalog.CHAMPIONS[cid]["name"])
		rows.append(_goal("伙伴首胜", hero + "首胜", int(hero_wins.get(cid, 0)), 1, HERO_FIRST_WIN, cid == selected_champion))
	for mid in GameCatalog.MAP_ORDER:
		var place := str(GameCatalog.MAPS[mid]["name"])
		rows.append(_goal("远征印章", "通关" + place, int(cleared_maps.get(mid, 0)), 1, 90, mid == selected_map))
	rows.append(_goal("远征印章", "通关北翼突破或以上", int(best_clear_tier >= 2), 1, 150, selected_map_tier >= 2))
	rows.append(_goal("远征印章", "通关双翼远征", int(best_clear_tier >= 3), 1, 240, selected_map_tier == 3))
	rows.append(_goal("远征印章", "通关困难或以上", int(best_clear_difficulty >= 2), 1, 180, selected_difficulty != "story"))
	rows.append(_goal("远征印章", "通关极难", int(best_clear_difficulty >= 3), 1, 300, selected_difficulty == "extreme"))
	return rows


func _stamp_text(row: Dictionary) -> String:
	var counter := " %d/%d" % [row["current"], row["target"]] if int(row["target"]) > 1 else ""
	return "%s%s  +%d金" % [row["title"], counter, row["bonus"]]


func get_stamp_summary() -> String:
	var rows := get_stamp_rows()
	var count := 0
	var next: Dictionary = {}
	for row in rows:
		if row["current"] == row["target"]:
			count += 1
		elif next.is_empty() or (row["featured"] and not next["featured"]):
			next = row
	var hint := "全图鉴达成！" if next.is_empty() else _stamp_text(next)
	return "星糖图鉴 %d/%d · %s" % [count, rows.size(), hint]


func get_stamp_book() -> String:
	var lines := PackedStringArray()
	var section := ""
	for row in get_stamp_rows():
		if section != row["section"]:
			section = row["section"]
			lines.append("【%s】" % section)
		var mark := "★" if row["current"] == row["target"] else "☆"
		lines.append(mark + "  " + _stamp_text(row))
	lines.append("★ 已解锁 · 结算自动发奖，每枚限领一次")
	return "\n".join(lines)


func get_champion_record(champion_id: String) -> String:
	var wins := int(hero_wins.get(champion_id, 0))
	var best := int(hero_bests.get(champion_id, 0))
	if wins == 0:
		return "首胜 +%d 金" % HERO_FIRST_WIN + (" · 最高 %d" % best if best > 0 else "")
	return "★ %d 胜 · 最高 %d" % [wins, best]


func get_run_stamp_summary() -> String:
	if last_stamp_count > 0:
		var names := "、".join(_new_stamps.slice(0, 2))
		var count := "等 %d 枚印章" % last_stamp_count if last_stamp_count > 2 else ""
		return "新印章：%s%s · 额外 +%d 金" % [names, count, last_stamp_bonus]
	return get_stamp_summary()
