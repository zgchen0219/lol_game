#!/usr/bin/env python3
"""
Generates crisp transparent RGBA PNG sprite sheets (horizontal 2-frame strips)
for 6 Anima Squad Champions, Tibbers Mech Summon, Primordian Monsters, Loot Beetles,
and 3 distinct Map Floor Tiles into assets/sprites/ using only the Python stdlib.
"""

import os
import struct
import zlib

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "sprites")


def hex_to_rgba(hex_str: str) -> tuple[int, int, int, int]:
    h = hex_str.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), 255)


def write_png_rgba(filepath: str, width: int, height: int, pixels: bytearray) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return (
            struct.pack("!I", len(data))
            + tag
            + data
            + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)
        )

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(pixels[y * stride : (y + 1) * stride])

    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png_bytes = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
        + chunk(b"IEND", b"")
    )
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    with open(filepath, "wb") as f:
        f.write(png_bytes)


def build_strip_png(name: str, frames: list[list[str]], palette: dict[str, str], scale: int = 4) -> None:
    frame_h = len(frames[0])
    frame_w = len(frames[0][0])
    num_frames = len(frames)

    out_w = frame_w * num_frames * scale
    out_h = frame_h * scale
    buf = bytearray(out_w * out_h * 4)
    rgba_map = {k: hex_to_rgba(v) for k, v in palette.items()}

    for f_idx, grid in enumerate(frames):
        for r in range(frame_h):
            row_str = grid[r]
            for c in range(frame_w):
                ch = row_str[c]
                if ch == "." or ch not in rgba_map:
                    continue
                color = rgba_map[ch]
                base_x = (f_idx * frame_w + c) * scale
                base_y = r * scale
                for sy in range(scale):
                    for sx in range(scale):
                        idx = ((base_y + sy) * out_w + (base_x + sx)) * 4
                        buf[idx : idx + 4] = bytes(color)

    write_png_rgba(os.path.join(OUT_DIR, f"{name}.png"), out_w, out_h, buf)


def build_floor_tile(filename: str, bg_hex: str, panel_hex: str, grid_hex: str, dot_hex: str, surface: str) -> None:
    w, h = 128, 128
    buf = bytearray(w * h * 4)
    c_bg = hex_to_rgba(bg_hex)
    c_panel = hex_to_rgba(panel_hex)
    c_grid = hex_to_rgba(grid_hex)
    c_dot = hex_to_rgba(dot_hex)

    for y in range(h):
        for x in range(w):
            col = c_bg
            if (4 <= x < 60 and 4 <= y < 60) or (68 <= x < 124 and 68 <= y < 124):
                col = c_panel
            if x < 2 or y < 2 or x == 64 or y == 64:
                col = c_grid
            if 62 <= x < 66 and 62 <= y < 66:
                col = c_dot
            px, py = x % 64, y % 64
            if surface == "warehouse":
                if px in (6, 57) and py in (6, 57):
                    col = (95, 100, 109, 255)
                if 52 <= py <= 54 and 20 <= px < 41:
                    col = (84, 70, 37, 255) if ((px + py) // 4) % 2 == 0 else (25, 29, 40, 255)
            elif surface == "outskirts":
                if px == 4 and 8 < py < 56:
                    col = (68, 38, 67, 255)
                if py == 59 and 6 < px < 55:
                    col = (30, 58, 70, 255)
            elif (px in (31, 32) and 27 <= py <= 36) or (py in (31, 32) and 27 <= px <= 36):
                col = (33, 70, 72, 255)
            idx = (y * w + x) * 4
            buf[idx : idx + 4] = bytes(col)

    write_png_rgba(os.path.join(OUT_DIR, filename), w, h, buf)


def build_legacy_hopper() -> None:
    def emit(
        name: str, width: int, height: int, palette: dict[str, str],
        silhouette: list[str], poses: tuple[list[str], list[str]], lift: int = 0,
    ) -> None:
        frames = []
        for frame, pose in enumerate(poses):
            rows = [*silhouette, *pose]
            headroom = height - len(rows) - 1 - frame * lift
            assert headroom >= 0 and all(len(row) <= width for row in rows)
            assert all(pixel == "." or pixel in palette for row in rows for pixel in row)
            grid = ["."] * headroom + rows + ["."] * (1 + frame * lift)
            frames.append([row.center(width, ".") for row in grid])
        assert frames[0] != frames[1]
        build_strip_png(name, frames, palette, scale=4)

    emit("abyss_hopper", 16, 14,
         {"O": "#102331", "C": "#236c83", "G": "#35b9b5", "H": "#91f9e1", "Y": "#fbe687"},
         ["OC....CO", "OGYO..OYGO", "OGHGGGGHGO", "OCGGGGGGCO", "OCCGHHGCCO", "OCCGGGGCCO",
          "OGCCHHCCGO", "OCGGCCGGCO"],
         (["OGGO..OGGO", "OCGGO..OGGCO", "OOO......OOO"], ["OCO.GG.OCO", ".OGGOOGGO.", "..OO..OO.."]), 1)


class PixelMonster:
    """Build a pixel-art frame on a 32-unit drawing grid with quantized lighting."""

    def __init__(self, size: int, outline: str, lift: int = 0) -> None:
        self.size = size
        self.lift = lift
        self.outline = hex_to_rgba(outline)
        self.pixels = [[None for _ in range(size)] for _ in range(size)]

    def _paint(self, bounds, inside, color: str, shaded: bool) -> None:
        x0, y0, x1, y1 = bounds
        rgb = hex_to_rgba(color)
        shades = ((-0.38, -0.24, 0.0, 0.16, 0.34) if shaded else (0.0,))
        palette = [
            tuple(round(value + ((255 - value) if shade > 0 else value) * shade) for value in rgb[:3]) + (255,)
            for shade in shades
        ]
        for row in range(self.size):
            y = (row + 0.5) * 32 / self.size + self.lift
            if not y0 <= y <= y1:
                continue
            for col in range(self.size):
                x = (col + 0.5) * 32 / self.size
                if x0 <= x <= x1 and inside(x, y):
                    lambert = 1.0 - 0.40 * (x - x0) / (x1 - x0) - 0.60 * (y - y0) / (y1 - y0)
                    step = min(len(shades) - 1, int(lambert * len(shades)))
                    self.pixels[row][col] = palette[step]

    def round_box(self, x0, y0, x1, y1, radius, color, shaded=True) -> None:
        def inside(x, y):
            cx = min(max(x, x0 + radius), x1 - radius)
            cy = min(max(y, y0 + radius), y1 - radius)
            return (x - cx) ** 2 + (y - cy) ** 2 <= radius ** 2

        self._paint((x0, y0, x1, y1), inside, color, shaded)

    def oval(self, x, y, rx, ry, color, shaded=True) -> None:
        self._paint((x - rx, y - ry, x + rx, y + ry),
                    lambda u, v: ((u - x) / rx) ** 2 + ((v - y) / ry) ** 2 <= 1.0,
                    color, shaded)

    def polygon(self, points, color, shaded=True) -> None:
        xs, ys = zip(*points)

        def inside(x, y):
            odd = False
            for (ax, ay), (bx, by) in zip(points, points[1:] + points[:1]):
                if (ay > y) != (by > y) and x < ax + (bx - ax) * (y - ay) / (by - ay):
                    odd = not odd
            return odd

        self._paint((min(xs), min(ys), max(xs), max(ys)), inside, color, shaded)

    def line(self, points, width, color) -> None:
        radius = width / 2
        for (ax, ay), (bx, by) in zip(points, points[1:]):
            dx, dy = bx - ax, by - ay
            length_squared = dx * dx + dy * dy

            def inside(x, y):
                blend = min(1.0, max(0.0, ((x - ax) * dx + (y - ay) * dy) / length_squared))
                return (x - ax - blend * dx) ** 2 + (y - ay - blend * dy) ** 2 <= radius ** 2

            self._paint((min(ax, bx) - radius, min(ay, by) - radius,
                         max(ax, bx) + radius, max(ay, by) + radius), inside, color, False)

    def eye(self, x, y, width, color, rim="#182437") -> None:
        self.round_box(x - width / 2, y - 1.75, x + width / 2, y + 1.75, 1.0, rim)
        self.round_box(x - width * 0.36, y - 0.8, x + width * 0.36, y + 0.8, 0.6, color, False)
        self.line([(x - width * 0.24, y - 0.45), (x, y - 0.45)], 0.85, "#e6fbff")

    def with_outline(self):
        n = self.size
        result = [row.copy() for row in self.pixels]
        for y in range(n):
            for x in range(n):
                if self.pixels[y][x] is not None:
                    continue
                neighbors = ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))
                if any(0 <= u < n and 0 <= v < n and self.pixels[v][u] is not None for u, v in neighbors):
                    result[y][x] = self.outline
        return result


def harbor_monster(p: PixelMonster, role: str, pose: int) -> None:
    steel, dark, orange, amber, eye = "#56778e", "#32495c", "#e07a2b", "#ffbb6c", "#38d5f8"
    step = 2 * pose
    if role in ("patrol", "mortar", "dozer"):
        for side in (-1, 1):
            for leg in range(3):
                x = 16 + side * (5 + leg)
                y = 19 + leg * 2
                p.line([(x, y), (x + side * 5, y + (leg + pose) % 2), (x + side * 7, y + 5 - (leg + pose) % 2)], 2.5, dark)
                p.oval(x + side * 5, y, 1.45, 1.25, steel)
        p.oval(16, 17, 9, 7, steel if role == "mortar" else orange)
        p.line([(10, 15), (13, 12), (20, 12)], 1.2, amber if role != "mortar" else "#6baace")
        p.eye(16, 19, 8, "#ff5169" if role == "dozer" else eye)
        if role == "patrol":
            for side in (-1, 1):
                x = 16 + side * 10
                p.round_box(x - 2.6, 18 + pose, x + 2.6, 24 + pose, 1.3, steel)
                p.polygon([(x - 2.4, 19), (x - 2, 15 + side * pose), (x, 17),
                           (x + 2, 15 - side * pose), (x + 2.4, 19)], orange)
                p.oval(x, 21.2, 0.9, 0.9, amber)
        elif role == "mortar":
            p.polygon([(13, 16), (13, 11), (11 + step, 6), (17 + step, 4), (21, 13), (20, 17)], dark)
            p.round_box(11 + step, 4, 18 + step, 8, 1.2, eye)
            p.round_box(12 + step, 4.4, 16 + step, 5.9, 0.55, "#e0fbff", False)
            p.oval(19, 13, 2.1, 2.1, steel)
        else:
            p.polygon([(3, 20), (7, 17), (25, 17), (29, 20), (27, 27), (5, 27)], "#d99c36")
            p.line([(5, 24), (8, 25), (24, 25), (27, 23)], 1.15, "#ffe188")
            for x in (8, 12, 16, 20, 24):
                p.line([(x, 23), (x + 2, 20)], 1.15, "#504431")
            p.eye(16, 18, 5, "#ff4359")
    elif role in ("shield", "loader"):
        for side in (-1, 1):
            x = 16 + side * 5
            y = 22 + side * step
            p.round_box(x - 3, y, x + 3, y + 6, 1.4, dark)
            p.line([(x - 2, y + 4), (x + 2, y + 4)], 1.2, steel)
        p.polygon([(8, 9), (24, 9), (27, 17), (22, 24), (10, 24), (5, 17)], steel)
        p.round_box(10, 5, 22, 15, 2.6, orange if role == "loader" else dark)
        p.eye(16, 10, 8, "#ff634d" if role == "loader" else eye)
        if role == "shield":
            p.polygon([(5, 14), (26, 14), (28, 18), (24, 27), (8, 27), (4, 19)], steel)
            p.polygon([(7, 16), (24, 16), (25, 19), (23, 24), (10, 24), (6, 19)], dark)
            for x in (9, 13, 17, 21):
                p.line([(x, 22), (x + 3, 18)], 1.9, "#ecab37")
            for x in (7, 24):
                p.oval(x, 16.5, 0.9, 0.9, "#c4d0cd")
        else:
            p.eye(16, 18, 7, "#ffcf72")
            for side in (-1, 1):
                x = 16 + side * 11
                y = 16 + side * step
                p.round_box(x - 3.2, 10, x + 3.2, 17, 1.4, orange)
                p.line([(x, 14), (x, y + 6)], 3.0, steel)
                p.round_box(x - 3.4, y + 4, x + 3.4, y + 10, 1.2, "#b08a52")
                p.line([(x - 2.3, y + 6), (x + 2.0, y + 6)], 1.4, "#f5ce78")
    elif role == "volatile":
        for side in (-1, 1):
            for leg in range(2):
                y = 21 + leg * 3
                p.line([(16 + side * 4, y), (16 + side * (10 + leg), y - 2), (16 + side * 12, y + 2 + side * pose)], 2.8, steel)
        p.oval(16, 22, 7, 4, dark)
        p.round_box(9, 8, 23, 21, 3.2, "#e44b42")
        for y in (10, 18):
            p.line([(9, y), (23, y)], 1.7, "#854847")
        p.polygon([(16, 11), (20, 17), (12, 17)], "#ffe080", False)
        p.line([(16, 13), (16, 15.7)], 1.2, "#402328")
        p.line([(16, 8), (17 + step, 5), (16 + step, 3)], 1.4, "#ffc96b")
        p.oval(18 + step, 3.6, 1.0, 1.3, "#fff1a3", False)
    elif role == "hopper":
        for side in (-1, 1):
            x = 16 + side * 7
            p.line([(x, 15), (x + side * 4, 21), (x + side * (3 + step), 27 - side * step)], 3.5, steel)
            for y in (19, 21, 23):
                p.line([(x + side * 2, y), (x + side * 5, y + 0.2)], 0.9, "#c5d7de")
        p.round_box(8, 10, 24, 22, 3.2, dark)
        p.polygon([(8, 13), (13, 8), (22, 9), (25, 15), (22, 19), (9, 19)], orange)
        p.eye(16, 15, 11, eye)
        p.oval(9, 20, 2.1, 2.1, steel)
        p.oval(23, 20, 2.1, 2.1, steel)
    elif role == "spitter":
        p.round_box(5, 20, 27, 27, 2.7, dark)
        for x in range(8 + pose, 26, 4):
            p.oval(x, 24, 1.7, 1.7, steel)
        p.polygon([(7, 21), (10, 15), (21, 15), (25, 21), (22, 24), (9, 24)], steel)
        for side in (-1, 1):
            x = 16 + side * 4
            p.line([(x, 19), (x + side * 2, 11), (x + side * 3, 6 + step)], 3.2, orange)
            p.round_box(x + side * 3 - 2, 4 + step, x + side * 3 + 2, 8 + step, 1.0, amber)
        p.eye(16, 19, 8, eye)


def market_monster(p: PixelMonster, role: str, pose: int) -> None:
    silk, purple, gold, pink, cyan = "#2d2248", "#705482", "#efb74d", "#f472b6", "#64dbf3"
    step = 2 * pose
    if role == "hound":
        for x, shift in ((7, step), (12, -step), (20, step), (24, -step)):
            p.line([(x, 18), (x - 1, 23), (x + shift, 26)], 2.7, purple)
        p.polygon([(7, 13), (13, 12), (22, 14), (26, 19), (21, 22), (10, 21), (5, 18)], silk)
        p.line([(8, 14), (15, 14), (23, 18)], 1.1, "#916ca0")
        p.polygon([(6, 16), (3, 13), (5, 7), (8, 10), (11, 7), (12, 13), (10, 18)], purple)
        p.eye(7, 13, 6.6, gold)
        p.polygon([(22, 16), (26, 12), (29, 6 + step), (29, 13 + step), (25, 19)], pink)
    elif role in ("shield", "enforcer"):
        for side in (-1, 1):
            x = 16 + 5 * side
            p.round_box(x - 2.8, 21, x + 2.8, 26 + side * step, 1.5, purple)
        p.polygon([(9, 8), (23, 8), (27, 14), (25, 24), (18, 26), (14, 22), (7, 26), (5, 14)], silk)
        p.polygon([(8, 10), (13, 15), (11, 22), (5, 17)], purple)
        p.polygon([(24, 10), (19, 15), (21, 22), (27, 17)], purple)
        p.line([(8, 9), (13, 16), (12, 22)], 1.5, gold)
        p.line([(24, 9), (19, 16), (20, 22)], 1.45, gold)
        p.round_box(11, 4, 21, 13, 2.0, purple)
        p.eye(16, 8, 8, pink if role == "shield" else cyan)
        if role == "shield":
            p.round_box(7, 14, 25, 26, 2.3, gold)
            p.round_box(8.6, 15.4, 23.4, 24.8, 1.7, silk)
            p.line([(9, 17), (9, 23), (23, 23)], 1.0, pink)
            p.line([(13, 20), (16, 17), (19, 20), (16, 23)], 1.0, cyan)
        else:
            p.polygon([(12, 16), (16, 13), (20, 16), (20, 20), (16, 23), (12, 20)], "#31586e")
            p.eye(16, 18, 6, cyan)
            p.round_box(21, 6 + pose, 29, 11 + pose, 1.45, gold)
            p.line([(22, 7 + pose), (27, 7 + pose)], 1.2, cyan)
    elif role == "lantern":
        p.line([(16, 19), (16 - step, 24), (18 + step, 29)], 1.5, gold)
        p.line([(16 - step, 24), (13 - step, 29)], 1.2, pink)
        p.oval(16, 15, 9.3, 8.1, "#bd4656")
        p.oval(16, 14.8, 5.3, 7.5, "#e47648")
        p.line([(14, 8), (12, 12), (12, 18), (14, 22)], 1.15, gold)
        p.line([(19, 8), (21, 13), (21, 18), (18.8, 22)], 1.1, "#f69c54")
        p.round_box(11, 5, 21, 9, 1.2, gold)
        p.round_box(11.2, 21, 20.8, 24, 1.1, gold)
        p.eye(16, 15, 8, "#ffe388")
    elif role in ("hopper", "stalker"):
        p.polygon([(11, 12), (7 - step, 12), (3, 16 - step), (9, 16), (12, 15)], pink)
        for side in (-1, 1):
            x = 16 + side * 5
            p.line([(x, 18), (x + 3 * side, 22), (x + side * (1 + step), 27)], 3.5, "#315a68" if role == "hopper" else purple)
            if role == "stalker":
                p.polygon([(x, 17), (x + side * 5, 11 + side * step),
                           (x + side * 7, 10 + side * step), (x + side * 6, 15), (x, 22)], pink)
                p.line([(x + side, 18), (x + side * 5, 13 + side * step)], 0.95, "#ffe5fa")
            else:
                p.line([(x - 2, 26 - pose), (x + 3, 26 - pose)], 1.65, cyan)
        p.polygon([(9, 12), (23, 12), (25, 18), (18, 23), (12, 21), (7, 18)], purple if role == "stalker" else "#275565")
        p.round_box(10, 6, 22, 16, 3.1, silk)
        p.eye(16, 11, 9, cyan if role == "stalker" else pink)
    elif role == "speaker":
        for side in (-1, 1):
            x = 16 + 8 * side
            p.round_box(x - 4, 9 + side * pose, x + 4, 21 + side * pose, 1.75, gold)
            p.round_box(x - 2.9, 10 + side * pose, x + 2.9, 20 + side * pose, 1.0, silk)
            p.oval(x, 16 + side * pose, 2.25, 2.45, purple)
        p.oval(16, 15, 7, 8, silk)
        p.oval(16, 15, 5.5, 5.5, pink)
        p.oval(16, 15, 3.4 + pose * 0.45, 3.4 + pose * 0.45, "#5d2b71")
        p.eye(16, 15, 5.3, "#ffc2ea")
        p.line([(11, 25), (16, 26 + pose), (21, 25)], 1.25, cyan)
    elif role == "thief":
        p.line([(12, 20), (8 + step, 24), (6 + step, 28)], 2.7, purple)
        p.line([(17, 21), (17 - step, 25), (20 - step, 27)], 2.7, purple)
        p.polygon([(10, 13), (19, 16), (20, 22), (15, 24), (7, 20)], silk)
        p.oval(21, 14 - pose, 7.8, 8.2, "#ca8627")
        p.oval(20, 12 - pose, 5.9, 6.0, gold)
        p.line([(16, 11 - pose), (19, 8 - pose), (22, 9 - pose)], 1.3, "#fff4b6")
        p.round_box(18, 5 - pose, 23, 8 - pose, 1.1, "#9f5b34")
        p.polygon([(5, 15), (3, 10), (7, 9), (9, 6), (12, 10), (15, 11), (15, 17), (9, 19)], purple)
        p.eye(8.8, 13.5, 6.1, "#b7e967")
        p.line([(21, 15 - pose), (21, 19 - pose)], 1.2, "#fff4b6")
        p.line([(19, 17 - pose), (23, 17 - pose)], 1.2, "#fff4b6")


def lab_monster(p: PixelMonster, role: str, pose: int) -> None:
    dark, blue, white, green, aqua = "#1c354f", "#38748e", "#dcebf3", "#19d691", "#46d7f1"
    step = 2 * pose
    if role == "larva":
        for i in range(5):
            x = 6 + i * 5
            y = 18 + (i + pose) % 2
            p.line([(x, 17), (x - 1, y + 4), (x + step, y + 7)], 2.4, blue)
        p.polygon([(3, 14), (8, 11), (23, 12), (28, 16), (27, 20), (19, 23), (8, 23), (3, 20)], dark)
        p.oval(15, 15, 7.5, 3.9, green)
        p.line([(10, 14), (13, 13), (18, 14)], 1.1, "#b0ffe0")
        for x in (8, 20):
            p.line([(x, 12), (x + 2, 16), (x + 2, 20)], 1.5, white)
        p.eye(24, 17, 5.5, aqua)
    elif role == "shield":
        p.round_box(5, 10, 27, 24, 4, dark)
        for side in (-1, 1):
            x = 16 + 6 * side
            p.round_box(x - 2.9, 22, x + 2.9, 27 + side * pose, 1.35, blue)
        p.round_box(11, 5, 21, 15, 2.8, blue)
        p.eye(16, 9, 8, green)
        p.polygon([(16, 12), (25, 16), (25, 23), (16, 28), (7, 23), (7, 16)], white)
        p.polygon([(16, 14), (23, 17), (23, 22), (16, 26), (9, 22), (9, 17)], blue)
        p.polygon([(16, 16), (21, 19), (16, 24), (11, 19)], aqua)
        p.line([(12, 18), (16, 16), (19, 17)], 1.2, "#e8fbff")
    elif role == "vessel":
        for side in (-1, 1):
            p.line([(16 + side * 8, 19), (16 + side * 10, 22), (16 + side * 7, 26 + side * pose)], 2.5, blue)
        p.round_box(7, 19, 25, 25, 1.9, dark)
        p.oval(16, 14, 8.2, 8.5, "#286d72")
        p.oval(16, 15, 7.1, 6.4, green)
        p.line([(11, 12), (12, 10), (14, 9)], 1.3, white)
        for x, y, size in ((13, 16 + pose, 1.2), (17, 13 - pose, 1.5), (19, 16, 1.0), (16, 19 - pose, 0.85)):
            p.oval(x, y, size, size, "#d7ffed", False)
        p.round_box(12, 5, 20, 8, 0.95, white)
    elif role == "hopper":
        for side in (-1, 1):
            p.line([(16 + side * 5, 17), (16 + side * 9, 23 - side * step), (16 + side * 10, 26)], 3.6, blue)
        p.polygon([(3, 17), (9, 12), (17, 10), (25, 13), (29, 17), (24, 22), (9, 23)], dark)
        p.polygon([(9, 14), (13, 6), (17, 10), (20, 4 + step), (23, 13), (16, 17)], aqua)
        p.line([(14, 8), (15, 12), (20, 7 + step)], 1.15, white)
        p.eye(23, 17, 6.5, green)
    elif role == "spitter":
        p.polygon([(4, 14), (11, 7), (21, 6), (28, 13), (28, 20), (21, 26), (10, 25), (3, 20)], white)
        p.polygon([(7, 15), (12, 10), (20, 9), (25, 14), (25, 19), (20, 23), (12, 22), (7, 19)], dark)
        p.oval(16, 16, 6.0, 5.5, "#564685")
        p.eye(16, 16, 8.0, aqua if pose == 0 else green)
        for side in (-1, 1):
            p.polygon([(16 + side * 10, 16), (16 + side * 13, 13 - pose), (16 + side * 12, 19 + pose)], aqua)
    elif role == "ooze":
        p.polygon([(3, 24), (6, 17), (9, 16), (11, 12), (15, 8), (21, 9), (26, 13), (28, 20),
                   (30, 25), (25, 27), (12, 26), (6, 28)], "#168374")
        p.oval(17, 19, 10, 8, "#39bf83")
        p.line([(9, 17), (13, 12), (17, 11), (22, 13)], 1.45, "#b9ffd8")
        for x, y in ((13 + pose, 19), (21, 17 + pose)):
            p.oval(x, y, 2.6, 2.35, "#d3e66b")
            p.oval(x - 0.3, y - 0.7, 1.1, 0.95, "#fff8a6", False)
        p.line([(6, 25), (11, 24 - pose), (23, 25), (27, 24)], 1.35, "#276f77")
    elif role == "jelly":
        for i in range(4):
            x = 9 + i * 4.4
            drift = (1 if (i + pose) % 2 == 0 else -1) * (1 + pose)
            p.line([(x, 17), (x + drift, 21), (x - drift, 25), (x + drift, 29)], 1.7, green if i % 2 == 0 else aqua)
        p.oval(16, 13, 11.2, 7.2, "#277f91")
        p.oval(16, 12, 9.7, 5.9, "#5bcfca")
        p.line([(8, 12), (11, 9), (17, 8), (22, 10)], 1.25, "#d5fff5")
        p.eye(16, 14, 9, "#84ffe8")
        p.line([(7, 16), (13, 17), (20, 17), (25, 15)], 1.4, "#328396")
    elif role == "matriarch":
        for side in (-1, 1):
            for leg in range(3):
                x = 16 + side * (8 + leg)
                y = 18 + leg * 2.3
                p.line([(x, y), (x + side * 3, y + side * pose), (x + side * 4.5, y + 3.4)], 2.3, "#613c70")
        p.oval(16, 18, 11, 9, "#57365f")
        for x, y in ((11, 10), (17, 7 + pose), (23, 11)):
            p.oval(x, y, 4.5, 4.2, "#502c63")
            p.oval(x, y - 0.45, 3.3, 3.05, "#36a478")
            p.line([(x - 1.5, y - 1), (x + 0.2, y - 2.0)], 1.0, "#c4ffc4")
        p.polygon([(9, 16), (16, 13), (24, 16), (23, 23), (16, 27), (10, 23)], "#75447c")
        for x, y in ((11, 19), (16, 17), (21, 19), (14, 22), (18, 22)):
            p.oval(x, y, 1.55, 1.28, "#ff5775")
            p.oval(x - 0.45, y - 0.32, 0.6, 0.6, "#ffe1e7", False)
        p.line([(12, 23), (15 + pose, 26), (20, 23)], 1.5, "#e476a2")


def build_biome_monsters() -> None:
    sets = (
        (harbor_monster, "#162330", {
            "harbor_swarmling": ("patrol", 28), "harbor_shellback": ("shield", 30),
            "harbor_baneling": ("volatile", 28), "harbor_hopper": ("hopper", 28),
            "harbor_spitter": ("spitter", 28), "cargo_bulldozer": ("dozer", 30),
            "mortar_crab": ("mortar", 30), "gate_loader_mech": ("loader", 34),
        }),
        (market_monster, "#1c152e", {
            "market_swarmling": ("hound", 28), "market_shellback": ("shield", 30),
            "market_baneling": ("lantern", 26), "market_hopper": ("hopper", 28),
            "market_spitter": ("speaker", 28), "neon_stalker": ("stalker", 30),
            "coin_snatcher": ("thief", 28), "syndicate_enforcer": ("enforcer", 34),
        }),
        (lab_monster, "#0f172a", {
            "lab_swarmling": ("larva", 28), "lab_shellback": ("shield", 30),
            "lab_baneling": ("vessel", 28), "lab_hopper": ("hopper", 28),
            "lab_spitter": ("spitter", 30), "split_ooze": ("ooze", 30),
            "bio_tether": ("jelly", 30), "mutant_matriarch": ("matriarch", 34),
        }),
    )
    hovering_roles = {"lantern", "speaker", "jelly", "ooze"}
    scale = 3
    for paint, outline, enemies in sets:
        for name, (role, size) in enemies.items():
            frames = []
            for pose in (0, 1):
                raster = PixelMonster(size, outline, pose if role in hovering_roles else 0)
                paint(raster, role, pose)
                frames.append(raster.with_outline())
            assert frames[0] != frames[1], name
            width = size * scale * len(frames)
            pixels = bytearray()
            transparent = (0, 0, 0, 0)
            for y in range(size):
                row = bytearray()
                for frame in frames:
                    for color in frame[y]:
                        row.extend(bytes(color or transparent) * scale)
                pixels.extend(row * scale)
            write_png_rgba(os.path.join(OUT_DIR, f"{name}.png"), width, size * scale, pixels)


def main() -> None:
    # 1. Jinx
    jinx_pal = {"O": "#151024", "P": "#ff4fd8", "B": "#3bf0ff", "S": "#ffe0cc", "D": "#2c2547", "Y": "#ffe066"}
    jinx_f1 = [
        "....PP....PP....",
        "...POOP..POOP...",
        "...PBBOOOOOBBP..",
        "..POSSSSSSSSOP..",
        "..POSBOSSSBSOP..",
        "..PBSSSSSSSSBP..",
        "..BB.OOOOOO.BB..",
        ".BB..ODPPDO..BB.",
        ".B...ODYYDO...B.",
        ".....ODDDDOOOOO.",
        "....OODDDDOPBBBO",
        "....O.DDDD.OOOOO",
        "......OPPO......",
        ".....OP..PO.....",
        "....OO....OO....",
        "....PP....PP....",
    ]
    jinx_f2 = [
        "....PP....PP....",
        "...POOP..POOP...",
        "...PBBOOOOOBBP..",
        "..POSSSSSSSSOP..",
        "..POSBOSSSBSOP..",
        "..PBSSSSSSSSBP..",
        ".BB..OOOOOO..BB.",
        ".B...ODPPDO...B.",
        ".....ODYYDOOOOO.",
        "....OODDDDOPBBBO",
        "....O.DDDD.OOOOO",
        "......OPPO......",
        "....OOP..POO....",
        "...OO......OO...",
        "...PP......PP...",
        "................",
    ]
    build_strip_png("jinx", [jinx_f1, jinx_f2], jinx_pal)
    build_strip_png("icon", [jinx_f1], jinx_pal, scale=4)

    # 2. Riven
    riven_pal = {"O": "#121824", "W": "#f4f8ff", "P": "#ff6fae", "G": "#38f2af", "S": "#ffe2cf", "D": "#253047", "C": "#a8ffdf"}
    riven_f1 = [
        "...WW....WW.......",
        "...WPW..WPW....GG.",
        "...WWWWWWWW...GCOG",
        "..OWWWWWWWWO..GCOG",
        "..OWSSSSSSWO.GCCOG",
        "..OSSGSSSGSO.GCOG.",
        "...OSSSSSSO.GCCO..",
        "....ODGGDO..GCO...",
        "...OODDDDDOOOO....",
        "...O.DDDDDD.O.....",
        ".....ODGGDO.......",
        "....OOD..DOO......",
        "...OO......OO.....",
        "...GG......GG.....",
        "..................",
    ]
    riven_f2 = [
        "....WW....WW......",
        "....WPW..WPW....GG",
        '...WWWWWWWW...GCOG',
        "..OWWWWWWWWO..GCOG",
        "..OWSSSSSSWO.GCCOG",
        "..OSSGSSSGSO.GCOG.",
        "...OSSSSSSO..GCO..",
        "....ODGGDO..OO....",
        '...OODDDDDOOO.....',
        "...O.DDDDDD.......",
        ".....ODGGDO.......",
        ".....OD..DO.......",
        "....OO....OO......",
        "....GG....GG......",
        "..................",
    ]
    build_strip_png("riven", [riven_f1, riven_f2], riven_pal)

    # 3. Leona
    leona_pal = {"O": "#1b140c", "Y": "#ffc845", "L": "#fff3b0", "R": "#ff6b35", "S": "#ffd9be", "A": "#4a3f55"}
    leona_f1 = [
        "....YYYYYYYY......",
        "...YLLLLLLLLY.....",
        "..YOROOOOOORYO....",
        "..YOSSSSSSSSOY.YYY",
        "...OSROSSRSO..YLLY",
        "...OSSSSSSSSO.YLYY",
        "..OOYYYYYYYYOOYLLY",
        ".OOAYYLLLLYYAOYLLY",
        ".O.AYYYYYYYYAOYLLY",
        "...OAAAAAAAAO..YY.",
        "....OYY..YYO......",
        "...OOY....YOO.....",
        "...YY......YY.....",
        "..................",
    ]
    leona_f2 = [
        "....YYYYYYYY......",
        "...YLLLLLLLLY.....",
        "..YOROOOOOORYO....",
        "..YOSSSSSSSSOY.YYY",
        "...OSROSSRSO..YLLY",
        "...OSSSSSSSSO.YLYY",
        "..OOYYYYYYYYOOYLLY",
        ".OOAYYLLLLYYAOYLLY",
        "...AYYYYYYYYAO.YY.",
        "...OAAAAAAAAO.....",
        "....OOY..YOO......",
        ".....OY..YO.......",
        "....YY....YY......",
        "..................",
    ]
    build_strip_png("leona", [leona_f1, leona_f2], leona_pal)

    # 4. Battle Wolf Yasuo (spiky cyan-white hair, wolf ears, long glowing katana)
    yasuo_pal = {"O": "#0f172a", "W": "#e2e8f0", "C": "#38bdf8", "B": "#1e3a8a", "S": "#fed7aa", "K": "#7dd3fc"}
    yasuo_f1 = [
        "..CC...WW...CC....",
        "..CWW.WWWW.WWC..KK",
        "...WWWWWWWWWW..KK.",
        "..OWWSSSSSSWWO.K..",
        "...OSCOSSCSO..KK..",
        "...OSSSSSSSO.KK...",
        "..OOBBCCCCBBOOK...",
        ".OO.BBBBBBBB.OO...",
        "....OBBWWBBO......",
        "....OBBBBBBO......",
        "...OOB....BOO.....",
        "..OO........OO....",
        "..CC........CC....",
        "..................",
    ]
    yasuo_f2 = [
        "...CC..WW..CC.....",
        "..CWW.WWWW.WWC...K",
        "...WWWWWWWWWW...KK",
        "..OWWSSSSSSWWO.KK.",
        "...OSCOSSCSO..KK..",
        "...OSSSSSSSO.OO...",
        "..OOBBCCCCBBOO....",
        "....BBBBBBBB......",
        "....OBBWWBBO......",
        "....OBBBBBBO......",
        "....OB....BO......",
        "...OO......OO.....",
        "...CC......CC.....",
        "..................",
    ]
    build_strip_png("yasuo", [yasuo_f1, yasuo_f2], yasuo_pal)

    # 5. Primordian / Shark Briar (pale hair, crimson frenzy eyes, twin blood-claws)
    briar_pal = {"O": "#1a0914", "W": "#f8edeb", "R": "#ff2a55", "P": "#d90429", "S": "#ffe5ec", "D": "#3c096c"}
    briar_f1 = [
        "....RRRRRRRR......",
        "...RWWWWWWWWR.....",
        "..OWWSSSSSSWWO....",
        "..OWSRROORRSWO....",
        "RR.OSSSSSSSSO..RR.",
        "RRO.ODRRRRDO..ORR.",
        ".RROODDDDDDDOORR..",
        "..R..ODPPPDO..R...",
        ".....ODDDDDO......",
        "....OOD...DOO.....",
        "...OO.......OO....",
        "...RR.......RR....",
        "..................",
    ]
    briar_f2 = [
        "....RRRRRRRR......",
        "...RWWWWWWWWR.....",
        "..OWWSSSSSSWWO....",
        "..OWSRROORRSWO....",
        ".RROSSSSSSSSO.RR..",
        "..ROODRRRRDO.ORR..",
        "...OODDDDDDDOOR...",
        ".....ODPPPDO......",
        ".....ODDDDDO......",
        ".....OD...DO......",
        "....OO.....OO.....",
        "....RR.....RR.....",
        "..................",
    ]
    build_strip_png("briar", [briar_f1, briar_f2], briar_pal)

    # 6. Battle Bat Xayah (violet feather ears, cape, glowing magenta wing-blades)
    xayah_pal = {"O": "#190b28", "V": "#9d4edd", "M": "#ff4fd8", "C": "#4cc9f0", "S": "#ffe3e0", "D": "#3c096c"}
    xayah_f1 = [
        "..MM........MM....",
        "..MVV..VV..VVM....",
        "...VVVVVVVVVV.....",
        "..OVVSSSSSSVVO....",
        "...OSMOSSMSO..MM..",
        "...OSSSSSSSO.MCCM.",
        "..OODDDDDDDDOMCM..",
        ".VVODDMCCMDDOVV...",
        "VV.ODDDDDDDDO.VV..",
        "V...ODVVVVDO...V..",
        "....OOD..DOO......",
        "...OO......OO.....",
        "...MM......MM.....",
        "..................",
    ]
    xayah_f2 = [
        "...MM......MM.....",
        "..MVV..VV..VVM....",
        "...VVVVVVVVVV.....",
        "..OVVSSSSSSVVO....",
        "...OSMOSSMSO...MM.",
        "...OSSSSSSSO..MCCM",
        "..OODDDDDDDDO.MCM.",
        "VV.ODDMCCMDDO.VV..",
        "V..ODDDDDDDDO..V..",
        "....ODVVVVDO......",
        ".....OD..DO.......",
        "....OO....OO......",
        "....MM....MM......",
        "..................",
    ]
    build_strip_png("xayah", [xayah_f1, xayah_f2], xayah_pal)

    # 7. T.I.B.B.E.R.S. Mecha Bear Summon
    tib_pal = {"O": "#1a100c", "R": "#ff5400", "Y": "#ffbd00", "A": "#393e46", "C": "#00f5d4"}
    tib_f1 = [
        "..OOO......OOO..",
        ".OYYYOOOOOOYYYO.",
        ".OYAAAAAAAAAAYO.",
        "OOAACCOOOOCCAAOO",
        "OAAACCOOOOCCAAAO",
        "OOAAAARRRRAAAAOO",
        "OOYYAAAAAAAACYYO",
        "OOYYAARRRRAAYYOO",
        ".OOAAAAAAAAAAOO.",
        "..OOAA....AAOO..",
        "..OORR....RROO..",
        "................",
    ]
    tib_f2 = [
        "..OOO......OOO..",
        ".OYYYOOOOOOYYYO.",
        ".OYAAAAAAAAAAYO.",
        "OOAACCOOOOCCAAOO",
        "OAAACCOOOOCCAAAO",
        "OOAAAARRRRAAAAOO",
        ".OYYAAAAAAAACYO.",
        "OOYYAARRRRAAYYOO",
        "..OAAAAAAAAAAO..",
        "...OAA....AAO...",
        "...ORR....RRO...",
        "................",
    ]
    build_strip_png("tibbers", [tib_f1, tib_f2], tib_pal, scale=4)

    # 8. Monsters + Golden Loot Beetle
    swarm_pal = {"O": "#140b29", "V": "#7b2cbf", "M": "#c77dff", "E": "#ff2a85", "C": "#48cae4"}
    swarm_f1 = [
        "....OOOOOO....",
        "..OOVMMMMVOO..",
        ".OVMMCCCCMMVO.",
        ".OVVEOOOEVVVO.",
        "OOVVVVVVVVVVOO",
        "O.OVVOOOOOVVO.",
        "..OO.O..O.OO..",
        ".O...O..O...O.",
    ]
    swarm_f2 = [
        "..............",
        "....OOOOOO....",
        "..OOVMMMMVOO..",
        ".OVMMCCCCMMVO.",
        ".OVVEOOOEVVVO.",
        "OOVVVVVVVVVVOO",
        ".OO.VO..OV.OO.",
        "O...O....O...O",
    ]
    build_strip_png("swarmling", [swarm_f1, swarm_f2], swarm_pal)

    loot_pal = {"O": "#2b1c06", "V": "#ff9f1c", "M": "#ffe066", "E": "#ffffff", "C": "#38f2af"}
    build_strip_png("loot_beetle", [swarm_f1, swarm_f2], loot_pal)

    bane_pal = {"O": "#081c15", "V": "#2d6a4f", "M": "#80ff72", "E": "#d8f3dc", "C": "#b7efc5"}
    bane_f1 = [
        "....OOOOOO....",
        "..OOMMMMMMOO..",
        ".OMMCCCCCCMMO.",
        "OMMCCCMMCCCMMO",
        "OMMMMMMMMMMMMO",
        ".OOVVMMMMVVOO.",
        "..OO.O..O.OO..",
        "..............",
    ]
    bane_f2 = [
        "...OOOOOOOO...",
        ".OOMMMMMMMMOO.",
        "OMMCCCCCCCCMMO",
        "OMCCCCCCCCCCMO",
        "OMMMMMMMMMMMMO",
        ".OOVVMMMMVVOO.",
        "...O.O..O.O...",
        "..............",
    ]
    build_strip_png("baneling", [bane_f1, bane_f2], bane_pal)

    shell_pal = {"O": "#101828", "T": "#2ec4b6", "B": "#3a0ca3", "P": "#7209b7", "E": "#ffbe0b"}
    shell_f1 = [
        "....TTTTTTTT....",
        "..TTPPPPPPPPTT..",
        ".TPPPBBBBBBPPPT.",
        "TPPBBOOOOOOBBPPT",
        "OPBBEOOOOOOEBBPO",
        "OPBBBBBBBBBBBBPO",
        "OOPPBBBBBBBBPPOO",
        "TT.OO..OO..OO.TT",
        "T..O...OO...O..T",
    ]
    shell_f2 = [
        "....TTTTTTTT....",
        "..TTPPPPPPPPTT..",
        ".TPPPBBBBBBPPPT.",
        "TPPBBOOOOOOBBPPT",
        "OPBBEOOOOOOEBBPO",
        "OPBBBBBBBBBBBBPO",
        ".OPPBBBBBBBBPPO.",
        ".TTOO..OO..OOTT.",
        "..O....OO....O..",
    ]
    build_strip_png("shellback", [shell_f1, shell_f2], shell_pal)

    spit_pal = {"O": "#1a0b1e", "R": "#ff2a6d", "P": "#9d4edd", "Y": "#ffee55", "C": "#05d9e8"}
    spit_f1 = [
        "......YY......",
        ".....YOO......",
        "...OOPPPPOO...",
        "..OPPRRRRPPPO.",
        ".OPPRYOOYRPPO.",
        ".OPPRROORRPPO.",
        "..OPPRCCRPPO..",
        "...OOPPPPOO...",
        "..OO.O..O.OO..",
        ".CC..CC..CC...",
    ]
    spit_f2 = [
        ".....YY.......",
        "....YOO.......",
        "...OOPPPPOO...",
        "..OPPRRRRPPPO.",
        ".OPPRYOOYRPPO.",
        ".OPPRROORRPPO.",
        "..OPPRRRRPPO..",
        "...OOPPPPOO...",
        "...O.O..O.O...",
        "..CC..CC..CC..",
    ]
    build_strip_png("spitter", [spit_f1, spit_f2], spit_pal)

    elite_pal = {"O": "#160924", "Y": "#ffd166", "P": "#7209b7", "M": "#b5179e", "R": "#ff2a55", "C": "#4cc9f0"}
    elite_f1 = [
        "..YY..........YY..",
        "..YOO..YYYY..OOY..",
        "...OOPPMMMMPPOO...",
        "..OPPMMCCCCMMPO...",
        ".OPPMMRROORRMMPPO.",
        "RYPPMMMMMMMMMMPPYR",
        "ROOPPPPPPPPPPPPOOR",
        "R.OPPMMYYYYMMPPO.R",
        "..OPPPPPPPPPPPPO..",
        "...OOPP....PPOO...",
        "..OOYY......YYOO..",
        "..YYY........YYY..",
    ]
    elite_f2 = [
        "...YY........YY...",
        "..YOO..YYYY..OOY..",
        "...OOPPMMMMPPOO...",
        "..OPPMMCCCCMMPO...",
        ".OPPMMRROORRMMPPO.",
        "RYPPMMMMMMMMMMPPYR",
        ".OOPPPPPPPPPPPPOO.",
        "R.OPPMMYYYYMMPPO.R",
        "..OPPPPPPPPPPPPO..",
        "....OPP....PPO....",
        "...OOYY....YYOO...",
        "...YYY......YYY...",
    ]
    build_strip_png("elite_bruiser", [elite_f1, elite_f2], elite_pal)

    boss_p1_pal = {"O": "#12061c", "V": "#5a189a", "M": "#9d4edd", "R": "#ff2a55", "C": "#00f5d4", "Y": "#ffd166"}
    boss_p2_pal = {"O": "#1f0312", "V": "#9b0032", "M": "#ff2a55", "R": "#ffee55", "C": "#ff7b00", "Y": "#ffffff"}
    boss_f1 = [
        "RR....YY......YY....RR",
        "RVO...YOO....OOY...OVR",
        "RVVO..OVMMMMMMVO..OVVR",
        "RVVVOOVMMCCCCMMVOOVVVR",
        ".RVVVOMMRROORRMVOVVVR.",
        ".ORVVVMMMMMMMMMMVVVRO.",
        "..OOVVVVVYYYYVVVVVOO..",
        "....OVVVVYYYYVVVVO..CC",
        "...OOVVVVVVVVVVVVOOCCC",
        "...O.VVVVOOOOOVVV.OCC.",
        ".....OVVO....OVVO.CC..",
        "....OOVO......OVOO....",
        "...RRRR........RRRR...",
    ]
    boss_f2 = [
        ".RR...YY......YY...RR.",
        "RVO...YOO....OOY...OVR",
        "RVVO..OVMMMMMMVO..OVVR",
        "RVVVOOVMMCCCCMMVOOVVVR",
        "RVVVVOMMRROORRMVOVVVVR",
        ".ORVVVMMMMMMMMMMVVVRO.",
        "..OOVVVVVYYYYVVVVVOOCC",
        "....OVVVVYYYYVVVVO.CCC",
        '...OOVVVVVVVVVVVVOCC..',
        ".....VVVVOOOOOVVV.C...",
        "....OOVVO....OVVOO....",
        "...OOVO........OVOO...",
        "...RRRR........RRRR...",
    ]
    build_strip_png("boss_sovereign", [boss_f1, boss_f2], boss_p1_pal, scale=5)
    build_strip_png("boss_p2", [boss_f1, boss_f2], boss_p2_pal, scale=5)

    build_legacy_hopper()
    build_biome_monsters()

    # 3 Distinct Map Tiles
    build_floor_tile("floor_tile.png", "#12182b", "#161f38", "#24335c", "#407585", "warehouse")
    build_floor_tile("floor_outskirts.png", "#1a1426", "#231b33", "#3d2c5e", "#784568", "outskirts")
    build_floor_tile("floor_lab.png", "#0c1b24", "#112530", "#1e4456", "#307561", "lab")
    print("Generated all upgraded sprites & map tiles in:", OUT_DIR)


if __name__ == "__main__":
    main()
