class_name UiThemeHelper
extends RefCounted
## Builds a cohesive Anima Squad sci-fi neon `Theme` with CJK font support (`Noto Sans CJK SC`).


static func build_anima_theme() -> Theme:
	var theme := Theme.new()

	var sys_font := SystemFont.new()
	sys_font.font_names = PackedStringArray([
		"Noto Sans CJK SC",
		"Noto Sans CJK TC",
		"PingFang SC",
		"WenQuanYi Micro Hei",
		"Microsoft YaHei",
		"Sans-Serif",
	])
	sys_font.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	theme.default_font = sys_font
	theme.default_font_size = 14

	theme.set_color("font_color", "Label", Color("#eef4ff"))

	var btn_normal := make_panel_box(Color(0.11, 0.16, 0.30, 0.92), Color("#4deeea"), 1, 8)
	var btn_hover := make_panel_box(Color(0.16, 0.24, 0.44, 0.98), Color("#ff4fd8"), 2, 8)
	var btn_pressed := make_panel_box(Color(0.22, 0.32, 0.56, 1.0), Color("#38f2af"), 2, 8)
	var btn_disabled := make_panel_box(Color(0.08, 0.10, 0.18, 0.65), Color(1, 1, 1, 0.12), 1, 8)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_color("font_color", "Button", Color("#eef4ff"))
	theme.set_color("font_hover_color", "Button", Color("#ffffff"))
	theme.set_color("font_disabled_color", "Button", Color(0.55, 0.62, 0.75, 0.6))

	return theme


static func make_panel_box(bg: Color, border: Color, border_width: int = 1, radius: int = 10, pad: int = 10) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = pad
	sb.content_margin_bottom = pad
	return sb
