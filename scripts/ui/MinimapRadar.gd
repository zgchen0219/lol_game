class_name MinimapRadar
extends Control
## Real-time tactical radar minimap showing obstacles, Boss 20.5m Locked Ring,
## Abyssal Pillars, Yuumi Vases / Yarn-Ball Goal, Shrines, Roulette Slots, and Hordes!

var world_ref: SimWorld = null
var local_player_id: String = "p1"


func _ready() -> void:
	custom_minimum_size = Vector2(156, 156)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func update_radar(world: SimWorld, pid: String) -> void:
	world_ref = world
	local_player_id = pid
	queue_redraw()


func _to_map_pt(wx: float, wz: float) -> Vector2:
	var half: float = SimWorld.WORLD_HALF_SIZE
	var nx: float = clampf((wx + half) / (half * 2.0), 0.02, 0.98)
	var nz: float = clampf((wz + half) / (half * 2.0), 0.02, 0.98)
	return Vector2(nx * size.x, nz * size.y)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.04, 0.07, 0.15, 0.88), true)
	draw_rect(Rect2(Vector2.ZERO, size), Color("#4deeea"), false, 1.5)

	if world_ref == null:
		return

	var scale_f: float = size.x / (SimWorld.WORLD_HALF_SIZE * 2.0)

	for obs in world_ref.obstacles:
		if not bool(obs.get("active", true)):
			continue
		var tl: Vector2 = _to_map_pt(float(obs["x"]) - float(obs["half_w"]), float(obs["z"]) - float(obs["half_d"]))
		var sz := Vector2(float(obs["half_w"]) * 2.0 * scale_f, float(obs["half_d"]) * 2.0 * scale_f)
		var gate_id: String = str(obs.get("gate_id", ""))
		if not gate_id.is_empty():
			var axis: Vector2 = Vector2(sz.x, 0) if sz.x > sz.y else Vector2(0, sz.y)
			var center: Vector2 = tl + sz * 0.5
			draw_line(center - axis * 0.5, center + axis * 0.5, Color("#ff2a55") if gate_id == "gate_tier2" else Color("#c77dff"), 3.0)
		else:
			draw_rect(Rect2(tl, sz), Color(0.28, 0.38, 0.58, 0.75), true)

	if world_ref.boss_arena_active:
		var ac: Vector2 = _to_map_pt(world_ref.boss_arena_x, world_ref.boss_arena_z)
		draw_arc(ac, world_ref.boss_arena_radius * scale_f, 0.0, TAU, 28, Color("#ff2a55"), 2.0)

	if not world_ref.active_yuumi_quest.is_empty() and str(world_ref.active_yuumi_quest["kind"]) == "yarn_ball":
		var q: Dictionary = world_ref.active_yuumi_quest
		var b_pt: Vector2 = _to_map_pt(float(q["ball_x"]), float(q["ball_z"]))
		var g_pt: Vector2 = _to_map_pt(float(q["goal_x"]), float(q["goal_z"]))
		draw_arc(g_pt, 5.0, 0.0, TAU, 14, Color("#ffe066"), 2.0)
		draw_circle(b_pt, 3.6, Color("#00f5d4"))

	for c in world_ref.crates:
		if str(c["kind"]) in ["yuumi_vase", "cryo_canister"]:
			var v_pt: Vector2 = _to_map_pt(float(c["x"]), float(c["z"]))
			draw_circle(v_pt, 2.8, Color("#4deeea"))

	for z in world_ref.zones:
		var kind: String = str(z["kind"])
		var pt: Vector2 = _to_map_pt(float(z["x"]), float(z["z"]))
		match kind:
			"healing_beacon":
				if float(z["progress"]) >= 1.0:
					draw_circle(pt, 3.0, Color("#38f2af"))
			"cursed_shrine":
				draw_rect(Rect2(pt - Vector2(4.0, 1.5), Vector2(8.0, 3.0)), Color("#ff2a55"), true)
				draw_rect(Rect2(pt - Vector2(1.5, 4.0), Vector2(3.0, 8.0)), Color("#ff2a55"), true)
			"gamble_slot":
				if float(z["timer"]) <= 0.0:
					draw_arc(pt, 4.0, 0.0, TAU, 12, Color("#ffe066"), 1.8)
			"auto_turret", "vip_gamble_slot", "gene_pod", "jump_pad":
				draw_circle(pt, 3.5, Color(z["color"]))
			"map_device":
				var ready: bool = float(z["progress"]) >= 1.0 or float(z["timer"]) > 0.0
				draw_circle(pt, 4.5 if ready else 2.6, Color("#00f5d4") if ready else Color(1, 1, 1, 0.25))
			"yuumi_zone":
				draw_circle(pt, 5.2, Color("#4deeea"))
			"belveth_trial":
				draw_circle(pt, 5.2, Color("#b589ff"))

	for pk in world_ref.pickups:
		if str(pk["kind"]) == "access_card":
			var pt: Vector2 = _to_map_pt(float(pk["x"]), float(pk["z"]))
			draw_rect(Rect2(pt - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), Color("#ffe066"), true)

	for e in world_ref.enemies:
		var pt: Vector2 = _to_map_pt(float(e["x"]), float(e["z"]))
		var ekind: String = str(e["kind"])
		if bool(e["is_boss"]):
			draw_circle(pt, 6.0, Color("#ff2a55"))
		elif ekind == "boss_pillar":
			draw_rect(Rect2(pt - Vector2(4.5, 4.5), Vector2(9.0, 9.0)), Color("#ff9f1c"), true)
		elif ekind == "coin_snatcher" and int(e.get("stolen_credits", 0)) > 0:
			draw_circle(pt, 3.4, Color(1.0, 0.84, 0.2, 0.71 + sin(world_ref.elapsed_time * 11.0) * 0.28))
		elif bool(e["is_elite"]) or ekind == "loot_beetle":
			draw_circle(pt, 4.2, Color("#ffc845"))
		elif ekind == "baneling":
			draw_circle(pt, 1.8, Color("#80ff72"))
		elif ekind == "abyss_hopper":
			draw_circle(pt, 1.8, Color("#00f5d4"))
		else:
			draw_circle(pt, 1.4, Color(0.85, 0.35, 0.65, 0.72))

	for p in world_ref.players:
		var pt: Vector2 = _to_map_pt(float(p["x"]), float(p["z"]))
		var is_me: bool = (str(p["id"]) == local_player_id)
		if bool(p["dead"]):
			draw_arc(pt, 6.2, 0.0, TAU, 14, Color("#ffc845"), 2.0)
			draw_circle(pt, 3.2, Color("#ff2a55"))
		else:
			draw_circle(pt, 4.2 if is_me else 3.5, Color.WHITE if is_me else Color("#38f2af"))
		if is_me:
			draw_rect(Rect2(pt - Vector2(15, 11), Vector2(30, 22)), Color(1, 1, 1, 0.22), false, 1.0)
