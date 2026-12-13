class_name BattleHudView
extends Control
## Star Candy combat HUD. Only reads simulation snapshots; all decisions use signals.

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
signal rematch_requested
signal next_stage_requested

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

const INK := UiThemeHelper.INK
const PLUM := UiThemeHelper.PANEL
const EDGE := UiThemeHelper.EDGE
const PAPER := UiThemeHelper.PAPER
const MUTED := UiThemeHelper.MUTED
const GOLD := UiThemeHelper.GOLD
const PINK := UiThemeHelper.PINK
const MINT := UiThemeHelper.MINT
const SKY := Color("#94dfff")
const LILAC := Color("#d1a7ff")
const RARITY := {"common": MINT, "rare": SKY, "epic": LILAC, "legendary": GOLD}
const RARITY_NAMES := {"common": "普通", "rare": "稀有", "epic": "史诗", "legendary": "传说"}

var _bold: Font
var _symbols: RegEx
var _clock_bar: ProgressBar
var _combo_panel: PanelContainer
var _combo_lbl: Label
var _combo_bar: ProgressBar
var _combo_hint: Label
var _e_cd: ProgressBar
var _r_cd: ProgressBar
var _combo_value := 0
var _combo_bump: Tween
var _objective_kind := ""
var _loadout_sig := ""
var _weapon_title: Label
var _passive_title: Label
var _weapon_icons: Array[CardIconView] = []
var _passive_icons: Array[CardIconView] = []
var _resource_lbl: Label
var _wallet_lbl: Label
var _grace_lbl: Label
var _reroll_btn: Button
var _banner_life := 0.0
var _banner_priority := 0
var _banner_star: CardIconView
var _visual_mode: int = 1
var _radar_accum: float = 0.0


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bold = UiThemeHelper.candy_font(700)
	# Some platforms render emoji as empty boxes. The HUD draws its own badges.
	_symbols = RegEx.create_from_string("[\\x{1F000}-\\x{1FAFF}\\x{FE0F}\\x{2600}-\\x{26FF}\\x{2700}-\\x{27FF}\\x{2300}-\\x{23FF}\\x{2B00}-\\x{2BFF}]")
	_build_hud()


func _plain(value: String) -> String:
	return _symbols.sub(value.replace("➜", "→"), "", true).strip_edges()


func _time(seconds: float) -> String:
	var whole := maxi(0, int(seconds))
	return "%02d:%02d" % [whole / 60, whole % 60]


func _row(parent: Control, gap: int = 8) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box


func _column(parent: Control, gap: int = 5) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", gap)
	parent.add_child(box)
	return box


func _label(parent: Control, caption: String, pixels: int = 14, tint: Color = PAPER, bold: bool = false) -> Label:
	var label := Label.new()
	label.text = caption
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", tint)
	if bold:
		label.add_theme_font_override("font", _bold)
	parent.add_child(label)
	return label


func _paragraph(parent: Control, caption: String, pixels: int = 14, tint: Color = PAPER) -> Label:
	var label := _label(parent, caption, pixels, tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


func _panel(parent: Control, edge: Color = EDGE, pad: int = 10, bg: Color = Color("#251c41", 0.94), radius: int = 16) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := UiThemeHelper.make_panel_box(bg, edge, 2, radius, pad)
	style.shadow_color = Color("#160e29", 0.28)
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 3)
	panel.add_theme_stylebox_override("panel", style)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	return panel


func _meter(parent: Control, tint: Color, height: float) -> ProgressBar:
	var meter := ProgressBar.new()
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.show_percentage = false
	meter.min_value = 0.0
	meter.max_value = 1.0
	meter.step = 0.0
	meter.custom_minimum_size.y = height
	meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meter.add_theme_stylebox_override("background", UiThemeHelper.make_panel_box(Color("#51416f"), Color.TRANSPARENT, 0, 6, 0))
	meter.add_theme_stylebox_override("fill", UiThemeHelper.make_panel_box(tint, Color.TRANSPARENT, 0, 6, 0))
	parent.add_child(meter)
	return meter


func _button(parent: Control, caption: String, action: Callable, accent: Color = Color.TRANSPARENT, height: int = 34) -> Button:
	var button := Button.new()
	button.text = caption
	# Clicking a HUD button must never capture the Space, Enter or Tab shortcuts.
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size.y = height
	button.add_theme_font_size_override("font_size", 13 if height < 34 else 15)
	button.add_theme_font_override("font", _bold)
	var solid: bool = accent.a > 0
	var base := accent if solid else PLUM
	for state in ["normal", "hover", "pressed", "disabled"]:
		var bg: Color = base
		var fg: Color = INK if solid else PAPER
		var stroke: Color = base if solid else EDGE
		match state:
			"hover":
				bg = base.lightened(0.16)
				stroke = PAPER
			"pressed":
				bg = base.darkened(0.10)
				stroke = MINT
			"disabled":
				bg = PLUM
				fg = MUTED
				stroke = PLUM
		var box := UiThemeHelper.make_panel_box(bg, stroke, 2, 11, 10)
		box.content_margin_top = 3
		box.content_margin_bottom = 3
		button.add_theme_stylebox_override(state, box)
		button.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state, fg)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## Independent anchors keep the objective truly centred, regardless of the
## length of a player's name, money counters, or current tutorial.
func _pin(control: Control, x: float, y: float, dx: float, dy: float) -> void:
	control.anchor_left = x
	control.anchor_right = x
	control.anchor_top = y
	control.anchor_bottom = y
	control.grow_horizontal = Control.GROW_DIRECTION_BOTH if x == 0.5 else (Control.GROW_DIRECTION_BEGIN if x == 1 else Control.GROW_DIRECTION_END)
	control.grow_vertical = Control.GROW_DIRECTION_BOTH if y == 0.5 else (Control.GROW_DIRECTION_BEGIN if y == 1 else Control.GROW_DIRECTION_END)
	control.offset_left = dx
	control.offset_right = dx
	control.offset_top = dy
	control.offset_bottom = dy


func _build_hud() -> void:
	floating_damage_layer = Control.new()
	floating_damage_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(floating_damage_layer)
	floating_damage_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var left := _column(self, 7)
	_pin(left, 0, 0, 18, 14)
	var clock := _column(_panel(left, MINT, 11), 5)
	var clock_row := _row(clock, 9)
	clock_row.add_child(CardIconView.make_star(33))
	_timer_lbl = _label(clock_row, "00:00", 24, PAPER, true)
	_wave_lbl = _label(clock_row, "第 1 波", 14, MINT, true)
	_clock_bar = _meter(clock, MINT, 5)
	var wallet := _row(clock, 12)
	_credits_lbl = _label(wallet, "", 14, GOLD, true)
	_interest_lbl = _label(wallet, "", 13, MINT)
	_luck_lbl = _label(wallet, "", 13, LILAC)
	_traits_lbl = _label(clock, "", 13, PINK, true)
	_traits_lbl.hide()

	_squad_panel = _panel(left)
	_squad_panel.hide()
	var squad := _column(_squad_panel, 3)
	_squad_lbl = _label(squad, "", 13, MINT)
	_squad_scaling_lbl = _label(squad, "", 12, GOLD)

	_combo_panel = _panel(left, PINK, 8)
	_combo_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_combo_panel.hide()
	var combo := _column(_combo_panel, 2)
	var streak := _row(combo)
	streak.add_child(CardIconView.make_star(31, PINK))
	_combo_lbl = _label(streak, "", 21, GOLD, true)
	_combo_bar = _meter(combo, PINK, 5)
	_combo_hint = _label(combo, "", 12, MUTED)

	var right := _column(self, 8)
	_pin(right, 1, 0, -18, 14)
	var controls := _row(right, 6)
	controls.alignment = BoxContainer.ALIGNMENT_END
	var stats := _row(_panel(controls, EDGE, 5), 10)
	_gold_lbl = _label(stats, "", 13, GOLD, true)
	_kill_lbl = _label(stats, "", 13, PAPER, true)
	_mute_btn = _button(controls, "", func() -> void: mute_toggle_requested.emit(), Color.TRANSPARENT, 31)
	set_mute_icon(false)
	_button(controls, "图鉴  Space", func() -> void: pause_toggle_requested.emit(), Color.TRANSPARENT, 31)
	_build_tutorial_objective(right)
	radar = MinimapRadar.new()
	radar.size_flags_horizontal = Control.SIZE_SHRINK_END
	right.add_child(radar)

	var notices := _column(self, 8)
	_pin(notices, 0.5, 0, 0, 14)
	_obj_panel = _panel(notices, PINK, 10)
	_obj_panel.custom_minimum_size.x = 548
	_obj_panel.hide()
	var objective := _column(_obj_panel, 2)
	_obj_title = _label(objective, "", 17, PAPER, true)
	_obj_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_obj_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_obj_detail = _paragraph(objective, "", 14, MUTED)
	_obj_detail.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_obj_bar = _meter(objective, PINK, 9)

	_banner_panel = _panel(notices, GOLD, 10)
	_banner_panel.custom_minimum_size.x = 548
	_banner_panel.hide()
	var banner := _row(_banner_panel)
	_banner_star = CardIconView.make_star(38)
	banner.add_child(_banner_star)
	var words := _column(banner, 1)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_banner_main = _label(words, "", 16, GOLD, true)
	_banner_main.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_sub = _paragraph(words, "", 13, PAPER)
	_build_dock()
	_modal_overlay = _make_centered_overlay()
	_modal_box = _modal_overlay.get_meta("box")
	_pause_overlay = _make_centered_overlay()
	_pause_box = _pause_overlay.get_meta("box")
	_result_overlay = _make_centered_overlay()
	_result_box = _result_overlay.get_meta("box")


func _build_dock() -> void:
	var dock := _row(self, 10)
	_pin(dock, 0.5, 1, 0, -12)
	_build_slots(dock, true)
	var center := _panel(dock, MINT, 10)
	center.custom_minimum_size.x = 480
	var vitals := _column(center, 4)
	vitals.alignment = BoxContainer.ALIGNMENT_CENTER
	var status := _row(vitals, 9)
	_lv_lbl = _label(status, "Lv.1", 15, GOLD, true)
	_exp_bar = _meter(status, LILAC, 8)
	_resource_lbl = _label(status, "", 13, PINK, true)
	_aim_btn = _button(status, "自动瞄准  C", func() -> void: aim_mode_toggle_requested.emit(), Color.TRANSPARENT, 28)
	_aim_btn.tooltip_text = "按 C 或鼠标右键切换瞄准模式"
	_hp_widget = ChampionHealthBar.new()
	_hp_widget.style = ChampionHealthBar.BarStyle.HUD_BOTTOM
	vitals.add_child(_hp_widget)

	var skills := _row(vitals, 12)
	var skill_e := _column(skills, 0)
	var skill_r := _column(skills, 0)
	_skill_e_lbl = _label(skill_e, "", 14, PAPER, true)
	_skill_e_lbl.custom_minimum_size.x = 101
	_skill_r_lbl = _label(skill_r, "", 14, PAPER, true)
	_skill_r_lbl.custom_minimum_size.x = 93
	_e_cd = _meter(skill_e, MINT, 4)
	_r_cd = _meter(skill_r, MINT, 4)
	_stats_lbl = _label(skills, "", 12, MUTED)
	_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stats_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_slots(dock, false)


func _build_slots(dock: HBoxContainer, weapons: bool) -> void:
	var frame := _panel(dock, EDGE, 9)
	frame.custom_minimum_size.x = 418 if weapons else 405
	var stack := _column(frame, 4)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := _label(stack, "", 13, PAPER, true)
	if weapons:
		_weapon_title = title
	else:
		_passive_title = title
	var slots := _row(stack, 5)
	var count := SimWorld.MAX_WEAPON_SLOTS if weapons else SimWorld.MAX_PASSIVE_SLOTS
	for _i in range(count):
		var slot := _panel(slots, EDGE, 3, PLUM, 10)
		slot.custom_minimum_size = Vector2(75 if weapons else 60, 67)
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var contents := _column(slot, 0)
		contents.alignment = BoxContainer.ALIGNMENT_CENTER
		var icon := CardIconView.new()
		icon.custom_minimum_size = Vector2(34, 34)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		contents.add_child(icon)
		var text := _label(contents, "", 12, MUTED, true)
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		if weapons:
			_weapon_slot_panels.append(slot)
			_weapon_slot_labels.append(text)
			_weapon_icons.append(icon)
		else:
			_passive_slot_panels.append(slot)
			_passive_slot_labels.append(text)
			_passive_icons.append(icon)


func _make_centered_overlay() -> ColorRect:
	var overlay := ColorRect.new()
	overlay.color = Color("#150e29", 0.74)
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.hide()
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame := _panel(center, EDGE, 20, INK, 25)
	var box := _column(frame, 14)
	overlay.set_meta("box", box)
	return overlay


func _prepare(box: VBoxContainer, width: int, edge: Color, compact: bool = false) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
	box.add_theme_constant_override("separation", 6 if compact else 14)
	var frame := box.get_parent() as PanelContainer
	var style := frame.get_theme_stylebox("panel") as StyleBoxFlat
	style.border_color = edge
	style.set_content_margin_all(9 if compact else 22)
	frame.custom_minimum_size = Vector2(width, 0)
	# Let the parent place the panel even when consecutive decisions have
	# the same minimum size (lock, unlock or reroll). For online choices,
	# leave the arena centre and the squad strip clear.
	var center := frame.get_parent() as CenterContainer
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if compact:
		center.anchor_bottom = 0
		center.offset_left = 156
		center.offset_top = 104
		center.offset_bottom = 104


func _build_tutorial_objective(parent: VBoxContainer) -> void:
	_tutorial_panel = _panel(parent, GOLD)
	_tutorial_panel.custom_minimum_size.x = 340
	_tutorial_panel.size_flags_horizontal = Control.SIZE_SHRINK_END
	_tutorial_panel.hide()
	var content := _column(_tutorial_panel)
	_tutorial_title = _label(content, "", 16, GOLD, true)
	_tutorial_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_detail = _paragraph(content, "", 14)
	_tutorial_progress = _meter(content, GOLD, 7)
	_tutorial_skip_btn = _make_tutorial_skip_button(content)
	_tutorial_skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_END


func _make_tutorial_skip_button(parent: Control) -> Button:
	return _button(parent, "跳过这一步", func() -> void: tutorial_skip_step_requested.emit(), Color.TRANSPARENT, 30)


func reset_for_new_match() -> void:
	_hp_widget.reset_state()
	_shown_modal_sig = ""
	_shown_outcome = ""
	_pause_rendered = false
	_objective_kind = ""
	_loadout_sig = ""
	_combo_value = 0
	_banner_timer = 0
	_banner_priority = 0
	for panel in [_modal_overlay, _pause_overlay, _result_overlay, _banner_panel, _tutorial_panel, _combo_panel, _obj_panel]:
		panel.hide()


func set_mute_icon(is_muted: bool) -> void:
	_mute_btn.text = "静音  M" if is_muted else "有声  M"
	_mute_btn.tooltip_text = "按 M 打开声音" if is_muted else "按 M 静音"


func show_banner(ev: Dictionary) -> void:
	var tone: String = str(ev.get("tone", "info"))
	var priority := int({"boss": 3, "warning": 2, "evolve": 1}.get(tone, 0))
	if _banner_timer > 1.0 and priority < _banner_priority:
		return
	_banner_priority = priority
	var tint: Color = [MINT, GOLD, PINK, PINK][priority]
	_banner_main.text = _plain(str(ev.get("text", "")))
	_banner_main.add_theme_color_override("font_color", tint)
	_banner_sub.text = _plain(str(ev.get("subtext", "")))
	_banner_sub.visible = not _banner_sub.text.is_empty()
	(_banner_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color = tint
	_banner_star.accent_color = tint
	_banner_star.queue_redraw()
	_banner_life = 3.5 if priority >= 2 else 2.65
	_banner_timer = _banner_life
	_banner_panel.modulate.a = 1.0
	_banner_panel.show()


func set_visual_mode(mode: int) -> void:
	_visual_mode = mode
	_radar_accum = 1.0


func update_hud(world: SimWorld, local_pid: String, is_paused: bool, dt: float) -> void:
	var p: Dictionary = world.get_player(local_pid)
	var modals := world.get_player_modals(local_pid)
	var deciding := not modals.is_empty() and world.outcome == "playing"
	if _banner_timer > 0.0 and (world.is_coop or not (deciding or is_paused)):
		_banner_timer = maxf(0.0, _banner_timer - dt)
		_banner_panel.modulate.a = minf(_banner_timer / 0.30, 1.0)
	var objective: Dictionary = world.get_active_objective()
	_banner_panel.visible = _banner_timer > 0 and not deciding and not is_paused and world.outcome == "playing"
	_radar_accum += dt
	if radar.world_ref != world or _radar_accum >= (0.095 if _visual_mode == 0 else 0.049):
		_radar_accum = 0.0
		radar.update_radar(world, local_pid, objective)
	_update_clock(world, p)
	_update_squad(world)
	_update_objective(world, objective)
	_update_vitals(world, p, dt)
	_sync_loadout_slots(p)
	_update_streak(p)

	if deciding:
		var modal: Dictionary = modals[0]
		# Income, cooldowns and incoming damage can change in co-op while
		# the pointer is down. Never rebuild clickable choices for these.
		var sig := str(modal.hash()) + ":" + SimWorld.get_choice_key(p["locked_choice"])
		if sig != _shown_modal_sig:
			_shown_modal_sig = sig
			_render_modal(modal, world, p)
		_update_wallet(p)
	else:
		_shown_modal_sig = ""
		_modal_overlay.hide()

	if is_paused and not deciding and world.outcome == "playing":
		if not _pause_rendered:
			_pause_rendered = true
			_render_pause_menu(world, p)
	else:
		_pause_rendered = false
		_pause_overlay.hide()

	if world.outcome != "playing" and _shown_outcome != world.outcome:
		_shown_outcome = world.outcome
		_render_result_menu(world, p)


func _update_clock(world: SimWorld, p: Dictionary) -> void:
	_timer_lbl.text = _time(world.elapsed_time)
	var badge := str(GameCatalog.DIFFICULTIES[world.difficulty_id]["name"])
	var remaining := ceilf(world.target_boss_time - world.elapsed_time)
	_clock_bar.visible = not world.boss_spawned and not world.tutorial_mode
	_clock_bar.value = world.elapsed_time / maxf(1.0, world.target_boss_time)
	_wave_lbl.text = "%s  ·  首领决战" % badge if world.boss_spawned else "%s  ·  第 %d 波  ·  %s 后决战" % [badge, world.wave_index, _time(remaining)]
	_wave_lbl.modulate = PINK if world.boss_spawned or (remaining <= 10.0 and not world.tutorial_mode) else Color.WHITE
	_credits_lbl.text = "搜卡币 %d" % int(p["credits"])
	var payout: int = world.get_interest_payout(p)
	_interest_lbl.visible = payout > 0
	_interest_lbl.text = "利息 +%d / %ds" % [payout, ceili(world.interest_timer)]
	_luck_lbl.text = "幸运 %d" % roundi(float(p["stats"]["luck"]))
	_gold_lbl.text = "训练" if world.tutorial_mode else "局外金 %d" % world.get_settlement_gold(p)
	_kill_lbl.text = "击败 %d" % int(p["kills"])


func _update_squad(world: SimWorld) -> void:
	_squad_panel.visible = world.is_coop or world.players.size() > 1 or NetworkManager.is_online()
	if not _squad_panel.visible:
		return
	var lines: Array[String] = []
	if NetworkManager.is_online():
		var ping := "%d ms" % NetworkManager.ping_ms if NetworkManager.ping_ms > 0 else "直连"
		lines.append("房间 #%s  ·  %s" % [NetworkManager.room_code, ping])
	for ally in world.players:
		var champion: String = str(GameCatalog.CHAMPIONS[str(ally["champion_id"])]["name"])
		var status: String
		if bool(ally["dead"]):
			status = "救援 %d%%" % roundi(float(ally["revive_progress"]) * 100.0)
		else:
			var pct := clampf(float(ally["hp"]) / maxf(1.0, float(ally["stats"]["max_hp"])), 0.0, 1.0)
			status = "%d%%" % roundi(pct * 100.0)
			if float(ally["shield"]) > 0.0:
				status += " +%d盾" % ceili(float(ally["shield"]))
		var nick := str(ally["name"]).replace("\n", " ").replace("\r", " ").left(10)
		lines.append("%s  ·  %s Lv.%d  ·  %s" % [nick, champion, int(ally["level"]), status])
	_squad_lbl.text = "\n".join(lines)
	var c := world.get_coop_scaling()
	_squad_scaling_lbl.text = "敌方  生命 ×%.2f   伤害 ×%.2f   怪潮 ×%.2f" % [
		float(c["mob_hp_mul"]), float(c["dmg_mul"]), float(c["spawn_rate_mul"])]


func _update_objective(world: SimWorld, obj: Dictionary) -> void:
	_tutorial_panel.visible = world.tutorial_mode
	_obj_panel.visible = not world.tutorial_mode and not obj.is_empty()
	if world.tutorial_mode:
		_wave_lbl.text = "星糖训练营  ·  第 %d / 4 阶段" % int(obj["phase"])
		_tutorial_title.text = _plain(str(obj["title"]))
		_tutorial_detail.text = _plain(str(obj["detail"]))
		if _banner_sub.text == _tutorial_detail.text:
			_banner_panel.hide()
		_tutorial_progress.value = float(obj["progress"])
		_tutorial_skip_btn.visible = world.outcome == "playing"
		return
	if obj.is_empty():
		return
	var kind := str(obj["kind"])
	if kind != _objective_kind:
		_objective_kind = kind
		var color: Color = {"boss": PINK, "pillar_urgent": Color("#ff7594"), "yuumi": SKY, "belveth": LILAC, "opening_tactic": MINT}.get(kind, GOLD)
		(_obj_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color = color
		(_obj_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = color
		_obj_title.add_theme_color_override("font_color", color)
		_obj_bar.custom_minimum_size.y = 13 if kind in ["boss", "pillar_urgent"] else 8
	_obj_title.text = _plain(str(obj["title"]))
	_obj_detail.text = _plain(str(obj["detail"]))
	if kind == "opening_tactic" and bool(obj.get("has_target", false)):
		var player := world.get_player(NetworkManager.local_player_id)
		var target := Vector2(float(obj["target_x"]), float(obj["target_z"]))
		var gap := target - Vector2(float(player["x"]), float(player["z"]))
		var compass := _tactic_direction(gap)
		if not compass.is_empty():
			_obj_title.text += "  ·  " + compass
	_obj_bar.value = float(obj["progress"])
	if kind == "boss":
		_obj_detail.text += "  ·  %d%%" % ceili(_obj_bar.value * 100.0)
		_show_boss_cue(world)
	elif kind == "pillar_urgent":
		# A second large banner here would cover the boss and its telegraphs.
		_banner_panel.hide()


func _tactic_direction(gap: Vector2) -> String:
	if gap.length() < 2.0:
		return "机关脚下"
	# The arena camera looks down from positive Z; map north stays visually up.
	var directions := ["东", "东南", "南", "西南", "西", "西北", "北", "东北"]
	var i := posmod(roundi(gap.angle() / (PI / 4.0)), directions.size())
	return "%s %d米" % [directions[i], roundi(gap.length())]


## Mirror the current telegraph, not a timed announcement. The cue then
## disappears at the instant the danger passes or an interrupt succeeds.
func _show_boss_cue(world: SimWorld) -> void:
	for enemy in world.enemies:
		if not bool(enemy["is_boss"]):
			continue
		var cue := ""
		var tint := GOLD
		match str(enemy.get("boss_state", "")):
			"telegraph_clock_slam":
				cue = "六向震波，躲进扇形空隙"
			"telegraph_charge", "charging":
				cue = "直线冲撞，向两侧躲开"
			"telegraph_sword_wall":
				cue = "浪墙来袭，找绿色缺口"
			_:
				var vulnerable := float(enemy.get("vulnerable_timer", 0.0))
				if vulnerable > 0.0:
					cue = "易伤 %.1fs，集中输出！" % vulnerable
					tint = MINT
		if not cue.is_empty():
			_obj_title.text = "%s  ·  %s" % [enemy["name"], cue]
			_banner_panel.hide()
		elif int(enemy.get("boss_phase", 1)) == 2:
			_obj_title.text = "%s  ·  第二阶段" % enemy["name"]
		_obj_title.add_theme_color_override("font_color", PINK if cue.is_empty() else tint)
		return


func _update_streak(p: Dictionary) -> void:
	var count := int(p.get("combo_count", 0))
	var timer := float(p.get("combo_timer", 0.0))
	_combo_panel.visible = count >= 2 and timer > 0 and not bool(p["dead"])
	if not _combo_panel.visible:
		_combo_value = 0
		return
	_combo_bar.value = timer / SimWorld.COMBO_WINDOW
	if count == _combo_value:
		return
	_combo_value = count
	_combo_lbl.text = "%d  连击" % count
	var to_bonus := 10 - count % 10
	var reward := "回血 + 减冷却" if (count + to_bonus) % 30 == 0 else "缩短冷却"
	_combo_hint.text = "再击败 %d 只  ·  %s" % [to_bonus, reward]
	_combo_lbl.add_theme_color_override("font_color", GOLD if count >= 10 else PAPER)
	if _combo_bump != null:
		_combo_bump.kill()
	_combo_lbl.pivot_offset = _combo_lbl.size * 0.5
	_combo_lbl.scale = Vector2.ONE * (1.16 if count % 10 == 0 else 1.07)
	_combo_bump = _combo_lbl.create_tween()
	_combo_bump.tween_property(_combo_lbl, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _update_vitals(world: SimWorld, p: Dictionary, dt: float) -> void:
	var resource := ChampionHealthBar.compute_hero_resource(world, p)
	_hp_widget.update_state(p, {"resource": resource}, dt)
	var level := int(p["level"])
	_lv_lbl.text = "Lv.%d" % level
	_e_cd.value = 1.0 - float(p["skill_e_cd"]) / maxf(0.01, float(p["skill_e_max_cd"])) if level >= 3 else 0.0
	_r_cd.value = 1.0 - float(p["skill_r_cd"]) / maxf(0.01, float(p["skill_r_max_cd"])) if level >= 6 else 0.0
	_exp_bar.value = float(p["exp"]) / maxf(1.0, float(p["exp_to_next"]))
	var manual := str(p["aim_mode"]) == "manual"
	_aim_btn.text = "手动瞄准  C" if manual else "自动瞄准  C"
	_aim_btn.modulate = PINK if manual else MINT
	var cid := str(p["champion_id"])
	var cdef: Dictionary = GameCatalog.CHAMPIONS[cid]
	var resource_pct := roundi(float(resource.get("ratio", 0.0)) * 100.0)
	match cid:
		"xayah":
			_resource_lbl.text = "羽毛 %d" % roundi(float(resource.get("ratio", 0.0)) * 8.0)
		"yasuo":
			_resource_lbl.text = "蓄风 %d%%" % resource_pct
		"riven":
			_resource_lbl.text = "跳步 %d%%" % resource_pct
		"jinx":
			var buff := float(p["passive_buff_timer"])
			_resource_lbl.text = "加速 %.1fs" % buff if buff > 0.0 else "蓄能 %d/40" % int(p["jinx_kill_accum"])
		_:
			_resource_lbl.text = str(cdef["passive_name"])
	if level < 3:
		_skill_e_lbl.text = "E   3 级解锁"
		_skill_e_lbl.modulate = MUTED
	elif cid == "briar" and float(p["frenzy_timer"]) > 0.0:
		_skill_e_lbl.text = "E   打断 %.1fs" % float(p["frenzy_timer"])
		_skill_e_lbl.modulate = PINK
	elif cid == "yasuo" and int(p["e_charges"]) > 0:
		_skill_e_lbl.text = "E   穿花步 ×%d" % int(p["e_charges"])
		_skill_e_lbl.modulate = MINT
	elif float(p["skill_e_cd"]) > 0.0:
		_skill_e_lbl.text = "E   %.1fs" % (ceilf(float(p["skill_e_cd"]) * 10) / 10)
		_skill_e_lbl.modulate = GOLD
	else:
		_skill_e_lbl.text = str(cdef["skill_e_name"])
		_skill_e_lbl.modulate = MINT
	if level < 6:
		_skill_r_lbl.text = "R   6 级解锁"
		_skill_r_lbl.modulate = MUTED
	elif float(p["skill_r_cd"]) > 0.0:
		_skill_r_lbl.text = "R   %.1fs" % (ceilf(float(p["skill_r_cd"]) * 10) / 10)
		_skill_r_lbl.modulate = GOLD
	else:
		_skill_r_lbl.text = str(cdef["skill_r_name"])
		_skill_r_lbl.modulate = MINT
	var stats: Dictionary = p["stats"]
	_stats_lbl.text = "伤%d%%  急%d  暴%d%%  甲%d  速%.1f" % [
		roundi(float(stats["damage_mul"]) * 100.0), roundi(float(stats["ability_haste"])),
		roundi(float(stats["crit_chance"]) * 100.0), roundi(float(stats["armor"])), float(stats["move_speed"])]


## Only touch slot styles when the build changes, not every simulation frame.
## total_damage and cooldown are deliberately absent from the signature.
func _sync_loadout_slots(p: Dictionary) -> void:
	var weapons: Array = p["weapons"]
	var passives: Array = p["passives"]
	var sig := ""
	for w in weapons:
		sig += "%s:%d:%d;" % [w["id"], w["level"], int(w["evolved"])]
	for ps in passives:
		sig += "%s:%d;" % [ps["id"], ps["level"]]
	if sig == _loadout_sig:
		return
	_loadout_sig = sig
	var traits: Array[String] = []
	for tid in GameCatalog.SYNERGY_TRAITS:
		var n := int(p["traits"].get(tid, 0))
		if n >= 2:
			traits.append("%s ×%d" % [GameCatalog.SYNERGY_TRAITS[tid]["name"], 4 if n >= 4 else 2])
	_traits_lbl.visible = not traits.is_empty()
	_traits_lbl.text = "羁绊   " + "  ·  ".join(traits)

	var owned := {}
	for ps in passives:
		owned[str(ps["id"])] = true
	var ready := 0
	_passive_title.text = "被动   %d / %d" % [passives.size(), SimWorld.MAX_PASSIVE_SLOTS]
	for i in range(SimWorld.MAX_WEAPON_SLOTS):
		if i >= weapons.size():
			_set_slot(true, i, "", "", "", MUTED)
			continue
		var w: Dictionary = weapons[i]
		var wid := str(w["id"])
		var wd: Dictionary = GameCatalog.WEAPONS[wid]
		var paired := str(wd["paired_passive"])
		var evolved := bool(w["evolved"])
		var eligible := not evolved and int(w["level"]) >= 5 and owned.has(paired)
		var caption := "Lv.%d" % int(w["level"])
		var hint := "%s  ·  需要%s" % [wd["name"], GameCatalog.PASSIVES[paired]["short_name"]]
		var color := Color(wd["color"]).lightened(0.27)
		if evolved:
			caption = "超武"
			color = GOLD
			hint = str(wd["evolved_name"]) + "\n" + _plain(str(wd["evolved_desc"]))
		elif eligible:
			caption = "待进化"
			color = MINT
			hint = str(wd["name"]) + "  ·  拾取金卡进化"
			ready += 1
		elif owned.has(paired):
			caption += " 配齐"
			hint = str(wd["name"]) + "  ·  升到 5 级再拾取金卡"
		_set_slot(true, i, wid, caption, hint, color, evolved)
	_weapon_title.text = "武器   %d / %d" % [weapons.size(), SimWorld.MAX_WEAPON_SLOTS]
	if ready > 0:
		_weapon_title.text += "  ·  金卡进化 %d 件" % ready
	var resonance := int(p.get("arsenal_resonance", 0))
	if resonance > 0:
		_weapon_title.text += "  ·  共鸣 %d/7" % resonance
	_weapon_title.tooltip_text = "4 级武器 +1 共鸣，进化武器 +2。共鸣提升全套武器的伤害、范围、急速和拾取。" if resonance > 0 else ""
	for i in range(SimWorld.MAX_PASSIVE_SLOTS):
		if i >= passives.size():
			_set_slot(false, i, "", "", "", MUTED)
			continue
		var ps: Dictionary = passives[i]
		var pid := str(ps["id"])
		var pd: Dictionary = GameCatalog.PASSIVES[pid]
		_set_slot(false, i, pid, "Lv.%d" % int(ps["level"]), "%s\n%s" % [pd["name"], _plain(str(pd["desc"]))], Color(pd["color"]).lightened(0.3))


func _set_slot(weapon: bool, i: int, id: String, caption: String, hint: String, tint: Color, evolved: bool = false) -> void:
	var panel: PanelContainer = _weapon_slot_panels[i] if weapon else _passive_slot_panels[i]
	var icon: CardIconView = _weapon_icons[i] if weapon else _passive_icons[i]
	var label: Label = _weapon_slot_labels[i] if weapon else _passive_slot_labels[i]
	var filled := not id.is_empty()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS if filled else Control.MOUSE_FILTER_IGNORE
	panel.tooltip_text = hint
	var style := panel.get_theme_stylebox("panel") as StyleBoxFlat
	style.border_color = tint if filled else Color(EDGE, 0.5)
	style.bg_color = INK.lerp(tint, 0.12) if filled else Color(PLUM, 0.52)
	label.text = caption if filled else "＋"
	label.add_theme_color_override("font_color", tint if filled else EDGE)
	icon.visible = filled
	icon.item_id = id
	icon.icon_kind = "weapon" if weapon else "passive"
	icon.is_evolved = evolved
	icon.is_signature = weapon and not GameCatalog.get_weapon_signature_champion(id).is_empty()
	icon.accent_color = tint
	icon.queue_redraw()


func _render_modal(modal: Dictionary, world: SimWorld, player: Dictionary) -> void:
	var compact := world.is_coop
	var choices: Array = modal["choices"]
	var mode := str(modal["mode"])
	var wide: int = [610, 610, 830, 1130, 1250, 1340][clampi(choices.size(), 1, 5)]
	_prepare(_modal_box, 862 if compact else wide, MINT, compact)
	_wallet_lbl = null
	_reroll_btn = null
	_grace_lbl = null
	_modal_overlay.color = Color.TRANSPARENT if compact else Color("#150e29", 0.72)
	_modal_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE if compact else Control.MOUSE_FILTER_STOP
	var title_row := _row(_modal_box)
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_child(CardIconView.make_star(25 if compact else 40))
	var title := _label(title_row, _plain(str(modal["title"])), 16 if compact else 25, PAPER, true)
	if compact:
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_grace_lbl = _label(title_row, "", 13, GOLD, true)
	else:
		var hint := _plain(str(modal.get("subtitle", "")))
		if hint.is_empty():
			hint = "按数字键或点击卡片选择" + ("  ·  可锁定 1 张留到下次选卡" if mode == "level_up" else "")
		_label(_modal_box, hint, 15, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var row := _row(_modal_box, 6 if compact else 13)
	var locked_key := SimWorld.get_choice_key(player["locked_choice"])
	for i in range(choices.size()):
		var choice: Dictionary = choices[i]
		var locked: bool = not locked_key.is_empty() and locked_key == SimWorld.get_choice_key(choice)
		_build_choice(row, choice, player, i, mode == "level_up", locked, compact, choices.size() > 3)

	if mode in ["level_up", "yuumi_augment"]:
		var footer := _row(_modal_box, 14)
		footer.alignment = BoxContainer.ALIGNMENT_CENTER
		_wallet_lbl = _label(footer, "", 13 if compact else 15, GOLD, true)
		_reroll_btn = _button(footer, "", func() -> void: modal_reroll_requested.emit(), Color.TRANSPARENT, 29 if compact else 39)
		_reroll_btn.tooltip_text = "本次选卡每刷新一次，费用增加 8 搜卡币。"
		if not compact:
			_label(footer, "每 50 币每 30 秒生息 10 币", 13, MUTED)
	if world.tutorial_mode:
		var actions := _row(_modal_box)
		actions.alignment = BoxContainer.ALIGNMENT_CENTER
		_make_tutorial_skip_button(actions)
		_button(actions, "退出训练", func() -> void: return_to_lobby_requested.emit(), Color.TRANSPARENT, 30)
	_modal_overlay.show()


func _build_choice(parent: Control, choice: Dictionary, player: Dictionary, idx: int, lockable: bool, locked: bool, compact: bool, narrow: bool) -> void:
	var rarity := str(choice.get("rarity", "common"))
	var tint: Color = RARITY.get(rarity, MINT)
	var card := _panel(parent, GOLD if locked else tint, 7 if compact else 14, INK.lerp(tint, 0.12), 14 if compact else 20)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size.y = 0 if compact else 328
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var content := _column(card, 4 if compact else 10)
	var top := _row(content, 5)
	var badge := _plain(str(choice.get("badge", "")))
	var kind: String = RARITY_NAMES.get(rarity, "普通")
	if not badge.is_empty() and badge != kind:
		kind = badge if compact or narrow else "%s  ·  %s" % [kind, badge]
	var badge_label := _label(top, kind, 12 if compact else 14, tint, true)
	badge_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if lockable:
		var lock := _button(top, "已锁定" if locked else "锁卡", func() -> void: modal_lock_toggled.emit(idx), GOLD if locked else Color.TRANSPARENT, 27)
		lock.tooltip_text = "取消锁定" if locked else "保留到下次选卡，最多锁定 1 张"

	var header := _row(content, 8)
	var emblem := CardIconView.make_choice_emblem(choice, player, 36 if compact else (52 if narrow else 72))
	emblem.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(emblem)
	var titles := _column(header, 2)
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := _label(titles, _plain(str(choice["title"])), 15 if compact else (18 if narrow else 21), PAPER, true)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var subtitle := _plain(str(choice.get("subtitle", "")))
	if not subtitle.is_empty() and not compact:
		_paragraph(titles, subtitle, 13, tint)
	var sig_cid := GameCatalog.get_weapon_signature_champion(str(choice.get("weapon_id", "")))
	if not sig_cid.is_empty() and not compact:
		_label(titles, "%s  ·  专武" % GameCatalog.CHAMPIONS[sig_cid]["name"], 12, GOLD, true)
	var gain := _plain(str(choice.get("gain_text", "")))
	var desc := _plain(str(choice.get("desc", "")))
	var synergy := _plain(str(choice.get("synergy", "")))
	if compact:
		# A live battle is still visible and controllable. Full detail is one hover away.
		card.tooltip_text = "\n".join([subtitle, gain, desc, synergy]).strip_edges()
		var gain_line := _paragraph(content, gain if not gain.is_empty() else desc, 12, tint)
		gain_line.max_lines_visible = 2
		gain_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		gain_line.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		if not gain.is_empty():
			var gain_panel := _panel(content, Color(tint, 0.3), 9, Color(INK, 0.79), 12)
			_paragraph(gain_panel, gain, 15, tint)
		var body := _column(content, 7)
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if not desc.is_empty():
			_paragraph(body, desc, 14, PAPER)
		if not synergy.is_empty():
			var needs_pair := synergy.contains("需配对")
			_paragraph(body, synergy, 14, GOLD if needs_pair else MINT)
	var pick := _button(content, "选择   [%d]" % (idx + 1), func() -> void: modal_choice_selected.emit(idx), tint, 28 if compact else 42)
	if compact:
		pick.tooltip_text = card.tooltip_text
	var style := card.get_theme_stylebox("panel") as StyleBoxFlat
	card.mouse_entered.connect(func() -> void: style.bg_color = INK.lerp(tint, 0.22))
	card.mouse_exited.connect(func() -> void: style.bg_color = INK.lerp(tint, 0.12))
	# Nested lock/pick Buttons consume their own mouse events; the rest of
	# the surface is also clickable. Require both press and release on a card.
	card.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			var held: bool = bool(card.get_meta("held", false))
			card.set_meta("held", event.pressed)
			if not event.pressed and held and Rect2(Vector2.ZERO, card.size).has_point(event.position):
				modal_choice_selected.emit(idx)
	)


func _update_wallet(player: Dictionary) -> void:
	if _grace_lbl != null:
		var guard := float(player.get("modal_grace_timer", 0.0))
		_grace_lbl.text = "实时战斗  ·  减伤剩余 %.1fs" % guard if guard > 0 else "战斗继续中  ·  按数字键速选"
	if _wallet_lbl == null:
		return
	var credits := int(player["credits"])
	var cost := int(player["reroll_cost"])
	_wallet_lbl.text = "搜卡币  %d" % credits
	_reroll_btn.disabled = credits < cost
	_reroll_btn.text = "还差 %d 币刷新" % (cost - credits) if credits < cost else "刷新  %d 币  [F]" % cost


func _render_pause_menu(world: SimWorld, player: Dictionary) -> void:
	_prepare(_pause_box, 1190, MINT)
	_pause_overlay.show()
	var hero_id := str(player["champion_id"])
	var hero: Dictionary = GameCatalog.CHAMPIONS[hero_id]
	var heading := _row(_pause_box, 12)
	heading.add_child(CardIconView.make_star(40, MINT))
	_label(heading, "战斗图鉴", 25, PAPER, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(heading, "联机战斗不会暂停" if world.is_coop else "战斗已暂停", 16, PINK if world.is_coop else MINT, true)
	var grid := _row(_pause_box, 14)
	var left := _panel(grid, EDGE, 14, PLUM)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recipes := _column(left, 7)
	_label(recipes, "超武配方  ·  武器 5 级 + 对应被动 + 金卡", 17, GOLD, true)
	var weapons := {}
	var passives := {}
	for item in player["weapons"]:
		weapons[str(item["id"])] = item
	for item in player["passives"]:
		passives[str(item["id"])] = true
	for wid in GameCatalog.get_champion_weapon_pool(hero_id):
		_recipe_line(recipes, wid, weapons.get(wid, {}), passives)
	var right := _panel(grid, EDGE, 14, PLUM)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var traits := _column(right, 5)
	_label(traits, "武器羁绊  ·  同类武器集齐 2 / 4 件激活", 17, GOLD, true)
	for tid in GameCatalog.SYNERGY_TRAITS:
		var trait_def: Dictionary = GameCatalog.SYNERGY_TRAITS[tid]
		var count := int(player["traits"].get(tid, 0))
		var line := _row(traits, 8)
		_label(line, "%s  %d/4" % [trait_def["name"], count], 14, MINT if count >= 2 else PAPER, true).custom_minimum_size.x = 100
		var bonuses := _column(line, 2)
		bonuses.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_paragraph(bonuses, _plain(str(trait_def["bonus_2"])), 13, MINT if count >= 2 else MUTED)
		_paragraph(bonuses, _plain(str(trait_def["bonus_4"])), 13, GOLD if count >= 4 else MUTED)
	_label(traits, "%s  ·  英雄技能" % hero["name"], 17, GOLD, true)
	for key in ["skill_e", "skill_r"]:
		_label(traits, _plain(str(hero[key + "_name"])), 14, MINT, true)
		_paragraph(traits, _plain(str(hero[key + "_desc"])), 13, PAPER)
	_label(traits, "被动  ·  %s" % hero["passive_name"], 14, MINT, true)
	_paragraph(traits, _plain(str(hero["passive_desc"])), 13, PAPER)
	_label(_pause_box, "雷达   绿十字 治疗   ·   红十字 祭坛   ·   金环 轮盘   ·   金菱形 进化卡   ·   蓝点 挑战   ·   紫点 试炼", 14, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var buttons := _row(_pause_box, 14)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_button(buttons, "关闭图鉴  [Space / Esc]" if world.is_coop else "继续战斗  [Space / Esc]", func() -> void: pause_toggle_requested.emit(), MINT, 42)
	if OS.get_cmdline_user_args().has("--debug-tools") and not NetworkManager.is_online() and not world.tutorial_mode:
		_button(buttons, "调试：升级补给", func() -> void: debug_boost_requested.emit())
		if not world.boss_spawned:
			_button(buttons, "调试：召唤首领", func() -> void: debug_boss_requested.emit())
	var back := "结算并返回大厅"
	if world.tutorial_mode:
		back = "退出训练"
	elif NetworkManager.is_online():
		back = "带全队返回房间" if NetworkManager.is_room_host() else "离开房间并结算"
	_button(buttons, back, func() -> void: return_to_lobby_requested.emit(), Color.TRANSPARENT, 42)


func _recipe_line(parent: Control, wid: String, slot: Dictionary, passives: Dictionary) -> void:
	var w: Dictionary = GameCatalog.WEAPONS[wid]
	var pid := str(w["paired_passive"])
	var p: Dictionary = GameCatalog.PASSIVES[pid]
	var level := int(slot.get("level", 0))
	var evolved := bool(slot.get("evolved", false))
	var has_passive := passives.has(pid)
	var row := _row(parent, 9)
	row.add_child(CardIconView.make_weapon_mini_icon(wid, 38, evolved))
	var names := _column(row, 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var description := _row(names, 5)
	_label(description, str(w["name"]), 14, GOLD if evolved else (MINT if level else PAPER), true)
	_label(description, "+", 13, MUTED)
	_label(description, str(p["short_name"]), 14, MINT if has_passive else MUTED)
	var trait_name := str(GameCatalog.SYNERGY_TRAITS[str(w["trait"])]["name"])
	_label(names, "%s  ·  进化为 %s" % [trait_name, w["evolved_name"]], 13, MUTED)
	var state := "未装备" if level == 0 else "Lv.%d" % level
	if evolved:
		state = "已进化"
	elif level >= 5 and has_passive:
		state = "拾取金卡"
	elif level > 0:
		state += "  配齐" if has_passive else "  缺被动"
	_label(row, state, 13, GOLD if evolved else (MINT if level > 0 and has_passive else MUTED), true)


func _render_result_menu(world: SimWorld, player: Dictionary) -> void:
	var won := world.outcome == "victory"
	var accent := GOLD if won else PINK
	_prepare(_result_box, 720 if world.tutorial_mode else 930, accent)
	_result_overlay.show()
	var heading := _row(_result_box, 14)
	heading.alignment = BoxContainer.ALIGNMENT_CENTER
	heading.add_child(CardIconView.make_star(65, accent, not won))
	var headline := _column(heading, 1)
	headline.alignment = BoxContainer.ALIGNMENT_CENTER
	if world.tutorial_mode:
		_label(headline, "星糖训练营毕业啦！" if won else "训练结束", 28, accent, true)
		if won:
			var reward := "首次通关  +%d 局外金" % world.tutorial_reward_gold if world.tutorial_reward_gold > 0 else "首通奖励已领取"
			_label(headline, reward, 16, PAPER)
		_button(_result_box, "返回大厅  ·  查看永久强化", func() -> void: return_to_lobby_requested.emit(), GOLD, 46)
		return

	_label(headline, "守住了！星糖小队大捷" if won else "防线失守，再来一次吧", 28, accent, true)
	var hero: Dictionary = GameCatalog.CHAMPIONS[str(player["champion_id"])]
	var map: Dictionary = GameCatalog.MAPS[world.map_id]
	var difficulty := _plain(str(GameCatalog.DIFFICULTIES[world.difficulty_id]["name"]))
	_label(headline, "%s Lv.%d  ·  %s %d 阶  ·  %s" % [hero["name"], player["level"], map["name"], world.map_tier, difficulty], 15, MUTED)
	var stats := _row(_result_box, 10)
	_result_stat(stats, "战斗时长", _time(world.elapsed_time), PAPER)
	_result_stat(stats, "击败敌人", str(player["kills"]), MINT)
	_result_stat(stats, "最高连击", str(player.get("best_combo", 0)), PINK)
	_result_stat(stats, "局外金币", "+%d" % world.get_settlement_gold(player), GOLD)
	var note := MetaProgression.get_run_stamp_summary()
	if not world.is_coop:
		var device_uses := int(player.get("map_device_uses", 0))
		var device_kills := int(player.get("map_device_kills", 0))
		var resonance := int(player.get("arsenal_resonance", 0))
		var route_note := "机关启动 %d 次   ·   机关击破 %d   ·   武器共鸣 %d/7" % [device_uses, device_kills, resonance]
		_label(_result_box, route_note, 15, MINT, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var bonus := float(world.get_coop_scaling()["gold_bonus_mul"])
	if bonus > 1.0:
		note = "已含联机加成 %d%%     " % roundi((bonus - 1.0) * 100.0) + note
	if not note.is_empty():
		_label(_result_box, note, 15, GOLD, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var report := _column(_panel(_result_box, EDGE, 14, PLUM), 7)
	var ranking: Array = (player["weapons"] as Array).duplicate()
	ranking.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["total_damage"]) > int(b["total_damage"]))
	var total := 0
	for slot in ranking:
		total += int(slot["total_damage"])
	var header := _row(report)
	_label(header, "武器伤害占比", 17, PAPER, true).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_label(header, "武器总伤害   %d" % total, 14, MUTED)
	for slot in ranking:
		var def: Dictionary = GameCatalog.WEAPONS[str(slot["id"])]
		var evolved := bool(slot["evolved"])
		var color := GOLD if evolved else Color(def["color"]).lightened(0.26)
		var contribution := float(slot["total_damage"]) / maxf(1.0, float(total))
		var line := _row(report, 10)
		line.add_child(CardIconView.make_weapon_mini_icon(str(slot["id"]), 33, evolved))
		var title := str(def["evolved_name"] if evolved else def["name"])
		_label(line, title, 14, color, true).custom_minimum_size.x = 175
		_meter(line, color, 10).value = contribution
		var damage := _label(line, "%d" % int(slot["total_damage"]), 15, PAPER, true)
		damage.custom_minimum_size.x = 110
		damage.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		var share := _label(line, "%.1f%%" % (100.0 * contribution), 14, MUTED)
		share.custom_minimum_size.x = 66
		share.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	var actions := _row(_result_box, 12)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	var back := "返回大厅  ·  永久强化"
	if NetworkManager.is_online():
		back = "带全队返回房间 #%s" % NetworkManager.room_code if NetworkManager.is_room_host() else "返回房间 #%s" % NetworkManager.room_code
	_button(actions, back, func() -> void: return_to_lobby_requested.emit(), MINT if world.is_coop else Color.TRANSPARENT, 45)
	if not world.is_coop and not NetworkManager.is_online():
		_button(actions, "再来一局  [Enter]", func() -> void: rematch_requested.emit(), MINT, 45)
		var next_index := GameCatalog.MAP_ORDER.find(world.map_id) + 1
		if won and next_index > 0 and next_index < GameCatalog.MAP_ORDER.size():
			var target: Dictionary = GameCatalog.MAPS[GameCatalog.MAP_ORDER[next_index]]
			_button(actions, "下一站  ·  %s" % target["name"], func() -> void: next_stage_requested.emit(), GOLD, 45)


func _result_stat(parent: Control, title: String, value: String, tint: Color) -> void:
	var panel := _panel(parent, Color(tint, 0.5), 10, PLUM)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stats := _column(panel, 1)
	_label(stats, title, 14, MUTED).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label(stats, value, 24, tint, true).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
