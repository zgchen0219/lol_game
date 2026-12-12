class_name TutorialDirector
extends RefCounted

enum Step { MOVE_AND_SHOOT, AIM_AND_CRATES, LEVEL_AND_SKILLS, INTERACT_FACILITIES, YUUMI_EVENT, GATEKEEPER_AND_EVOLVE, MINI_BOSS, COMPLETED }

const TOTAL_STEPS: int = 7
const WAYPOINT := Vector2(0, 4)
const SUPPLY := Vector2(-6, -2)
const BARREL := Vector2(6, -2)
const YUUMI := Vector2(0, -24)
const ACCESS_CARD := Vector2(0, -54)
const BOSS_ENTRY := Vector2(0, -58)
const FACILITIES: Array[Dictionary] = [
	{"kind": "healing_beacon", "point": Vector2(-18, 0), "title": "治疗信标", "desc": "受伤后走进绿圈回血", "color": Color("#38f2af"), "group": 0},
	{"kind": "map_device", "point": Vector2(-14, -16), "title": "轨道激光塔", "desc": "踩蓝圈启动扫射", "color": Color("#38bdf8"), "group": 1},
	{"kind": "gamble_slot", "point": Vector2(14, -16), "title": "幸运老虎机", "desc": "在圈内停留，花 40 搜卡币摇奖", "color": Color("#ffe066"), "group": 2},
	{"kind": "cursed_shrine", "point": Vector2(18, 0), "title": "诅咒祭坛", "desc": "在红圈停留，献祭生命换强化", "color": Color("#ff667c"), "group": 3},
	{"kind": "jump_pad", "point": Vector2(12, 12), "title": "战术跳板", "desc": "踩踏跃迁到自动炮台旁", "color": Color("#c77dff"), "group": 4},
	{"kind": "auto_turret", "point": Vector2(2, -12), "title": "自动炮台", "desc": "落地后留在圈内，观察炮台开火", "color": Color("#ffb45c"), "group": 4},
]
const TITLES: Array[String] = ["移动与自动射击", "手动瞄准与补给", "选卡与英雄技能", "交互设施",
	"悠米花瓶挑战", "精英破门与超武", "终局演练", "训练通关"]

var current_step: Step = Step.MOVE_AND_SHOOT
var facility_sub: int = 0
var _world_ref: WeakRef
var _world: SimWorld:
	get:
		return _world_ref.get_ref() as SimWorld
var _events: Dictionary = {}
var _transition: float = -1.0
var _target_kills: int = 0
var _skill_stage: int = 0
var _boss: Dictionary = {}
var _pillar: Dictionary = {}
var _gatekeeper: Dictionary = {}
var _boss_time: float = 0.0


func _init(world: SimWorld) -> void:
	_world_ref = weakref(world)


func build_layout() -> void:
	_world.zones.clear()
	_world.crates.clear()
	# Keep the perimeter, gates and a few side containers; clear the walking routes.
	for index in range(_world.obstacles.size() - 1, -1, -1):
		var obstacle: Dictionary = _world.obstacles[index]
		var theme: String = str(obstacle["theme"])
		if theme == "crane_pylon" or (theme == "shipping_container" and absf(float(obstacle["z"])) < 15.0):
			_world.obstacles.remove_at(index)
	var player: Dictionary = _world.players[0]
	player["x"] = 0.0
	player["z"] = 14.0
	for facility in FACILITIES:
		var point: Vector2 = facility["point"]
		var kind: String = str(facility["kind"])
		var zone: Dictionary = _world._make_sector_device(kind, point.x, point.y, Color(facility["color"]))
		zone["tutorial_facility"] = int(facility["group"])
		zone["progress"] = 1.0 if kind in ["map_device", "healing_beacon", "auto_turret"] else 0.0
		if kind == "jump_pad":
			zone["destination"] = Vector2(0, -12)
	_enter_step(Step.MOVE_AND_SHOOT)


func get_exp_cap() -> int:
	if current_step < Step.LEVEL_AND_SKILLS:
		return 1
	if current_step == Step.LEVEL_AND_SKILLS:
		return 3 if _skill_stage == 0 else 6
	return 0


func is_zone_enabled(zone: Dictionary) -> bool:
	if str(zone["kind"]) == "tutorial_waypoint":
		return false
	if not zone.has("tutorial_facility"):
		return true
	if current_step != Step.INTERACT_FACILITIES:
		return false
	var kind: String = str(zone["kind"])
	if kind == "map_device" and float(zone["timer"]) > 0.0:
		return true
	if kind == "jump_pad" and _seen("jump_pad"):
		return false
	if kind == "auto_turret" and not _seen("jump_pad"):
		return false
	return int(zone["tutorial_facility"]) == facility_sub


func step(dt: float, _inputs: Dictionary) -> void:
	if current_step == Step.COMPLETED:
		return
	if _transition >= 0.0:
		_transition -= dt
		if _transition <= 0.0:
			_advance()
		return
	var player: Dictionary = _world.players[0]
	var position := Vector2(float(player["x"]), float(player["z"]))
	var modal_open: bool = not (player["modals"] as Array).is_empty()
	match current_step:
		Step.MOVE_AND_SHOOT:
			if position.distance_to(WAYPOINT) <= 3.2:
				_events["waypoint"] = true
			if _seen("waypoint") and _target_kills >= 3:
				for offset: float in [-0.65, 0.0, 0.65]:
					_world.spawn_pickup("exp_large", position.x + offset, position.y, 28.0)
				_schedule_advance()
		Step.AIM_AND_CRATES:
			if _seen("aim_changed") and _seen("supply_crate") and _seen("explosive_barrel"):
				_schedule_advance()
		Step.LEVEL_AND_SKILLS:
			if _skill_stage == 0 and _seen("cast_e") and not modal_open:
				_skill_stage = 1
				_grant_to_level(player, 6)
				_spawn_targets(Vector2(0, -8), 5, 60)
				_announce("终极技能已解锁", "选完强化卡后按 [R] 发射巨型飞弹。")
			elif _skill_stage == 1 and _seen("cast_r") and not modal_open:
				_schedule_advance()
		Step.INTERACT_FACILITIES:
			_update_facilities(modal_open)
		Step.YUUMI_EVENT:
			if _seen("vases_complete") and not modal_open:
				_schedule_advance()
		Step.GATEKEEPER_AND_EVOLVE:
			var signature: Dictionary = _world._find_weapon_slot(player, _signature_weapon())
			if _seen("gatekeeper") and _seen("access_card") and bool(signature.get("evolved", false)) and not modal_open:
				_schedule_advance()
		Step.MINI_BOSS:
			_update_boss(position, dt)


func on_event(event: String, payload: Dictionary = {}) -> void:
	match event:
		"crate_broken":
			var kind: String = str(payload["kind"])
			if current_step == Step.AIM_AND_CRATES and kind in ["explosive_barrel", "supply_crate"]:
				_events[kind] = true
				var x: float = float(payload["x"])
				var z: float = float(payload["z"])
				_world.spawn_pickup("health_pack", x - 0.6, z, 220.0)
				_world.spawn_pickup("magnet_orb", x + 0.6, z, 1.0)
		"enemy_defeated":
			if current_step == Step.MOVE_AND_SHOOT and bool(payload.get("tutorial_target", false)):
				_target_kills += 1
			if str(payload.get("unlock_gate_id", "")) == "gate_tier2":
				_events["gatekeeper"] = true
				_announce("北翼激光门已解除", "穿过北门，拾取金色权限卡并选择超武进化。")
			if current_step == Step.MINI_BOSS:
				if str(payload["kind"]) == "boss_pillar":
					_events["pillar_broken"] = true
				elif bool(payload.get("tutorial_boss", false)):
					_events["boss_defeated"] = true
		"vases_expired":
			_place_yuumi_zone()
			_announce("可以重试悠米挑战", "返回蓝圈重新开始，或跳过本步。")
		"jump_pad":
			_events[event] = true
			_spawn_targets(Vector2(2, -20), 3, 210)
		"gamble_slot":
			_events[event] = true
			_announce("幸运老虎机获奖", "本次花费 40 搜卡币，获得 80 搜卡币。")
		"cast_e", "cast_r":
			if current_step == Step.LEVEL_AND_SKILLS:
				_events[event] = true
		_:
			_events[event] = true


func skip_current_step() -> void:
	if current_step == Step.COMPLETED:
		return
	var player: Dictionary = _world.players[0]
	if current_step == Step.LEVEL_AND_SKILLS:
		_skill_stage = 1
		_grant_to_level(player, 6)
	if current_step == Step.GATEKEEPER_AND_EVOLVE:
		_world._set_gate_open("gate_tier2")
		_prepare_evolution(player)
		var signature: Dictionary = _world._find_weapon_slot(player, _signature_weapon())
		signature["evolved"] = true
	_remove_pending_cards(player)
	_advance()


func start_vase_challenge(center: Vector2, owner: String) -> void:
	_world.active_yuumi_quest = {"kind": "vases", "owner_id": owner, "last_actor_id": owner,
		"timer": 60.0, "max_timer": 60.0, "cx": center.x, "cz": center.y}
	for offset: Vector2 in [Vector2(-5, -3), Vector2(0, -7), Vector2(5, -3)]:
		_world._spawn_sector_crate("yuumi_vase", center + offset, 80.0)
	_announce("打碎 3 个花瓶", "按 [C] 切换手动瞄准，完成后选择悠米强化。")


func boss_damage_floor(boss: Dictionary) -> float:
	if _seen("warning") and _seen("pillar_broken"):
		return 0.0
	return float(boss["max_hp"]) * 0.60


func _schedule_advance() -> void:
	_transition = 0.45


func _advance() -> void:
	_enter_step((int(current_step) + 1) as Step)


func _enter_step(next: Step) -> void:
	current_step = next
	_transition = -1.0
	_events.clear()
	_world.enemies.clear()
	_world.projectiles.clear()
	_world.active_yuumi_quest = {}
	_world.crates.clear()
	for index in range(_world.zones.size() - 1, -1, -1):
		if not _world.zones[index].has("tutorial_facility"):
			_world.zones.remove_at(index)
	var player: Dictionary = _world.players[0]
	match current_step:
		Step.MOVE_AND_SHOOT:
			var ring: Dictionary = _world._make_sector_device("tutorial_waypoint", WAYPOINT.x, WAYPOINT.y, Color("#38bdf8"))
			ring["radius"] = 3.2
			_spawn_targets(Vector2(0, 8), 3, 55)
		Step.AIM_AND_CRATES:
			_world._spawn_sector_crate("supply_crate", SUPPLY, 70)
			_world._spawn_sector_crate("explosive_barrel", BARREL, 70)
			_spawn_targets(Vector2(6, -5), 4, 55)
		Step.LEVEL_AND_SKILLS:
			_skill_stage = 0
			player["credits"] = maxi(100, int(player["credits"]))
			_grant_to_level(player, 3)
		Step.INTERACT_FACILITIES:
			_enter_facility(0)
		Step.YUUMI_EVENT:
			_place_yuumi_zone()
		Step.GATEKEEPER_AND_EVOLVE:
			_prepare_evolution(player)
			_world._spawn_gatekeeper("gate_tier2", 0, -37)
			_gatekeeper = _world.enemies.back()
			_gatekeeper["hp"] = 650.0
			_gatekeeper["max_hp"] = 650.0
		Step.MINI_BOSS:
			_boss = {}
			_pillar = {}
			_boss_time = 0.0
		Step.COMPLETED:
			_remove_pending_cards(player)
			_world.outcome = "victory"
			_announce("🎓 幻灵新兵训练通关！", "全部机制已掌握！")
			return
	_announce("新兵训练 · " + TITLES[int(current_step)], str(get_step_summary()["hint"]))


func _enter_facility(index: int) -> void:
	facility_sub = index
	var player: Dictionary = _world.players[0]
	match index:
		0:
			player["hp"] = float(player["stats"]["max_hp"]) * 0.62
		1:
			_spawn_targets(Vector2(-10, -20), 5, 120)
		2:
			player["credits"] = maxi(60, int(player["credits"]))


func _update_facilities(modal_open: bool) -> void:
	var done: bool = false
	match facility_sub:
		0:
			done = _seen("healing_beacon")
		1:
			done = _seen("map_device")
		2:
			done = _seen("gamble_slot")
		3:
			done = _seen("cursed_shrine") and not modal_open
		4:
			if _seen("jump_pad") and _seen("turret_fire"):
				_schedule_advance()
			elif _seen("jump_pad") and _world.enemies.is_empty():
				_spawn_targets(Vector2(2, -20), 3, 210)
			return
	if done:
		_enter_facility(facility_sub + 1)
		_announce(str(FACILITIES[facility_sub]["title"]), str(get_step_summary()["hint"]))


func _update_boss(position: Vector2, dt: float) -> void:
	if _seen("boss_defeated"):
		_schedule_advance()
		return
	if _boss.is_empty():
		if position.distance_to(BOSS_ENTRY) > 4.0:
			return
		_boss = _world._spawn_enemy_at("boss_sovereign", 0.0, -64.0)
		_boss["name"] = "原初统帅 · 亚托克斯 [训练投影]"
		_boss["is_boss"] = true
		_boss["tutorial_boss"] = true
		_boss["hp"] = 2400.0
		_boss["max_hp"] = 2400.0
		_boss["contact_damage"] = float(GameCatalog.ENEMIES["boss_sovereign"]["contact_damage"]) * 0.45
		_announce("挑战训练投影", "留意脚下红圈，出现后立刻走出范围。")
	_boss_time += dt
	if not _seen("warning") and _boss_time >= 1.5:
		_events["warning"] = true
		_world._spawn_enemy_hazard("boss_circle", position, 4.0, 1.25, float(_boss["contact_damage"]), Color("#ff4757"))
		_announce("危险预警", "离开红圈，避开训练投影的落地攻击。")
	if _seen("warning") and _pillar.is_empty() and float(_boss["hp"]) <= boss_damage_floor(_boss):
		_pillar = _world._spawn_enemy_at("boss_pillar", 6.0, -64.0)
		_pillar["hp"] = 450.0
		_pillar["max_hp"] = 450.0
		_announce("深渊剑柱正在支援投影", "按 [C] 切换手动瞄准，先拆剑柱，再击败投影。")


func _prepare_evolution(player: Dictionary) -> void:
	var wid: String = _signature_weapon()
	var weapon: Dictionary = _world._find_weapon_slot(player, wid)
	weapon["level"] = 5
	var passive: String = str(GameCatalog.WEAPONS[wid]["paired_passive"])
	if _world.get_passive_level(player, passive) < 1:
		var passives: Array = player["passives"]
		if passives.size() >= SimWorld.MAX_PASSIVE_SLOTS:
			passives.pop_back()
		passives.append({"id": passive, "level": 1})
	_world.recompute_player_stats(player)


func _signature_weapon() -> String:
	return str(GameCatalog.CHAMPIONS["jinx"]["signature_weapon"])


func _grant_to_level(player: Dictionary, level: int) -> void:
	while int(player["level"]) < level:
		_world.grant_player_exp(player, float(player["exp_to_next"]) - float(player["exp"]) + 0.001)


func _remove_pending_cards(player: Dictionary) -> void:
	(player["modals"] as Array).clear()
	player["queued_levels"] = 0
	player["locked_choice"] = {}


func _place_yuumi_zone() -> void:
	var signal_zone: Dictionary = _world._make_sector_device("yuumi_zone", YUUMI.x, YUUMI.y, Color("#4deeea"))
	signal_zone["timer"] = 999999.0
	signal_zone["duration"] = 999999.0


func _spawn_targets(center: Vector2, count: int, hp: float) -> void:
	for i in range(count):
		var target: Vector2 = center + Vector2(float(i) - float(count - 1) * 0.5, float(i % 2)) * 2.0
		var enemy: Dictionary = _world._spawn_enemy_at("swarmling", target.x, target.y)
		enemy["hp"] = hp
		enemy["max_hp"] = hp
		enemy["speed"] = 0.65
		enemy["contact_damage"] = 18.0
		enemy["exp_reward"] = 8.0
		enemy["tutorial_target"] = true


func _announce(title: String, hint: String) -> void:
	_world.fx_queue.append({"type": "banner", "text": title, "subtext": hint, "tone": "info"})


func _seen(event: String) -> bool:
	return bool(_events.get(event, false))


func get_step_summary() -> Dictionary:
	var hint: String = ""
	var phase: int = 1
	match current_step:
		Step.MOVE_AND_SHOOT:
			hint = "用 WASD 走进蓝圈。武器自动射击，已击倒 %d/3。" % _target_kills
		Step.AIM_AND_CRATES:
			hint = "按 [C] 切换瞄准，打爆木箱和红油桶。"
		Step.LEVEL_AND_SKILLS:
			phase = 2
			var modal_open: bool = not (_world.players[0]["modals"] as Array).is_empty()
			if modal_open:
				hint = "按 [1/2/3] 选卡，也可以用 [F] 换卡或锁卡。"
			else:
				hint = "按 [E] 布置三枚夹子。" if _skill_stage == 0 else "按 [R] 朝目标发射巨型飞弹。"
		Step.INTERACT_FACILITIES:
			phase = 3
			var active: Dictionary = FACILITIES[facility_sub]
			if facility_sub == 4 and _seen("jump_pad"):
				active = FACILITIES[5]
			hint = "%d/5 · %s" % [facility_sub + 1, str(active["desc"])]
			if facility_sub == 3 and _seen("cursed_shrine"):
				hint = "选择一项祭坛送出的悠米强化。"
		Step.YUUMI_EVENT:
			phase = 3
			hint = "踩蓝圈挑战花瓶。正式局的卑尔维斯试炼需守点 12 秒，可得超武进化卡。"
			if not _world.active_yuumi_quest.is_empty():
				hint = "按 [C] 手动点射花瓶 · 剩 %d 个 · %.0f 秒" % [_world._count_yuumi_vases(), float(_world.active_yuumi_quest["timer"])]
			elif _seen("vases_complete"):
				hint = "选择一项悠米强化。"
		Step.GATEKEEPER_AND_EVOLVE:
			phase = 4
			hint = "击败北门守门精英。金克丝主武器已升满并配齐被动。"
			if _seen("gatekeeper"):
				hint = "拾取北门后的金色权限卡，选择超武进化。"
		Step.MINI_BOSS:
			phase = 4
			hint = "穿过北门进入演练场，留意脚下的红圈。"
			if not _boss.is_empty():
				hint = "走出红色预警，继续攻击训练投影。"
			if not _pillar.is_empty() and not _seen("pillar_broken"):
				hint = "按 [C] 手动集火剑柱，解除投影保护。"
			elif _seen("pillar_broken"):
				hint = "剑柱已拆，集中火力击败训练投影。"
		Step.COMPLETED:
			phase = 4
			hint = "已完成所有训练步骤。"
	return {"step": int(current_step), "total": TOTAL_STEPS, "phase": phase, "title": TITLES[int(current_step)],
		"hint": hint, "can_skip": current_step != Step.COMPLETED}


func get_guide_objective() -> Dictionary:
	var summary: Dictionary = get_step_summary()
	var progress: float = float(current_step) / float(TOTAL_STEPS)
	if current_step == Step.INTERACT_FACILITIES:
		progress += float(facility_sub) / float(TOTAL_STEPS * 5)
	var guide: Dictionary = {"kind": "tutorial",
		"title": "🎓 新兵训练 (%d/%d) · %s" % [mini(int(current_step) + 1, TOTAL_STEPS), TOTAL_STEPS, str(summary["title"])],
		"detail": str(summary["hint"]), "progress": progress, "phase": int(summary["phase"]),
		"has_target": false, "target_x": 0.0, "target_z": 0.0}
	for marker in get_world_callouts():
		if bool(marker["highlight"]):
			guide["has_target"] = true
			guide["target_x"] = float(marker["x"])
			guide["target_z"] = float(marker["z"])
			break
	return guide


func get_world_callouts() -> Array[Dictionary]:
	var markers: Array[Dictionary] = []
	match current_step:
		Step.MOVE_AND_SHOOT:
			if not _seen("waypoint"):
				markers.append(_marker(WAYPOINT, "移动打卡", "用 WASD 进入蓝圈", Color("#38bdf8"), true))
			elif not _world.enemies.is_empty():
				markers.append(_marker(_point(_world.enemies[0]), "射击目标", "靠近后武器会自动开火", Color("#38bdf8"), true))
		Step.AIM_AND_CRATES:
			if not _seen("supply_crate"):
				markers.append(_marker(SUPPLY, "木质补给箱", "瞄准打碎，补充经验与补给", Color("#ffe066"), true))
			if not _seen("explosive_barrel"):
				markers.append(_marker(BARREL, "高爆红油桶", "按 [C] 手动点爆，炸开周围靶子", Color("#ff667c"), _seen("supply_crate")))
		Step.INTERACT_FACILITIES:
			for facility in FACILITIES:
				var kind: String = str(facility["kind"])
				if (kind == "cursed_shrine" or kind == "jump_pad") and _seen(kind):
					continue
				var point: Vector2 = facility["point"]
				var highlight: bool = int(facility["group"]) == facility_sub
				if kind == "auto_turret":
					highlight = highlight and _seen("jump_pad")
				markers.append(_marker(point, str(facility["title"]), str(facility["desc"]), Color(facility["color"]), highlight))
		Step.YUUMI_EVENT:
			if not _world.active_yuumi_quest.is_empty():
				for crate in _world.crates:
					if str(crate["kind"]) == "yuumi_vase":
						markers.append(_marker(_point(crate), "悠米花瓶", "用手动瞄准打碎", Color("#4deeea"), markers.is_empty()))
			elif not _seen("vases_complete"):
				markers.append(_marker(YUUMI, "悠米挑战信标", "在蓝圈内停留，开启花瓶挑战", Color("#4deeea"), true))
		Step.GATEKEEPER_AND_EVOLVE:
			if not _seen("gatekeeper") and not _gatekeeper.is_empty():
				markers.append(_marker(_point(_gatekeeper), "北翼守门精英", "击败即可解除激光封锁", Color("#ff8e66"), true))
			elif not _seen("access_card"):
				markers.append(_marker(ACCESS_CARD, "超武权限金卡", "靠近拾取并选择进化", Color("#ffe066"), true))
		Step.MINI_BOSS:
			if _boss.is_empty():
				markers.append(_marker(BOSS_ENTRY, "北翼演练场", "进入后挑战训练投影", Color("#38f2af"), true))
			elif not _pillar.is_empty() and not _seen("pillar_broken"):
				markers.append(_marker(_point(_pillar), "深渊灭世剑柱", "优先摧毁", Color("#ff667c"), true, 3.4))
			elif not _seen("boss_defeated"):
				markers.append(_marker(_point(_boss), "亚托克斯训练投影", "躲开红圈并持续射击", Color("#ff667c"), true, 4.4))
	return markers


func _point(entity: Dictionary) -> Vector2:
	return Vector2(float(entity["x"]), float(entity["z"]))


func _marker(point: Vector2, title: String, desc: String, color: Color, highlight: bool, y: float = 1.7) -> Dictionary:
	return {"x": point.x, "z": point.y, "y": y, "title": title, "desc": desc, "color": color, "highlight": highlight}
