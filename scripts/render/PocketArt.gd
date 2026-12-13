extends RefCounted
## Original low-resolution stickers. Periods are clear pixels; a shared violet
## keyline keeps the silhouettes visible on all three floor colours.
const INK := {
	"#": Color("#332245"), "w": Color("#fffaf1"), "c": Color("#ffeabd"),
	"g": Color("#ffbe48"), "o": Color("#ee7755"), "b": Color("#a34560"),
	"p": Color("#ff839b"), "r": Color("#ef3d72"), "l": Color("#ffbec5"),
	"t": Color("#a7ffeb"), "m": Color("#49dfc7"), "i": Color("#277697"),
	"v": Color("#977bf2"), "a": Color("#b1e4ff"), "j": Color("#62beff"),
}
const PATTERNS := {
	"gem": [
		"....##....",
		"...#ww#...",
		"..#wccg#..",
		".#wwccgo#.",
		"#wwccgggo#",
		"#ccggggoo#",
		".#ggggoo#.",
		"..#ggoo#..",
		"...#oo#...",
		"....##....",
	],
	"gold_coin": [
		"....######....",
		"..##wwccgg##..",
		".#wwgggggcco#.",
		".#wgcgggggco#.",
		"#wggggwwgggco#",
		"#cggggwwggggo#",
		"#cggwwwwwwggo#",
		"#cgggwwwwgggo#",
		"#ggggwwwwgggo#",
		"#ggggwggwggco#",
		".#gggggggcco#.",
		".#ogggggggoo#.",
		"..##oooooo##..",
		"....######....",
	],
	"health_pack": [
		"..####..####..",
		".#wttm##tttm#.",
		"#wwtttmmtttmm#",
		"#wttmmmmmmmmi#",
		"#ttmmmwwmmmmi#",
		"#mmmmmwwmmmmi#",
		"#mmmwwwwwwmmi#",
		".#mmwwwwwwmi#.",
		"..#mmmwwmmi#..",
		"...#mmwwmi#...",
		"....#mmmi#....",
		".....#mi#.....",
		"......##......",
	],
	"magnet_orb": [
		".####..####.",
		"#wwww##wwww#",
		"#aajj##aajj#",
		"#pppp##pppp#",
		"#plpr##plpr#",
		"#plpr##plpr#",
		"#pppr##pppr#",
		"#rppp##pprr#",
		".#rppppppr#.",
		".#rrpppprr#.",
		"..#rrrrrr#..",
		"...######...",
	],
	"access_card": [
		".################.",
		"#wwwwccccccccccco#",
		"#wccggggggggggggo#",
		"#wcggggcggggggggo#",
		"#wcgggcwcgg###ggo#",
		"#wcggcwwwcg###ggo#",
		".#cgcwwwwwcggggo#.",
		"#wcggcwwwcg###ggo#",
		"#wcgggcwcgggggggo#",
		"#wcggggcggg###ggo#",
		"#wcgggggggggggggo#",
		"#gooooooooooooooo#",
		".################.",
	],
	"postcat": [
		"...##..........##...",
		"..#cc##......##cc#..",
		"..#cpoc######copc#..",
		"..#cpggggggggggpc#..",
		"..#cggggggggggggc#..",
		".#wcggggcggcgggggc#.",
		".#wcgggggcgggggggc#.",
		"#wcggg##gggg##gggcc#",
		"#wccgg##cwwc##gggcc#",
		"#wclllwwwwwwwwlllwc#",
		".#wwwwwww##wwwwwww#.",
		".#cwwwww#ww#wwwwwc#.",
		"..##cwwwwwwwwwwc##..",
		"....###cccccc###....",
		".......######.......",
	],
	"moonbun": [
		"....###......###....",
		"...#wcw#....#wcw#...",
		"...#wpw#....#wpw#...",
		"...#wpw#....#wpw#...",
		"...#wpw######wpw#...",
		"...#wwwwwwwwwwww#...",
		"..#wwwwwwwwwwwwww#..",
		".#wwwwwwwwwwwwwwww#.",
		".#www##wwwwww##www#.",
		".#www##wwwwww##www#.",
		".#wlllwwwppwwwlllw#.",
		".#cwwwwww##wwwwwwc#.",
		"..#cwwww#ww#wwwwc#..",
		"...##cwwwwwwwwc##...",
		".....##########.....",
	],
	"seedling": [
		"............####....",
		"....####..##tmm#....",
		"....#ttm##ttmm#.....",
		".....#tmmmmi##......",
		"......####m#........",
		".....##########.....",
		"...##wwtttttttt##...",
		"..#wwttttttttttmm#..",
		".#wwttttttttttttmm#.",
		".#wtt##tttttt##tmm#.",
		"#mttt##tttttt##ttmm#",
		"#mttllttt##tttllttm#",
		".#mmtttt#tt#ttttmm#.",
		"..##mmmmmmmmmmmm##..",
		"....############....",
	],
	"frost": [
		"....#w#....",
		"..#.#w#.#..",
		".#w##w##w#.",
		"..#wwwww#..",
		"###wwwww###",
		"wwwwwwwwwww",
		"###wwwww###",
		"..#wwwww#..",
		".#w##w##w#.",
		"..#.#w#.#..",
		"....#w#....",
	],
	"pop": [
		".....##.....",
		"....#ww#....",
		".####ww####.",
		".#wwwggwww#.",
		"..#wgccgw#..",
		".#wgccccgw#.",
		"#wwgccccgww#",
		".#wwgccgww#.",
		"..#wwggww#..",
		".#ww#ww#ww#.",
		".###.##.###.",
	],
}


static func make_texture(kind: String) -> ImageTexture:
	var rows: Array = PATTERNS.get(kind, PATTERNS["gem"])
	var colours: Dictionary = INK
	if kind.begins_with("exp_"):
		colours = INK.duplicate()
		match kind:
			"exp_large":
				colours.merge({"c": INK.l, "g": INK.p, "o": INK.v}, true)
			"exp_medium":
				colours.merge({"c": INK.t, "g": INK.m, "o": INK.i}, true)
			_:
				colours.merge({"c": INK.a, "g": INK.j, "o": INK.v}, true)
	var image := Image.create(rows[0].length(), rows.size(), false, Image.FORMAT_RGBA8)
	image.fill(Color.TRANSPARENT)
	for y in range(rows.size()):
		for x in range(rows[y].length()):
			var key: String = rows[y][x]
			if key != ".":
				image.set_pixel(x, y, colours[key])
	return ImageTexture.create_from_image(image)
