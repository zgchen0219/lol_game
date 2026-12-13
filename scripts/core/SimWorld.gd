class_name SimWorld
extends RefCounted
## Deterministic battle simulation. All game timers use simulation dt, never wall time.
## Inputs, combo rewards, spawn rotation and boss patterns are shared by local and co-op play.
## Manual aim targets the cursor; auto mode prioritizes nearby threats and live pillar objectives.

const WORLD_HALF_SIZE: float = 80.0
const MAX_WEAPON_SLOTS: int = 5
const MAX_PASSIVE_SLOTS: int = 6
const COMBO_WINDOW: float = 2.8
const INPUT_BUFFER: float = 0.16
const SWORD_WALL_WARNING: float = 1.65
const RUSH_DURATION: float = 9.0
const ENDURANCE_BOSS_TIME: float = 600.0
const BOSS_PILLAR_HP_RATIO: float = 0.75
const BOSS_PHASE_TWO_HP_RATIO: float = 0.52
const OPENING_FORMATION_TIMES: Array[float] = [5.0, 12.8, 23.0]
const OPENING_TACTIC_WINDOW: float = 35.0

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var map_id: String = "warehouse"
var map_tier: int = 1
var unlocked_gates: Dictionary = {}
var _gate2_spawned: bool = false
var _gate3_spawned: bool = false
var _gate_rewards_spawned: Dictionary = {}
var sanctum_cleared: bool = false
var _sanctum_support_timer: float = 10.0
var difficulty_id: String = "hard"
var meta_upgrades: Dictionary = {}
var target_boss_time: float = 240.0
var is_coop: bool = false
var tutorial_mode: bool = false
var tutorial_director: TutorialDirector
var tutorial_reward_gold: int = 0

var tick: int = 0
var elapsed_time: float = 0.0
var interest_timer: float = 30.0
var kill_count: int = 0
var wave_index: int = 1
var boss_spawned: bool = false
var outcome: String = "playing"

# Legacy singleplayer convenience accessors (strictly proxy `players[0]`; each player owns independent data!)
var team_level: int:
	get:
		return int(players[0]["level"]) if not players.is_empty() else 1
	set(val):
		if not players.is_empty():
			players[0]["level"] = val

var team_exp: float:
	get:
		return float(players[0]["exp"]) if not players.is_empty() else 0.0
	set(val):
		if not players.is_empty():
			players[0]["exp"] = val

var team_exp_to_next: float:
	get:
		return float(players[0]["exp_to_next"]) if not players.is_empty() else 42.0
	set(val):
		if not players.is_empty():
			players[0]["exp_to_next"] = val

var session_gold: int:
	get:
		return int(players[0]["session_gold"]) if not players.is_empty() else 0
	set(val):
		if not players.is_empty():
			players[0]["session_gold"] = val

var tactical_credits: int:
	get:
		return int(players[0]["credits"]) if not players.is_empty() else 35
	set(val):
		if not players.is_empty():
			players[0]["credits"] = val

var reroll_cost: int:
	get:
		return int(players[0]["reroll_cost"]) if not players.is_empty() else 15
	set(val):
		if not players.is_empty():
			players[0]["reroll_cost"] = val

# Boss Locked Gladiator Arena & Pillar Wipe Mechanic
var boss_arena_active: bool = false
var boss_arena_x: float = 0.0
var boss_arena_z: float = 0.0
var boss_arena_radius: float = 20.5
var pillar_channel_timer: float = 0.0
var pillar_channel_max: float = 11.5
var _arena_burn_accum: float = 0.0
var _p1_pillars_spawned: bool = false
var _p2_pillar_cooldown: float = 22.0

# Interactive Yuumi Mini-Quest State (`vases` or `yarn_ball`)
var active_yuumi_quest: Dictionary = {}

var reactor_buff_timer: float = 0.0

var locked_choice: Dictionary:
	get:
		return players[0]["locked_choice"] if not players.is_empty() else {}
	set(val):
		if not players.is_empty():
			players[0]["locked_choice"] = val

var queued_level_ups: int:
	get:
		return int(players[0]["queued_levels"]) if not players.is_empty() else 0
	set(val):
		if not players.is_empty():
			players[0]["queued_levels"] = val

var players: Array[Dictionary] = []
var enemies: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var zones: Array[Dictionary] = []
var pickups: Array[Dictionary] = []
var obstacles: Array[Dictionary] = []
var crates: Array[Dictionary] = []
var feathers: Array[Dictionary] = []
var summons: Array[Dictionary] = []

var pending_modals: Array:
	get:
		return players[0]["modals"] if not players.is_empty() else []

var fx_queue: Array[Dictionary] = []

var _next_id: int = 1
var _spawn_accum: float = 0.0
var _spawn_anchor_cursor: int = 0
var _crate_maintain_timer: float = 3.5
var _beetle_timer: float = 34.0
var _stampede_timer: float = 24.0
var _rush_index: int = 0
var _rush_timer: float = 0.0
var _rush_start_kills: int = 0
var _rush_target: int = 0
var _airstrike_burst_left: int = 0
var _airstrike_burst_timer: float = 0.0
var _airstrike_origin: Vector2 = Vector2.ZERO
var _airstrike_owner_id: String = ""
var _opening_formation: int = 0
var _elite_milestones: Array[float] = []
var _yuumi_milestones: Array[float] = []
var _encircle_milestones: Array[float] = []
var _belveth_spawned: bool = false
var _trial_wave_timer: float = 0.0
var _trial_spawn_accum: float = 0.0
var _radiant_pulse_counter: int = 0
var _jinx_alt_color: bool = false


func setup(
	seed_val: int,
	roster: Array[Dictionary],
	saved_upgrades: Dictionary,
	boss_time: float = 240.0,
	chosen_map: String = "warehouse",
	chosen_diff: String = "hard",
	coop_mode: bool = false,
	is_tutorial: bool = false
) -> void:
	rng.seed = seed_val
	_spawn_anchor_cursor = 0
	var map_spec: Dictionary = GameCatalog.parse_map_spec(chosen_map)
	map_id = str(map_spec["map_id"])
	map_tier = int(map_spec["tier"])
	unlocked_gates = {"gate_tier2": false, "gate_tier3": false}
	_gate2_spawned = false
	_gate3_spawned = false
	_gate_rewards_spawned.clear()
	sanctum_cleared = false
	_sanctum_support_timer = 10.0
	difficulty_id = chosen_diff if GameCatalog.DIFFICULTIES.has(chosen_diff) else "hard"
	meta_upgrades = saved_upgrades.duplicate(true)
	target_boss_time = boss_time
	tutorial_mode = is_tutorial and not coop_mode and roster.size() <= 1
	tutorial_director = null
	tutorial_reward_gold = 0
	is_coop = coop_mode or (roster.size() > 1)
	if tutorial_mode:
		map_id = "warehouse"
		map_tier = 3
		difficulty_id = "story"

	# The opening minute keeps its rhythm in 4, 7 and 15 minute runs. Extra time
	# adds distinct encounters instead of stretching the first upgrade/elite wait.
	_elite_milestones.clear()
	_yuumi_milestones.clear()
	_encircle_milestones.clear()
	_rush_index = 0
	_rush_timer = 0.0
	_opening_formation = 0
	_stampede_timer = 66.0
	for beat in range(0, int(target_boss_time), 64):
		if beat + 38 < target_boss_time - 12.0:
			_elite_milestones.append(float(beat + 38))
		if beat + 56 < target_boss_time - 8.0:
			_encircle_milestones.append(float(beat + 56))
		if beat + 26 < target_boss_time - 45.0 and (target_boss_time < 480.0 or beat % 128 == 0):
			_yuumi_milestones.append(float(beat + 26))

	_build_map_layout()
	if tutorial_mode:
		var training_roster: Array[Dictionary] = [{"id": "p1", "name": "新兵爆米", "champion_id": "jinx", "upgrades": saved_upgrades}]
		_init_players(training_roster)
		tutorial_director = TutorialDirector.new(self)
		tutorial_director.build_layout()
		return
	_init_players(roster)

	# Two visible opening groups, close enough to engage immediately but not on top of the player.
	for _c in range(2):
		_spawn_enemy_cluster("swarmling", 3, rng.randf_range(9.5, 12.5))
	if _uses_tactical_curve():
		_build_opening_props()
	for _b in range(13 if _uses_tactical_curve() else 15):
		_spawn_random_crate()

	var mdef: Dictionary = GameCatalog.MAPS[map_id]
	var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
	var cdef0: Dictionary = GameCatalog.CHAMPIONS[str(players[0]["champion_id"])]
	fx_queue.append({
		"type": "banner",
		"text": "%s · %s" % [str(mdef["name"]), str(ddef["name"])],
		"subtext": _opening_map_tip() if _uses_tactical_curve() else "%s · 移动自动攻击，收集星糖升级。每 10 连击缩短技能冷却！" % str(cdef0["combat_style"]),
		"tone": "info",
	})


func _alloc_id() -> int:
	var cur: int = _next_id
	_next_id += 1
	return cur


func _uses_tactical_curve() -> bool:
	# Keep the established co-op layout, stats and simulation event order.
	return not is_coop and not tutorial_mode


func _opening_map_tip() -> String:
	match map_id:
		"outskirts":
			return "先绕看板把追兵聚拢，再踩粉圈叫空袭。跑出圈外的追兵炸不到。"
		"lab":
			return "把怪带到青圈再踩反应堆，冻住身边追兵，趁超频收割。"
		_:
			return "从两侧货柜间引怪，踩蓝圈启动扫射。红桶可瞄准点爆。"


func _build_opening_props() -> void:
	# Authored near-spawn props teach the same geometry that the outer map uses.
	# Leave two escape routes and a clear path between spawn and the first device.
	match map_id:
		"warehouse":
			for side: float in [-1.0, 1.0]:
				_add_map_obstacle(side * 7.0, -5.2, 1.75, 2.4, 2.75, "shipping_container")
				_spawn_sector_crate("explosive_barrel", Vector2(side * 3.25, -8.0), 95.0)
		"outskirts":
			for side: float in [-1.0, 1.0]:
				_add_map_obstacle(5.5, side * 5.4, 1.25, 1.65, 2.65, "holo_billboard")
			_spawn_sector_crate("supply_crate", Vector2(12.0, 6.6), 90.0)
			_spawn_sector_crate("explosive_barrel", Vector2(12.0, -6.5), 95.0)
		"lab":
			for side: float in [-1.0, 1.0]:
				_add_map_obstacle(-5.5, side * 6.0, 1.5, 1.6, 2.55, "cryo_vat")
				_spawn_sector_crate("cryo_canister", Vector2(-10.2, side * 4.8), 105.0)


func _build_map_layout() -> void:
	obstacles.clear()
	_add_map_obstacle(0, 46, 46, 1, 3.6, "sector_wall")
	_add_map_obstacle(-46, 0, 1, 46, 3.6, "sector_wall")
	if map_tier >= 2:
		for side: float in [-1.0, 1.0]:
			_add_map_obstacle(side * 26.5, -46, 19.5, 1, 3.6, "sector_wall")
			_add_map_obstacle(side * 46, -62, 1, 16, 3.6, "sector_wall")
		_add_map_obstacle(0, -78, 46, 1, 3.6, "sector_wall")
		_add_map_obstacle(0, -46, 7, 1.1, 3.8, "laser_gate", "gate_tier2")
	else:
		_add_map_obstacle(0, -46, 46, 1, 3.6, "sector_wall")
	if map_tier >= 3:
		for side: float in [-1.0, 1.0]:
			_add_map_obstacle(46, side * 26.5, 1, 19.5, 3.6, "sector_wall")
			_add_map_obstacle(62, side * 46, 16, 1, 3.6, "sector_wall")
		_add_map_obstacle(78, 0, 1, 46, 3.6, "sector_wall")
		_add_map_obstacle(46, 0, 1.1, 7, 4, "laser_gate_sanctum", "gate_tier3")
	else:
		_add_map_obstacle(46, 0, 1, 46, 3.6, "sector_wall")

	match map_id:
		"warehouse":
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					_add_map_obstacle(sx * 26, sz * 22, 4, 2, 4.4, "shipping_container")
					_add_map_obstacle(sx * 34, sz * 8, 2, 4, 4.4, "shipping_container")
			for pt: Vector2 in [Vector2(-32, 0), Vector2(32, 0), Vector2(0, -32), Vector2(0, 32)]:
				_add_map_obstacle(pt.x, pt.y, 1.6, 1.6, 6.5, "crane_pylon")
		"outskirts":
			for pt: Vector2 in [Vector2(-34, -20), Vector2(34, -20), Vector2(-34, 20), Vector2(34, 20), Vector2(-20, -35), Vector2(20, 35)]:
				_add_map_obstacle(pt.x, pt.y, 5, 3.2, 4.6, "neon_shop")
			for pt: Vector2 in [Vector2(-25, -12), Vector2(25, 12), Vector2(-24, 20), Vector2(24, -20), Vector2(-11, 31), Vector2(11, -31)]:
				_add_map_obstacle(pt.x, pt.y, 2.4, 0.85, 5.6, "holo_billboard")
		"lab":
			for i in range(6):
				var point: Vector2 = Vector2.from_angle((float(i) + 0.25) * TAU / 6.0) * 27.0
				_add_map_obstacle(point.x, point.y, 2.4, 2.4, 5, "cryo_vat")
			for side: float in [-1.0, 1.0]:
				_add_map_obstacle(side * 34, 0, 1.2, 4, 3, "lab_bulkhead")
				_add_map_obstacle(0, side * 34, 4, 1.2, 3, "lab_bulkhead")

	for pt in [Vector2(-24.0, 0.0), Vector2(24.0, 0.0), Vector2(0.0, 26.0)]:
		zones.append({
			"id": _alloc_id(),
			"kind": "healing_beacon",
			"owner_id": "",
			"x": pt.x, "z": pt.y, "radius": 2.8,
			"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
			"timer": 999999.0, "duration": 38.0, "tick_timer": 0.0,
			"progress": 1.0, "damage": 0.0, "evolved": false,
			"color": Color("#38f2af"),
		})

	var dev_color: Color = GameCatalog.MAPS[map_id]["accent"]
	var dev_points: Array[Vector2] = [Vector2(-19.0, -17.0), Vector2(19.0, 17.0)]
	if _uses_tactical_curve():
		match map_id:
			"outskirts":
				dev_points = [Vector2(11.5, 0.0), Vector2(-19.0, 17.0)]
			"lab":
				dev_points = [Vector2(-11.5, 0.0), Vector2(19.0, 17.0)]
			_:
				dev_points = [Vector2(0.0, -11.5), Vector2(19.0, 17.0)]
	for dev_i in range(dev_points.size()):
		var dev_pos: Vector2 = dev_points[dev_i]
		var opening_device: bool = _uses_tactical_curve() and dev_i == 0
		zones.append({
			"id": _alloc_id(),
			"kind": "map_device",
			"owner_id": "",
			"x": dev_pos.x, "z": dev_pos.y, "radius": 3.2,
			"angle": 0.0, "arc": TAU, "length": 26.0, "width": 2.2,
			"timer": 0.0, "duration": 40.0, "tick_timer": 0.0,
			"progress": (1.0 if opening_device else 0.48) if _uses_tactical_curve() else 0.65,
			"damage": 0.0, "evolved": false,
			"color": dev_color, "opening_device": opening_device,
		})

	for shrine_pt in [Vector2(0.0, -22.0), Vector2(-34.0, 28.0), Vector2(34.0, -28.0)]:
		zones.append({
			"id": _alloc_id(),
			"kind": "cursed_shrine",
			"owner_id": "",
			"x": shrine_pt.x, "z": shrine_pt.y, "radius": 3.0,
			"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
			"timer": 999999.0, "duration": 999999.0, "tick_timer": 0.0,
			"progress": 0.0, "damage": 0.0, "evolved": false,
			"color": Color("#ff2a55"),
		})

	var slot_pts: Array = [Vector2(17.0, -15.0), Vector2(-17.0, 15.0)]
	if map_id == "outskirts":
		slot_pts.append(Vector2(0.0, 16.0))
		slot_pts.append(Vector2(-30.0, -30.0))
	for spt in slot_pts:
		zones.append({
			"id": _alloc_id(),
			"kind": "gamble_slot",
			"owner_id": "",
			"x": spt.x, "z": spt.y, "radius": 2.8,
			"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
			"timer": 0.0, "duration": 18.0, "tick_timer": 0.0,
			"progress": 0.0, "damage": 0.0, "evolved": false,
			"color": Color("#ffe066"),
		})


func _add_map_obstacle(x: float, z: float, half_w: float, half_d: float, height: float, theme: String, gate_id: String = "") -> void:
	obstacles.append({
		"id": _alloc_id(), "x": x, "z": z, "half_w": half_w, "half_d": half_d,
		"height": height, "theme": theme, "active": true, "gate_id": gate_id,
	})


func _spawn_random_crate() -> void:
	if boss_arena_active:
		return
	var anchor: Dictionary = _first_alive_player() if not players.is_empty() else {"x": 0.0, "z": 0.0}
	var pos: Vector2 = _find_open_point_near(float(anchor["x"]), float(anchor["z"]), 12.0, 42.0)
	var is_barrel: bool = rng.randf() < 0.45
	crates.append({
		"id": _alloc_id(),
		"kind": "explosive_barrel" if is_barrel else "supply_crate",
		"x": pos.x,
		"z": pos.y,
		"radius": 0.95,
		"hp": 80.0 if is_barrel else 95.0,
		"hurt_flash": 0.0,
	})


func _init_players(roster: Array[Dictionary]) -> void:
	var count: int = maxi(1, roster.size())
	for idx in range(roster.size()):
		var entry: Dictionary = roster[idx]
		var cid: String = str(entry.get("champion_id", "yasuo"))
		if not GameCatalog.CHAMPIONS.has(cid):
			cid = "yasuo"
		var cdef: Dictionary = GameCatalog.CHAMPIONS[cid]
		var angle: float = (float(idx) / float(count)) * TAU
		var sx: float = cos(angle) * 2.5 if count > 1 else 0.0
		var sz: float = sin(angle) * 2.5 if count > 1 else 0.0

		var raw_p_upg: Variant = entry.get("upgrades", null)
		var p_upg: Dictionary = (raw_p_upg as Dictionary).duplicate(true) if typeof(raw_p_upg) == TYPE_DICTIONARY else meta_upgrades.duplicate(true)

		var p: Dictionary = {
			"id": str(entry.get("id", "p1")),
			"name": str(entry.get("name", "星糖队员")),
			"champion_id": cid,
			"meta_upgrades": p_upg,
			"level": 1,
			"exp": 0.0,
			"exp_to_next": 42.0,
			"kills": 0,
			"combo_count": 0, "best_combo": 0, "combo_timer": 0.0,
			"e_buffer": 0.0, "r_buffer": 0.0,
			"session_gold": 0,
			"credits": 35,
			"reroll_cost": 15,
			"locked_choice": {},
			"modals": [],
			"queued_levels": 0,
			"modal_grace_timer": 0.0,
			"x": sx, "y": 0.0, "z": sz,
			"vx": 0.0, "vy": 0.0, "vz": 0.0,
			"radius": 0.72,
			"facing_x": 0.0, "facing_z": 1.0,
			"aim_x": 0.0, "aim_z": 6.0,
			"aim_mode": "auto",
			"hp": float(cdef["base_hp"]),
			"shield": 0.0,
			"shield_timer": 0.0,
			"max_shield": float(cdef["base_hp"]) * 0.55,
			"dead": false,
			"revive_progress": 0.0,
			"skill_e_cd": 0.0,
			"skill_e_max_cd": float(cdef["skill_e_cd"]),
			"e_charges": 2 if cid == "yasuo" else 1,
			"e_max_charges": 2 if cid == "yasuo" else 1,
			"skill_r_cd": 0.0,
			"skill_r_max_cd": float(cdef["skill_r_cd"]),
			"ult_buff_timer": 0.0,
			"dash_timer": 0.0,
			"dash_dir_x": 0.0, "dash_dir_z": 1.0,
			"dash_hit_any": false,
			"invuln_timer": 0.0,
			"jump_pad_cd": 0.0,
			"gene_boost": false,
			"ice_armor_ready": false,
			# Authentic Hero Mechanic States:
			"flow": 0.0,                 # Yasuo 0..100 Flow bar
			"move_charge": 0.0,          # Riven distance accumulator for Bunny Hop
			"hop_count": 0,              # Riven every-2nd-hop knockup counter
			"frenzy_timer": 0.0,         # Briar Blood Frenzy self-taunt state!
			"frenzy_heal_tick": 0.0,
			"jinx_kill_accum": 0,        # Jinx 40-kill threshold counter
			"passive_buff_timer": 0.0,   # Jinx Get Excited! active timer
			"windwall_timer": 0.0,
			"windwall_angle": 0.0,
			"perks": [],
			"weapons": [{
				"id": str(cdef["signature_weapon"]),
				"level": 1,
				"evolved": false,
				"cd_timer": 0.15,
				"orbit_angle": 0.0,
				"slicer_state_timer": 3.6,
				"slicers_visible": true,
				"slicer_hit_cds": {},
				"total_damage": 0,
			}],
			"passives": [],
			"augments": [],
			"traits": {},
			"stats": {
				"max_hp": float(cdef["base_hp"]),
				"hp_regen": 1.0,
				"armor": float(cdef["base_armor"]),
				"damage_mul": 1.0,
				"ability_haste": 0.0,
				"crit_chance": 0.08,
				"crit_mul": 1.75,
				"area_mul": 1.0,
				"duration_mul": 1.0,
				"move_speed": float(cdef["base_speed"]),
				"pickup_radius": 4.2,
				"exp_mul": 1.0,
				"gold_mul": 1.0,
				"luck": 0.0,
				"extra_projectiles": 0,
				"bonus_pierce": 0,
				"skill_haste_mul": 1.0,
				"omnivamp": 0.0,
				"damage_taken_mul": 1.0,
				"armor_pen": 0.0,
				"cc_damage_bonus": 0.0,
			},
			"anim_time": 0.0,
			"hurt_flash": 0.0,
		}
		if _uses_tactical_curve():
			p["opening_device_uses"] = 0
			p["map_device_uses"] = 0
			p["map_device_kills"] = 0
		recompute_player_stats(p, true)
		players.append(p)


func get_player(player_id: String) -> Dictionary:
	for p in players:
		if p["id"] == player_id:
			return p
	return players[0]


func get_player_modals(player_id: String) -> Array:
	if players.is_empty():
		return []
	return get_player(player_id)["modals"] as Array


func has_blocking_modal() -> bool:
	if is_coop or players.is_empty():
		return false
	return not (players[0]["modals"] as Array).is_empty()


func get_coop_scaling() -> Dictionary:
	return GameCatalog.get_coop_scaling(players.size())


func get_settlement_gold(player: Dictionary) -> int:
	return roundi(float(player["session_gold"]) * float(get_coop_scaling()["gold_bonus_mul"]))


func remove_player(player_id: String) -> void:
	if players.size() <= 1:
		return
	for idx in range(players.size()):
		if str(players[idx]["id"]) == player_id:
			var pname: String = str(players[idx]["name"])
			players.remove_at(idx)
			for zi in range(zones.size() - 1, -1, -1):
				if str(zones[zi].get("owner_id", "")) == player_id and str(zones[zi]["kind"]) == "radiant_aura":
					zones.remove_at(zi)
			for si in range(summons.size() - 1, -1, -1):
				if str(summons[si].get("owner_id", "")) == player_id:
					summons.remove_at(si)
			for pk in pickups:
				if str(pk.get("magnet_player_id", "")) == player_id:
					pk["magnet_player_id"] = ""
			var cscale: Dictionary = get_coop_scaling()
			fx_queue.append({
				"type": "banner",
				"text": "⚠ 队友【%s】已离线" % pname,
				"subtext": "小队变更为 %d 人 · 后续血量 ×%.2f · 伤害 ×%.2f · 怪潮 ×%.2f" % [
					players.size(), float(cscale["mob_hp_mul"]), float(cscale["dmg_mul"]), float(cscale["spawn_rate_mul"]),
				],
				"tone": "warning",
			})
			return


func get_passive_level(player: Dictionary, passive_id: String) -> int:
	for slot in player["passives"]:
		if slot["id"] == passive_id:
			return int(slot["level"])
	return 0


func has_perk(player: Dictionary, perk_id: String) -> bool:
	return (player["perks"] as Array).has(perk_id)


func count_player_traits(player: Dictionary) -> Dictionary:
	var counts: Dictionary = {
		"pierce_crit": 0,
		"hyper_plasma": 0,
		"aegis_tank": 0,
		"blood_brawler": 0,
	}
	var c_trait: String = str(GameCatalog.CHAMPIONS[str(player["champion_id"])]["trait"])
	counts[c_trait] = int(counts.get(c_trait, 0)) + 1

	var seen_w: Dictionary = {}
	for w in player["weapons"]:
		var wid: String = str(w["id"])
		if seen_w.has(wid):
			continue
		seen_w[wid] = true
		var wt: String = str(GameCatalog.WEAPONS[wid]["trait"])
		counts[wt] = int(counts.get(wt, 0)) + 1
	return counts


func get_interest_payout(player: Dictionary) -> int:
	var cap: int = 80 if has_perk(player, "perk_compound_interest") else 40
	return mini(cap, int(int(player["credits"]) / 50) * 10)


func consume_fx_events() -> Array[Dictionary]:
	if fx_queue.is_empty():
		return []
	var copy: Array[Dictionary] = fx_queue.duplicate()
	fx_queue.clear()
	return copy


func get_active_objective() -> Dictionary:
	if tutorial_director != null:
		return tutorial_director.get_guide_objective()
	# Highest priority: Active Boss Abyssal Pillars that MUST be focus-fired before wipe!
	var pillar_cnt: int = 0
	for e in enemies:
		if str(e["kind"]) == "boss_pillar":
			pillar_cnt += 1
	if pillar_cnt > 0 and pillar_channel_timer > 0.0:
		return {
			"kind": "pillar_urgent",
			"title": "墨潮糖柱 · 剩余 %d 根" % pillar_cnt,
			"detail": ("%.1f 秒 · 破柱解除巨灵护盾，击破后躲开橙圈。" if _uses_extended_boss_phases() else "%.1f 秒 · 靠近自动锁定，击破后躲开橙圈。") % pillar_channel_timer,
			"progress": clampf(pillar_channel_timer / pillar_channel_max, 0.0, 1.0),
		}

	for e in enemies:
		if bool(e["is_boss"]):
			var suffix: String = " · 浪墙来袭" if int(e["boss_phase"]) == 2 else " · 决战"
			return {
				"kind": "boss",
				"title": str(e["name"]) + suffix,
				"detail": "HP %d / %d" % [maxi(0, ceili(float(e["hp"]))), ceili(float(e["max_hp"]))],
				"progress": clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0),
			}

	if not active_yuumi_quest.is_empty():
		var qtype: String = str(active_yuumi_quest["kind"])
		var t_left: float = float(active_yuumi_quest["timer"])
		if qtype == "vases":
			var left_v: int = _count_yuumi_vases()
			return {
				"kind": "yuumi",
				"title": "星糖猫 · 还剩 %d 只花瓶" % left_v,
				"detail": "%.1f 秒 · 按 C 手动瞄准蓝色花瓶。" % t_left,
				"progress": clampf(t_left / float(active_yuumi_quest["max_timer"]), 0.0, 1.0),
			}
		else:
			return {
				"kind": "yuumi",
				"title": "星糖猫 · 推球入门",
				"detail": "%.1f 秒 · 绕到毛线球后方，推入发光球门。" % t_left,
				"progress": clampf(t_left / float(active_yuumi_quest["max_timer"]), 0.0, 1.0),
			}

	if _rush_timer > 0.0:
		var defeated: int = mini(kill_count - _rush_start_kills, _rush_target)
		return {
			"kind": "sugar_rush",
			"title": "星糖狂潮 · %d / %d" % [defeated, _rush_target],
			"detail": "%.1f 秒 · 限时清怪，赢全队加速和磁吸。" % _rush_timer,
			"progress": float(defeated) / float(_rush_target),
		}

	if _uses_tactical_curve() and not boss_spawned and elapsed_time < OPENING_TACTIC_WINDOW:
		for z in zones:
			if bool(z.get("opening_device", false)) and float(z["progress"]) >= 1.0:
				return {
					"kind": "opening_tactic",
					"title": "突围机关 · " + str(GameCatalog.MAPS[map_id]["subtitle"]).get_slice(" · ", 1),
					"detail": _opening_map_tip(), "progress": 1.0,
					"has_target": true, "target_x": float(z["x"]), "target_z": float(z["z"]),
				}

	for z in zones:
		if z["kind"] == "yuumi_zone":
			return {
				"kind": "yuumi",
				"title": "星糖猫邀请函 · 雷达蓝点",
				"detail": "站进蓝圈，挑战小游戏赢取全队强化。",
				"progress": float(z["progress"]),
			}

	if _trial_wave_timer > 0.0:
		return {
			"kind": "belveth",
			"title": "守点试炼 · 坚持住！",
			"detail": "再坚持 %.1f 秒 · 奖励一张超武金卡。" % _trial_wave_timer,
			"progress": clampf(1.0 - _trial_wave_timer / 12.0, 0.0, 1.0),
		}

	for z in zones:
		if z["kind"] == "belveth_trial":
			return {
				"kind": "belveth",
				"title": "守点试炼 · 雷达紫点",
				"detail": "踩入紫圈，存活 12 秒可得超武金卡。",
				"progress": float(z["progress"]),
			}

	for e in enemies:
		var gate_id: String = str(e.get("unlock_gate_id", ""))
		var sanctum: bool = bool(e.get("is_sanctum_boss", false))
		if gate_id.is_empty() and not sanctum:
			continue
		return {
			"kind": "sector_target",
			"title": str(e["name"]),
			"detail": "HP %d / %d · %s" % [ceili(float(e["hp"])), ceili(float(e["max_hp"])),
				"东翼禁区" if sanctum or gate_id == "gate_tier3" else "北翼封锁门"],
			"progress": clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0),
		}

	return {}


func recompute_player_stats(player: Dictionary, refill_hp: bool = false) -> void:
	var cid: String = str(player["champion_id"])
	var cdef: Dictionary = GameCatalog.CHAMPIONS[cid]
	var prev_max_hp: float = float(player["stats"]["max_hp"])
	var p_meta: Dictionary = player.get("meta_upgrades", meta_upgrades)
	var anima_lvl: int = int(p_meta.get("meta_anima_power", 0))
	var pickup_lvl: int = get_passive_level(player, "pickup_range")
	var proj_lvl: int = get_passive_level(player, "projectiles")
	var dur_lvl: int = get_passive_level(player, "duration")

	var traits: Dictionary = count_player_traits(player)
	player["traits"] = traits

	# Authentic 1,000-HP Additive Stat Buckets (NO runaway 200x multiplication!)
	var max_hp: float = (
		float(cdef["base_hp"])
		+ float(p_meta.get("meta_health", 0)) * 100.0
		+ float(get_passive_level(player, "max_health")) * 150.0
	)
	if bool(player["gene_boost"]):
		max_hp += 180.0
	var hp_regen: float = 1.2 + float(get_passive_level(player, "health_regen")) * 4.0
	var armor: float = (
		float(cdef["base_armor"])
		+ float(p_meta.get("meta_armor", 0)) * 5.0
		+ float(get_passive_level(player, "armor")) * 8.0
	)
	var damage_mul: float = (
		1.0
		+ float(p_meta.get("meta_damage", 0)) * 0.10
		+ float(anima_lvl) * 0.01
		+ float(get_passive_level(player, "damage")) * 0.10
	)
	var ability_haste: float = (
		float(p_meta.get("meta_haste", 0)) * 5.0
		+ float(anima_lvl) * 1.0
		+ float(get_passive_level(player, "ability_haste")) * 10.0
	)
	if bool(player["gene_boost"]):
		ability_haste += 12.0
	var crit_chance: float = (
		0.08
		+ float(p_meta.get("meta_crit", 0)) * 0.04
		+ float(get_passive_level(player, "crit_chance")) * 0.08
	)
	var crit_mul: float = 1.75
	var area_mul: float = 1.0 + float(get_passive_level(player, "area_size")) * 0.11
	var duration_mul: float = 1.0 + float(dur_lvl) * 0.12
	var speed_mul: float = (
		1.0
		+ float(p_meta.get("meta_speed", 0)) * 0.05
		+ float(anima_lvl) * 0.01
		+ float(get_passive_level(player, "move_speed")) * 0.09
	)
	var pickup_radius: float = 4.2 * (1.0 + float(pickup_lvl) * 0.30 + float(anima_lvl) * 0.01)
	var exp_mul: float = 1.0 + float(p_meta.get("meta_exp", 0)) * 0.07 + float(pickup_lvl) * 0.06
	var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
	var gold_mul: float = (1.25 if map_id == "outskirts" else 1.0) * float(ddef["gold_mul"]) * float(GameCatalog.MAP_TIERS[map_tier]["gold_mul"])
	var luck: float = float(p_meta.get("meta_speed", 0)) * 4.0 + float(pickup_lvl) * 8.0

	# Original Wiki Projectile Passive Tier Table: Lv 1/2/3/4/5 -> +1/+1/+2/+2/+3
	var extra_proj: int = 0
	if proj_lvl >= 5:
		extra_proj = 3
	elif proj_lvl >= 3:
		extra_proj = 2
	elif proj_lvl >= 1:
		extra_proj = 1

	var bonus_pierce: int = 0
	var skill_haste_mul: float = 1.0
	var omnivamp: float = 0.0
	var damage_taken_mul: float = 1.0
	var armor_pen: float = 0.0
	var cc_damage_bonus: float = 0.0

	# --- 4 Synergy Trait Breakpoints ---
	if int(traits["pierce_crit"]) >= 2:
		crit_chance += 0.10
		bonus_pierce += 1
	if int(traits["pierce_crit"]) >= 4:
		crit_mul += 0.35

	if int(traits["hyper_plasma"]) >= 2:
		ability_haste += 15.0
	if int(traits["hyper_plasma"]) >= 4:
		ability_haste += 20.0 # Total +35

	if int(traits["aegis_tank"]) >= 2:
		armor += 14.0
		area_mul += 0.12
	if int(traits["aegis_tank"]) >= 4:
		cc_damage_bonus += 0.38

	if int(traits["blood_brawler"]) >= 2:
		max_hp += 180.0
		omnivamp += 0.025
	if int(traits["blood_brawler"]) >= 4:
		damage_mul += 0.28
		omnivamp += 0.025 # Total +5%

	# --- Authentic Champion Innates ---
	match cid:
		"yasuo":
			crit_chance += 0.15
		"jinx":
			if float(player["passive_buff_timer"]) > 0.0:
				speed_mul += 0.35
				ability_haste += 70.0
		"xayah":
			pickup_radius *= 1.20
		"briar":
			hp_regen = 0.0
			omnivamp += 0.05 + float(get_passive_level(player, "health_regen")) * 0.012
			var missing_pct: float = clampf(1.0 - float(player["hp"]) / maxf(1.0, max_hp), 0.0, 0.85)
			speed_mul += missing_pct * 0.28
			damage_mul += missing_pct * 0.42
			if float(player["frenzy_timer"]) > 0.0:
				speed_mul += 0.35
				ability_haste += 65.0
				damage_taken_mul *= 0.75 # 25% DR during Blood Frenzy!
			if float(player["ult_buff_timer"]) > 0.0:
				speed_mul += 0.28
				ability_haste += 45.0
		"riven":
			if float(player["shield"]) > 5.0:
				damage_mul += 0.16
			if float(player["ult_buff_timer"]) > 0.0:
				area_mul += 0.32
				speed_mul += 0.22
		"leona":
			area_mul += (armor / 10.0) * 0.03

	if reactor_buff_timer > 0.0:
		ability_haste += 45.0
		area_mul += 0.24

	for pk in player["perks"]:
		match str(pk):
			"perk_gambler_dice":
				luck += 25.0
			"perk_compound_interest":
				damage_mul += float(int(int(player["credits"]) / 100)) * 0.08
			"perk_armor_shredder":
				armor_pen = maxf(armor_pen, 0.50)
			"perk_risk_berserk":
				damage_taken_mul *= 1.25
				damage_mul += 0.30
				crit_chance += 0.12
			"perk_jackpot_anvil":
				damage_mul += 0.18
			"perk_twin_cast":
				extra_proj += 1
				ability_haste += 20.0
				max_hp *= 0.85
			"perk_golden_touch":
				gold_mul += 0.35

	for aug in player["augments"]:
		match str(aug):
			"glass_cannon":
				damage_mul += 0.38
				crit_mul += 0.25
				max_hp *= 0.75
			"zoomies":
				speed_mul += 0.18
				damage_mul += maxf(0.0, speed_mul - 1.0) * 0.80
			"colossus":
				max_hp += 380.0
				armor += 18.0
				area_mul += 0.25
				speed_mul -= 0.08
			"treasure_cat":
				luck += 30.0
			"overclock":
				ability_haste += 25.0
				skill_haste_mul *= 0.72
			"vampiric_claws":
				omnivamp += 0.04
			"twin_fang":
				extra_proj += 1
				duration_mul += 0.20
				damage_mul -= 0.10

	# Solo growth is earned, not an automatic launch buff: assembled weapons
	# reinforce the full build. Lv4+ slots count, and an evolution counts twice.
	if _uses_tactical_curve():
		var resonance: int = 0
		for slot: Dictionary in player["weapons"]:
			if int(slot["level"]) >= 4:
				resonance += 2 if bool(slot["evolved"]) else 1
		resonance = mini(7, resonance)
		var before: int = int(player.get("arsenal_resonance", 0))
		player["arsenal_resonance"] = resonance
		if before < 3 and resonance >= 3:
			fx_queue.append({
				"type": "banner", "text": "三层共鸣 · 武库成形",
				"subtext": "从现在起，击破敌人能叠加短时糖盾。连续输出就能守住阵地。",
				"tone": "evolve",
			})
			fx_queue.append({"type": "sfx", "sound": "evolve"})
		damage_mul += float(resonance) * 0.045
		ability_haste += float(resonance) * 4.0
		area_mul += float(resonance) * 0.047
		pickup_radius += float(resonance) * 0.29
	elif not tutorial_mode and not boss_spawned and elapsed_time < 30.0:
		var launch: float = 1.0 - smoothstep(8.0, 30.0, elapsed_time)
		damage_mul += 0.35 * launch
		ability_haste += 35.0 * launch
		pickup_radius += 5.0 * launch

	max_hp = maxf(300.0, roundf(max_hp))
	player["max_shield"] = roundf(max_hp * 0.55)

	player["stats"] = {
		"max_hp": max_hp,
		"hp_regen": hp_regen,
		"armor": armor,
		"damage_mul": maxf(0.4, damage_mul),
		"ability_haste": ability_haste,
		"crit_chance": clampf(crit_chance, 0.0, 0.95),
		"crit_mul": crit_mul,
		"area_mul": area_mul,
		"duration_mul": duration_mul,
		"move_speed": float(cdef["base_speed"]) * maxf(0.6, speed_mul),
		"pickup_radius": pickup_radius,
		"exp_mul": exp_mul,
		"gold_mul": gold_mul,
		"luck": luck,
		"extra_projectiles": extra_proj,
		"bonus_pierce": bonus_pierce,
		"skill_haste_mul": skill_haste_mul,
		"omnivamp": omnivamp,
		"damage_taken_mul": damage_taken_mul,
		"armor_pen": armor_pen,
		"cc_damage_bonus": cc_damage_bonus,
	}

	if refill_hp:
		player["hp"] = max_hp
	elif max_hp > prev_max_hp:
		player["hp"] = minf(max_hp, float(player["hp"]) + (max_hp - prev_max_hp))
	else:
		player["hp"] = minf(max_hp, float(player["hp"]))


func step(dt: float, inputs: Dictionary) -> void:
	if outcome != "playing":
		return

	# Deterministic peer leave & reliable modal actions (pick / reroll / lock)
	var left_raw: Variant = inputs.get("_left", [])
	if typeof(left_raw) == TYPE_ARRAY:
		for left_pid in left_raw:
			remove_player(str(left_pid))

	for p_act in players:
		var pid_act: String = str(p_act["id"])
		var cmd_act: Dictionary = inputs.get(pid_act, {})
		var acts_raw: Variant = cmd_act.get("actions", [])
		if typeof(acts_raw) == TYPE_ARRAY:
			for act in acts_raw:
				if typeof(act) == TYPE_DICTIONARY:
					var ak: String = str(act.get("k", ""))
					if ak == "pick":
						apply_modal_choice(int(act.get("i", 0)), pid_act)
					elif ak == "reroll":
						reroll_current_modal(pid_act)
					elif ak == "lock":
						toggle_lock_choice(int(act.get("i", 0)), pid_act)

	if has_blocking_modal():
		return

	tick += 1
	elapsed_time += dt
	for crate in crates:
		crate["hurt_flash"] = maxf(0.0, float(crate["hurt_flash"]) - dt * 5.0)
	wave_index = mini(9, 1 + int(floor((elapsed_time / target_boss_time) * 8.0)))

	if reactor_buff_timer > 0.0:
		reactor_buff_timer = maxf(0.0, reactor_buff_timer - dt)

	interest_timer -= dt
	if interest_timer <= 0.0:
		interest_timer = 30.0
		for p_econ in players:
			p_econ["reroll_cost"] = maxi(15, int(p_econ["reroll_cost"]) - 6)
			var p_int: int = get_interest_payout(p_econ)
			if p_int > 0:
				p_econ["credits"] = int(p_econ["credits"]) + p_int
				p_econ["session_gold"] = int(p_econ["session_gold"]) + maxi(1, int(p_int / 2))
				fx_queue.append({
					"type": "banner",
					"player_id": str(p_econ["id"]),
					"text": "💰 存款结算：获得 +%d 利息！（当前 %d 战术币）" % [p_int, int(p_econ["credits"])],
					"subtext": "善用战术币 [F] 搜出核心配对被动与超武组件！",
					"tone": "evolve",
				})
				fx_queue.append({"type": "sfx", "player_id": str(p_econ["id"]), "sound": "pickup_gold"})

	if not tutorial_mode:
		_update_milestone_events(dt)
	_update_active_yuumi_quest(dt)
	_update_boss_arena_hazards(dt)
	_update_players(dt, inputs)
	_update_weapons(dt)
	_update_summons(dt)
	_update_feathers(dt)
	_update_projectiles(dt)
	_update_zones(dt)
	_update_enemies(dt)
	_update_pickups(dt)

	if tutorial_director != null:
		tutorial_director.step(dt, inputs)

	# A killing blow wins even when a lingering projectile lands in the same step.
	if outcome != "playing":
		return
	var all_dead: bool = true
	for p in players:
		if not bool(p["dead"]):
			all_dead = false
			break
	if all_dead:
		outcome = "defeat"
		for p_end in players:
			p_end["session_gold"] = int(p_end["session_gold"]) + int(int(p_end["credits"]) / 2)
		fx_queue.append({
			"type": "banner",
			"text": "星糖小队 · 全员倒下" if players.size() > 1 else "防线失守 · 星糖队员倒下",
			"subtext": "站进倒地队友的绿圈 3 秒可救援。" if players.size() > 1 else "先躲开红色预警区，再回头拾取星糖。",
			"tone": "warning",
		})


func _update_milestone_events(dt: float) -> void:
	var cscale: Dictionary = get_coop_scaling()
	if not boss_spawned:
		if map_tier >= 2 and not _gate2_spawned and elapsed_time >= target_boss_time * 0.32:
			_gate2_spawned = true
			_spawn_gatekeeper("gate_tier2", 0.0, -39.0)
		if map_tier == 3 and not _gate3_spawned and elapsed_time >= target_boss_time * 0.60:
			_gate3_spawned = true
			_spawn_gatekeeper("gate_tier3", 39.0, 0.0)
	_crate_maintain_timer -= dt
	if _crate_maintain_timer <= 0.0:
		_crate_maintain_timer = 4.5
		if crates.size() < 15 and not boss_arena_active:
			_spawn_random_crate()

	if _airstrike_burst_left > 0:
		_airstrike_burst_timer -= dt
		if _airstrike_burst_timer <= 0.0:
			_airstrike_burst_left -= 1
			if _uses_tactical_curve():
				_airstrike_burst_timer = 0.38
				_bombard_tactical_area()
			else:
				_airstrike_burst_timer = 0.28
				var anchor: Dictionary = _first_alive_player()
				var bx: float = float(anchor["x"]) + rng.randf_range(-12.0, 12.0)
				var bz: float = float(anchor["z"]) + rng.randf_range(-12.0, 12.0)
				fx_queue.append({"type": "ring_pulse", "x": bx, "z": bz, "radius": 4.5, "color": Color("#ff4fd8"), "duration": 0.35})
				fx_queue.append({"type": "sfx", "sound": "explosion"})
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if hypot_xz(float(e["x"]) - bx, float(e["z"]) - bz) <= 4.5 + float(e["radius"]):
						_damage_enemy(e, 340.0 * float(anchor["stats"]["damage_mul"]), anchor, {}, true)

	if not boss_spawned:
		if _uses_tactical_curve():
			_update_opening_formations()
		_update_sugar_rush(dt, cscale)

	# Encirclement wave.
	while not _encircle_milestones.is_empty() and elapsed_time >= _encircle_milestones[0]:
		_encircle_milestones.pop_front()
		if not boss_spawned:
			_spawn_encirclement_ring()

	# Leave space between a telegraphed stampede, a rush and a ring.
	var prog: float = clampf(elapsed_time / target_boss_time, 0.0, 1.0)
	if not boss_spawned:
		_stampede_timer -= dt
		var beat: float = fmod(elapsed_time, 64.0)
		if _stampede_timer <= 0.0 and (beat < 10.0 or (beat > 25.0 and beat < 52.0)) and target_boss_time - elapsed_time > 5.0:
			_stampede_timer = lerpf(33.0, 23.0, prog)
			_spawn_stampede_formation()

	while not _elite_milestones.is_empty() and elapsed_time >= _elite_milestones[0]:
		_elite_milestones.pop_front()
		if not boss_spawned:
			var elite_cnt: int = 2 if _elite_milestones.is_empty() else 1
			if prog >= 0.45:
				elite_cnt += int(cscale["extra_milestone_elites"])
			for _ec in range(elite_cnt):
				var elite_kind: String = _get_map_gatekeeper_kind() if rng.randf() < 0.50 else "elite_bruiser"
				_spawn_enemy_around_players(elite_kind, 16.0)
			fx_queue.append({
				"type": "banner",
				"text": "精英来袭 · 夺取超武金卡",
				"subtext": "按 C 集火精英，击破后靠近金卡可强化武器。",
				"tone": "warning",
			})

	_beetle_timer -= dt
	if _beetle_timer <= 0.0 and not boss_spawned:
		_beetle_timer = 25.0 if map_id == "outskirts" else 42.0
		_spawn_enemy_around_players("loot_beetle", 15.0)

	while not _yuumi_milestones.is_empty() and elapsed_time >= _yuumi_milestones[0]:
		_yuumi_milestones.pop_front()
		if not boss_spawned:
			_spawn_yuumi_zone()

	if not _belveth_spawned and elapsed_time >= target_boss_time * 0.46 and not boss_spawned:
		_belveth_spawned = true
		_spawn_belveth_totem()

	if _trial_wave_timer > 0.0:
		_trial_wave_timer -= dt
		_trial_spawn_accum += dt
		if _trial_spawn_accum >= 0.42:
			_trial_spawn_accum = 0.0
			var r_t: float = rng.randf()
			var t_kind: String = "baneling" if r_t < 0.30 else ("abyss_hopper" if r_t < 0.62 else "swarmling")
			_spawn_enemy_cluster(t_kind, 3, 13.5)
		if _trial_wave_timer <= 0.0:
			_complete_belveth_trial()

	if not boss_spawned and elapsed_time >= target_boss_time:
		spawn_final_boss()

	# Replace the ordinary spawn stream during the front of a rush. Never build up
	# spawn debt that would explode after the player clears a formation.
	if boss_spawned or _rush_timer > RUSH_DURATION - 4.0:
		return

	var spawn_interval: float = lerpf(0.84, 0.30, prog) / float(cscale["spawn_rate_mul"])
	if _uses_tactical_curve() and elapsed_time < OPENING_TACTIC_WINDOW:
		# Authored pressure arrives in pockets, with time to bait between them.
		spawn_interval *= lerpf(1.42, 1.0, smoothstep(12.0, OPENING_TACTIC_WINDOW, elapsed_time))
	var max_enemies: int = int(cscale["max_enemies"])

	_spawn_accum += dt
	while _spawn_accum >= spawn_interval:
		_spawn_accum -= spawn_interval
		if enemies.size() < max_enemies:
			var roll: float = rng.randf()
			var lab_bonus: float = 0.12 if map_id == "lab" else 0.0
			var kind: String = "swarmling"
			var pack_size: int = rng.randi_range(3, 5) if prog > 0.50 else rng.randi_range(2, 4)

			var allow_exclusive: bool = prog >= 0.03 and (not _uses_tactical_curve() or elapsed_time >= 12.0)
			if allow_exclusive and roll < 0.38:
				var exclusive: Array = GameCatalog.MAPS[map_id]["exclusive_mobs"]
				kind = str(exclusive[0] if roll < 0.19 else exclusive[1])
				pack_size = 2
			else:
				if allow_exclusive:
					roll = (roll - 0.38) / 0.62
				if prog > 0.14 and roll < (0.16 + lab_bonus):
					kind = "baneling"
					pack_size = 2
				elif prog > 0.18 and roll < (0.34 + lab_bonus):
					kind = "abyss_hopper"
					pack_size = 2
				elif prog > 0.24 and roll < 0.56:
					kind = "shellback"
					pack_size = 2
				elif prog > 0.38 and roll < 0.72:
					kind = "spitter"
					pack_size = 2

			if elapsed_time < 10.0:
				pack_size = mini(pack_size, 2)
			pack_size = mini(pack_size, max_enemies - enemies.size())
			_spawn_enemy_cluster(kind, pack_size, rng.randf_range(15.0, 20.5))


func _update_opening_formations() -> void:
	if _opening_formation >= OPENING_FORMATION_TIMES.size():
		return
	var due: float = OPENING_FORMATION_TIMES[_opening_formation]
	if elapsed_time < due or due >= target_boss_time - 5.0:
		return
	var beat: int = _opening_formation
	_opening_formation += 1
	var lead: Dictionary = _first_alive_player()
	var origin := Vector2(float(lead["x"]), float(lead["z"]))
	var corridor := Vector2.UP
	for z in zones:
		if bool(z.get("opening_device", false)):
			corridor = origin.direction_to(Vector2(float(z["x"]), float(z["z"])))
			break
	if corridor.is_zero_approx():
		corridor = Vector2.UP
	var heavy: String
	var hunter: String
	match map_id:
		"outskirts":
			heavy = "coin_snatcher"
			hunter = "neon_stalker"
		"lab":
			heavy = "split_ooze"
			hunter = "abyss_hopper"
		_:
			heavy = "cargo_bulldozer"
			hunter = "mortar_crab"
	for side: float in [-1.0, 1.0]:
		# Approach from both flanks, but leave the path to the marked device open.
		var dir: Vector2 = corridor.rotated(side * (1.77 + float(beat) * 0.22))
		var center: Vector2 = _safe_spawn_point(origin + dir * (12.4 + float(beat) * 0.7), 1.6)
		if center.distance_to(origin) < 9.0:
			center = _find_open_point_near(origin.x, origin.y, 12.4, 15.8)
		fx_queue.append({"type": "ring_pulse", "x": center.x, "z": center.y, "radius": 2.8, "color": Color("#ff8998"), "duration": 0.75})
		for slot in range(5 + beat):
			var kind: String = "swarmling"
			if slot == 0:
				kind = heavy
			elif slot == 1 and (side > 0.0 or beat > 0):
				kind = hunter
			elif slot == 4 and beat > 0:
				kind = "shellback"
			var point: Vector2 = center + dir.orthogonal() * (float(slot % 3) - 1.0) * 1.52 + dir * float(slot / 3) * 1.9
			var e: Dictionary = _spawn_enemy_at(kind, point.x, point.y)
			if kind == hunter:
				# Enough time to get clear of the wave spawn cue, then show the proper attack telegraph.
				e["attack_timer"] = 0.75 + (0.45 if side < 0.0 else 0.0)
	if beat == 0:
		fx_queue.append({"type": "banner", "text": "两翼合围 · 别站在原地", "subtext": _opening_map_tip(), "tone": "warning"})
	elif beat == 1:
		fx_queue.append({"type": "banner", "text": "重装追兵 · 用机关开路", "subtext": "躲过第一轮红色预警，再绕回灯亮的机关。", "tone": "warning"})
	else:
		fx_queue.append({"type": "banner", "text": "交叉追击 · 收集星糖", "subtext": "绕回已清理的路线拾取经验，让第二件武器成形。", "tone": "warning"})


func _update_sugar_rush(dt: float, cscale: Dictionary) -> void:
	var due: float = (34.0 if _uses_tactical_curve() else 14.0) + 64.0 * float(_rush_index)
	if elapsed_time >= due and due + RUSH_DURATION < target_boss_time:
		_rush_index += 1
		var progress: float = elapsed_time / target_boss_time
		var groups: int = 2 + (_rush_index - 1) % 3
		var count: int = roundi((22.0 + progress * 24.0) * float(cscale["spawn_rate_mul"]))
		count = mini(count, int(cscale["max_enemies"]) - enemies.size())
		if count < 10 or _trial_wave_timer > 0.0 or not active_yuumi_quest.is_empty():
			return

		# Compact fans leave escape corridors; explosive cores allow a well-aimed
		# attack to cascade through the formation. No new RNG for the formation itself.
		var anchor: Dictionary = _next_spawn_anchor()
		var origin := Vector2(float(anchor["x"]), float(anchor["z"]))
		var phase: float = float(_rush_index) * 1.37
		for i in range(count):
			var arm: int = i % groups
			var row: int = int(i / groups)
			var angle: float = phase + TAU * float(arm) / groups
			var radial := Vector2.from_angle(angle)
			var point: Vector2 = origin + radial * (12.5 + 1.5 * int(row / 5)) + radial.orthogonal() * (row % 5 - 2) * 1.4
			if row == 0:
				fx_queue.append({"type": "ring_pulse", "x": point.x, "z": point.y, "radius": 3.0, "color": Color("#ffe27e"), "duration": 0.55})
			var e: Dictionary = _spawn_enemy_at("baneling" if row % 8 == 2 else "swarmling", point.x, point.y)
			e["hp"] = maxf(20.0, roundf(float(e["hp"]) * 0.42))
			e["max_hp"] = e["hp"]
			e["contact_damage"] = roundf(float(e["contact_damage"]) * 0.45)
		_rush_timer = RUSH_DURATION
		_rush_start_kills = kill_count
		_rush_target = ceili(count * 0.76)
		fx_queue.append({
			"type": "banner", "text": "星糖狂潮 · %d 路夹击" % groups,
			"subtext": "9 秒内击破 %d 只！优先点爆怪群中的爆破怪。" % _rush_target, "tone": "evolve",
		})
		fx_queue.append({"type": "sfx", "sound": "skill_r"})
	if _rush_timer <= 0.0:
		return
	_rush_timer = maxf(0.0, _rush_timer - dt)
	if kill_count - _rush_start_kills >= _rush_target:
		_rush_timer = 0.0
		reactor_buff_timer = maxf(reactor_buff_timer, 6.0)
		for pk in pickups:
			if str(pk["kind"]) == "access_card" or str(pk["magnet_player_id"]) != "":
				continue
			var collector: Dictionary = _find_nearest_alive_player(float(pk["x"]), float(pk["z"]))
			if not collector.is_empty():
				pk["magnet_player_id"] = str(collector["id"])
		fx_queue.append({
			"type": "banner", "text": "狂潮击破 · 星糖全收",
			"subtext": "全队获得 6 秒急速与范围强化，地面金卡保留。", "tone": "evolve",
		})
		fx_queue.append({"type": "sfx", "sound": "evolve"})
	elif _rush_timer <= 0.0:
		fx_queue.append({
			"type": "banner", "text": "狂潮退去 · %d / %d" % [kill_count - _rush_start_kills, _rush_target],
			"subtext": "下次留好技能，等怪群靠拢再出手。", "tone": "info",
		})


func _spawn_encirclement_ring() -> void:
	var anchor: Dictionary = _first_alive_player()
	var cx: float = float(anchor["x"])
	var cz: float = float(anchor["z"])
	var ring_cnt: int = int(get_coop_scaling()["encircle_count"])
	var ring_r: float = 15.2
	for k in range(ring_cnt):
		var a: float = (float(k) / float(ring_cnt)) * TAU
		var kind: String = "shellback" if (k % 4 == 0) else "swarmling"
		_spawn_enemy_at(kind, cx + cos(a) * ring_r, cz + sin(a) * ring_r)
	fx_queue.append({
		"type": "banner",
		"text": "糖壳包围圈 · 准备突围",
		"subtext": "避开硬壳，朝同一方向攻击，撕开一道缺口。",
		"tone": "warning",
	})
	fx_queue.append({"type": "sfx", "sound": "boss_spawn"})


func _spawn_stampede_formation() -> void:
	var anchor: Dictionary = _first_alive_player()
	var ax: float = float(anchor["x"])
	var az: float = float(anchor["z"])
	var dir_a: float = rng.randf() * TAU
	var perp_x: float = -sin(dir_a)
	var perp_z: float = cos(dir_a)
	var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
	var prog: float = clampf(elapsed_time / target_boss_time, 0.0, 1.0)
	var lane_dmg: float = roundf((260.0 + prog * 180.0) * float(ddef["dmg_mul"]) * float(get_coop_scaling()["dmg_mul"]))

	for lane_i in [-1.5, -0.5, 0.5, 1.5]:
		var lx: float = ax + perp_x * float(lane_i) * 4.4
		var lz: float = az + perp_z * float(lane_i) * 4.4
		zones.append({
			"id": _alloc_id(),
			"kind": "stampede_lane",
			"owner_id": "",
			"x": lx, "z": lz,
			"radius": 0.0, "angle": dir_a, "arc": 0.0,
			"length": 30.0, "width": 2.3,
			"timer": 0.95, "duration": 0.95, "tick_timer": 0.0,
			"progress": 0.0, "damage": lane_dmg, "evolved": false,
			"color": Color("#ff2a55"),
		})
	fx_queue.append({
		"type": "banner",
		"text": "冲锋预警 · 注意红线",
		"subtext": "横向移动，站在两条跑道之间。",
		"tone": "warning",
	})


func _spawn_yuumi_zone() -> void:
	var anchor: Dictionary = _first_alive_player()
	var pos: Vector2 = _find_open_point_near(float(anchor["x"]), float(anchor["z"]), 11.0, 20.0)
	zones.append({
		"id": _alloc_id(),
		"kind": "yuumi_zone",
		"owner_id": "",
		"x": pos.x, "z": pos.y, "radius": 3.2,
		"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
		"timer": 45.0, "duration": 45.0, "tick_timer": 0.0,
		"progress": 0.0, "damage": 0.0, "evolved": false,
		"color": Color("#4deeea"),
	})
	fx_queue.append({
		"type": "banner",
		"text": "星糖猫送来邀请函",
		"subtext": "去雷达蓝点，完成砸花瓶或推球挑战，赢全队强化。",
		"tone": "info",
	})


func _start_interactive_yuumi_quest(cx: float, cz: float, owner_pid: String = "p1") -> void:
	if not active_yuumi_quest.is_empty():
		return
	if tutorial_director != null:
		tutorial_director.start_vase_challenge(Vector2(cx, cz), owner_pid)
		return
	var is_vases: bool = rng.randf() < 0.55
	if is_vases:
		active_yuumi_quest = {
			"kind": "vases",
			"owner_id": owner_pid,
			"last_actor_id": owner_pid,
			"timer": 18.0,
			"max_timer": 18.0,
			"cx": cx, "cz": cz,
		}
		for k in range(7):
			var a: float = (float(k) / 7.0) * TAU
			var vase_pos: Vector2 = _safe_spawn_point(Vector2(cx + cos(a) * 8.2, cz + sin(a) * 8.2), 1.1)
			crates.append({
				"id": _alloc_id(),
				"kind": "yuumi_vase",
				"x": vase_pos.x, "z": vase_pos.y,
				"radius": 0.90,
				"hp": 105.0,
				"hurt_flash": 0.0,
			})
		fx_queue.append({
			"type": "banner",
			"text": "星糖猫 · 18 秒砸碎 7 只花瓶",
			"subtext": "按 C 切换手动瞄准，鼠标指向蓝色花瓶。",
			"tone": "info",
		})
	else:
		var goal_pos: Vector2 = _find_open_point_near(cx, cz, 12.5, 16.0)
		var ball_pos: Vector2 = _safe_spawn_point(Vector2(cx + 2.2, cz), 1.1)
		active_yuumi_quest = {
			"kind": "yarn_ball",
			"owner_id": owner_pid,
			"last_actor_id": owner_pid,
			"timer": 22.0,
			"max_timer": 22.0,
			"ball_x": ball_pos.x,
			"ball_z": ball_pos.y,
			"ball_vx": 0.0,
			"ball_vz": 0.0,
			"goal_x": goal_pos.x,
			"goal_z": goal_pos.y,
			"goal_r": 3.4,
		}
		fx_queue.append({
			"type": "banner",
			"text": "星糖猫 · 22 秒推球入门",
			"subtext": "绕到毛线球后方，把它推入发光球门。",
			"tone": "info",
		})
	fx_queue.append({"type": "sfx", "sound": "level_up"})


func _count_yuumi_vases() -> int:
	var cnt: int = 0
	for c in crates:
		if str(c["kind"]) == "yuumi_vase":
			cnt += 1
	return cnt


func _clear_yuumi_vases() -> void:
	for i in range(crates.size() - 1, -1, -1):
		if str(crates[i]["kind"]) == "yuumi_vase":
			crates.remove_at(i)


func _update_active_yuumi_quest(dt: float) -> void:
	if active_yuumi_quest.is_empty():
		return
	active_yuumi_quest["timer"] = float(active_yuumi_quest["timer"]) - dt
	var qkind: String = str(active_yuumi_quest["kind"])

	if qkind == "vases":
		if _count_yuumi_vases() == 0:
			active_yuumi_quest = {}
			if tutorial_director != null:
				tutorial_director.on_event("vases_complete")
			for py in players:
				_open_yuumi_modal(py)
			fx_queue.append({
				"type": "banner",
				"text": "花瓶全碎 · 挑战成功！",
				"subtext": "每位队员可选择一项星糖猫强化。",
				"tone": "evolve",
			})
			return
	elif qkind == "yarn_ball":
		var bx: float = float(active_yuumi_quest["ball_x"])
		var bz: float = float(active_yuumi_quest["ball_z"])
		var bvx: float = float(active_yuumi_quest["ball_vx"])
		var bvz: float = float(active_yuumi_quest["ball_vz"])

		for p in players:
			if bool(p["dead"]):
				continue
			var dx: float = bx - float(p["x"])
			var dz: float = bz - float(p["z"])
			var d: float = hypot_xz(dx, dz)
			if d <= 1.85 and d > 0.01:
				bvx = (dx / d) * 14.5
				bvz = (dz / d) * 14.5
				active_yuumi_quest["last_actor_id"] = str(p["id"])
				fx_queue.append({"type": "sfx", "player_id": str(p["id"]), "sound": "pickup_exp"})

		var next_ball := Vector2(bx + bvx * dt, bz + bvz * dt)
		if is_point_in_unlocked_bounds(next_ball.x, next_ball.y, 0.7) and not _point_hits_obstacle(next_ball.x, next_ball.y, 0.7):
			bx = next_ball.x
			bz = next_ball.y
		else:
			bvx = 0.0
			bvz = 0.0
		bvx *= exp(-3.2 * dt)
		bvz *= exp(-3.2 * dt)
		active_yuumi_quest["ball_x"] = bx
		active_yuumi_quest["ball_z"] = bz
		active_yuumi_quest["ball_vx"] = bvx
		active_yuumi_quest["ball_vz"] = bvz

		if hypot_xz(bx - float(active_yuumi_quest["goal_x"]), bz - float(active_yuumi_quest["goal_z"])) <= float(active_yuumi_quest["goal_r"]):
			active_yuumi_quest = {}
			for py in players:
				_open_yuumi_modal(py)
			fx_queue.append({
				"type": "banner",
				"text": "球进啦 · 挑战成功！",
				"subtext": "每位队员可选择一项星糖猫强化。",
				"tone": "evolve",
			})
			return

	if float(active_yuumi_quest["timer"]) <= 0.0:
		_clear_yuumi_vases()
		active_yuumi_quest = {}
		if tutorial_director != null:
			tutorial_director.on_event("vases_expired")
			return
		fx_queue.append({
			"type": "banner",
			"text": "时间到 · 下次再来",
			"subtext": "靠近蓝色信标时，记得留出周围的走位空间。",
			"tone": "warning",
		})


func _spawn_belveth_totem() -> void:
	var anchor: Dictionary = _first_alive_player()
	var pos: Vector2 = _find_open_point_near(float(anchor["x"]), float(anchor["z"]), 13.0, 21.0)
	zones.append({
		"id": _alloc_id(),
		"kind": "belveth_trial",
		"owner_id": "",
		"x": pos.x, "z": pos.y, "radius": 3.2,
		"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
		"timer": 75.0, "duration": 75.0, "tick_timer": 0.0,
		"progress": 0.0, "damage": 0.0, "evolved": false,
		"color": Color("#b589ff"),
	})
	fx_queue.append({
		"type": "banner",
		"text": "守点试炼 · 雷达紫点",
		"subtext": "踩入紫圈后坚持 12 秒，赢取一张超武金卡。",
		"tone": "warning",
	})


func _complete_belveth_trial() -> void:
	var anchor: Dictionary = _first_alive_player()
	var ax: float = float(anchor["x"])
	var az: float = float(anchor["z"])
	spawn_pickup("access_card", ax + 1.8, az, 1.0)
	for i in range(8):
		var a: float = (float(i) / 8.0) * TAU
		spawn_pickup("gold_coin", ax + cos(a) * 2.8, az + sin(a) * 2.8, 12.0)
		spawn_pickup("exp_large", ax + cos(a) * 3.6, az + sin(a) * 3.6, 55.0)
	fx_queue.append({
		"type": "banner",
		"text": "守点成功 · 获得超武金卡",
		"subtext": "已爆出【进化权限卡】与大量战术币！",
		"tone": "evolve",
	})
	fx_queue.append({"type": "sfx", "sound": "evolve"})


func _uses_extended_boss_phases() -> bool:
	return boss_arena_active and not tutorial_mode and target_boss_time >= ENDURANCE_BOSS_TIME


func spawn_final_boss() -> void:
	if boss_spawned:
		return
	boss_spawned = true
	_clear_yuumi_vases()
	active_yuumi_quest = {}

	# The arena is a clean encounter: no orphaned wave attacks, shrine spawns or side
	# quest prompts can follow the player into it. Keep all player-owned attacks.
	enemies.clear()
	_trial_wave_timer = 0.0
	_rush_timer = 0.0
	if _uses_tactical_curve():
		_airstrike_burst_left = 0
	for i in range(projectiles.size() - 1, -1, -1):
		if str(projectiles[i]["owner_id"]) == "enemy":
			projectiles.remove_at(i)
	for i in range(zones.size() - 1, -1, -1):
		if str(zones[i].get("owner_id", "")) in ["", "enemy"]:
			zones.remove_at(i)

	boss_arena_x = 0.0
	boss_arena_z = 0.0
	boss_arena_radius = 20.5
	boss_arena_active = true

	# Bring downed allies into rescue range, too. A short grace period covers the camera cut.
	for p in players:
		var position := Vector2(float(p["x"]), float(p["z"])).limit_length(boss_arena_radius - 4.0)
		if position.distance_to(Vector2(0.0, -9.0)) < 5.5:
			position.y = -3.5
		p["x"] = position.x
		p["z"] = position.y
		if not bool(p["dead"]):
			p["invuln_timer"] = maxf(float(p["invuln_timer"]), 1.25)
			p["hp"] = minf(float(p["stats"]["max_hp"]), float(p["hp"]) + float(p["stats"]["max_hp"]) * 0.20)

	var bdef: Dictionary = GameCatalog.ENEMIES["boss_sovereign"]
	var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
	var cscale: Dictionary = get_coop_scaling()
	var p_scale: float = float(cscale["boss_hp_mul"])
	# A late deck hits much harder. Keep the boost modest because pillars, not a
	# health sponge, are the primary safeguard against skipping the encounter.
	var endurance_scale: float = 1.0
	if _uses_extended_boss_phases():
		endurance_scale = lerpf(1.20, 1.40, clampf((target_boss_time - ENDURANCE_BOSS_TIME) / 300.0, 0.0, 1.0))
	var boss_hp: float = roundf(float(bdef["base_hp"]) * p_scale * float(ddef["hp_mul"]) * endurance_scale)

	enemies.append({
		"id": _alloc_id(),
		"kind": "boss_sovereign",
		"name": str(bdef["name"]),
		"x": boss_arena_x, "y": 0.0, "vy": 0.0, "z": boss_arena_z - 9.0,
		"vx": 0.0, "vz": 0.0,
		"radius": float(bdef["radius"]),
		"hp": boss_hp, "max_hp": boss_hp,
		"speed": float(bdef["speed"]) * float(ddef["spd_mul"]) * float(cscale["spd_mul"]),
		"contact_damage": roundf(float(bdef["contact_damage"]) * float(ddef["dmg_mul"]) * float(cscale["dmg_mul"])),
		"armor": float(bdef["armor"]),
		"exp_reward": float(bdef["exp_reward"]),
		"gold_reward": int(bdef["gold_reward"]),
		"is_elite": true, "is_boss": true,
		"freeze_timer": 0.0, "stun_timer": 0.0, "vulnerable_timer": 0.0,
		"hurt_flash": 0.0, "attack_timer": 1.6,
		"boss_phase": 1, "boss_state": "chase",
		"boss_state_timer": 1.6, "boss_target_x": 0.0, "boss_target_z": 1.0,
		"anim_seed": rng.randf() * 10.0,
	})

	fx_queue.append({
		"type": "banner",
		"text": "最终决战 · 墨潮巨灵",
		"subtext": "留在圆环内，避开红色轨迹。击破糖柱可打断蓄力。",
		"tone": "boss",
	})
	fx_queue.append({"type": "screen_shake", "intensity": 0.75, "duration": 0.6})
	fx_queue.append({"type": "sfx", "sound": "boss_spawn"})


func _spawn_boss_pillars(count: int) -> void:
	var pdef: Dictionary = GameCatalog.ENEMIES["boss_pillar"]
	var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
	# Two targets plus the travel between them must fit the same short channel for melee decks.
	var p_hp: float = roundf(float(pdef["base_hp"]) * 0.45 * float(get_coop_scaling()["pillar_hp_mul"]) * float(ddef["hp_mul"]))
	pillar_channel_max = 11.5
	pillar_channel_timer = pillar_channel_max

	for k in range(count):
		var a: float = (float(k) / float(count)) * TAU + 0.55
		var px: float = boss_arena_x + cos(a) * 9.0
		var pz: float = boss_arena_z + sin(a) * 9.0
		enemies.append({
			"id": _alloc_id(),
			"kind": "boss_pillar",
			"name": str(pdef["name"]),
			"x": px, "y": 0.0, "vy": 0.0, "z": pz,
			"vx": 0.0, "vz": 0.0,
			"radius": float(pdef["radius"]),
			"hp": p_hp, "max_hp": p_hp,
			"speed": 0.0,
			"contact_damage": 0.0,
			"armor": float(pdef["armor"]),
			"exp_reward": float(pdef["exp_reward"]),
			"gold_reward": int(pdef["gold_reward"]),
			"is_elite": true, "is_boss": false,
			"freeze_timer": 0.0, "stun_timer": 0.0, "vulnerable_timer": 0.0,
			"hurt_flash": 0.0, "attack_timer": 99.0,
			"boss_phase": 1, "boss_state": "idle",
			"boss_state_timer": 0.0, "boss_target_x": 0.0, "boss_target_z": 0.0,
			"anim_seed": 0.0,
		})
	fx_queue.append({
		"type": "banner",
		"text": "墨潮巨灵立起 %d 根糖柱" % count,
		"subtext": "靠近糖柱自动锁定。击破全部糖柱解除护盾，再躲开橙圈。" if _uses_extended_boss_phases() else "11.5 秒内击破全部糖柱。靠近自动锁定，击破后避开橙圈。",
		"tone": "boss",
	})


func _try_break_boss_channel(killer: Dictionary) -> void:
	var boss: Dictionary = {}
	for enemy in enemies:
		if str(enemy["kind"]) == "boss_pillar":
			return
		if bool(enemy["is_boss"]):
			boss = enemy
	pillar_channel_timer = 0.0
	if boss.is_empty():
		return
	boss["stun_timer"] = maxf(float(boss["stun_timer"]), 1.8)
	boss["vulnerable_timer"] = maxf(float(boss["vulnerable_timer"]), 4.0)
	fx_queue.append({
		"type": "banner", "text": "糖柱全破 · 巨灵失衡",
		"subtext": "4 秒内增伤 18%，趁现在反击！", "tone": "evolve",
	})
	fx_queue.append({"type": "ring_pulse", "x": boss["x"], "z": boss["z"], "radius": 5.5, "color": Color("#77f6cc"), "duration": 0.45})
	fx_queue.append({"type": "screen_shake", "intensity": 0.36, "duration": 0.20})
	_damage_enemy(boss, float(boss["max_hp"]) * 0.075, killer, {}, true, true)


func _update_boss_arena_hazards(dt: float) -> void:
	if not boss_arena_active:
		return

	if sanctum_cleared:
		_sanctum_support_timer -= dt
		if _sanctum_support_timer <= 0.0:
			_sanctum_support_timer += 11.5
			_apply_sanctum_support()
			if not boss_arena_active:
				return

	# 1. Out-of-bounds lethal Primordian Ring Burn (18% Max HP / sec)!
	_arena_burn_accum += dt
	if _arena_burn_accum >= 0.35:
		var burn_dt: float = _arena_burn_accum
		_arena_burn_accum = 0.0
		for p in players:
			if bool(p["dead"]):
				continue
			var d_center: float = hypot_xz(float(p["x"]) - boss_arena_x, float(p["z"]) - boss_arena_z)
			if d_center > boss_arena_radius:
				var burn_dmg: float = maxf(35.0, float(p["stats"]["max_hp"]) * 0.18 * burn_dt)
				p["hp"] = maxf(0.0, float(p["hp"]) - burn_dmg)
				p["hurt_flash"] = 1.0
				fx_queue.append({
					"type": "damage_text",
					"x": float(p["x"]), "y": 1.7, "z": float(p["z"]),
					"amount": roundi(burn_dmg), "is_crit": false, "is_heal": false, "is_hurt": true,
					"label": "出圈毒火 -%d!" % roundi(burn_dmg),
				})
				if float(p["hp"]) <= 0.0:
					_mark_player_downed(p)

	# 2. Abyssal Pillar Wipe Timer Check!
	var alive_pillars: Array[Dictionary] = []
	for e in enemies:
		if str(e["kind"]) == "boss_pillar":
			alive_pillars.append(e)

	if alive_pillars.is_empty():
		pillar_channel_timer = 0.0
	elif pillar_channel_timer > 0.0:
		pillar_channel_timer -= dt
		if pillar_channel_timer <= 0.0:
			pillar_channel_timer = 0.0
			# Each pillar destroyed prevents half the blast. No boss healing loop.
			for pil in alive_pillars:
				var idx_p: int = enemies.find(pil)
				if idx_p >= 0:
					enemies.remove_at(idx_p)
			for p in players:
				if not bool(p["dead"]):
					var nuke: float = float(p["stats"]["max_hp"]) * 0.18 * float(alive_pillars.size())
					_damage_player(p, nuke, true)
			fx_queue.append({
				"type": "banner",
				"text": "墨潮糖柱 · 蓄力爆发",
				"subtext": "下次靠近糖柱自动锁定，或按 C 手动集火。",
				"tone": "warning",
			})
			fx_queue.append({"type": "screen_shake", "intensity": 0.95, "duration": 0.55})
			fx_queue.append({"type": "sfx", "sound": "explosion"})


func _update_players(dt: float, inputs: Dictionary) -> void:
	for p in players:
		if bool(p["dead"]):
			var has_rescuer: bool = false
			for ally in players:
				if not bool(ally["dead"]) and ally["id"] != p["id"]:
					if hypot_xz(float(ally["x"]) - float(p["x"]), float(ally["z"]) - float(p["z"])) <= 3.2:
						has_rescuer = true
						break
			if has_rescuer:
				p["revive_progress"] = float(p["revive_progress"]) + dt / 3.0
				if float(p["revive_progress"]) >= 1.0:
					p["dead"] = false
					p["revive_progress"] = 0.0
					p["hp"] = float(p["stats"]["max_hp"]) * 0.5
					p["invuln_timer"] = 2.0
					fx_queue.append({
						"type": "banner",
						"text": "💚 救援成功：【%s】重返战场！" % str(p["name"]),
						"subtext": "恢复 50% 生命并获得 2.0 秒无敌护体！",
						"tone": "evolve",
					})
					fx_queue.append({"type": "ring_pulse", "x": float(p["x"]), "z": float(p["z"]), "radius": 3.5, "color": Color("#38f2af"), "duration": 0.45})
					fx_queue.append({"type": "sfx", "sound": "evolve"})
			else:
				p["revive_progress"] = maxf(0.0, float(p["revive_progress"]) - dt * 0.25)
			continue

		var cid: String = str(p["champion_id"])
		if int(p["combo_count"]) > 0:
			p["combo_timer"] = maxf(0.0, float(p["combo_timer"]) - dt)
			if float(p["combo_timer"]) <= 0.0:
				p["combo_count"] = 0
		p["hurt_flash"] = maxf(0.0, float(p["hurt_flash"]) - dt * 4.5)
		p["invuln_timer"] = maxf(0.0, float(p["invuln_timer"]) - dt)
		p["jump_pad_cd"] = maxf(0.0, float(p["jump_pad_cd"]) - dt)
		p["modal_grace_timer"] = maxf(0.0, float(p.get("modal_grace_timer", 0.0)) - dt)
		p["ult_buff_timer"] = maxf(0.0, float(p["ult_buff_timer"]) - dt)
		p["windwall_timer"] = maxf(0.0, float(p["windwall_timer"]) - dt)
		p["passive_buff_timer"] = maxf(0.0, float(p["passive_buff_timer"]) - dt)

		# E Cooldown & Yasuo Multi-Charge Recharge
		if int(p["e_charges"]) < int(p["e_max_charges"]):
			p["skill_e_cd"] = maxf(0.0, float(p["skill_e_cd"]) - dt)
			if float(p["skill_e_cd"]) <= 0.0:
				p["e_charges"] = int(p["e_charges"]) + 1
				if int(p["e_charges"]) < int(p["e_max_charges"]):
					var cdef_e: Dictionary = GameCatalog.CHAMPIONS[cid]
					var cdr_e: float = (100.0 / (100.0 + float(p["stats"]["ability_haste"]))) * float(p["stats"]["skill_haste_mul"])
					p["skill_e_cd"] = float(cdef_e["skill_e_cd"]) * cdr_e
		else:
			p["skill_e_cd"] = maxf(0.0, float(p["skill_e_cd"]) - dt)

		p["skill_r_cd"] = maxf(0.0, float(p["skill_r_cd"]) - dt)

		# Authentic 2.5s Decaying Shield Logic (NO permanent shield hoarding!)
		if float(p["shield_timer"]) > 0.0:
			p["shield_timer"] = maxf(0.0, float(p["shield_timer"]) - dt)
		elif float(p["shield"]) > 0.0:
			p["shield"] = maxf(0.0, float(p["shield"]) - float(p["max_shield"]) * 1.8 * dt)

		# Yasuo Directional Wind Wall blocks enemy projectiles ONLY along the wall plane!
		if float(p["windwall_timer"]) > 0.0:
			var wa: float = float(p["windwall_angle"])
			var wx: float = float(p["x"]) + cos(wa) * 2.8
			var wz: float = float(p["z"]) + sin(wa) * 2.8
			var wall_perp_x: float = -sin(wa)
			var wall_perp_z: float = cos(wa)
			for pi in range(projectiles.size() - 1, -1, -1):
				if str(projectiles[pi]["owner_id"]) == "enemy":
					if _point_near_segment(
						float(projectiles[pi]["x"]), float(projectiles[pi]["z"]),
						wx - wall_perp_x * 2.8, wz - wall_perp_z * 2.8,
						wx + wall_perp_x * 2.8, wz + wall_perp_z * 2.8,
						0.95
					):
						projectiles.remove_at(pi)

		# Briar Blood Frenzy Countdown & Periodic Missing-HP Regen
		if float(p["frenzy_timer"]) > 0.0:
			p["frenzy_timer"] = float(p["frenzy_timer"]) - dt
			p["frenzy_heal_tick"] = float(p["frenzy_heal_tick"]) - dt
			if float(p["frenzy_heal_tick"]) <= 0.0:
				p["frenzy_heal_tick"] = 0.45
				var miss_hp: float = maxf(0.0, float(p["stats"]["max_hp"]) - float(p["hp"]))
				var heal_f: int = maxi(18, roundi(miss_hp * 0.065))
				p["hp"] = minf(float(p["stats"]["max_hp"]), float(p["hp"]) + float(heal_f))
				fx_queue.append({
					"type": "damage_text",
					"x": float(p["x"]), "y": 1.6, "z": float(p["z"]),
					"amount": heal_f, "is_crit": false, "is_heal": true, "is_hurt": false, "label": "",
				})
			if float(p["frenzy_timer"]) <= 0.0:
				_end_briar_frenzy(p, false)

		recompute_player_stats(p, false)

		var max_hp: float = float(p["stats"]["max_hp"])
		if float(p["hp"]) < max_hp and float(p["stats"]["hp_regen"]) > 0.0:
			p["hp"] = minf(max_hp, float(p["hp"]) + float(p["stats"]["hp_regen"]) * dt)

		if float(p["y"]) > 0.0 or float(p["vy"]) != 0.0:
			p["y"] = float(p["y"]) + float(p["vy"]) * dt
			p["vy"] = float(p["vy"]) - 28.0 * dt
			if float(p["y"]) <= 0.0:
				p["y"] = 0.0
				p["vy"] = 0.0

		var cmd: Dictionary = inputs.get(p["id"], {})
		if cmd.has("aim_mode"):
			var next_aim: String = str(cmd["aim_mode"])
			if tutorial_director != null and next_aim != str(p["aim_mode"]):
				tutorial_director.on_event("aim_changed")
			p["aim_mode"] = next_aim

		var mx: float = float(cmd.get("move_x", 0.0))
		var mz: float = float(cmd.get("move_z", 0.0))
		var mlen: float = hypot_xz(mx, mz)
		if mlen > 0.001:
			mx /= mlen
			mz /= mlen

		# Movement & Briar Uncontrollable Self-Taunt Override!
		if float(p["dash_timer"]) > 0.0:
			p["dash_timer"] = float(p["dash_timer"]) - dt
			p["vx"] = float(p["dash_dir_x"]) * 26.0
			p["vz"] = float(p["dash_dir_z"]) * 26.0
			if cid == "yasuo":
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if hypot_xz(float(e["x"]) - float(p["x"]), float(e["z"]) - float(p["z"])) <= 2.0 + float(e["radius"]):
						if not bool(p["dash_hit_any"]):
							p["dash_hit_any"] = true
							_grant_shield(p, float(p["stats"]["max_hp"]) * 0.16, 2.5)
						if float(e["hurt_flash"]) <= 0.1:
							_damage_enemy(e, 145.0 * float(p["stats"]["damage_mul"]), p, {}, true)
		elif float(p["frenzy_timer"]) > 0.0:
			# Briar Blood Frenzy: overrides WASD and sprints straight at nearest enemy!
			var frenzy_tgt: Dictionary = _auto_target(float(p["x"]), float(p["z"]), 45.0)
			var spd_f: float = float(p["stats"]["move_speed"])
			if not frenzy_tgt.is_empty():
				var fdx: float = float(frenzy_tgt["x"]) - float(p["x"])
				var fdz: float = float(frenzy_tgt["z"]) - float(p["z"])
				var fd: float = maxf(0.05, hypot_xz(fdx, fdz))
				p["vx"] = (fdx / fd) * spd_f
				p["vz"] = (fdz / fd) * spd_f
				p["facing_x"] = fdx / fd
				p["facing_z"] = fdz / fd
			else:
				p["vx"] = mx * spd_f
				p["vz"] = mz * spd_f
		else:
			var spd: float = float(p["stats"]["move_speed"])
			p["vx"] = mx * spd
			p["vz"] = mz * spd

		for hazard in zones:
			if str(hazard["kind"]) == "acid_puddle" and _is_on_acid(p, hazard):
				p["vx"] = float(p["vx"]) * 0.72
				p["vz"] = float(p["vz"]) * 0.72
				break
		var old_x: float = float(p["x"])
		var old_z: float = float(p["z"])
		p["x"] = old_x + float(p["vx"]) * dt
		p["z"] = old_z + float(p["vz"]) * dt
		_resolve_obstacle_collision(p)
		var actual_moved: float = hypot_xz(float(p["x"]) - old_x, float(p["z"]) - old_z)

		if actual_moved > 0.01:
			p["anim_time"] = float(p["anim_time"]) + dt * 10.5
			# Yasuo Flow charges strictly from moving & dashing!
			if cid == "yasuo":
				var w0: Dictionary = _find_weapon_slot(p, "yasuo_tempest")
				var flow_rate: float = 13.5 if (not w0.is_empty() and bool(w0["evolved"])) else 7.2
				p["flow"] = minf(100.0, float(p["flow"]) + actual_moved * flow_rate)
			# Riven Bunny Hop triggers strictly from distance moved!
			elif cid == "riven":
				var rw: Dictionary = _find_weapon_slot(p, "riven_bunny")
				if not rw.is_empty():
					p["move_charge"] = float(p["move_charge"]) + actual_moved
					var hop_thresh: float = 3.0 if bool(rw["evolved"]) else 4.4
					if float(p["move_charge"]) >= hop_thresh:
						p["move_charge"] = fmod(float(p["move_charge"]), hop_thresh)
						_trigger_riven_bunny_hop(p, rw)
		else:
			p["anim_time"] = float(p["anim_time"]) + dt * 2.5

		# Manual mode never snaps; auto mode keeps nearby pillar objectives playable without a mouse.
		if float(p["frenzy_timer"]) <= 0.0:
			if p["aim_mode"] == "manual" and not cmd.is_empty():
				var ax: float = float(cmd.get("aim_x", float(p["x"])))
				var az: float = float(cmd.get("aim_z", float(p["z"]) + 4.0))
				p["aim_x"] = ax
				p["aim_z"] = az
				var dx: float = ax - float(p["x"])
				var dz: float = az - float(p["z"])
				var d: float = hypot_xz(dx, dz)
				if d > 0.05:
					p["facing_x"] = dx / d
					p["facing_z"] = dz / d
			else:
				var nearest: Dictionary = _auto_target(float(p["x"]), float(p["z"]), 17.5)
				if not nearest.is_empty():
					var dx: float = float(nearest["x"]) - float(p["x"])
					var dz: float = float(nearest["z"]) - float(p["z"])
					var d: float = maxf(0.01, hypot_xz(dx, dz))
					p["facing_x"] = dx / d
					p["facing_z"] = dz / d
					p["aim_x"] = float(nearest["x"])
					p["aim_z"] = float(nearest["z"])
				elif mlen > 0.05:
					p["facing_x"] = mx
					p["facing_z"] = mz
					p["aim_x"] = float(p["x"]) + mx * 6.0
					p["aim_z"] = float(p["z"]) + mz * 6.0

		# Keep a tap just before cooldown completion instead of dropping it between input frames.
		var p_lvl: int = int(p["level"])
		p["e_buffer"] = INPUT_BUFFER if p_lvl >= 3 and bool(cmd.get("cast_e", false)) else maxf(0.0, float(p["e_buffer"]) - dt)
		p["r_buffer"] = INPUT_BUFFER if p_lvl >= 6 and bool(cmd.get("cast_r", false)) else maxf(0.0, float(p["r_buffer"]) - dt)
		var e_ready: bool = int(p["e_charges"]) > 0 if cid == "yasuo" else float(p["skill_e_cd"]) <= 0.0
		if float(p["e_buffer"]) > 0.0 and e_ready:
			p["e_buffer"] = 0.0
			if cid == "briar" and float(p["frenzy_timer"]) > 0.0:
				_end_briar_frenzy(p, true)
			else:
				_cast_skill_e(p, mx, mz)

		if float(p["r_buffer"]) > 0.0 and float(p["skill_r_cd"]) <= 0.0:
			p["r_buffer"] = 0.0
			_cast_skill_r(p)


func _trigger_riven_bunny_hop(p: Dictionary, slot: Dictionary) -> void:
	var evolved: bool = bool(slot["evolved"])
	var lvl: int = int(slot["level"])
	p["hop_count"] = int(p["hop_count"]) + 1
	var does_knockup: bool = evolved or (int(p["hop_count"]) % 2 == 0)

	if float(p["y"]) <= 0.08:
		p["vy"] = 7.4 if does_knockup else 5.6
	# Lunge slightly forward in movement/facing direction
	p["x"] = float(p["x"]) + float(p["facing_x"]) * 0.85
	p["z"] = float(p["z"]) + float(p["facing_z"]) * 0.85
	_resolve_obstacle_collision(p)

	var base_dmg: float = _weapon_damage(p, slot)
	var area_mul: float = float(p["stats"]["area_mul"])
	var crit_chance: float = float(p["stats"]["crit_chance"])
	var crit_mul: float = float(p["stats"]["crit_mul"])
	var r: float = (4.6 if evolved else 3.1 + float(lvl) * 0.2) * area_mul
	var ix: float = float(p["x"]) + float(p["facing_x"]) * 1.4
	var iz: float = float(p["z"]) + float(p["facing_z"]) * 1.4
	var base_angle: float = atan2(float(p["facing_z"]), float(p["facing_x"]))

	var vfx_lv: int = 6 if evolved else lvl
	var pid_str: String = str(p["id"])
	_grant_shield(p, float(p["stats"]["max_hp"]) * (0.14 if evolved else 0.10), 2.5)
	fx_queue.append({
		"type": "riven_cleave",
		"x": ix, "z": iz, "angle": base_angle, "radius": r, "evolved": evolved,
		"level": vfx_lv, "owner_id": pid_str,
		"duration": 0.34,
	})
	fx_queue.append({"type": "sfx", "sound": "bunny_slam", "level": vfx_lv})
	if (evolved or lvl >= 5) and does_knockup:
		fx_queue.append({"type": "screen_shake", "player_id": pid_str, "intensity": 0.24 if evolved else 0.14, "duration": 0.16})

	for ei in range(enemies.size() - 1, -1, -1):
		if ei >= enemies.size():
			continue
		var e: Dictionary = enemies[ei]
		if hypot_xz(float(e["x"]) - ix, float(e["z"]) - iz) <= r + float(e["radius"]):
			if does_knockup and not bool(e["is_boss"]) and str(e["kind"]) != "boss_pillar":
				e["y"] = maxf(float(e.get("y", 0.0)), 0.15)
				e["vy"] = 8.4
				e["stun_timer"] = maxf(float(e["stun_timer"]), 0.85)
			var is_c: bool = rng.randf() < crit_chance
			_damage_enemy(e, base_dmg * (crit_mul if is_c else 1.0), p, slot, is_c)
	_damage_crates_in_radius(ix, iz, r, base_dmg, p)


func _end_briar_frenzy(p: Dictionary, early_cancel: bool) -> void:
	p["frenzy_timer"] = 0.0
	var cdef: Dictionary = GameCatalog.CHAMPIONS["briar"]
	var cdr: float = (100.0 / (100.0 + float(p["stats"]["ability_haste"]))) * float(p["stats"]["skill_haste_mul"])
	# Reward skilled early Scream-Cancels with a 25% shorter cooldown!
	var cd_mult: float = 0.75 if early_cancel else 1.0
	p["skill_e_max_cd"] = float(cdef["skill_e_cd"]) * cdr * cd_mult
	p["skill_e_cd"] = p["skill_e_max_cd"]

	var px: float = float(p["x"])
	var pz: float = float(p["z"])
	var base_a: float = atan2(float(p["facing_z"]), float(p["facing_x"]))
	var r: float = 6.2 * float(p["stats"]["area_mul"])
	var arc: float = PI * 0.85
	fx_queue.append({
		"type": "briar_scream_cone",
		"x": px, "z": pz, "angle": base_a, "arc": arc, "radius": r,
		"level": 5, "owner_id": str(p["id"]),
		"duration": 0.38,
	})
	fx_queue.append({"type": "sfx", "sound": "briar_scream", "level": 5})
	if early_cancel:
		fx_queue.append({
			"type": "damage_text",
			"x": px, "y": 1.8, "z": pz, "amount": 0,
			"is_crit": false, "is_heal": true, "is_hurt": false, "label": "惊吼打断!",
		})
	for ei in range(enemies.size() - 1, -1, -1):
		if ei >= enemies.size():
			continue
		var e: Dictionary = enemies[ei]
		if _is_point_in_cone(float(e["x"]), float(e["z"]), px, pz, base_a, arc, r + float(e["radius"])):
			if str(e["kind"]) != "boss_pillar":
				e["stun_timer"] = maxf(float(e["stun_timer"]), 0.5 if bool(e["is_boss"]) else 1.6)
			if not bool(e["is_boss"]) and str(e["kind"]) != "boss_pillar":
				var edx: float = float(e["x"]) - px
				var edz: float = float(e["z"]) - pz
				var ed: float = maxf(0.1, hypot_xz(edx, edz))
				e["x"] = float(e["x"]) + (edx / ed) * 4.0
				e["z"] = float(e["z"]) + (edz / ed) * 4.0
			_damage_enemy(e, 240.0 * float(p["stats"]["damage_mul"]), p, {}, true)


func _cast_skill_e(p: Dictionary, mx: float, mz: float) -> void:
	if tutorial_director != null:
		tutorial_director.on_event("cast_e")
	var cid: String = str(p["champion_id"])
	var cdef: Dictionary = GameCatalog.CHAMPIONS[cid]
	var cdr: float = (100.0 / (100.0 + float(p["stats"]["ability_haste"]))) * float(p["stats"]["skill_haste_mul"])
	var dur_mul: float = float(p["stats"]["duration_mul"])

	if cid == "yasuo":
		p["e_charges"] = maxi(0, int(p["e_charges"]) - 1)
		if float(p["skill_e_cd"]) <= 0.0:
			p["skill_e_max_cd"] = float(cdef["skill_e_cd"]) * cdr
			p["skill_e_cd"] = p["skill_e_max_cd"]
	elif cid == "briar":
		# 1st Cast enters Blood Frenzy; set short 0.35s recast lockout for 2nd-cast cancel!
		p["frenzy_timer"] = 4.2 * dur_mul
		p["frenzy_heal_tick"] = 0.15
		p["skill_e_cd"] = 0.35
		fx_queue.append({
			"type": "damage_text",
			"x": float(p["x"]), "y": 1.9, "z": float(p["z"]), "amount": 0,
			"is_crit": false, "is_heal": false, "is_hurt": true, "label": "草莓突袭 · 再按 E 停下",
		})
		fx_queue.append({"type": "sfx", "sound": "skill_e"})
		return
	else:
		p["skill_e_max_cd"] = float(cdef["skill_e_cd"]) * cdr
		p["skill_e_cd"] = p["skill_e_max_cd"]

	if int(p["traits"].get("aegis_tank", 0)) >= 4:
		_grant_shield(p, float(p["stats"]["max_hp"]) * 0.22, 2.5)

	var pid_str: String = str(p["id"])
	var px: float = float(p["x"])
	var pz: float = float(p["z"])
	var base_a: float = atan2(float(p["facing_z"]), float(p["facing_x"]))
	var area_mul: float = float(p["stats"]["area_mul"])
	var dmg_mul: float = float(p["stats"]["damage_mul"])

	match cid:
		"jinx":
			_grant_shield(p, float(p["stats"]["max_hp"]) * 0.15)
			var group_id: int = _alloc_id()
			for i in [-1, 0, 1]:
				var a: float = base_a + float(i) * 0.36
				zones.append({
					"id": _alloc_id(),
					"kind": "jinx_trap",
					"owner_id": pid_str,
					"group_id": group_id,
					"x": clampf(px + cos(a) * 5.4, -WORLD_HALF_SIZE + 1.0, WORLD_HALF_SIZE - 1.0),
					"z": clampf(pz + sin(a) * 5.4, -WORLD_HALF_SIZE + 1.0, WORLD_HALF_SIZE - 1.0),
					"radius": 2.5 * area_mul,
					"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
					"timer": 5.0 * dur_mul, "duration": 5.0 * dur_mul, "tick_timer": 0.25,
					"progress": 0.85, "damage": 210.0 * dmg_mul, "evolved": false,
					"level": 4,
					"color": Color("#ff4fd8"),
				})
			fx_queue.append({"type": "sfx", "sound": "zap_chain", "level": 4})

		"yasuo":
			var use_manual: bool = str(p["aim_mode"]) == "manual"
			var use_move: bool = (not use_manual) and hypot_xz(mx, mz) > 0.1
			var dx: float = mx if use_move else float(p["facing_x"])
			var dz: float = mz if use_move else float(p["facing_z"])
			p["dash_dir_x"] = dx
			p["dash_dir_z"] = dz
			p["dash_timer"] = 0.21
			p["dash_hit_any"] = false
			p["invuln_timer"] = maxf(float(p["invuln_timer"]), 0.22)
			p["flow"] = minf(100.0, float(p["flow"]) + 45.0)
			fx_queue.append({
				"type": "yasuo_dash_streak",
				"x0": px, "z0": pz,
				"x1": px + dx * 5.5, "z1": pz + dz * 5.5,
				"level": 4, "owner_id": pid_str,
				"duration": 0.32,
			})
			fx_queue.append({"type": "sfx", "sound": "wind_tornado", "level": 4})

		"xayah":
			var recalled: int = 0
			for f in feathers:
				if f["owner_id"] == p["id"] and not bool(f["recalling"]):
					f["recalling"] = true
					f["hit_ids"] = {}
					fx_queue.append({
						"type": "xayah_recall_beam",
						"x0": float(f["x"]), "z0": float(f["z"]),
						"x1": px, "z1": pz,
						"level": 5, "owner_id": pid_str,
						"duration": 0.28,
					})
					recalled += 1
			fx_queue.append({"type": "sfx", "sound": "feather_recall", "level": 5})
			if recalled > 0:
				_grant_shield(p, float(p["stats"]["max_hp"]) * 0.15)
				fx_queue.append({"type": "screen_shake", "intensity": 0.32, "duration": 0.2})

		"riven":
			var use_move_r: bool = (str(p["aim_mode"]) != "manual") and hypot_xz(mx, mz) > 0.1
			var dx: float = mx if use_move_r else float(p["facing_x"])
			var dz: float = mz if use_move_r else float(p["facing_z"])
			p["dash_dir_x"] = dx
			p["dash_dir_z"] = dz
			p["dash_timer"] = 0.20
			p["invuln_timer"] = maxf(float(p["invuln_timer"]), 0.22)
			_grant_shield(p, float(p["stats"]["max_hp"]) * 0.22, 2.5)
			var ix: float = px + dx * 2.2
			var iz: float = pz + dz * 2.2
			var r: float = 3.6 * area_mul
			fx_queue.append({
				"type": "riven_cleave",
				"x": ix, "z": iz, "angle": atan2(dz, dx), "radius": r, "evolved": false,
				"level": 4, "owner_id": pid_str,
				"duration": 0.35,
			})
			fx_queue.append({"type": "sfx", "sound": "bunny_slam", "level": 4})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if hypot_xz(float(e["x"]) - ix, float(e["z"]) - iz) <= r + float(e["radius"]):
					if str(e["kind"]) != "boss_pillar":
						e["stun_timer"] = maxf(float(e["stun_timer"]), 0.35 if bool(e["is_boss"]) else 1.2)
					_damage_enemy(e, 195.0 * dmg_mul, p, {}, true)
			_damage_crates_in_radius(ix, iz, r, 180.0, p)

		"leona":
			_grant_shield(p, float(p["stats"]["max_hp"]) * 0.28, 2.5)
			var r: float = 5.0 * area_mul
			var arc: float = PI * 0.80
			fx_queue.append({
				"type": "leona_shield_ram",
				"x": px, "z": pz, "angle": base_a, "radius": r,
				"level": 4, "owner_id": pid_str,
				"duration": 0.36,
			})
			fx_queue.append({"type": "sfx", "sound": "shield_bash", "level": 4})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if _is_point_in_cone(float(e["x"]), float(e["z"]), px, pz, base_a, arc, r + float(e["radius"])):
					if str(e["kind"]) != "boss_pillar":
						e["stun_timer"] = maxf(float(e["stun_timer"]), 0.6 if bool(e["is_boss"]) else 1.8)
					_damage_enemy(e, (205.0 + float(p["stats"]["armor"]) * 2.5) * dmg_mul, p, {}, true)
			_damage_crates_in_radius(px + cos(base_a) * 2.5, pz + sin(base_a) * 2.5, 3.0, 180.0, p)


func _cast_skill_r(p: Dictionary) -> void:
	if tutorial_director != null:
		tutorial_director.on_event("cast_r")
	var cid: String = str(p["champion_id"])
	var cdef: Dictionary = GameCatalog.CHAMPIONS[cid]
	var cdr: float = (100.0 / (100.0 + float(p["stats"]["ability_haste"]))) * float(p["stats"]["skill_haste_mul"])
	var dur_mul: float = float(p["stats"]["duration_mul"])
	p["skill_r_max_cd"] = float(cdef["skill_r_cd"]) * cdr
	p["skill_r_cd"] = p["skill_r_max_cd"]

	var pid_str: String = str(p["id"])
	var px: float = float(p["x"])
	var pz: float = float(p["z"])
	var base_a: float = atan2(float(p["facing_z"]), float(p["facing_x"]))
	var area_mul: float = float(p["stats"]["area_mul"])
	var dmg_mul: float = float(p["stats"]["damage_mul"])

	match cid:
		"jinx":
			projectiles.append({
				"id": _alloc_id(),
				"owner_id": pid_str,
				"weapon_id": "",
				"style": "jinx_rocket",
				"x": px + float(p["facing_x"]),
				"y": 0.9,
				"z": pz + float(p["facing_z"]),
				"vx": float(p["facing_x"]) * 24.0,
				"vz": float(p["facing_z"]) * 24.0,
				"radius": 1.15,
				"damage": 720.0 * dmg_mul,
				"is_crit": true,
				"pierce": 2,
				"hit_ids": {},
				"ttl": 2.0, "max_ttl": 2.0,
				"evolved": true,
				"level": 6,
				"color": Color("#ff4fd8"),
				"return_to_owner": false, "returning": false,
				"explode_radius": 6.6 * area_mul,
				"leaves_feather": false,
			})
			fx_queue.append({"type": "sfx", "sound": "rpg_launch", "level": 6})

		"yasuo":
			p["windwall_timer"] = 4.2 * dur_mul
			p["windwall_angle"] = base_a
			_grant_shield(p, float(p["stats"]["max_hp"]) * 0.25, 2.5)
			var cx: float = px + cos(base_a) * 5.2
			var cz: float = pz + sin(base_a) * 5.2
			var storm_r: float = 6.0 * area_mul
			fx_queue.append({
				"type": "yasuo_omni_slash",
				"x": cx, "z": cz, "radius": storm_r,
				"level": 6, "owner_id": pid_str,
				"duration": 0.55,
			})
			fx_queue.append({"type": "sfx", "sound": "iaido_cut", "level": 6})
			fx_queue.append({"type": "screen_shake", "intensity": 0.48, "duration": 0.30})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if hypot_xz(float(e["x"]) - cx, float(e["z"]) - cz) <= storm_r + float(e["radius"]):
					if not bool(e["is_boss"]) and str(e["kind"]) != "boss_pillar":
						e["y"] = 0.2
						e["vy"] = 11.0
						e["stun_timer"] = maxf(float(e["stun_timer"]), 1.3)
					_damage_enemy(e, 620.0 * dmg_mul, p, {}, true)

		"xayah":
			p["vy"] = 10.5
			p["invuln_timer"] = 1.15
			fx_queue.append({"type": "xayah_wings", "player_id": pid_str, "owner_id": pid_str, "level": 6, "duration": 1.0})
			fx_queue.append({"type": "sfx", "sound": "feather_recall", "level": 6})
			for i in range(15):
				var offset: float = (float(i) / 14.0 - 0.5) * (PI * 0.68)
				var a: float = base_a + offset
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": "",
					"style": "feather_shot",
					"x": px, "y": 1.2, "z": pz,
					"vx": cos(a) * 23.0, "vz": sin(a) * 23.0,
					"radius": 0.48,
					"damage": 240.0 * dmg_mul,
					"is_crit": true,
					"pierce": 99,
					"hit_ids": {},
					"ttl": 0.62, "max_ttl": 0.62,
					"evolved": true,
					"level": 6,
					"color": Color("#c77dff"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": true,
				})

		"briar":
			p["hp"] = maxf(30.0, float(p["hp"]) * 0.82)
			p["ult_buff_timer"] = 6.5 * dur_mul
			var leap_x: float = clampf(px + cos(base_a) * 4.5, -WORLD_HALF_SIZE + 2.0, WORLD_HALF_SIZE - 2.0)
			var leap_z: float = clampf(pz + sin(base_a) * 4.5, -WORLD_HALF_SIZE + 2.0, WORLD_HALF_SIZE - 2.0)
			p["x"] = leap_x
			p["z"] = leap_z
			_resolve_obstacle_collision(p)
			var r: float = 6.6 * area_mul
			fx_queue.append({
				"type": "briar_claws",
				"x": float(p["x"]), "z": float(p["z"]), "angle": base_a, "radius": r, "evolved": true,
				"level": 6, "owner_id": pid_str,
				"duration": 0.45,
			})
			fx_queue.append({"type": "sfx", "sound": "claw_rend", "level": 6})
			fx_queue.append({"type": "screen_shake", "intensity": 0.52, "duration": 0.32})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if hypot_xz(float(e["x"]) - float(p["x"]), float(e["z"]) - float(p["z"])) <= r + float(e["radius"]):
					_damage_enemy(e, 560.0 * dmg_mul, p, {}, true)

		"riven":
			p["ult_buff_timer"] = 8.0 * dur_mul
			_grant_shield(p, float(p["stats"]["max_hp"]) * 0.25, 2.5)
			for i in [-1, 0, 1]:
				var a: float = base_a + float(i) * 0.28
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": "",
					"style": "riven_crescent",
					"x": px, "y": 0.7, "z": pz,
					"vx": cos(a) * 18.5, "vz": sin(a) * 18.5,
					"radius": 2.1 * area_mul,
					"damage": 480.0 * dmg_mul,
					"is_crit": true,
					"pierce": 999,
					"hit_ids": {},
					"ttl": 0.85, "max_ttl": 0.85,
					"evolved": true,
					"level": 6,
					"color": Color("#38f2af"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": false,
				})
			fx_queue.append({"type": "sfx", "sound": "katana_thrust", "level": 6})
			fx_queue.append({"type": "screen_shake", "intensity": 0.42, "duration": 0.28})

		"leona":
			# Strictly aims at cursor (`aim_x/z`) — NO auto-snapping onto Boss across screen!
			var tx: float = float(p["aim_x"])
			var tz: float = float(p["aim_z"])
			zones.append({
				"id": _alloc_id(),
				"kind": "leona_solar",
				"owner_id": pid_str,
				"x": tx, "z": tz,
				"radius": 5.5 * area_mul,
				"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
				"timer": 4.2 * dur_mul, "duration": 4.2 * dur_mul, "tick_timer": 0.45,
				"progress": 0.0,
				"damage": 680.0 * dmg_mul,
				"evolved": true,
				"level": 6,
				"color": Color("#ffc845"),
			})
			fx_queue.append({"type": "sfx", "sound": "solar_flare", "level": 6})


func _update_weapons(dt: float) -> void:
	for p in players:
		if bool(p["dead"]):
			continue
		var cdr: float = 100.0 / (100.0 + float(p["stats"]["ability_haste"]))
		var dur_mul: float = float(p["stats"]["duration_mul"])

		for slot in p["weapons"]:
			var wid: String = str(slot["id"])
			var wdef: Dictionary = GameCatalog.WEAPONS[wid]
			var evolved: bool = bool(slot["evolved"])

			# Riven Bunny Hop is strictly movement-distance driven in `_update_players`!
			if wid == "riven_bunny":
				continue

			# Yasuo Flow Tornado triggers immediately upon reaching 100 Flow!
			if wid == "yasuo_tempest" and float(p["flow"]) >= 100.0:
				p["flow"] = 0.0
				_fire_yasuo_whirlwind(p, slot)

			if wid == "radiant_field":
				_ensure_radiant_zone(p, slot)
			elif wid == "tibbers_mech":
				_ensure_tibbers_summon(p, slot)
			elif wid == "cyclonic_slicers":
				# Authentic Active/Downtime Window (until evolved into Unceasing Cyclone!)
				if evolved:
					slot["slicers_visible"] = true
					slot["orbit_angle"] = float(slot["orbit_angle"]) + dt * 5.8
				else:
					slot["slicer_state_timer"] = float(slot.get("slicer_state_timer", 3.5)) - dt
					if float(slot["slicer_state_timer"]) <= 0.0:
						var now_vis: bool = not bool(slot.get("slicers_visible", true))
						slot["slicers_visible"] = now_vis
						slot["slicer_state_timer"] = (3.5 * dur_mul) if now_vis else (2.7 * cdr)
					if bool(slot.get("slicers_visible", true)):
						slot["orbit_angle"] = float(slot["orbit_angle"]) + dt * 4.2
					else:
						continue

			slot["cd_timer"] = float(slot["cd_timer"]) - dt
			if float(slot["cd_timer"]) > 0.0:
				continue

			var base_cd: float = float(wdef["evolved_cd"]) if evolved else float(wdef["base_cd"]) * pow(0.93, float(int(slot["level"]) - 1))
			slot["cd_timer"] = maxf(0.08, base_cd * cdr)
			_fire_weapon(p, slot)


func _weapon_damage(p: Dictionary, slot: Dictionary) -> float:
	var wdef: Dictionary = GameCatalog.WEAPONS[str(slot["id"])]
	var raw: float = float(wdef["evolved_damage"]) if bool(slot["evolved"]) else float(wdef["base_damage"]) + float(int(slot["level"]) - 1) * float(wdef["damage_per_level"])
	return raw * float(p["stats"]["damage_mul"])


func _fire_yasuo_whirlwind(p: Dictionary, slot: Dictionary) -> void:
	var evolved: bool = bool(slot["evolved"])
	var vfx_lv: int = 6 if evolved else int(slot["level"])
	var base_dmg: float = _weapon_damage(p, slot)
	var px: float = float(p["x"])
	var pz: float = float(p["z"])
	var base_angle: float = atan2(float(p["facing_z"]), float(p["facing_x"]))
	var crit_chance: float = float(p["stats"]["crit_chance"])
	var crit_mul: float = float(p["stats"]["crit_mul"])
	var area_mul: float = float(p["stats"]["area_mul"])
	var count_t: int = (3 if evolved else 1) + int(int(p["stats"]["extra_projectiles"]) / 2)

	for i in range(count_t):
		var a: float = base_angle + (float(i) - float(count_t - 1) * 0.5) * 0.25
		var is_c: bool = rng.randf() < crit_chance
		projectiles.append({
			"id": _alloc_id(),
			"owner_id": str(p["id"]),
			"weapon_id": "yasuo_tempest",
			"style": "tornado",
			"x": px + cos(a) * 0.8, "y": 0.85, "z": pz + sin(a) * 0.8,
			"vx": cos(a) * 18.0, "vz": sin(a) * 18.0,
			"radius": (1.45 if evolved else 1.08) * area_mul,
			"damage": base_dmg * 1.45 * (crit_mul if is_c else 1.0),
			"is_crit": is_c,
			"pierce": 999,
			"hit_ids": {},
			"ttl": 1.15 * float(p["stats"]["duration_mul"]),
			"max_ttl": 1.15 * float(p["stats"]["duration_mul"]),
			"evolved": evolved,
			"level": vfx_lv,
			"color": Color("#38bdf8"),
			"return_to_owner": false, "returning": false,
			"explode_radius": 0.0,
			"leaves_feather": false,
		})
	fx_queue.append({"type": "sfx", "sound": "wind_tornado", "level": vfx_lv})


func _fire_weapon(p: Dictionary, slot: Dictionary) -> void:
	var wid: String = str(slot["id"])
	var evolved: bool = bool(slot["evolved"])
	var lvl: int = int(slot["level"])
	var vfx_lv: int = 6 if evolved else lvl
	var pid_str: String = str(p["id"])
	var base_dmg: float = _weapon_damage(p, slot)
	var px: float = float(p["x"])
	var pz: float = float(p["z"])
	var base_angle: float = atan2(float(p["facing_z"]), float(p["facing_x"]))
	var crit_chance: float = float(p["stats"]["crit_chance"])
	var crit_mul: float = float(p["stats"]["crit_mul"])
	var area_mul: float = float(p["stats"]["area_mul"])
	var dur_mul: float = float(p["stats"]["duration_mul"])
	var extra_proj: int = int(p["stats"]["extra_projectiles"])
	var bonus_pierce: int = int(p["stats"]["bonus_pierce"])

	match wid:
		"yasuo_tempest":
			# Steel Tempest directional sword thrust along `base_angle` (+ grants +18 Flow if it hits!)
			var thrust_len: float = (6.6 + float(lvl) * 0.35) * area_mul
			fx_queue.append({
				"type": "yasuo_thrust",
				"x": px, "z": pz, "angle": base_angle, "length": thrust_len,
				"level": vfx_lv, "evolved": evolved, "owner_id": pid_str,
				"duration": 0.20,
			})
			var ex_end: float = px + cos(base_angle) * thrust_len
			var ez_end: float = pz + sin(base_angle) * thrust_len
			var hit_any_q: bool = false
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if _point_near_segment(float(e["x"]), float(e["z"]), px, pz, ex_end, ez_end, 1.05 + float(e["radius"])):
					hit_any_q = true
					var is_c: bool = rng.randf() < crit_chance
					_damage_enemy(e, base_dmg * (crit_mul if is_c else 1.0), p, slot, is_c)
			if hit_any_q:
				p["flow"] = minf(100.0, float(p["flow"]) + (34.0 if evolved else 20.0))
			_damage_crates_in_radius(px + cos(base_angle) * 3.5, pz + sin(base_angle) * 3.5, 2.5, base_dmg, p)
			fx_queue.append({"type": "sfx", "sound": "katana_thrust", "level": vfx_lv})

		"xayah_dagger":
			var count: int = (5 if evolved else 2 + int(lvl / 3)) + extra_proj
			for i in range(count):
				var a: float = base_angle + (float(i) - float(count - 1) * 0.5) * 0.14
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "feather_shot",
					"x": px + cos(a) * 0.25, "y": 0.75, "z": pz + sin(a) * 0.25,
					"vx": cos(a) * 22.0, "vz": sin(a) * 22.0,
					"radius": 0.36,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": (5 if evolved else 2) + bonus_pierce,
					"hit_ids": {},
					"ttl": 0.60 * dur_mul, "max_ttl": 0.60 * dur_mul,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#c77dff"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 1.8 * area_mul if evolved else 0.0,
					"leaves_feather": true,
				})
			fx_queue.append({"type": "sfx", "sound": "feather_throw", "level": vfx_lv})

		"briar_slash":
			var r: float = (5.0 if evolved else 3.5 + float(lvl) * 0.2) * area_mul
			var arc: float = PI * (1.05 if evolved else 0.82)
			var bonus_hp_dmg: float = float(p["stats"]["max_hp"]) * 0.025
			fx_queue.append({
				"type": "briar_claws",
				"x": px, "z": pz, "angle": base_angle, "radius": r, "evolved": evolved,
				"level": vfx_lv, "owner_id": pid_str,
				"duration": 0.28,
			})
			fx_queue.append({"type": "sfx", "sound": "claw_rend", "level": vfx_lv})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if _is_point_in_cone(float(e["x"]), float(e["z"]), px, pz, base_angle, arc, r + float(e["radius"])):
					var is_c: bool = rng.randf() < crit_chance
					fx_queue.append({
						"type": "blood_orb",
						"x0": float(e["x"]), "z0": float(e["z"]),
						"player_id": pid_str,
						"duration": 0.32,
					})
					_damage_enemy(e, (base_dmg + bonus_hp_dmg) * (crit_mul if is_c else 1.0), p, slot, is_c)
			_damage_crates_in_radius(px + cos(base_angle) * 2.2, pz + sin(base_angle) * 2.2, r * 0.6, base_dmg, p)

		"jinx_meow":
			var count: int = (4 if evolved else 1 + int(lvl / 2)) + extra_proj
			_jinx_alt_color = not _jinx_alt_color
			var shot_col: Color = Color("#ff4fd8") if _jinx_alt_color else Color("#3bf0ff")
			fx_queue.append({
				"type": "jinx_muzzle",
				"x": px + cos(base_angle) * 0.9,
				"z": pz + sin(base_angle) * 0.9,
				"angle": base_angle,
				"color": shot_col,
				"level": vfx_lv, "owner_id": pid_str,
				"duration": 0.12,
			})
			for i in range(count):
				var offset: float = (float(i) - float(count - 1) * 0.5) * 0.09
				var a: float = base_angle + offset
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "jinx_tracer",
					# Include point-blank targets on the first physics step. Muzzle FX remains at the barrel.
					"x": px + cos(a) * 0.25, "y": 0.78, "z": pz + sin(a) * 0.25,
					"vx": cos(a) * 25.0, "vz": sin(a) * 25.0,
					"radius": 0.42 if evolved else 0.28,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": (3 if evolved else 2) + (bonus_pierce if is_c else 0),
					"hit_ids": {},
					"ttl": 0.88, "max_ttl": 0.88,
					"evolved": evolved,
					"level": vfx_lv,
					"color": shot_col,
					"return_to_owner": false, "returning": false,
					"explode_radius": 2.0 * area_mul if evolved else 0.0,
					"leaves_feather": false,
				})
			fx_queue.append({"type": "sfx", "sound": "plasma_pop", "level": vfx_lv})

		"leona_shield":
			var r: float = (4.8 if evolved else 3.4 + float(lvl) * 0.2) * area_mul
			var armor_bonus: float = float(p["stats"]["armor"]) * 1.8
			fx_queue.append({"type": "sfx", "sound": "shield_bash", "level": vfx_lv})
			if evolved:
				_grant_shield(p, 45.0, 2.5)
				fx_queue.append({
					"type": "leona_sunburst",
					"x": px, "z": pz, "radius": r,
					"level": vfx_lv, "owner_id": pid_str,
					"duration": 0.42,
				})
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if hypot_xz(float(e["x"]) - px, float(e["z"]) - pz) <= r + float(e["radius"]):
						var is_c: bool = rng.randf() < crit_chance
						if str(e["kind"]) != "boss_pillar":
							e["stun_timer"] = maxf(float(e["stun_timer"]), 0.25 if bool(e["is_boss"]) else 0.65)
						_damage_enemy(e, (base_dmg + armor_bonus) * (crit_mul if is_c else 1.0), p, slot, is_c)
			else:
				var arc: float = PI * 0.78
				fx_queue.append({
					"type": "leona_shield_ram",
					"x": px, "z": pz, "angle": base_angle, "radius": r,
					"level": vfx_lv, "owner_id": pid_str,
					"duration": 0.30,
				})
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if _is_point_in_cone(float(e["x"]), float(e["z"]), px, pz, base_angle, arc, r + float(e["radius"])):
						var is_c: bool = rng.randf() < crit_chance
						_damage_enemy(e, (base_dmg + armor_bonus) * (crit_mul if is_c else 1.0), p, slot, is_c)
			_damage_crates_in_radius(px + cos(base_angle) * 2.0, pz + sin(base_angle) * 2.0, 2.6, base_dmg, p)

		"crossbow":
			# Authentic Battle Bunny Crossbow: Random Cone Direction + Pierce ONLY on Crit + Point-Blank Hitbox Shotgun!
			var bolts: int = (10 if evolved else 4 + lvl) + extra_proj
			var rand_cone_a: float = rng.randf() * TAU
			var total_arc: float = 0.72 if evolved else 0.58
			for i in range(bolts):
				var offset: float = 0.0 if bolts == 1 else (float(i) / float(bolts - 1) - 0.5) * total_arc
				var a: float = rand_cone_a + offset
				var is_c: bool = rng.randf() < minf(0.95, crit_chance + 0.08)
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "crossbow_bolt",
					"x": px + cos(a) * 0.22, "y": 0.7, "z": pz + sin(a) * 0.22,
					"vx": cos(a) * 24.0, "vz": sin(a) * 24.0,
					"radius": 0.30,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": (4 + bonus_pierce) if is_c else 1,
					"hit_ids": {},
					"ttl": 0.68, "max_ttl": 0.68,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#ff7b54"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": false,
				})
			if vfx_lv >= 4:
				fx_queue.append({"type": "ring_pulse", "x": px, "z": pz, "radius": 1.4 + float(vfx_lv) * 0.15, "color": Color("#ff9f1c"), "level": vfx_lv, "owner_id": pid_str, "duration": 0.18})
			fx_queue.append({"type": "sfx", "sound": "crossbow_twang", "level": vfx_lv})

		"uwu_blaster":
			var tgt: Dictionary = _auto_target(px, pz, 16.5)
			if tgt.is_empty():
				return
			var ta: float = atan2(float(tgt["z"]) - pz, float(tgt["x"]) - px)
			var shots: int = (2 if evolved else 1) + int(extra_proj / 2)
			fx_queue.append({
				"type": "jinx_muzzle",
				"x": px + cos(ta) * 0.85,
				"z": pz + sin(ta) * 0.85,
				"angle": ta,
				"color": Color("#4deeea"),
				"level": vfx_lv, "owner_id": pid_str,
				"duration": 0.11,
			})
			for i in range(shots):
				var a: float = ta + (float(i) - float(shots - 1) * 0.5) * 0.08
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "uwu_laser",
					"x": px, "y": 0.8, "z": pz,
					"vx": cos(a) * 28.0, "vz": sin(a) * 28.0,
					"radius": 0.36 if evolved else 0.24,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": 2 if evolved else 1,
					"hit_ids": {},
					"ttl": 0.62, "max_ttl": 0.62,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#4deeea"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 1.6 * area_mul if evolved else 0.0,
					"leaves_feather": false,
				})
			fx_queue.append({"type": "sfx", "sound": "uwu_pew", "level": vfx_lv})

		"radiant_field":
			var r: float = (4.6 if evolved else 2.9 + float(lvl) * 0.25) * area_mul
			_radiant_pulse_counter += 1
			var super_nova: bool = evolved and (_radiant_pulse_counter % 3 == 0)
			var eff_r: float = r * 1.32 if super_nova else r
			var hp_ratio_dmg: float = float(p["stats"]["max_hp"]) * 0.015
			var mult: float = 1.75 if super_nova else 1.0
			fx_queue.append({"type": "radiant_pulse_fx", "x": px, "z": pz, "radius": eff_r, "level": vfx_lv, "owner_id": pid_str, "duration": 0.25})
			if super_nova:
				fx_queue.append({"type": "ring_pulse", "x": px, "z": pz, "radius": eff_r, "color": Color("#ffe66d"), "level": vfx_lv, "owner_id": pid_str, "duration": 0.30})
				fx_queue.append({"type": "sfx", "sound": "solar_flare", "level": 5})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if hypot_xz(float(e["x"]) - px, float(e["z"]) - pz) <= eff_r + float(e["radius"]):
					_damage_enemy(e, (base_dmg + hp_ratio_dmg) * mult, p, slot, false)
			_damage_crates_in_radius(px, pz, eff_r, base_dmg, p)

		"cyclonic_slicers":
			if not bool(slot.get("slicers_visible", true)):
				return
			fx_queue.append({"type": "sfx", "sound": "slicer_whir", "level": vfx_lv})
			var blades: int = (6 if evolved else 2 + int(lvl / 2)) + extra_proj
			var orbit_r: float = (3.6 if evolved else 2.75) * area_mul
			var hit_r: float = (0.95 if evolved else 0.72) * area_mul
			var oa: float = float(slot["orbit_angle"])
			for b in range(blades):
				var a: float = oa + (float(b) / float(blades)) * TAU
				var bx: float = px + cos(a) * orbit_r
				var bz: float = pz + sin(a) * orbit_r
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if hypot_xz(float(e["x"]) - bx, float(e["z"]) - bz) <= hit_r + float(e["radius"]):
						# Original Wiki: Cyclonic Slicers CANNOT critically strike, but knock back mobs!
						_damage_enemy(e, base_dmg, p, slot, false)
				_damage_crates_in_radius(bx, bz, hit_r, base_dmg, p)

		"blade_o_rang":
			var dirs: Array[float] = []
			if evolved:
				for k in range(4):
					dirs.append(base_angle + (float(k) / 4.0) * TAU)
			else:
				dirs.append(base_angle)
				for b in range(mini(2, extra_proj)):
					dirs.append(base_angle + float(b + 1) * 0.34 * (1.0 if b % 2 == 0 else -1.0))
			for a in dirs:
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "boomerang",
					"x": px, "y": 0.75, "z": pz,
					"vx": cos(a) * 18.0, "vz": sin(a) * 18.0,
					"radius": (0.85 if evolved else 0.58) * area_mul,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": 999,
					"hit_ids": {},
					"ttl": 1.35 * dur_mul, "max_ttl": 1.35 * dur_mul,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#64dfdf"),
					"return_to_owner": true, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": false,
				})
			fx_queue.append({"type": "sfx", "sound": "boomerang_spin", "level": vfx_lv})

		"iceblast_armor":
			p["ice_armor_ready"] = true
			if evolved:
				_trigger_ice_nova(p, slot, base_dmg, 5.0 * area_mul, 2.2 * dur_mul)

		"iaido_slash":
			# Directional Melee Katana Cut along `base_angle` (must face target/pillar, ignores 50% armor!)
			var cuts: int = 3 if evolved else 1
			for c_idx in range(cuts):
				var off_a: float = base_angle + float(c_idx - int(cuts / 2)) * 0.38
				var tx: float = px + cos(off_a) * 3.1
				var tz: float = pz + sin(off_a) * 3.1
				var splash_r: float = (3.2 if evolved else 2.5) * area_mul
				var mult: float = 1.0 if c_idx == 0 else 0.55
				fx_queue.append({
					"type": "iaido_flash",
					"x": tx, "z": tz, "angle": off_a + float(c_idx) * 0.7, "radius": splash_r, "evolved": evolved,
					"level": vfx_lv, "owner_id": pid_str,
					"duration": 0.25,
				})
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if hypot_xz(float(e["x"]) - tx, float(e["z"]) - tz) <= splash_r + float(e["radius"]):
						_damage_enemy(e, base_dmg * mult * crit_mul, p, slot, true, false, true)
				_damage_crates_in_radius(tx, tz, splash_r, base_dmg, p)
			fx_queue.append({"type": "sfx", "sound": "iaido_cut", "level": vfx_lv})

		"phantom_blades":
			var slash_angles: Array[float] = []
			if evolved:
				var count_e: int = 4 + extra_proj
				for k in range(count_e):
					slash_angles.append(base_angle + (float(k) / float(count_e)) * TAU)
			else:
				var count_n: int = 2 + extra_proj
				for k in range(count_n):
					slash_angles.append(base_angle + (float(k) - float(count_n - 1) * 0.5) * 0.42)
			for a in slash_angles:
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "phantom_slash",
					"x": px + cos(a) * 0.9, "y": 0.78, "z": pz + sin(a) * 0.9,
					"vx": cos(a) * 16.5, "vz": sin(a) * 16.5,
					"radius": (1.45 if evolved else 1.10) * area_mul,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": 99,
					"hit_ids": {},
					"ttl": 0.28 * dur_mul, "max_ttl": 0.28 * dur_mul,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#7dd3fc"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": false,
				})
			fx_queue.append({"type": "sfx", "sound": "phantom_blade", "level": vfx_lv})

		"shark_bite":
			var bite_r: float = (4.3 if evolved else 3.0 + float(lvl) * 0.18) * area_mul
			var bx: float = px + cos(base_angle) * 2.4
			var bz: float = pz + sin(base_angle) * 2.4
			fx_queue.append({
				"type": "shark_jaws",
				"x": bx, "z": bz, "angle": base_angle, "radius": bite_r, "evolved": evolved,
				"level": vfx_lv, "owner_id": pid_str,
				"duration": 0.32,
			})
			var bit_any: bool = false
			var exec_thresh: float = 0.48 if evolved else 0.40
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				if hypot_xz(float(e["x"]) - bx, float(e["z"]) - bz) <= bite_r + float(e["radius"]):
					bit_any = true
					var hp_ratio: float = float(e["hp"]) / maxf(1.0, float(e["max_hp"]))
					var exec_mul: float = 1.60 if hp_ratio <= exec_thresh else 1.0
					var is_c: bool = (hp_ratio <= exec_thresh) or (rng.randf() < crit_chance)
					var ex_x: float = float(e["x"])
					var ex_z: float = float(e["z"])
					_damage_enemy(e, base_dmg * exec_mul * (crit_mul if is_c else 1.0), p, slot, is_c)
					if evolved and float(e["hp"]) <= 0.0:
						fx_queue.append({"type": "ring_pulse", "x": ex_x, "z": ex_z, "radius": 3.6 * area_mul, "color": Color("#ff2a55"), "level": vfx_lv, "owner_id": pid_str, "duration": 0.30})
						for near_i in range(enemies.size() - 1, -1, -1):
							if near_i >= enemies.size():
								continue
							var ne: Dictionary = enemies[near_i]
							if hypot_xz(float(ne["x"]) - ex_x, float(ne["z"]) - ex_z) <= 3.6 * area_mul + float(ne["radius"]):
								_damage_enemy(ne, base_dmg * 0.60, p, slot, false, true)
			if bit_any:
				p["hp"] = minf(float(p["stats"]["max_hp"]), float(p["hp"]) + (36.0 if evolved else 20.0))
			_damage_crates_in_radius(bx, bz, bite_r * 0.8, base_dmg, p)
			fx_queue.append({"type": "sfx", "sound": "shark_chomp", "level": vfx_lv})
			if vfx_lv >= 5:
				fx_queue.append({"type": "screen_shake", "player_id": pid_str, "intensity": 0.22 if evolved else 0.14, "duration": 0.16})

		"titan_hammer":
			var slam_r: float = (4.5 if evolved else 3.1 + float(lvl) * 0.2) * area_mul
			var hx: float = px + cos(base_angle) * 2.3
			var hz: float = pz + sin(base_angle) * 2.3
			fx_queue.append({
				"type": "hammer_quake",
				"x": hx, "z": hz, "angle": base_angle, "radius": slam_r, "evolved": evolved,
				"level": vfx_lv, "owner_id": pid_str,
				"duration": 0.36,
			})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var e: Dictionary = enemies[ei]
				var d_h: float = hypot_xz(float(e["x"]) - hx, float(e["z"]) - hz)
				if d_h <= slam_r + float(e["radius"]):
					var is_c: bool = rng.randf() < crit_chance
					if str(e["kind"]) != "boss_pillar":
						e["stun_timer"] = maxf(float(e["stun_timer"]), 0.35 if bool(e["is_boss"]) else (1.1 if evolved else 0.70))
					e["vulnerable_timer"] = maxf(float(e.get("vulnerable_timer", 0.0)), 5.0 * dur_mul)
					_damage_enemy(e, base_dmg * (crit_mul if is_c else 1.0), p, slot, is_c, false, true)
				elif evolved and d_h <= slam_r * 1.35 + float(e["radius"]):
					_damage_enemy(e, base_dmg * 0.50, p, slot, false)
			_damage_crates_in_radius(hx, hz, slam_r, base_dmg, p)
			fx_queue.append({"type": "sfx", "sound": "hammer_quake", "level": vfx_lv})
			if vfx_lv >= 5:
				fx_queue.append({"type": "screen_shake", "player_id": pid_str, "intensity": 0.30 if evolved else 0.18, "duration": 0.20})

		"statikk_blade":
			var chains: int = 2 if evolved else 1
			var bounces: int = 10 if evolved else 3 + lvl
			fx_queue.append({
				"type": "slash_arc",
				"x": px, "z": pz, "angle": base_angle, "arc": PI * 0.72, "radius": 3.4 * area_mul,
				"color": Color("#4deeea") if evolved else Color("#ffe066"),
				"level": vfx_lv, "owner_id": pid_str,
				"duration": 0.20,
			})
			fx_queue.append({"type": "sfx", "sound": "zap_chain", "level": vfx_lv})
			for _c in range(chains):
				var visited: Dictionary = {}
				var cur_x: float = px
				var cur_z: float = pz
				var pts: Array[Vector3] = [Vector3(px, 0.9, pz)]
				for b in range(bounces):
					var best_idx: int = -1
					var best_d: float = (7.2 * area_mul) if b == 0 else 8.5
					for ei in range(enemies.size()):
						var cand: Dictionary = enemies[ei]
						if visited.has(cand["id"]):
							continue
						var d: float = hypot_xz(float(cand["x"]) - cur_x, float(cand["z"]) - cur_z)
						if d <= best_d:
							best_d = d
							best_idx = ei
					if best_idx < 0:
						break
					var hit_e: Dictionary = enemies[best_idx]
					visited[hit_e["id"]] = true
					cur_x = float(hit_e["x"])
					cur_z = float(hit_e["z"])
					pts.append(Vector3(cur_x, 0.9, cur_z))
					var is_c: bool = rng.randf() < crit_chance
					_damage_enemy(hit_e, base_dmg * (crit_mul if is_c else 1.0), p, slot, is_c)
				if pts.size() > 1:
					fx_queue.append({
						"type": "chain_lightning",
						"points": pts,
						"color": Color("#4deeea") if evolved else Color("#ffe066"),
						"level": vfx_lv, "owner_id": pid_str,
					})

		"fishbones_rpg":
			# Fires strictly along `base_angle` (cursor in Manual `[C]`, closest mob in Auto — NO auto-elite lock!)
			var count_r: int = (3 if evolved else 1 + int(lvl / 4)) + int(extra_proj / 2)
			for i in range(count_r):
				var a: float = base_angle + (float(i) - float(count_r - 1) * 0.5) * 0.18
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "rpg_shell",
					"x": px + cos(a) * 0.9, "y": 0.85, "z": pz + sin(a) * 0.9,
					"vx": cos(a) * 21.0, "vz": sin(a) * 21.0,
					"radius": 0.52,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": 1,
					"hit_ids": {},
					"ttl": 1.05, "max_ttl": 1.05,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#ff4fd8"),
					"return_to_owner": false, "returning": false,
					"explode_radius": (4.4 if evolved else 3.1 + float(lvl) * 0.2) * area_mul,
					"leaves_feather": false,
				})
			fx_queue.append({"type": "sfx", "sound": "rpg_launch", "level": vfx_lv})

		"tesla_rifle":
			var count_t: int = (2 if evolved else 1) + int(extra_proj / 2)
			for i in range(count_t):
				var a: float = base_angle + (float(i) - float(count_t - 1) * 0.5) * 0.12
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "tesla_bolt",
					"x": px + cos(a) * 0.8, "y": 0.80, "z": pz + sin(a) * 0.8,
					"vx": cos(a) * 30.0, "vz": sin(a) * 30.0,
					"radius": 0.36,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": 1,
					"hit_ids": {},
					"ttl": 0.72, "max_ttl": 0.72,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#3bf0ff"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": false,
					"chain_count": 10 if evolved else (3 + lvl),
				})
			fx_queue.append({"type": "sfx", "sound": "zap_chain", "level": vfx_lv})

		"ricochet_batblade":
			var count_b: int = (3 if evolved else 1 + int(lvl / 3)) + extra_proj
			for i in range(count_b):
				var a: float = base_angle + (float(i) - float(count_b - 1) * 0.5) * 0.24
				var is_c: bool = rng.randf() < crit_chance
				projectiles.append({
					"id": _alloc_id(),
					"owner_id": pid_str,
					"weapon_id": wid,
					"style": "batblade",
					"x": px + cos(a) * 0.7, "y": 0.78, "z": pz + sin(a) * 0.7,
					"vx": cos(a) * 24.0, "vz": sin(a) * 24.0,
					"radius": 0.46 if evolved else 0.36,
					"damage": base_dmg * (crit_mul if is_c else 1.0),
					"is_crit": is_c,
					"pierce": (8 if evolved else 5) + bonus_pierce,
					"hit_ids": {},
					"ttl": 1.65 * dur_mul, "max_ttl": 1.65 * dur_mul,
					"evolved": evolved,
					"level": vfx_lv,
					"color": Color("#e0aaff"),
					"return_to_owner": false, "returning": false,
					"explode_radius": 0.0,
					"leaves_feather": false,
					"bounces_left": 7 if evolved else 4,
				})
			fx_queue.append({"type": "sfx", "sound": "boomerang_spin", "level": vfx_lv})

		"ember_shortbow":
			var volleys: int = 3 if evolved else (1 + int(lvl / 4))
			for v_idx in range(volleys):
				var spread_a: float = base_angle + (float(v_idx) - float(volleys - 1) * 0.5) * 0.32
				var dist_lob: float = 8.0
				if str(p["aim_mode"]) == "manual":
					dist_lob = clampf(hypot_xz(float(p["aim_x"]) - px, float(p["aim_z"]) - pz), 3.0, 14.5)
				var fx_t: float = clampf(px + cos(spread_a) * dist_lob, -WORLD_HALF_SIZE + 2.5, WORLD_HALF_SIZE - 2.5)
				var fz_t: float = clampf(pz + sin(spread_a) * dist_lob, -WORLD_HALF_SIZE + 2.5, WORLD_HALF_SIZE - 2.5)
				fx_queue.append({
					"type": "xayah_recall_beam",
					"x0": px, "z0": pz, "x1": fx_t, "z1": fz_t,
					"color": Color("#ff6b35"),
					"level": vfx_lv, "owner_id": pid_str,
					"duration": 0.18,
				})
				zones.append({
					"id": _alloc_id(),
					"kind": "fire_pool",
					"owner_id": pid_str,
					"x": fx_t, "z": fz_t,
					"radius": (3.8 if evolved else 2.6 + float(lvl) * 0.18) * area_mul,
					"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
					"timer": 3.5 * dur_mul, "duration": 3.5 * dur_mul, "tick_timer": 0.05,
					"progress": 0.9, "damage": base_dmg, "evolved": evolved,
					"level": vfx_lv,
					"color": Color("#ff6b35"),
				})
			fx_queue.append({"type": "sfx", "sound": "fire_lob", "level": vfx_lv})

		"city_transit":
			# Summons train track along `aim_x/z` & `base_angle`!
			var cx: float = px + cos(base_angle) * 6.0
			var cz: float = pz + sin(base_angle) * 6.0
			var angles: Array[float] = [base_angle]
			if evolved:
				angles.append(base_angle + PI * 0.5)
			for a in angles:
				zones.append({
					"id": _alloc_id(),
					"kind": "train_track",
					"owner_id": pid_str,
					"x": cx, "z": cz,
					"radius": 0.0, "angle": a, "arc": 0.0,
					"length": 36.0, "width": (3.4 if evolved else 2.6) * area_mul,
					"timer": 0.65, "duration": 0.65, "tick_timer": 0.0,
					"progress": 0.0, "damage": base_dmg, "evolved": evolved,
					"level": vfx_lv,
					"color": Color("#b589ff"),
				})
			fx_queue.append({"type": "sfx", "sound": "train_horn", "level": vfx_lv})

		"annihilator":
			var strikes: int = 3 if evolved else 1
			for _s in range(strikes):
				var sx: float = px + rng.randf_range(-9.5, 9.5)
				var sz: float = pz + rng.randf_range(-9.5, 9.5)
				zones.append({
					"id": _alloc_id(),
					"kind": "annihilator_beam",
					"owner_id": pid_str,
					"x": sx, "z": sz,
					"radius": (5.0 if evolved else 3.6) * area_mul,
					"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
					"timer": 0.65, "duration": 0.65, "tick_timer": 0.0,
					"progress": 0.0, "damage": base_dmg, "evolved": evolved,
					"level": vfx_lv,
					"color": Color("#ff4d6d"),
				})

		"tibbers_mech":
			for sum in summons:
				if sum["owner_id"] == p["id"]:
					sum["slam_ready"] = true
					sum["damage"] = base_dmg
					sum["evolved"] = evolved

		"paw_poisoner":
			# Only drops poison trail if player is moving!
			if hypot_xz(float(p["vx"]), float(p["vz"])) > 0.5:
				zones.append({
					"id": _alloc_id(),
					"kind": "poison_pool",
					"owner_id": pid_str,
					"x": px, "z": pz,
					"radius": (2.9 if evolved else 1.85 + float(lvl) * 0.16) * area_mul,
					"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
					"timer": 3.4 * dur_mul, "duration": 3.4 * dur_mul, "tick_timer": 0.15,
					"progress": 0.9, "damage": base_dmg, "evolved": evolved,
					"level": vfx_lv,
					"color": Color("#ff4d6d"),
				})
				fx_queue.append({"type": "sfx", "sound": "poison_hiss", "level": vfx_lv})

		"sea_mine":
			var mines: int = 5 if evolved else 2 + int(lvl / 3)
			for _m in range(mines):
				var a: float = base_angle + rng.randf_range(-1.1, 1.1)
				var dist: float = rng.randf_range(3.8, 10.5)
				zones.append({
					"id": _alloc_id(),
					"kind": "sea_mine_zone",
					"owner_id": pid_str,
					"x": clampf(px + cos(a) * dist, -WORLD_HALF_SIZE + 2.0, WORLD_HALF_SIZE - 2.0),
					"z": clampf(pz + sin(a) * dist, -WORLD_HALF_SIZE + 2.0, WORLD_HALF_SIZE - 2.0),
					"radius": (3.2 if evolved else 2.4) * area_mul,
					"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
					"timer": 0.85, "duration": 0.85, "tick_timer": 0.0,
					"progress": 0.0, "damage": base_dmg, "evolved": evolved,
					"level": vfx_lv,
					"color": Color("#ffbe0b"),
				})
			fx_queue.append({"type": "sfx", "sound": "mine_drop", "level": vfx_lv})


func _ensure_tibbers_summon(p: Dictionary, slot: Dictionary) -> void:
	for s in summons:
		if s["owner_id"] == p["id"]:
			s["evolved"] = bool(slot["evolved"])
			return
	summons.append({
		"id": _alloc_id(),
		"owner_id": str(p["id"]),
		"x": float(p["x"]) + 2.0,
		"z": float(p["z"]) + 2.0,
		"vx": 0.0,
		"anim_time": 0.0,
		"evolved": bool(slot["evolved"]),
		"slam_ready": true,
		"damage": _weapon_damage(p, slot),
	})


func _update_summons(dt: float) -> void:
	for s in summons:
		var owner: Dictionary = get_player(str(s["owner_id"]))
		if bool(owner["dead"]):
			continue
		s["anim_time"] = float(s["anim_time"]) + dt * 8.0
		var evolved: bool = bool(s["evolved"])
		var sx: float = float(s["x"])
		var sz: float = float(s["z"])

		if hypot_xz(float(owner["x"]) - sx, float(owner["z"]) - sz) > 22.0:
			sx = float(owner["x"]) + 2.0
			sz = float(owner["z"]) + 2.0

		var tgt: Dictionary = _find_nearest_enemy(sx, sz, 18.0, false)
		if not tgt.is_empty():
			var dx: float = float(tgt["x"]) - sx
			var dz: float = float(tgt["z"]) - sz
			var d: float = maxf(0.01, hypot_xz(dx, dz))
			var spd: float = 11.2 if evolved else 8.6
			if d > 1.2:
				s["vx"] = (dx / d) * spd
				sx += float(s["vx"]) * dt
				sz += (dz / d) * spd * dt
			if bool(s["slam_ready"]) and d <= 3.5:
				s["slam_ready"] = false
				var slam_r: float = (4.4 if evolved else 3.0) * float(owner["stats"]["area_mul"]) * (0.85 + 0.15 * float(owner["stats"]["duration_mul"]))
				var slot: Dictionary = _find_weapon_slot(owner, "tibbers_mech")
				fx_queue.append({"type": "ring_pulse", "x": sx, "z": sz, "radius": slam_r, "color": Color("#ff9f1c"), "duration": 0.35})
				for ei in range(enemies.size() - 1, -1, -1):
					if ei >= enemies.size():
						continue
					var e: Dictionary = enemies[ei]
					if hypot_xz(float(e["x"]) - sx, float(e["z"]) - sz) <= slam_r + float(e["radius"]):
						if evolved and str(e["kind"]) != "boss_pillar":
							e["stun_timer"] = maxf(float(e["stun_timer"]), 0.3 if bool(e["is_boss"]) else 1.0)
						_damage_enemy(e, float(s["damage"]), owner, slot, true)

		s["x"] = sx
		s["z"] = sz


func _update_feathers(dt: float) -> void:
	for i in range(feathers.size() - 1, -1, -1):
		var f: Dictionary = feathers[i]
		f["age"] = float(f["age"]) + dt
		var owner: Dictionary = get_player(str(f["owner_id"]))
		if not bool(f["recalling"]):
			if float(f["age"]) > 16.0 * float(owner["stats"]["duration_mul"]):
				feathers.remove_at(i)
			continue

		var dx: float = float(owner["x"]) - float(f["x"])
		var dz: float = float(owner["z"]) - float(f["z"])
		var d: float = hypot_xz(dx, dz)
		if d <= 1.0:
			feathers.remove_at(i)
			continue

		var spd: float = 35.0
		f["x"] = float(f["x"]) + (dx / d) * spd * dt
		f["z"] = float(f["z"]) + (dz / d) * spd * dt

		var hit_ids: Dictionary = f["hit_ids"]
		var slot: Dictionary = _find_weapon_slot(owner, "xayah_dagger")
		for ei in range(enemies.size() - 1, -1, -1):
			if ei >= enemies.size():
				continue
			var e: Dictionary = enemies[ei]
			if hit_ids.has(e["id"]):
				continue
			if hypot_xz(float(e["x"]) - float(f["x"]), float(e["z"]) - float(f["z"])) <= 0.95 + float(e["radius"]):
				hit_ids[e["id"]] = true
				var stack_f: int = int(e.get("feather_stacks", 0)) + 1
				e["feather_stacks"] = stack_f
				if stack_f >= 5:
					e["feather_stacks"] = 0
					if str(e["kind"]) != "boss_pillar":
						e["stun_timer"] = maxf(float(e["stun_timer"]), 0.45 if bool(e["is_boss"]) else 1.6)
					_damage_enemy(e, float(f["damage"]) * 2.2, owner, slot, true)
				else:
					_damage_enemy(e, float(f["damage"]), owner, slot, false)


func _trigger_ice_nova(p: Dictionary, slot: Dictionary, dmg: float, radius: float, freeze_sec: float) -> void:
	var px: float = float(p["x"])
	var pz: float = float(p["z"])
	var ice_lv: int = 6 if bool(slot.get("evolved", false)) else int(slot.get("level", 1))
	fx_queue.append({"type": "ring_pulse", "x": px, "z": pz, "radius": radius, "color": Color("#72efdd"), "level": ice_lv, "owner_id": str(p["id"]), "duration": 0.4})
	fx_queue.append({"type": "sfx", "sound": "freeze", "level": ice_lv})
	for ei in range(enemies.size() - 1, -1, -1):
		if ei >= enemies.size():
			continue
		var e: Dictionary = enemies[ei]
		if hypot_xz(float(e["x"]) - px, float(e["z"]) - pz) <= radius + float(e["radius"]):
			if str(e["kind"]) != "boss_pillar":
				e["freeze_timer"] = maxf(float(e["freeze_timer"]), freeze_sec * 0.35 if bool(e["is_boss"]) else freeze_sec)
			_damage_enemy(e, dmg, p, slot, false)


func _ensure_radiant_zone(p: Dictionary, slot: Dictionary) -> void:
	var evolved: bool = bool(slot["evolved"])
	var rad_lv: int = 6 if evolved else int(slot["level"])
	var radius: float = (4.6 if evolved else 2.9 + float(slot["level"]) * 0.25) * float(p["stats"]["area_mul"])
	for z in zones:
		if z["kind"] == "radiant_aura" and z["owner_id"] == p["id"]:
			z["x"] = p["x"]
			z["z"] = p["z"]
			z["radius"] = radius
			z["evolved"] = evolved
			z["level"] = rad_lv
			z["color"] = Color("#ff9f1c") if evolved else Color("#ffe66d")
			return
	zones.append({
		"id": _alloc_id(),
		"kind": "radiant_aura",
		"owner_id": str(p["id"]),
		"x": float(p["x"]), "z": float(p["z"]), "radius": radius,
		"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
		"timer": 999999.0, "duration": 999999.0, "tick_timer": 0.0,
		"progress": 1.0, "damage": 0.0, "evolved": evolved,
		"level": rad_lv,
		"color": Color("#ff9f1c") if evolved else Color("#ffe66d"),
	})


func _point_hits_arena_or_obstacle(x: float, z: float, radius: float) -> bool:
	if boss_arena_active:
		if hypot_xz(x - boss_arena_x, z - boss_arena_z) >= boss_arena_radius - radius:
			return true
	return _point_hits_obstacle(x, z, radius)


func _update_projectiles(dt: float) -> void:
	for i in range(projectiles.size() - 1, -1, -1):
		var proj: Dictionary = projectiles[i]
		proj["ttl"] = float(proj["ttl"]) - dt

		if bool(proj["return_to_owner"]) and not bool(proj["returning"]) and float(proj["ttl"]) <= float(proj["max_ttl"]) * 0.5:
			proj["returning"] = true
			proj["hit_ids"] = {}

		if bool(proj["returning"]) and str(proj["owner_id"]) != "enemy":
			var owner_p: Dictionary = get_player(str(proj["owner_id"]))
			var dx: float = float(owner_p["x"]) - float(proj["x"])
			var dz: float = float(owner_p["z"]) - float(proj["z"])
			var d: float = hypot_xz(dx, dz)
			if d < 0.9:
				projectiles.remove_at(i)
				continue
			proj["vx"] = (dx / d) * 21.0
			proj["vz"] = (dz / d) * 21.0

		var prev_px: float = float(proj["x"])
		var prev_pz: float = float(proj["z"])
		proj["x"] = prev_px + float(proj["vx"]) * dt
		proj["z"] = prev_pz + float(proj["vz"]) * dt

		var style: String = str(proj["style"])
		if style != "train_car" and style != "boomerang" and style != "riven_crescent" and style != "tornado" and style != "phantom_slash" and style != "boss_sword" and style != "stampede_boar":
			if _point_hits_arena_or_obstacle(float(proj["x"]), float(proj["z"]), float(proj["radius"]) * 0.5):
				if style == "batblade" and int(proj.get("bounces_left", 0)) > 0:
					proj["bounces_left"] = int(proj["bounces_left"]) - 1
					var hit_x: bool = _point_hits_arena_or_obstacle(float(proj["x"]), prev_pz, float(proj["radius"]) * 0.5)
					var hit_z: bool = _point_hits_arena_or_obstacle(prev_px, float(proj["z"]), float(proj["radius"]) * 0.5)
					if hit_x:
						proj["vx"] = -float(proj["vx"])
						proj["x"] = prev_px
					if hit_z or not hit_x:
						proj["vz"] = -float(proj["vz"])
						proj["z"] = prev_pz
					proj["hit_ids"] = {}
					fx_queue.append({
						"type": "ring_pulse",
						"x": float(proj["x"]), "z": float(proj["z"]),
						"radius": 1.15,
						"color": Color("#ff5ae2") if bool(proj["evolved"]) else Color("#e0aaff"),
						"level": int(proj.get("level", 1)),
						"owner_id": str(proj["owner_id"]),
						"duration": 0.16,
					})
				else:
					if float(proj["explode_radius"]) > 0.0 and str(proj["owner_id"]) != "enemy":
						_detonate_projectile(proj)
					if bool(proj.get("leaves_feather", false)):
						_plant_feather(str(proj["owner_id"]), float(proj["x"]), float(proj["z"]), float(proj["damage"]))
					projectiles.remove_at(i)
					continue

		if str(proj["owner_id"]) == "enemy":
			var hit_p: bool = false
			var pierce_p: bool = (style == "boss_sword" or style == "stampede_boar")
			var p_hits: Dictionary = proj["hit_ids"]
			for p in players:
				if bool(p["dead"]) or float(p["y"]) > 0.90 or p_hits.has(p["id"]):
					continue
				if hypot_xz(float(p["x"]) - float(proj["x"]), float(p["z"]) - float(proj["z"])) <= float(p["radius"]) + float(proj["radius"]):
					p_hits[p["id"]] = true
					_damage_player(p, float(proj["damage"]))
					hit_p = true
					if not pierce_p:
						break
			if (hit_p and not pierce_p) or float(proj["ttl"]) <= 0.0:
				projectiles.remove_at(i)
			continue

		var owner: Dictionary = get_player(str(proj["owner_id"]))
		var wslot: Dictionary = _find_weapon_slot(owner, str(proj["weapon_id"]))
		var expired: bool = float(proj["ttl"]) <= 0.0
		var hit_dict: Dictionary = proj["hit_ids"]

		_damage_crates_in_radius(float(proj["x"]), float(proj["z"]), float(proj["radius"]) + 0.4, float(proj["damage"]), owner)

		for ei in range(enemies.size() - 1, -1, -1):
			if ei >= enemies.size():
				continue
			var e: Dictionary = enemies[ei]
			if hit_dict.has(e["id"]):
				continue
			if hypot_xz(float(e["x"]) - float(proj["x"]), float(e["z"]) - float(proj["z"])) <= float(e["radius"]) + float(proj["radius"]):
				hit_dict[e["id"]] = true
				var is_boss_or_elite: bool = bool(e["is_elite"]) or bool(e["is_boss"])

				if style == "tornado" and not bool(e["is_boss"]) and str(e["kind"]) != "boss_pillar":
					e["y"] = maxf(float(e.get("y", 0.0)), 0.15)
					e["vy"] = 9.2
					e["stun_timer"] = maxf(float(e["stun_timer"]), 0.9)

				var dist_scale: float = 1.0
				if style == "jinx_rocket":
					var missing_e: float = clampf(1.0 - float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 0.85)
					dist_scale = 1.0 + clampf(1.0 - float(proj["ttl"]) / float(proj["max_ttl"]), 0.0, 0.5) + missing_e * 0.55

				var hit_ex: float = float(e["x"])
				var hit_ez: float = float(e["z"])
				var hit_eid: int = int(e["id"])
				_damage_enemy(e, float(proj["damage"]) * dist_scale, owner, wslot, bool(proj["is_crit"]))

				if style == "tesla_bolt":
					var bounces_t: int = int(proj.get("chain_count", 4))
					var visited_t: Dictionary = {hit_eid: true}
					var cx_t: float = hit_ex
					var cz_t: float = hit_ez
					var pts_t: Array[Vector3] = [Vector3(cx_t, 0.9, cz_t)]
					for _bt in range(bounces_t - 1):
						var best_ti: int = -1
						var best_td: float = 8.8
						for cand_i in range(enemies.size()):
							var cand_e: Dictionary = enemies[cand_i]
							if visited_t.has(cand_e["id"]):
								continue
							var dt_e: float = hypot_xz(float(cand_e["x"]) - cx_t, float(cand_e["z"]) - cz_t)
							if dt_e <= best_td:
								best_td = dt_e
								best_ti = cand_i
						if best_ti < 0:
							break
						var next_e: Dictionary = enemies[best_ti]
						visited_t[next_e["id"]] = true
						cx_t = float(next_e["x"])
						cz_t = float(next_e["z"])
						pts_t.append(Vector3(cx_t, 0.9, cz_t))
						_damage_enemy(next_e, float(proj["damage"]) * 0.78, owner, wslot, bool(proj["is_crit"]), true)
					if pts_t.size() > 1:
						fx_queue.append({
							"type": "chain_lightning",
							"points": pts_t,
							"color": Color("#3bf0ff"),
							"level": int(proj.get("level", 1)),
							"owner_id": str(proj["owner_id"]),
						})

				if style == "batblade" and int(proj.get("bounces_left", 0)) > 0:
					proj["bounces_left"] = int(proj["bounces_left"]) - 1
					fx_queue.append({
						"type": "ring_pulse",
						"x": float(proj["x"]), "z": float(proj["z"]),
						"radius": 1.15,
						"color": Color("#ff5ae2") if bool(proj["evolved"]) else Color("#e0aaff"),
						"level": int(proj.get("level", 1)),
						"owner_id": str(proj["owner_id"]),
						"duration": 0.16,
					})
					var best_re: Dictionary = {}
					var best_rd: float = 9.5
					for cand_re in enemies:
						if hit_dict.has(cand_re["id"]):
							continue
						var dr: float = hypot_xz(float(cand_re["x"]) - float(proj["x"]), float(cand_re["z"]) - float(proj["z"]))
						if dr <= best_rd:
							best_rd = dr
							best_re = cand_re
					if not best_re.is_empty():
						var ra: float = atan2(float(best_re["z"]) - float(proj["z"]), float(best_re["x"]) - float(proj["x"]))
						proj["vx"] = cos(ra) * 24.0
						proj["vz"] = sin(ra) * 24.0

				if style == "jinx_rocket" and is_boss_or_elite:
					proj["pierce"] = 0
				else:
					proj["pierce"] = int(proj["pierce"]) - 1

				if float(proj["explode_radius"]) > 0.0 and (int(proj["pierce"]) <= 0 or style == "uwu_laser"):
					_detonate_projectile(proj)

				if int(proj["pierce"]) <= 0:
					expired = true
					break

		if expired:
			if (style == "jinx_rocket" or style == "rpg_shell") and float(proj["explode_radius"]) > 0.0 and int(proj["pierce"]) > 0:
				_detonate_projectile(proj)
			if bool(proj.get("leaves_feather", false)):
				_plant_feather(str(proj["owner_id"]), float(proj["x"]), float(proj["z"]), float(proj["damage"]))
			projectiles.remove_at(i)


func _plant_feather(owner_id: String, x: float, z: float, dmg: float) -> void:
	if feathers.size() >= 50:
		feathers.pop_front()
	feathers.append({
		"id": _alloc_id(),
		"owner_id": owner_id,
		"x": clampf(x, -WORLD_HALF_SIZE + 1.0, WORLD_HALF_SIZE - 1.0),
		"z": clampf(z, -WORLD_HALF_SIZE + 1.0, WORLD_HALF_SIZE - 1.0),
		"damage": dmg * 1.25,
		"recalling": false,
		"hit_ids": {},
		"age": 0.0,
	})


func _damage_crates_in_radius(cx: float, cz: float, radius: float, dmg: float, attacker: Dictionary) -> void:
	for i in range(crates.size() - 1, -1, -1):
		var c: Dictionary = crates[i]
		if hypot_xz(float(c["x"]) - cx, float(c["z"]) - cz) <= radius + float(c["radius"]):
			c["hp"] = float(c["hp"]) - dmg
			c["hurt_flash"] = 1.0
			if float(c["hp"]) <= 0.0:
				var bx: float = float(c["x"])
				var bz: float = float(c["z"])
				var kind: String = str(c["kind"])
				crates.remove_at(i)
				if tutorial_director != null:
					tutorial_director.on_event("crate_broken", c)

				if kind == "yuumi_vase":
					if not active_yuumi_quest.is_empty():
						active_yuumi_quest["last_actor_id"] = str(attacker["id"])
					fx_queue.append({"type": "particles", "x": bx, "y": 0.9, "z": bz, "color": Color("#4deeea"), "count": 14, "speed": 7.5})
					fx_queue.append({"type": "sfx", "player_id": str(attacker["id"]), "sound": "pickup_exp"})
					spawn_pickup("exp_medium", bx, bz, 28.0)
				elif kind == "explosive_barrel" or kind == "cryo_canister":
					var cryo: bool = kind == "cryo_canister"
					var blast_r: float = 8.5 if cryo else 6.2
					var blast_color: Color = Color("#4deeea") if cryo else Color("#ff4d6d")
					fx_queue.append({"type": "ring_pulse", "x": bx, "z": bz, "radius": blast_r, "color": blast_color, "duration": 0.42})
					fx_queue.append({"type": "particles", "x": bx, "y": 1.0, "z": bz, "color": Color("#ff9f1c"), "count": 18, "speed": 9.0})
					fx_queue.append({"type": "screen_shake", "intensity": 0.42, "duration": 0.26})
					fx_queue.append({"type": "sfx", "sound": "explosion"})
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - bx, float(e["z"]) - bz) <= blast_r + float(e["radius"]):
							if cryo:
								e["freeze_timer"] = maxf(float(e["freeze_timer"]), 4.0)
							_damage_enemy(e, (520.0 if cryo else 460.0) * float(attacker["stats"]["damage_mul"]), attacker, {}, true)
				else:
					fx_queue.append({"type": "particles", "x": bx, "y": 0.8, "z": bz, "color": Color("#ffe066"), "count": 12, "speed": 6.0})
					fx_queue.append({"type": "sfx", "sound": "pickup_gold"})
					for g in range(3):
						spawn_pickup("gold_coin", bx + float(g - 1) * 0.8, bz, float(c.get("coin_value", 10.0)))
					spawn_pickup("exp_large", bx, bz + 0.7, 42.0)
					if rng.randf() < 0.35:
						spawn_pickup("health_pack", bx, bz - 0.7, 220.0)
					elif rng.randf() < 0.25:
						spawn_pickup("magnet_orb", bx, bz - 0.7, 1.0)


func _detonate_projectile(proj: Dictionary) -> void:
	var er: float = float(proj["explode_radius"])
	if er <= 0.0 or str(proj["owner_id"]) == "enemy":
		return
	var owner: Dictionary = get_player(str(proj["owner_id"]))
	var wslot: Dictionary = _find_weapon_slot(owner, str(proj["weapon_id"]))
	var px: float = float(proj["x"])
	var pz: float = float(proj["z"])
	var style: String = str(proj["style"])

	var p_lv: int = int(proj.get("level", 1))
	var p_owner: String = str(proj["owner_id"])
	if style == "jinx_rocket" or style == "jinx_tracer":
		fx_queue.append({"type": "jinx_graffiti_star", "x": px, "z": pz, "radius": er, "level": p_lv, "owner_id": p_owner, "duration": 0.38})
	elif style == "rpg_shell":
		fx_queue.append({"type": "ring_pulse", "x": px, "z": pz, "radius": er, "color": Color("#ff6b35"), "level": p_lv, "owner_id": p_owner, "duration": 0.36})
		fx_queue.append({"type": "particles", "x": px, "y": 0.8, "z": pz, "color": Color("#ff4fd8"), "count": 12, "speed": 7.5})
		fx_queue.append({"type": "sfx", "sound": "explosion", "level": p_lv})
		if p_lv >= 5:
			fx_queue.append({"type": "screen_shake", "player_id": p_owner, "intensity": 0.26 if bool(proj["evolved"]) else 0.16, "duration": 0.18})
	else:
		fx_queue.append({"type": "ring_pulse", "x": px, "z": pz, "radius": er, "color": proj["color"], "level": p_lv, "owner_id": p_owner, "duration": 0.32})

	if style == "jinx_rocket":
		fx_queue.append({"type": "screen_shake", "intensity": 0.52, "duration": 0.32})
		fx_queue.append({"type": "sfx", "sound": "explosion", "level": 6})

	_damage_crates_in_radius(px, pz, er, float(proj["damage"]) * 0.8, owner)
	for ei in range(enemies.size() - 1, -1, -1):
		if ei >= enemies.size():
			continue
		var e: Dictionary = enemies[ei]
		if hypot_xz(float(e["x"]) - px, float(e["z"]) - pz) <= er + float(e["radius"]):
			_damage_enemy(e, float(proj["damage"]) * 0.75, owner, wslot, bool(proj["is_crit"]))


func _update_zones(dt: float) -> void:
	for i in range(zones.size() - 1, -1, -1):
		var z: Dictionary = zones[i]
		var kind: String = str(z["kind"])
		if tutorial_director != null and not tutorial_director.is_zone_enabled(z):
			continue

		if kind == "radiant_aura":
			var owner: Dictionary = get_player(str(z["owner_id"]))
			if bool(owner["dead"]):
				zones.remove_at(i)
			continue

		if kind == "healing_beacon":
			if float(z["progress"]) < 1.0:
				z["progress"] = minf(1.0, float(z["progress"]) + dt / float(z["duration"]))
			else:
				for p in players:
					if not bool(p["dead"]) and (tutorial_mode or float(p["hp"]) < float(p["stats"]["max_hp"]) * 0.90):
						if hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]):
							var heal: int = roundi(float(p["stats"]["max_hp"]) * 0.30)
							p["hp"] = minf(float(p["stats"]["max_hp"]), float(p["hp"]) + float(heal))
							z["progress"] = 0.0
							if tutorial_director != null:
								tutorial_director.on_event("healing_beacon")
							fx_queue.append({
								"type": "damage_text",
								"x": float(p["x"]), "y": 1.6, "z": float(p["z"]),
								"amount": heal, "is_crit": false, "is_heal": true, "is_hurt": false, "label": "",
							})
							break
			continue

		if kind == "cursed_shrine":
			if boss_arena_active:
				continue
			var occupant: Dictionary = {}
			for p in players:
				if not bool(p["dead"]) and hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]):
					occupant = p
					break
			if not occupant.is_empty():
				z["progress"] = minf(1.0, float(z["progress"]) + dt / 1.8)
				if float(z["progress"]) >= 1.0:
					_trigger_cursed_shrine(z, occupant)
					zones.remove_at(i)
					continue
			else:
				z["progress"] = maxf(0.0, float(z["progress"]) - dt * 0.4)
			continue

		if kind == "auto_turret" or kind == "gene_pod" or kind == "jump_pad":
			if _update_sector_device(z, dt):
				zones.remove_at(i)
			continue

		if kind == "gamble_slot" or kind == "vip_gamble_slot":
			var cost: int = 20 if kind == "vip_gamble_slot" else 40
			if float(z["timer"]) > 0.0:
				z["timer"] = maxf(0.0, float(z["timer"]) - dt)
				continue
			var gambler: Dictionary = {}
			for p in players:
				if not bool(p["dead"]) and int(p["credits"]) >= cost and hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]):
					gambler = p
					break
			if not gambler.is_empty():
				z["progress"] = minf(1.0, float(z["progress"]) + dt / 1.2)
				if float(z["progress"]) >= 1.0:
					z["progress"] = 0.0
					z["timer"] = 14.0
					_spin_gamble_slot(z, gambler)
			else:
				z["progress"] = maxf(0.0, float(z["progress"]) - dt * 0.5)
			continue

		if kind == "map_device":
			if float(z["timer"]) > 0.0:
				z["timer"] = float(z["timer"]) - dt
				z["angle"] = float(z["angle"]) + dt * 2.4
				z["tick_timer"] = float(z["tick_timer"]) - dt
				if float(z["tick_timer"]) <= 0.0:
					z["tick_timer"] = 0.14
					var tactical: bool = _uses_tactical_curve()
					var p0: Dictionary = get_player(str(z["activator_id"])) if tactical and z.has("activator_id") else _first_alive_player()
					var b_ang: float = float(z["angle"])
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if _point_near_segment(float(e["x"]), float(e["z"]), float(z["x"]), float(z["z"]), float(z["x"]) + cos(b_ang) * 26.0, float(z["z"]) + sin(b_ang) * 26.0, 1.7 + float(e["radius"])):
							if tactical:
								_damage_with_facility(e, 315.0, p0)
							else:
								_damage_enemy(e, 220.0 * float(p0["stats"]["damage_mul"]), p0, {}, true)
				continue

			if float(z["progress"]) < 1.0:
				z["progress"] = minf(1.0, float(z["progress"]) + dt / float(z["duration"]))
			else:
				for p in players:
					if not bool(p["dead"]) and hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]):
						z["progress"] = 0.0
						_activate_map_super_device(z, p)
						if tutorial_director != null:
							tutorial_director.on_event("map_device")
						break
			continue

		z["timer"] = float(z["timer"]) - dt

		match kind:
			"poison_pool":
				z["tick_timer"] = float(z["tick_timer"]) - dt
				if float(z["tick_timer"]) <= 0.0:
					z["tick_timer"] = 0.45
					var owner_p: Dictionary = get_player(str(z["owner_id"]))
					var wslot: Dictionary = _find_weapon_slot(owner_p, "paw_poisoner")
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
							_damage_enemy(e, float(z["damage"]), owner_p, wslot, false, false, bool(z["evolved"]))

			"fire_pool":
				z["tick_timer"] = float(z["tick_timer"]) - dt
				if float(z["tick_timer"]) <= 0.0:
					z["tick_timer"] = 0.42
					var owner_p: Dictionary = get_player(str(z["owner_id"]))
					var wslot: Dictionary = _find_weapon_slot(owner_p, "ember_shortbow")
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
							_damage_enemy(e, float(z["damage"]), owner_p, wslot, false, false, bool(z["evolved"]))

			"sea_mine_zone":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					var owner_p: Dictionary = get_player(str(z["owner_id"]))
					var wslot: Dictionary = _find_weapon_slot(owner_p, "sea_mine")
					var m_lv: int = int(z.get("level", 1))
					fx_queue.append({"type": "ring_pulse", "x": float(z["x"]), "z": float(z["z"]), "radius": float(z["radius"]), "color": Color("#ffbe0b"), "level": m_lv, "owner_id": str(z["owner_id"]), "duration": 0.32})
					if m_lv >= 4:
						fx_queue.append({"type": "ring_pulse", "x": float(z["x"]), "z": float(z["z"]), "radius": float(z["radius"]) * 0.58, "color": Color("#72efdd"), "level": m_lv, "owner_id": str(z["owner_id"]), "duration": 0.22})
					fx_queue.append({"type": "sfx", "sound": "mine_blast", "level": m_lv})
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
							_damage_enemy(e, float(z["damage"]), owner_p, wslot, true)
					_damage_crates_in_radius(float(z["x"]), float(z["z"]), float(z["radius"]), float(z["damage"]), owner_p)
					zones.remove_at(i)
					continue

			"annihilator_beam":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					var owner_p: Dictionary = get_player(str(z["owner_id"]))
					var wslot: Dictionary = _find_weapon_slot(owner_p, "annihilator")
					var b_lv: int = int(z.get("level", 1))
					fx_queue.append({
						"type": "orbital_sky_beam",
						"x": float(z["x"]), "z": float(z["z"]),
						"radius": float(z["radius"]),
						"level": b_lv,
						"evolved": bool(z["evolved"]),
						"owner_id": str(z["owner_id"]),
						"duration": 0.46,
					})
					fx_queue.append({"type": "sfx", "sound": "orbital_blast", "level": b_lv})
					if b_lv >= 5:
						fx_queue.append({"type": "screen_shake", "player_id": str(z["owner_id"]), "intensity": 0.34 if bool(z["evolved"]) else 0.22, "duration": 0.22})
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
							var prev_hp: float = float(e["hp"])
							_damage_enemy(e, float(z["damage"]), owner_p, wslot, true)
							if prev_hp > 0.0 and float(e["hp"]) <= 0.0:
								spawn_pickup("exp_large", float(e["x"]), float(e["z"]), 30.0)
					_damage_crates_in_radius(float(z["x"]), float(z["z"]), float(z["radius"]), float(z["damage"]), owner_p)
					zones.remove_at(i)
					continue

			"jinx_trap":
				var triggered: bool = float(z["timer"]) <= 0.1
				if not triggered:
					for e in enemies:
						if str(e["kind"]) != "boss_pillar" and hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) * 0.85 + float(e["radius"]):
							triggered = true
							break
				if triggered:
					var owner_p: Dictionary = get_player(str(z["owner_id"]))
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
							if str(e["kind"]) != "boss_pillar":
								e["stun_timer"] = maxf(float(e["stun_timer"]), 0.6 if bool(e["is_boss"]) else 1.8)
							_damage_enemy(e, float(z["damage"]), owner_p, {}, false)
					fx_queue.append({"type": "jinx_graffiti_star", "x": float(z["x"]), "z": float(z["z"]), "radius": float(z["radius"]), "duration": 0.3})
					zones.remove_at(i)
					continue

			"leona_solar":
				var owner_p: Dictionary = get_player(str(z["owner_id"]))
				var elapsed_z: float = float(z["duration"]) - float(z["timer"])
				if float(z["progress"]) < 1.0 and elapsed_z >= 0.55:
					z["progress"] = 1.0
					fx_queue.append({"type": "leona_sunburst", "x": float(z["x"]), "z": float(z["z"]), "radius": float(z["radius"]), "level": int(z.get("level", 6)), "owner_id": str(z["owner_id"]), "duration": 0.55})
					fx_queue.append({"type": "screen_shake", "intensity": 0.45, "duration": 0.3})
					fx_queue.append({"type": "sfx", "sound": "explosion", "level": 6})
					for ei in range(enemies.size() - 1, -1, -1):
						if ei >= enemies.size():
							continue
						var e: Dictionary = enemies[ei]
						if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
							if str(e["kind"]) != "boss_pillar":
								e["stun_timer"] = maxf(float(e["stun_timer"]), 0.9 if bool(e["is_boss"]) else 2.2)
							_damage_enemy(e, float(z["damage"]), owner_p, {}, true)
					_damage_crates_in_radius(float(z["x"]), float(z["z"]), float(z["radius"]), float(z["damage"]), owner_p)
				elif float(z["progress"]) >= 1.0:
					z["tick_timer"] = float(z["tick_timer"]) - dt
					if float(z["tick_timer"]) <= 0.0:
						z["tick_timer"] = 0.5
						for ei in range(enemies.size() - 1, -1, -1):
							if ei >= enemies.size():
								continue
							var e: Dictionary = enemies[ei]
							if hypot_xz(float(e["x"]) - float(z["x"]), float(e["z"]) - float(z["z"])) <= float(z["radius"]) + float(e["radius"]):
								_damage_enemy(e, float(z["damage"]) * 0.18, owner_p, {}, false)
				else:
					z["progress"] = elapsed_z / 0.55

			"train_track":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					var half_l: float = float(z["length"]) * 0.5
					var a: float = float(z["angle"])
					var owner_p: Dictionary = get_player(str(z["owner_id"]))
					var t_lv: int = int(z.get("level", 1))
					var is_c: bool = rng.randf() < float(owner_p["stats"]["crit_chance"])
					projectiles.append({
						"id": _alloc_id(),
						"owner_id": str(owner_p["id"]),
						"weapon_id": "city_transit",
						"style": "train_car",
						"x": float(z["x"]) - cos(a) * half_l, "y": 1.0, "z": float(z["z"]) - sin(a) * half_l,
						"vx": cos(a) * 44.0, "vz": sin(a) * 44.0,
						"radius": float(z["width"]) * 0.55,
						"damage": float(z["damage"]) * (float(owner_p["stats"]["crit_mul"]) if is_c else 1.0),
						"is_crit": is_c,
						"pierce": 9999,
						"hit_ids": {},
						"ttl": float(z["length"]) / 44.0, "max_ttl": float(z["length"]) / 44.0,
						"evolved": bool(z["evolved"]),
						"level": t_lv,
						"color": Color("#b589ff"),
						"return_to_owner": false, "returning": false,
						"explode_radius": 0.0,
						"leaves_feather": false,
					})
					fx_queue.append({"type": "screen_shake", "player_id": str(owner_p["id"]), "intensity": 0.18 + float(t_lv) * 0.03, "duration": 0.22})
					fx_queue.append({"type": "sfx", "sound": "explosion", "level": t_lv})
					zones.remove_at(i)
					continue

			"stampede_lane":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					var half_l: float = float(z["length"]) * 0.5
					var a: float = float(z["angle"])
					projectiles.append({
						"id": _alloc_id(),
						"owner_id": "enemy",
						"weapon_id": "",
						"style": "stampede_boar",
						"x": float(z["x"]) - cos(a) * half_l, "y": 0.85, "z": float(z["z"]) - sin(a) * half_l,
						"vx": cos(a) * 32.0, "vz": sin(a) * 32.0,
						"radius": float(z["width"]) * 0.48,
						"damage": float(z["damage"]),
						"is_crit": false, "pierce": 99, "hit_ids": {},
						"ttl": float(z["length"]) / 32.0, "max_ttl": float(z["length"]) / 32.0,
						"evolved": false, "level": 1, "color": Color("#ff2a55"),
						"return_to_owner": false, "returning": false,
						"explode_radius": 0.0, "leaves_feather": false,
					})
					fx_queue.append({"type": "sfx", "sound": "explosion"})
					zones.remove_at(i)
					continue

			"sword_wall_lane":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					var half_l: float = float(z["length"]) * 0.5
					var a: float = float(z["angle"])
					projectiles.append({
						"id": _alloc_id(),
						"owner_id": "enemy",
						"weapon_id": "",
						"style": "boss_sword",
						"x": float(z["x"]) - cos(a) * half_l, "y": 1.1, "z": float(z["z"]) - sin(a) * half_l,
						"vx": cos(a) * 25.0, "vz": sin(a) * 25.0,
						"radius": float(z["width"]) * 0.46,
						"damage": float(z["damage"]),
						"is_crit": false, "pierce": 99, "hit_ids": {},
						"ttl": float(z["length"]) / 25.0, "max_ttl": float(z["length"]) / 25.0,
						"evolved": true, "level": 1, "color": Color("#ff2a55"),
						"return_to_owner": false, "returning": false,
						"explode_radius": 0.0, "leaves_feather": false,
					})
					fx_queue.append({"type": "sfx", "sound": "skill_r"})
					zones.remove_at(i)
					continue

			"yuumi_zone":
				var activator: Dictionary = {}
				for p in players:
					if not bool(p["dead"]) and hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]):
						activator = p
						break
				if not activator.is_empty():
					z["progress"] = minf(1.0, float(z["progress"]) + dt / 1.4)
					if float(z["progress"]) >= 1.0:
						_start_interactive_yuumi_quest(float(z["x"]), float(z["z"]), str(activator["id"]))
						zones.remove_at(i)
						continue
				else:
					z["progress"] = maxf(0.0, float(z["progress"]) - dt * 0.25)

			"belveth_trial":
				var occupied: bool = false
				for p in players:
					if not bool(p["dead"]) and hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]):
						occupied = true
						break
				if occupied:
					z["progress"] = minf(1.0, float(z["progress"]) + dt / 1.4)
					if float(z["progress"]) >= 1.0:
						_trial_wave_timer = 12.0
						fx_queue.append({
							"type": "banner",
							"text": "守点试炼 · 存活 12 秒",
							"subtext": "小心预判跳扑蛙红圈与剧毒自爆虫！",
							"tone": "warning",
						})
						zones.remove_at(i)
						continue

			"boss_cone":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					fx_queue.append({"type": "slash_arc", "x": float(z["x"]), "z": float(z["z"]), "angle": float(z["angle"]), "arc": float(z["arc"]), "radius": float(z["radius"]), "color": Color("#ff2a55")})
					fx_queue.append({"type": "screen_shake", "intensity": 0.4, "duration": 0.25})
					fx_queue.append({"type": "sfx", "sound": "explosion"})
					for p in players:
						if not bool(p["dead"]) and float(p["y"]) <= 0.90 and _is_point_in_cone(float(p["x"]), float(p["z"]), float(z["x"]), float(z["z"]), float(z["angle"]), float(z["arc"]), float(z["radius"]) + float(p["radius"])):
							_damage_player(p, float(z["damage"]))
					zones.remove_at(i)
					continue

			"acid_puddle":
				z["tick_timer"] = float(z["tick_timer"]) - dt
				if float(z["timer"]) > 0.0 and float(z["tick_timer"]) <= 0.0:
					z["tick_timer"] = 0.4
					for p in players:
						if not bool(p["dead"]) and _is_on_acid(p, z):
							_damage_player(p, float(z["damage"]))

			"boss_circle", "hopper_leap", "mortar_shell":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0:
					var c_ring: Color = Color(z["color"])
					fx_queue.append({"type": "ring_pulse", "x": float(z["x"]), "z": float(z["z"]), "radius": float(z["radius"]), "color": c_ring, "duration": 0.32})
					for p in players:
						if float(z["damage"]) > 0.0 and not bool(p["dead"]) and float(p["y"]) <= 0.90 and hypot_xz(float(p["x"]) - float(z["x"]), float(p["z"]) - float(z["z"])) <= float(z["radius"]) + float(p["radius"]):
							_damage_player(p, float(z["damage"]))
					zones.remove_at(i)
					continue

			"boss_line":
				z["progress"] = clampf(1.0 - float(z["timer"]) / float(z["duration"]), 0.0, 1.0)
				if float(z["timer"]) <= 0.0 and float(z["damage"]) > 0.0:
					var a_bl: float = float(z["angle"])
					var half_bl: float = float(z["length"]) * 0.5
					var x0_b: float = float(z["x"]) - cos(a_bl) * half_bl
					var z0_b: float = float(z["z"]) - sin(a_bl) * half_bl
					var x1_b: float = float(z["x"]) + cos(a_bl) * half_bl
					var z1_b: float = float(z["z"]) + sin(a_bl) * half_bl
					fx_queue.append({
						"type": "xayah_recall_beam",
						"x0": x0_b, "z0": z0_b, "x1": x1_b, "z1": z1_b, "duration": 0.24,
					})
					for p in players:
						if not bool(p["dead"]) and float(p["y"]) <= 0.90:
							if _point_near_segment(float(p["x"]), float(p["z"]), x0_b, z0_b, x1_b, z1_b, float(z["width"]) * 0.5 + float(p["radius"])):
								_damage_player(p, float(z["damage"]))
					zones.remove_at(i)
					continue

		if float(z["timer"]) <= 0.0:
			zones.remove_at(i)


func _trigger_cursed_shrine(z: Dictionary, p: Dictionary) -> void:
	if tutorial_director != null:
		tutorial_director.on_event("cursed_shrine")
	var cost_hp: int = maxi(50, roundi(float(p["hp"]) * 0.35))
	p["hp"] = maxf(40.0, float(p["hp"]) - float(cost_hp))
	if tutorial_mode:
		p["hp"] = maxf(float(p["hp"]), float(p["stats"]["max_hp"]) * 0.15)
	p["hurt_flash"] = 1.0
	fx_queue.append({
		"type": "damage_text",
		"x": float(p["x"]), "y": 1.8, "z": float(p["z"]),
		"amount": cost_hp, "is_crit": false, "is_heal": false, "is_hurt": true, "label": "鲜血献祭 -%d!" % cost_hp,
	})
	if tutorial_director == null:
		_spawn_enemy_at("elite_bruiser", float(z["x"]) + 6.5, float(z["z"]))
		_spawn_enemy_at("elite_bruiser", float(z["x"]) - 6.5, float(z["z"]))
	for py in players:
		_open_yuumi_modal(py)
	fx_queue.append({
		"type": "banner",
		"text": ("🩸 诅咒祭坛契约生效（【%s】献祭鲜血）！" % str(p["name"])) if players.size() > 1 else "🩸 诅咒祭坛契约生效！",
		"subtext": "选择一项星糖猫强化。" if tutorial_mode else "全队获得星糖猫强化，击破双精英再得两张金卡。",
		"tone": "boss",
	})


func _spin_gamble_slot(z: Dictionary, p: Dictionary) -> void:
	var vip: bool = str(z.get("kind", "")) == "vip_gamble_slot"
	p["credits"] = int(p["credits"]) - (20 if vip else 40)
	if tutorial_director != null:
		p["credits"] = int(p["credits"]) + 80
		tutorial_director.on_event("gamble_slot")
		return
	var luck_bonus: float = float(p["stats"]["luck"]) * 0.004
	var roll: float = rng.randf() - luck_bonus

	if roll < (0.44 if vip else 0.22):
		spawn_pickup("access_card", float(z["x"]) + 1.5, float(z["z"]), 1.0)
		p["credits"] = int(p["credits"]) + 110
		fx_queue.append({
			"type": "banner",
			"text": "🎰 头奖 JACKPOT！！【%s】狂赢 +110 战术币 + 【超武权限卡】！" % str(p["name"]),
			"subtext": "运营天胡！",
			"tone": "evolve",
		})
		fx_queue.append({"type": "sfx", "sound": "evolve"})
	elif roll < 0.68:
		var upgradable: Array = []
		for w in p["weapons"]:
			if int(w["level"]) < 5:
				upgradable.append(w)
		if not upgradable.is_empty():
			var slot: Dictionary = upgradable[rng.randi_range(0, upgradable.size() - 1)]
			slot["level"] = int(slot["level"]) + 1
			var wname: String = str(GameCatalog.WEAPONS[str(slot["id"])]["name"])
			fx_queue.append({"type": "banner", "text": "🎰 轮盘中奖：【%s】的 %s 免费升至 Lv.%d！" % [str(p["name"]), wname, int(slot["level"])], "subtext": "", "tone": "info"})
		else:
			p["credits"] = int(p["credits"]) + 75
			fx_queue.append({"type": "banner", "text": "🎰 轮盘返利：【%s】赢回 +75 战术币！" % str(p["name"]), "subtext": "", "tone": "info"})
		fx_queue.append({"type": "sfx", "sound": "level_up"})
	else:
		for k in range(4):
			var a: float = (float(k) / 4.0) * TAU
			_spawn_enemy_at("baneling", float(z["x"]) + cos(a) * 6.0, float(z["z"]) + sin(a) * 6.0)
		fx_queue.append({
			"type": "banner",
			"text": "💥 轮盘踩雷短路！炸出 4 只剧毒自爆虫！",
			"subtext": "快切 [C] 拉开距离点爆它们！",
			"tone": "warning",
		})
		fx_queue.append({"type": "sfx", "sound": "explosion"})


func _activate_map_super_device(z: Dictionary, activator: Dictionary) -> void:
	var gimmick: String = str(GameCatalog.MAPS[map_id]["gimmick"])
	fx_queue.append({"type": "sfx", "sound": "evolve"})
	if _uses_tactical_curve():
		_activate_tactical_device(z, activator, gimmick)
		return

	match gimmick:
		"orbital_laser":
			z["timer"] = 5.5
			z["tick_timer"] = 0.05
			fx_queue.append({"type": "banner", "text": "🛸 轨道激光塔启动（持续 5.5s）！", "subtext": "围绕激光塔走位将包围圈引入死光路径！", "tone": "evolve"})
		"bounty_airstrike":
			_airstrike_burst_left = 10
			_airstrike_burst_timer = 0.05
			_spawn_enemy_around_players("loot_beetle", 14.0)
			fx_queue.append({"type": "banner", "text": "💣 厄运小姐火炮支援 + 黄金甲虫出没！", "subtext": "", "tone": "evolve"})
		"thermal_reactor":
			reactor_buff_timer = 10.0
			fx_queue.append({"type": "banner", "text": "⚛️ 反应堆超频（10秒 +45 急速 & +24% 范围）！", "subtext": "", "tone": "evolve"})


func _activate_tactical_device(z: Dictionary, activator: Dictionary, gimmick: String) -> void:
	var at := Vector2(float(z["x"]), float(z["z"]))
	var pid: String = str(activator["id"])
	activator["map_device_uses"] = int(activator["map_device_uses"]) + 1
	if bool(z.get("opening_device", false)) and elapsed_time < OPENING_TACTIC_WINDOW:
		activator["opening_device_uses"] = int(activator["opening_device_uses"]) + 1
	z["activator_id"] = pid
	match gimmick:
		"orbital_laser":
			var nearest: Dictionary = _find_nearest_enemy(at.x, at.y, 24.0, false)
			if not nearest.is_empty():
				z["angle"] = atan2(float(nearest["z"]) - at.y, float(nearest["x"]) - at.x)
			z["timer"] = 5.5
			z["tick_timer"] = 0.0
			fx_queue.append({"type": "banner", "facility": true, "text": "扫射塔 · 持续 5.5 秒", "subtext": "别站在塔下，沿货柜绕半圈，把追兵送进光束。", "tone": "evolve"})
		"bounty_airstrike":
			_airstrike_origin = at
			_airstrike_owner_id = pid
			_airstrike_burst_left = 6
			_airstrike_burst_timer = 0.24
			fx_queue.append({"type": "ring_pulse", "x": at.x, "z": at.y, "radius": 11.5, "color": Color("#ff8db7"), "duration": 2.3})
			fx_queue.append({"type": "banner", "facility": true, "text": "赏金空袭 · 炸掉聚拢的怪群", "subtext": "炮火锁定粉圈附近的怪群，对你无伤害。", "tone": "evolve"})
			# Keep the early activation a clean escape tool; later use can still spawn a bounty.
			if elapsed_time >= OPENING_TACTIC_WINDOW:
				_spawn_enemy_around_players("loot_beetle", 14.0)
		"thermal_reactor":
			var radius: float = 10.5
			reactor_buff_timer = maxf(reactor_buff_timer, 10.0)
			fx_queue.append({"type": "ring_pulse", "x": at.x, "z": at.y, "radius": radius, "color": Color("#78fae6"), "duration": 0.6})
			fx_queue.append({"type": "sfx", "sound": "freeze"})
			for ei in range(enemies.size() - 1, -1, -1):
				if ei >= enemies.size():
					continue
				var enemy: Dictionary = enemies[ei]
				if hypot_xz(float(enemy["x"]) - at.x, float(enemy["z"]) - at.y) <= radius + float(enemy["radius"]):
					enemy["freeze_timer"] = maxf(float(enemy["freeze_timer"]), 2.6)
					_damage_with_facility(enemy, 210.0, activator)
			fx_queue.append({"type": "banner", "facility": true, "text": "反应堆 · 先冻结，再超频", "subtext": "近处的追兵被冻结 2.6 秒；趁 10 秒强化清路。", "tone": "evolve"})


func _bombard_tactical_area() -> void:
	if boss_arena_active:
		return
	var owner: Dictionary = get_player(_airstrike_owner_id)
	var nearest: Dictionary = _find_nearest_enemy(_airstrike_origin.x, _airstrike_origin.y, 11.5, false)
	var impact: Vector2 = _airstrike_origin
	if not nearest.is_empty():
		impact = Vector2(float(nearest["x"]), float(nearest["z"]))
	fx_queue.append({"type": "ring_pulse", "x": impact.x, "z": impact.y, "radius": 4.5, "color": Color("#ff4fd8"), "duration": 0.34})
	fx_queue.append({"type": "sfx", "sound": "explosion"})
	for ei in range(enemies.size() - 1, -1, -1):
		if ei >= enemies.size():
			continue
		var enemy: Dictionary = enemies[ei]
		var pos := Vector2(float(enemy["x"]), float(enemy["z"]))
		if pos.distance_to(_airstrike_origin) <= 11.5 + float(enemy["radius"]) and pos.distance_to(impact) <= 4.5 + float(enemy["radius"]):
			_damage_with_facility(enemy, 425.0, owner)


func _damage_with_facility(enemy: Dictionary, power: float, owner: Dictionary) -> void:
	if float(enemy["hp"]) <= 0.0:
		return
	_damage_enemy(enemy, power * float(owner["stats"]["damage_mul"]), owner, {}, true)
	if float(enemy["hp"]) > 0.0:
		return
	owner["map_device_kills"] = int(owner["map_device_kills"]) + 1
	# Good positioning should pay now, not force you back through the next wave.
	var pos := Vector2(float(enemy["x"]), float(enemy["z"]))
	if hypot_xz(float(owner["x"]) - pos.x, float(owner["z"]) - pos.y) <= 12.0:
		for i in range(pickups.size() - 1, maxi(-1, pickups.size() - 7), -1):
			var pickup: Dictionary = pickups[i]
			if str(pickup["kind"]).begins_with("exp_") and hypot_xz(float(pickup["x"]) - pos.x, float(pickup["z"]) - pos.y) <= 1.05:
				pickup["magnet_player_id"] = str(owner["id"])


func _update_enemies(dt: float) -> void:
	var tethered: Dictionary = _update_enemy_tethers(dt)
	for i in range(enemies.size() - 1, -1, -1):
		if i >= enemies.size():
			continue
		var e: Dictionary = enemies[i]
		var ekind: String = str(e["kind"])
		e["hurt_flash"] = maxf(0.0, float(e["hurt_flash"]) - dt * 5.5)
		e["vulnerable_timer"] = maxf(0.0, float(e.get("vulnerable_timer", 0.0)) - dt)

		if ekind == "boss_pillar":
			continue
		if ekind == "syndicate_enforcer":
			e["enforcer_shield_timer"] = maxf(0.0, float(e.get("enforcer_shield_timer", 0.0)) - dt)
		if ekind == "coin_snatcher" and int(e.get("stolen_credits", 0)) > 0:
			e["escape_timer"] = float(e["escape_timer"]) - dt
			if float(e["escape_timer"]) <= 0.0:
				enemies.remove_at(i)
				continue

		var ey: float = float(e.get("y", 0.0))
		var evy: float = float(e.get("vy", 0.0))
		if ey > 0.0 or evy != 0.0:
			ey += evy * dt
			evy -= 24.0 * dt
			if ey <= 0.0:
				ey = 0.0
				evy = 0.0
			e["y"] = ey
			e["vy"] = evy

		# Never let CC silently delay a charge beyond its ground warning. A stunned
		# charger cancels instead of resuming a surprise dash when the warning is gone.
		var controlled: bool = float(e["freeze_timer"]) > 0.0 or float(e["stun_timer"]) > 0.0 or (ey > 0.2 and ekind != "abyss_hopper")
		if controlled:
			e["freeze_timer"] = maxf(0.0, float(e["freeze_timer"]) - dt)
			e["stun_timer"] = maxf(0.0, float(e["stun_timer"]) - dt)
			# Endurance boss control slows its pursuit and suppresses contact hits;
			# it cannot indefinitely postpone a mandatory phase or its own warning.
			if not (bool(e["is_boss"]) and _uses_extended_boss_phases()):
				if str(e["boss_state"]) in ["telegraph_charge", "charging", "dozer_windup", "dozer_charge"]:
					e["boss_state"] = "chase"
					e["boss_state_timer"] = 1.0
				continue

		var target: Dictionary = _find_nearest_alive_player(float(e["x"]), float(e["z"]))
		if target.is_empty():
			continue

		var dx: float = float(target["x"]) - float(e["x"])
		var dz: float = float(target["z"]) - float(e["z"])
		var dist: float = maxf(0.01, hypot_xz(dx, dz))

		if not boss_arena_active and not bool(e["is_boss"]) and not bool(e["is_elite"]) and dist > 32.0 and int(e.get("stolen_credits", 0)) == 0 and not bool(e.get("sector_garrison", false)):
			var a_reloc: float = rng.randf() * TAU
			var pos: Vector2 = _safe_spawn_point(Vector2(float(target["x"]), float(target["z"])) + Vector2.from_angle(a_reloc) * 17.5, float(e["radius"]))
			e["x"] = pos.x
			e["z"] = pos.y
			continue

		var slow_mul: float = 1.25 if tethered.has(e["id"]) else 1.0
		if controlled:
			slow_mul *= 0.42
		if int(target["traits"].get("blood_brawler", 0)) >= 4 and dist <= 4.5:
			slow_mul *= 0.80

		if bool(e["is_boss"]):
			if tutorial_director != null and bool(e.get("tutorial_boss", false)):
				_move_sector_enemy(e, Vector2(dx, dz) / dist * 1.2, dt)
			else:
				_update_boss_ai(e, target, dt, slow_mul)
		elif ekind in ["gate_loader_mech", "syndicate_enforcer", "mutant_matriarch"]:
			_update_sector_elite(e, Vector2(dx, dz) / dist, dist, dt, slow_mul)
		elif bool(e["is_elite"]):
			e["attack_timer"] = float(e["attack_timer"]) - dt
			if str(e["boss_state"]) == "charging":
				e["boss_state_timer"] = float(e["boss_state_timer"]) - dt
				e["x"] = float(e["x"]) + float(e["boss_target_x"]) * 22.0 * dt
				e["z"] = float(e["z"]) + float(e["boss_target_z"]) * 22.0 * dt
				if float(e["boss_state_timer"]) <= 0.0:
					e["boss_state"] = "chase"
			elif str(e["boss_state"]) == "telegraph_charge":
				e["boss_state_timer"] = float(e["boss_state_timer"]) - dt
				if float(e["boss_state_timer"]) <= 0.0:
					e["boss_state"] = "charging"
					e["boss_state_timer"] = 0.48
			else:
				var spd_el: float = float(e["speed"]) * slow_mul
				e["vx"] = (dx / dist) * spd_el
				e["vz"] = (dz / dist) * spd_el
				e["x"] = float(e["x"]) + float(e["vx"]) * dt
				e["z"] = float(e["z"]) + float(e["vz"]) * dt
				if float(e["attack_timer"]) <= 0.0 and dist < 12.5:
					e["attack_timer"] = 5.2
					var ca: float = atan2(dz, dx)
					e["boss_target_x"] = cos(ca)
					e["boss_target_z"] = sin(ca)
					e["boss_state"] = "telegraph_charge"
					e["boss_state_timer"] = 0.72
					zones.append({
						"id": _alloc_id(), "kind": "boss_line", "owner_id": "",
						"x": float(e["x"]) + cos(ca) * 5.2, "z": float(e["z"]) + sin(ca) * 5.2,
						"radius": 0.0, "angle": ca, "arc": 0.0, "length": 10.5, "width": 2.4,
						"timer": 0.72, "duration": 0.72, "tick_timer": 0.0, "progress": 0.0,
						"damage": 0.0, "evolved": false, "color": Color("#ff2a55"),
					})
		elif ekind in ["cargo_bulldozer", "mortar_crab", "neon_stalker", "coin_snatcher", "bio_tether"]:
			_update_exclusive_mob(e, target, Vector2(dx, dz) / dist, dist, dt, slow_mul)
		elif ekind == "abyss_hopper":
			# Predictive Leap-Diver: predicts player's position 0.75s ahead to cut off straight-line runners!
			e["attack_timer"] = float(e["attack_timer"]) - dt
			if str(e["boss_state"]) == "leaping":
				e["boss_state_timer"] = float(e["boss_state_timer"]) - dt
				e["x"] = float(e["x"]) + float(e["vx"]) * dt
				e["z"] = float(e["z"]) + float(e["vz"]) * dt
				if float(e["boss_state_timer"]) <= 0.0:
					e["boss_state"] = "chase"
			elif float(e["attack_timer"]) <= 0.0 and dist < 11.5:
				e["attack_timer"] = 3.4
				var pred_x: float = clampf(float(target["x"]) + float(target["vx"]) * 0.72, -WORLD_HALF_SIZE + 2.0, WORLD_HALF_SIZE - 2.0)
				var pred_z: float = clampf(float(target["z"]) + float(target["vz"]) * 0.72, -WORLD_HALF_SIZE + 2.0, WORLD_HALF_SIZE - 2.0)
				e["boss_state"] = "leaping"
				e["boss_state_timer"] = 0.72
				e["vx"] = (pred_x - float(e["x"])) / 0.72
				e["vz"] = (pred_z - float(e["z"])) / 0.72
				e["vy"] = 9.0
				zones.append({
					"id": _alloc_id(), "kind": "hopper_leap", "owner_id": "",
					"x": pred_x, "z": pred_z, "radius": 2.2,
					"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
					"timer": 0.72, "duration": 0.72, "tick_timer": 0.0, "progress": 0.0,
					"damage": float(e["contact_damage"]) * 1.15, "evolved": false, "color": _map_enemy_accent(ekind, Color("#00f5d4")),
				})
			else:
				var spd_h: float = float(e["speed"]) * slow_mul
				e["vx"] = (dx / dist) * spd_h
				e["vz"] = (dz / dist) * spd_h
				e["x"] = float(e["x"]) + float(e["vx"]) * dt
				e["z"] = float(e["z"]) + float(e["vz"]) * dt
		elif ekind == "loot_beetle":
			var flee_a: float = atan2(-dz, -dx) + sin(elapsed_time * 3.0 + float(e["id"])) * 0.9
			var spd: float = float(e["speed"]) * slow_mul
			e["vx"] = cos(flee_a) * spd
			e["vz"] = sin(flee_a) * spd
			e["x"] = float(e["x"]) + float(e["vx"]) * dt
			e["z"] = float(e["z"]) + float(e["vz"]) * dt
		else:
			var spd: float = float(e["speed"]) * slow_mul
			if ekind == "spitter" and dist < 11.0:
				if dist < 5.5:
					e["vx"] = (-dx / dist) * spd * 0.6
					e["vz"] = (-dz / dist) * spd * 0.6
				else:
					e["vx"] = 0.0
					e["vz"] = 0.0
				e["attack_timer"] = float(e["attack_timer"]) - dt
				if float(e["attack_timer"]) <= 0.0:
					e["attack_timer"] = 2.0
					projectiles.append({
						"id": _alloc_id(), "owner_id": "enemy", "weapon_id": "", "style": "enemy_orb",
						"x": float(e["x"]), "y": 0.75, "z": float(e["z"]),
						"vx": (dx / dist) * 12.2, "vz": (dz / dist) * 12.2,
						"radius": 0.36, "damage": float(e["contact_damage"]),
						"is_crit": false, "pierce": 1, "hit_ids": {},
						"ttl": 2.2, "max_ttl": 2.2, "evolved": false, "level": 1, "color": _map_enemy_accent(ekind, Color("#ff3b6b")),
						"return_to_owner": false, "returning": false, "explode_radius": 0.0, "leaves_feather": false,
					})
			else:
				e["vx"] = (dx / dist) * spd
				e["vz"] = (dz / dist) * spd

			e["x"] = float(e["x"]) + float(e["vx"]) * dt
			e["z"] = float(e["z"]) + float(e["vz"]) * dt

		var upper: int = mini(enemies.size(), i + 8)
		for j in range(i + 1, upper):
			var other: Dictionary = enemies[j]
			if str(other["kind"]) == "boss_pillar":
				continue
			var sx: float = float(e["x"]) - float(other["x"])
			var sz: float = float(e["z"]) - float(other["z"])
			var min_d: float = float(e["radius"]) + float(other["radius"])
			var d_sq: float = sx * sx + sz * sz
			if d_sq > 0.0001 and d_sq < min_d * min_d:
				var d: float = sqrt(d_sq)
				var overlap: float = (min_d - d) * 0.35
				var nx: float = sx / d
				var nz: float = sz / d
				if not bool(e["is_boss"]):
					e["x"] = float(e["x"]) + nx * overlap
					e["z"] = float(e["z"]) + nz * overlap
				if not bool(other["is_boss"]):
					other["x"] = float(other["x"]) - nx * overlap
					other["z"] = float(other["z"]) - nz * overlap

		_resolve_obstacle_collision(e)
		if boss_arena_active and bool(e["is_boss"]):
			var bd: float = hypot_xz(float(e["x"]) - boss_arena_x, float(e["z"]) - boss_arena_z)
			if bd > boss_arena_radius - 2.2:
				e["x"] = boss_arena_x + ((float(e["x"]) - boss_arena_x) / bd) * (boss_arena_radius - 2.2)
				e["z"] = boss_arena_z + ((float(e["z"]) - boss_arena_z) / bd) * (boss_arena_radius - 2.2)

		# Marked windups are safe until impact. This matters for melee heroes in the center.
		var winding_up: bool = str(e["boss_state"]) in ["blink_windup", "elite_windup", "telegraph_charge", "telegraph_clock_slam", "telegraph_sword_wall", "pillar_channel"]
		if float(e["contact_damage"]) > 0.0 and ey < 0.85 and int(e.get("stolen_credits", 0)) == 0 and not winding_up and not controlled:
			for p in players:
				if bool(p["dead"]) or float(p["invuln_timer"]) > 0.0 or float(p["y"]) > 0.90:
					continue
				if hypot_xz(float(p["x"]) - float(e["x"]), float(p["z"]) - float(e["z"])) <= float(p["radius"]) + float(e["radius"]) * 0.88:
					var glancing: bool = bool(e["is_elite"]) and str(e["boss_state"]) != "charging"
					_damage_player(p, float(e["contact_damage"]) * (0.62 if glancing else 1.0))
					# A reactive ice nova can remove this enemy and earlier array elements.
					if float(e["hp"]) <= 0.0:
						break
					if ekind == "cargo_bulldozer" and str(e["boss_state"]) == "dozer_charge":
						p["x"] = float(p["x"]) + float(e["boss_target_x"]) * 1.4
						p["z"] = float(p["z"]) + float(e["boss_target_z"]) * 1.4
						_resolve_obstacle_collision(p)
					if ekind == "baneling":
						fx_queue.append({"type": "ring_pulse", "x": float(e["x"]), "z": float(e["z"]), "radius": 3.4, "color": _map_enemy_accent(ekind, Color("#80ff72")), "duration": 0.3})
						fx_queue.append({"type": "sfx", "sound": "explosion"})
						enemies.erase(e)
						break


func _update_boss_ai(boss: Dictionary, target: Dictionary, dt: float, speed_mul: float) -> void:
	boss["frost_slow"] = maxf(0.0, float(boss.get("frost_slow", 0.0)) - dt)
	# Commit to one pattern at a time. Pillars get a dedicated interrupt window;
	# overlapping a mandatory sprint with an arena-wide wall is not a fair dodge.
	if pillar_channel_timer > 0.0:
		boss["boss_state"] = "pillar_channel"
		boss["vx"] = 0.0
		boss["vz"] = 0.0
		return
	if str(boss["boss_state"]) == "pillar_channel":
		boss["boss_state"] = "chase"
		boss["boss_state_timer"] = 1.25
	var hp: float = float(boss["hp"])
	var max_hp: float = float(boss["max_hp"])
	var ready: bool = str(boss["boss_state"]) == "chase"
	var pillars_seen: bool = _p1_pillars_spawned or not _uses_extended_boss_phases()
	if ready and int(boss["boss_phase"]) == 1 and hp <= max_hp * BOSS_PHASE_TWO_HP_RATIO and pillars_seen:
		boss["boss_phase"] = 2
		boss["speed"] = float(boss["speed"]) * 1.18
		boss["boss_state"] = "telegraph_sword_wall"
		boss["boss_state_timer"] = SWORD_WALL_WARNING + 0.2
		_p2_pillar_cooldown = 8.0
		fx_queue.append({
			"type": "banner",
			"text": "墨潮巨灵 · 第二阶段",
			"subtext": "沿绿圈穿过空隙，避开粉红色浪墙。",
			"tone": "boss",
		})
		fx_queue.append({"type": "screen_shake", "intensity": 0.45, "duration": 0.32})
	elif ready and not _p1_pillars_spawned and int(boss["boss_phase"]) == 1 and hp <= max_hp * BOSS_PILLAR_HP_RATIO:
		_p1_pillars_spawned = true
		boss["boss_state"] = "pillar_channel"
		_spawn_boss_pillars(2)
		return

	var phase2: bool = int(boss["boss_phase"]) == 2
	if phase2:
		_p2_pillar_cooldown -= dt
		if ready and _p2_pillar_cooldown <= 0.0:
			_p2_pillar_cooldown = 24.0
			boss["boss_state"] = "pillar_channel"
			_spawn_boss_pillars(2)
			return

	var prev_t: float = float(boss["boss_state_timer"])
	boss["boss_state_timer"] = prev_t - dt
	var cur_t: float = float(boss["boss_state_timer"])
	var dx: float = float(target["x"]) - float(boss["x"])
	var dz: float = float(target["z"]) - float(boss["z"])
	var dist: float = maxf(0.01, hypot_xz(dx, dz))

	match str(boss["boss_state"]):
		"chase":
			var spd: float = float(boss["speed"]) * speed_mul * (0.65 if float(boss.get("frost_slow", 0.0)) > 0.0 else 1.0)
			boss["vx"] = (dx / dist) * spd
			boss["vz"] = (dz / dist) * spd
			boss["x"] = float(boss["x"]) + float(boss["vx"]) * dt
			boss["z"] = float(boss["z"]) + float(boss["vz"]) * dt

			if cur_t <= 0.0:
				var roll: float = rng.randf()
				var angle: float = atan2(dz, dx)
				if phase2 and roll < 0.36:
					boss["boss_state"] = "telegraph_sword_wall"
					boss["boss_state_timer"] = SWORD_WALL_WARNING + 0.2
				elif roll < 0.68:
					# Authentic Q3 6-Way Clock-Face Cascading Shockwaves (2,4,6,8,10,12 o'clock)!
					var tele: float = 0.95 if phase2 else 1.12
					boss["boss_state"] = "telegraph_clock_slam"
					boss["boss_state_timer"] = tele + 0.22
					zones.append({
						"id": _alloc_id(), "kind": "boss_circle", "owner_id": "",
						"x": float(boss["x"]), "z": float(boss["z"]), "radius": 4.2,
						"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
						"timer": tele, "duration": tele, "tick_timer": 0.0, "progress": 0.0,
						"damage": float(boss["contact_damage"]) * 1.45, "evolved": false, "color": Color("#ff2a55"),
					})
					for k in range(6):
						var ca: float = angle + (float(k) / 6.0) * TAU
						var ray_len: float = 18.0
						zones.append({
							"id": _alloc_id(), "kind": "boss_line", "owner_id": "",
							"x": float(boss["x"]) + cos(ca) * (ray_len * 0.5 + 2.0),
							"z": float(boss["z"]) + sin(ca) * (ray_len * 0.5 + 2.0),
							"radius": 0.0, "angle": ca, "arc": 0.0, "length": ray_len, "width": 2.3,
							"timer": tele, "duration": tele, "tick_timer": 0.0, "progress": 0.0,
							"damage": float(boss["contact_damage"]) * 1.30, "evolved": false, "color": Color("#ff2a55"),
						})
				else:
					var charge_len: float = 18.5
					boss["boss_target_x"] = cos(angle)
					boss["boss_target_z"] = sin(angle)
					boss["boss_state"] = "telegraph_charge"
					boss["boss_state_timer"] = 0.85
					zones.append({
						"id": _alloc_id(), "kind": "boss_line", "owner_id": "",
						"x": float(boss["x"]) + cos(angle) * charge_len * 0.5,
						"z": float(boss["z"]) + sin(angle) * charge_len * 0.5,
						"radius": 0.0, "angle": angle, "arc": 0.0, "length": charge_len, "width": 3.8,
						"timer": 0.85, "duration": 0.85, "tick_timer": 0.0, "progress": 0.0,
						"damage": 0.0, "evolved": false, "color": Color("#ff2a55"),
					})

		"telegraph_clock_slam":
			if cur_t <= 0.0:
				boss["boss_state"] = "chase"
				boss["boss_state_timer"] = 1.45 if phase2 else 2.0

		"telegraph_charge":
			if cur_t <= 0.0:
				boss["boss_state"] = "charging"
				boss["boss_state_timer"] = 0.55
				fx_queue.append({"type": "sfx", "sound": "explosion"})

		"charging":
			boss["x"] = float(boss["x"]) + float(boss["boss_target_x"]) * 33.0 * dt
			boss["z"] = float(boss["z"]) + float(boss["boss_target_z"]) * 33.0 * dt
			if cur_t <= 0.0:
				boss["boss_state"] = "chase"
				boss["boss_state_timer"] = 1.35 if phase2 else 1.85

		"telegraph_sword_wall":
			if prev_t > SWORD_WALL_WARNING and cur_t <= SWORD_WALL_WARNING:
				var sweep_horiz: bool = rng.randf() < 0.5
				var sweep_a: float = (0.0 if rng.randf() < 0.5 else PI) if sweep_horiz else (PI * 0.5 if rng.randf() < 0.5 else -PI * 0.5)
				var safe_sign: float = 1.0 if rng.randf() < 0.5 else -1.0
				var perp_x: float = -sin(sweep_a)
				var perp_z: float = cos(sweep_a)
				# The wide safe side and an interior gap are both reachable at base walking speed.
				# Pick the gap from the shared battle RNG, not the rendering frame rate.
				var gap: int = rng.randi_range(1, 3)
				for k in range(6):
					var off_m: float = (-16.0 + float(k) * 4.2) * safe_sign
					if k == gap:
						fx_queue.append({
							"type": "ring_pulse", "x": boss_arena_x + perp_x * off_m,
							"z": boss_arena_z + perp_z * off_m, "radius": 2.4,
							"color": Color("#77f6cc"), "duration": SWORD_WALL_WARNING,
						})
						continue
					zones.append({
						"id": _alloc_id(),
						"kind": "sword_wall_lane",
						"owner_id": "",
						"x": boss_arena_x + perp_x * off_m,
						"z": boss_arena_z + perp_z * off_m,
						"radius": 0.0, "angle": sweep_a, "arc": 0.0,
						"length": 38.0, "width": 3.1,
						"timer": SWORD_WALL_WARNING, "duration": SWORD_WALL_WARNING, "tick_timer": 0.0,
						"progress": 0.0,
						"damage": float(boss["contact_damage"]) * 1.55,
						"evolved": true, "color": Color("#ff2a55"),
					})
			if cur_t <= 0.0:
				boss["boss_state"] = "chase"
				boss["boss_state_timer"] = 1.65


func _damage_player(p: Dictionary, raw_dmg: float, bypass_armor: bool = false) -> void:
	if outcome != "playing" or bool(p["dead"]) or float(p["invuln_timer"]) > 0.0:
		return

	# One geometric pattern = one hit. Crossing lines, clustered leaps and sword lanes must
	# never empty an entire health bar in a single step, even if an ice guard absorbs it.
	p["invuln_timer"] = 0.54 if difficulty_id == "story" else 0.42
	if bool(p["ice_armor_ready"]) and not bypass_armor:
		p["ice_armor_ready"] = false
		var slot: Dictionary = _find_weapon_slot(p, "iceblast_armor")
		var dmg: float = _weapon_damage(p, slot) if not slot.is_empty() else 120.0
		_trigger_ice_nova(p, slot, dmg, 4.6 * float(p["stats"]["area_mul"]), 2.0 * float(p["stats"]["duration_mul"]))
		if int(p["traits"].get("aegis_tank", 0)) >= 4:
			_grant_shield(p, float(p["stats"]["max_hp"]) * 0.22, 2.5)
		fx_queue.append({
			"type": "damage_text",
			"x": float(p["x"]), "y": 1.7, "z": float(p["z"]),
			"amount": 0, "is_crit": false, "is_heal": false, "is_hurt": false, "label": "寒冰格挡!",
		})
		return

	# Yasuo Innate Flow Wind Shield triggers automatically if Flow >= 80!
	if str(p["champion_id"]) == "yasuo" and float(p["flow"]) >= 80.0 and not bypass_armor:
		p["flow"] = maxf(0.0, float(p["flow"]) - 65.0)
		_grant_shield(p, float(p["stats"]["max_hp"]) * 0.18, 2.5)

	var mitigation: float = 1.0 if bypass_armor else (100.0 / (100.0 + maxf(0.0, float(p["stats"]["armor"]))))
	var coop_grace: float = 0.60 if (is_coop and float(p.get("modal_grace_timer", 0.0)) > 0.0) else 1.0
	var incoming: float = raw_dmg * mitigation * float(p["stats"]["damage_taken_mul"]) * coop_grace
	if not bypass_armor and not tutorial_mode:
		incoming *= 0.72
		if not boss_spawned:
			var opening_mitigation: float = 0.81 if _uses_tactical_curve() else 0.52
			incoming *= lerpf(opening_mitigation, 1.0, smoothstep(4.0, 50.0, elapsed_time))
	var remaining: float = maxf(10.0, roundf(incoming))

	if float(p["shield"]) > 0.0:
		var absorbed: float = minf(float(p["shield"]), remaining)
		p["shield"] = float(p["shield"]) - absorbed
		remaining -= absorbed

	if remaining > 0.0:
		p["hp"] = float(p["hp"]) - remaining
		p["hurt_flash"] = 1.0
		# A hit briefly tightens the chain window; a fast counterkill saves the streak.
		p["combo_timer"] = minf(float(p["combo_timer"]), 0.32)
		fx_queue.append({
			"type": "damage_text",
			"x": float(p["x"]), "y": 1.5, "z": float(p["z"]),
			"amount": roundi(remaining), "is_crit": false, "is_heal": false, "is_hurt": true, "label": "",
		})

	if tutorial_mode:
		p["hp"] = maxf(float(p["hp"]), float(p["stats"]["max_hp"]) * 0.15)
	if float(p["hp"]) <= 0.0:
		_mark_player_downed(p)


func _mark_player_downed(p: Dictionary) -> void:
	if bool(p["dead"]):
		return
	p["hp"] = 0.0
	p["dead"] = true
	p["combo_count"] = 0
	p["combo_timer"] = 0.0
	p["e_buffer"] = 0.0
	p["r_buffer"] = 0.0
	p["revive_progress"] = 0.0
	p["frenzy_timer"] = 0.0
	if players.size() > 1:
		var any_alive_ally: bool = false
		for ally in players:
			if not bool(ally["dead"]):
				any_alive_ally = true
				break
		if any_alive_ally:
			fx_queue.append({
				"type": "banner",
				"text": "🆘 队友【%s】重伤倒地！" % str(p["name"]),
				"subtext": "快踩入其脚下 3.2m 绿色救援光圈读条 3 秒将其拉起！",
				"tone": "warning",
			})
			fx_queue.append({"type": "sfx", "sound": "boss_spawn"})


func _grant_shield(p: Dictionary, amount: float, base_dur: float = 2.5) -> void:
	p["shield"] = minf(float(p["max_shield"]), float(p["shield"]) + amount)
	p["shield_timer"] = maxf(float(p["shield_timer"]), base_dur * float(p["stats"]["duration_mul"]))


func _damage_enemy(
	e: Dictionary,
	raw_amount: float,
	attacker: Dictionary,
	wslot: Dictionary,
	is_crit: bool,
	from_chain: bool = false,
	ignore_half_armor: bool = false
) -> void:
	if float(e["hp"]) <= 0.0:
		return

	var endurance_boss: bool = bool(e["is_boss"]) and _uses_extended_boss_phases()
	if endurance_boss and pillar_channel_timer > 0.0:
		return

	var ekind: String = str(e["kind"])
	var armor: float = float(e["armor"]) + (60.0 if float(e.get("enforcer_shield_timer", 0.0)) > 0.0 else 0.0)
	var eff_armor: float = armor * (1.0 - float(attacker["stats"]["armor_pen"]))
	if ignore_half_armor:
		eff_armor *= 0.5

	var bonus_mult: float = 1.0
	if sanctum_cleared and boss_arena_active:
		if map_id == "outskirts":
			bonus_mult += minf(0.32, floorf(float(attacker["credits"]) / 50.0) * 0.04)
		elif map_id == "lab" and ekind == "boss_pillar":
			bonus_mult += 0.35
	if has_perk(attacker, "perk_armor_shredder") and (ekind == "shellback" or bool(e["is_elite"]) or ekind == "boss_pillar"):
		bonus_mult += 0.20
	if float(e.get("vulnerable_timer", 0.0)) > 0.0:
		bonus_mult += 0.18
	if float(attacker["stats"]["cc_damage_bonus"]) > 0.0:
		if float(e["freeze_timer"]) > 0.0 or float(e["stun_timer"]) > 0.0 or float(e.get("y", 0.0)) > 0.15:
			bonus_mult += float(attacker["stats"]["cc_damage_bonus"])

	var mitigation: float = 100.0 / (100.0 + maxf(0.0, eff_armor))
	if ekind == "cargo_bulldozer" and not ignore_half_armor and float(e["stun_timer"]) <= 0.0 and float(e["freeze_timer"]) <= 0.0:
		var facing := Vector2(float(e["vx"]), float(e["vz"])).normalized()
		var towards := Vector2(float(attacker["x"]) - float(e["x"]), float(attacker["z"]) - float(e["z"])).normalized()
		if facing.dot(towards) >= cos(deg_to_rad(55.0)):
			mitigation *= 0.5
	var final_dmg: int = maxi(1, roundi(raw_amount * bonus_mult * mitigation))
	if tutorial_director != null and bool(e.get("tutorial_boss", false)):
		final_dmg = mini(final_dmg, maxi(0, floori(float(e["hp"]) - tutorial_director.boss_damage_floor(e))))
		if final_dmg == 0:
			return
	if endurance_boss and int(e["boss_phase"]) == 1:
		# Do not let one big hit skip the first pillars or the phase-two transition.
		var threshold: float = BOSS_PHASE_TWO_HP_RATIO if _p1_pillars_spawned else BOSS_PILLAR_HP_RATIO
		var floor_hp: float = float(e["max_hp"]) * threshold
		var until_phase: float = float(e["hp"]) - floor_hp
		if until_phase <= 0.0:
			return
		final_dmg = mini(final_dmg, ceili(until_phase))
		e["hp"] = maxf(floor_hp, float(e["hp"]) - float(final_dmg))
	else:
		e["hp"] = float(e["hp"]) - float(final_dmg)
	e["hurt_flash"] = 1.0

	if is_crit and int(attacker["traits"].get("pierce_crit", 0)) >= 4:
		e["vulnerable_timer"] = 4.0

	if not bool(e["is_boss"]) and ekind != "shellback" and ekind != "boss_pillar":
		var kdx: float = float(e["x"]) - float(attacker["x"])
		var kdz: float = float(e["z"]) - float(attacker["z"])
		var kd: float = maxf(0.1, hypot_xz(kdx, kdz))
		var push_amt: float = 0.14 if bool(e["is_elite"]) else 0.38
		e["x"] = float(e["x"]) + (kdx / kd) * push_amt
		e["z"] = float(e["z"]) + (kdz / kd) * push_amt

	if not wslot.is_empty():
		wslot["total_damage"] = int(wslot["total_damage"]) + final_dmg

	var vamp: float = float(attacker["stats"]["omnivamp"])
	if vamp > 0.0 and not bool(attacker["dead"]) and ekind != "boss_pillar":
		var heal_v: float = float(final_dmg) * vamp
		var new_hp: float = float(attacker["hp"]) + heal_v
		var max_hp: float = float(attacker["stats"]["max_hp"])
		if new_hp > max_hp and (attacker["augments"] as Array).has("vampiric_claws"):
			_grant_shield(attacker, (new_hp - max_hp) * 0.4, 2.5)
		attacker["hp"] = minf(max_hp, new_hp)

	if not from_chain and int(attacker["traits"].get("hyper_plasma", 0)) >= 4 and rng.randf() < 0.22:
		var splash_t: Dictionary = _find_nearest_enemy(float(e["x"]), float(e["z"]), 6.5, false, int(e["id"]))
		if not splash_t.is_empty() and splash_t["id"] != e["id"]:
			fx_queue.append({
				"type": "chain_lightning",
				"points": [Vector3(float(e["x"]), 0.9, float(e["z"])), Vector3(float(splash_t["x"]), 0.9, float(splash_t["z"]))],
				"color": Color("#ff4fd8"),
			})
			_damage_enemy(splash_t, raw_amount * 0.50, attacker, wslot, false, true)

	fx_queue.append({
		"type": "damage_text",
		"x": float(e["x"]) + rng.randf_range(-0.35, 0.35),
		"y": (2.8 if bool(e["is_boss"]) else 1.45) + float(e.get("y", 0.0)),
		"z": float(e["z"]),
		"amount": final_dmg,
		"is_crit": is_crit,
		"is_heal": false,
		"is_hurt": false,
		"label": "",
	})
	fx_queue.append({"type": "sfx", "sound": "crit" if is_crit else "hit"})

	if float(e["hp"]) <= 0.0:
		_handle_enemy_death(e, attacker, from_chain)


func _record_combo(player: Dictionary) -> void:
	if tutorial_mode or bool(player["dead"]):
		return
	var streak: int = int(player["combo_count"]) + 1
	player["combo_count"] = streak
	player["combo_timer"] = COMBO_WINDOW
	player["best_combo"] = maxi(streak, int(player["best_combo"]))
	var resonance: int = int(player.get("arsenal_resonance", 0))
	if resonance >= 3:
		# Build sustain is fuelled by kills, not time. It falls away quickly when
		# the horde is gone, so cannot trivialize the isolated final boss.
		var shield_part: float = minf(0.042, float(resonance) * 0.012)
		_grant_shield(player, float(player["stats"]["max_hp"]) * shield_part, 1.35)
	if streak % 10 != 0:
		return

	# A tempo reward, not permanent stat inflation: feed the next cast and every third
	# milestone cash out a small heal. Never skip the second-cast lockout of a frenzy.
	if float(player["frenzy_timer"]) <= 0.0:
		player["skill_e_cd"] = maxf(0.0, float(player["skill_e_cd"]) - 0.45)
	player["skill_r_cd"] = maxf(0.0, float(player["skill_r_cd"]) - 1.0)
	var big: bool = streak % 30 == 0
	var hp_max: float = float(player["stats"]["max_hp"])
	if big:
		player["hp"] = minf(hp_max, float(player["hp"]) + 0.09 * hp_max)
	var px: float = float(player["x"])
	var pz: float = float(player["z"])
	var color: Color = Color("#77f6cc") if big else Color("#ffda72")
	var pid: String = str(player["id"])
	# Ranged kills should not strand the entire upgrade curve just off-screen.
	# Only attract free XP, never steal a co-op pickup or consume a saved access card.
	for pk in pickups:
		if str(pk["magnet_player_id"]) == "" and str(pk["kind"]).begins_with("exp_"):
			if hypot_xz(float(pk["x"]) - px, float(pk["z"]) - pz) <= 14.0:
				pk["magnet_player_id"] = pid
	fx_queue.append({
		"type": "damage_text", "x": px, "y": 2.3, "z": pz,
		"amount": 0, "is_crit": not big, "is_heal": big, "is_hurt": false,
		"label": "%d 连击 · 回血" % streak if big else "%d 连击 · 加速" % streak,
	})
	fx_queue.append({"type": "ring_pulse", "x": px, "z": pz, "radius": 3.8 if big else 2.2, "color": color, "duration": 0.28})
	fx_queue.append({"type": "sfx", "sound": "combo", "player_id": pid, "level": mini(6, int(streak / 10))})
	if big:
		fx_queue.append({"type": "particles", "x": px, "y": 0.8, "z": pz, "color": color, "count": 12, "speed": 5.0})
		fx_queue.append({"type": "screen_shake", "player_id": pid, "intensity": 0.14, "duration": 0.12})


func _handle_enemy_death(e: Dictionary, killer: Dictionary, from_chain: bool = false) -> void:
	var idx: int = enemies.find(e)
	if idx >= 0:
		enemies.remove_at(idx)

	var ekind: String = str(e["kind"])
	var ex: float = float(e["x"])
	var ez: float = float(e["z"])
	var is_boss: bool = bool(e["is_boss"])
	var is_elite: bool = bool(e["is_elite"])
	var gate_id: String = str(e.get("unlock_gate_id", ""))
	if tutorial_director != null:
		tutorial_director.on_event("enemy_defeated", e)
	if not gate_id.is_empty():
		_unlock_map_gate(gate_id, ex, ez)
	if bool(e.get("is_sanctum_boss", false)) and not sanctum_cleared and not boss_spawned:
		sanctum_cleared = true
		for ally in players:
			ally["credits"] = int(ally["credits"]) + 80
			_open_yuumi_modal(ally)
		fx_queue.append({
			"type": "banner", "text": "禁区突破 · 全队获得星糖猫强化",
			"subtext": "终局决战支援协议已就绪！", "tone": "evolve",
		})

	# Shattering the last pillar interrupts the channel. Step out of the delayed local blast.
	if ekind == "boss_pillar":
		var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
		zones.append({
			"id": _alloc_id(), "kind": "boss_circle", "owner_id": "",
			"x": ex, "z": ez, "radius": 4.4,
			"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
			"timer": 1.1, "duration": 1.1, "tick_timer": 0.0, "progress": 0.0,
			"damage": 280.0 * float(ddef["dmg_mul"]), "evolved": false, "color": Color("#ff9f1c"),
		})
		fx_queue.append({"type": "particles", "x": ex, "y": 1.2, "z": ez, "color": Color("#ff9f1c"), "count": 20, "speed": 8.0})
		fx_queue.append({"type": "sfx", "sound": "explosion"})
		if str(killer["champion_id"]) == "jinx":
			_trigger_jinx_excited(killer)
		if boss_arena_active and pillar_channel_timer > 0.0 and not tutorial_mode:
			_try_break_boss_channel(killer)
		return

	kill_count += 1
	killer["kills"] = int(killer["kills"]) + 1
	if not is_boss:
		_record_combo(killer)
	if str(killer["champion_id"]) == "jinx":
		killer["jinx_kill_accum"] = int(killer["jinx_kill_accum"]) + 1
		if is_elite or int(killer["jinx_kill_accum"]) >= 40:
			killer["jinx_kill_accum"] = 0
			_trigger_jinx_excited(killer)

	if ekind == "baneling":
		fx_queue.append({"type": "ring_pulse", "x": ex, "z": ez, "radius": 3.8, "color": _map_enemy_accent(ekind, Color("#80ff72")), "duration": 0.32})
		for ei in range(enemies.size() - 1, -1, -1):
			if ei >= enemies.size():
				continue
			var near_m: Dictionary = enemies[ei]
			if hypot_xz(float(near_m["x"]) - ex, float(near_m["z"]) - ez) <= 3.8 + float(near_m["radius"]):
				_damage_enemy(near_m, 260.0, killer, {}, true, true)
		if has_perk(killer, "perk_golden_touch"):
			spawn_pickup("gold_coin", ex, ez, 12.0)

	if not from_chain and not is_boss and (killer["augments"] as Array).has("chain_detonation") and rng.randf() < 0.40:
		fx_queue.append({"type": "ring_pulse", "x": ex, "z": ez, "radius": 3.2, "color": Color("#ff9f1c"), "duration": 0.25})
		for ei in range(enemies.size() - 1, -1, -1):
			if ei >= enemies.size():
				continue
			var near_e: Dictionary = enemies[ei]
			if hypot_xz(float(near_e["x"]) - ex, float(near_e["z"]) - ez) <= 3.2 + float(near_e["radius"]):
				_damage_enemy(near_e, 140.0 * float(killer["stats"]["damage_mul"]), killer, {}, false, true)

	fx_queue.append({
		"type": "particles",
		"x": ex, "y": 0.7, "z": ez,
		"color": Color("#ff2a55") if is_boss else (Color("#80ff72") if ekind == "baneling" else Color("#c77dff")),
		"count": 32 if is_boss else (16 if is_elite else 6),
		"speed": 9.0 if is_boss else 5.5,
	})

	if is_boss:
		boss_arena_active = false
		pillar_channel_timer = 0.0
		if tutorial_director != null:
			return
		for p_vic in players:
			var b_share: float = 1.0 if p_vic["id"] == killer["id"] else 0.75
			p_vic["session_gold"] = int(p_vic["session_gold"]) + roundi(float(e["gold_reward"]) * b_share * float(p_vic["stats"]["gold_mul"])) + int(int(p_vic["credits"]) / 2)
		outcome = "victory"
		fx_queue.append({
			"type": "banner",
			"text": "星糖小队大捷 · 墨潮巨灵消散！",
			"subtext": "糖潮退去，星光又亮起来了。",
			"tone": "evolve",
		})
		fx_queue.append({"type": "ring_pulse", "x": ex, "z": ez, "radius": 12.0, "color": Color("#ffe18c"), "duration": 0.72})
		fx_queue.append({"type": "sfx", "sound": "victory"})
		return

	if ekind == "coin_snatcher":
		spawn_pickup("gold_coin", ex, ez, 16.0, true)
		if int(e.get("stolen_credits", 0)) > 0:
			for i in range(3):
				var offset: Vector2 = Vector2.from_angle(float(i) * TAU / 3.0) * 1.1
				spawn_pickup("gold_coin", ex + offset.x, ez + offset.y, 11.0 if i == 0 else 12.0, true)
		spawn_pickup("exp_medium", ex, ez, float(e["exp_reward"]))
		return

	if ekind == "split_ooze":
		_spawn_enemy_hazard("acid_puddle", Vector2(ex, ez), 2.4, 3.2, 24.0, Color("#80ff72"))
		_spawn_enemy_at("split_ooze_mini", ex - 0.8, ez)
		_spawn_enemy_at("split_ooze_mini", ex + 0.8, ez)

	if ekind == "loot_beetle":
		for g in range(7):
			var a: float = (float(g) / 7.0) * TAU
			spawn_pickup("gold_coin", ex + cos(a) * 1.4, ez + sin(a) * 1.4, 14.0)
		fx_queue.append({"type": "sfx", "sound": "pickup_gold"})
		return

	if is_elite:
		fx_queue.append({"type": "ring_pulse", "x": ex, "z": ez, "radius": 4.5, "color": Color("#ffce61"), "duration": 0.38})
		fx_queue.append({"type": "screen_shake", "intensity": 0.24, "duration": 0.16})
		if gate_id != "gate_tier2":
			spawn_pickup("access_card", ex, ez, 1.0)
		var coin_cnt: int = 7 if has_perk(killer, "perk_golden_touch") else 4
		for g in range(coin_cnt):
			var a: float = (float(g) / float(coin_cnt)) * TAU
			spawn_pickup("gold_coin", ex + cos(a) * 1.3, ez + sin(a) * 1.3, 14.0)
		spawn_pickup("exp_large", ex, ez + 0.9, float(e["exp_reward"]))
		return

	var exp_kind: String = "exp_medium" if float(e["exp_reward"]) >= 22.0 else "exp_small"
	spawn_pickup(exp_kind, ex, ez, float(e["exp_reward"]))

	var roll: float = rng.randf()
	if roll < 0.25:
		spawn_pickup("gold_coin", ex + 0.3, ez - 0.3, float(int(e["gold_reward"]) * 2))
	elif roll < 0.266:
		spawn_pickup("health_pack", ex, ez, 210.0)
	elif roll < 0.271:
		spawn_pickup("magnet_orb", ex, ez, 1.0)


func _trigger_jinx_excited(p: Dictionary) -> void:
	p["passive_buff_timer"] = 7.0 * float(p["stats"]["duration_mul"])
	fx_queue.append({
		"type": "damage_text",
		"x": float(p["x"]), "y": 1.8, "z": float(p["z"]), "amount": 0,
		"is_crit": true, "is_heal": false, "is_hurt": false, "label": "爆米时间 · 急速 +70",
	})
	fx_queue.append({"type": "sfx", "sound": "level_up"})


func spawn_pickup(kind: String, x: float, z: float, val: float, fixed_credits: bool = false) -> void:
	var point: Vector2 = _nearest_unlocked_point(Vector2(x, z), 1.15)
	x = point.x
	z = point.y
	if kind == "exp_small" and pickups.size() > 220:
		for existing in pickups:
			if existing["kind"] == "exp_small" and hypot_xz(float(existing["x"]) - x, float(existing["z"]) - z) < 2.6:
				existing["value"] = float(existing["value"]) + val
				if float(existing["value"]) >= 32.0:
					existing["kind"] = "exp_medium"
				return

	pickups.append({
		"id": _alloc_id(),
		"kind": kind,
		"x": clampf(x, -WORLD_HALF_SIZE + 1.0, WORLD_HALF_SIZE - 1.0),
		"z": clampf(z, -WORLD_HALF_SIZE + 1.0, WORLD_HALF_SIZE - 1.0),
		"value": val,
		"fixed_credits": fixed_credits,
		"magnet_player_id": "",
		"age": 0.0,
	})


func _update_pickups(dt: float) -> void:
	for i in range(pickups.size() - 1, -1, -1):
		var pk: Dictionary = pickups[i]
		pk["age"] = float(pk["age"]) + dt

		var collector: Dictionary = _find_nearest_alive_player(float(pk["x"]), float(pk["z"]))
		if collector.is_empty():
			continue

		var d_best: float = hypot_xz(float(collector["x"]) - float(pk["x"]), float(collector["z"]) - float(pk["z"]))
		var attract_r: float = 1.50 if str(pk["kind"]) == "access_card" else float(collector["stats"]["pickup_radius"])
		if str(pk["magnet_player_id"]) != "" or d_best <= attract_r:
			if str(pk["magnet_player_id"]) == "":
				pk["magnet_player_id"] = str(collector["id"])

		if str(pk["magnet_player_id"]) != "":
			var tp: Dictionary = get_player(str(pk["magnet_player_id"]))
			if tp.is_empty() or bool(tp["dead"]):
				tp = collector
				pk["magnet_player_id"] = str(tp["id"])
			var dx: float = float(tp["x"]) - float(pk["x"])
			var dz: float = float(tp["z"]) - float(pk["z"])
			var dist: float = hypot_xz(dx, dz)
			if dist <= 0.90:
				_collect_pickup(tp, pk)
				pickups.remove_at(i)
				continue
			var pull_spd: float = 12.0 if str(pk["kind"]) == "access_card" else 22.0
			pk["x"] = float(pk["x"]) + (dx / dist) * pull_spd * dt
			pk["z"] = float(pk["z"]) + (dz / dist) * pull_spd * dt


func _collect_pickup(player: Dictionary, pk: Dictionary) -> void:
	var pid_str: String = str(player["id"])
	match str(pk["kind"]):
		"exp_small", "exp_medium", "exp_large":
			grant_player_exp(player, float(pk["value"]) * float(player["stats"]["exp_mul"]))
			fx_queue.append({"type": "sfx", "player_id": pid_str, "sound": "pickup_exp"})
		"gold_coin":
			var multiplier: float = 1.0 if bool(pk.get("fixed_credits", false)) else float(player["stats"]["gold_mul"])
			var gained: int = maxi(1, roundi(float(pk["value"]) * multiplier))
			player["credits"] = int(player["credits"]) + gained
			player["session_gold"] = int(player["session_gold"]) + maxi(1, int(gained / 2))
			fx_queue.append({"type": "sfx", "player_id": pid_str, "sound": "pickup_gold"})
		"health_pack":
			var val: int = roundi(float(pk["value"]))
			player["hp"] = minf(float(player["stats"]["max_hp"]), float(player["hp"]) + float(val))
			fx_queue.append({
				"type": "damage_text",
				"x": float(player["x"]), "y": 1.5, "z": float(player["z"]),
				"amount": val, "is_crit": false, "is_heal": true, "is_hurt": false, "label": "",
			})
		"magnet_orb":
			for other in pickups:
				if str(other["kind"]) != "access_card" and str(other["magnet_player_id"]) == "":
					other["magnet_player_id"] = pid_str
			fx_queue.append({
				"type": "banner",
				"player_id": pid_str,
				"text": "🧲 引力磁吸激活！",
				"subtext": "全图散落经验水晶与战术币正飞向你！（地面超武权限卡已保留）",
				"tone": "info",
			})
		"access_card":
			if tutorial_director != null:
				tutorial_director.on_event("access_card")
			for ally in players:
				_handle_access_card(ally)


func grant_team_exp(amount: float) -> void:
	if not players.is_empty():
		grant_player_exp(players[0], amount)


func grant_player_exp(player: Dictionary, amount: float) -> void:
	if tutorial_director != null and tutorial_director.get_exp_cap() > 0 and int(player["level"]) >= tutorial_director.get_exp_cap():
		# Keep early pickups useful without opening modal cards before the current lesson.
		player["exp"] = minf(float(player["exp"]) + amount, float(player["exp_to_next"]) - 1.0)
		return
	var pid_str: String = str(player["id"])
	player["exp"] = float(player["exp"]) + amount
	while float(player["exp"]) >= float(player["exp_to_next"]):
		player["exp"] = float(player["exp"]) - float(player["exp_to_next"])
		var new_lv: int = int(player["level"]) + 1
		player["level"] = new_lv
		player["exp_to_next"] = roundf(42.0 + float(new_lv - 1) * 26.0 + pow(float(new_lv), 1.42) * 3.8)

		if new_lv == 3:
			fx_queue.append({"type": "banner", "player_id": pid_str, "text": "✨ 升至 3 级 · 解锁 [E] 英雄战术技能！", "subtext": "", "tone": "info"})
		elif new_lv == 6:
			fx_queue.append({"type": "banner", "player_id": pid_str, "text": "🔥 升至 6 级 · 解锁 [R] 终极必杀技！", "subtext": "", "tone": "evolve"})

		fx_queue.append({"type": "sfx", "player_id": pid_str, "sound": "level_up"})
		var p_modals: Array = player["modals"]
		var has_active_lvl_modal: bool = false
		for pm in p_modals:
			if str(pm["mode"]) == "level_up":
				has_active_lvl_modal = true
				break
		if has_active_lvl_modal:
			player["queued_levels"] = int(player["queued_levels"]) + 1
		else:
			if is_coop:
				player["modal_grace_timer"] = 1.6
			_open_level_up_modal(player)


func reroll_current_modal(player_id: String = "") -> bool:
	if players.is_empty():
		return false
	var target_pid: String = player_id if player_id != "" else str(players[0]["id"])
	var player: Dictionary = get_player(target_pid)
	var p_modals: Array = player["modals"]
	if p_modals.is_empty():
		return false
	var top: Dictionary = p_modals[0]
	var mode: String = str(top["mode"])
	if mode != "level_up" and mode != "yuumi_augment":
		return false
	var cur_cost: int = int(player["reroll_cost"])
	if int(player["credits"]) < cur_cost:
		return false

	player["credits"] = int(player["credits"]) - cur_cost
	player["reroll_cost"] = cur_cost + 8
	p_modals.pop_front()
	if mode == "level_up":
		_open_level_up_modal(player, true)
	else:
		_open_yuumi_modal(player, true)
	fx_queue.append({"type": "sfx", "sound": "pickup_gold"})
	return true


static func get_choice_key(choice: Dictionary) -> String:
	var title: String = str(choice.get("title", ""))
	# Keep normal upgrades and critical two-level upgrades distinct for locking and deduplication.
	if str(choice.get("kind", "")) == "weapon_upgrade" and int(choice.get("level_gain", 1)) == 2:
		return "★ 暴击连升：" + title
	return title


func toggle_lock_choice(choice_index: int, player_id: String = "") -> void:
	if players.is_empty():
		return
	var target_pid: String = player_id if player_id != "" else str(players[0]["id"])
	var player: Dictionary = get_player(target_pid)
	var p_modals: Array = player["modals"]
	if p_modals.is_empty():
		return
	var top: Dictionary = p_modals[0]
	var choices: Array = top["choices"]
	if choice_index < 0 or choice_index >= choices.size():
		return
	var c: Dictionary = choices[choice_index]
	var cur_lock: Dictionary = player["locked_choice"]
	if not cur_lock.is_empty() and get_choice_key(cur_lock) == get_choice_key(c):
		player["locked_choice"] = {}
	else:
		player["locked_choice"] = c.duplicate(true)


func _handle_access_card(player: Dictionary) -> void:
	var p_modals: Array = player["modals"]
	var evolvable: Array[Dictionary] = []
	for slot in player["weapons"]:
		if tutorial_mode and str(slot["id"]) != str(GameCatalog.CHAMPIONS["jinx"]["signature_weapon"]):
			continue
		if not bool(slot["evolved"]) and int(slot["level"]) >= 5:
			var paired_pid: String = str(GameCatalog.WEAPONS[str(slot["id"])]["paired_passive"])
			if get_passive_level(player, paired_pid) >= 1:
				evolvable.append(slot)

	if not evolvable.is_empty():
		var choices: Array[Dictionary] = []
		for slot in evolvable:
			var wid: String = str(slot["id"])
			var wdef: Dictionary = GameCatalog.WEAPONS[wid]
			var pdef: Dictionary = GameCatalog.PASSIVES[str(wdef["paired_passive"])]
			var d_evo: int = roundi(float(wdef["evolved_damage"]) * float(player["stats"]["damage_mul"]))
			var gain_text: String = "★ 进化伤害 %d  ·  冷却 %.2fs" % [d_evo, float(wdef["evolved_cd"])]
			if wid == "riven_bunny":
				gain_text = "★ 进化伤害 %d  ·  每移动 3 米跃击" % d_evo
			choices.append({
				"kind": "weapon_evolve",
				"rarity": "legendary",
				"weapon_id": wid,
				"title": str(wdef["evolved_name"]),
				"subtitle": "%s Lv.5 + %s" % [str(wdef["name"]), str(pdef["short_name"])],
				"gain_text": gain_text,
				"desc": str(wdef["evolved_desc"]),
				"color": Color("#ff9f1c"),
				"badge": "★ 6级超武 · 双份共鸣" if _uses_tactical_curve() else "★ 6级超武",
				"synergy": "",
			})
		p_modals.push_front({
			"player_id": str(player["id"]),
			"mode": "access_card",
			"title": "★ 超武进化就绪！",
			"subtitle": "将满级武器晋升为 6 级终极超武",
			"choices": choices,
		})
		if is_coop:
			player["modal_grace_timer"] = 1.8
		fx_queue.append({"type": "sfx", "sound": "evolve"})
		return

	var upgradable: Array[Dictionary] = []
	for slot in player["weapons"]:
		if int(slot["level"]) < 5:
			upgradable.append(slot)
	if not upgradable.is_empty():
		var picked: Dictionary = upgradable[rng.randi_range(0, upgradable.size() - 1)]
		picked["level"] = int(picked["level"]) + 1
		var wname: String = str(GameCatalog.WEAPONS[str(picked["id"])]["name"])
		player["credits"] = int(player["credits"]) + 25
		fx_queue.append({
			"type": "banner",
			"player_id": str(player["id"]),
			"text": "权限卡全队共享：%s 升至 Lv.%d（+25 搜卡币）" % [wname, int(picked["level"])],
			"subtext": "武器满 5 级并配齐被动后，捡金卡可进化。",
			"tone": "info",
		})
		fx_queue.append({"type": "sfx", "player_id": str(player["id"]), "sound": "level_up"})
	else:
		player["credits"] = int(player["credits"]) + 65


func _roll_rarity_tier(luck: float) -> String:
	var leg_chance: float = clampf(0.035 + luck * 0.0026, 0.035, 0.30)
	var epic_chance: float = clampf(0.11 + luck * 0.0042, 0.11, 0.40)
	var rare_chance: float = 0.28
	var r: float = rng.randf()
	if r < leg_chance:
		return "legendary"
	elif r < leg_chance + epic_chance:
		return "epic"
	elif r < leg_chance + epic_chance + rare_chance:
		return "rare"
	return "common"


func _format_weapon_upgrade_gain(p: Dictionary, wid: String, from_lvl: int, to_lvl: int) -> String:
	var wdef: Dictionary = GameCatalog.WEAPONS[wid]
	var d0: int = roundi(_weapon_damage(p, {"id": wid, "level": from_lvl, "evolved": false}))
	var d1: int = roundi(_weapon_damage(p, {"id": wid, "level": to_lvl, "evolved": false}))
	var cdr: float = 100.0 / (100.0 + float(p["stats"]["ability_haste"]))
	var cd0: float = maxf(0.08, float(wdef["base_cd"]) * pow(0.93, float(from_lvl - 1)) * cdr)
	var cd1: float = maxf(0.08, float(wdef["base_cd"]) * pow(0.93, float(to_lvl - 1)) * cdr)
	var cooldown: String = "冷却 %.2fs ➜ %.2fs" % [cd0, cd1]
	@warning_ignore("integer_division")
	var tier_2: int = to_lvl / 2 - from_lvl / 2
	@warning_ignore("integer_division")
	var tier_3: int = to_lvl / 3 - from_lvl / 3
	@warning_ignore("integer_division")
	var tier_4: int = to_lvl / 4 - from_lvl / 4
	var extra: String = ""
	match wid:
		"crossbow":
			extra = "弩箭 +%d发" % (to_lvl - from_lvl)
		"jinx_meow":
			if tier_2 > 0:
				extra = "连射 +%d发" % tier_2
		"xayah_dagger":
			if tier_3 > 0:
				extra = "飞羽 +%d枚" % tier_3
		"cyclonic_slicers":
			if tier_2 > 0:
				extra = "环刃 +%d把" % tier_2
		"statikk_blade", "tesla_rifle":
			extra = "弹射 +%d次" % (to_lvl - from_lvl)
		"ricochet_batblade":
			if tier_3 > 0:
				extra = "飞刃 +%d枚" % tier_3
		"fishbones_rpg":
			extra = "火箭 +%d发" % tier_4 if tier_4 > 0 else "爆炸范围扩大"
		"ember_shortbow":
			extra = "火矢 +%d发" % tier_4 if tier_4 > 0 else "火海扩大"
		"sea_mine":
			if tier_3 > 0:
				extra = "水雷 +%d枚" % tier_3
		"riven_bunny":
			extra = "跃击范围扩大"
		"yasuo_tempest", "briar_slash", "leona_shield", "radiant_field", "shark_bite", "titan_hammer", "paw_poisoner":
			extra = "范围扩大 · " + cooldown
	if extra.is_empty():
		extra = cooldown
	return "🎯 伤害 %d ➜ %d  ·  %s" % [d0, d1, extra]


func _format_passive_gain(p: Dictionary, pid: String, from_lvl: int, to_lvl: int) -> String:
	var pdef: Dictionary = GameCatalog.PASSIVES[pid]
	var stat_name: String = str(pdef["short_name"])
	var icon: String = ""
	match pid:
		"damage":
			icon = "📈"
		"ability_haste":
			icon = "⚡"
		"crit_chance":
			icon = "💥"
		"area_size":
			icon = "⭕"
		"move_speed":
			icon = "👟"
		"max_health":
			icon = "❤️"
		"armor":
			icon = "🛡️"
		"health_regen":
			if str(p["champion_id"]) == "briar":
				return "🩸 全能吸血 +1.2%"
			icon = "💚"
			stat_name = "每秒回血"
		"duration":
			icon = "⏱️"
		"projectiles":
			var tiers: Array[int] = [0, 1, 1, 2, 2, 3]
			var p0: int = tiers[from_lvl]
			var p1: int = tiers[to_lvl]
			if p1 > p0:
				return "✨ 飞弹数量 +%d 发（总计 +%d 发）" % [p1 - p0, p1]
			return "✨ 当前 +%d 发（再升 1 级达 +%d 发）" % [p1, p1 + 1]
		"pickup_range":
			return "🧲 拾取范围 +30%  ·  经验 +6%  ·  幸运 +8"

	var per_level: float = float(pdef["value_per_level"])
	var unit: String = "%" if per_level < 1.0 else ""
	var amount: int = roundi(per_level * 100.0) if unit == "%" else roundi(per_level)
	var gain_text: String = "%s %s +%d%s" % [icon, stat_name, (to_lvl - from_lvl) * amount, unit]
	if from_lvl > 0:
		var prefix: String = "当前 " if pid == "damage" else ""
		var total_unit: String = "/秒" if pid == "health_regen" else unit
		gain_text += "（%s+%d%s ➜ +%d%s）" % [prefix, from_lvl * amount, unit, to_lvl * amount, total_unit]
	return gain_text


func _open_level_up_modal(player: Dictionary, push_to_front: bool = false) -> void:
	var pool: Array[Dictionary] = []
	var owned_w: Dictionary = {}
	var owned_p: Dictionary = {}
	var wlist: Array = player["weapons"]
	var plist: Array = player["passives"]
	var luck: float = float(player["stats"]["luck"])
	var trait_counts: Dictionary = player["traits"]

	for s in wlist:
		owned_w[str(s["id"])] = true
	for ps in plist:
		owned_p[str(ps["id"])] = true

	for slot in wlist:
		var lvl: int = int(slot["level"])
		if lvl < 5:
			var wid: String = str(slot["id"])
			var wdef: Dictionary = GameCatalog.WEAPONS[wid]
			var pdef: Dictionary = GameCatalog.PASSIVES[str(wdef["paired_passive"])]
			var has_p: bool = owned_p.has(str(wdef["paired_passive"]))
			var jump_two: bool = lvl <= 3 and rng.randf() < (0.07 + luck * 0.003)
			var gain: int = 2 if jump_two else 1
			var to_lvl: int = mini(5, lvl + gain)

			pool.append({
				"kind": "weapon_upgrade",
				"rarity": "epic" if jump_two else "common",
				"weapon_id": wid,
				"level_gain": gain,
				"title": str(wdef["name"]),
				"subtitle": "Lv.%d ➜ Lv.%d" % [lvl, to_lvl],
				"gain_text": _format_weapon_upgrade_gain(player, wid, lvl, to_lvl),
				"desc": str(wdef["desc"]),
				"color": Color("#c77dff") if jump_two else wdef["color"],
				"badge": "⚡ 暴击连升+2!" if jump_two else ("⬆️ 升满5级!" if to_lvl >= 5 else ("武器共鸣" if _uses_tactical_curve() and lvl == 3 else "⬆️ 武器升级")),
				"synergy": ("✅ 超武已配齐【%s】（满5级捡金卡进化）" % str(pdef["short_name"])) if has_p else ("🔗 超武需配对：【%s】" % str(pdef["short_name"])),
			})

	var cid_p: String = str(player["champion_id"])
	var cdef_p: Dictionary = GameCatalog.CHAMPIONS[cid_p]
	var hero_deck: Array = cdef_p["deck"]
	if wlist.size() < MAX_WEAPON_SLOTS:
		for raw_wid in hero_deck:
			var wid: String = str(raw_wid)
			if owned_w.has(wid):
				continue
			var wdef: Dictionary = GameCatalog.WEAPONS[wid]
			var pdef: Dictionary = GameCatalog.PASSIVES[str(wdef["paired_passive"])]
			var wt: String = str(wdef["trait"])
			var tdef: Dictionary = GameCatalog.SYNERGY_TRAITS[wt]
			var next_t: int = int(trait_counts.get(wt, 0)) + 1
			var activates_trait: bool = next_t == 2 or next_t == 4
			var has_p: bool = owned_p.has(str(wdef["paired_passive"]))
			var d_init: int = roundi(float(wdef["base_damage"]) * float(player["stats"]["damage_mul"]))
			var cdr: float = 100.0 / (100.0 + float(player["stats"]["ability_haste"]))
			var cd_init: float = maxf(0.08, float(wdef["base_cd"]) * cdr)
			var subtitle: String = str(wdef["category"])
			var gain_text: String = "⚔️ 伤害 %d  ·  冷却 %.2fs" % [d_init, cd_init]
			if activates_trait:
				subtitle += " · ✨激活【%s(%d)】!" % [str(tdef["name"]), next_t]
				var bonus: String = str(tdef["bonus_%d" % next_t]).trim_prefix("(%d) " % next_t)
				var marker: String = "✨" if next_t == 2 else "★"
				gain_text += "  |  %s凑齐%d羁绊：%s" % [marker, next_t, bonus]

			pool.append({
				"kind": "weapon_new",
				"rarity": "rare" if next_t >= 2 else "common",
				"weapon_id": wid,
				"title": str(wdef["name"]),
				"subtitle": subtitle,
				"gain_text": gain_text,
				"desc": str(wdef["desc"]),
				"color": wdef["color"],
				"badge": ("✨ 激活%d羁绊" % next_t) if activates_trait else "⚔️ 新武器",
				"synergy": ("✅ 已拥有超武被动【%s】" % str(pdef["short_name"])) if has_p else ("🔗 超武需配对：【%s】" % str(pdef["short_name"])),
			})

	for ps in plist:
		var plvl: int = int(ps["level"])
		if plvl < 5:
			var pid: String = str(ps["id"])
			var pdef: Dictionary = GameCatalog.PASSIVES[pid]
			pool.append({
				"kind": "passive_upgrade",
				"rarity": "common",
				"passive_id": pid,
				"title": str(pdef["name"]),
				"subtitle": "Lv.%d ➜ Lv.%d" % [plvl, plvl + 1],
				"gain_text": _format_passive_gain(player, pid, plvl, plvl + 1),
				"desc": str(pdef["desc"]),
				"color": pdef["color"],
				"badge": "⬆️ 属性升级",
				"synergy": "",
			})

	if plist.size() < MAX_PASSIVE_SLOTS:
		for pid in GameCatalog.PASSIVE_IDS:
			if owned_p.has(pid):
				continue
			var pdef: Dictionary = GameCatalog.PASSIVES[pid]
			var matched_names: Array[String] = []
			for s in wlist:
				if str(GameCatalog.WEAPONS[str(s["id"])]["paired_passive"]) == pid:
					matched_names.append(str(GameCatalog.WEAPONS[str(s["id"])]["name"]))
			pool.append({
				"kind": "passive_new",
				"rarity": "rare" if not matched_names.is_empty() else "common",
				"passive_id": pid,
				"title": str(pdef["name"]),
				"subtitle": "新属性（槽位 %d/%d）" % [plist.size() + 1, MAX_PASSIVE_SLOTS],
				"gain_text": _format_passive_gain(player, pid, 0, 1),
				"desc": str(pdef["desc"]),
				"color": pdef["color"],
				"badge": "⚡ 解锁超武" if not matched_names.is_empty() else "💎 新属性",
				"synergy": ("⚡ 可进化已装备武器：【%s】" % " / ".join(matched_names)) if not matched_names.is_empty() else "",
			})

	var rolled_tier: String = _roll_rarity_tier(luck)
	if rolled_tier != "common":
		var matching_perks: Array[Dictionary] = []
		for pk in GameCatalog.RARITY_PERKS:
			if str(pk["rarity"]) == rolled_tier and not has_perk(player, str(pk["id"])):
				matching_perks.append(pk)
		if not matching_perks.is_empty():
			var chosen_pk: Dictionary = matching_perks[rng.randi_range(0, matching_perks.size() - 1)]
			var badge_map: Dictionary = {"rare": "稀有", "epic": "史诗", "legendary": "★ 传说"}
			pool.append({
				"kind": "rarity_perk",
				"rarity": rolled_tier,
				"perk_id": str(chosen_pk["id"]),
				"title": str(chosen_pk["title"]),
				"subtitle": str(chosen_pk["subtitle"]),
				"gain_text": str(chosen_pk["desc"]),
				"desc": "",
				"color": chosen_pk["color"],
				"badge": str(badge_map.get(rolled_tier, "稀有")),
				"synergy": "",
			})

	for i in range(pool.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Dictionary = pool[i]
		pool[i] = pool[j]
		pool[j] = tmp

	var choices: Array[Dictionary] = []
	var p_lock: Dictionary = player["locked_choice"]
	if not p_lock.is_empty():
		choices.append(p_lock.duplicate(true))
		player["locked_choice"] = {}

	# Reserve one offer for a second weapon, a matching passive or a signature
	# upgrade. The other slots and paid rerolls retain the full randomized pool.
	if not tutorial_mode and not push_to_front:
		var signature: Dictionary = wlist[0]
		var pair_id: String = str(GameCatalog.WEAPONS[str(signature["id"])]["paired_passive"])
		var level: int = int(player["level"])
		for offer in pool:
			var useful: bool = false
			if wlist.size() == 1:
				useful = str(offer["kind"]) == "weapon_new"
			elif not owned_p.has(pair_id) and (level % 3 == 0 or int(signature["level"]) >= 4):
				useful = str(offer.get("passive_id", "")) == pair_id
			elif level % 2 == 0:
				useful = str(offer.get("weapon_id", "")) == str(signature["id"])
			if useful:
				if choices.is_empty() or get_choice_key(choices[0]) != get_choice_key(offer):
					choices.append(offer)
				break

	for cand in pool:
		if choices.size() >= 3:
			break
		if str(cand.get("kind", "")) == "rarity_perk" and (choices.is_empty() or get_choice_key(choices[0]) != get_choice_key(cand)):
			choices.append(cand)
			break

	for cand in pool:
		if choices.size() >= 3:
			break
		var dup: bool = false
		for ex in choices:
			if get_choice_key(ex) == get_choice_key(cand):
				dup = true
				break
		if not dup:
			choices.append(cand)

	while choices.size() < 3:
		choices.append({
			"kind": "fallback_heal_gold",
			"rarity": "common",
			"title": "星糖补给箱",
			"subtitle": "战地支援",
			"gain_text": "💚 恢复 30% 生命  ·  +45 搜卡币",
			"desc": "",
			"color": Color("#ffe066"),
			"badge": "补给",
			"synergy": "",
		})

	var modal_obj: Dictionary = {
		"player_id": str(player["id"]),
		"mode": "level_up",
		"title": "选择 1 项强化（Lv.%d）" % int(player["level"]),
		"subtitle": "",
		"choices": choices,
	}
	var p_modals: Array = player["modals"]
	if push_to_front:
		p_modals.push_front(modal_obj)
	else:
		p_modals.append(modal_obj)


func _open_yuumi_modal(player: Dictionary, push_to_front: bool = false) -> void:
	var augs: Array = player["augments"]
	var avail: Array[String] = []
	for aid: String in GameCatalog.AUGMENT_IDS:
		# The tutorial issues its only access card at the north gate.
		if tutorial_mode and aid == "treasure_cat":
			continue
		if not augs.has(aid):
			avail.append(aid)
	for i in range(avail.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: String = avail[i]
		avail[i] = avail[j]
		avail[j] = tmp

	var choices: Array[Dictionary] = []
	for idx in range(mini(3, avail.size())):
		var adef: Dictionary = GameCatalog.AUGMENTS[avail[idx]]
		choices.append({
			"kind": "augment",
			"rarity": "epic",
			"augment_id": avail[idx],
			"title": str(adef["name"]),
			"subtitle": str(adef["subtitle"]),
			"gain_text": str(adef["desc"]),
			"desc": "",
			"color": adef["color"],
			"badge": "星糖契约",
			"synergy": "",
		})
	if choices.is_empty():
		return

	var modal_obj: Dictionary = {
		"player_id": str(player["id"]),
		"mode": "yuumi_augment",
		"title": "选择一项星糖猫强化",
		"subtitle": "",
		"choices": choices,
	}
	var p_modals: Array = player["modals"]
	if push_to_front:
		p_modals.push_front(modal_obj)
	else:
		p_modals.append(modal_obj)
		if is_coop:
			player["modal_grace_timer"] = 1.8
		fx_queue.append({"type": "sfx", "sound": "evolve"})


func apply_modal_choice(choice_index: int, player_id: String = "") -> void:
	if players.is_empty():
		return
	var target_pid: String = player_id if player_id != "" else str(players[0]["id"])
	var player: Dictionary = get_player(target_pid)
	var p_modals: Array = player["modals"]
	if p_modals.is_empty():
		return
	var modal: Dictionary = p_modals[0]
	var choices: Array = modal["choices"]
	if choice_index < 0 or choice_index >= choices.size():
		return
	p_modals.pop_front()
	var c: Dictionary = choices[choice_index]
	var cur_lock: Dictionary = player["locked_choice"]
	if not cur_lock.is_empty() and get_choice_key(cur_lock) == get_choice_key(c):
		player["locked_choice"] = {}

	var wlist: Array = player["weapons"]
	var plist: Array = player["passives"]

	match str(c["kind"]):
		"weapon_new":
			var wid: String = str(c["weapon_id"])
			var dup_slot: Dictionary = _find_weapon_slot(player, wid)
			if not dup_slot.is_empty():
				dup_slot["level"] = mini(5, int(dup_slot["level"]) + 1)
			elif wlist.size() < MAX_WEAPON_SLOTS:
				wlist.append({
					"id": wid, "level": 1, "evolved": false,
					"cd_timer": 0.05, "orbit_angle": 0.0,
					"slicer_state_timer": 3.5, "slicers_visible": true, "slicer_hit_cds": {},
					"total_damage": 0,
				})
				recompute_player_stats(player, false)
		"weapon_upgrade":
			var slot: Dictionary = _find_weapon_slot(player, str(c["weapon_id"]))
			if not slot.is_empty():
				var gain: int = int(c.get("level_gain", 1))
				slot["level"] = mini(5, int(slot["level"]) + gain)
		"weapon_evolve":
			var slot: Dictionary = _find_weapon_slot(player, str(c["weapon_id"]))
			if not slot.is_empty():
				slot["evolved"] = true
				slot["level"] = 5
				slot["cd_timer"] = 0.05
				slot["slicers_visible"] = true
				var wdef: Dictionary = GameCatalog.WEAPONS[str(slot["id"])]
				fx_queue.append({
					"type": "banner",
					"text": ("★ 【%s】超武觉醒：【%s】！" % [str(player["name"]), str(wdef["evolved_name"])]) if players.size() > 1 else ("★ 超武觉醒：【%s】！" % str(wdef["evolved_name"])),
					"subtext": (str(wdef["evolved_desc"]) + " · 全武器共鸣上升" if _uses_tactical_curve() else str(wdef["evolved_desc"])),
					"tone": "evolve",
				})
				fx_queue.append({"type": "ring_pulse", "x": float(player["x"]), "z": float(player["z"]), "radius": 6.2, "color": wdef["color"], "duration": 0.55})
				fx_queue.append({"type": "sfx", "sound": "evolve"})
		"passive_new":
			var pid_new: String = str(c["passive_id"])
			var found_p: bool = false
			for ps in plist:
				if str(ps["id"]) == pid_new:
					ps["level"] = mini(5, int(ps["level"]) + 1)
					found_p = true
					break
			if not found_p and plist.size() < MAX_PASSIVE_SLOTS:
				plist.append({"id": pid_new, "level": 1})
			recompute_player_stats(player, false)
		"passive_upgrade":
			for ps in plist:
				if ps["id"] == c["passive_id"] and int(ps["level"]) < 5:
					ps["level"] = int(ps["level"]) + 1
					recompute_player_stats(player, false)
					break
		"rarity_perk":
			var pk_id: String = str(c["perk_id"])
			player["perks"].append(pk_id)
			if pk_id == "perk_gambler_dice":
				player["credits"] = int(player["credits"]) + 35
			elif pk_id == "perk_golden_touch":
				player["credits"] = int(player["credits"]) + 80
			elif pk_id == "perk_jackpot_anvil":
				var lowest: Dictionary = {}
				for w in wlist:
					if int(w["level"]) < 5 and (lowest.is_empty() or int(w["level"]) < int(lowest["level"])):
						lowest = w
				if not lowest.is_empty():
					lowest["level"] = mini(5, int(lowest["level"]) + 2)
			recompute_player_stats(player, false)
		"augment":
			var aid: String = str(c["augment_id"])
			player["augments"].append(aid)
			if aid == "treasure_cat":
				player["credits"] = int(player["credits"]) + 75
				spawn_pickup("access_card", float(player["x"]) + 1.6, float(player["z"]), 1.0)
			recompute_player_stats(player, false)
		"fallback_heal_gold":
			player["hp"] = minf(float(player["stats"]["max_hp"]), float(player["hp"]) + float(player["stats"]["max_hp"]) * 0.30)
			player["credits"] = int(player["credits"]) + 45

	var still_has_lvl: bool = false
	for pm in p_modals:
		if str(pm["mode"]) == "level_up":
			still_has_lvl = true
			break
	if not still_has_lvl and int(player["queued_levels"]) > 0:
		player["queued_levels"] = int(player["queued_levels"]) - 1
		if is_coop:
			player["modal_grace_timer"] = 1.4
		_open_level_up_modal(player)


func debug_boost_for_testing(player_id: String) -> void:
	var p: Dictionary = get_player(player_id)
	p["credits"] = int(p["credits"]) + 120
	grant_player_exp(p, float(p["exp_to_next"]) * 3.2)
	spawn_pickup("access_card", float(p["x"]) + 2.2, float(p["z"]), 1.0)


func export_anchor_snapshot() -> Dictionary:
	var p_snaps: Array = []
	for p in players:
		p_snaps.append({
			"id": str(p["id"]),
			"x": snappedf(float(p["x"]), 0.02),
			"z": snappedf(float(p["z"]), 0.02),
			"hp": roundi(float(p["hp"])),
			"sh": roundi(float(p["shield"])),
			"dead": bool(p["dead"]),
			"rev": snappedf(float(p["revive_progress"]), 0.02),
			"lv": int(p["level"]),
			"xp": snappedf(float(p["exp"]), 0.5),
			"kills": int(p["kills"]),
			"combo": int(p["combo_count"]), "best": int(p["best_combo"]),
			"combo_t": float(p["combo_timer"]),
			"cr": int(p["credits"]),
		})

	var key_enemies: Array = []
	for e in enemies:
		if bool(e["is_boss"]) or str(e["kind"]) == "boss_pillar" or bool(e["is_elite"]):
			key_enemies.append({
				"id": int(e["id"]),
				"k": str(e["kind"]),
				"x": snappedf(float(e["x"]), 0.05),
				"z": snappedf(float(e["z"]), 0.05),
				"hp": roundi(float(e["hp"])),
				"bp": int(e["boss_phase"]),
			})

	return {
		"tick": tick,
		"t": snappedf(elapsed_time, 0.02),
		"kills": kill_count,
		"out": outcome,
		"ba": boss_arena_active,
		"bax": snappedf(boss_arena_x, 0.05),
		"baz": snappedf(boss_arena_z, 0.05),
		"p": p_snaps,
		"ke": key_enemies,
		"gates": unlocked_gates.duplicate(),
		"sanctum": sanctum_cleared,
		"spawn_anchor_cursor": _spawn_anchor_cursor,
		"rush": [_rush_index, _rush_timer, _rush_start_kills, _rush_target],
	}


func apply_anchor_snapshot(snap: Dictionary) -> void:
	var snap_tick: int = int(snap.get("tick", tick))
	var tick_diff: int = tick - snap_tick
	if abs(tick_diff) > 30:
		return
	# Signed extrapolation so a client slightly behind Host (tick_diff < 0) is NOT yanked forward!
	var dt_diff: float = float(clampi(tick_diff, -15, 15)) * (1.0 / 60.0)
	# A counter belongs to one simulation tick; never rewind it using a delayed snapshot.
	if tick_diff == 0:
		_spawn_anchor_cursor = maxi(0, int(snap.get("spawn_anchor_cursor", _spawn_anchor_cursor)))
		var rush: Variant = snap.get("rush", [])
		if rush is Array and rush.size() == 4:
			_rush_index = int(rush[0])
			_rush_timer = float(rush[1])
			_rush_start_kills = int(rush[2])
			_rush_target = int(rush[3])

	kill_count = maxi(kill_count, int(snap.get("kills", kill_count)))
	var gate_states: Dictionary = snap.get("gates", {})
	for gate_id in unlocked_gates.keys():
		if bool(gate_states.get(gate_id, false)):
			_set_gate_open(str(gate_id))
	sanctum_cleared = sanctum_cleared or bool(snap.get("sanctum", false))
	if bool(snap.get("ba", false)) and not boss_arena_active and not boss_spawned:
		spawn_final_boss()
	if bool(snap.get("ba", false)):
		boss_arena_x = float(snap.get("bax", boss_arena_x))
		boss_arena_z = float(snap.get("baz", boss_arena_z))

	var snap_out: String = str(snap.get("out", "playing"))
	if snap_out != "playing" and outcome == "playing":
		outcome = snap_out

	var p_arr: Variant = snap.get("p", [])
	if typeof(p_arr) == TYPE_ARRAY:
		for sp in p_arr:
			if typeof(sp) != TYPE_DICTIONARY:
				continue
			var pid: String = str(sp.get("id", ""))
			for p in players:
				if str(p["id"]) == pid:
					var pred_x: float = float(sp.get("x", p["x"])) + float(p["vx"]) * dt_diff
					var pred_z: float = float(sp.get("z", p["z"])) + float(p["vz"]) * dt_diff
					var pos_err: float = hypot_xz(float(p["x"]) - pred_x, float(p["z"]) - pred_z)
					if pos_err > 4.5:
						p["x"] = pred_x
						p["z"] = pred_z
					elif pos_err > 0.85:
						p["x"] = lerpf(float(p["x"]), pred_x, 0.25)
						p["z"] = lerpf(float(p["z"]), pred_z, 0.25)

					var s_dead: bool = bool(sp.get("dead", p["dead"]))
					p["dead"] = s_dead
					p["kills"] = maxi(int(p["kills"]), int(sp.get("kills", p["kills"])))
					p["best_combo"] = maxi(int(p["best_combo"]), int(sp.get("best", 0)))
					if tick_diff == 0 and sp.has("combo") and sp.has("combo_t"):
						p["combo_count"] = int(sp["combo"])
						p["combo_timer"] = clampf(float(sp["combo_t"]), 0.0, COMBO_WINDOW)
					if s_dead:
						p["hp"] = 0.0
						p["revive_progress"] = float(sp.get("rev", p["revive_progress"]))
					else:
						var s_hp: float = float(sp.get("hp", p["hp"]))
						if absf(float(p["hp"]) - s_hp) > 30.0:
							p["hp"] = lerpf(float(p["hp"]), s_hp, 0.65)
					break

	var ke_arr: Variant = snap.get("ke", [])
	if typeof(ke_arr) == TYPE_ARRAY:
		for ske in ke_arr:
			if typeof(ske) != TYPE_DICTIONARY:
				continue
			var ke_id: int = int(ske.get("id", -1))
			for e in enemies:
				if int(e["id"]) == ke_id:
					var ex_s: float = float(ske.get("x", e["x"])) + float(e["vx"]) * dt_diff
					var ez_s: float = float(ske.get("z", e["z"])) + float(e["vz"]) * dt_diff
					if hypot_xz(float(e["x"]) - ex_s, float(e["z"]) - ez_s) > 1.0:
						e["x"] = lerpf(float(e["x"]), ex_s, 0.30)
						e["z"] = lerpf(float(e["z"]), ez_s, 0.30)
					var e_hp_s: float = float(ske.get("hp", e["hp"]))
					if absf(float(e["hp"]) - e_hp_s) > 90.0:
						e["hp"] = e_hp_s
					break


func _spawn_enemy_cluster(kind: String, count: int, dist: float) -> void:
	var anchor: Dictionary = _next_spawn_anchor()
	var center: Vector2 = _find_open_point_near(float(anchor["x"]), float(anchor["z"]), dist, dist + 3.5)
	for _i in range(count):
		var ox: float = rng.randf_range(-1.8, 1.8)
		var oz: float = rng.randf_range(-1.8, 1.8)
		_spawn_enemy_at(kind, center.x + ox, center.y + oz)


func _spawn_enemy_around_players(kind: String, custom_dist: float = -1.0) -> void:
	var anchor: Dictionary = _next_spawn_anchor()
	var dist: float = custom_dist if custom_dist > 0.0 else rng.randf_range(15.0, 20.5)
	var pos: Vector2 = _find_open_point_near(float(anchor["x"]), float(anchor["z"]), dist, dist + 3.0)
	_spawn_enemy_at(kind, pos.x, pos.y)


func _spawn_enemy_at(kind: String, px: float, pz: float) -> Dictionary:
	var edef: Dictionary = GameCatalog.get_map_enemy_profile(map_id, kind)
	var ddef: Dictionary = GameCatalog.DIFFICULTIES[difficulty_id]
	var prog: float = clampf(elapsed_time / target_boss_time, 0.0, 1.15)
	# A solo starter should pop early bugs in 1-2 hits; later packs test the whole deck.
	var t_scale: float = 1.0 + prog * 2.0 + prog * prog * 4.5
	if not tutorial_mode:
		var intro_hp: float = 0.60 if _uses_tactical_curve() else 0.38
		t_scale *= lerpf(intro_hp, 0.90, smoothstep(5.0, 60.0, elapsed_time))
		if kind in ["elite_bruiser", "gate_loader_mech", "syndicate_enforcer", "mutant_matriarch"]:
			t_scale *= 0.72
	var cscale: Dictionary = get_coop_scaling()
	var p_scale: float = float(cscale["mob_hp_mul"])
	var e_hp: float = maxf(40.0, roundf(float(edef["base_hp"]) * t_scale * p_scale * float(ddef["hp_mul"])))

	var pos: Vector2 = _safe_spawn_point(Vector2(px, pz), float(edef["radius"]))
	var enemy: Dictionary = {
		"id": _alloc_id(),
		"kind": kind,
		"name": str(edef["name"]),
		"x": pos.x,
		"y": 0.0,
		"vy": 0.0,
		"z": pos.y,
		"vx": 0.0,
		"vz": 0.0,
		"radius": float(edef["radius"]),
		"hp": e_hp,
		"max_hp": e_hp,
		"speed": float(edef["speed"]) * (1.0 + minf(0.35, prog * 0.30)) * float(ddef["spd_mul"]) * float(cscale["spd_mul"]),
		"contact_damage": roundf(float(edef["contact_damage"]) * (1.0 + prog * 0.85) * float(ddef["dmg_mul"]) * float(cscale["dmg_mul"])),
		"armor": float(edef["armor"]) + roundf(prog * 14.0),
		"exp_reward": float(edef["exp_reward"]),
		"gold_reward": int(edef["gold_reward"]),
		"is_elite": kind in ["elite_bruiser", "gate_loader_mech", "syndicate_enforcer", "mutant_matriarch"],
		"is_boss": false,
		"freeze_timer": 0.0,
		"stun_timer": 0.0,
		"vulnerable_timer": 0.0,
		"hurt_flash": 0.0,
		"attack_timer": rng.randf_range(1.1, 2.8),
		"boss_phase": 1,
		"boss_state": "chase",
		"boss_state_timer": 0.0,
		"boss_target_x": 0.0,
		"boss_target_z": 0.0,
		"anim_seed": rng.randf() * 10.0,
	}
	match kind:
		"coin_snatcher":
			enemy["stolen_credits"] = 0
			enemy["escape_timer"] = 0.0
		"bio_tether":
			enemy["tether_target_id"] = 0
		"syndicate_enforcer":
			enemy["enforcer_shield_timer"] = 0.0
	enemies.append(enemy)
	return enemy


func _next_spawn_anchor() -> Dictionary:
	if players.size() == 1:
		return players[0]
	var alive: Array[Dictionary] = []
	for player in players:
		if not bool(player["dead"]):
			alive.append(player)
	if alive.is_empty():
		return _first_alive_player()
	if alive.size() == 1:
		return alive[0]
	var anchor: Dictionary = alive[_spawn_anchor_cursor % alive.size()]
	_spawn_anchor_cursor += 1
	return anchor


func _first_alive_player() -> Dictionary:
	for p in players:
		if not bool(p["dead"]):
			return p
	return players[0]


func _find_nearest_alive_player(x: float, z: float) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for p in players:
		if bool(p["dead"]):
			continue
		var d: float = hypot_xz(float(p["x"]) - x, float(p["z"]) - z)
		if d < best_d:
			best_d = d
			best = p
	return best


func _auto_target(x: float, z: float, max_range: float) -> Dictionary:
	if pillar_channel_timer > 0.0 and not tutorial_mode:
		var best: Dictionary = {}
		var best_dist: float = minf(12.0, max_range)
		for e in enemies:
			if str(e["kind"]) != "boss_pillar":
				continue
			var dist: float = hypot_xz(float(e["x"]) - x, float(e["z"]) - z)
			if dist <= best_dist:
				best_dist = dist
				best = e
		if not best.is_empty():
			return best
	return _find_nearest_enemy(x, z, max_range, false)


func _find_nearest_enemy(x: float, z: float, max_range: float, elite_only: bool, exclude_id: int = -1) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = max_range
	for e in enemies:
		if exclude_id >= 0 and int(e["id"]) == exclude_id:
			continue
		if elite_only and not bool(e["is_elite"]) and not bool(e["is_boss"]):
			continue
		var d: float = hypot_xz(float(e["x"]) - x, float(e["z"]) - z)
		if d <= best_d:
			best_d = d
			best = e
	return best


func _find_weapon_slot(player: Dictionary, wid: String) -> Dictionary:
	if wid == "":
		return {}
	for s in player["weapons"]:
		if s["id"] == wid:
			return s
	return {}


func is_point_in_unlocked_bounds(x: float, z: float, margin: float = 2.2) -> bool:
	if absf(x) <= 46.0 - margin and absf(z) <= 46.0 - margin:
		return true
	if map_tier >= 2 and bool(unlocked_gates.get("gate_tier2", false)):
		if absf(x) <= 46.0 - margin and z >= -78.0 + margin and z <= -46.0 + margin:
			return true
	if map_tier == 3 and bool(unlocked_gates.get("gate_tier3", false)):
		return x >= 46.0 - margin and x <= 78.0 - margin and absf(z) <= 46.0 - margin
	return false


func _nearest_unlocked_point(pos: Vector2, margin: float) -> Vector2:
	if is_point_in_unlocked_bounds(pos.x, pos.y, margin):
		return pos
	var edge: float = 46.0 - margin
	var best: Vector2 = pos.clamp(Vector2(-edge, -edge), Vector2(edge, edge))
	if bool(unlocked_gates.get("gate_tier2", false)):
		var north: Vector2 = pos.clamp(Vector2(-edge, -78.0 + margin), Vector2(edge, -edge))
		if pos.distance_squared_to(north) < pos.distance_squared_to(best):
			best = north
	if bool(unlocked_gates.get("gate_tier3", false)):
		var east: Vector2 = pos.clamp(Vector2(edge, -edge), Vector2(78.0 - margin, edge))
		if pos.distance_squared_to(east) < pos.distance_squared_to(best):
			best = east
	return best


func _safe_spawn_point(pos: Vector2, radius: float) -> Vector2:
	var margin: float = maxf(2.2, radius + 1.05)
	var center: Vector2 = _nearest_unlocked_point(pos, margin)
	if not _point_hits_obstacle(center.x, center.y, radius):
		return center
	for distance: float in [3.0, 6.0, 10.0]:
		for i in range(8):
			var probe: Vector2 = center + Vector2.from_angle(float(i) * TAU / 8.0) * distance
			if is_point_in_unlocked_bounds(probe.x, probe.y, margin) and not _point_hits_obstacle(probe.x, probe.y, radius):
				return probe
	return Vector2.ZERO


func _find_open_point_near(cx: float, cz: float, min_r: float, max_r: float) -> Vector2:
	for _attempt in range(12):
		var a: float = rng.randf_range(0.0, TAU)
		var r: float = rng.randf_range(min_r, max_r)
		var pos: Vector2 = Vector2(cx, cz) + Vector2.from_angle(a) * r
		if is_point_in_unlocked_bounds(pos.x, pos.y) and not _point_hits_obstacle(pos.x, pos.y, 1.6):
			return pos
	return _safe_spawn_point(Vector2(cx + min_r, cz), 1.6)


func _point_near_segment(px: float, pz: float, ax: float, az: float, bx: float, bz: float, max_d: float) -> bool:
	var vx: float = bx - ax
	var vz: float = bz - az
	var len_sq: float = vx * vx + vz * vz
	if len_sq < 0.001:
		return hypot_xz(px - ax, pz - az) <= max_d
	var t: float = clampf(((px - ax) * vx + (pz - az) * vz) / len_sq, 0.0, 1.0)
	var cx: float = ax + t * vx
	var cz: float = az + t * vz
	return hypot_xz(px - cx, pz - cz) <= max_d


func _is_point_in_cone(px: float, pz: float, ox: float, oz: float, angle: float, arc: float, max_d: float) -> bool:
	var dx: float = px - ox
	var dz: float = pz - oz
	var d: float = hypot_xz(dx, dz)
	if d > max_d:
		return false
	if d < 0.4:
		return true
	var diff: float = wrapf(atan2(dz, dx) - angle, -PI, PI)
	return absf(diff) <= arc * 0.5


func _point_hits_obstacle(x: float, z: float, radius: float) -> bool:
	if absf(x) > WORLD_HALF_SIZE - radius or absf(z) > WORLD_HALF_SIZE - radius:
		return true
	for obs in obstacles:
		if not bool(obs.get("active", true)):
			continue
		var cx: float = clampf(x, float(obs["x"]) - float(obs["half_w"]), float(obs["x"]) + float(obs["half_w"]))
		var cz: float = clampf(z, float(obs["z"]) - float(obs["half_d"]), float(obs["z"]) + float(obs["half_d"]))
		var dx: float = x - cx
		var dz: float = z - cz
		if dx * dx + dz * dz < radius * radius:
			return true
	return false


func _resolve_obstacle_collision(entity: Dictionary) -> void:
	var r: float = float(entity["radius"])
	var pos: Vector2 = _nearest_unlocked_point(Vector2(float(entity["x"]), float(entity["z"])), r)
	var ex: float = pos.x
	var ez: float = pos.y

	for obs in obstacles:
		if not bool(obs.get("active", true)):
			continue
		var cx: float = clampf(ex, float(obs["x"]) - float(obs["half_w"]), float(obs["x"]) + float(obs["half_w"]))
		var cz: float = clampf(ez, float(obs["z"]) - float(obs["half_d"]), float(obs["z"]) + float(obs["half_d"]))
		var dx: float = ex - cx
		var dz: float = ez - cz
		var d_sq: float = dx * dx + dz * dz
		if d_sq < r * r:
			var d: float = sqrt(d_sq)
			if d > 0.0001:
				var push: float = r - d
				ex += (dx / d) * push
				ez += (dz / d) * push
			else:
				var off_x: float = ex - float(obs["x"])
				var off_z: float = ez - float(obs["z"])
				var hw: float = float(obs["half_w"])
				var hd: float = float(obs["half_d"])
				if hw - absf(off_x) < hd - absf(off_z):
					ex = float(obs["x"]) + (hw + r) * (-1.0 if off_x < 0.0 else 1.0)
				else:
					ez = float(obs["z"]) + (hd + r) * (-1.0 if off_z < 0.0 else 1.0)

	pos = _nearest_unlocked_point(Vector2(ex, ez), r)
	ex = pos.x
	ez = pos.y
	entity["x"] = ex
	entity["z"] = ez


static func hypot_xz(dx: float, dz: float) -> float:
	return sqrt(dx * dx + dz * dz)


func _get_map_gatekeeper_kind() -> String:
	return str(GameCatalog.MAPS[map_id]["gatekeeper_elite"])


func _spawn_gatekeeper(gate_id: String, gx: float, gz: float) -> void:
	var enemy: Dictionary = _spawn_enemy_at(_get_map_gatekeeper_kind(), gx, gz)
	var north: bool = gate_id == "gate_tier2"
	enemy["is_elite"] = true
	enemy["unlock_gate_id"] = gate_id
	enemy["name"] = ("%s · %s" % ["北翼守门精英" if north else "东翼守门精英", str(enemy["name"])])
	if not north:
		enemy["max_hp"] = float(enemy["max_hp"]) * 1.25
		enemy["hp"] = enemy["max_hp"]
	fx_queue.append({"type": "banner", "text": str(enemy["name"]), "subtext": "击杀精英，解除激光封锁。", "tone": "warning"})
	fx_queue.append({"type": "sfx", "sound": "boss_spawn"})


func _spawn_sanctum_miniboss(x: float, z: float) -> void:
	var enemy: Dictionary = _spawn_enemy_at(_get_map_gatekeeper_kind(), x, z)
	enemy["is_sanctum_boss"] = true
	enemy["name"] = "东翼禁区首领 · " + str(enemy["name"])
	enemy["max_hp"] = float(enemy["max_hp"]) * 2.2
	enemy["hp"] = enemy["max_hp"]


func _set_gate_open(gate_id: String) -> void:
	unlocked_gates[gate_id] = true
	for obstacle in obstacles:
		if str(obstacle["gate_id"]) == gate_id:
			obstacle["active"] = false


func _unlock_map_gate(gate_id: String, death_x: float, death_z: float) -> void:
	if _gate_rewards_spawned.has(gate_id):
		return
	_gate_rewards_spawned[gate_id] = true
	_set_gate_open(gate_id)
	if tutorial_director != null:
		if gate_id == "gate_tier2":
			spawn_pickup("access_card", 0, -54, 1.0)
		return
	var north: bool = gate_id == "gate_tier2"
	_spawn_sector_garrison(north)
	fx_queue.append({"type": "banner", "text": "北翼特产区已开放" if north else "东翼禁区已开放",
		"subtext": "拾取超武权限卡，激活特产机关。" if north else "使用跃迁跳板，挑战禁区首领。", "tone": "evolve"})
	fx_queue.append({"type": "ring_pulse", "x": death_x, "z": death_z, "radius": 5.0, "color": Color("#38f2af"), "duration": 0.55})
	fx_queue.append({"type": "sfx", "sound": "evolve"})
	if not north:
		var outbound: Dictionary = _make_sector_device("jump_pad", 20, 0, Color("#c77dff"))
		outbound["destination"] = Vector2(56, 0)
		var inbound: Dictionary = _make_sector_device("jump_pad", 56, 14, Color("#c77dff"))
		inbound["destination"] = Vector2(16, 0)
		_spawn_sanctum_miniboss(64, 0)
		return

	spawn_pickup("access_card", 0, -54, 1.0)
	match map_id:
		"warehouse":
			_make_sector_device("auto_turret", -18, -62, Color("#ff9f1c"))
			_make_sector_device("auto_turret", 18, -62, Color("#ff9f1c"))
			for i in range(6):
				_spawn_sector_crate("explosive_barrel", Vector2(-30 + i * 12, -70), 80)
		"outskirts":
			_make_sector_device("vip_gamble_slot", -18, -62, Color("#ffe066"))
			_make_sector_device("vip_gamble_slot", 0, -65, Color("#ffe066"))
			_make_sector_device("vip_gamble_slot", 18, -62, Color("#ffe066"))
			for i in range(5):
				_spawn_sector_crate("supply_crate", Vector2(-28 + i * 14, -72), 95, 20)
		"lab":
			for point: Vector2 in [Vector2(-14, -60), Vector2(14, -60), Vector2(-14, -70), Vector2(14, -70)]:
				_spawn_sector_crate("cryo_canister", point, 110)
			_make_sector_device("gene_pod", 0, -65, Color("#38f2af"))


func _make_sector_device(kind: String, x: float, z: float, color: Color) -> Dictionary:
	var zone: Dictionary = {
		"id": _alloc_id(), "kind": kind, "owner_id": "", "x": x, "z": z, "radius": 2.8,
		"angle": 0.0, "arc": TAU, "length": 0.0, "width": 0.0,
		"timer": 0.0, "duration": 16.0, "tick_timer": 0.0, "progress": 0.0,
		"damage": 0.0, "evolved": false, "color": color,
	}
	zones.append(zone)
	return zone


func _spawn_sector_crate(kind: String, pos: Vector2, hp: float, coin_value: float = 10.0) -> void:
	crates.append({"id": _alloc_id(), "kind": kind, "x": pos.x, "z": pos.y,
		"radius": 0.95, "hp": hp, "hurt_flash": 0.0, "coin_value": coin_value})


# Returns whether a single-use device has been consumed.
func _update_sector_device(z: Dictionary, dt: float) -> bool:
	if boss_arena_active:
		return false
	var kind: String = str(z["kind"])
	var point := Vector2(float(z["x"]), float(z["z"]))
	var radius: float = float(z["radius"])
	if kind == "auto_turret" and float(z["timer"]) > 0.0:
		z["timer"] = maxf(0.0, float(z["timer"]) - dt)
		z["tick_timer"] = float(z["tick_timer"]) - dt
		if float(z["tick_timer"]) <= 0.0:
			z["tick_timer"] = 0.22
			var target: Dictionary = _find_nearest_enemy(point.x, point.y, 15.0, false)
			if not target.is_empty():
				var owner: Dictionary = get_player(str(z["owner_id"]))
				if owner.is_empty():
					owner = _first_alive_player()
				_fire_sector_round(owner, target, point, "turret_round", 330.0, 38.0, Color("#ff9f1c"))
				if tutorial_director != null:
					tutorial_director.on_event("turret_fire")
		return false

	var occupant: Dictionary = {}
	for p in players:
		if bool(p["dead"]) or point.distance_to(Vector2(float(p["x"]), float(p["z"]))) > radius:
			continue
		if kind == "jump_pad":
			if float(p["jump_pad_cd"]) <= 0.0:
				var dest: Vector2 = z["destination"]
				p["x"] = dest.x
				p["z"] = dest.y
				p["y"] = 0.15
				p["vy"] = 8.5
				p["jump_pad_cd"] = 3.5
				p["invuln_timer"] = maxf(float(p["invuln_timer"]), 0.6)
				if tutorial_director != null:
					tutorial_director.on_event("jump_pad")
				fx_queue.append({"type": "ring_pulse", "x": point.x, "z": point.y, "radius": radius,
					"color": z["color"], "duration": 0.35})
		else:
			occupant = p
			break
	if kind == "jump_pad":
		return false
	if occupant.is_empty():
		z["progress"] = maxf(0.0, float(z["progress"]) - dt * 0.5)
		return false
	z["progress"] = minf(1.0, float(z["progress"]) + dt / 1.8)
	if float(z["progress"]) < 1.0:
		return false
	fx_queue.append({"type": "sfx", "sound": "evolve"})
	if kind == "auto_turret":
		z["progress"] = 0.0
		z["timer"] = 16.0
		z["tick_timer"] = 0.0
		z["owner_id"] = str(occupant["id"])
		return false
	for ally in players:
		ally["gene_boost"] = true
		recompute_player_stats(ally)
		var hp_cap: float = float(ally["stats"]["max_hp"])
		if not bool(ally["dead"]):
			ally["hp"] = minf(hp_cap, float(ally["hp"]) + hp_cap * 0.35)
	fx_queue.append({"type": "banner", "text": "基因强化完成", "subtext": "全队最大生命 +180，技能急速 +12。", "tone": "evolve"})
	return true


func _fire_sector_round(owner: Dictionary, target: Dictionary, origin: Vector2, style: String, damage: float, speed: float, color: Color) -> void:
	var direction: Vector2 = origin.direction_to(Vector2(float(target["x"]), float(target["z"])))
	projectiles.append({
		"id": _alloc_id(), "owner_id": str(owner["id"]), "weapon_id": "", "style": style,
		"x": origin.x, "y": 0.8, "z": origin.y, "vx": direction.x * speed, "vz": direction.y * speed,
		"radius": 0.35, "damage": damage * float(owner["stats"]["damage_mul"]), "is_crit": false,
		"pierce": 1, "hit_ids": {}, "ttl": 0.85, "max_ttl": 0.85, "evolved": false,
		"color": color, "return_to_owner": false, "returning": false,
		"explode_radius": 0.0, "leaves_feather": false, "level": 1,
	})


func _apply_sanctum_support() -> void:
	var owner: Dictionary = _first_alive_player()
	var targets: Array[Dictionary] = []
	for enemy in enemies:
		if bool(enemy["is_boss"]) or str(enemy["kind"]) == "boss_pillar":
			targets.append(enemy)
	if targets.is_empty():
		return
	match map_id:
		"warehouse":
			for p in players:
				if not bool(p["dead"]):
					_grant_shield(p, 260.0)
			for enemy in targets:
				if bool(enemy["is_boss"]):
					fx_queue.append({"type": "orbital_sky_beam", "x": float(enemy["x"]), "z": float(enemy["z"]),
						"radius": 5.0, "evolved": true, "duration": 0.55})
					_damage_enemy(enemy, 850.0 * float(owner["stats"]["damage_mul"]), owner, {}, false)
					break
		"outskirts":
			for i in range(4):
				var target: Dictionary = targets[i % targets.size()]
				var origin := Vector2(float(target["x"]), float(target["z"]))
				origin += Vector2.from_angle(float(i) * PI / 2.0) * 5.0
				_fire_sector_round(owner, target, origin, "rpg_shell", 540.0, 28.0, Color("#ff4fd8"))
		"lab":
			for enemy in targets:
				if bool(enemy["is_boss"]):
					enemy["frost_slow"] = 1.8
			fx_queue.append({"type": "ring_pulse", "x": boss_arena_x, "z": boss_arena_z, "radius": boss_arena_radius,
				"color": Color("#4deeea"), "duration": 0.65})
	fx_queue.append({"type": "sfx", "sound": "explosion"})


func _spawn_sector_garrison(north: bool) -> void:
	var exclusive: Array = GameCatalog.MAPS[map_id]["exclusive_mobs"]
	var centers: Array[Vector2] = [Vector2(-30, -58), Vector2(30, -58)]
	if not north:
		centers = [Vector2(61, -24), Vector2(65, 25), Vector2(70, 11)]
	for group in range(centers.size()):
		for slot in range(2):
			var offset := Vector2(0.0, float(slot) * 2.0)
			var point: Vector2 = centers[group] + offset
			var member: Dictionary = _spawn_enemy_at(str(exclusive[group % exclusive.size()]), point.x, point.y)
			member["sector_garrison"] = true


func _update_enemy_tethers(dt: float) -> Dictionary:
	var linked: Dictionary = {}
	for source in enemies:
		if str(source["kind"]) != "bio_tether":
			continue
		source["tether_target_id"] = 0
		if float(source["freeze_timer"]) > 0.0 or float(source["stun_timer"]) > 0.0 or float(source["y"]) > 0.2:
			continue
		var ally: Dictionary = {}
		var best_hp: float = 0.0
		for candidate in enemies:
			var hp: float = float(candidate["hp"])
			var kind: String = str(candidate["kind"])
			if hp <= best_hp or kind == "bio_tether" or kind == "boss_pillar":
				continue
			if hypot_xz(float(candidate["x"]) - float(source["x"]), float(candidate["z"]) - float(source["z"])) <= 8.5:
				ally = candidate
				best_hp = hp
		if not ally.is_empty():
			var id: int = int(ally["id"])
			source["tether_target_id"] = id
			linked[id] = ally
	for ally: Dictionary in linked.values():
		var hp_cap: float = float(ally["max_hp"])
		ally["hp"] = minf(hp_cap, float(ally["hp"]) + hp_cap * 0.035 * dt)
	return linked


func _spawn_enemy_hazard(kind: String, pos: Vector2, radius: float, duration: float, damage: float, color: Color,
		angle: float = 0.0, arc: float = TAU, length: float = 0.0, width: float = 0.0) -> void:
	zones.append({
		"id": _alloc_id(), "kind": kind, "owner_id": "", "x": pos.x, "z": pos.y, "radius": radius,
		"angle": angle, "arc": arc, "length": length, "width": width,
		"timer": duration, "duration": duration, "tick_timer": 0.0, "progress": 0.0,
		"damage": damage, "evolved": false, "color": color,
	})


func _is_on_acid(player: Dictionary, acid: Dictionary) -> bool:
	return float(player["y"]) <= 0.90 and hypot_xz(
		float(player["x"]) - float(acid["x"]), float(player["z"]) - float(acid["z"])
	) <= float(acid["radius"])


func _move_sector_enemy(enemy: Dictionary, velocity: Vector2, dt: float) -> void:
	enemy["vx"] = velocity.x
	enemy["vz"] = velocity.y
	enemy["x"] = float(enemy["x"]) + velocity.x * dt
	enemy["z"] = float(enemy["z"]) + velocity.y * dt


func _update_exclusive_mob(e: Dictionary, player: Dictionary, direction: Vector2, distance: float, dt: float, speed_mul: float) -> void:
	var kind: String = str(e["kind"])
	var pos := Vector2(float(e["x"]), float(e["z"]))
	var target_pos := Vector2(float(player["x"]), float(player["z"]))
	var speed: float = float(e["speed"]) * speed_mul
	e["attack_timer"] = float(e["attack_timer"]) - dt
	var ready: bool = float(e["attack_timer"]) <= 0.0
	match kind:
		"cargo_bulldozer":
			var state: String = str(e["boss_state"])
			if state == "dozer_windup" or state == "dozer_charge":
				e["boss_state_timer"] = float(e["boss_state_timer"]) - dt
				var forward := Vector2(float(e["boss_target_x"]), float(e["boss_target_z"]))
				if state == "dozer_windup":
					if float(e["boss_state_timer"]) <= 0.0:
						e["boss_state"] = "dozer_charge"
						e["boss_state_timer"] = 0.45
				else:
					_move_sector_enemy(e, forward * 16.5, dt)
					if float(e["boss_state_timer"]) <= 0.0:
						e["boss_state"] = "chase"
				return
			if ready and distance < 10.5:
				e["attack_timer"] = 4.2
				e["boss_state"] = "dozer_windup"
				e["boss_state_timer"] = 0.55
				e["boss_target_x"] = direction.x
				e["boss_target_z"] = direction.y
				_move_sector_enemy(e, direction, 0.0)
				_spawn_enemy_hazard("boss_line", pos + direction * 3.75, 0.0, 0.55, 0.0, Color("#ff9f1c"), direction.angle(), 0.0, 7.5, 1.85)
				return
		"mortar_crab":
			if ready and distance < 14.5:
				e["attack_timer"] = 3.2
				var prediction := Vector2(float(player["vx"]), float(player["vz"])) * 0.20
				var landing: Vector2 = _nearest_unlocked_point(target_pos + prediction, 2.2)
				_spawn_enemy_hazard("mortar_shell", landing, 2.6, 1.05, float(e["contact_damage"]) * 1.35, Color("#ff465d"))
			if distance < 14.5:
				var drift: Vector2 = direction.orthogonal() * sin(elapsed_time * 1.7 + float(e["id"]))
				if distance < 7.0:
					drift -= direction
				_move_sector_enemy(e, drift.limit_length() * speed, dt)
				return
		"neon_stalker":
			if str(e["boss_state"]) == "blink_windup":
				e["boss_state_timer"] = float(e["boss_state_timer"]) - dt
				if float(e["boss_state_timer"]) <= 0.0:
					e["boss_state"] = "chase"
					for victim in players:
						if str(victim["id"]) == str(e["blink_target"]) and not bool(victim["dead"]) and float(victim["y"]) <= 0.90:
							if pos.distance_to(Vector2(float(victim["x"]), float(victim["z"]))) <= 3.0:
								_damage_player(victim, float(e["contact_damage"]) * 1.15)
								victim["invuln_timer"] = maxf(float(victim["invuln_timer"]), 0.32)
							break
				return
			if ready and distance < 8.5 and _try_stalker_blink(e, player, pos, target_pos):
				return
		"coin_snatcher":
			if int(e.get("stolen_credits", 0)) == 0 and distance <= float(e["radius"]) + float(player["radius"]) and float(player["y"]) <= 0.90:
				var stolen: int = mini(15, int(player["credits"]))
				if stolen > 0:
					player["credits"] = int(player["credits"]) - stolen
					e["stolen_credits"] = stolen
					e["escape_timer"] = 9.0
					fx_queue.append({"type": "damage_text", "x": target_pos.x, "y": 1.7, "z": target_pos.y, "amount": stolen,
						"is_crit": false, "is_heal": false, "is_hurt": true, "label": "-%d 搜卡币!" % stolen})
			if int(e.get("stolen_credits", 0)) > 0:
				var retreat: Vector2 = -direction if not direction.is_zero_approx() else Vector2.RIGHT
				_move_sector_enemy(e, retreat.rotated(sin(elapsed_time * 3.0 + float(e["id"])) * 0.7) * speed * 1.35, dt)
				return
		"bio_tether":
			if distance <= 10.0:
				var drift: Vector2 = -direction if distance < 7.0 else direction.orthogonal() * 0.42
				_move_sector_enemy(e, drift * speed, dt)
				return
	_move_sector_enemy(e, direction * speed, dt)


func _try_stalker_blink(e: Dictionary, player: Dictionary, origin: Vector2, target: Vector2) -> bool:
	var back := -Vector2(float(player["facing_x"]), float(player["facing_z"])).normalized()
	if back.is_zero_approx():
		back = target.direction_to(origin)
	if back.is_zero_approx():
		back = Vector2.LEFT
	var side: float = -1.0 if rng.randf() < 0.50 else 1.0
	var radius: float = float(e["radius"])
	var landing: Vector2 = target + back.rotated(side * 0.44) * 2.2
	if not is_point_in_unlocked_bounds(landing.x, landing.y) or _point_hits_obstacle(landing.x, landing.y, radius):
		landing = target + back.rotated(-side * 0.44) * 2.2
		if not is_point_in_unlocked_bounds(landing.x, landing.y) or _point_hits_obstacle(landing.x, landing.y, radius):
			e["attack_timer"] = 0.5
			return false
	fx_queue.append({"type": "particles", "x": origin.x, "y": 0.8, "z": origin.y,
		"color": Color("#ff4fd8"), "count": 16, "speed": 7.0})
	e["x"] = landing.x
	e["z"] = landing.y
	e["vx"] = 0.0
	e["vz"] = 0.0
	e["attack_timer"] = 4.0
	e["boss_state"] = "blink_windup"
	var windup: float = 0.65 if _uses_tactical_curve() else 0.35
	e["boss_state_timer"] = windup
	if _uses_tactical_curve():
		# Let the enemy resolve the actual strike, so killing/interrupting it
		# before the marker closes remains a valid answer. No duplicate damage.
		_spawn_enemy_hazard("boss_circle", landing, 3.0, windup, 0.0, Color("#ff527e"))
	e["blink_target"] = str(player["id"])
	return true


func _update_sector_elite(e: Dictionary, direction: Vector2, distance: float, dt: float, speed_mul: float) -> void:
	e["attack_timer"] = float(e["attack_timer"]) - dt
	var kind: String = str(e["kind"])
	if str(e["boss_state"]) == "elite_windup":
		e["boss_state_timer"] = float(e["boss_state_timer"]) - dt
		if float(e["boss_state_timer"]) <= 0.0:
			e["boss_state"] = "chase"
		return
	if float(e["attack_timer"]) > 0.0 or distance > 14.5:
		_move_sector_enemy(e, direction * float(e["speed"]) * speed_mul, dt)
		return
	var pos := Vector2(float(e["x"]), float(e["z"]))
	var damage: float = float(e["contact_damage"])
	var angle: float = direction.angle()
	match kind:
		"gate_loader_mech":
			e["attack_timer"] = 5.2
			e["boss_state"] = "elite_windup"
			e["boss_state_timer"] = 0.78
			for offset in range(-1, 2):
				var wave: float = angle + deg_to_rad(float(offset) * 28.0)
				var center: Vector2 = pos + Vector2.from_angle(wave) * 6.2
				_spawn_enemy_hazard("boss_line", center, 0.0, 0.78, damage * 1.25, Color("#ff9f1c"), wave, 0.0, 12.4, 1.55)
		"syndicate_enforcer":
			e["attack_timer"] = 6.5
			e["enforcer_shield_timer"] = 2.2
			_spawn_elite_escorts("coin_snatcher", pos, direction)
		"mutant_matriarch":
			e["attack_timer"] = 5.8
			e["boss_state"] = "elite_windup"
			e["boss_state_timer"] = 0.85
			_spawn_enemy_hazard("boss_cone", pos, 10.0, 0.85, damage * 1.15, Color("#80ff72"), angle, deg_to_rad(76.0))
			_spawn_elite_escorts("baneling", pos, direction)


func _spawn_elite_escorts(kind: String, origin: Vector2, direction: Vector2) -> void:
	for side: float in [-1.0, 1.0]:
		var position: Vector2 = origin + direction.orthogonal() * side * 2.7
		_spawn_enemy_at(kind, position.x, position.y)


func _map_enemy_accent(kind: String, fallback: Color) -> Color:
	return Color(GameCatalog.get_map_enemy_profile(map_id, kind).get("accent", fallback))


func skip_tutorial_step() -> void:
	if tutorial_director != null:
		tutorial_director.skip_current_step()
