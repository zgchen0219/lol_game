class_name ChampionHealthBar
extends Control

enum BarStyle { OVERHEAD, HUD_BOTTOM }

const OVERHEAD_SIZE := Vector2(108, 22)
const NAME_HEIGHT := 14.0

var style: BarStyle = BarStyle.OVERHEAD
var is_local_player: bool = true
var player_name: String = ""
var show_name: bool = false
var level: int = 1
var hp: float = 1000.0
var max_hp: float = 1000.0
var shield: float = 0.0
var shield_timer: float = 0.0
var ice_armor_ready: bool = false
var hp_regen: float = 0.0
var dead: bool = false
var revive_progress: float = 0.0
var resource_ratio: float = 0.0
var resource_color: Color = Color("#38bdf8")
var show_resource: bool = true

var _trail_hp: float = 0.0
var _trail_hold: float = 0.0
var _pulse_t: float = 0.0
var _has_sample: bool = false
var _frame: StyleBoxFlat = UiThemeHelper.make_panel_box(Color("#251c41", 0.96), Color("#ffdc79"), 1, 7, 0)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if style == BarStyle.HUD_BOTTOM:
		custom_minimum_size = Vector2(260, 30)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		size = OVERHEAD_SIZE


func reset_state() -> void:
	_has_sample = false
	_trail_hold = 0.0
	_pulse_t = 0.0


func update_state(p_data: Dictionary, extra: Dictionary, dt: float) -> void:
	var stats: Dictionary = p_data["stats"]
	var next_hp: float = maxf(0.0, float(p_data["hp"]))
	var next_dead: bool = bool(p_data["dead"])
	var sample_dt: float = maxf(0.0, dt)
	max_hp = float(stats["max_hp"])
	if not _has_sample or dead != next_dead or next_hp >= _trail_hp:
		_trail_hp = next_hp
		_trail_hold = 0.0
	elif next_hp < hp:
		_trail_hold = 0.12
	elif _trail_hp > next_hp:
		var decay_dt: float = maxf(0.0, sample_dt - _trail_hold)
		_trail_hold = maxf(0.0, _trail_hold - sample_dt)
		_trail_hp = move_toward(_trail_hp, next_hp, maxf(1.0, max_hp) * 1.65 * decay_dt)
	_has_sample = true
	hp = next_hp
	dead = next_dead
	shield = maxf(0.0, float(p_data["shield"]))
	shield_timer = float(p_data["shield_timer"])
	ice_armor_ready = bool(p_data["ice_armor_ready"])
	hp_regen = float(stats["hp_regen"])
	revive_progress = clampf(float(p_data["revive_progress"]), 0.0, 1.0)
	level = int(p_data["level"])
	player_name = str(extra.get("player_name", p_data["name"]))
	is_local_player = bool(extra.get("is_local_player", true))
	show_name = bool(extra.get("show_name", false))
	var resource: Dictionary = extra.get("resource", {})
	resource_ratio = clampf(float(resource.get("ratio", 0.0)), 0.0, 1.0)
	resource_color = Color(resource.get("color", Color("#38bdf8")))
	show_resource = not resource.is_empty()
	if _is_low_health():
		_pulse_t = fposmod(_pulse_t + sample_dt * 7.0, TAU)
	else:
		_pulse_t = 0.0
	if style == BarStyle.OVERHEAD:
		size = OVERHEAD_SIZE + Vector2(0, NAME_HEIGHT if show_name else 0.0)
	queue_redraw()


func _is_low_health() -> bool:
	return not dead and hp <= max_hp * 0.30


func _draw() -> void:
	if not _has_sample:
		return
	var overhead: bool = style == BarStyle.OVERHEAD
	var top: float = NAME_HEIGHT if overhead and show_name else 0.0
	var left: float = 23.0 if overhead else 0.0
	var frame_rect := Rect2(left, top, size.x - left, size.y - top)
	var slot := Rect2(frame_rect.position + Vector2(3, 3), frame_rect.size - Vector2(6, 10))
	var pulse: float = (sin(_pulse_t) + 1.0) * 0.5
	var border: Color = Color("#ffdc79") if is_local_player else Color("#9fd8ff")
	if _is_low_health():
		border = border.lerp(Color("#ff6487"), 0.45 + pulse * 0.45)
	_frame.border_color = border
	draw_style_box(_frame, frame_rect)
	draw_rect(slot, Color("#1b1431"))

	if overhead:
		var badge := Rect2(1, top + 1, 20, 20)
		draw_circle(badge.get_center(), 11, Color("#251c41"), true, -1.0, true)
		draw_circle(badge.get_center(), 9, border, true, -1.0, true)
		_draw_caption(str(level), badge, 11, Color("#251c41"), HORIZONTAL_ALIGNMENT_CENTER, false)
		if show_name:
			_draw_caption(player_name, Rect2(-12, 0, size.x + 24, NAME_HEIGHT), 11, Color("#eef5ff"))

	if dead:
		_fill_range(slot, 0.0, revive_progress, Color("#ffc845"))
		_draw_caption("救援 %d%%" % roundi(revive_progress * 100.0), slot, 10 if overhead else 12, Color.WHITE)
		return

	var cap: float = maxf(1.0, maxf(max_hp, hp + shield))
	var hp_fraction: float = clampf(hp / cap, 0.0, 1.0)
	var trail_fraction: float = clampf(_trail_hp / cap, hp_fraction, 1.0)
	var shield_end: float = clampf((hp + shield) / cap, hp_fraction, 1.0)
	var life: Color = Color("#77efd0") if is_local_player else Color("#91cdff")
	if _is_low_health():
		life = (Color("#ff6487") if is_local_player else Color("#ff6b6b")).lightened(pulse * 0.24)
	_fill_range(slot, hp_fraction, trail_fraction, Color("#ffae8e", 0.98))
	_fill_range(slot, 0.0, hp_fraction, life)
	_fill_range(Rect2(slot.position, Vector2(slot.size.x, 2)), 0.0, hp_fraction, life.lightened(0.38))
	if shield_end > hp_fraction:
		_fill_range(slot, hp_fraction, shield_end, Color("#e6f4ff", 0.94))
		draw_rect(Rect2(slot.position + Vector2(slot.size.x * hp_fraction, 0), Vector2(1, slot.size.y)), Color.WHITE)
	elif ice_armor_ready:
		draw_rect(Rect2(slot.end.x - 3, slot.position.y, 3, slot.size.y), Color("#9de2ff"))
	_draw_ticks(slot, cap)

	if show_resource:
		var strip := Rect2(slot.position.x, slot.end.y + 1, slot.size.x, 3)
		draw_rect(strip, Color("#1b1431"))
		_fill_range(strip, 0.0, resource_ratio, resource_color)

	if not overhead:
		# A non-colour low-health cue keeps the warning clear with red/green colour blindness.
		var hp_text: String = "%d / %d" % [ceili(hp), roundi(max_hp)]
		if shield > 0.0:
			hp_text = "%d (+%d盾 %.1fs) / %d" % [ceili(hp), ceili(shield), shield_timer, roundi(max_hp)]
		if _is_low_health():
			_draw_caption("危险" if shield <= 0.0 else "!", slot.grow(-3), 11, Color("#fff6e7"), HORIZONTAL_ALIGNMENT_LEFT)
		elif ice_armor_ready and shield <= 0.0:
			_draw_caption("冰甲", slot.grow(-3), 11, Color("#bcffff"), HORIZONTAL_ALIGNMENT_LEFT)
		_draw_caption(hp_text, slot, 13, Color.WHITE)
		if hp_regen >= 0.5 and hp < max_hp - 1.0 and (shield <= 0.0 or slot.size.x >= 320.0):
			_draw_caption("+%.1f/s" % hp_regen, slot.grow(-2), 11, Color("#bcffe1"), HORIZONTAL_ALIGNMENT_RIGHT)


func _fill_range(rect: Rect2, start: float, finish: float, tint: Color) -> void:
	if finish > start:
		draw_rect(Rect2(rect.position + Vector2(rect.size.x * start, 0), Vector2(rect.size.x * (finish - start), rect.size.y)), tint)


func _draw_ticks(slot: Rect2, cap: float) -> void:
	var step: int = 100 if cap <= 3200.0 else 250
	if slot.size.x * step / cap < 4.0:
		step = 250 if cap <= 4200.0 else 500
	for point in range(step, ceili(cap), step):
		var major: bool = point % 1000 == 0
		var width: float = 2.0 if major else 1.0
		var x: float = slot.position.x + slot.size.x * float(point) / cap - width * 0.5
		var height: float = slot.size.y if major else slot.size.y * 0.40
		draw_rect(Rect2(x, slot.position.y, width, height), Color("#251c41", 0.65 if major else 0.45))


func _draw_caption(caption: String, rect: Rect2, font_size: int, tint: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, outline: bool = true) -> void:
	var font: Font = get_theme_default_font()
	var baseline := Vector2(rect.position.x, rect.get_center().y + (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
	if outline:
		draw_string_outline(font, baseline, caption, align, rect.size.x, font_size, 3, Color("#251c41"))
	draw_string(font, baseline, caption, align, rect.size.x, font_size, tint)


static func compute_hero_resource(world: SimWorld, player: Dictionary) -> Dictionary:
	match str(player["champion_id"]):
		"yasuo":
			return {"ratio": float(player["flow"]) / 100.0, "color": Color("#38bdf8")}
		"riven":
			var hop_distance: float = 4.4
			for slot in player["weapons"]:
				if str(slot["id"]) == "riven_bunny" and bool(slot["evolved"]):
					hop_distance = 3.0
					break
			return {"ratio": float(player["move_charge"]) / hop_distance, "color": Color("#34d399")}
		"briar":
			var frenzy: float = float(player["frenzy_timer"])
			if frenzy > 0.0:
				return {"ratio": frenzy / 6.0, "color": Color("#ff2a55")}
			return {"ratio": 1.0 - float(player["skill_e_cd"]) / 10.0, "color": Color("#fb7185")}
		"jinx":
			var buff: float = float(player["passive_buff_timer"])
			if buff > 0.0:
				return {"ratio": buff / 4.5, "color": Color("#ffd166")}
			return {"ratio": float(player["jinx_kill_accum"]) / 40.0, "color": Color("#ff4fd8")}
		"leona":
			return {"ratio": 1.0 - float(player["skill_e_cd"]) / 10.0, "color": Color("#fbbf24")}
		"xayah":
			var count: int = 0
			for feather in world.feathers:
				if str(feather["owner_id"]) == str(player["id"]):
					count += 1
			return {"ratio": float(count) / 8.0, "color": Color("#c084fc")}
	return {}
