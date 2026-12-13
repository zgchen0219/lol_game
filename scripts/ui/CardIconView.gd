class_name CardIconView
extends Control
## Draws card symbols on a 32×32 grid shared by the card picker and recipe book.

const WHITE := Color("#fffaf2")
const GOLD := Color("#ffdc79")
const CYAN := Color("#90eed6")
const INK := Color("#251c41")

var icon_kind: String = ""
var item_id: String = ""
var accent_color: Color = Color("#4deeea")
var is_evolved: bool = false
var is_signature: bool = false


func _init() -> void:
	size = Vector2(56.0, 56.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	if icon_kind == "star":
		_draw_star()
		return
	if is_evolved:
		_disc(16, 16, 12.5, Color(1.0, 0.78, 0.22, 0.20))
	else:
		_disc(16, 16, 11, Color(accent_color, 0.15))
	if is_signature:
		_arc(16, 16, 13, 3.20, 5.95, Color(GOLD, 0.42), 0.65)

	match icon_kind:
		"weapon":
			_draw_weapon()
		"passive":
			_draw_passive()
		"perk":
			_draw_perk()
		"augment":
			_draw_augment()
		"supply":
			_draw_supply()

	if is_evolved:
		_spark(4, 4, 3, GOLD)
	if size.x >= 38.0:
		_spark(28.5, 5.0, 2.8, WHITE)
		_spark(4.5, 25.5, 1.9, accent_color.lightened(0.38))


## Soft-edged sugar star. Small enough for the clock, also used as the result medal.
func _draw_star() -> void:
	var outline := PackedVector2Array()
	for i in range(10):
		var v := Vector2.UP.rotated(float(i) * TAU / 10.0)
		var r: float = 13.35 if i % 2 == 0 else 8.9
		outline.append(_p(16 + v.x * r, 17 + v.y * r))
	var closed := outline.duplicate()
	closed.append(closed[0])
	var candy: Color = accent_color
	var edge: Color = candy.darkened(0.18)
	draw_polyline(closed, edge, _s(4.5), true)
	for i in range(0, 10, 2):
		draw_circle(outline[i], _s(2.2), edge, true, -1.0, true)
	draw_colored_polygon(outline, candy)
	draw_polyline(closed, candy, _s(2.3), true)
	for i in range(0, 10, 2):
		draw_circle(outline[i], _s(1.2), candy, true, -1.0, true)
	_disc(15, 6.8, 1.15, WHITE)
	_disc(9.8, 18.7, 1.65, Color("#ff81a7"))
	_disc(22.2, 18.7, 1.65, Color("#ff81a7"))
	for x in [12, 20]:
		if item_id == "rest":
			_line(x - 1, 16, x + 1, 16.5, INK, 1.4)
		else:
			_disc(x, 15.8, 1.5, INK)
			_disc(x + 0.45, 15.35, 0.45, WHITE)
	_arc(16, 17.2, 2.2, 0.22, PI - 0.22, INK, 1.1)
	_spark(4, 6.2, 2.2, WHITE)
	_spark(27.5, 4.7, 2.65, CYAN)


static func make_star(icon_px: float, tint: Color = GOLD, resting: bool = false) -> CardIconView:
	var icon := CardIconView.new()
	icon.icon_kind = "star"
	icon.item_id = "rest" if resting else "happy"
	icon.accent_color = tint
	icon.custom_minimum_size = Vector2.ONE * icon_px
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return icon


func _p(gx: float, gy: float) -> Vector2:
	return Vector2(gx / 32.0 * size.x, gy / 32.0 * size.y)


func _s(value: float) -> float:
	return value / 32.0 * minf(size.x, size.y)


func _points(coords: PackedFloat32Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(0, coords.size(), 2):
		points.append(_p(coords[i], coords[i + 1]))
	return points


func _poly(coords: PackedFloat32Array, tint: Color) -> void:
	draw_colored_polygon(_points(coords), tint)


func _stroke(coords: PackedFloat32Array, tint: Color, width: float = 1.3) -> void:
	draw_polyline(_points(coords), tint, maxf(1.2, _s(width)), true)


func _line(x0: float, y0: float, x1: float, y1: float, tint: Color, width: float = 1.3) -> void:
	draw_line(_p(x0, y0), _p(x1, y1), tint, maxf(1.2, _s(width)), true)


func _arc(x: float, y: float, radius: float, start: float, finish: float, tint: Color, width: float = 1.3) -> void:
	draw_arc(_p(x, y), _s(radius), start, finish, 24, tint, maxf(1.2, _s(width)), true)


func _disc(x: float, y: float, radius: float, tint: Color) -> void:
	draw_circle(_p(x, y), _s(radius), tint, true, -1.0, true)


func _rect(x: float, y: float, width: float, height: float, tint: Color) -> void:
	draw_rect(Rect2(_p(x, y), _p(width, height)), tint)


func _spark(x: float, y: float, radius: float, tint: Color) -> void:
	var narrow: float = radius * 0.25
	_poly([x, y - radius, x + narrow, y, x, y + radius, x - narrow, y], tint)
	_poly([x - radius, y, x, y - narrow, x + radius, y, x, y + narrow], tint)


func _cross(x: float, y: float, radius: float, tint: Color, width: float = 1.3) -> void:
	_line(x - radius, y, x + radius, y, tint, width)
	_line(x, y - radius, x, y + radius, tint, width)


func _diamond(x: float, y: float, width: float, height: float, tint: Color) -> void:
	_poly([x, y - height, x + width, y, x, y + height, x - width, y], tint)


func _feather(base: Vector2, tip: Vector2, width: float, edge: Color, spine: Color) -> void:
	var shoulder: Vector2 = base.lerp(tip, 0.42)
	var side: Vector2 = (tip - base).normalized().orthogonal() * width
	var left: Vector2 = shoulder + side
	var right: Vector2 = shoulder - side
	_poly([base.x, base.y, left.x, left.y, tip.x, tip.y, right.x, right.y], edge)
	_poly([base.x, base.y, tip.x, tip.y, right.x, right.y], Color(INK, 0.38))
	_line(base.x, base.y, tip.x, tip.y, spine, 0.85)


func _draw_weapon() -> void:
	var accent: Color = accent_color
	var shine: Color = GOLD if is_evolved else WHITE
	match item_id:
		"yasuo_tempest":
			_arc(16, 16, 11, 0.15, 2.65, CYAN, 1.4)
			_arc(16, 15, 10, 3.35, 5.6, accent, 1.65)
			_line(5, 28, 11, 22, INK, 4.0)
			_poly([10, 21, 23, 6, 29, 3, 25, 11, 13, 23], accent)
			_poly([12, 21, 23, 6, 29, 3, 24, 9, 13, 22], shine)
			_line(8, 18, 15, 25, CYAN, 2.1)
			if is_evolved:
				_arc(16, 16, 14, -0.5, 2.9, GOLD, 1.1)
		"briar_slash":
			for i in range(-1, 2):
				var x: float = 16.0 + float(i) * 7.0
				var y: float = 5.0 + float(absi(i)) * 3.0
				_poly([x - 1, y + 5, x + 4, y, x + 2, y + 12, x - 7, y + 20], accent)
				_line(x + 4, y + 1, x + 2, y + 8, Color("#fecdd3"), 1.1)
			if is_evolved:
				_line(5, 10, 27, 23, Color("#881337"), 5.2)
				_line(5, 10, 27, 23, GOLD, 1.6)
		"riven_bunny":
			_stroke([13, 9, 9, 5, 10, 2, 14, 4, 16, 8], Color("#fbcfe8"), 1.6)
			_stroke([18, 8, 20, 3, 24, 2, 24, 6, 21, 10], Color("#fbcfe8"), 1.6)
			_poly([11, 10, 17, 7, 22, 10, 21, 20, 11, 20], accent)
			_poly([13, 12, 16, 10, 17, 19, 13, 19], INK)
			_diamond(17, 14, 2, 3, shine)
			_line(9, 20, 23, 20, CYAN, 2)
			_line(16, 21, 16, 25, accent, 2.6)
			_arc(16, 16, 12.5, 0.73, 2.41, shine, 1.2)
		"leona_shield":
			if is_evolved:
				for i in range(8):
					var ray: Vector2 = Vector2.RIGHT.rotated(TAU * float(i) / 8.0)
					var from: Vector2 = Vector2(16, 16) + ray * 12.0
					var to: Vector2 = Vector2(16, 16) + ray * 15.0
					_line(from.x, from.y, to.x, to.y, GOLD, 1.6)
			_poly([7, 8, 16, 4, 25, 8, 24, 19, 16, 28, 8, 19], accent)
			_poly([10, 10, 16, 7, 22, 10, 21, 18, 16, 24, 11, 18], INK)
			_disc(16, 15, 4.3, Color(GOLD, 0.30))
			_spark(16, 15, 7, shine)
		"jinx_meow":
			_line(6, 6, 18, 16, INK, 5.0)
			_line(15, 16, 9, 22, INK, 4.6)
			_poly([5, 7, 7, 5, 19, 14, 17, 18], CYAN)
			_line(14, 16, 10, 22, CYAN, 3)
			_poly([10, 19, 25, 7, 28, 11, 15, 22], accent)
			_poly([15, 19, 20, 17, 24, 23, 20, 26], accent)
			_line(12, 19, 24, 10, shine, 1.0)
			_poly([25, 6, 25, 2, 28, 5], GOLD)
			_poly([28, 8, 31, 4, 31, 8], GOLD)
			_spark(6, 6, 2.3, GOLD)
		"xayah_dagger":
			var side_count: int = 2 if is_evolved else 1
			for i in range(-side_count, side_count + 1):
				var angle: float = float(i) * (0.36 if is_evolved else 0.54)
				var base := Vector2(16.0 + float(i) * 2.4, 27.0 - float(absi(i)) * 2.0)
				var tip: Vector2 = base + Vector2.UP.rotated(angle) * (22.0 - float(absi(i)) * 3.0)
				_feather(base, tip, 2.5, accent if i == 0 else Color("#c026d3"), GOLD if is_evolved else CYAN)
		"iaido_slash":
			_line(4, 24, 19, 27, INK, 4.2)
			_line(6, 24, 15, 26, accent, 1.2)
			_arc(2, 1, 24, 0.12, 1.45, accent, 4.2)
			_arc(2, 1, 24, 0.04, 1.45, shine, 1.65)
			_spark(26, 6, 4.8, WHITE)
		"phantom_blades":
			for i in range(3):
				var x: float = 10.0 + float(i) * 6.0
				var y: float = 10.0 + float(i) * 4.0
				_arc(x, y, 8, -1.05, 1.83, INK, 4.8)
				_arc(x, y, 8, -1.05, 1.83, accent, 3.3)
				_arc(x, y, 7.8, -0.67, 1.2, shine, 1.05)
		"shark_bite":
			_arc(16, 14, 11, PI, TAU, accent, 3.5)
			_arc(16, 18, 11, 0, PI, accent, 3.5)
			_line(5, 15, 5, 18, Color("#881337"), 2.0)
			_line(27, 15, 27, 18, Color("#881337"), 2.0)
			for i in range(4):
				var x: float = 8.0 + float(i) * 4.7
				var inset: float = absf(float(i) - 1.5) * 2.2
				_poly([x, 6 + inset, x + 4, 6 + inset, x + 2.1, 15], shine)
				_poly([x + 0.9, 26 - inset, x + 3.9, 26 - inset, x + 2.8, 17], WHITE)
		"titan_hammer":
			_line(9, 23, 21, 11, INK, 5.8)
			_line(9, 23, 21, 11, accent, 3.1)
			_poly([13, 7, 19, 2, 29, 13, 24, 18], accent)
			_poly([13, 7, 19, 2, 21, 4, 15, 9], shine)
			_line(22, 15, 26, 11, INK, 1.5)
			_stroke([3, 28, 10, 26, 13, 29, 19, 26, 22, 28, 29, 25], GOLD, 1.4)
		"cyclonic_slicers":
			for i in range(3):
				var angle: float = float(i) * TAU / 3.0
				var inner: Vector2 = Vector2(16, 16) + Vector2.from_angle(angle) * 5.5
				var outer: Vector2 = Vector2(16, 16) + Vector2.from_angle(angle + 0.82) * 12.2
				_feather(inner, outer, 3.2, accent, shine)
				_arc(16, 16, 14, angle + 0.2, angle + 1.08, CYAN, 1.05)
			_arc(16, 16, 4.5, 0, TAU, accent, 2.6)
			_disc(16, 16, 1.4, shine)
		"radiant_field":
			_arc(16, 16, 12, 0, TAU, Color(accent, 0.7))
			_arc(16, 16, 8.5, 0, TAU, GOLD, 1.7)
			_disc(16, 16, 5, accent)
			_disc(16, 16, 2.8, shine)
			_line(16, 2, 16, 5, shine)
			_line(16, 27, 16, 30, shine)
			_line(2, 16, 5, 16, shine)
			_line(27, 16, 30, 16, shine)
		"iceblast_armor":
			_poly([16, 3, 26, 8, 27, 19, 21, 27, 11, 27, 5, 19, 6, 8], accent)
			_poly([16, 6, 23, 10, 24, 18, 20, 24, 12, 24, 8, 18, 9, 10], INK)
			for i in range(6):
				var ray: Vector2 = Vector2.UP.rotated(float(i) * TAU / 6.0)
				var tip: Vector2 = Vector2(16, 16) + ray * 8.0
				var branch: Vector2 = Vector2(16, 16) + ray * 4.3
				var side: Vector2 = ray.orthogonal() * 2.3
				_line(16, 16, tip.x, tip.y, shine, 1.15)
				_stroke([tip.x + side.x - ray.x, tip.y + side.y - ray.y, branch.x, branch.y,
					tip.x - side.x - ray.x, tip.y - side.y - ray.y], CYAN, 0.9)
		"statikk_blade":
			_line(6, 26, 11, 21, INK, 4.3)
			_poly([10, 19, 23, 6, 25, 5, 24, 11, 13, 22], accent)
			_line(10, 17, 16, 23, CYAN, 1.75)
			_stroke([4, 19, 13, 9, 14, 15, 22, 10, 20, 16, 29, 10], GOLD, 1.9)
			_spark(24, 7, 2.8, shine)
		"paw_poisoner":
			_poly([7, 22, 10, 16, 16, 13, 22, 16, 25, 22, 22, 26, 10, 26], INK)
			_disc(11, 21, 4.1, accent)
			_disc(16, 18, 5.2, accent)
			_disc(21, 21, 4.1, accent)
			_disc(16, 22, 4.6, accent)
			_disc(5.5, 14, 2.6, accent)
			_disc(10, 8.8, 2.9, accent)
			_disc(16, 7, 2.8, accent)
			_disc(22, 10.5, 2.6, accent)
			_disc(27, 6, 2.2, Color("#bef264"))
			_disc(28, 13, 1.3, shine)
		"tibbers_mech":
			_disc(7.5, 8, 4, accent)
			_disc(24.5, 8, 4, accent)
			_disc(7.5, 8, 2.1, INK)
			_disc(24.5, 8, 2.1, INK)
			_poly([9, 6, 23, 6, 27, 12, 25, 23, 21, 27, 11, 27, 7, 23, 5, 12], accent)
			_rect(8, 12, 16, 6, INK)
			_rect(9, 13, 14, 2, CYAN)
			_poly([11, 21, 14, 18, 19, 18, 22, 21, 21, 25, 12, 25], INK)
			for x in [13, 16, 19]:
				_line(float(x), 21, float(x), 24, shine, 0.8)
		"crossbow":
			_stroke([5, 8, 6, 14, 12, 20, 19, 25, 26, 26], accent, 3.1)
			_stroke([5, 8, 12, 20, 26, 26], shine, 0.9)
			_line(6, 28, 23, 11, INK, 4.1)
			_line(8, 26, 26, 8, shine, 1.45)
			_poly([22, 7, 29, 5, 27, 12], shine)
		"fishbones_rpg":
			_poly([4, 23, 6, 18, 10, 22], GOLD)
			_poly([4, 27, 7, 21, 11, 23], Color("#fb923c"))
			_poly([6, 18, 19, 8, 26, 16, 13, 26], accent)
			_poly([9, 19, 19, 11, 22, 14, 12, 22], INK)
			_poly([17, 8, 22, 3, 24, 7], accent)
			_poly([22, 18, 28, 18, 26, 13], accent)
			_poly([18, 9, 23, 5, 29, 5, 29, 11, 25, 15], shine)
			_disc(25, 8, 1.25, INK)
		"tesla_rifle":
			_poly([3, 15, 8, 12, 24, 12, 24, 18, 3, 18], accent)
			_poly([3, 16, 7, 17, 3, 21], accent)
			_poly([10, 18, 15, 18, 13, 25, 9, 25], accent)
			_line(6, 17, 22, 17, INK, 1.3)
			for x in [17, 21]:
				_arc(float(x), 15, 3.5, -PI / 2, PI / 2, shine, 1.5)
			_stroke([24, 15, 27, 13, 26, 10, 30, 7], CYAN, 1.25)
			_stroke([26, 14, 28, 16, 31, 16], CYAN)
		"ricochet_batblade":
			_poly([3, 10, 12, 13, 16, 19, 11, 24, 5, 17], accent)
			_poly([29, 10, 27, 17, 21, 24, 16, 19, 20, 13], accent)
			_poly([6, 14, 13, 16, 14, 20, 9, 18], INK)
			_poly([26, 14, 23, 18, 18, 20, 19, 16], INK)
			_diamond(16, 18, 4, 6, shine)
			_stroke([4, 8, 11, 4, 16, 8, 26, 3], CYAN, 1.15)
			_stroke([22, 3, 26, 3, 25, 7], CYAN, 1.15)
		"ember_shortbow":
			_stroke([10, 4, 12, 9, 9, 16, 11, 23, 8, 28], accent, 2.9)
			_stroke([10, 4, 5, 16, 8, 28], shine, 1.1)
			_line(5, 16, 25, 16, GOLD, 1.6)
			_poly([19, 11, 30, 16, 19, 21], accent)
			_poly([21, 14, 30, 16, 21, 18], GOLD)
			_line(4, 13, 7, 16, shine, 1.1)
			_line(4, 19, 7, 16, shine, 1.1)
		"blade_o_rang":
			for i in range(4):
				var direction: Vector2 = Vector2.UP.rotated(float(i) * PI * 0.5)
				var inner: Vector2 = Vector2(16, 16) + direction * 4.0
				var tip: Vector2 = Vector2(16, 16) + direction * 11.0 + direction.orthogonal() * 6.0
				_feather(inner, tip, 3.5, accent, shine)
			_arc(16, 16, 5, 0, TAU, INK, 3.5)
			_arc(16, 16, 4.4, 0, TAU, CYAN, 1.4)
		"uwu_blaster":
			_disc(9, 16, 6, accent)
			_disc(18, 16, 5.8, accent)
			_rect(9, 10.2, 9, 11.6, accent)
			_line(11, 21, 9, 26, accent, 3.5)
			_line(18, 13, 22, 13, INK, 1.75)
			_line(18, 18, 22, 18, INK, 1.75)
			for x in [8, 14]:
				_disc(float(x), 15, 2.05, INK)
				_disc(float(x) - 0.4, 14.4, 0.85, shine)
			_disc(25, 13, 1.6, CYAN)
			_disc(27, 18, 1.3, shine)
			_disc(30, 14, 1.05, CYAN)
		"sea_mine":
			for i in range(8):
				var direction: Vector2 = Vector2.RIGHT.rotated(float(i) * TAU / 8.0)
				var base: Vector2 = Vector2(16, 16) + direction * 8.0
				var tip: Vector2 = Vector2(16, 16) + direction * 13.0
				_line(base.x, base.y, tip.x, tip.y, GOLD, 2.5)
				_disc(tip.x, tip.y, 1.4, accent)
			_disc(16, 16, 9.5, INK)
			_arc(16, 16, 8.3, 0, TAU, accent, 1.7)
			_disc(16, 16, 4, Color("#7f1d1d"))
			_disc(16, 16, 2.6, Color("#fb7185"))
			_disc(15.5, 15.3, 0.9, shine)
		"annihilator":
			var target := PackedVector2Array()
			for i in range(33):
				var angle: float = TAU * float(i) / 32.0
				target.append(_p(16 + cos(angle) * 12, 24 + sin(angle) * 4))
			draw_polyline(target, Color("#fb7185"), maxf(1.2, _s(1.55)), true)
			_cross(16, 24, 6, accent, 1.5)
			_poly([11, 2, 21, 2, 19, 22, 13, 22], Color("#fb7185"))
			_poly([14, 2, 18, 2, 17.5, 23, 14.5, 23], shine)
			_spark(16, 24, 5, WHITE)
		"city_transit":
			_line(3, 30, 13, 21, accent, 1.6)
			_line(29, 30, 19, 21, accent, 1.6)
			_line(6, 29, 26, 29, CYAN, 1.05)
			_line(9, 26, 23, 26, CYAN, 1.05)
			_poly([12, 4, 20, 4, 25, 8, 26, 19, 22, 25, 10, 25, 6, 19, 7, 8], accent)
			_poly([11, 8, 21, 8, 23, 11, 23, 14, 9, 14, 9, 11], INK)
			_poly([12, 9, 20, 9, 22, 12, 10, 12], CYAN)
			_disc(11, 18.5, 2.1, GOLD)
			_disc(21, 18.5, 2.1, GOLD)
			_line(13, 22, 19, 22, INK, 1.65)


func _draw_passive() -> void:
	var accent: Color = accent_color
	match item_id:
		"damage":
			_feather(Vector2(11, 20), Vector2(25, 5), 3.1, accent, WHITE)
			_feather(Vector2(21, 20), Vector2(7, 5), 3.1, accent, CYAN)
			_line(8, 17, 14, 23, WHITE, 1.8)
			_line(18, 23, 24, 17, WHITE, 1.8)
			_line(10, 22, 6, 27, accent, 2.2)
			_line(22, 22, 26, 27, accent, 2.2)
		"ability_haste":
			_arc(16, 16, 11, -0.72, 4.32, accent, 2.0)
			_poly([8, 7, 13, 4, 13, 10], WHITE)
			_poly([17, 6, 11, 17, 17, 17], GOLD)
			_poly([17, 14, 22, 14, 15, 26], GOLD)
		"crit_chance":
			_arc(16, 16, 9, 0, TAU, accent, 1.75)
			_cross(16, 16, 12, WHITE, 1.1)
			for x in [6, 26]:
				for y in [6, 26]:
					_diamond(float(x), float(y), 1.4, 2.3, accent)
			_disc(16, 16, 2.1, GOLD)
		"area_size":
			_disc(16, 16, 2.4, WHITE)
			_arc(16, 16, 5.5, 0, TAU, accent, 1.3)
			_arc(16, 16, 9.1, 0, TAU, accent, 1.1)
			for i in range(4):
				var direction: Vector2 = Vector2.UP.rotated(float(i) * PI * 0.5)
				var edge: Vector2 = Vector2(16, 16) + direction * 10.5
				var side: Vector2 = direction.orthogonal() * 2.6
				var point: Vector2 = edge + direction * 4.1
				_poly([edge.x + side.x, edge.y + side.y, point.x, point.y, edge.x - side.x, edge.y - side.y], GOLD)
		"move_speed":
			_poly([14, 7, 22, 7, 20, 20, 11, 22, 10, 18], accent)
			_poly([10, 20, 24, 19, 28, 22, 26, 25, 8, 25], accent)
			_line(11, 26, 27, 26, WHITE, 1.45)
			_stroke([15, 11, 8, 11, 4, 8], CYAN)
			_stroke([13, 14, 8, 14, 5, 12], CYAN)
			_line(3, 20, 8, 19, WHITE)
		"max_health":
			_disc(11, 12, 6.0, accent)
			_disc(21, 12, 6.0, accent)
			_poly([5, 13, 27, 13, 26, 17, 16, 27, 6, 17], accent)
			_cross(16, 15, 4, WHITE, 2.2)
		"armor":
			_poly([16, 4, 26, 8, 25, 20, 16, 28, 7, 20, 6, 8], accent)
			_poly([16, 8, 22, 11, 21, 18, 16, 23, 11, 18, 10, 11], INK)
			_stroke([11, 15, 16, 18, 21, 15], GOLD, 1.95)
		"health_regen":
			_poly([14, 4, 21, 16, 7, 16], accent)
			_disc(14, 19, 7.5, accent)
			_arc(14, 19, 4.5, 1.75, 2.88, WHITE, 1.5)
			_cross(24, 10, 4, WHITE, 2.0)
		"duration":
			_poly([8, 7, 24, 7, 16, 16], accent)
			_poly([16, 16, 24, 25, 8, 25], accent)
			_poly([10, 24, 16, 20, 22, 24], GOLD)
			_line(7, 5, 25, 5, WHITE, 2.2)
			_line(7, 27, 25, 27, WHITE, 2.2)
		"projectiles":
			for x in [8.0, 16.0, 24.0]:
				var y: float = 11 if x == 16.0 else 15
				_diamond(x, y, 3.4, 7, accent)
				_line(x, y - 4, x, y + 3, WHITE, 1.05)
				_line(x, y + 9, x, y + 12, CYAN, 1.05)
		"pickup_range":
			_arc(16, 15, 8, 0, PI, accent, 4.7)
			_rect(5.7, 8, 4.6, 8, Color("#fb7185"))
			_rect(21.7, 8, 4.6, 8, CYAN)
			_line(8, 7, 8, 10, WHITE, 1.7)
			_line(24, 7, 24, 10, WHITE, 1.7)
			_spark(16, 13, 3.9, GOLD)
			_disc(16, 6, 1.1, WHITE)


func _draw_perk() -> void:
	var accent: Color = accent_color
	_poly([16, 3, 28, 23, 4, 23], Color(accent, 0.76))
	_poly([4, 9, 28, 9, 16, 29], Color(accent, 0.76))
	_diamond(16, 16, 9.2, 10.8, INK)
	match item_id:
		"perk_gambler_dice":
			_rect(11, 11, 10, 10, accent)
			_disc(13.5, 13.5, 1.05, WHITE)
			_disc(16, 16, 1.05, WHITE)
			_disc(18.5, 18.5, 1.05, WHITE)
		"perk_compound_interest":
			_disc(16, 16, 5.8, GOLD)
			_arc(16, 16, 3.7, 0, TAU, INK)
			_line(16, 13, 16, 19, INK)
		"perk_armor_shredder":
			_feather(Vector2(12, 21), Vector2(20, 11), 2.7, accent, WHITE)
			_line(11, 17, 15, 21, GOLD)
		"perk_risk_berserk":
			_line(11, 11, 21, 21, WHITE, 1.6)
			_line(11, 21, 21, 11, accent, 1.8)
			_line(11, 17, 15, 21, GOLD)
			_line(17, 21, 21, 17, GOLD)
		"perk_jackpot_anvil":
			_poly([9, 13, 23, 13, 20, 16, 12, 16], GOLD)
			_rect(14, 15, 4, 5, accent)
			_line(12, 20, 20, 20, WHITE, 1.4)
		"perk_twin_cast":
			_arc(13, 16, 3.6, 0, TAU, accent, 1.7)
			_arc(19, 16, 3.6, 0, TAU, WHITE, 1.7)
		"perk_golden_touch":
			_spark(16, 16, 6, GOLD)
			_disc(20.5, 11.5, 1.05, WHITE)


func _draw_augment() -> void:
	var accent: Color = accent_color
	_poly([6, 11, 7, 4, 13, 9], accent)
	_poly([19, 9, 25, 4, 26, 12], accent)
	_poly([16, 5, 26, 11, 26, 22, 16, 28, 6, 22, 6, 11], accent)
	_poly([16, 8, 23, 12, 23, 21, 16, 25, 9, 21, 9, 12], INK)
	_diamond(16, 16, 6.2, 8, Color(accent, 0.42))
	match item_id:
		"glass_cannon":
			_feather(Vector2(13, 21), Vector2(20, 11), 2.3, accent, WHITE)
		"zoomies":
			_stroke([12, 18, 16, 12, 15, 17, 20, 14], WHITE, 1.5)
		"colossus":
			_poly([16, 12, 20, 14, 19, 18, 16, 21, 13, 18, 12, 14], WHITE)
		"treasure_cat":
			_disc(16, 16, 3.3, GOLD)
			_line(16, 14, 16, 18, INK)
		"overclock":
			_arc(16, 16, 3.8, -0.6, 4.56, WHITE, 1.4)
			_stroke([14, 12, 16, 12, 16, 17, 18, 18], CYAN)
		"vampiric_claws":
			_poly([16, 12, 19, 17, 13, 17], WHITE)
			_disc(16, 17.5, 2.95, WHITE)
		"twin_fang":
			_poly([11, 14, 15, 14, 14, 20], WHITE)
			_poly([17, 14, 21, 14, 18, 20], WHITE)
		"chain_detonation":
			_spark(16, 16, 4.25, WHITE)
			_disc(20, 12, 0.85, GOLD)


func _draw_supply() -> void:
	var accent: Color = accent_color
	_rect(5, 10, 22, 16, INK)
	_rect(4, 10, 24, 4, accent)
	_rect(5, 23, 22, 3, accent)
	_line(11, 10, 11, 7, WHITE)
	_line(11, 7, 20, 7, WHITE)
	_line(20, 7, 20, 10, WHITE)
	_cross(14, 18, 4, Color("#38f2af"), 2.6)
	_disc(24, 21, 3.2, GOLD)
	_spark(27, 7, 2.8, GOLD)


static func make_choice_emblem(choice: Dictionary, _player: Dictionary, box_size: float = 58.0) -> Control:
	var icon := CardIconView.new()
	icon.accent_color = Color(choice.get("color", Color("#4deeea")))
	var kind: String = str(choice.get("kind", ""))
	var signature_champion: String = ""
	match kind:
		"weapon_new", "weapon_upgrade", "weapon_evolve":
			icon.icon_kind = "weapon"
			icon.item_id = str(choice.get("weapon_id", ""))
			icon.is_evolved = kind == "weapon_evolve"
			signature_champion = GameCatalog.get_weapon_signature_champion(icon.item_id)
			icon.is_signature = not signature_champion.is_empty()
		"passive_new", "passive_upgrade":
			icon.icon_kind = "passive"
			icon.item_id = str(choice.get("passive_id", ""))
		"rarity_perk":
			icon.icon_kind = "perk"
			icon.item_id = str(choice.get("perk_id", ""))
		"augment":
			icon.icon_kind = "augment"
			icon.item_id = str(choice.get("augment_id", ""))
		_:
			icon.icon_kind = "supply"
			icon.item_id = "supply"

	var root := Control.new()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var frame: PanelContainer = _make_frame(icon, box_size, 10, 4)
	frame.size = Vector2(box_size, box_size)
	root.add_child(frame)

	root.custom_minimum_size = Vector2(box_size, box_size)
	var avatar_scale: float = minf(box_size / 56.0, 1.0)
	if icon.is_signature:
		root.custom_minimum_size += Vector2(6.0, 4.0) * avatar_scale
		_add_signature_avatar(root, signature_champion, box_size, avatar_scale)
	return root


static func _add_signature_avatar(root: Control, champion_id: String, box_size: float, avatar_scale: float) -> void:
	var cdef: Dictionary = GameCatalog.CHAMPIONS[champion_id]
	var sheet: Texture2D = load(str(cdef["sprite_path"])) as Texture2D
	if sheet == null:
		return

	var avatar_frame := PanelContainer.new()
	avatar_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_frame.position = Vector2(box_size - 20.0 * avatar_scale, box_size - 22.0 * avatar_scale)
	avatar_frame.size = Vector2.ONE * 26.0 * avatar_scale
	avatar_frame.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(INK, GOLD, 2, 9, 1)
	)

	var first_frame := AtlasTexture.new()
	first_frame.atlas = sheet
	first_frame.region = Rect2(0.0, 0.0, float(sheet.get_width()) / float(int(cdef["hframes"])), float(sheet.get_height()))
	first_frame.filter_clip = true
	var avatar := TextureRect.new()
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar.texture = first_frame
	avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	avatar.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	avatar_frame.add_child(avatar)
	root.add_child(avatar_frame)


static func make_weapon_mini_icon(weapon_id: String, icon_px: float = 24.0, evolved: bool = false) -> Control:
	var wdef: Dictionary = GameCatalog.WEAPONS.get(weapon_id, {})
	var icon := CardIconView.new()
	icon.icon_kind = "weapon"
	icon.item_id = weapon_id
	icon.accent_color = Color(wdef.get("color", Color("#4deeea")))
	icon.is_evolved = evolved
	icon.is_signature = not GameCatalog.get_weapon_signature_champion(weapon_id).is_empty()
	var frame: PanelContainer = _make_frame(icon, icon_px, 5, 2)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return frame


static func _make_frame(icon: CardIconView, box_size: float, radius: int, padding: int) -> PanelContainer:
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = Vector2(box_size, box_size)
	var is_gold: bool = icon.is_evolved or icon.is_signature
	var border: Color = GOLD if is_gold else icon.accent_color.lightened(0.18)
	frame.add_theme_stylebox_override(
		"panel",
		UiThemeHelper.make_panel_box(INK.lerp(border, 0.11), border, 2 if is_gold else 1, radius + 3, padding)
	)
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(icon)
	return frame
