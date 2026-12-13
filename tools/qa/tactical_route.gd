extends SceneTree
## Deterministic route test for the solo difficulty curve (no unlocked upgrades).
## godot --headless --path . --script res://tools/qa/tactical_route.gd

const DT := 1.0 / 60.0
const SEED := 71269
const HERO := "yasuo"


func _point(entry: Dictionary) -> Vector2:
	return Vector2(float(entry["x"]), float(entry["z"]))


func _simulate(map: String, moving: bool) -> Dictionary:
	var run := SimWorld.new()
	var team: Array[Dictionary] = [{"id": "p1", "champion_id": HERO, "upgrades": {}}]
	run.setup(SEED, team, {}, 240.0, map, "story", false)
	var player := run.players[0]
	var objective := run.get_active_objective()
	assert(objective.get("kind") == "opening_tactic" and objective.get("has_target"))
	var pad := Vector2(float(objective["target_x"]), float(objective["target_z"]))
	var bearing := pad.normalized()
	while run.outcome == "playing" and run.elapsed_time < 30.0:
		for _card in range(12):
			if not run.has_blocking_modal():
				break
			run.apply_modal_choice(0)
		var t := run.elapsed_time
		var target := _point(player)
		if moving:
			if t < 1.45:
				target = -bearing * 11.0
			elif t < 3.7:
				target = -bearing * 10.0 + bearing.orthogonal() * 11.5
			elif t < 5.8:
				target = bearing * 2.5 + bearing.orthogonal() * 12.5
			elif t < 7.65:
				target = pad + bearing.orthogonal() * 6.0
			elif t < 9.7:
				target = pad - bearing * 0.8
			elif t < 21.0:
				target = pad + Vector2.from_angle(t * 1.8) * 7.5 if map != "lab" else Vector2.from_angle(t * 1.1) * 8.0
			else:
				target = Vector2.from_angle(t * 0.73) * 12.5
		var dir := _point(player).direction_to(target)
		run.step(DT, {"p1": {"move_x": dir.x, "move_z": dir.y,
			"cast_e": moving and run.tick % 25 == 0, "cast_r": moving and run.tick % 29 == 0}})
		run.consume_fx_events()
	return {"survived": run.outcome == "playing", "time": run.elapsed_time,
		"hp": player["hp"], "uses": player["opening_device_uses"], "traps": player["map_device_kills"]}


func _initialize() -> void:
	var passed := true
	for map: String in GameCatalog.MAP_ORDER:
		var idle := _simulate(map, false)
		var route := _simulate(map, true)
		print("[TacticalRoute] ", map, " idle=", idle, " route=", route)
		if not bool(route["survived"]) or int(route["uses"]) == 0:
			passed = false
		if bool(idle["survived"]) and float(idle["hp"]) >= float(route["hp"]):
			passed = false
	quit(0 if passed else 1)
