class_name BattleHudView
extends Control
## Strategic Roguelike HUD (v3):
## - Economy & Luck Panel: Tactical Credits, Next 30s Interest Payout, Current Luck
## - Live 4-Synergy Trait Tracker (highlighting active 2-piece / 4-piece breakpoints!)
## - Card Picker with 4-Tier Rarity Borders, Paid Reroll `[F]`, and Card Lock `[🔒]`

signal aim_mode_toggle_requested
signal pause_toggle_requested
signal mute_toggle_requested
signal modal_choice_selected(choice_index: int)
signal modal_reroll_requested
signal modal_lock_toggled(choice_index: int)
signal debug_boost_requested
signal debug_boss_requested
signal return_to_lobby_requested
signal tutorial_skip_step_requested()

var floating_damage_layer: Control
var radar: MinimapRadar

var _timer_lbl: Label
var _wave_lbl: Label
var _credits_lbl: Label
var _interest_lbl: Label
var _luck_lbl: Label
var _traits_lbl: Label
var _squad_panel: PanelContainer
var _squad_lbl: Label
var _squad_scaling_lbl: Label

var _gold_lbl: Label
var _kill_lbl: Label
var _mute_btn: Button

var _obj_panel: PanelContainer
var _obj_title: Label
var _obj_detail: Label
var _obj_bar: ProgressBar
var _tutorial_panel: PanelContainer
var _tutorial_title: Label
var _tutorial_detail: Label
var _tutorial_progress: ProgressBar
var _tutorial_skip_btn: Button

var _banner_panel: PanelContainer
var _banner_main: Label
var _banner_sub: Label
var _banner_timer: float = 0.0

var _lv_lbl: Label
var _exp_bar: ProgressBar
var _aim_btn: Button
var _hp_widget: ChampionHealthBar
var _skill_e_lbl: Label
var _skill_r_lbl: Label
var _stats_lbl: Label

var _weapon_slot_labels: Array[Label] = []
var _weapon_slot_panels: Array[PanelContainer] = []
var _passive_slot_labels: Array[Label] = []
var _passive_slot_panels: Array[PanelContainer] = []

var _modal_overlay: ColorRect
var _modal_box: VBoxContainer
var _pause_overlay: ColorRect
var _pause_box: VBoxContainer
var _result_overlay: ColorRect
var _result_box: VBoxContainer

var _shown_modal_sig: String = ""
var _shown_outcome: String = ""
var _pause_rendered: bool = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_hud()


func _build_hud() -> void:
	floating_damage_layer = Control.new()
	floating_damage_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	floating_damage_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(floating_damage_layer)

	var top_margin := MarginContainer.new()
	top_margin.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_margin.add_theme_constant_override("margin_left", 16)
	top_margin.add_theme_constant_override("margin_right", 16)
	top_margin.add_theme_constant_override("margin_top", 12)
	top_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top_margin)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_margin.add_child(top_row)

	# Top-Left: Clock + Economy/Interest/Luck + Active Synergy Traits!
	var left_stack := VBoxContainer.new()
	left_stack.add_theme_constant_override("separation", 6)
	left_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(left_stack)

	var clock_panel := PanelContainer.new()
	clock_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.06, 0.09, 0.18, 0.90), Color("#4deeea"), 1, 10, 9)
	)
	var clock_row := HBoxContainer.new()
	clock_row.add_theme_constant_override("separation", 10)
	clock_panel.add_child(clock_row)

	_timer_lbl = Label.new()
	_timer_lbl.text = "00:00"
	_timer_lbl.add_theme_font_size_override("font_size", 21)
	clock_row.add_child(_timer_lbl)

	_wave_lbl = Label.new()
	_wave_lbl.text = "第 1 波"
	_wave_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	clock_row.add_child(_wave_lbl)
	left_stack.add_child(clock_panel)

	var econ_panel := PanelContainer.new()
	econ_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.08, 0.10, 0.20, 0.92), Color("#ffc845"), 1, 9, 8)
	)
	var e_vbox := VBoxContainer.new()
	e_vbox.add_theme_constant_override("separation", 4)
	econ_panel.add_child(e_vbox)

	var econ_row := HBoxContainer.new()
	econ_row.add_theme_constant_override("separation", 10)
	_credits_lbl = Label.new()
	_credits_lbl.add_theme_color_override("font_color", Color("#ffe066"))
	_credits_lbl.add_theme_font_size_override("font_size", 13)
	econ_row.add_child(_credits_lbl)

	_interest_lbl = Label.new()
	_interest_lbl.hide()
	_interest_lbl.add_theme_color_override("font_color", Color("#38f2af"))
	_interest_lbl.add_theme_font_size_override("font_size", 12)
	econ_row.add_child(_interest_lbl)

	_luck_lbl = Label.new()
	_luck_lbl.add_theme_color_override("font_color", Color("#c77dff"))
	_luck_lbl.add_theme_font_size_override("font_size", 12)
	econ_row.add_child(_luck_lbl)
	e_vbox.add_child(econ_row)

	_traits_lbl = Label.new()
	_traits_lbl.hide()
	_traits_lbl.add_theme_color_override("font_color", Color("#cbd5e1"))
	_traits_lbl.add_theme_font_size_override("font_size", 11)
	e_vbox.add_child(_traits_lbl)
	left_stack.add_child(econ_panel)

	_squad_panel = PanelContainer.new()
	_squad_panel.visible = false
	_squad_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.06, 0.12, 0.18, 0.92), Color("#38f2af"), 1, 9, 7)
	)
	_squad_lbl = Label.new()
	_squad_lbl.add_theme_color_override("font_color", Color("#72efdd"))
	_squad_lbl.add_theme_font_size_override("font_size", 11)
	var squad_stack := VBoxContainer.new()
	_squad_panel.add_child(squad_stack)
	squad_stack.add_child(_squad_lbl)
	_squad_scaling_lbl = Label.new()
	_squad_scaling_lbl.add_theme_color_override("font_color", Color("#ffd166"))
	_squad_scaling_lbl.add_theme_font_size_override("font_size", 11)
	squad_stack.add_child(_squad_scaling_lbl)
	left_stack.add_child(_squad_panel)

	var center_spacer := Control.new()
	center_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(center_spacer)

	_obj_panel = PanelContainer.new()
	_obj_panel.custom_minimum_size = Vector2(450, 0)
	_obj_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_obj_panel.visible = false
	_obj_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.10, 0.06, 0.16, 0.94), Color("#ff3b6b"), 2, 10, 10)
	)
	var obj_vbox := VBoxContainer.new()
	obj_vbox.add_theme_constant_override("separation", 4)
	_obj_panel.add_child(obj_vbox)

	var obj_head := HBoxContainer.new()
	_obj_title = Label.new()
	_obj_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_obj_title.add_theme_font_size_override("font_size", 14)
	obj_head.add_child(_obj_title)
	_obj_detail = Label.new()
	_obj_detail.add_theme_color_override("font_color", Color("#ffe066"))
	_obj_detail.add_theme_font_size_override("font_size", 12)
	obj_head.add_child(_obj_detail)
	obj_vbox.add_child(obj_head)

	_obj_bar = ProgressBar.new()
	_obj_bar.show_percentage = false
	_obj_bar.max_value = 100.0
	_obj_bar.custom_minimum_size = Vector2(0, 10)
	_obj_bar.add_theme_stylebox_override("fill", UiThemeHelper.make_panel_box(Color("#ff3b6b"), Color.TRANSPARENT, 0, 4, 0))
	obj_vbox.add_child(_obj_bar)
	top_row.add_child(_obj_panel)

	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(right_spacer)

	# Top-Right: Meta Gold + Kills + Radar
	var right_stack := VBoxContainer.new()
	right_stack.add_theme_constant_override("separation", 8)
	right_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(right_stack)

	var right_bar := HBoxContainer.new()
	right_bar.add_theme_constant_override("separation", 8)
	right_stack.add_child(right_bar)

	_gold_lbl = Label.new()
	_gold_lbl.text = "🪙 局外金 0"
	_gold_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	_gold_lbl.add_theme_font_size_override("font_size", 12)
	right_bar.add_child(_gold_lbl)

	_kill_lbl = Label.new()
	_kill_lbl.text = " 👾 0 "
	right_bar.add_child(_kill_lbl)

	_mute_btn = Button.new()
	_mute_btn.text = "🔊"
	_mute_btn.pressed.connect(func() -> void: mute_toggle_requested.emit())
	right_bar.add_child(_mute_btn)

	var pause_btn := Button.new()
	pause_btn.text = "📖 图鉴/配方 [Space]"
	pause_btn.pressed.connect(func() -> void: pause_toggle_requested.emit())
	right_bar.add_child(pause_btn)

	var radar_holder := HBoxContainer.new()
	radar_holder.alignment = BoxContainer.ALIGNMENT_END
	radar_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radar = MinimapRadar.new()
	radar_holder.add_child(radar)
	right_stack.add_child(radar_holder)
	_build_tutorial_objective(right_stack)

	_banner_panel = PanelContainer.new()
	_banner_panel.visible = false
	_banner_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner_panel.position = Vector2(-260, 96)
	_banner_panel.custom_minimum_size = Vector2(520, 0)
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.06, 0.10, 0.22, 0.94), Color("#ffc845"), 2, 10, 12)
	)
	var b_vbox := VBoxContainer.new()
	_banner_main = Label.new()
	_banner_main.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_main.add_theme_font_size_override("font_size", 16)
	b_vbox.add_child(_banner_main)
	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_color_override("font_color", Color("#9ab0d6"))
	_banner_sub.add_theme_font_size_override("font_size", 12)
	b_vbox.add_child(_banner_sub)
	_banner_panel.add_child(b_vbox)
	add_child(_banner_panel)

	# Bottom MOBA Dock
	var bot_margin := MarginContainer.new()
	bot_margin.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bot_margin.add_theme_constant_override("margin_left", 18)
	bot_margin.add_theme_constant_override("margin_right", 18)
	bot_margin.add_theme_constant_override("margin_bottom", 12)
	add_child(bot_margin)

	var dock_panel := PanelContainer.new()
	dock_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.06, 0.09, 0.18, 0.92), Color(0.30, 0.93, 0.92, 0.35), 1, 14, 12)
	)
	bot_margin.add_child(dock_panel)

	var dock_row := HBoxContainer.new()
	dock_row.add_theme_constant_override("separation", 14)
	dock_panel.add_child(dock_row)

	var w_col := VBoxContainer.new()
	w_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var w_title := Label.new()
	w_title.text = "武器 (5)"
	w_title.add_theme_color_override("font_color", Color("#9ab0d6"))
	w_title.add_theme_font_size_override("font_size", 11)
	w_col.add_child(w_title)

	var w_grid := GridContainer.new()
	w_grid.columns = 5
	w_grid.add_theme_constant_override("h_separation", 6)
	for _i in range(SimWorld.MAX_WEAPON_SLOTS):
		var sp := PanelContainer.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.custom_minimum_size = Vector2(70, 44)
		var sl := Label.new()
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sl.add_theme_font_size_override("font_size", 11)
		sp.add_child(sl)
		w_grid.add_child(sp)
		_weapon_slot_panels.append(sp)
		_weapon_slot_labels.append(sl)
	w_col.add_child(w_grid)
	dock_row.add_child(w_col)

	var c_col := VBoxContainer.new()
	c_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_col.size_flags_stretch_ratio = 1.2
	c_col.add_theme_constant_override("separation", 5)

	var exp_row := HBoxContainer.new()
	exp_row.add_theme_constant_override("separation", 8)
	_lv_lbl = Label.new()
	_lv_lbl.text = "Lv.1"
	_lv_lbl.add_theme_color_override("font_color", Color("#4deeea"))
	exp_row.add_child(_lv_lbl)

	_exp_bar = ProgressBar.new()
	_exp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_exp_bar.custom_minimum_size = Vector2(0, 10)
	_exp_bar.show_percentage = false
	_exp_bar.max_value = 100.0
	_exp_bar.add_theme_stylebox_override("fill", UiThemeHelper.make_panel_box(Color("#ff4fd8"), Color.TRANSPARENT, 0, 4, 0))
	exp_row.add_child(_exp_bar)

	_aim_btn = Button.new()
	_aim_btn.text = "🎯 自动瞄准 [C]"
	_aim_btn.pressed.connect(func() -> void: aim_mode_toggle_requested.emit())
	exp_row.add_child(_aim_btn)
	c_col.add_child(exp_row)

	_hp_widget = ChampionHealthBar.new()
	_hp_widget.style = ChampionHealthBar.BarStyle.HUD_BOTTOM
	c_col.add_child(_hp_widget)

	var skill_row := HBoxContainer.new()
	skill_row.add_theme_constant_override("separation", 10)
	_skill_e_lbl = Label.new()
	_skill_e_lbl.text = "[E] 3级解锁"
	skill_row.add_child(_skill_e_lbl)

	_skill_r_lbl = Label.new()
	_skill_r_lbl.text = "[R] 6级解锁"
	skill_row.add_child(_skill_r_lbl)

	_stats_lbl = Label.new()
	_stats_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	_stats_lbl.add_theme_font_size_override("font_size", 11)
	skill_row.add_child(_stats_lbl)
	c_col.add_child(skill_row)
	dock_row.add_child(c_col)

	var p_col := VBoxContainer.new()
	p_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p_title := Label.new()
	p_title.text = "被动属性 (6)"
	p_title.add_theme_color_override("font_color", Color("#9ab0d6"))
	p_title.add_theme_font_size_override("font_size", 11)
	p_col.add_child(p_title)

	var p_grid := GridContainer.new()
	p_grid.columns = 6
	p_grid.add_theme_constant_override("h_separation", 6)
	for _i in range(SimWorld.MAX_PASSIVE_SLOTS):
		var sp := PanelContainer.new()
		sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sp.custom_minimum_size = Vector2(58, 44)
		var sl := Label.new()
		sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		sl.add_theme_font_size_override("font_size", 11)
		sp.add_child(sl)
		p_grid.add_child(sp)
		_passive_slot_panels.append(sp)
		_passive_slot_labels.append(sl)
	p_col.add_child(p_grid)
	dock_row.add_child(p_col)

	_modal_overlay = _make_centered_overlay()
	_modal_box = _modal_overlay.get_meta("box") as VBoxContainer
	add_child(_modal_overlay)

	_pause_overlay = _make_centered_overlay()
	_pause_box = _pause_overlay.get_meta("box") as VBoxContainer
	add_child(_pause_overlay)

	_result_overlay = _make_centered_overlay()
	_result_box = _result_overlay.get_meta("box") as VBoxContainer
	add_child(_result_overlay)


func _make_centered_overlay() -> ColorRect:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.03, 0.05, 0.12, 0.82)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.visible = false

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(960, 0)
	card.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.07, 0.10, 0.22, 0.97), Color("#4deeea"), 2, 16, 20)
	)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)
	backdrop.set_meta("box", vbox)
	return backdrop


func _build_tutorial_objective(parent: VBoxContainer) -> void:
	_tutorial_panel = PanelContainer.new()
	_tutorial_panel.custom_minimum_size.x = 308.0
	_tutorial_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_tutorial_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tutorial_panel.hide()
	_tutorial_panel.add_theme_stylebox_override("panel",
		UiThemeHelper.make_panel_box(Color("#19243b"), Color("#ffe066"), 2, 9, 10))
	parent.add_child(_tutorial_panel)
	parent.move_child(_tutorial_panel, 1)

	var content := VBoxContainer.new()
	_tutorial_panel.add_child(content)
	_tutorial_title = Label.new()
	_tutorial_title.add_theme_color_override("font_color", Color("#ffe066"))
	_tutorial_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_tutorial_title)
	_tutorial_detail = Label.new()
	_tutorial_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_detail.add_theme_font_size_override("font_size", 13)
	content.add_child(_tutorial_detail)
	_tutorial_progress = ProgressBar.new()
	_tutorial_progress.show_percentage = false
	_tutorial_progress.max_value = 1.0
	_tutorial_progress.step = 0.0
	_tutorial_progress.custom_minimum_size.y = 7.0
	_tutorial_progress.add_theme_stylebox_override("fill",
		UiThemeHelper.make_panel_box(Color("#ffe066"), Color.TRANSPARENT, 0, 4, 0))
	content.add_child(_tutorial_progress)
	_tutorial_skip_btn = _make_tutorial_skip_button()
	_tutorial_skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	content.add_child(_tutorial_skip_btn)


func _make_tutorial_skip_button() -> Button:
	var button := Button.new()
	button.text = "⏭ 跳过本步"
	button.pressed.connect(func() -> void: tutorial_skip_step_requested.emit())
	return button


func reset_for_new_match() -> void:
	_hp_widget.reset_state()
	_shown_modal_sig = ""
	_shown_outcome = ""
	_pause_rendered = false
	_modal_overlay.visible = false
	_pause_overlay.visible = false
	_result_overlay.visible = false
	_banner_panel.visible = false
	_tutorial_panel.hide()


func set_mute_icon(is_muted: bool) -> void:
	_mute_btn.text = "🔇" if is_muted else "🔊"


func show_banner(ev: Dictionary) -> void:
	_banner_panel.visible = true
	_banner_main.text = str(ev.get("text", ""))
	_banner_sub.text = str(ev.get("subtext", ""))
	_banner_sub.visible = _banner_sub.text != ""
	_banner_timer = 3.6


func update_hud(world: SimWorld, local_pid: String, is_paused: bool, dt: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= dt
		if _banner_timer <= 0.0:
			_banner_panel.visible = false

	radar.update_radar(world, local_pid)

	var mins: int = int(world.elapsed_time) / 60
	var secs: int = int(world.elapsed_time) % 60
	var bmins: int = int(world.target_boss_time) / 60
	var bsecs: int = int(world.target_boss_time) % 60
	var d_badge: String = "💀极难" if world.difficulty_id == "extreme" else ("🔥困难" if world.difficulty_id == "hard" else "📖剧情")
	_timer_lbl.text = "%02d:%02d" % [mins, secs]
	_wave_lbl.text = ("[%s] 🔒 20m锁场统帅决战" % d_badge) if world.boss_spawned else ("[%s] 第 %d 波 · %02d:%02d 决战" % [d_badge, world.wave_index, bmins, bsecs])

	var p: Dictionary = world.get_player(local_pid)
	var p_credits: int = int(p["credits"])
	var p_reroll: int = int(p["reroll_cost"])
	var p_locked: Dictionary = p["locked_choice"]
	var p_modals: Array = world.get_player_modals(local_pid)

	var next_interest: int = world.get_interest_payout(p)
	_credits_lbl.text = "⚡ 搜卡币 %d" % p_credits
	_interest_lbl.visible = next_interest > 0
	_interest_lbl.text = "利息 +%d (%.0fs)" % [next_interest, ceilf(world.interest_timer)]
	_luck_lbl.text = "🎲 幸运 %d" % roundi(float(p["stats"]["luck"]))

	if world.is_coop or world.players.size() > 1 or NetworkManager.is_online():
		_squad_panel.visible = true
		var sq_lines: Array[String] = []
		if NetworkManager.is_online():
			var ping_txt: String = ("%dms" % NetworkManager.ping_ms) if NetworkManager.ping_ms > 0 else "直连"
			sq_lines.append("🌐 房间 #%s (%s)" % [NetworkManager.room_code, ping_txt])
		for ally in world.players:
			var aname: String = str(ally["name"])
			var cname: String = str(GameCatalog.CHAMPIONS[str(ally["champion_id"])]["name"])
			var alv: int = int(ally["level"])
			if bool(ally["dead"]):
				sq_lines.append("🆘%s[%s Lv.%d]:倒地(%d%%)" % [aname, cname, alv, roundi(float(ally["revive_progress"]) * 100.0)])
			else:
				var hp_pct: int = roundi(clampf(float(ally["hp"]) / maxf(1.0, float(ally["stats"]["max_hp"])), 0.0, 1.0) * 100.0)
				var shield_text: String = " +%d盾" % ceili(float(ally["shield"])) if float(ally["shield"]) > 0.0 else ""
				sq_lines.append("%s[%s Lv.%d]:%d%%%s" % [aname, cname, alv, hp_pct, shield_text])
		_squad_lbl.text = "\n".join(sq_lines)
		var cscale: Dictionary = world.get_coop_scaling()
		_squad_scaling_lbl.text = "👥 %d人联机 · 血量 ×%.2f · 伤害 ×%.2f · 怪潮 ×%.2f" % [
			world.players.size(), float(cscale["mob_hp_mul"]), float(cscale["dmg_mul"]), float(cscale["spawn_rate_mul"]),
		]
	else:
		_squad_panel.visible = false

	# Format Synergy Trait Badges
	var trait_parts: Array[String] = []
	var t_counts: Dictionary = p["traits"]
	for tid in GameCatalog.SYNERGY_TRAITS.keys():
		var cnt: int = int(t_counts.get(tid, 0))
		if cnt >= 2:
			var tname: String = str(GameCatalog.SYNERGY_TRAITS[tid]["name"])
			trait_parts.append("%s(%d)" % [tname, 4 if cnt >= 4 else 2])
	_traits_lbl.visible = not trait_parts.is_empty()
	_traits_lbl.text = "✨ 已激活羁绊：" + " · ".join(trait_parts)

	_gold_lbl.text = "新兵训练营" if world.tutorial_mode else "🪙 局外金 %d" % world.get_settlement_gold(p)
	_kill_lbl.text = " 👾 %d " % int(p["kills"])

	var obj: Dictionary = world.get_active_objective()
	_tutorial_panel.visible = world.tutorial_mode
	if world.tutorial_mode:
		_obj_panel.hide()
		_wave_lbl.text = "幻灵新兵训练 · 阶段 %d/4" % int(obj["phase"])
		_tutorial_title.text = str(obj["title"])
		_tutorial_detail.text = str(obj["detail"])
		_tutorial_progress.value = float(obj["progress"])
		_tutorial_skip_btn.visible = world.outcome == "playing"
	elif not obj.is_empty():
		_obj_panel.visible = true
		_obj_title.text = str(obj["title"])
		_obj_detail.text = str(obj["detail"])
		_obj_bar.value = float(obj["progress"]) * 100.0
	else:
		_obj_panel.visible = false

	_hp_widget.update_state(p, {"resource": ChampionHealthBar.compute_hero_resource(world, p)}, dt)

	var p_level: int = int(p["level"])
	_lv_lbl.text = "Lv.%d" % p_level
	_exp_bar.value = clampf((float(p["exp"]) / maxf(1.0, float(p["exp_to_next"]))) * 100.0, 0.0, 100.0)

	var is_manual: bool = str(p["aim_mode"]) == "manual"
	_aim_btn.text = "🖱️ 鼠标瞄准 [C]" if is_manual else "🎯 自动瞄准 [C]"
	_aim_btn.modulate = Color("#ff4fd8") if is_manual else Color("#4deeea")

	var cid_p: String = str(p["champion_id"])
	var mech_suffix: String = ""
	if cid_p == "xayah":
		var f_cnt: int = 0
		for f in world.feathers:
			if f["owner_id"] == p["id"]:
				f_cnt += 1
		mech_suffix = " (%d羽)" % f_cnt
	elif cid_p == "yasuo":
		mech_suffix = " (剑意%d%% · %d层)" % [roundi(float(p["flow"])), int(p["e_charges"])]
	elif cid_p == "riven":
		var rw: Dictionary = world._find_weapon_slot(p, "riven_bunny")
		var h_max: float = 3.0 if (not rw.is_empty() and bool(rw["evolved"])) else 4.4
		mech_suffix = " (跳步%d%%)" % roundi(clampf(float(p["move_charge"]) / h_max, 0.0, 1.0) * 100.0)
	elif cid_p == "jinx":
		mech_suffix = " (🔥快感中!)" if float(p["passive_buff_timer"]) > 0.0 else (" (%d/40杀)" % int(p["jinx_kill_accum"]))

	if p_level < 3:
		_skill_e_lbl.text = "[E]%s 3级解锁" % mech_suffix
		_skill_e_lbl.modulate = Color(1, 1, 1, 0.45)
	elif cid_p == "briar" and float(p["frenzy_timer"]) > 0.0:
		_skill_e_lbl.text = "[E] 🩸血莽失控!(按E打断 %.1fs)" % float(p["frenzy_timer"])
		_skill_e_lbl.modulate = Color("#ff2a55")
	elif cid_p == "yasuo" and int(p["e_charges"]) > 0:
		_skill_e_lbl.text = "[E]%s 就绪" % mech_suffix
		_skill_e_lbl.modulate = Color("#38f2af")
	elif float(p["skill_e_cd"]) > 0.05:
		_skill_e_lbl.text = "[E]%s %.1fs" % [mech_suffix, float(p["skill_e_cd"])]
		_skill_e_lbl.modulate = Color("#ffc845")
	else:
		_skill_e_lbl.text = "[E]%s 就绪" % mech_suffix
		_skill_e_lbl.modulate = Color("#38f2af")

	if p_level < 6:
		_skill_r_lbl.text = "[R] 6级解锁"
		_skill_r_lbl.modulate = Color(1, 1, 1, 0.45)
	elif float(p["skill_r_cd"]) > 0.05:
		_skill_r_lbl.text = "[R] %.1fs" % float(p["skill_r_cd"])
		_skill_r_lbl.modulate = Color("#ffc845")
	else:
		_skill_r_lbl.text = "[R] 必杀就绪"
		_skill_r_lbl.modulate = Color("#38f2af")

	_stats_lbl.text = "伤%d%% · 急%d · 暴%d%% · 甲%d · 速%.1f" % [
		roundi(float(p["stats"]["damage_mul"]) * 100.0),
		roundi(float(p["stats"]["ability_haste"])),
		roundi(float(p["stats"]["crit_chance"]) * 100.0),
		roundi(float(p["stats"]["armor"])),
		float(p["stats"]["move_speed"]),
	]

	_sync_loadout_slots(p)

	if not p_modals.is_empty():
		var top_modal: Dictionary = p_modals[0]
		var locked_key: String = SimWorld.get_choice_key(p_locked)
		var sig: String = "%s_%d_%d_%s_%s" % [
			str(top_modal["title"]),
			p_credits,
			p_reroll,
			locked_key,
			"coop" if world.is_coop else "solo",
		]
		for ch in top_modal["choices"]:
			sig += "_%s_%s_%s" % [SimWorld.get_choice_key(ch), str(ch["subtitle"]), str(ch.get("gain_text", ""))]
		if sig != _shown_modal_sig:
			_shown_modal_sig = sig
			_render_modal(top_modal, world, p)
	else:
		_shown_modal_sig = ""
		_modal_overlay.visible = false

	if is_paused and p_modals.is_empty() and world.outcome == "playing":
		if not _pause_rendered:
			_pause_rendered = true
			_render_pause_menu(world, p)
	else:
		_pause_rendered = false
		_pause_overlay.visible = false

	if world.outcome != "playing" and _shown_outcome != world.outcome:
		_shown_outcome = world.outcome
		_render_result_menu(world, p)


func _sync_loadout_slots(p: Dictionary) -> void:
	var wlist: Array = p["weapons"]
	var plist: Array = p["passives"]
	var owned_p: Dictionary = {}
	for ps in plist:
		owned_p[str(ps["id"])] = true

	for i in range(SimWorld.MAX_WEAPON_SLOTS):
		var lbl: Label = _weapon_slot_labels[i]
		var pnl: PanelContainer = _weapon_slot_panels[i]
		if i >= wlist.size():
			lbl.text = "空武器"
			lbl.modulate = Color(1, 1, 1, 0.28)
			pnl.add_theme_stylebox_override("panel", UiThemeHelper.make_panel_box(Color(0.05, 0.08, 0.16, 0.7), Color(1, 1, 1, 0.1), 1, 7, 3))
			continue
		var slot: Dictionary = wlist[i]
		var wdef: Dictionary = GameCatalog.WEAPONS[str(slot["id"])]
		var evolved: bool = bool(slot["evolved"])
		var level: int = int(slot["level"])
		var has_pair: bool = owned_p.has(str(wdef["paired_passive"]))
		lbl.modulate = Color.WHITE
		if evolved:
			lbl.text = "%s\n★ 超武" % str(wdef["evolved_name"])
			pnl.add_theme_stylebox_override("panel", UiThemeHelper.make_panel_box(Color(0.20, 0.15, 0.05, 0.92), Color("#ffc845"), 2, 7, 3))
		elif level >= 5 and has_pair:
			lbl.text = "%s\n★ 捡金卡进化!" % str(wdef["name"])
			pnl.add_theme_stylebox_override("panel", UiThemeHelper.make_panel_box(Color(0.06, 0.20, 0.16, 0.92), Color("#38f2af"), 2, 7, 3))
		else:
			lbl.text = "%s\nLv.%d" % [str(wdef["name"]), level]
			if has_pair:
				lbl.text += " 🔗已配"
			pnl.add_theme_stylebox_override("panel", UiThemeHelper.make_panel_box(Color(0.06, 0.10, 0.20, 0.9), wdef["color"], 1, 7, 3))

	for i in range(SimWorld.MAX_PASSIVE_SLOTS):
		var lbl: Label = _passive_slot_labels[i]
		var pnl: PanelContainer = _passive_slot_panels[i]
		if i >= plist.size():
			lbl.text = "空被动"
			lbl.modulate = Color(1, 1, 1, 0.28)
			pnl.add_theme_stylebox_override("panel", UiThemeHelper.make_panel_box(Color(0.05, 0.08, 0.16, 0.7), Color(1, 1, 1, 0.1), 1, 7, 3))
			continue
		var ps: Dictionary = plist[i]
		var pdef: Dictionary = GameCatalog.PASSIVES[str(ps["id"])]
		lbl.modulate = Color.WHITE
		lbl.text = "%s\nLv.%d" % [str(pdef["short_name"]), int(ps["level"])]
		pnl.add_theme_stylebox_override("panel", UiThemeHelper.make_panel_box(Color(0.06, 0.10, 0.20, 0.9), pdef["color"], 1, 7, 3))


func _render_modal(modal: Dictionary, world: SimWorld, player: Dictionary) -> void:
	_modal_overlay.visible = true
	_modal_overlay.color = Color(0.02, 0.04, 0.10, 0.28) if world.is_coop else Color(0.03, 0.05, 0.12, 0.82)
	_modal_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE if world.is_coop else Control.MOUSE_FILTER_STOP
	for child in _modal_box.get_children():
		child.queue_free()

	if world.tutorial_mode:
		var tip := Label.new()
		tip.text = "按 [1/2/3] 选择一项强化。"
		if str(modal["mode"]) == "level_up":
			tip.text = "按 [1/2/3] 选卡，按 [F] 刷新，或点卡片右上角的锁扣留到下回。"
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tip.add_theme_color_override("font_color", Color("#ffe066"))
		_modal_box.add_child(tip)
		var tutorial_actions := HBoxContainer.new()
		tutorial_actions.alignment = BoxContainer.ALIGNMENT_CENTER
		tutorial_actions.add_child(_make_tutorial_skip_button())
		var quit := Button.new()
		quit.text = "退出训练"
		quit.pressed.connect(func() -> void: return_to_lobby_requested.emit())
		tutorial_actions.add_child(quit)
		_modal_box.add_child(tutorial_actions)

	if world.is_coop:
		var coop_tip := Label.new()
		coop_tip.text = "⚡ 联机实时战斗中：可边走位边按数字键 [1] [2] [3] 秒选！"
		coop_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		coop_tip.add_theme_color_override("font_color", Color("#38f2af"))
		coop_tip.add_theme_font_size_override("font_size", 13)
		_modal_box.add_child(coop_tip)

	var title := Label.new()
	title.text = str(modal["title"])
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 21)
	_modal_box.add_child(title)

	var subtitle: String = str(modal.get("subtitle", ""))
	if not subtitle.is_empty():
		var sub := Label.new()
		sub.text = subtitle
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.add_theme_color_override("font_color", Color("#9ab0d6"))
		_modal_box.add_child(sub)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_modal_box.add_child(row)

	var p_locked: Dictionary = player["locked_choice"]
	var p_credits: int = int(player["credits"])
	var p_reroll: int = int(player["reroll_cost"])
	var locked_key: String = SimWorld.get_choice_key(p_locked)
	var choices: Array = modal["choices"]
	var title_font := FontVariation.new()
	title_font.base_font = get_theme_default_font()
	title_font.variation_embolden = 0.5
	for idx in range(choices.size()):
		var c: Dictionary = choices[idx]
		var rarity: String = str(c.get("rarity", "common"))
		var border_col: Color = c["color"]
		var bg_col := Color(0.09, 0.13, 0.25, 0.96)
		if rarity == "legendary":
			border_col = Color("#ff9f1c")
			bg_col = Color(0.24, 0.14, 0.05, 0.98)
		elif rarity == "epic":
			border_col = Color("#c77dff")
			bg_col = Color(0.16, 0.09, 0.26, 0.97)
		elif rarity == "rare":
			border_col = Color("#38bdf8")

		var is_locked: bool = not locked_key.is_empty() and locked_key == SimWorld.get_choice_key(c)

		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override(
			"panel",
			UiThemeHelper.make_panel_box(bg_col, Color("#ffe066") if is_locked else border_col, 3 if (rarity == "legendary" or is_locked) else 2, 12, 14)
		)
		var cv := VBoxContainer.new()
		cv.add_theme_constant_override("separation", 7)
		card.add_child(cv)

		var top_bar := HBoxContainer.new()
		var badge_lbl := Label.new()
		badge_lbl.text = "[%d] %s" % [idx + 1, str(c.get("badge", ""))]
		badge_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		badge_lbl.add_theme_color_override("font_color", border_col)
		badge_lbl.add_theme_font_size_override("font_size", 12)
		top_bar.add_child(badge_lbl)

		if str(modal["mode"]) == "level_up":
			var lock_btn := Button.new()
			lock_btn.text = "🔒 已锁" if is_locked else "🔓 锁卡"
			var cap_lock_idx: int = idx
			lock_btn.pressed.connect(func() -> void: modal_lock_toggled.emit(cap_lock_idx))
			top_bar.add_child(lock_btn)
		cv.add_child(top_bar)

		var header_row := HBoxContainer.new()
		header_row.custom_minimum_size.y = 60.0
		header_row.add_theme_constant_override("separation", 10)
		cv.add_child(header_row)

		var emblem: Control = CardIconView.make_choice_emblem(c, player, 56.0)
		emblem.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		header_row.add_child(emblem)

		var title_col := VBoxContainer.new()
		title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_col.alignment = BoxContainer.ALIGNMENT_CENTER
		title_col.add_theme_constant_override("separation", 3)
		header_row.add_child(title_col)

		var name_line := HBoxContainer.new()
		name_line.add_theme_constant_override("separation", 8)
		title_col.add_child(name_line)

		var ctitle := Label.new()
		ctitle.text = str(c["title"])
		ctitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ctitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ctitle.size_flags_stretch_ratio = 1.5
		ctitle.add_theme_font_override("font", title_font)
		ctitle.add_theme_font_size_override("font_size", 19)
		ctitle.add_theme_color_override("font_color", Color("#eef4ff"))
		name_line.add_child(ctitle)

		var csub := Label.new()
		csub.text = str(c["subtitle"])
		csub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		csub.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		csub.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		csub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		csub.add_theme_color_override("font_color", border_col)
		csub.add_theme_font_size_override("font_size", 12)
		name_line.add_child(csub)

		var sig_cid: String = GameCatalog.get_weapon_signature_champion(str(c.get("weapon_id", "")))
		if not sig_cid.is_empty():
			var signature_name: String = str(GameCatalog.CHAMPIONS[sig_cid]["name"])
			var sig_pill := PanelContainer.new()
			sig_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			sig_pill.add_theme_stylebox_override(
				"panel",
				UiThemeHelper.make_panel_box(Color(0.26, 0.18, 0.04, 0.95), Color("#ffc845"), 1, 5, 4)
			)
			var sig_lbl := Label.new()
			sig_lbl.text = "👑 %s · 本命专武" % signature_name if sig_cid == str(player.get("champion_id", "")) else "👑 %s专武" % signature_name
			sig_lbl.add_theme_font_size_override("font_size", 11)
			sig_lbl.add_theme_color_override("font_color", Color("#ffe066"))
			sig_pill.add_child(sig_lbl)
			title_col.add_child(sig_pill)

		var gain_text: String = str(c.get("gain_text", ""))
		if not gain_text.is_empty():
			var gain_panel := PanelContainer.new()
			gain_panel.add_theme_stylebox_override(
				"panel",
				UiThemeHelper.make_panel_box(Color(0.04, 0.08, 0.16, 0.78), Color.TRANSPARENT, 0, 6, 8)
			)
			var gain_lbl := Label.new()
			gain_lbl.text = gain_text
			gain_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			gain_lbl.add_theme_font_size_override("font_size", 14)
			gain_lbl.add_theme_color_override("font_color", Color("#ffe066") if rarity == "legendary" or rarity == "epic" else Color("#38f2af"))
			gain_panel.add_child(gain_lbl)
			cv.add_child(gain_panel)

		var detail := VBoxContainer.new()
		detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
		cv.add_child(detail)
		var description: String = str(c.get("desc", ""))
		if not description.is_empty():
			var cdesc := Label.new()
			cdesc.text = description
			cdesc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			cdesc.add_theme_font_size_override("font_size", 12)
			cdesc.add_theme_color_override("font_color", Color("#b8caec"))
			detail.add_child(cdesc)

		var synergy: String = str(c.get("synergy", ""))
		if not synergy.is_empty():
			var syn := Label.new()
			syn.text = synergy
			syn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			syn.add_theme_color_override("font_color", Color("#38f2af") if synergy.begins_with("✅") or synergy.begins_with("⚡") else Color("#fcd34d"))
			syn.add_theme_font_size_override("font_size", 12)
			detail.add_child(syn)

		var pick_btn := Button.new()
		pick_btn.text = "选择此项 [%d]" % (idx + 1)
		var captured_idx: int = idx
		pick_btn.pressed.connect(func() -> void: modal_choice_selected.emit(captured_idx))
		cv.add_child(pick_btn)

		row.add_child(card)

	var mode: String = str(modal["mode"])
	if mode == "level_up" or mode == "yuumi_augment":
		var footer := HBoxContainer.new()
		footer.alignment = BoxContainer.ALIGNMENT_CENTER
		footer.add_theme_constant_override("separation", 16)

		var wallet_hint := Label.new()
		wallet_hint.text = "⚡ 搜卡币：%d（每满50币每30秒生 +10 利息）" % p_credits
		wallet_hint.add_theme_color_override("font_color", Color("#ffe066"))
		footer.add_child(wallet_hint)

		var can_afford: bool = p_credits >= p_reroll
		var reroll_btn := Button.new()
		reroll_btn.custom_minimum_size = Vector2(0, 38)
		reroll_btn.text = "🎲 花 %d 币换一批 [F]" % p_reroll
		reroll_btn.disabled = not can_afford
		reroll_btn.pressed.connect(func() -> void: modal_reroll_requested.emit())
		footer.add_child(reroll_btn)
		_modal_box.add_child(footer)


func _render_pause_menu(world: SimWorld, player: Dictionary) -> void:
	_pause_overlay.visible = true
	for child in _pause_box.get_children():
		child.queue_free()

	var title := Label.new()
	title.text = "📖 流派羁绊与超武配方"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	_pause_box.add_child(title)

	var legend_lbl := Label.new()
	legend_lbl.text = "雷达：🩸红十字=赌命祭坛  🟡金环=40币轮盘"
	legend_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	legend_lbl.add_theme_font_size_override("font_size", 11)
	_pause_box.add_child(legend_lbl)

	# Show 4 Synergy Trait descriptions
	var trait_box := VBoxContainer.new()
	trait_box.add_theme_constant_override("separation", 3)
	for tid in GameCatalog.SYNERGY_TRAITS.keys():
		var tdef: Dictionary = GameCatalog.SYNERGY_TRAITS[tid]
		var cnt: int = int(player["traits"].get(tid, 0))
		var tl := Label.new()
		tl.text = "【%s %d/4】 %s  |  %s" % [str(tdef["name"]), cnt, str(tdef["bonus_2"]), str(tdef["bonus_4"])]
		tl.add_theme_color_override("font_color", tdef["color"] if cnt >= 2 else Color("#9ab0d6"))
		tl.add_theme_font_size_override("font_size", 11)
		trait_box.add_child(tl)
	_pause_box.add_child(trait_box)

	var cid_cur: String = str(player["champion_id"])
	var cdef_cur: Dictionary = GameCatalog.CHAMPIONS[cid_cur]
	var deck_hdr := Label.new()
	deck_hdr.text = "【%s · %s】独立专属武库进化配方（共 7 把）：" % [str(cdef_cur["name"]), str(cdef_cur["combat_style"])]
	deck_hdr.add_theme_color_override("font_color", Color("#ffe066"))
	deck_hdr.add_theme_font_size_override("font_size", 13)
	_pause_box.add_child(deck_hdr)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 4)
	_pause_box.add_child(grid)

	var owned_p: Dictionary = {}
	for ps in player["passives"]:
		owned_p[str(ps["id"])] = true

	var hero_weapons: Array[String] = GameCatalog.get_champion_weapon_pool(cid_cur)
	for wid in hero_weapons:
		var wdef: Dictionary = GameCatalog.WEAPONS[wid]
		var pdef: Dictionary = GameCatalog.PASSIVES[str(wdef["paired_passive"])]
		var tname: String = str(GameCatalog.SYNERGY_TRAITS[str(wdef["trait"])]["name"])
		var mark: String = " ✓已配齐" if owned_p.has(str(wdef["paired_passive"])) else ""
		var is_signature: bool = wid == str(cdef_cur["signature_weapon"])
		var recipe_row := HBoxContainer.new()
		recipe_row.add_theme_constant_override("separation", 6)
		recipe_row.add_child(CardIconView.make_weapon_mini_icon(wid, 24.0))

		var row_lbl := Label.new()
		row_lbl.text = "[%s·%s] %s + %s%s ➜ ★%s" % [
			str(wdef["category"]),
			tname.substr(0, 2),
			str(wdef["name"]),
			str(pdef["short_name"]),
			mark,
			str(wdef["evolved_name"]),
		]
		if is_signature:
			row_lbl.text = "👑[专武] " + row_lbl.text
		row_lbl.add_theme_color_override("font_color", Color("#ffe066") if is_signature else Color(wdef["color"]))
		row_lbl.add_theme_font_size_override("font_size", 12)
		recipe_row.add_child(row_lbl)
		grid.add_child(recipe_row)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	_pause_box.add_child(btn_row)

	var resume_btn := Button.new()
	resume_btn.text = "▶ 关闭配方表 [Space / Esc]" if world.is_coop else "▶ 继续战斗 [Space / Esc]"
	resume_btn.pressed.connect(func() -> void: pause_toggle_requested.emit())
	btn_row.add_child(resume_btn)

	if not NetworkManager.is_online() and not world.tutorial_mode:
		var boost_btn := Button.new()
		boost_btn.text = "⚡ 调试：+120搜卡币 + 连升3级 + 投权限卡"
		boost_btn.pressed.connect(func() -> void: debug_boost_requested.emit())
		btn_row.add_child(boost_btn)

		if not world.boss_spawned:
			var boss_btn := Button.new()
			boss_btn.text = "🔥 调试：立即召唤终局统帅 Boss"
			boss_btn.pressed.connect(func() -> void: debug_boss_requested.emit())
			btn_row.add_child(boss_btn)

	var quit_btn := Button.new()
	quit_btn.text = "带全队返回房间大厅" if (NetworkManager.is_online() and NetworkManager.is_room_host()) else "结算并返回大厅"
	if world.tutorial_mode:
		quit_btn.text = "退出训练并返回大厅"
	quit_btn.pressed.connect(func() -> void: return_to_lobby_requested.emit())
	btn_row.add_child(quit_btn)


func _render_result_menu(world: SimWorld, player: Dictionary) -> void:
	_result_overlay.visible = true
	for child in _result_box.get_children():
		child.queue_free()

	if world.tutorial_mode:
		var heading := Label.new()
		heading.text = "🎓 幻灵新兵训练通关！"
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_font_size_override("font_size", 24)
		heading.add_theme_color_override("font_color", Color("#ffc845"))
		_result_box.add_child(heading)
		var reward := Label.new()
		reward.text = "首通奖励 +%d 局外金币" % world.tutorial_reward_gold if world.tutorial_reward_gold > 0 else "已领取过首通奖励"
		reward.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_result_box.add_child(reward)
		var back := Button.new()
		back.text = "返回大厅 · 前往局外强化"
		back.custom_minimum_size.y = 44.0
		back.pressed.connect(func() -> void: return_to_lobby_requested.emit())
		_result_box.add_child(back)
		return

	var won: bool = world.outcome == "victory"
	var title := Label.new()
	title.text = "🏆 幻灵战队行动大捷！" if won else "💥 防线失守 · 行动结束"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#ffc845") if won else Color("#ff3b6b"))
	_result_box.add_child(title)

	var summary := Label.new()
	summary.text = "存活 %.1f 分钟 · 个人歼敌 %d 只 · 个人结算战备金币 🪙 +%d" % [
		world.elapsed_time / 60.0,
		int(player["kills"]),
		world.get_settlement_gold(player),
	]
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_box.add_child(summary)
	var bonus: float = float(world.get_coop_scaling()["gold_bonus_mul"])
	if bonus > 1.0:
		var bonus_label := Label.new()
		bonus_label.text = "联机挑战奖励 +%d%%" % roundi((bonus - 1.0) * 100.0)
		bonus_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		bonus_label.add_theme_color_override("font_color", Color("#ffd166"))
		_result_box.add_child(bonus_label)

	var dps_head := Label.new()
	dps_head.text = "武器伤害贡献榜（DPS 统计）："
	dps_head.add_theme_color_override("font_color", Color("#4deeea"))
	_result_box.add_child(dps_head)

	var wlist: Array = (player["weapons"] as Array).duplicate()
	wlist.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["total_damage"]) > int(b["total_damage"]))
	var top_dmg: int = 1
	for s in wlist:
		top_dmg = maxi(top_dmg, int(s["total_damage"]))

	for slot in wlist:
		var wdef: Dictionary = GameCatalog.WEAPONS[str(slot["id"])]
		var wname: String = ("★ " + str(wdef["evolved_name"])) if bool(slot["evolved"]) else str(wdef["name"])
		var dmg_val: int = int(slot["total_damage"])
		var line := Label.new()
		line.text = "%s — %d 伤害" % [wname, dmg_val]
		_result_box.add_child(line)

		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 100.0
		bar.value = (float(dmg_val) / float(top_dmg)) * 100.0
		bar.custom_minimum_size = Vector2(0, 8)
		bar.add_theme_stylebox_override("fill", UiThemeHelper.make_panel_box(wdef["color"], Color.TRANSPARENT, 0, 4, 0))
		_result_box.add_child(bar)

	var back_btn := Button.new()
	back_btn.custom_minimum_size = Vector2(0, 44)
	if NetworkManager.is_online() and NetworkManager.is_room_host():
		back_btn.text = "收下金币 · 带全队返回房间 #%s 备战下一把" % NetworkManager.room_code
	elif NetworkManager.is_online():
		back_btn.text = "收下金币 · 返回房间 #%s 大厅" % NetworkManager.room_code
	else:
		back_btn.text = "收下金币 · 返回战备大厅升级永久天赋"
	back_btn.pressed.connect(func() -> void: return_to_lobby_requested.emit())
	_result_box.add_child(back_btn)
