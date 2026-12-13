class_name UiThemeHelper
extends RefCounted
## Star Candy's shared CJK type, plum ink and candy-coloured controls.

const INK := Color("#251c41")
const PANEL := Color("#392d57")
const FIELD := Color("#292043")
const EDGE := Color("#705d95")
const PAPER := Color("#fff6e7")
const MUTED := Color("#cfbfeb")
const GOLD := Color("#ffdc79")
const PINK := Color("#ff94b3")
const MINT := Color("#90eed6")


static func candy_font(weight: int = 400) -> SystemFont:
	var font := SystemFont.new()
	font.font_names = PackedStringArray([
		"Noto Sans CJK SC", "PingFang SC", "Microsoft YaHei", "Source Han Sans SC",
		"Noto Sans SC", "WenQuanYi Micro Hei", "Noto Sans CJK TC", "Sans-Serif",
	])
	font.font_weight = weight
	font.oversampling = 2.0
	font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return font


static func build_anima_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font = candy_font()
	theme.default_font_size = 14
	theme.set_color("font_color", "Label", PAPER)

	theme.set_stylebox("normal", "Button", make_panel_box(PANEL, EDGE, 1, 10))
	theme.set_stylebox("hover", "Button", make_panel_box(Color("#554271"), PINK, 2, 10))
	theme.set_stylebox("pressed", "Button", make_panel_box(Color("#463662"), MINT, 2, 10))
	theme.set_stylebox("disabled", "Button", make_panel_box(FIELD, Color("#574872"), 1, 10))
	theme.set_stylebox("focus", "Button", make_panel_box(Color.TRANSPARENT, PAPER, 2, 10, 0))
	theme.set_color("font_color", "Button", PAPER)
	theme.set_color("font_hover_color", "Button", Color.WHITE)
	theme.set_color("font_pressed_color", "Button", MINT)
	theme.set_color("font_disabled_color", "Button", Color("#ad9fc6"))

	theme.set_stylebox("normal", "LineEdit", make_panel_box(FIELD, EDGE, 2, 12, 10))
	theme.set_stylebox("focus", "LineEdit", make_panel_box(Color.TRANSPARENT, MINT, 2, 12, 0))
	theme.set_color("font_color", "LineEdit", PAPER)
	theme.set_color("caret_color", "LineEdit", MINT)
	theme.set_color("selection_color", "LineEdit", EDGE)
	theme.set_stylebox("panel", "TooltipPanel", make_panel_box(INK, EDGE, 2, 10, 12))
	theme.set_color("font_color", "TooltipLabel", PAPER)
	return theme


static func make_panel_box(bg: Color, border: Color, border_width: int = 1, radius: int = 10, pad: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(pad)
	return sb
