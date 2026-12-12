class_name LobbyView
extends Control
## Anima Squad Pre-Match Lobby (v6 1-4P Private 4-Digit Room Code Edition):
## - 1-4P Private Room Code Matchmaking Panel (Create 4-digit Room / Join by Code / Copy Code / Live Squad Roster)
## - 3 Distinct 170x170m Map Cards + Story/Hard/Extreme Difficulty Tiers
## - 6 Playable Champions with Exclusive Melee / Ranged Decks + Permanent Meta-Upgrades

signal start_match_requested(champion_id: String, map_id: String, difficulty_id: String, target_boss_time: float)
signal start_tutorial_requested()

var selected_duration: float = 240.0
var _content_box: VBoxContainer
var _net_status_label: Label
var _last_status_text: String = "当前：单机零延迟模式（或输入服务器地址创建/加入 4 位房间码私密开黑）"
var _pending_join_code: String = ""


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	MetaProgression.save_updated.connect(refresh_lobby)
	NetworkManager.connection_status_changed.connect(_on_net_status)
	NetworkManager.peer_roster_changed.connect(func(_r: Array) -> void: refresh_lobby())
	NetworkManager.room_state_updated.connect(_on_room_state_updated)
	_build_scaffold()
	refresh_lobby()


func _build_scaffold() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.14, 0.95)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)

	_content_box = VBoxContainer.new()
	_content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content_box.add_theme_constant_override("separation", 10)
	scroll.add_child(_content_box)


func _on_room_state_updated(state: Dictionary) -> void:
	if not NetworkManager.is_room_host():
		selected_duration = float(state.get("dur", 240.0))
	refresh_lobby()


func refresh_lobby() -> void:
	if _content_box == null:
		return
	for child in _content_box.get_children():
		child.queue_free()

	var is_online: bool = NetworkManager.is_online()
	var is_host: bool = NetworkManager.is_room_host()
	var map_spec: Dictionary = GameCatalog.parse_map_spec(NetworkManager.room_map if is_online and not is_host else _selected_map_spec())
	var eff_map: String = str(map_spec["map_id"])
	var eff_tier: int = int(map_spec["tier"])
	var tier_def: Dictionary = GameCatalog.MAP_TIERS[eff_tier]
	var eff_diff: String = NetworkManager.room_diff if (is_online and not is_host and GameCatalog.DIFFICULTIES.has(NetworkManager.room_diff)) else MetaProgression.selected_difficulty

	# Header
	var header_panel := PanelContainer.new()
	header_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.08, 0.12, 0.24, 0.95), Color("#4deeea"), 1, 12, 12)
	)
	_content_box.add_child(header_panel)

	var header_row := HBoxContainer.new()
	header_panel.add_child(header_row)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var eye := Label.new()
	eye.text = "1～4 人 · 房间码联机"
	eye.add_theme_color_override("font_color", Color("#4deeea"))
	eye.add_theme_font_size_override("font_size", 12)
	title_col.add_child(eye)

	var main_title := Label.new()
	main_title.text = "幻灵狂潮 ANIMA SWARM · CO-OP EDITION"
	main_title.add_theme_font_size_override("font_size", 23)
	title_col.add_child(main_title)
	header_row.add_child(title_col)

	var wallet_col := VBoxContainer.new()
	var gold_lbl := Label.new()
	gold_lbl.text = "战备金币：🪙 %d" % MetaProgression.gold
	gold_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	gold_lbl.add_theme_color_override("font_color", Color("#ffc845"))
	gold_lbl.add_theme_font_size_override("font_size", 20)
	wallet_col.add_child(gold_lbl)

	var rec_lbl := Label.new()
	rec_lbl.text = "出击 %d 次 · 胜利 %d 次 · 最高歼敌 %d" % [
		MetaProgression.total_runs,
		MetaProgression.victories,
		MetaProgression.best_kills,
	]
	rec_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	rec_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	rec_lbl.add_theme_font_size_override("font_size", 12)
	wallet_col.add_child(rec_lbl)
	header_row.add_child(wallet_col)

	# 1-4P Private 4-Digit Room Code Matchmaking Bar
	_content_box.add_child(_build_coop_room_panel())

	var body_split := HBoxContainer.new()
	body_split.add_theme_constant_override("separation", 16)
	_content_box.add_child(body_split)

	# Left Column: Maps + 6 Champions + Launch
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.65
	left_col.add_theme_constant_override("separation", 9)
	body_split.add_child(left_col)

	var map_sec := Label.new()
	map_sec.text = "1. 选择战区" + (" · [房主选定]" if (is_online and not is_host) else "")
	map_sec.add_theme_color_override("font_color", Color("#4deeea"))
	map_sec.add_theme_font_size_override("font_size", 14)
	left_col.add_child(map_sec)

	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 8)
	left_col.add_child(map_row)
	for mid in GameCatalog.MAP_ORDER:
		map_row.add_child(_build_map_card(mid, eff_map, not is_online or is_host))

	var tier_title := Label.new()
	tier_title.text = "战区规模档次（全部开放）"
	left_col.add_child(tier_title)
	var tier_row := HBoxContainer.new()
	left_col.add_child(tier_row)
	for tier in GameCatalog.MAP_TIER_ORDER:
		var tier_btn := Button.new()
		tier_btn.text = str(GameCatalog.MAP_TIERS[tier]["name"])
		if tier > 1:
			tier_btn.text += " (+%d%%金)" % roundi((float(GameCatalog.MAP_TIERS[tier]["gold_mul"]) - 1.0) * 100.0)
		tier_btn.toggle_mode = true
		tier_btn.button_pressed = tier == eff_tier
		tier_btn.disabled = is_online and not is_host
		var picked_tier: int = tier
		tier_btn.pressed.connect(func() -> void:
			MetaProgression.select_map_tier(picked_tier)
			if NetworkManager.is_online() and NetworkManager.is_room_host():
				NetworkManager.send_lobby_update(MetaProgression.selected_champion, _selected_map_spec(), MetaProgression.selected_difficulty, selected_duration)
		)
		tier_row.add_child(tier_btn)
	var tier_desc := Label.new()
	tier_desc.text = str(tier_def["desc"])
	tier_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left_col.add_child(tier_desc)

	var champ_sec := Label.new()
	champ_sec.text = "2. 选择出战英雄（近战抽近战武库，远程抽远程武库）"
	champ_sec.add_theme_color_override("font_color", Color("#4deeea"))
	champ_sec.add_theme_font_size_override("font_size", 14)
	left_col.add_child(champ_sec)

	var champ_grid := GridContainer.new()
	champ_grid.columns = 3
	champ_grid.add_theme_constant_override("h_separation", 8)
	champ_grid.add_theme_constant_override("v_separation", 8)
	left_col.add_child(champ_grid)

	for cid in GameCatalog.CHAMPION_ORDER:
		champ_grid.add_child(_build_champion_card(cid))

	# Launch Panel
	var launch_panel := PanelContainer.new()
	launch_panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.08, 0.12, 0.24, 0.92), Color(1, 1, 1, 0.15), 1, 12, 12)
	)
	left_col.add_child(launch_panel)

	var launch_vbox := VBoxContainer.new()
	launch_vbox.add_theme_constant_override("separation", 8)
	launch_panel.add_child(launch_vbox)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 10)
	var diff_lbl := Label.new()
	diff_lbl.text = "作战难度："
	diff_row.add_child(diff_lbl)

	for did in GameCatalog.DIFFICULTY_ORDER:
		var ddef: Dictionary = GameCatalog.DIFFICULTIES[did]
		var is_d_sel: bool = (eff_diff == did)
		var d_btn := Button.new()
		d_btn.text = str(ddef["name"])
		d_btn.disabled = is_online and not is_host
		var sel_col: Color = Color("#ff4d6d") if did == "extreme" else (Color("#ffc845") if did == "hard" else Color("#4deeea"))
		d_btn.modulate = sel_col if is_d_sel else Color.WHITE
		var cap_did: String = did
		d_btn.pressed.connect(func() -> void:
			MetaProgression.select_difficulty(cap_did)
			if NetworkManager.is_online() and NetworkManager.is_room_host():
				NetworkManager.send_lobby_update(MetaProgression.selected_champion, _selected_map_spec(), cap_did, selected_duration)
		)
		diff_row.add_child(d_btn)

	var cur_ddef: Dictionary = GameCatalog.DIFFICULTIES[eff_diff]
	var diff_desc := Label.new()
	diff_desc.text = str(cur_ddef["desc"])
	diff_desc.add_theme_color_override("font_color", Color("#ff7b54") if eff_diff == "extreme" else Color("#9ab0d6"))
	diff_desc.add_theme_font_size_override("font_size", 11)
	diff_row.add_child(diff_desc)
	launch_vbox.add_child(diff_row)

	var dur_row := HBoxContainer.new()
	dur_row.add_theme_constant_override("separation", 10)
	var dur_lbl := Label.new()
	dur_lbl.text = "战役时长："
	dur_row.add_child(dur_lbl)

	var btn_fast := Button.new()
	btn_fast.text = "⚡ 4分钟紧凑硬核局 (推荐)"
	btn_fast.disabled = is_online and not is_host
	btn_fast.modulate = Color("#4deeea") if is_equal_approx(selected_duration, 240.0) else Color.WHITE
	btn_fast.pressed.connect(func() -> void:
		selected_duration = 240.0
		if NetworkManager.is_online() and NetworkManager.is_room_host():
			NetworkManager.send_lobby_update(MetaProgression.selected_champion, _selected_map_spec(), MetaProgression.selected_difficulty, selected_duration)
		refresh_lobby()
	)
	dur_row.add_child(btn_fast)

	var btn_full := Button.new()
	btn_full.text = "🛡️ 7分钟长线运营局"
	btn_full.disabled = is_online and not is_host
	btn_full.modulate = Color("#4deeea") if is_equal_approx(selected_duration, 420.0) else Color.WHITE
	btn_full.pressed.connect(func() -> void:
		selected_duration = 420.0
		if NetworkManager.is_online() and NetworkManager.is_room_host():
			NetworkManager.send_lobby_update(MetaProgression.selected_champion, _selected_map_spec(), MetaProgression.selected_difficulty, selected_duration)
		refresh_lobby()
	)
	dur_row.add_child(btn_full)
	launch_vbox.add_child(dur_row)

	var sel_c: Dictionary = GameCatalog.CHAMPIONS[MetaProgression.selected_champion]
	var sel_m: Dictionary = GameCatalog.MAPS[eff_map]
	var sig_w: Dictionary = GameCatalog.WEAPONS[str(sel_c["signature_weapon"])]

	var start_btn := Button.new()
	start_btn.custom_minimum_size = Vector2(0, 48)
	start_btn.add_theme_font_size_override("font_size", 17)

	if not is_online:
		start_btn.text = "🚀 单人空降【%s · %s】· %s · %s：%s（超武：%s）" % [
			str(sel_m["name"]),
			str(tier_def["short_name"]),
			str(cur_ddef["name"]),
			str(sel_c["combat_style"]),
			str(sel_c["name"]),
			str(sig_w["evolved_name"]),
		]
		start_btn.add_theme_stylebox_override(
			"normal",
			UiThemeHelper.make_panel_box(Color(0.30, 0.14, 0.50, 0.98), sel_c["color"], 2, 10, 12)
		)
		start_btn.pressed.connect(func() -> void:
			start_match_requested.emit(
				MetaProgression.selected_champion,
				_selected_map_spec(),
				MetaProgression.selected_difficulty,
				selected_duration
			)
		)
	elif is_host:
		var code_disp: String = ("#" + NetworkManager.room_code) if NetworkManager.room_code != "" else "连接中"
		start_btn.text = "🚀 房主发车 (%d/4人 · 房间 %s) · 空降【%s · %s · %s】" % [
			NetworkManager.roster.size(),
			code_disp,
			str(sel_m["name"]),
			str(tier_def["short_name"]),
			str(cur_ddef["name"]),
		]
		start_btn.disabled = (NetworkManager.room_code == "")
		start_btn.add_theme_stylebox_override(
			"normal",
			UiThemeHelper.make_panel_box(Color(0.10, 0.34, 0.28, 0.98), Color("#38f2af"), 2, 10, 12)
		)
		start_btn.pressed.connect(func() -> void:
			NetworkManager.request_start_match()
		)
	else:
		start_btn.text = "⏳ 已准备出战【%s】· 等待房主开启战斗（房间 #%s · %d/4人）" % [
			str(sel_c["name"]),
			NetworkManager.room_code,
			NetworkManager.roster.size(),
		]
		start_btn.disabled = true
		start_btn.add_theme_stylebox_override(
			"normal",
			UiThemeHelper.make_panel_box(Color(0.12, 0.18, 0.30, 0.92), Color("#ffc845"), 2, 10, 12)
		)

	launch_vbox.add_child(start_btn)

	var tutorial_btn := Button.new()
	tutorial_btn.name = "TutorialButton"
	tutorial_btn.custom_minimum_size.y = 40.0
	tutorial_btn.text = "🎓 重温新手教程（已通关）" if MetaProgression.tutorial_completed else "🎓 新手教程（金克丝 · 全机制演练）"
	tutorial_btn.disabled = is_online
	if not MetaProgression.tutorial_completed:
		tutorial_btn.add_theme_stylebox_override("normal",
			UiThemeHelper.make_panel_box(Color("#163a31"), Color("#ffe066"), 2, 10, 12))
	var tutorial_note := Label.new()
	tutorial_note.text = "首通赠 +300 局外金"
	tutorial_note.add_theme_color_override("font_color", Color("#ffe066"))
	tutorial_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tutorial_note.visible = not MetaProgression.tutorial_completed or is_online
	if is_online:
		tutorial_note.text = "退出联机房间后可进入新手训练营"
	tutorial_btn.tooltip_text = tutorial_note.text if tutorial_note.visible else ""
	tutorial_btn.pressed.connect(func() -> void: start_tutorial_requested.emit())
	launch_vbox.add_child(tutorial_btn)
	launch_vbox.add_child(tutorial_note)

	# Right Column: Meta Upgrades
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 1.0
	right_col.add_theme_constant_override("separation", 7)
	body_split.add_child(right_col)

	var sec3 := Label.new()
	sec3.text = "3. 局外永久强化"
	sec3.add_theme_color_override("font_color", Color("#4deeea"))
	sec3.add_theme_font_size_override("font_size", 14)
	right_col.add_child(sec3)

	for upg in GameCatalog.META_UPGRADES:
		right_col.add_child(_build_meta_row(upg))


func _build_coop_room_panel() -> Control:
	var is_online: bool = NetworkManager.is_online()
	var border_col: Color = Color("#38f2af") if is_online else Color("#ffc845")

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.07, 0.11, 0.22, 0.95), border_col, 2 if is_online else 1, 11, 10)
	)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vb.add_child(top_row)

	var badge := Label.new()
	badge.text = "🌐 1~4P 私密房间联机："
	badge.add_theme_color_override("font_color", Color("#ffc845"))
	badge.add_theme_font_size_override("font_size", 13)
	top_row.add_child(badge)

	var url_lbl := Label.new()
	url_lbl.text = "服务器"
	url_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	url_lbl.add_theme_font_size_override("font_size", 12)
	top_row.add_child(url_lbl)

	var url_edit := LineEdit.new()
	url_edit.text = MetaProgression.server_url
	url_edit.placeholder_text = "ws://relay.example.com:9080"
	url_edit.custom_minimum_size = Vector2(220, 30)
	url_edit.editable = not is_online
	top_row.add_child(url_edit)

	var nick_lbl := Label.new()
	nick_lbl.text = "昵称"
	nick_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	nick_lbl.add_theme_font_size_override("font_size", 12)
	top_row.add_child(nick_lbl)

	var nick_edit := LineEdit.new()
	nick_edit.text = MetaProgression.player_nickname
	nick_edit.placeholder_text = "特工代号"
	nick_edit.max_length = 12
	nick_edit.custom_minimum_size = Vector2(115, 30)
	nick_edit.editable = not is_online
	top_row.add_child(nick_edit)

	if not is_online:
		var create_btn := Button.new()
		create_btn.text = "🏠 创建 4位码房间"
		create_btn.modulate = Color("#38f2af")
		create_btn.pressed.connect(func() -> void:
			MetaProgression.save_net_prefs(url_edit.text, nick_edit.text)
			NetworkManager.create_private_room(
				MetaProgression.server_url,
				MetaProgression.player_nickname,
				MetaProgression.selected_champion,
				_selected_map_spec(),
				MetaProgression.selected_difficulty,
				selected_duration
			)
			refresh_lobby()
		)
		top_row.add_child(create_btn)

		var sep_lbl := Label.new()
		sep_lbl.text = "或"
		sep_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
		top_row.add_child(sep_lbl)

		var code_edit := LineEdit.new()
		code_edit.text = _pending_join_code
		code_edit.placeholder_text = "输入4位房间码"
		code_edit.max_length = 4
		code_edit.custom_minimum_size = Vector2(120, 30)
		code_edit.text_changed.connect(func(nt: String) -> void: _pending_join_code = nt)
		top_row.add_child(code_edit)

		var join_btn := Button.new()
		join_btn.text = "🔗 加入房间"
		join_btn.modulate = Color("#4deeea")
		join_btn.pressed.connect(func() -> void:
			_pending_join_code = code_edit.text.strip_edges()
			MetaProgression.save_net_prefs(url_edit.text, nick_edit.text)
			NetworkManager.join_private_room(
				MetaProgression.server_url,
				_pending_join_code,
				MetaProgression.player_nickname,
				MetaProgression.selected_champion
			)
			refresh_lobby()
		)
		top_row.add_child(join_btn)
	else:
		var code_lbl := Label.new()
		var c_str: String = ("#" + NetworkManager.room_code) if NetworkManager.room_code != "" else "分配中..."
		code_lbl.text = "🔑 房间码：%s" % c_str
		code_lbl.add_theme_color_override("font_color", Color("#ffe066"))
		code_lbl.add_theme_font_size_override("font_size", 18)
		top_row.add_child(code_lbl)

		if NetworkManager.room_code != "":
			var copy_btn := Button.new()
			copy_btn.text = "📋 复制房间码"
			copy_btn.pressed.connect(func() -> void:
				DisplayServer.clipboard_set(NetworkManager.room_code)
				_on_net_status("✅ 已复制房间码 #%s！发给好友输入即可进房组队！" % NetworkManager.room_code)
			)
			top_row.add_child(copy_btn)

		var leave_btn := Button.new()
		leave_btn.text = "🔌 退出房间 (切回单机)"
		leave_btn.modulate = Color("#ff7b54")
		leave_btn.pressed.connect(func() -> void:
			NetworkManager.reset_to_local(MetaProgression.selected_champion)
			_on_net_status("已退出联机房间，当前为单机零延迟模式")
			refresh_lobby()
		)
		top_row.add_child(leave_btn)

	var bot_row := HBoxContainer.new()
	bot_row.add_theme_constant_override("separation", 12)
	vb.add_child(bot_row)

	_net_status_label = Label.new()
	_net_status_label.text = _last_status_text
	_net_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_net_status_label.add_theme_color_override("font_color", Color("#38f2af") if is_online else Color("#9ab0d6"))
	_net_status_label.add_theme_font_size_override("font_size", 11)
	bot_row.add_child(_net_status_label)

	if is_online and not NetworkManager.roster.is_empty():
		var squad_parts: Array[String] = []
		for idx in range(NetworkManager.roster.size()):
			var r_item: Dictionary = NetworkManager.roster[idx]
			var rid: String = str(r_item.get("id", "p1"))
			var rcid: String = str(r_item.get("champion_id", "yasuo"))
			var cname: String = str(GameCatalog.CHAMPIONS[rcid]["name"]) if GameCatalog.CHAMPIONS.has(rcid) else rcid
			var crown: String = "👑" if rid == NetworkManager.host_player_id else ""
			var me_tag: String = "(你)" if rid == NetworkManager.local_player_id else ""
			squad_parts.append("[%s%s %s%s · %s]" % [rid.to_upper(), crown, str(r_item.get("name", "特工")), me_tag, cname])

		var roster_lbl := Label.new()
		var ping_str: String = (" · 延迟 %dms" % NetworkManager.ping_ms) if NetworkManager.ping_ms > 0 else ""
		roster_lbl.text = "小队成员：" + "  ".join(squad_parts) + ping_str
		roster_lbl.add_theme_color_override("font_color", Color("#ffe066"))
		roster_lbl.add_theme_font_size_override("font_size", 12)
		bot_row.add_child(roster_lbl)

	if is_online and NetworkManager.roster.size() > 1:
		var count: int = NetworkManager.roster.size()
		var cscale: Dictionary = GameCatalog.get_coop_scaling(count)
		var scaling := Label.new()
		scaling.text = "⚡ %d人联机动态强化 · 敌人血量 ×%.2f（Boss ×%.2f） · 伤害 ×%.2f · 刷怪密度 ×%.2f · 局外结算金 +%d%%" % [
			count, float(cscale["mob_hp_mul"]), float(cscale["boss_hp_mul"]), float(cscale["dmg_mul"]),
			float(cscale["spawn_rate_mul"]), roundi((float(cscale["gold_bonus_mul"]) - 1.0) * 100.0),
		]
		scaling.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		scaling.add_theme_color_override("font_color", Color("#ffd166"))
		vb.add_child(scaling)

	return panel


func _build_map_card(mid: String, active_map_id: String, can_edit: bool) -> Control:
	var m: Dictionary = GameCatalog.MAPS[mid]
	var is_sel: bool = (mid == active_map_id)
	var accent: Color = m["accent"]

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(
			Color(0.12, 0.17, 0.34, 0.96) if is_sel else Color(0.07, 0.10, 0.20, 0.88),
			accent if is_sel else Color(1, 1, 1, 0.14),
			2 if is_sel else 1,
			10,
			10
		)
	)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	card.add_child(vb)

	var title := Label.new()
	title.text = str(m["name"])
	title.add_theme_font_size_override("font_size", 15)
	vb.add_child(title)

	var sub := Label.new()
	sub.text = str(m["subtitle"])
	sub.add_theme_color_override("font_color", accent)
	sub.add_theme_font_size_override("font_size", 11)
	vb.add_child(sub)

	var desc := Label.new()
	desc.text = str(m["desc"])
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc.add_theme_color_override("font_color", Color("#b8caec"))
	desc.add_theme_font_size_override("font_size", 11)
	vb.add_child(desc)

	var btn := Button.new()
	btn.text = "✓ 已选定战区" if is_sel else ("房主选择战区" if not can_edit else "切换此战区")
	btn.disabled = is_sel or (not can_edit)
	btn.pressed.connect(func() -> void:
		MetaProgression.select_map(mid)
		if NetworkManager.is_online() and NetworkManager.is_room_host():
			NetworkManager.send_lobby_update(MetaProgression.selected_champion, _selected_map_spec(), MetaProgression.selected_difficulty, selected_duration)
	)
	vb.add_child(btn)
	return card


func _build_champion_card(cid: String) -> Control:
	var c: Dictionary = GameCatalog.CHAMPIONS[cid]
	var w: Dictionary = GameCatalog.WEAPONS[str(c["signature_weapon"])]
	var is_sel: bool = (cid == MetaProgression.selected_champion)
	var accent: Color = c["color"]

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(
			Color(0.11, 0.16, 0.32, 0.96) if is_sel else Color(0.07, 0.10, 0.20, 0.88),
			accent if is_sel else Color(1, 1, 1, 0.14),
			2 if is_sel else 1,
			10,
			10
		)
	)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	card.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)
	vbox.add_child(top_row)

	var sheet_tex: Texture2D = load(str(c["sprite_path"])) as Texture2D
	if sheet_tex != null:
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet_tex
		atlas.region = Rect2(0, 0, sheet_tex.get_width() / float(int(c["hframes"])), sheet_tex.get_height())
		var icon_rect := TextureRect.new()
		icon_rect.texture = atlas
		icon_rect.custom_minimum_size = Vector2(40, 40)
		icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		top_row.add_child(icon_rect)

	var head_col := VBoxContainer.new()
	var role_lbl := Label.new()
	role_lbl.text = "%s · %s" % [str(c["combat_style"]), str(c["role"])]
	role_lbl.add_theme_color_override("font_color", accent)
	role_lbl.add_theme_font_size_override("font_size", 10)
	head_col.add_child(role_lbl)

	var name_lbl := Label.new()
	name_lbl.text = str(c["title"])
	name_lbl.add_theme_font_size_override("font_size", 14)
	head_col.add_child(name_lbl)
	top_row.add_child(head_col)

	var w_lbl := Label.new()
	var t_name: String = str(GameCatalog.SYNERGY_TRAITS[str(c["trait"])]["name"])
	w_lbl.text = "主武：%s ➜ ★%s（%s）" % [str(w["name"]), str(w["evolved_name"]), t_name]
	w_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	w_lbl.add_theme_color_override("font_color", Color("#ffe066"))
	w_lbl.add_theme_font_size_override("font_size", 11)
	vbox.add_child(w_lbl)

	for line_txt in [
		"被动：%s" % str(c["passive_desc"]),
		"E：%s" % str(c["skill_e_desc"]),
		"R：%s" % str(c["skill_r_desc"]),
	]:
		var d_lbl := Label.new()
		d_lbl.text = line_txt
		d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		d_lbl.add_theme_color_override("font_color", Color("#b8caec"))
		d_lbl.add_theme_font_size_override("font_size", 11)
		vbox.add_child(d_lbl)

	var choose_btn := Button.new()
	choose_btn.text = "✓ 当前出战" if is_sel else "选择 " + str(c["name"])
	choose_btn.disabled = is_sel
	choose_btn.pressed.connect(func() -> void:
		MetaProgression.select_champion(cid)
		if NetworkManager.is_online():
			NetworkManager.send_lobby_update(cid)
	)
	vbox.add_child(choose_btn)

	return card


func _build_meta_row(upg: Dictionary) -> Control:
	var uid: String = str(upg["id"])
	var lvl: int = MetaProgression.get_upgrade_level(uid)
	var max_lvl: int = int(upg["max_level"])
	var is_max: bool = max_lvl > 0 and lvl >= max_lvl
	var cost: int = MetaProgression.get_upgrade_cost(uid)
	var affordable: bool = MetaProgression.can_purchase(uid)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(Color(0.07, 0.10, 0.20, 0.88), Color(1, 1, 1, 0.1), 1, 9, 8)
	)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)

	var info_col := VBoxContainer.new()
	info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var name_lbl := Label.new()
	var cap_str: String = ("Lv.%d/%d" % [lvl, max_lvl]) if max_lvl > 0 else ("Lv.%d (无限)" % lvl)
	name_lbl.text = "%s  [%s]" % [str(upg["name"]), cap_str]
	name_lbl.add_theme_font_size_override("font_size", 13)
	info_col.add_child(name_lbl)

	var desc_lbl := Label.new()
	desc_lbl.text = "%s · %s" % [str(upg["bonus_text"]), str(upg["desc"])]
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_lbl.add_theme_color_override("font_color", Color("#9ab0d6"))
	desc_lbl.add_theme_font_size_override("font_size", 11)
	info_col.add_child(desc_lbl)
	row.add_child(info_col)

	var buy_btn := Button.new()
	buy_btn.custom_minimum_size = Vector2(90, 32)
	buy_btn.text = "已满级" if is_max else ("🪙 %d" % cost)
	buy_btn.disabled = not affordable or is_max
	if affordable and not is_max:
		buy_btn.add_theme_color_override("font_color", Color("#ffc845"))
	buy_btn.pressed.connect(func() -> void:
		if MetaProgression.purchase_upgrade(uid) and NetworkManager.is_online():
			NetworkManager.send_lobby_update(MetaProgression.selected_champion)
	)
	row.add_child(buy_btn)

	return panel


func _on_net_status(txt: String) -> void:
	_last_status_text = txt
	if is_instance_valid(_net_status_label):
		_net_status_label.text = txt


func _selected_map_spec() -> String:
	return GameCatalog.format_map_spec(MetaProgression.selected_map, MetaProgression.selected_map_tier)
