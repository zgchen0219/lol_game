class_name LobbyView
extends Control
## The whole loadout and launch button fit in one landscape view. Secondary screens
## are modal so playing solo never requires scrolling past network configuration.

signal start_match_requested(champion_id: String, map_id: String, difficulty_id: String, target_boss_time: float)
signal start_tutorial_requested()
signal visual_mode_toggle_requested()

var _visual_mode: int = 1
var _visual_button: Button

enum Sheet { NONE, UPGRADES, STAMPS, ROOM }

const INK := UiThemeHelper.INK
const PANEL := UiThemeHelper.PANEL
const FIELD := UiThemeHelper.FIELD
const EDGE := UiThemeHelper.EDGE
const PAPER := UiThemeHelper.PAPER
const MUTED := UiThemeHelper.MUTED
const GOLD := UiThemeHelper.GOLD
const PINK := UiThemeHelper.PINK
const MINT := UiThemeHelper.MINT
const CANVAS := Vector2(1320, 816)
const DURATIONS := [240.0, 420.0, 900.0]
const MAP_COLORS := [Color("#ffca84"), Color("#d2a1ff"), Color("#83eddb")]

var selected_duration: float = DURATIONS[0]
var _board: Control
var _bold := UiThemeHelper.candy_font(700)
var _sheet := Sheet.NONE
var _dirty := false
var _status := ""
var _url := ""
var _nickname := ""
var _code := ""
var _net_message: Label
var _host_locked := false
var _was_online := false
var _guest_rules: Dictionary = {}
var _idle: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_url = MetaProgression.server_url
	_nickname = MetaProgression.player_nickname
	MetaProgression.save_updated.connect(_schedule_refresh)
	NetworkManager.connection_status_changed.connect(_on_net_status)
	NetworkManager.peer_roster_changed.connect(func(_r: Array) -> void: _schedule_refresh())
	NetworkManager.room_state_updated.connect(_on_room_state_updated)
	resized.connect(_fit)
	visibility_changed.connect(_on_visibility_changed)
	refresh_lobby()


func _on_visibility_changed() -> void:
	if not visible:
		if _idle:
			_idle.kill()
		_sheet = Sheet.NONE
		_was_online = false


func _fit() -> void:
	# Use the project's expanded logical viewport, not the physical window size.
	# Fit a single artboard so targets/labels never drift at 16:9 or on ultrawide.
	if is_instance_valid(_board):
		var fit := minf(size.x / CANVAS.x, size.y / CANVAS.y)
		_board.scale = Vector2.ONE * fit
		_board.position = ((size - CANVAS * fit) * 0.5).round()
	queue_redraw()


func _on_room_state_updated(state: Dictionary) -> void:
	if not NetworkManager.is_room_host():
		# Keep room choices separate from personal ones. A guest promoted to
		# host must still see and launch the rules the party agreed upon.
		var local_duration: float = _guest_rules.get("local_duration", selected_duration)
		_guest_rules = GameCatalog.parse_map_spec(NetworkManager.room_map)
		_guest_rules["local_duration"] = local_duration
		if GameCatalog.DIFFICULTIES.has(NetworkManager.room_diff):
			_guest_rules["diff"] = NetworkManager.room_diff
		selected_duration = float(state.get("dur", DURATIONS[0]))
	_schedule_refresh()


func _on_net_status(message: String) -> void:
	_status = message.trim_prefix("✅ ").trim_prefix("❌ ").trim_prefix("⚠️ ")
	if is_instance_valid(_net_message):
		_net_message.text = _status
	# An error may arrive immediately before NetworkManager drops the connection.
	_schedule_refresh()


func _schedule_refresh() -> void:
	if not _dirty and is_visible_in_tree():
		_dirty = true
		_refresh_if_dirty.call_deferred()


func _refresh_if_dirty() -> void:
	if _dirty and is_visible_in_tree():
		refresh_lobby()
	_dirty = false


func refresh_lobby() -> void:
	_dirty = false
	if is_instance_valid(_board):
		remove_child(_board)
		_board.queue_free()
	_board = _place(Control.new(), self, Rect2(Vector2.ZERO, CANVAS))
	_board.name = "Loadout"
	_fit()
	var online := NetworkManager.is_online()
	if not online and not _guest_rules.is_empty():
		selected_duration = _guest_rules["local_duration"]
		_guest_rules.clear()
	if _was_online and not online and not _status.is_empty():
		_sheet = Sheet.ROOM
	_was_online = online
	_host_locked = online and not NetworkManager.is_room_host()
	_header()
	_heroes()
	_mission()
	_footer()
	if _sheet != Sheet.NONE:
		_open_sheet()


func _set_sheet(kind: Sheet) -> void:
	_sheet = kind
	_schedule_refresh()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.is_command_or_control_pressed() or event.alt_pressed:
		return
	if _sheet != Sheet.NONE:
		if event.keycode == KEY_ESCAPE:
			_set_sheet(Sheet.NONE)
			get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER:
		if get_viewport().gui_get_focus_owner() is Button:
			return # Respect keyboard navigation and activate the focused button.
		_launch()
	elif event.keycode >= KEY_1 and event.keycode <= KEY_6:
		_select_hero(GameCatalog.CHAMPION_ORDER[event.keycode - KEY_1])
	else:
		return
	get_viewport().set_input_as_handled()


func _launch() -> void:
	if _sheet != Sheet.NONE:
		return
	if not NetworkManager.is_online():
		start_match_requested.emit(MetaProgression.selected_champion, _selected_map_spec(),
			MetaProgression.selected_difficulty, selected_duration)
	elif NetworkManager.is_room_host() and not NetworkManager.room_code.is_empty():
		NetworkManager.request_start_match()


func _selected_map_spec() -> String:
	return GameCatalog.format_map_spec(_guest_rules.get("map_id", MetaProgression.selected_map),
		_guest_rules.get("tier", MetaProgression.selected_map_tier))


func _selected_difficulty() -> String:
	return _guest_rules.get("diff", MetaProgression.selected_difficulty)


func _sync_party() -> void:
	if NetworkManager.is_online():
		NetworkManager.send_lobby_update(MetaProgression.selected_champion, _selected_map_spec(),
			_selected_difficulty(), selected_duration)
	_schedule_refresh()


func _select_hero(cid: String) -> void:
	if cid != MetaProgression.selected_champion:
		MetaProgression.select_champion(cid)
		_sync_party()


func _select_rule(key: String, value: Variant) -> void:
	if _host_locked:
		return
	if not _guest_rules.is_empty() and key != "Duration":
		var field := str({"Map": "map_id", "Tier": "tier", "Difficulty": "diff"}[key])
		_guest_rules[field] = value
		_sync_party()
		return
	match key:
		"Map": MetaProgression.select_map(str(value))
		"Tier": MetaProgression.select_map_tier(int(value))
		"Difficulty": MetaProgression.select_difficulty(str(value))
		"Duration": selected_duration = float(value)
	_sync_party()


func _header() -> void:
	var logo := _art(_board, Rect2(16, 2, 90, 90), _draw_mascot)
	logo.rotation_degrees = -6.0
	for i in 2:
		var part := _label(_board, Rect2(119 + 96 * i, 0, 116, 68), ["星糖", "狂潮"][i],
			46, [GOLD, PINK][i], true)
		part.add_theme_color_override("font_shadow_color", INK)
		part.add_theme_constant_override("shadow_offset_y", 5)
		part.add_theme_color_override("font_outline_color", INK)
		part.add_theme_constant_override("outline_size", 6)
	_label(_board, Rect2(122, 62, 257, 24), "S T A R   C A N D Y   S W A R M", 13, PAPER, true)

	var online := NetworkManager.is_online()
	if online and not NetworkManager.room_code.is_empty():
		for i in mini(4, NetworkManager.roster.size()):
			var member: Dictionary = NetworkManager.roster[i]
			var data: Dictionary = GameCatalog.CHAMPIONS.get(member.get("champion_id", ""), {})
			if not data.is_empty():
				_portrait(_board, Rect2(329 + 61 * i, 18, 63, 56), data)
	var tutorial := _button(_board, Rect2(594, 20, 206, 56), "TutorialButton",
		"重温教程" if MetaProgression.tutorial_completed else "新手教程   +300 金",
		func() -> void: start_tutorial_requested.emit(), FIELD, 18, online)
	tutorial.tooltip_text = "退出联机房间后可进入新手训练营" if online else "练习走位、技能与进化。首次通关可领 300 金。"
	var room_text := "联机组队   1~4 人"
	if online:
		room_text = "连接中..." if NetworkManager.room_code.is_empty() else "房间 #%s   %d/4" % [
			NetworkManager.room_code, NetworkManager.roster.size()]
	var room := _button(_board, Rect2(815, 20, 205, 56), "RoomButton", room_text,
		_set_sheet.bind(Sheet.ROOM), MINT if online else PANEL)
	room.tooltip_text = "创建或加入 4 位房间码小队"
	var wallet := _button(_board, Rect2(1035, 20, 273, 56), "UpgradesButton", "",
		_set_sheet.bind(Sheet.UPGRADES), PANEL)
	wallet.accessibility_name = "永久强化，战备金币 %d" % MetaProgression.gold
	_art(wallet, Rect2(20, 12, 32, 32), _draw_coin)
	_label(wallet, Rect2(62, 0, 94, 56), str(MetaProgression.gold), 21, GOLD, true)
	_label(wallet, Rect2(148, 0, 110, 56), "永久强化  ›", 18, PAPER, true, HORIZONTAL_ALIGNMENT_RIGHT)


func _heroes() -> void:
	var side := _panel(_board, Rect2(12, 102, 626, 648), PANEL)
	var cid := MetaProgression.selected_champion
	var hero: Dictionary = GameCatalog.CHAMPIONS[cid]
	var accent: Color = hero["color"].lerp(PAPER, 0.43)
	var art := _art(side, Rect2(4, 4, 618, 247), _draw_stage.bind(accent))
	var preview := _portrait(art, Rect2(289, 1, 306, 226), hero)
	# Keep the menu still during a match. Removing the previous board also
	# releases this tween when switching heroes or changing a rule.
	_idle = preview.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	_idle.tween_property(preview, "position:y", 9.0, 0.95)
	_idle.tween_property(preview, "position:y", 1.0, 0.95)
	var style := str(hero["combat_style"])
	_tag(art, Rect2(26, 23, 120, 32), style, accent)
	_label(art, Rect2(28, 55, 300, 79), str(hero["name"]), 49, PAPER, true)
	var weapon: Dictionary = GameCatalog.WEAPONS[hero["signature_weapon"]]
	_label(art, Rect2(29, 138, 310, 30), "%s  →  %s" % [weapon["name"], weapon["evolved_name"]], 17, accent, true)
	_label(art, Rect2(29, 170, 308, 27), "羁绊  ·  " + str(GameCatalog.SYNERGY_TRAITS[hero["trait"]]["name"]), 15, MUTED)
	_label(art, Rect2(29, 202, 305, 30), MetaProgression.get_champion_record(cid), 16, GOLD, true)

	for i in 3:
		var y := 268 + i * 37
		_tag(side, Rect2(26, y, 56, 29), ["被动", "E", "R"][i], [MUTED, MINT, PINK][i])
		var line: String = hero[["passive_desc", "skill_e_desc", "skill_r_desc"][i]]
		_label(side, Rect2(95, y - 1, 507, 30), line, 15, PAPER)

	_label(side, Rect2(26, 383, 264, 32), "选择伙伴", 21, PAPER, true)
	_label(side, Rect2(328, 383, 270, 32), "按 1 ~ 6 快速切换", 15, MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in GameCatalog.CHAMPION_ORDER.size():
		var id := GameCatalog.CHAMPION_ORDER[i]
		var data: Dictionary = GameCatalog.CHAMPIONS[id]
		var tint: Color = data["color"].lerp(PAPER, 0.55)
		var selected := id == cid
		var pick := _button(side, Rect2(26 + 97 * i, 425, 89, 122), "Hero_" + id, "",
			_select_hero.bind(id), tint if selected else FIELD)
		pick.accessibility_name = str(data["name"]) + ("，当前出战" if selected else "")
		pick.tooltip_text = str(data["role"])
		_portrait(pick, Rect2(2, 7, 85, 78), data)
		_label(pick, Rect2(2, 81, 85, 33), str(data["name"]), 18,
			INK if selected else PAPER, true, HORIZONTAL_ALIGNMENT_CENTER)
		if selected:
			_check(pick, Vector2(74, 12))
	var book := _button(side, Rect2(26, 569, 574, 55), "StampBookButton", "",
		_set_sheet.bind(Sheet.STAMPS), FIELD)
	book.accessibility_name = MetaProgression.get_stamp_summary()
	_art(book, Rect2(15, 11, 32, 32), _draw_badge)
	_label(book, Rect2(60, 1, 475, 53), book.accessibility_name, 16, GOLD, true)
	_label(book, Rect2(539, -1, 30, 54), "›", 29, GOLD, true)


func _route_tip(map_id: String) -> String:
	match map_id:
		"warehouse":
			return "贴着货箱转弯，把追兵排成一列。踩亮蓝圈，等激光扫穿怪群。"
		"outskirts":
			return "先沿街口兜圈，把两路追兵聚在一起，再用赏金空袭炸开缺口。"
		"lab":
			return "从侧面绕开牵引怪，启动反应堆；趁超频和冰冻控场打穿包围。"
	return str(GameCatalog.MAPS[map_id]["desc"])


func _mission() -> void:
	var side := _panel(_board, Rect2(660, 102, 648, 648), PANEL)
	var spec := GameCatalog.parse_map_spec(_selected_map_spec())
	var map_id := str(spec["map_id"])
	var tier := int(spec["tier"])
	var diff := _selected_difficulty()
	_label(side, Rect2(26, 14, 230, 41), "选择战区", 24, PAPER, true)
	var objective := "房主选择战区和规则" if _host_locked else "先借机关破围，再靠进化清场"
	_label(side, Rect2(257, 15, 364, 39), objective, 16, MINT, true, HORIZONTAL_ALIGNMENT_RIGHT)
	for i in GameCatalog.MAP_ORDER.size():
		var mid := GameCatalog.MAP_ORDER[i]
		var map_data: Dictionary = GameCatalog.MAPS[mid]
		var selected := mid == map_id
		var map_card := _button(side, Rect2(26 + 203 * i, 66, 190, 137), "Map_" + mid, "",
			_select_rule.bind("Map", mid), MAP_COLORS[i] if selected else FIELD, 17, _host_locked)
		map_card.accessibility_name = str(map_data["name"]) + ("，已选中" if selected else "")
		map_card.tooltip_text = _route_tip(mid)
		_art(map_card, Rect2(6, 6, 178, 86), _draw_postcard.bind(i))
		_label(map_card, Rect2(3, 94, 184, 36), str(map_data["name"]), 18,
			INK if selected else PAPER, true, HORIZONTAL_ALIGNMENT_CENTER)
		if selected:
			_check(map_card, Vector2(166, 22))
	_paragraph(side, Rect2(28, 217, 593, 52), _route_tip(map_id), 16, MUTED)
	_rule_row(side, 280, "战区规模", "Tier", GameCatalog.MAP_TIER_ORDER, tier, MINT)
	_label(side, Rect2(28, 334, 593, 32), str(GameCatalog.MAP_TIERS[tier]["desc"]), 15, MUTED)
	_rule_row(side, 382, "战斗难度", "Difficulty", GameCatalog.DIFFICULTY_ORDER, diff, PINK)
	var hint := str(GameCatalog.DIFFICULTIES[diff]["desc"])
	_label(side, Rect2(28, 436, 593, 32), hint, 15, MUTED)
	_rule_row(side, 483, "首领登场", "Duration", DURATIONS, selected_duration, MINT)
	var launch_name := "单人出击"
	if NetworkManager.is_online():
		launch_name = "等待房主出击" if _host_locked else "小队出击   %d / 4" % NetworkManager.roster.size()
	var connecting := NetworkManager.is_online() and NetworkManager.room_code.is_empty()
	var locked := _host_locked or connecting
	var start := _button(side, Rect2(26, 554, 596, 69), "StartButton",
		"正在连接..." if connecting else launch_name, _launch, GOLD, 28, locked)
	if not locked:
		_tag(start, Rect2(493, 18, 82, 33), "ENTER", INK, PAPER)
		_art(start, Rect2(24, 17, 36, 36), _draw_launch)


func _rule_row(parent: Control, y: int, title: String, key: String, options: Array, active: Variant, color: Color) -> void:
	_label(parent, Rect2(26, y, 114, 46), title, 18, PAPER, true)
	var width := 489.0 / options.size()
	for i in options.size():
		var option: Variant = options[i]
		var caption: String
		match key:
			"Tier":
				caption = str(GameCatalog.MAP_TIERS[option]["name"])
			"Difficulty":
				caption = str(GameCatalog.DIFFICULTIES[option]["name"])
			_:
				caption = ["4 分钟 · 速战", "7 分钟 · 长线", "15 分钟 · 狂潮"][i]
		var id := key + "_" + (str(int(option)) if key == "Duration" else str(option))
		var item := _button(parent, Rect2(143 + i * width, y, width - 10, 46), id,
			caption, _select_rule.bind(key, option), color if active == option else FIELD,
			17 if key == "Difficulty" else 16, _host_locked, 27 if active == option else 0)
		if active == option:
			item.accessibility_description = "已选中"
			_check(item, Vector2(18, 23))


func set_visual_mode_caption(mode: int) -> void:
	_visual_mode = clampi(mode, 0, 2)
	if is_instance_valid(_visual_button):
		_visual_button.text = ["省电 · 30 FPS", "均衡 · 45 FPS", "流畅 · 60 FPS"][_visual_mode]


func _footer() -> void:
	_label(_board, Rect2(20, 766, 692, 38), "WASD 移动   C / 右键 瞄准   E / R 技能   Esc 暂停   M 静音   F11 全屏", 15, MUTED, true)
	_visual_button = _button(_board, Rect2(705, 765, 182, 41), "VisualMode", "", func() -> void: visual_mode_toggle_requested.emit(), FIELD, 16)
	_visual_button.tooltip_text = "切换省电、均衡、流畅画面（F9）"
	set_visual_mode_caption(_visual_mode)
	_label(_board, Rect2(901, 766, 400, 38), "出击 %d   ·   胜利 %d   ·   最高击破 %d" % [
		MetaProgression.total_runs, MetaProgression.victories, MetaProgression.best_kills],
		15, MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT)


func _open_sheet() -> void:
	var sheet_size: Vector2
	var title: String
	match _sheet:
		Sheet.ROOM:
			sheet_size = Vector2(806, 485)
			title = "联机组队"
		Sheet.UPGRADES:
			sheet_size = Vector2(894, 697)
			title = "永久强化"
		_:
			sheet_size = Vector2(1056, 704)
			title = "星糖图鉴"

	# Inert background on keyboard and pointer, including when the lobby is
	# taller or wider than the artwork. Esc or clicking outside dismisses it.
	for control in _board.find_children("*", "Button", true, false):
		control.focus_mode = Control.FOCUS_NONE
	var scrim := ColorRect.new()
	scrim.color = Color("#120d28d9")
	_place(scrim, _board, Rect2(-CANVAS, CANVAS * 3.0))
	scrim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			_set_sheet(Sheet.NONE)
	)
	var sheet := _panel(_board, Rect2((CANVAS - sheet_size) * 0.5, sheet_size), PANEL)
	_label(sheet, Rect2(32, 14, 396, 54), title, 28, PAPER, true)
	_button(sheet, Rect2(sheet_size.x - 162, 23, 133, 42), "CloseButton", "返回  Esc",
		_set_sheet.bind(Sheet.NONE), FIELD, 16)
	match _sheet:
		Sheet.ROOM:
			_room(sheet)
		Sheet.UPGRADES:
			_build_upgrades(sheet)
		Sheet.STAMPS:
			_stamp_book(sheet)


func _stamp_book(sheet: Control) -> void:
	_label(sheet, Rect2(31, 68, 700, 34), MetaProgression.get_stamp_summary(), 17, GOLD, true)
	_label(sheet, Rect2(670, 68, 350, 34), "达成后自动发奖，每枚限领一次", 16, MUTED, false, HORIZONTAL_ALIGNMENT_RIGHT)
	var section := ""
	var column := -1
	var row_index := 0
	for goal in MetaProgression.get_stamp_rows():
		if section != goal["section"]:
			section = goal["section"]
			column += 1
			row_index = 0
			_label(sheet, Rect2(36 + 336 * column, 115, 310, 42), section,
				20, [PINK, MINT, GOLD][column], true)
		var claimed: bool = goal["current"] == goal["target"]
		var bounds := Rect2(32 + 336 * column, 166 + 72 * row_index, 320, 63)
		var tile := _panel(sheet, bounds, Color("#50406a") if claimed else FIELD, 14, false)
		if column == 1:
			var hero: Dictionary = GameCatalog.CHAMPIONS[GameCatalog.CHAMPION_ORDER[row_index]]
			_portrait(tile, Rect2(9, 7, 63, 49), hero)
		else:
			var star := _art(tile, Rect2(21, 15, 32, 32), _draw_badge)
			if not claimed:
				star.modulate = Color("#9a8fa891")
		_label(tile, Rect2(79, 4, 207, 30), str(goal["title"]), 17, PAPER, true)
		var progress := "已获得" if claimed else "未获得"
		if goal["target"] > 1:
			progress = ("已获得  " if claimed else "") + "%d / %d" % [goal["current"], goal["target"]]
		_label(tile, Rect2(79, 32, 138, 25), progress, 14, MINT if claimed else MUTED)
		_label(tile, Rect2(211, 32, 93, 25), "+%d 金" % goal["bonus"], 15, GOLD, true, HORIZONTAL_ALIGNMENT_RIGHT)
		if claimed:
			_check(tile, Vector2(293, 19))
		row_index += 1


func _build_upgrades(sheet: Control) -> void:
	_label(sheet, Rect2(400, 23, 313, 41), "战备金币    %d" % MetaProgression.gold, 20, GOLD, true, HORIZONTAL_ALIGNMENT_RIGHT)
	_label(sheet, Rect2(32, 67, 805, 35), "强化对所有伙伴生效，后续每局都可使用。", 16, MUTED)
	for i in GameCatalog.META_UPGRADES.size():
		var data := GameCatalog.META_UPGRADES[i]
		var id := str(data["id"])
		var level := MetaProgression.get_upgrade_level(id)
		var limit := int(data["max_level"])
		var capped := limit > 0 and level >= limit
		var cost := MetaProgression.get_upgrade_cost(id)
		var enough := MetaProgression.can_purchase(id)
		var row := _panel(sheet, Rect2(28, 111 + i * 70, 838, 63), FIELD, 12, false)
		_label(row, Rect2(15, 2, 505, 31), str(data["name"]), 17, PAPER, true)
		_label(row, Rect2(15, 30, 517, 30), str(data["bonus_text"]), 15, MINT)
		_label(row, Rect2(500, 7, 151, 48), "Lv. %d / %d" % [level, limit] if limit > 0 else "Lv. %d" % level, 17, MUTED, true)
		var buy := _button(row, Rect2(660, 9, 164, 44), "Buy_" + id,
			"已满级" if capped else "升级   %d 金" % cost,
			_buy.bind(id), GOLD if enough else PANEL, 16, not enough or capped)
		buy.tooltip_text = str(data["desc"])


func _buy(id: String) -> void:
	if MetaProgression.purchase_upgrade(id):
		_sync_party()


func _room(sheet: Control) -> void:
	var online := NetworkManager.is_online()
	if not online:
		_label(sheet, Rect2(32, 72, 749, 38), "与好友填写同一个中继服地址后，创建房间或输入好友的房间码。", 17, MUTED)
		_label(sheet, Rect2(32, 115, 432, 34), "中继服地址", 17, MINT, true)
		_label(sheet, Rect2(531, 115, 235, 34), "昵称", 17, MINT, true)
		var url := _edit(sheet, Rect2(32, 157, 478, 48), _url, "ws://127.0.0.1:9080", 256)
		url.text_changed.connect(func(s: String) -> void: _url = s)
		var name_edit := _edit(sheet, Rect2(531, 157, 241, 48), _nickname, "伙伴昵称", 16)
		name_edit.text_changed.connect(func(s: String) -> void: _nickname = s)
		_button(sheet, Rect2(32, 254, 255, 58), "CreateButton", "创建房间", _connect_room.bind(true), GOLD, 20)
		_label(sheet, Rect2(291, 255, 100, 58), "或", 18, MUTED, false, HORIZONTAL_ALIGNMENT_CENTER)
		var code := _edit(sheet, Rect2(397, 254, 176, 58), _code, "4 位数字房间码", 4)
		code.text_changed.connect(func(s: String) -> void: _code = s)
		code.text_submitted.connect(func(_s: String) -> void: _connect_room(false))
		_button(sheet, Rect2(590, 254, 182, 58), "JoinButton", "加入房间", _connect_room.bind(false), MINT, 20)
		_paragraph(sheet, Rect2(32, 329, 740, 60), "默认地址仅适用于本机已启动中继服务。联机时由房主设置规则，队员可以自由选择伙伴。", 16, MUTED)
	else:
		var connected := not NetworkManager.room_code.is_empty()
		var room_number := "房间码   #%s" % NetworkManager.room_code if connected else "连接中..."
		_label(sheet, Rect2(32, 79, 329, 60), room_number, 28, GOLD, true)
		_button(sheet, Rect2(413, 86, 165, 46), "CopyButton", "复制房间码", _copy_code, MINT, 17, not connected)
		_button(sheet, Rect2(594, 86, 177, 46), "LeaveButton", "退出房间" if connected else "取消连接", _leave_room, PINK)
		if connected:
			_roster(sheet)
	_net_message = _paragraph(sheet, Rect2(32, 395, 740, 69), _status, 16, GOLD)


func _roster(sheet: Control) -> void:
	var count := NetworkManager.roster.size()
	var ping := "      延迟 %d ms" % NetworkManager.ping_ms if NetworkManager.ping_ms > 0 else ""
	_label(sheet, Rect2(32, 145, 721, 41), "小队成员   %d / 4%s" % [count, ping], 17, PAPER, true)
	for i in mini(4, count):
		var player: Dictionary = NetworkManager.roster[i]
		var id := str(player.get("id", ""))
		var data: Dictionary = GameCatalog.CHAMPIONS.get(player.get("champion_id", ""), {})
		var row := _panel(sheet, Rect2(32 + (i % 2) * 377, 190 + floori(i * 0.5) * 82, 362, 74), FIELD, 12, false)
		if not data.is_empty():
			_portrait(row, Rect2(6, 2, 84, 70), data)
		var role := "房主" if id == NetworkManager.host_player_id else "队员"
		var mark := "   ·   你" if id == NetworkManager.local_player_id else ""
		_label(row, Rect2(95, 7, 249, 33), str(player.get("name", "")), 17, PAPER, true)
		_label(row, Rect2(95, 39, 249, 28), "%s%s   ·   %s" % [role, mark, data.get("name", "")], 15, MINT)
	if count > 1:
		var scale_data := GameCatalog.get_coop_scaling(count)
		var desc := "小怪血量 ×%.2f    首领 ×%.2f    伤害 ×%.2f    密度 ×%.2f    结算金 +%d%%" % [
			scale_data["mob_hp_mul"], scale_data["boss_hp_mul"], scale_data["dmg_mul"],
			scale_data["spawn_rate_mul"], roundi((float(scale_data["gold_bonus_mul"]) - 1.0) * 100.0)]
		_label(sheet, Rect2(32, 353, 743, 39), desc, 16, MUTED)


func _connect_room(create: bool) -> void:
	if NetworkManager.is_online():
		return
	if _url.strip_edges().is_empty() or _nickname.strip_edges().is_empty():
		_net_message.text = "请先填写中继服地址和昵称。"
		return
	if not create and (_code.length() != 4 or not _code.is_valid_int() or _code.begins_with("-") or _code.begins_with("+")):
		_net_message.text = "房间码是 4 位数字，例如 0381。"
		return
	MetaProgression.save_net_prefs(_url, _nickname)
	if create:
		NetworkManager.create_private_room(MetaProgression.server_url, MetaProgression.player_nickname,
			MetaProgression.selected_champion, _selected_map_spec(), MetaProgression.selected_difficulty, selected_duration)
	else:
		NetworkManager.join_private_room(MetaProgression.server_url, _code, MetaProgression.player_nickname,
			MetaProgression.selected_champion)
	_schedule_refresh()


func _copy_code() -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(NetworkManager.room_code)
		_net_message.text = "已复制房间码 #%s" % NetworkManager.room_code
	else:
		_net_message.text = "请将房间码 #%s 发给好友" % NetworkManager.room_code


func _leave_room() -> void:
	NetworkManager.reset_to_local(MetaProgression.selected_champion)
	_status = ""
	_set_sheet(Sheet.NONE)


# Controls use a single logical grid with scalable labels and persistent hover/focus states.
func _place(node: Control, parent: Control, rect: Rect2) -> Control:
	parent.add_child(node)
	node.position = rect.position
	node.size = rect.size
	return node


func _panel(parent: Control, rect: Rect2, tint: Color, radius := 25, raised := true) -> Panel:
	var box := UiThemeHelper.make_panel_box(tint, EDGE if raised else FIELD, 2, radius, 0)
	if raised:
		box.shadow_color = Color("#170e2aab")
		box.shadow_size = 3
		box.shadow_offset = Vector2(0, 7)
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", box)
	_place(panel, parent, rect)
	return panel


func _button(parent: Control, rect: Rect2, id: String, caption: String, action: Callable,
		bg := FIELD, px := 18, disabled := false, icon_space := 0) -> Button:
	var light := bg.get_luminance() > 0.36
	var btn := Button.new()
	btn.name = id
	btn.text = caption
	btn.disabled = disabled
	btn.add_theme_font_override("font", _bold)
	btn.add_theme_font_size_override("font_size", px)
	var frame := UiThemeHelper.make_panel_box(bg, bg.lightened(0.32) if light else EDGE, 2, 15, 1)
	frame.content_margin_left += icon_space
	frame.shadow_color = bg.darkened(0.36) if light else INK
	frame.shadow_size = 1
	frame.shadow_offset = Vector2(0, 4)
	btn.add_theme_stylebox_override("normal", frame)
	var hover := frame.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.12)
	hover.border_color = PAPER
	btn.add_theme_stylebox_override("hover", hover)
	var down := frame.duplicate() as StyleBoxFlat
	down.shadow_size = 0
	down.bg_color = bg.darkened(0.1)
	btn.add_theme_stylebox_override("pressed", down)
	btn.add_theme_stylebox_override("disabled", down)
	btn.add_theme_stylebox_override("focus", UiThemeHelper.make_panel_box(Color.TRANSPARENT, PAPER, 2, 15, 0))
	for prop in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		btn.add_theme_color_override(prop, INK if light else (MUTED if disabled else PAPER))
	btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if disabled else Control.CURSOR_POINTING_HAND
	btn.pressed.connect(action)
	_place(btn, parent, rect)
	return btn


func _label(parent: Control, rect: Rect2, copy: String, px: int, ink := PAPER, bold := false, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var lbl := Label.new()
	lbl.text = copy
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.horizontal_alignment = align
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.add_theme_color_override("font_color", ink)
	if bold:
		lbl.add_theme_font_override("font", _bold)
	var face := lbl.get_theme_font("font") if bold else get_theme_font("font", "Label")
	var font_px := px
	while font_px > 13 and face.get_string_size(copy, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x > rect.size.x - 3:
		font_px -= 1
	lbl.add_theme_font_size_override("font_size", font_px)
	_place(lbl, parent, rect)
	return lbl


func _paragraph(parent: Control, rect: Rect2, copy: String, px: int, ink: Color) -> Label:
	var lbl := _label(parent, rect, "", px, ink)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.max_lines_visible = 2
	lbl.add_theme_constant_override("line_spacing", 1)
	lbl.text = copy
	return lbl


func _tag(parent: Control, rect: Rect2, copy: String, bg: Color, ink := INK) -> void:
	var tag := _panel(parent, rect, bg, 10, false)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label(tag, Rect2(Vector2.ZERO, rect.size), copy, 15, ink, true, HORIZONTAL_ALIGNMENT_CENTER)


func _edit(parent: Control, rect: Rect2, value: String, hint: String, limit: int) -> LineEdit:
	var field := LineEdit.new()
	field.accessibility_name = hint
	field.max_length = limit
	field.text = value
	field.placeholder_text = hint
	field.add_theme_font_size_override("font_size", 16)
	_place(field, parent, rect)
	return field


func _portrait(parent: Control, rect: Rect2, hero: Dictionary) -> TextureRect:
	var sprite := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = load(str(hero["sprite_path"])) as Texture2D
	atlas.region = Rect2(0, 0, atlas.atlas.get_width() / float(hero["hframes"]), atlas.atlas.get_height())
	sprite.texture = atlas
	sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(sprite, parent, rect)
	return sprite


func _art(parent: Control, rect: Rect2, paint: Callable) -> Control:
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(art, parent, rect)
	art.draw.connect(func() -> void: paint.call(art))
	return art


func _check(parent: Control, center: Vector2) -> void:
	_art(parent, Rect2(center - Vector2(12, 12), Vector2(24, 24)), _draw_check)


# Layered 2D artwork: the distant sky, a character stage and miniature
# postcards. No additional imports, per-frame particle nodes or shaders.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), INK)
	var span := minf(size.x, size.y)
	draw_circle(Vector2(0.04, 0.14) * size, span * 0.60, Color("#34254f"))
	draw_circle(Vector2(1.01, 1.02) * size, span * 0.73, Color("#302952"))
	for j in range(0, ceili(size.y / 32.0)):
		for i in range(0, ceili(size.x / 32.0)):
			draw_circle(Vector2(i * 32 + (j % 2) * 16, j * 32), 1.5, Color("#b99df620"))
	for i in 30:
		var spot := size * Vector2(fmod(i * 0.618 + 0.04, 1.0), fmod(i * 0.31 + 0.19, 1.0))
		_star(self, spot, 4 + (i % 4) * 2, Color("#c0add946"))


func _star(art: Control, at: Vector2, radius: float, tint: Color, points := 4) -> void:
	var verts := PackedVector2Array()
	for i in points * 2:
		var arm := 1.0 if i % 2 == 0 else (0.34 if points == 4 else 0.58)
		verts.append(at + Vector2.UP.rotated(i * PI / points) * radius * arm)
	art.draw_colored_polygon(verts, tint)


func _draw_mascot(c: Control) -> void:
	for i in 2:
		var at := Vector2(17 + i * 51, 30)
		c.draw_circle(at, 17, INK)
		c.draw_circle(at, 13, MINT)
		c.draw_circle(at, 8, PINK)
	c.draw_circle(Vector2(43, 49), 36, INK)
	c.draw_circle(Vector2(43, 49), 32, MINT)
	c.draw_circle(Vector2(43, 53), 26, PAPER)
	for i in 2:
		c.draw_circle(Vector2(31 + i * 24, 49), 4.5, INK)
		c.draw_circle(Vector2(32 + i * 24, 48), 1.5, Color.WHITE)
		c.draw_circle(Vector2(24 + i * 38, 56), 3.5, PINK)
		c.draw_arc(Vector2(39 + i * 8, 55), 4, 0, PI, 14, INK, 2.5, true)
	_star(c, Vector2(69, 23), 19, INK, 5)
	_star(c, Vector2(69, 23), 14, GOLD, 5)
	_star(c, Vector2(8, 75), 8, PINK)


func _draw_coin(c: Control) -> void:
	c.draw_circle(Vector2(16, 17), 16, Color("#c57a4b"))
	c.draw_circle(Vector2(16, 15), 15, GOLD)
	c.draw_circle(Vector2(16, 15), 11, Color("#f3ae56"))
	_star(c, Vector2(16, 15), 9, PAPER, 5)


func _draw_check(c: Control) -> void:
	c.draw_circle(Vector2(12, 12), 12, INK)
	c.draw_polyline(PackedVector2Array([Vector2(6, 12), Vector2(10, 16), Vector2(18, 7)]), MINT, 3, true)


func _draw_badge(c: Control) -> void:
	_star(c, Vector2(16, 17), 17, GOLD, 5)
	c.draw_circle(Vector2(13, 16), 1.5, INK)
	c.draw_circle(Vector2(20, 16), 1.5, INK)
	c.draw_arc(Vector2(16.5, 18), 2.5, 0, PI, 12, INK, 1.5, true)


func _draw_launch(c: Control) -> void:
	for i in 2:
		var at := Vector2(i * 14, 5)
		c.draw_polyline(PackedVector2Array([at, at + Vector2(11, 13), at + Vector2(0, 26)]), INK, 6, true)


func _draw_stage(c: Control, accent: Color) -> void:
	var bg := UiThemeHelper.make_panel_box(FIELD, FIELD, 0, 21, 0)
	c.draw_style_box(bg, Rect2(Vector2.ZERO, c.size))
	var center := Vector2(442, 122)
	c.draw_circle(center, 119, accent.lerp(FIELD, 0.81))
	c.draw_circle(center, 102, accent.lerp(FIELD, 0.63))
	c.draw_circle(center, 89, accent)
	for i in 26:
		var radial := Vector2.RIGHT.rotated(TAU * i / 26.0)
		c.draw_line(center + radial * 94, center + radial * 104, Color("#fff8fd86"), 3, true)
	for i in 3:
		var v := Vector2(330 + 16 * i, 30 + i * 2)
		c.draw_line(v, v + Vector2(-56, 26), Color(accent, 0.24), 3.5, true)
	for pos in [Vector2(288, 55), Vector2(558, 89), Vector2(325, 147), Vector2(572, 29), Vector2(578, 171), Vector2(346, 36)]:
		_star(c, pos, 5 + fmod(pos.y, 11.0), accent if pos.x < 350 else GOLD)
	c.draw_set_transform(Vector2(442, 211), 0.0, Vector2(1.0, 0.23))
	c.draw_circle(Vector2(0, 19), 126, INK)
	c.draw_circle(Vector2(0, 12), 121, accent.darkened(0.39))
	c.draw_circle(Vector2.ZERO, 121, accent)
	c.draw_circle(Vector2.ZERO, 112, accent.lerp(PAPER, 0.55))
	c.draw_circle(Vector2.ZERO, 72, Color(INK, 0.25))
	c.draw_set_transform(Vector2.ZERO)


func _draw_postcard(c: Control, index: int) -> void:
	var sky: Color = [Color("#ff997c"), Color("#7765be"), Color("#6acfd9")][index]
	var shade: Color = [Color("#88425f"), Color("#483568"), Color("#28728d")][index]
	var trim: Color = MAP_COLORS[index]
	c.draw_style_box(UiThemeHelper.make_panel_box(sky, sky, 0, 11, 0), Rect2(Vector2.ZERO, c.size))
	c.draw_circle(Vector2(122, 31), 23, trim)
	c.draw_circle(Vector2(122, 31), 18, PAPER if index != 1 else GOLD)
	for i in 7:
		var ht := 10 + ((i * 7 + index * 5) % 23)
		c.draw_rect(Rect2(26 * i, 67 - ht, 22, ht), sky.lerp(shade, 0.45))
	_star(c, Vector2(18, 18), 6, PAPER)
	_star(c, Vector2(84, 13), 4, PAPER)
	_star(c, Vector2(156, 26), 6, PAPER)
	c.draw_style_box(UiThemeHelper.make_panel_box(shade, shade, 0, 9, 0), Rect2(0, 61, 178, 25))
	match index:
		0: # harbour and moored sugar freighter
			c.draw_line(Vector2(39, 64), Vector2(39, 13), shade, 6)
			c.draw_line(Vector2(33, 16), Vector2(75, 29), shade, 5)
			c.draw_line(Vector2(70, 28), Vector2(70, 43), shade, 2)
			c.draw_rect(Rect2(61, 41, 18, 11), MINT)
			c.draw_colored_polygon(PackedVector2Array([Vector2(83, 55), Vector2(164, 55), Vector2(154, 66), Vector2(95, 66)]), INK)
			for i in 3:
				c.draw_rect(Rect2(91 + i * 21, 42, 19, 13), [MINT, PINK, GOLD][i])
			c.draw_rect(Rect2(110, 33, 24, 9), PAPER)
			c.draw_rect(Rect2(114, 35, 13, 5), shade)
		1: # neon sweet shops
			for i in 3:
				var x := 10 + i * 55
				var y := 27 if i == 0 else 40
				c.draw_rect(Rect2(x, y, 46, 69 - y), INK)
				c.draw_rect(Rect2(x + 5, y + 10, 36, 13), GOLD)
				for j in 5:
					c.draw_rect(Rect2(x - 2 + j * 10, y, 10, 8), PINK if j % 2 == 0 else PAPER)
			c.draw_circle(Vector2(33, 23), 10, INK)
			_star(c, Vector2(33, 23), 8, MINT, 5)
		2: # crystal garden and a glass research dome
			c.draw_circle(Vector2(77, 51), 26, shade)
			c.draw_circle(Vector2(77, 51), 21, MINT)
			c.draw_arc(Vector2(77, 51), 15, PI + 0.14, 4.5, 14, PAPER, 4, true)
			c.draw_rect(Rect2(41, 49, 72, 17), PAPER)
			c.draw_rect(Rect2(52, 54, 50, 7), shade)
			for i in 3:
				var x := [17, 125, 147][i] as int
				var p := Vector2(x, 63)
				var top := Vector2(x + 6, 22 + i * 9)
				c.draw_colored_polygon(PackedVector2Array([p, top, p + Vector2(19, 0)]), PINK)
				c.draw_colored_polygon(PackedVector2Array([p + Vector2(8, 0), top, p + Vector2(19, 0)]), Color("#9865ca"))
	for i in 5:
		c.draw_rect(Rect2(14 + 32 * i, 71 + (i % 2) * 5, 18, 2), trim)
