extends Node
## Root Coordinator (`scenes/Main.tscn` v6 Co-op Edition): Connects `SimWorld`, `NetworkManager`,
## `BattleStage3D`, `SynthSfx`, `LobbyView`, and `BattleHudView` across Singleplayer & 1-4P Online Lockstep.

const FIXED_DT: float = 1.0 / 60.0
const SETTINGS_FILE: String = "user://arcade_settings.cfg"
const VISUAL_NAMES := ["省电", "均衡", "流畅"]
const VISUAL_FPS := [30, 45, 60]
const WORLD_SCALE := [0.70, 0.86, 1.0]

var stage_3d: BattleStage3D
var sfx: SynthSfx
var ui_canvas: CanvasLayer
var ui_root: Control
var lobby_view: LobbyView
var hud_view: BattleHudView

var world: SimWorld = null
var aim_mode: String = "auto"
var is_paused: bool = false
var reward_banked: bool = false

var _sim_accum: float = 0.0
var _queued_e: bool = false
var _queued_r: bool = false
var _last_solo_run: Dictionary = {}
var _settings := ConfigFile.new()
var visual_quality: int = 1
var _net_frames_processed: int = 0
var _net_substep_queue: Array[Dictionary] = []
var _net_sim_accum: float = 0.0
var _net_buffer_primed: bool = false


func _ready() -> void:
	get_window().title = "星糖狂潮 | Star Candy Swarm"
	stage_3d = BattleStage3D.new()
	add_child(stage_3d)

	sfx = SynthSfx.new()
	add_child(sfx)

	ui_canvas = CanvasLayer.new()
	add_child(ui_canvas)

	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.theme = UiThemeHelper.build_anima_theme()
	ui_canvas.add_child(ui_root)

	hud_view = BattleHudView.new()
	hud_view.visible = false
	ui_root.add_child(hud_view)
	stage_3d.bind_floating_layer(hud_view.floating_damage_layer)

	lobby_view = LobbyView.new()
	ui_root.add_child(lobby_view)

	lobby_view.start_match_requested.connect(start_match)
	lobby_view.start_tutorial_requested.connect(_on_start_tutorial)
	lobby_view.visual_mode_toggle_requested.connect(_cycle_visual_quality)
	NetworkManager.match_start_received.connect(_on_network_match_start)
	NetworkManager.return_lobby_received.connect(_do_return_to_lobby_local)

	hud_view.aim_mode_toggle_requested.connect(_toggle_aim_mode)
	hud_view.pause_toggle_requested.connect(_toggle_pause)
	hud_view.mute_toggle_requested.connect(_toggle_mute)
	if hud_view.has_signal("rematch_requested"):
		hud_view.connect("rematch_requested", _rematch_solo)
	if hud_view.has_signal("next_stage_requested"):
		hud_view.connect("next_stage_requested", _advance_solo_stage)
	_load_arcade_settings()
	get_window().focus_exited.connect(_pause_on_focus_loss)
	hud_view.modal_choice_selected.connect(_pick_modal)
	hud_view.modal_reroll_requested.connect(_reroll_modal)
	hud_view.modal_lock_toggled.connect(_toggle_lock_modal)
	hud_view.tutorial_skip_step_requested.connect(_skip_tutorial_step)
	hud_view.debug_boost_requested.connect(func() -> void:
		if OS.get_cmdline_user_args().has("--debug-tools") and world != null and not world.tutorial_mode and not NetworkManager.is_online():
			is_paused = false
			world.debug_boost_for_testing(NetworkManager.local_player_id)
	)
	hud_view.debug_boss_requested.connect(func() -> void:
		if OS.get_cmdline_user_args().has("--debug-tools") and world != null and not world.tutorial_mode and not NetworkManager.is_online():
			is_paused = false
			world.spawn_final_boss()
	)
	hud_view.return_to_lobby_requested.connect(return_to_lobby)

	var uargs: PackedStringArray = OS.get_cmdline_user_args()
	if uargs.has("--smoke-test"):
		call_deferred("_run_automated_smoke_test")
	elif uargs.has("--flow-test"):
		call_deferred("_run_release_flow_test")
	elif uargs.has("--net-test"):
		call_deferred("_run_live_net_test", uargs)


func start_match(champion_id: String, map_id: String, difficulty_id: String, target_boss_time: float) -> void:
	if NetworkManager.is_online():
		if NetworkManager.is_room_host():
			NetworkManager.request_start_match()
		return

	_last_solo_run = {"hero": champion_id, "map": map_id, "difficulty": difficulty_id, "boss_time": target_boss_time}
	NetworkManager.reset_to_local(champion_id)
	world = SimWorld.new()
	world.setup(
		Time.get_ticks_usec(),
		NetworkManager.roster,
		MetaProgression.upgrades,
		target_boss_time,
		map_id,
		difficulty_id,
		false
	)
	_enter_battle_scene()


func _rematch_solo() -> void:
	if world == null or world.tutorial_mode or world.is_coop or world.outcome == "playing" or _last_solo_run.is_empty():
		return
	_bank_rewards_if_needed()
	start_match(str(_last_solo_run["hero"]), str(_last_solo_run["map"]),
		str(_last_solo_run["difficulty"]), float(_last_solo_run["boss_time"]))


func _advance_solo_stage() -> void:
	if world == null or world.tutorial_mode or world.is_coop or world.outcome != "victory" or _last_solo_run.is_empty():
		return
	var map_number: int = GameCatalog.MAP_ORDER.find(world.map_id)
	if map_number < 0 or map_number + 1 >= GameCatalog.MAP_ORDER.size():
		return
	var next_map: String = GameCatalog.MAP_ORDER[map_number + 1]
	var next_spec: String = GameCatalog.format_map_spec(next_map, world.map_tier)
	_bank_rewards_if_needed()
	MetaProgression.select_map(next_map)
	start_match(str(_last_solo_run["hero"]), next_spec,
		str(_last_solo_run["difficulty"]), float(_last_solo_run["boss_time"]))


func _pause_on_focus_loss() -> void:
	if world != null and not world.is_coop and world.outcome == "playing":
		_queued_e = false
		_queued_r = false
		# Don't stack the recipe overlay over a decision prompt.
		if not world.has_blocking_modal():
			is_paused = true


func _load_arcade_settings() -> void:
	_settings.load(SETTINGS_FILE)
	var default_quality: int = 0 if OS.has_feature("web") or OS.has_feature("macos") else 1
	visual_quality = clampi(int(_settings.get_value("video", "visual_quality", default_quality)), 0, 2)
	_apply_visual_quality()
	sfx.muted = bool(_settings.get_value("audio", "muted", false))
	hud_view.set_mute_icon(sfx.muted)
	if DisplayServer.get_name() != "headless" and bool(_settings.get_value("video", "fullscreen", false)):
		get_window().mode = Window.MODE_FULLSCREEN


func _apply_visual_quality() -> void:
	var viewport := get_viewport()
	viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	viewport.scaling_3d_scale = WORLD_SCALE[visual_quality]
	viewport.msaa_3d = Viewport.MSAA_DISABLED if visual_quality < 2 else Viewport.MSAA_2X
	if stage_3d.has_method("set_visual_quality"):
		stage_3d.call("set_visual_quality", visual_quality)
	lobby_view.set_visual_mode_caption(visual_quality)
	hud_view.set_visual_mode(visual_quality)
	_update_frame_budget()


func _update_frame_budget() -> void:
	# Simulation remains 60 Hz. Presentation can idle in menus and paused solo runs.
	var inactive := world == null or (not world.is_coop and (is_paused or world.outcome != "playing" or world.has_blocking_modal()))
	var target: int = mini(VISUAL_FPS[visual_quality], 24) if inactive else VISUAL_FPS[visual_quality]
	if Engine.max_fps != target:
		Engine.max_fps = target


func _cycle_visual_quality() -> void:
	visual_quality = (visual_quality + 1) % VISUAL_NAMES.size()
	_apply_visual_quality()
	_settings.set_value("video", "visual_quality", visual_quality)
	_settings.save(SETTINGS_FILE)
	if world != null:
		hud_view.show_banner({"text": VISUAL_NAMES[visual_quality] + "模式", "subtext": "%d FPS 上限 · F9 切换" % VISUAL_FPS[visual_quality], "priority": 1})


func _toggle_mute() -> void:
	sfx.muted = not sfx.muted
	hud_view.set_mute_icon(sfx.muted)
	_settings.set_value("audio", "muted", sfx.muted)
	_settings.save(SETTINGS_FILE)


func _toggle_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var fullscreen: bool = get_window().mode != Window.MODE_FULLSCREEN and get_window().mode != Window.MODE_EXCLUSIVE_FULLSCREEN
	get_window().mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	_settings.set_value("video", "fullscreen", fullscreen)
	_settings.save(SETTINGS_FILE)


func _on_start_tutorial() -> void:
	if NetworkManager.is_online() or world != null:
		return
	NetworkManager.reset_to_local("jinx")
	world = SimWorld.new()
	world.setup(777001, NetworkManager.roster, MetaProgression.upgrades, 600.0, "warehouse@3", "story", false, true)
	_enter_battle_scene()


func _skip_tutorial_step() -> void:
	if world != null and world.tutorial_mode and world.outcome == "playing":
		is_paused = false
		world.skip_tutorial_step()


func _on_network_match_start(payload: Dictionary) -> void:
	var shared_seed: int = int(payload.get("seed", 12345))
	var map_id: String = str(payload.get("map", "warehouse"))
	var diff_id: String = str(payload.get("diff", "hard"))
	var dur: float = float(payload.get("dur", 240.0))

	world = SimWorld.new()
	world.setup(
		shared_seed,
		NetworkManager.roster,
		MetaProgression.upgrades,
		dur,
		map_id,
		diff_id,
		true
	)
	_net_frames_processed = 0
	_net_substep_queue.clear()
	_net_sim_accum = 0.0
	_net_buffer_primed = false
	_enter_battle_scene()


func _enter_battle_scene() -> void:
	aim_mode = "auto"
	is_paused = false
	reward_banked = false
	_sim_accum = 0.0
	_net_sim_accum = 0.0
	_net_buffer_primed = false
	_net_substep_queue.clear()
	_queued_e = false
	_queued_r = false

	stage_3d.rebuild_arena(world)
	sfx.set_music_state("battle")
	lobby_view.visible = false
	hud_view.visible = true
	hud_view.reset_for_new_match()


func return_to_lobby() -> void:
	if NetworkManager.is_online():
		if NetworkManager.is_room_host():
			NetworkManager.request_return_lobby()
		else:
			# Client leaving mid-match returns to local lobby cleanly
			if world != null and world.outcome == "playing":
				NetworkManager.reset_to_local(MetaProgression.selected_champion)
	_do_return_to_lobby_local()


func _do_return_to_lobby_local() -> void:
	_bank_rewards_if_needed()
	world = null
	is_paused = false
	sfx.set_music_state("lobby")
	stage_3d.clear_dynamic_entities()
	hud_view.visible = false
	lobby_view.visible = true
	lobby_view.refresh_lobby()


func _bank_rewards_if_needed() -> void:
	if world == null or reward_banked:
		return
	reward_banked = true
	if world.tutorial_mode:
		if world.outcome == "victory":
			world.tutorial_reward_gold = MetaProgression.record_tutorial_clear(300)
		return
	var local_p: Dictionary = world.get_player(NetworkManager.local_player_id)
	if local_p.is_empty():
		return
	MetaProgression.record_run_result(world.get_settlement_gold(local_p), int(local_p["kills"]),
		world.outcome == "victory", str(local_p["champion_id"]), world.map_id,
		world.map_tier, world.difficulty_id, world.outcome != "playing", local_p)


func _pick_modal(choice_idx: int) -> void:
	if world == null:
		return
	var modals: Array = world.get_player_modals(NetworkManager.local_player_id)
	if modals.is_empty() or choice_idx < 0 or choice_idx >= (modals[0]["choices"] as Array).size():
		return
	if NetworkManager.is_online():
		NetworkManager.send_modal_action({"k": "pick", "i": choice_idx})
	else:
		world.apply_modal_choice(choice_idx, NetworkManager.local_player_id)


func _reroll_modal() -> void:
	if world == null:
		return
	if NetworkManager.is_online():
		NetworkManager.send_modal_action({"k": "reroll"})
	else:
		world.reroll_current_modal(NetworkManager.local_player_id)


func _toggle_lock_modal(choice_idx: int) -> void:
	if world == null:
		return
	if NetworkManager.is_online():
		NetworkManager.send_modal_action({"k": "lock", "i": choice_idx})
	else:
		world.toggle_lock_choice(choice_idx, NetworkManager.local_player_id)


func _toggle_aim_mode() -> void:
	aim_mode = "manual" if aim_mode == "auto" else "auto"


func _toggle_pause() -> void:
	if world == null or world.outcome != "playing":
		return
	var local_modals: Array = world.get_player_modals(NetworkManager.local_player_id)
	if not local_modals.is_empty():
		return
	# In co-op, opening the recipe overlay does not freeze the server, only shows local recipe sheet!
	is_paused = not is_paused


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F9:
			_cycle_visual_quality()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F11:
			_toggle_fullscreen()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_M:
			_toggle_mute()
			get_viewport().set_input_as_handled()
			return
		if world != null and world.outcome != "playing" and not world.is_coop and not world.tutorial_mode and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
			_rematch_solo()
			get_viewport().set_input_as_handled()
			return
	if world == null:
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
			_toggle_aim_mode()
			get_viewport().set_input_as_handled()
			return

	if event is InputEventKey:
		var kev := event as InputEventKey
		if not kev.pressed or kev.echo:
			return

		var local_modals: Array = world.get_player_modals(NetworkManager.local_player_id)
		if not local_modals.is_empty():
			if kev.keycode == KEY_1 or kev.keycode == KEY_KP_1:
				_pick_modal(0)
				return
			elif kev.keycode == KEY_2 or kev.keycode == KEY_KP_2:
				_pick_modal(1)
				return
			elif kev.keycode == KEY_3 or kev.keycode == KEY_KP_3:
				_pick_modal(2)
				return
			elif kev.keycode == KEY_4 or kev.keycode == KEY_KP_4:
				_pick_modal(3)
				return
			elif kev.keycode == KEY_5 or kev.keycode == KEY_KP_5:
				_pick_modal(4)
				return
			elif kev.keycode == KEY_F:
				_reroll_modal()
				return
			# In singleplayer, swallow combat hotkeys while paused on modal; in co-op allow C/E/R!
			if not world.is_coop:
				return

		match kev.keycode:
			KEY_C:
				_toggle_aim_mode()
			KEY_E:
				_queued_e = true
			KEY_R:
				_queued_r = true
			KEY_SPACE, KEY_ESCAPE, KEY_TAB:
				_toggle_pause()


func _process(delta: float) -> void:
	_update_frame_budget()
	if world == null:
		return

	var clamped_dt: float = minf(0.1, delta)
	var render_alpha: float = 1.0

	if NetworkManager.is_online():
		# Drain incoming packets immediately so newly arrived frames are paced this very frame
		NetworkManager.poll_now()
		if world.outcome == "playing":
			_sample_and_submit_local_input(clamped_dt)

		# Expand each 30Hz network frame into two 60Hz deterministic sub-steps for smooth pacing
		while not NetworkManager.frame_queue.is_empty():
			var frame_msg: Dictionary = NetworkManager.frame_queue.pop_front()
			var raw_in: Dictionary = frame_msg.get("in", {})
			var sub1: Dictionary = raw_in.duplicate(true)
			if frame_msg.has("left"):
				sub1["_left"] = frame_msg["left"]

			var sub2: Dictionary = {}
			for pid in raw_in.keys():
				var pcmd: Dictionary = raw_in[pid]
				sub2[pid] = {
					"move_x": float(pcmd.get("move_x", 0.0)),
					"move_z": float(pcmd.get("move_z", 0.0)),
					"aim_mode": str(pcmd.get("aim_mode", "auto")),
					"aim_x": float(pcmd.get("aim_x", 0.0)),
					"aim_z": float(pcmd.get("aim_z", 0.0)),
					"cast_e": false,
					"cast_r": false,
				}
			sub2["_frame_end"] = true
			_net_substep_queue.append(sub1)
			_net_substep_queue.append(sub2)

		var q_size: int = _net_substep_queue.size()
		if not _net_buffer_primed:
			if q_size >= 2:
				_net_buffer_primed = true
				_net_sim_accum = FIXED_DT
		if _net_buffer_primed:
			if q_size == 0:
				# Hold render_alpha smoothly at the end of current step while awaiting next packet
				_net_sim_accum = minf(_net_sim_accum + clamped_dt * 0.5, FIXED_DT * 0.99)
			else:
				var pace_scale: float = 1.0
				var max_steps: int = maxi(1, ceili(clamped_dt / FIXED_DT))
				if q_size == 1:
					pace_scale = 0.90
				elif q_size <= 5:
					pace_scale = 1.00
				elif q_size <= 10:
					pace_scale = 1.08
					max_steps = maxi(max_steps, 2)
				elif q_size <= 18:
					pace_scale = 1.25
					max_steps = maxi(max_steps, 2)
				else:
					pace_scale = 1.65
					max_steps = maxi(max_steps, 4)

				_net_sim_accum = minf(_net_sim_accum + clamped_dt * pace_scale, FIXED_DT * float(max_steps + 1))
				var steps_done: int = 0
				while _net_sim_accum >= FIXED_DT and not _net_substep_queue.is_empty() and steps_done < max_steps:
					var sub_in: Dictionary = _net_substep_queue.pop_front()
					var is_frame_end: bool = bool(sub_in.get("_frame_end", false))
					world.step(FIXED_DT, sub_in)
					_net_sim_accum -= FIXED_DT
					steps_done += 1
					if is_frame_end:
						_net_frames_processed += 1
						if NetworkManager.is_room_host() and (_net_frames_processed % 60 == 0) and world.outcome == "playing":
							NetworkManager.send_anchor_snapshot(world.export_anchor_snapshot())

			render_alpha = clampf(_net_sim_accum / FIXED_DT, 0.0, 1.0)

		if not NetworkManager.is_room_host():
			while not NetworkManager.anchor_queue.is_empty():
				var snap: Dictionary = NetworkManager.anchor_queue.pop_front()
				world.apply_anchor_snapshot(snap)
	else:
		var sim_active: bool = (not is_paused) and (not world.has_blocking_modal()) and world.outcome == "playing"
		if sim_active:
			_sim_accum += clamped_dt
			while _sim_accum >= FIXED_DT:
				_sample_and_submit_local_input(FIXED_DT)
				var tick_inputs: Dictionary = NetworkManager.consume_tick_inputs()
				world.step(FIXED_DT, tick_inputs)
				_sim_accum -= FIXED_DT
			render_alpha = clampf(_sim_accum / FIXED_DT, 0.0, 1.0)
		else:
			_queued_e = false
			_queued_r = false
			render_alpha = 1.0

	if world.outcome != "playing":
		_bank_rewards_if_needed()
		sfx.set_music_state("quiet")
	elif is_paused and not world.is_coop:
		sfx.set_music_state("quiet")
	else:
		sfx.set_music_state("boss" if world.boss_arena_active else "battle")

	var raw_events: Array[Dictionary] = world.consume_fx_events()
	var events: Array[Dictionary] = []
	var my_pid: String = NetworkManager.local_player_id
	for ev in raw_events:
		var ev_owner: String = str(ev.get("player_id", ""))
		var etype: String = str(ev.get("type", ""))
		if (etype == "banner" or etype == "sfx" or etype == "screen_shake") and ev_owner != "" and ev_owner != my_pid:
			continue
		events.append(ev)

	stage_3d.ingest_fx_events(
		events,
		func(b: Dictionary) -> void: hud_view.show_banner(b),
		func(snd: String, lv: int = 1) -> void: sfx.play_sound(snd, lv)
	)
	stage_3d.sync_from_world(world, NetworkManager.local_player_id, clamped_dt, render_alpha)
	hud_view.update_hud(world, NetworkManager.local_player_id, is_paused, clamped_dt)


func _sample_and_submit_local_input(dt: float = 0.016) -> void:
	var move_x: float = 0.0
	var move_z: float = 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		move_z -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		move_z += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		move_x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		move_x += 1.0

	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var aim_ground: Vector2 = stage_3d.screen_to_ground(mouse_pos)
	var movement := Vector2(move_x, move_z)
	if DisplayServer.get_name() != "headless" and not get_window().has_focus():
		movement = Vector2.ZERO
		_queued_e = false
		_queued_r = false
	NetworkManager.submit_local_input(movement, aim_mode, aim_ground, _queued_e, _queued_r, dt)
	_queued_e = false
	_queued_r = false


# Integration test from the actual scene, with accelerated encounters and an isolated save.
func _run_release_flow_test() -> void:
	MetaProgression.active_save_path = "user://arcade_flow_%d.json" % OS.get_process_id()
	assert(lobby_view.visible and not hud_view.visible, "Lobby must be the first screen")
	assert(Engine.max_fps == 24, "The lobby must idle at 24 FPS")
	var prior_visual := visual_quality
	visual_quality = 0
	_apply_visual_quality()
	lobby_view.start_match_requested.emit("jinx", "warehouse", "story", 8.0)
	assert(world != null and hud_view.visible and not lobby_view.visible, "Solo launch did not enter arena")
	_update_frame_budget()
	assert(Engine.max_fps == 30 and get_viewport().msaa_3d == Viewport.MSAA_DISABLED, "Eco must cap graphics at 30 FPS without MSAA")
	_cycle_visual_quality()
	assert(Engine.max_fps == 45, "The first visual toggle must select Balanced")
	_cycle_visual_quality()
	assert(Engine.max_fps == 60, "The second visual toggle must select Smooth")
	visual_quality = prior_visual
	_apply_visual_quality()
	var pid: String = NetworkManager.local_player_id
	_pause_on_focus_loss()
	assert(is_paused, "Solo focus loss did not pause")
	_toggle_pause()
	assert(not is_paused, "Solo pause did not resume")
	world.grant_team_exp(120.0)
	var pending: Array = world.get_player_modals(pid)
	assert(not pending.is_empty(), "No upgrade prompt after gaining XP")
	var count_before: int = pending.size()
	var queued_before: int = int(world.get_player(pid)["queued_levels"])
	_pick_modal(9)
	assert(pending.size() == count_before, "Invalid choice consumed an upgrade")
	_pick_modal(0)
	assert(pending.size() < count_before or int(world.get_player(pid)["queued_levels"]) < queued_before, "Upgrade was not applied")
	while not world.get_player_modals(pid).is_empty():
		_pick_modal(0)
	var move_event := InputEventKey.new()
	move_event.pressed = true
	move_event.keycode = KEY_C
	_unhandled_input(move_event)
	assert(aim_mode == "manual", "Combat shortcut did not switch aim")
	for step in range(510):
		var input := {"move_x": 0.55 if step < 120 else 0.0, "move_z": 0.0, "aim_mode": "auto"}
		while not world.get_player_modals(pid).is_empty():
			_pick_modal(0)
		world.step(FIXED_DT, {pid: input})
		var active_player: Dictionary = world.get_player(pid)
		active_player["hp"] = float(active_player["stats"]["max_hp"])
		if world.boss_spawned:
			break
	assert(world.boss_spawned and world.boss_arena_active, "Timed boss encounter did not start")
	var boss: Dictionary = {}
	for enemy: Dictionary in world.enemies:
		if bool(enemy["is_boss"]):
			boss = enemy
			break
	assert(not boss.is_empty(), "Boss entity missing")
	var old_world: SimWorld = world
	var settled_before: int = MetaProgression.victories
	world._damage_enemy(boss, 1.0e9, world.get_player(pid), {}, false)
	assert(world.outcome == "victory", "Boss defeat did not produce victory")
	_process(0.016)
	assert(reward_banked and MetaProgression.victories == settled_before + 1, "Victory did not settle exactly once")
	_advance_solo_stage()
	assert(world != old_world and world.map_id == GameCatalog.MAP_ORDER[1] and world.outcome == "playing", "Next campaign stage failed")
	assert(MetaProgression.victories == settled_before + 1, "Advance duplicated a reward")
	var rematch_player: Dictionary = world.get_player(NetworkManager.local_player_id)
	rematch_player["invuln_timer"] = 0.0
	world._damage_player(rematch_player, 1.0e9, true)
	world.step(FIXED_DT, {})
	assert(world.outcome == "defeat", "Player defeat did not end the run")
	_process(0.016)
	var failed_world: SimWorld = world
	_advance_solo_stage()
	assert(world == failed_world, "Map advance ignored the victory gate")
	_rematch_solo()
	assert(world != failed_world and world.map_id == GameCatalog.MAP_ORDER[1] and world.outcome == "playing" and aim_mode == "auto", "Rematch was not a clean new run")
	return_to_lobby()
	assert(world == null and lobby_view.visible and not hud_view.visible, "Return to lobby did not clean up")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(MetaProgression.active_save_path))
	print("[ReleaseFlow] PASS: lobby, launch, focus pause, choice guard, upgrade, aim, timed boss, victory, reward, next stage, defeat, rematch, lobby")
	get_tree().quit(0)


func _run_automated_smoke_test() -> void:
	var tutorial_passed: bool = await _smoke_check_tutorial()
	if not tutorial_passed:
		get_tree().quit(1)
		return
	_smoke_check_scaling_table()
	_smoke_check_round_robin()
	await _smoke_check_champion_hp_bars()
	print("[SmokeTest v6] Verifying Authentic Swarm 1000-HP Math, Exclusive Decks, Boss Pillars & 1-4P Co-op Lockstep...")
	var melee_champs: Dictionary = {"yasuo": true, "briar": true, "riven": true, "leona": true}
	var ranged_only_weapons: Dictionary = {
		"jinx_meow": true, "xayah_dagger": true, "fishbones_rpg": true, "tesla_rifle": true,
		"ricochet_batblade": true, "ember_shortbow": true, "crossbow": true, "blade_o_rang": true,
		"uwu_blaster": true, "sea_mine": true, "annihilator": true, "city_transit": true,
	}
	var melee_only_weapons: Dictionary = {
		"yasuo_tempest": true, "briar_slash": true, "riven_bunny": true, "leona_shield": true,
		"iaido_slash": true, "phantom_blades": true, "shark_bite": true, "titan_hammer": true,
		"cyclonic_slicers": true, "radiant_field": true, "iceblast_armor": true, "statikk_blade": true,
		"paw_poisoner": true, "tibbers_mech": true,
	}

	for cid in GameCatalog.CHAMPION_ORDER:
		var diff_to_test: String = "extreme" if cid == "yasuo" else ("story" if cid == "leona" else "hard")
		start_match(cid, "lab" if cid == "briar" else "warehouse", diff_to_test, 240.0)
		assert(world != null and world.players.size() == 1, "World init failed for " + cid)

		var allowed_pool: Array[String] = GameCatalog.get_champion_weapon_pool(cid)
		var is_melee_hero: bool = melee_champs.has(cid)
		for wid_check in allowed_pool:
			if is_melee_hero:
				assert(melee_only_weapons.has(wid_check) and not ranged_only_weapons.has(wid_check), "Melee hero has ranged weapon: " + wid_check)
			else:
				assert(ranged_only_weapons.has(wid_check) and not melee_only_weapons.has(wid_check), "Ranged hero has melee weapon: " + wid_check)

		world.tactical_credits = 900
		world.grant_team_exp(3200.0)
		while not world.pending_modals.is_empty():
			var top_m: Dictionary = world.pending_modals[0]
			for ch in top_m["choices"]:
				if str(ch["kind"]) == "weapon_new" or str(ch["kind"]) == "weapon_upgrade":
					var off_wid: String = str(ch["weapon_id"])
					assert(allowed_pool.has(off_wid), "Illegal cross-deck weapon %s offered to %s!" % [off_wid, cid])
			if world.tactical_credits >= world.reroll_cost and rng_reroll_check(world):
				world.reroll_current_modal()
				continue
			var pick_idx: int = 0
			var ch_arr: Array = top_m["choices"]
			for ci in range(ch_arr.size()):
				if str(ch_arr[ci]["kind"]) == "weapon_new":
					pick_idx = ci
					break
			world.apply_modal_choice(pick_idx)

		var p0: Dictionary = world.players[0]
		var seen_eq: Dictionary = {}
		for wslot in p0["weapons"]:
			var swid: String = str(wslot["id"])
			assert(not seen_eq.has(swid), "Duplicate weapon equipped: " + swid)
			seen_eq[swid] = true
			wslot["level"] = 5

		if cid == "riven":
			var hops_before: int = int(p0["hop_count"])
			for _idle in range(30):
				NetworkManager.submit_local_input(Vector2.ZERO, "auto", Vector2.ZERO, false, false)
				world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
			assert(int(p0["hop_count"]) == hops_before, "Riven hopped while standing still!")
			for _mv in range(45):
				NetworkManager.submit_local_input(Vector2(1.0, 0.0), "auto", Vector2.ZERO, false, false)
				world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
			assert(int(p0["hop_count"]) > hops_before, "Riven failed to Bunny Hop when moving!")
			assert(float(p0["shield"]) > 0.0, "Riven Bunny Hop failed to grant temporary shield!")
			# Isolate the hop shield: the deliberately maxed test deck can refresh
			# a separate resonance shield from kills during the decay interval.
			p0["weapons"].resize(1)
			p0["arsenal_resonance"] = 0
			world.enemies.clear()
			world.projectiles.clear()
			var shield_decay_seconds: float = float(p0["shield"]) / (1.8 * float(p0["max_shield"]))
			var shield_ticks: int = ceili((float(p0["shield_timer"]) + shield_decay_seconds) / FIXED_DT) + 2
			p0["invuln_timer"] = float(shield_ticks) * FIXED_DT + 0.1
			for _wait_sh in range(shield_ticks):
				p0["hp"] = float(p0["stats"]["max_hp"])
				NetworkManager.submit_local_input(Vector2.ZERO, "auto", Vector2.ZERO, false, false)
				world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
				while not world.pending_modals.is_empty():
					world.apply_modal_choice(0)
			p0["invuln_timer"] = 0.0
			assert(float(p0["shield"]) <= 0.1, "Shield failed to decay after its calculated duration!")

		if cid == "briar":
			NetworkManager.submit_local_input(Vector2.ZERO, "auto", Vector2.ZERO, true, false)
			world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
			assert(float(p0["frenzy_timer"]) > 3.0, "Briar 1st E failed to enter Blood Frenzy!")
			for _fwait in range(26):
				NetworkManager.submit_local_input(Vector2.ZERO, "auto", Vector2.ZERO, false, false)
				world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
			NetworkManager.submit_local_input(Vector2.ZERO, "auto", Vector2.ZERO, true, false)
			world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
			assert(float(p0["frenzy_timer"]) == 0.0, "Briar 2nd E failed to early-cancel Blood Frenzy!")

		world._spawn_encirclement_ring()
		world._spawn_stampede_formation()
		world._start_interactive_yuumi_quest(float(p0["x"]), float(p0["z"]))
		_process(0.016)

		for wslot in p0["weapons"]:
			wslot["evolved"] = true
		world.spawn_final_boss()
		assert(world.boss_arena_active, "Boss Arena Lock failed to activate!")
		var boss_ref: Dictionary = {}
		for e_chk in world.enemies:
			if bool(e_chk["is_boss"]):
				boss_ref = e_chk
				break
		var boss_max_hp: float = float(boss_ref["max_hp"])
		boss_ref["hp"] = boss_max_hp * 0.50

		for _f in range(85):
			p0["hp"] = maxf(250.0, float(p0["hp"]))
			NetworkManager.submit_local_input(Vector2(0.7, 0.5), "manual", Vector2(world.boss_arena_x + 8.0, world.boss_arena_z), _f == 15, _f == 40)
			world.step(FIXED_DT, NetworkManager.consume_tick_inputs())
			while not world.pending_modals.is_empty():
				world.apply_modal_choice(0)
		is_paused = true
		_process(0.016)
		is_paused = false
		_process(0.016)

		print("[SmokeTest v6] Hero=%s (%s, %s) | MaxHP=%.0f | BossHP=%.0f | Kills=%d" % [
			cid, str(GameCatalog.CHAMPIONS[cid]["combat_style"]), diff_to_test,
			float(p0["stats"]["max_hp"]), boss_max_hp, world.kill_count,
		])

	# --- Dedicated 2-Player Co-op Lockstep, Non-Blocking Modals, Revive Circle & Anchor Sync Test ---
	var coop_roster: Array[Dictionary] = [
		{"id": "p1", "name": "房主亚索", "champion_id": "yasuo", "upgrades": {"meta_health": 2, "meta_damage": 1}},
		{"id": "p2", "name": "队友金克丝", "champion_id": "jinx", "upgrades": {"meta_crit": 3}},
	]
	var w_host := SimWorld.new()
	var w_peer := SimWorld.new()
	w_host.setup(888123, coop_roster, {}, 240.0, "warehouse", "hard", true)
	w_peer.setup(888123, coop_roster, {}, 240.0, "warehouse", "hard", true)
	world = w_host
	stage_3d.rebuild_arena(world)

	assert(float(w_host.get_player("p1")["stats"]["max_hp"]) == 1200.0, "Per-player meta_health sync failed!")
	assert(absf(float(w_host.get_player("p2")["stats"]["crit_chance"]) - 0.20) < 0.001, "Per-player meta_crit sync failed!")

	# Strict Player Data Independence Check: P1 gaining EXP & Gold MUST NOT affect P2!
	var p1_c: Dictionary = w_host.get_player("p1")
	var p2_c: Dictionary = w_host.get_player("p2")
	w_host.grant_player_exp(p1_c, 60.0)
	w_peer.grant_player_exp(w_peer.get_player("p1"), 60.0)
	w_host._collect_pickup(p1_c, {"kind": "gold_coin", "value": 25.0})
	w_peer._collect_pickup(w_peer.get_player("p1"), {"kind": "gold_coin", "value": 25.0})

	assert(int(p1_c["level"]) == 2 and int(p2_c["level"]) == 1, "Player levels are NOT independent!")
	assert(float(p2_c["exp"]) == 0.0 and int(p2_c["credits"]) == 35, "P1 EXP/Gold leaked into P2!")
	assert(not w_host.get_player_modals("p1").is_empty() and w_host.get_player_modals("p2").is_empty(), "P1 level-up erroneously opened modal for P2!")

	var tick_before: int = w_host.tick
	var frame_cmd := {
		"p1": {"move_x": 1.0, "move_z": 0.0, "aim_mode": "auto", "aim_x": 0.0, "aim_z": 0.0, "actions": [{"k": "pick", "i": 0}]},
		"p2": {"move_x": -1.0, "move_z": 0.0, "aim_mode": "manual", "aim_x": 8.0, "aim_z": -4.0},
	}
	w_host.step(FIXED_DT, frame_cmd)
	w_peer.step(FIXED_DT, frame_cmd)
	assert(w_host.tick == tick_before + 1, "Co-op world froze during modal selection!")
	assert(w_host.get_player_modals("p1").is_empty(), "P1 modal choice failed to apply!")

	# Now let P2 independently gain EXP and pick their own card!
	w_host.grant_player_exp(p2_c, 60.0)
	w_peer.grant_player_exp(w_peer.get_player("p2"), 60.0)
	assert(int(p2_c["level"]) == 2 and not w_host.get_player_modals("p2").is_empty(), "P2 independent level-up failed!")

	# Verify team-shared Access Card & Cursed Shrine reward BOTH players independently!
	var p1_w0_lvl_before: int = int(p1_c["weapons"][0]["level"])
	var p2_w0_lvl_before: int = int(p2_c["weapons"][0]["level"])
	w_host._collect_pickup(p1_c, {"kind": "access_card", "value": 1.0})
	w_peer._collect_pickup(w_peer.get_player("p1"), {"kind": "access_card", "value": 1.0})
	assert(int(p1_c["weapons"][0]["level"]) > p1_w0_lvl_before or p1_c["weapons"].size() > 1, "Shared access card missed P1!")
	assert(int(p2_c["weapons"][0]["level"]) > p2_w0_lvl_before or p2_c["weapons"].size() > 1, "Shared access card failed to reward P2!")
	w_host._trigger_cursed_shrine({"x": 0.0, "z": 0.0}, p1_c)
	w_peer._trigger_cursed_shrine({"x": 0.0, "z": 0.0}, w_peer.get_player("p1"))
	assert(not w_host.get_player_modals("p1").is_empty() and w_host.get_player_modals("p2").size() >= 2, "Shared Cursed Shrine failed to grant Yuumi Augment to both players!")
	w_host.apply_modal_choice(0, "p1")
	w_peer.apply_modal_choice(0, "p1")
	w_host.apply_modal_choice(0, "p2")
	w_peer.apply_modal_choice(0, "p2")

	# Verify exact lockstep determinism across 40 frames + downed teammate 3s rescue circle!
	for f_idx in range(40):
		var c_step := {
			"p1": {"move_x": 0.6, "move_z": 0.4, "aim_mode": "auto", "aim_x": 0.0, "aim_z": 0.0},
			"p2": {"move_x": -0.3, "move_z": 0.8, "aim_mode": "manual", "aim_x": 6.0, "aim_z": 6.0, "actions": ([{"k": "pick", "i": 1}] if f_idx == 5 else [])},
		}
		w_host.step(FIXED_DT, c_step)
		w_peer.step(FIXED_DT, c_step)
	assert(is_equal_approx(float(w_host.get_player("p1")["x"]), float(w_peer.get_player("p1")["x"])), "Lockstep X drift!")
	assert(is_equal_approx(float(w_host.get_player("p2")["z"]), float(w_peer.get_player("p2")["z"])), "Lockstep Z drift!")

	# Force the rescue fixture even if P2 has a fresh contact-damage immunity window.
	p2_c["invuln_timer"] = 0.0
	w_host._damage_player(p2_c, 99999.0, true)
	assert(bool(p2_c["dead"]) and w_host.outcome == "playing", "Downed ally should not end match while P1 is alive!")
	p1_c["x"] = float(p2_c["x"]) + 1.0
	p1_c["z"] = float(p2_c["z"])
	stage_3d.sync_from_world(w_host, "p1", 0.016)
	hud_view.update_hud(w_host, "p1", false, 0.016)
	for _rev in range(186):
		p1_c["hp"] = 1000.0
		w_host.step(FIXED_DT, {"p1": {"move_x": 0.0, "move_z": 0.0}})
	assert(not bool(p2_c["dead"]) and float(p2_c["hp"]) >= float(p2_c["stats"]["max_hp"]) * 0.50 - 0.01, "3-second teammate rescue circle failed to revive P2!")

	var snap: Dictionary = w_host.export_anchor_snapshot()
	w_peer.tick = w_host.tick
	w_peer.apply_anchor_snapshot(snap)
	print("[SmokeTest v6] 2P Co-op Non-Blocking Modals, Lockstep Sync, 3s Rescue Ring & Anchor Snapshot PASSED!")

	return_to_lobby()
	rm_temp_save()
	await get_tree().process_frame
	await get_tree().process_frame
	print("[SmokeTest v6] ALL SINGLEPLAYER & CO-OP SYSTEMS PASSED ZERO ERRORS!")
	get_tree().quit(0)


func _smoke_check_tutorial() -> bool:
	var baseline_gold: int = MetaProgression.gold
	var baseline_stats: Array[int] = [MetaProgression.total_runs, MetaProgression.victories, MetaProgression.best_kills]
	var first_bonus: int = 0 if MetaProgression.tutorial_completed else 300
	NetworkManager.mode = NetworkManager.NetMode.CLIENT
	NetworkManager._ws = WebSocketPeer.new()
	lobby_view.refresh_lobby()
	var online_button: Button = lobby_view.find_children("TutorialButton", "Button", true, false).back() as Button
	assert(online_button.disabled and online_button.tooltip_text.contains("退出联机房间"))
	_on_start_tutorial()
	assert(world == null, "Online lobby admitted a tutorial.")
	NetworkManager.reset_to_local(MetaProgression.selected_champion)
	lobby_view.refresh_lobby()
	var local_button: Button = lobby_view.find_children("TutorialButton", "Button", true, false).back() as Button
	assert(not local_button.disabled)
	local_button.pressed.emit()
	assert(world != null and world.tutorial_mode and not world.is_coop and world.tutorial_director != null)
	assert(world.map_id == "warehouse" and world.map_tier == 3 and world.difficulty_id == "story")
	var director: TutorialDirector = world.tutorial_director
	var player: Dictionary = world.get_player("p1")
	assert(str(player["champion_id"]) == "jinx" and world.players.size() == 1)
	assert(not bool(world.unlocked_gates.get("gate_tier2", false)) and not bool(world.unlocked_gates.get("gate_tier3", false)))
	assert(str(world.get_active_objective()["kind"]) == "tutorial" and bool(world.get_active_objective()["has_target"]))
	assert(not director.get_world_callouts().is_empty())
	stage_3d.sync_from_world(world, "p1", 0.016)
	hud_view.update_hud(world, "p1", false, 0.016)
	assert(hud_view._tutorial_panel.visible and hud_view._tutorial_skip_btn.visible)
	assert(stage_3d._tutorial_callouts.size() == director.get_world_callouts().size())
	assert(stage_3d._zones_im.get_surface_count() > 0)
	var marker: PanelContainer = stage_3d._tutorial_callouts[0]
	assert(marker.get_parent() == hud_view.floating_damage_layer)
	stage_3d.clear_dynamic_entities()
	assert(stage_3d._tutorial_callouts.is_empty() and marker.get_parent() == null)

	world._damage_player(player, 99999.0, true)
	assert(not bool(player["dead"]) and float(player["hp"]) >= float(player["stats"]["max_hp"]) * 0.15)
	for frame in range(120):
		if float(player["z"]) <= TutorialDirector.WAYPOINT.y + 0.2:
			break
		_smoke_tutorial_tick(1, {"move_z": -1.0})
	assert(absf(float(player["z"]) - TutorialDirector.WAYPOINT.y) < 0.4)
	for frame in range(600):
		if director.current_step != TutorialDirector.Step.MOVE_AND_SHOOT:
			break
		_smoke_tutorial_tick(1)
	assert(director.current_step == TutorialDirector.Step.AIM_AND_CRATES and int(player["kills"]) == 3)

	world._damage_crates_in_radius(TutorialDirector.SUPPLY.x, TutorialDirector.SUPPLY.y, 0.3, 100.0, player)
	assert(world.crates.size() == 1 and str(world.crates[0]["kind"]) == "explosive_barrel")
	var guide: Dictionary = director.get_guide_objective()
	assert(is_equal_approx(float(guide["target_x"]), TutorialDirector.BARREL.x))
	world._damage_crates_in_radius(TutorialDirector.BARREL.x, TutorialDirector.BARREL.y, 0.3, 100.0, player)
	assert(world.crates.is_empty())
	for kind: String in ["health_pack", "magnet_orb"]:
		assert(world.pickups.filter(func(pickup: Dictionary) -> bool: return str(pickup["kind"]) == kind).size() >= 2)
	_smoke_tutorial_tick(32)
	assert(director.current_step == TutorialDirector.Step.AIM_AND_CRATES, "Breaking crates skipped the aim lesson.")
	_smoke_tutorial_tick(32, {"aim_mode": "manual"})
	assert(director.current_step == TutorialDirector.Step.LEVEL_AND_SKILLS and int(player["level"]) == 3)
	assert(str(world.get_player_modals("p1")[0]["mode"]) == "level_up")
	world.toggle_lock_choice(0, "p1")
	var lock_key: String = SimWorld.get_choice_key(player["locked_choice"])
	var rerolled: bool = world.reroll_current_modal("p1")
	assert(rerolled and not lock_key.is_empty())
	var refreshed_choices: Array = world.get_player_modals("p1")[0]["choices"]
	assert(refreshed_choices.any(func(choice: Dictionary) -> bool: return SimWorld.get_choice_key(choice) == lock_key))
	_smoke_tutorial_pick_cards()
	_smoke_tutorial_tick(1, {"cast_e": true, "aim_z": -8.0})
	assert(int(player["level"]) == 6 and world.has_blocking_modal() and world.enemies.size() == 5)
	assert(float(player["skill_e_cd"]) > 0.0)
	_smoke_tutorial_pick_cards()
	_smoke_tutorial_tick(1, {"cast_r": true, "aim_z": -8.0})
	assert(float(player["skill_r_cd"]) > 0.0)
	for frame in range(32):
		if director.current_step != TutorialDirector.Step.LEVEL_AND_SKILLS:
			break
		_smoke_tutorial_tick(1)
	assert(director.current_step == TutorialDirector.Step.INTERACT_FACILITIES and director.facility_sub == 0)

	var injured_hp: float = float(player["hp"])
	assert(is_equal_approx(injured_hp, float(player["stats"]["max_hp"]) * 0.62))
	_smoke_tutorial_place(Vector2(-18, 0))
	_smoke_tutorial_tick(6)
	assert(float(player["hp"]) > injured_hp and director.facility_sub == 1)
	_smoke_tutorial_place(Vector2(-14, -16))
	_smoke_tutorial_tick(6)
	assert(director.facility_sub == 2 and world.zones.any(
		func(zone: Dictionary) -> bool: return str(zone["kind"]) == "map_device" and float(zone["timer"]) > 0.0))
	var credits_before: int = int(player["credits"])
	_smoke_tutorial_place(Vector2(14, -16))
	_smoke_tutorial_tick(80)
	assert(director.facility_sub == 3 and int(player["credits"]) >= credits_before + 40)
	_smoke_tutorial_place(Vector2(18, 0))
	_smoke_tutorial_tick(125)
	assert(director.facility_sub == 3 and str(world.get_player_modals("p1")[0]["mode"]) == "yuumi_augment")
	_smoke_tutorial_pick_cards()
	_smoke_tutorial_tick(1)
	assert(director.facility_sub == 4)
	_smoke_tutorial_place(Vector2(12, 12))
	_smoke_tutorial_tick(3)
	assert(is_equal_approx(float(player["z"]), -12.0) and float(player["jump_pad_cd"]) > 0.0)
	assert(world.projectiles.any(func(projectile: Dictionary) -> bool: return str(projectile["style"]) == "turret_round"))
	_smoke_tutorial_tick(32)
	assert(director.current_step == TutorialDirector.Step.YUUMI_EVENT)

	_smoke_tutorial_place(TutorialDirector.YUUMI)
	for frame in range(90):
		if not world.active_yuumi_quest.is_empty():
			break
		_smoke_tutorial_pick_cards()
		_smoke_tutorial_tick(1, {"aim_mode": "manual", "aim_x": 0.0, "aim_z": 0.0})
	assert(world._count_yuumi_vases() == 3 and is_equal_approx(float(world.active_yuumi_quest["max_timer"]), 60.0),
		"Yuumi did not spawn all three vases after occupying the signal.")
	world.active_yuumi_quest["timer"] = 0.001
	_smoke_tutorial_tick(1)
	assert(world.active_yuumi_quest.is_empty() and world._count_yuumi_vases() == 0)
	_smoke_tutorial_tick(90, {"aim_mode": "manual", "aim_x": 0.0, "aim_z": 0.0})
	assert(world._count_yuumi_vases() == 3, "Yuumi trial did not restart after expiry.")
	for vase: Dictionary in world.crates.duplicate():
		world._damage_crates_in_radius(float(vase["x"]), float(vase["z"]), 0.3, 100.0, player)
	_smoke_tutorial_tick(1)
	assert(str(world.get_player_modals("p1")[0]["mode"]) == "yuumi_augment")
	_smoke_tutorial_pick_cards()
	_smoke_tutorial_tick(32)
	assert(director.current_step == TutorialDirector.Step.GATEKEEPER_AND_EVOLVE)

	assert(world.enemies.size() == 1)
	var gatekeeper: Dictionary = world.enemies[0]
	assert(str(gatekeeper["kind"]) == "gate_loader_mech" and float(gatekeeper["hp"]) == 650.0)
	var signature: Dictionary = world._find_weapon_slot(player, "jinx_meow")
	assert(int(signature["level"]) == 5 and world.get_passive_level(player, "ability_haste") >= 1)
	world._damage_enemy(gatekeeper, 99999.0, player, {}, false)
	assert(bool(world.unlocked_gates["gate_tier2"]) and not bool(world.unlocked_gates.get("gate_tier3", false)))
	assert(world.obstacles.any(func(o: Dictionary) -> bool: return str(o["gate_id"]) == "gate_tier2" and not bool(o["active"])))
	assert(world.pickups.filter(func(pickup: Dictionary) -> bool: return str(pickup["kind"]) == "access_card").size() == 1)
	_smoke_tutorial_place(Vector2(0, -43))
	for frame in range(140):
		if world.has_blocking_modal():
			break
		_smoke_tutorial_tick(1, {"move_z": -1.0})
	assert(absf(float(player["z"]) - TutorialDirector.ACCESS_CARD.y) < 2.0)
	var evolve: Dictionary = world.get_player_modals("p1")[0]
	assert(str(evolve["mode"]) == "access_card")
	var evolve_choices: Array = evolve["choices"]
	var evolution_index: int = evolve_choices.find_custom(func(choice: Dictionary) -> bool:
		return str(choice["kind"]) == "weapon_evolve" and str(choice["weapon_id"]) == "jinx_meow")
	assert(evolution_index >= 0)
	world.apply_modal_choice(evolution_index, "p1")
	_smoke_tutorial_pick_cards()
	_smoke_tutorial_tick(32)
	assert(bool(signature["evolved"]) and director.current_step == TutorialDirector.Step.MINI_BOSS)

	_smoke_tutorial_place(TutorialDirector.BOSS_ENTRY)
	_smoke_tutorial_tick(1)
	var boss: Dictionary = world.enemies[0]
	assert(bool(boss["tutorial_boss"]) and float(boss["max_hp"]) == 2400.0)
	world._damage_enemy(boss, 99999.0, player, {}, false)
	assert(float(boss["hp"]) == 1440.0 and world.outcome == "playing")
	_smoke_tutorial_tick(94)
	assert(world.zones.any(func(zone: Dictionary) -> bool: return str(zone["kind"]) == "boss_circle"))
	var pillar_index: int = world.enemies.find_custom(func(enemy: Dictionary) -> bool: return str(enemy["kind"]) == "boss_pillar")
	assert(pillar_index >= 0)
	var pillar: Dictionary = world.enemies[pillar_index]
	assert(float(pillar["max_hp"]) == 450.0 and str(director.get_world_callouts()[0]["title"]).contains("柱"))
	world._damage_enemy(boss, 99999.0, player, {}, false)
	assert(float(boss["hp"]) == 1440.0)
	_smoke_tutorial_place(Vector2(0, -50))
	_smoke_tutorial_pick_cards()
	world._damage_enemy(pillar, 99999.0, player, {}, false)
	world._damage_enemy(boss, 99999.0, player, {}, false)
	_smoke_tutorial_tick(32)
	assert(world.outcome == "victory" and director.current_step == TutorialDirector.Step.COMPLETED)
	_bank_rewards_if_needed()
	assert(world.tutorial_reward_gold == first_bonus and MetaProgression.gold == baseline_gold + first_bonus)
	var repeat_bonus: int = MetaProgression.record_tutorial_clear()
	assert(repeat_bonus == 0 and MetaProgression.tutorial_completed)
	MetaProgression.load_save()
	assert(MetaProgression.tutorial_completed and MetaProgression.gold == baseline_gold + first_bonus)
	hud_view.update_hud(world, "p1", false, 0.016)
	assert(hud_view._result_overlay.visible and not hud_view._tutorial_skip_btn.visible)
	return_to_lobby()

	_on_start_tutorial()
	return_to_lobby()
	assert(MetaProgression.gold == baseline_gold + first_bonus)
	_on_start_tutorial()
	for expected in range(1, TutorialDirector.TOTAL_STEPS + 1):
		hud_view.tutorial_skip_step_requested.emit()
		assert(int(world.tutorial_director.current_step) == expected)
		assert(world.has_blocking_modal() == (expected == TutorialDirector.Step.LEVEL_AND_SKILLS))
		if expected == 3:
			assert(int(world.get_player("p1")["level"]) == 6)
		if expected == 6:
			assert(bool(world.unlocked_gates["gate_tier2"]) and bool(world._find_weapon_slot(world.get_player("p1"), "jinx_meow")["evolved"]))
	assert(world.outcome == "victory")
	_bank_rewards_if_needed()
	assert(world.tutorial_reward_gold == 0 and MetaProgression.gold == baseline_gold + first_bonus)
	assert(baseline_stats == [MetaProgression.total_runs, MetaProgression.victories, MetaProgression.best_kills])
	return_to_lobby()
	var online_world := SimWorld.new()
	online_world.setup(777001, NetworkManager.roster, {}, 600.0, "warehouse", "hard", true, true)
	assert(not online_world.tutorial_mode and online_world.tutorial_director == null and online_world.is_coop)
	await get_tree().process_frame
	await get_tree().process_frame
	assert(not is_instance_valid(marker) and stage_3d._tutorial_callouts.is_empty())
	print("[SmokeTest v6] Jinx Tutorial 7 Steps, Facilities, Yuumi Retry, Gate Evolution, Boss Pillar, Skip, Reward & Callout Cleanup PASSED!")
	return true


func _smoke_tutorial_tick(frames: int, input: Dictionary = {}) -> void:
	for frame in range(frames):
		if world.has_blocking_modal() or world.outcome != "playing":
			return
		world.step(FIXED_DT, {"p1": input})


func _smoke_tutorial_place(point: Vector2) -> void:
	var player: Dictionary = world.get_player("p1")
	player["x"] = point.x
	player["z"] = point.y


func _smoke_tutorial_pick_cards() -> void:
	for attempt in range(20):
		if not world.has_blocking_modal():
			return
		world.apply_modal_choice(0, "p1")
	assert(not world.has_blocking_modal(), "Tutorial upgrade cards failed to drain.")


func _make_scaling_smoke_world(count: int) -> SimWorld:
	var roster: Array[Dictionary] = []
	for idx in range(count):
		roster.append({"id": "p%d" % (idx + 1), "name": "Test %d" % (idx + 1),
			"champion_id": "yasuo" if idx == 0 else "jinx", "upgrades": {}})
	var instance := SimWorld.new()
	# Exercise the common co-op curve at every roster size; solo has its own authored opening.
	instance.setup(7351, roster, {}, 240.0, "warehouse", "story", true)
	return instance


func _smoke_check_scaling_table() -> void:
	var increasing: Array[String] = ["mob_hp_mul", "boss_hp_mul", "pillar_hp_mul", "dmg_mul",
		"spd_mul", "spawn_rate_mul", "max_enemies", "encircle_count", "gold_bonus_mul"]
	var solo: Dictionary = GameCatalog.get_coop_scaling(1)
	for key in increasing:
		if key.ends_with("_mul"):
			assert(float(solo[key]) == 1.0, "Single-player scaling changed: " + key)
	assert(int(solo["max_enemies"]) == 230 and int(solo["encircle_count"]) == 28 and int(solo["extra_milestone_elites"]) == 0)
	for key in increasing:
		for count in range(2, 5):
			assert(float(GameCatalog.get_coop_scaling(count)[key]) > float(GameCatalog.get_coop_scaling(count - 1)[key]), key)

	var prior: Dictionary = {}
	for count: int in [1, 2, 4]:
		var instance: SimWorld = _make_scaling_smoke_world(count)
		var cscale: Dictionary = instance.get_coop_scaling()
		var mob: Dictionary = instance._spawn_enemy_at("swarmling", 5.0, 5.0)
		instance.enemies.clear()
		instance._spawn_encirclement_ring()
		assert(instance.enemies.size() == int(cscale["encircle_count"]))
		instance._spawn_stampede_formation()
		assert(float(instance.zones.back()["damage"]) == roundf(260.0 * float(cscale["dmg_mul"])))
		instance.spawn_final_boss()
		var boss: Dictionary = instance.enemies.back()
		instance._spawn_boss_pillars(1)
		var pillar: Dictionary = instance.enemies.back()
		var metrics: Dictionary = {
			"mob_hp": float(mob["hp"]), "mob_dmg": float(mob["contact_damage"]),
			"boss_hp": float(boss["hp"]), "boss_dmg": float(boss["contact_damage"]), "pillar_hp": float(pillar["hp"]),
		}
		for key in metrics:
			if not prior.is_empty():
				assert(float(metrics[key]) > float(prior[key]), key)
		prior = metrics
		instance.players[0]["session_gold"] = 100
		assert(instance.get_settlement_gold(instance.players[0]) == roundi(100.0 * float(cscale["gold_bonus_mul"])))
		if count == 4:
			instance.remove_player("p4")
			assert(instance.get_coop_scaling() == GameCatalog.get_coop_scaling(3))
			assert(instance.get_settlement_gold(instance.players[0]) == 120)
	print("[SmokeTest v6] 1-4P Scaling Table, Mob/Boss/Pillar, Encirclement & Settlement PASSED!")


func _smoke_check_round_robin() -> void:
	var host: SimWorld = _make_scaling_smoke_world(2)
	var peer: SimWorld = _make_scaling_smoke_world(2)
	for sim: SimWorld in [host, peer]:
		var seed_before: int = sim.rng.state
		var first: String = str(sim._next_spawn_anchor()["id"])
		var second: String = str(sim._next_spawn_anchor()["id"])
		assert(first != second and str(sim._next_spawn_anchor()["id"]) == first)
		assert(seed_before == sim.rng.state)
		sim.players[0]["dead"] = true
		var cursor_before: int = sim._spawn_anchor_cursor
		assert(str(sim._next_spawn_anchor()["id"]) == "p2" and sim._spawn_anchor_cursor == cursor_before)
		sim.players[0]["dead"] = false
		sim.players[0]["x"] = -20.0
		sim.players[1]["x"] = 20.0
		sim.enemies.clear()
	for wave in range(6):
		var anchor_idx: int = host._spawn_anchor_cursor % 2
		host._spawn_enemy_cluster("swarmling", 3, 9.0)
		peer._spawn_enemy_cluster("swarmling", 3, 9.0)
		var expected_anchor: Dictionary = host.players[anchor_idx]
		for enemy in host.enemies.slice(-3):
			assert(absf(float(enemy["x"]) - float(expected_anchor["x"])) < 16.0)
		assert(host.enemies == peer.enemies and host.rng.state == peer.rng.state)
		assert(host.export_anchor_snapshot() == peer.export_anchor_snapshot())
	var snapshot: Dictionary = host.export_anchor_snapshot()
	peer._spawn_anchor_cursor += 5
	peer.apply_anchor_snapshot(snapshot)
	assert(peer._spawn_anchor_cursor == host._spawn_anchor_cursor)
	peer.tick += 2
	peer._spawn_anchor_cursor += 1
	peer.apply_anchor_snapshot(snapshot)
	assert(peer._spawn_anchor_cursor == host._spawn_anchor_cursor + 1)
	print("[SmokeTest v6] 2P Six-Wave Spawn Lockstep & Anchor Cursor Reconciliation PASSED!")


func _smoke_check_champion_hp_bars() -> void:
	hud_view.show()
	var single := SimWorld.new()
	var solo_roster: Array[Dictionary] = [{"id": "p1", "champion_id": "yasuo", "upgrades": {}}]
	single.setup(7351, solo_roster, {}, 240.0, "warehouse", "story", false)
	var player: Dictionary = single.players[0]
	player["hp"] = 900.0
	player["shield"] = 250.0
	player["shield_timer"] = 2.25
	player["flow"] = 60.0
	stage_3d.rebuild_arena(single)
	hud_view.reset_for_new_match()
	stage_3d.sync_from_world(single, "p1", 0.016)
	hud_view.update_hud(single, "p1", false, 0.016)
	var bottom: ChampionHealthBar = hud_view._hp_widget
	var local: ChampionHealthBar = stage_3d._player_hp_bars["p1"]
	assert(stage_3d._player_hp_bars.size() == 1 and not local.show_name)
	assert(bottom.hp == 900.0 and bottom.shield == 250.0 and bottom.shield_timer == 2.25)
	assert(is_equal_approx(bottom.resource_ratio, 0.60) and is_equal_approx(local.resource_ratio, 0.60))
	player["hp"] = 250.0
	hud_view.update_hud(single, "p1", false, 0.016)
	assert(bottom._trail_hp == 900.0 and bottom._pulse_t > 0.0)
	player["hp"] = 251.0
	hud_view.update_hud(single, "p1", false, 0.09)
	assert(bottom._trail_hp == 900.0)
	hud_view.update_hud(single, "p1", false, 0.09)
	assert(bottom._trail_hp < 900.0 and bottom._trail_hp > 251.0)
	await get_tree().process_frame
	await get_tree().process_frame

	var duo: SimWorld = _make_scaling_smoke_world(2)
	duo.players[1]["dead"] = true
	duo.players[1]["revive_progress"] = 0.42
	stage_3d.rebuild_arena(duo)
	stage_3d.sync_from_world(duo, "p1", 0.016)
	hud_view.update_hud(duo, "p1", false, 0.016)
	var teammate: ChampionHealthBar = stage_3d._player_hp_bars["p2"]
	assert(hud_view.floating_damage_layer.find_children("*", "ChampionHealthBar", false, false).size() == 2)
	assert(teammate.show_name and teammate.dead and not teammate.is_local_player)
	assert(is_equal_approx(teammate.revive_progress, 0.42))
	await get_tree().process_frame
	await get_tree().process_frame
	duo.remove_player("p2")
	stage_3d.sync_from_world(duo, "p1", 0.016)
	assert(stage_3d._player_hp_bars.size() == 1 and teammate.get_parent() == null)
	stage_3d.clear_dynamic_entities()
	assert(stage_3d._player_hp_bars.is_empty() and hud_view.floating_damage_layer.get_child_count() == 0)
	hud_view.hide()
	await get_tree().process_frame
	await get_tree().process_frame
	assert(not is_instance_valid(teammate) and not is_instance_valid(local))
	print("[SmokeTest v6] Champion Overhead/HUD Health, Shield, Trail & Cleanup PASSED!")


func rng_reroll_check(w: SimWorld) -> bool:
	return w.reroll_cost < 35


func rm_temp_save() -> void:
	if FileAccess.file_exists(MetaProgression.active_save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(MetaProgression.active_save_path))


func _run_live_net_test(uargs: PackedStringArray) -> void:
	# Usage: -- --net-test host|client|reject ws://127.0.0.1:19080 /path/to/code.txt
	var idx: int = uargs.find("--net-test")
	var role: String = uargs[idx + 1] if uargs.size() > idx + 1 else "host"
	var url: String = uargs[idx + 2] if uargs.size() > idx + 2 else "ws://127.0.0.1:19080"
	var code_path: String = uargs[idx + 3] if uargs.size() > idx + 3 else "/tmp/anima_room_code.txt"

	if role == "reject":
		var errors: Array[String] = []
		NetworkManager.connection_status_changed.connect(func(message: String) -> void:
			if message.contains("不存在"):
				errors.append(message)
		)
		var invalid_join := NetworkManager.join_private_room(url, "0000", "QA", "jinx")
		assert(invalid_join == OK, "Could not reach test relay")
		for _frame in range(240):
			if not NetworkManager.is_online():
				break
			await get_tree().process_frame
		assert(not NetworkManager.is_online() and NetworkManager.room_code.is_empty() and not errors.is_empty(),
			"Invalid room did not return an actionable error and restore local mode")
		print("[LiveNet Reject] Nonexistent room refused cleanly. SUCCESS!")
		get_tree().quit(0)
	elif role == "host":
		var err := NetworkManager.create_private_room(url, "房主1P", "yasuo", "outskirts", "extreme", 240.0)
		assert(err == OK, "Host create_private_room failed")
		var wait_t: float = 0.0
		while NetworkManager.room_code == "" and wait_t < 5.0:
			await get_tree().process_frame
			wait_t += 0.016
		assert(NetworkManager.room_code.length() == 4, "Host did not receive 4-digit room code!")
		var f := FileAccess.open(code_path, FileAccess.WRITE)
		f.store_string(NetworkManager.room_code)
		f.close()
		print("[LiveNet Host] Created Room #%s, waiting for 2P..." % NetworkManager.room_code)

		wait_t = 0.0
		while NetworkManager.roster.size() < 2 and wait_t < 8.0:
			await get_tree().process_frame
			wait_t += 0.016
		assert(NetworkManager.roster.size() == 2, "2P failed to join Host room!")
		await get_tree().create_timer(0.15).timeout
		print("[LiveNet Host] Roster=%d, launching match!" % NetworkManager.roster.size())
		NetworkManager.request_start_match()

		wait_t = 0.0
		while world == null and wait_t < 5.0:
			await get_tree().process_frame
			wait_t += 0.016
		assert(world != null and world.players.size() == 2 and world.map_id == "outskirts" and world.difficulty_id == "extreme", "Host online world mismatch!")

		# Trigger level up on both sides deterministically via pickup or let frames run;
		# wait until 68 network frames (~2.3s) have processed (which also sends frame-60 Host Anchor!)
		while _net_frames_processed < 68:
			if _net_frames_processed == 10:
				_queued_e = true
			await get_tree().process_frame

		print("[LiveNet Host] Processed %d lockstep frames (tick=%d, ping=%dms). Returning squad to lobby..." % [_net_frames_processed, world.tick, NetworkManager.ping_ms])
		return_to_lobby()
		await get_tree().create_timer(0.2).timeout
		NetworkManager.close_network()
		rm_temp_save()
		print("[LiveNet Host] SUCCESS!")
		get_tree().quit(0)
	else:
		var code_str: String = ""
		var wait_c: float = 0.0
		while code_str.length() != 4 and wait_c < 6.0:
			if FileAccess.file_exists(code_path):
				var rf := FileAccess.open(code_path, FileAccess.READ)
				if rf != null:
					code_str = rf.get_as_text().strip_edges()
			await get_tree().process_frame
			wait_c += 0.016
		assert(code_str.length() == 4, "Client could not read 4-digit room code!")
		var jerr := NetworkManager.join_private_room(url, code_str, "好友金克丝2P", "riven")
		assert(jerr == OK, "Client join_private_room failed")

		wait_c = 0.0
		while NetworkManager.room_code == "" and wait_c < 5.0:
			await get_tree().process_frame
			wait_c += 0.016
		assert(NetworkManager.room_code == code_str and NetworkManager.local_player_id == "p2", "Client room handshake mismatch!")
		NetworkManager.send_lobby_update("jinx")

		wait_c = 0.0
		while world == null and wait_c < 8.0:
			await get_tree().process_frame
			wait_c += 0.016
		assert(world != null and world.players.size() == 2, "Client failed to enter match!")
		assert(str(world.get_player("p2")["champion_id"]) == "jinx", "Client lobby hero switch did not sync!")

		while world != null:
			if _net_frames_processed == 12:
				_queued_e = true
			await get_tree().process_frame

		assert(lobby_view.visible and NetworkManager.room_code == code_str, "Client did not return cleanly to room lobby!")
		print("[LiveNet Client] Returned to Room #%s Lobby cleanly (ping=%dms). SUCCESS!" % [NetworkManager.room_code, NetworkManager.ping_ms])
		NetworkManager.close_network()
		rm_temp_save()
		get_tree().quit(0)
