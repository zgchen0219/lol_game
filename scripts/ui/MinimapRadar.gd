class_name MinimapRadar
extends Control
## Keep the whole *selected* map in view. Tier I shouldn't be a tiny square
## inside unused Tier III space. Draw threats before goals, and players last.

const INK := Color("#251c41")
const GOLD := Color("#ffdc79")
const MINT := Color("#90eed6")
const ROSE := Color("#ff7498")
const SKY := Color("#82dcff")
const LILAC := Color("#d3a7ff")

var world_ref: SimWorld = null
var local_player_id: String = "p1"
var _objective: Dictionary = {}
var _origin := Vector2.ZERO
var _scale: float = 1.0
var _pulse: float = 0.0
var _rim := UiThemeHelper.make_panel_box(Color("#251c41", 0.95), Color("#9483b3"), 2, 17, 0)


func _ready() -> void:
	custom_minimum_size = Vector2(166, 166)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


func update_radar(world: SimWorld, pid: String, objective: Dictionary = {}) -> void:
	world_ref = world
	local_player_id = pid
	_objective = objective
	queue_redraw()


func _to_map_pt(wx: float, wz: float) -> Vector2:
	return _origin + Vector2(wx, wz) * _scale


func _point(item: Dictionary) -> Vector2:
	return _to_map_pt(float(item["x"]), float(item["z"]))


func _draw() -> void:
	draw_style_box(_rim, Rect2(Vector2.ZERO, size))
	if world_ref == null:
		return

	var tier: int = world_ref.map_tier
	_scale = (minf(size.x, size.y) - 22.0) / (92.0 if tier == 1 else 124.0)
	_origin = size * 0.5 - Vector2(16.0 if tier == 3 else 0.0, -16.0 if tier >= 2 else 0.0) * _scale
	_pulse = sin(world_ref.elapsed_time * 5.0) * 0.5 + 0.5
	var core := Rect2(_to_map_pt(-46, -46), Vector2.ONE * 92.0 * _scale)
	draw_rect(core, Color("#453962"))
	if tier >= 2:
		_wing(Rect2(_to_map_pt(-46, -78), Vector2(92, 32) * _scale), "gate_tier2")
	if tier == 3:
		_wing(Rect2(_to_map_pt(46, -46), Vector2(32, 92) * _scale), "gate_tier3")
	for i in range(1, 4):
		var offset := float(i) * core.size.x / 4.0
		var v := Vector2(offset, 0)
		var h := Vector2(0, offset)
		draw_line(core.position + v, core.position + v + Vector2(0, core.size.y), Color(Color.WHITE, 0.10))
		draw_line(core.position + h, core.position + h + Vector2(core.size.x, 0), Color(Color.WHITE, 0.10))
	_draw_obstacles()
	if world_ref.boss_arena_active:
		var center: Vector2 = _to_map_pt(world_ref.boss_arena_x, world_ref.boss_arena_z)
		draw_arc(center, world_ref.boss_arena_radius * _scale, 0, TAU, 42, ROSE, 1.9, true)
	# Dense hordes shouldn't obscure the thing the player needs to find.
	var priority: Array[Dictionary] = []
	for enemy in world_ref.enemies:
		var kind: String = str(enemy["kind"])
		if bool(enemy["is_boss"]) or bool(enemy["is_elite"]) or kind in ["boss_pillar", "loot_beetle"]:
			priority.append(enemy)
		elif kind == "coin_snatcher" and int(enemy.get("stolen_credits", 0)) > 0:
			priority.append(enemy)
		else:
			var color := Color("#ef7fa0", 0.72)
			if kind == "baneling":
				color = Color("#c2ff80")
			elif kind == "abyss_hopper":
				color = MINT
			draw_circle(_point(enemy), 1.55, color)
	_draw_landmarks()
	for enemy in priority:
		var pt := _point(enemy)
		if bool(enemy["is_boss"]):
			_ring(pt, 8.0 + _pulse * 2.0, ROSE)
			_diamond(pt, 6.4, ROSE)
		elif str(enemy["kind"]) == "boss_pillar":
			_diamond(pt, 5.0, Color("#ffb963"))
		elif str(enemy["kind"]) == "coin_snatcher":
			_ring(pt, 4.0 + _pulse, GOLD)
		else:
			_disc(pt, 3.7, GOLD)
	if bool(_objective.get("has_target", false)):
		var target := _to_map_pt(float(_objective["target_x"]), float(_objective["target_z"]))
		var origin := _point(world_ref.get_player(local_player_id))
		var early := str(_objective.get("kind", "")) == "opening_tactic"
		var tint := MINT if early else GOLD
		if origin.distance_to(target) > (6.0 if early else 10.0):
			draw_dashed_line(origin, target, tint, 2.0 if early else 1.8, 3.0)
		_ring(target, 6.0 + _pulse * 2.5, tint)
		if early:
			_diamond(target, 4.0, tint)
	for player in world_ref.players:
		if str(player["id"]) != local_player_id:
			_draw_player(player, false)
	_draw_player(world_ref.get_player(local_player_id), true)


func _wing(rect: Rect2, gate: String) -> void:
	var opened: bool = bool(world_ref.unlocked_gates[gate])
	draw_rect(rect, Color("#395269") if opened else Color("#30274d"))
	draw_rect(rect, Color(MINT if opened else LILAC, 0.50), false, 1.0)


func _draw_obstacles() -> void:
	var bounds := Rect2(Vector2.ONE * 8, size - Vector2.ONE * 16)
	for obs in world_ref.obstacles:
		if not bool(obs.get("active", true)):
			continue
		var half := Vector2(float(obs["half_w"]), float(obs["half_d"])) * _scale
		var rect := Rect2(_point(obs) - half, half * 2).intersection(bounds)
		if not rect.has_area():
			continue
		var gate: String = str(obs.get("gate_id", ""))
		if gate.is_empty():
			draw_rect(rect, Color("#7c709a", 0.86))
		else:
			var axis := Vector2(rect.size.x, 0) if rect.size.x > rect.size.y else Vector2(0, rect.size.y)
			draw_line(rect.get_center() - axis * 0.5, rect.get_center() + axis * 0.5, ROSE if gate == "gate_tier2" else LILAC, 3.0)


func _draw_landmarks() -> void:
	var quest: Dictionary = world_ref.active_yuumi_quest
	if not quest.is_empty() and str(quest["kind"]) == "yarn_ball":
		_ring(_to_map_pt(float(quest["goal_x"]), float(quest["goal_z"])), 5.0, GOLD)
		_disc(_to_map_pt(float(quest["ball_x"]), float(quest["ball_z"])), 3.6, MINT)
	for crate in world_ref.crates:
		if str(crate["kind"]) in ["yuumi_vase", "cryo_canister"]:
			_disc(_point(crate), 2.7, SKY)
	for zone in world_ref.zones:
		var pt := _point(zone)
		match str(zone["kind"]):
			"healing_beacon":
				_cross(pt, MINT if float(zone["progress"]) >= 1.0 else Color(MINT, 0.4))
			"cursed_shrine":
				_cross(pt, ROSE)
			"gamble_slot":
				if float(zone["timer"]) <= 0.0:
					_ring(pt, 4.0, GOLD)
			"auto_turret", "vip_gamble_slot", "gene_pod", "jump_pad":
				_disc(pt, 3.2, Color(zone["color"]))
			"map_device":
				var ready: bool = float(zone["progress"]) >= 1.0 or float(zone["timer"]) > 0.0
				_disc(pt, 4.0 if ready else 2.6, MINT if ready else Color(1, 1, 1, 0.36))
			"yuumi_zone":
				_disc(pt, 5.0, SKY)
			"belveth_trial":
				_disc(pt, 5.0, LILAC)
	for pickup in world_ref.pickups:
		if str(pickup["kind"]) == "access_card":
			_diamond(_point(pickup), 4.3 + _pulse, GOLD)


func _draw_player(player: Dictionary, local: bool) -> void:
	var pt := _point(player)
	if bool(player["dead"]):
		_ring(pt, 6.2 + _pulse, GOLD)
		_cross(pt, ROSE)
	elif local:
		draw_circle(pt, 9.0 + _pulse * 2.0, Color(MINT, 0.23))
		_ring(pt, 6.9, MINT)
		_disc(pt, 4.0, Color.WHITE)
	else:
		_disc(pt, 3.8, MINT)


func _disc(pt: Vector2, radius: float, tint: Color) -> void:
	draw_circle(pt, radius + 1.0, INK)
	draw_circle(pt, radius, tint, true, -1, true)


func _ring(pt: Vector2, radius: float, tint: Color) -> void:
	draw_arc(pt, radius, 0.0, TAU, 24, tint, 1.8, true)


func _diamond(pt: Vector2, radius: float, tint: Color) -> void:
	draw_colored_polygon(PackedVector2Array([pt + Vector2.UP * radius, pt + Vector2.RIGHT * radius,
		pt + Vector2.DOWN * radius, pt + Vector2.LEFT * radius]), tint)


func _cross(pt: Vector2, tint: Color) -> void:
	draw_circle(pt, 5.4, INK)
	draw_rect(Rect2(pt - Vector2(4, 1.35), Vector2(8, 2.7)), tint)
	draw_rect(Rect2(pt - Vector2(1.35, 4), Vector2(2.7, 8)), tint)
