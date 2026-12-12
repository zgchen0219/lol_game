#!/usr/bin/env python3
"""
Generates cohesive, high-aesthetic 16-bit / HD-2D pixel-art ground tilesets,
architectural obstacle facades, vista textures, and interactive POI textures
into assets/sprites/maps/ using only the Python standard library.
"""

import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "sprites", "maps")


def hex_rgba(h: str, a: int = 255) -> tuple[int, int, int, int]:
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def lerp_c(c1: tuple[int, int, int, int], c2: tuple[int, int, int, int], t: float) -> tuple[int, int, int, int]:
    t = max(0.0, min(1.0, t))
    return (
        int(c1[0] + (c2[0] - c1[0]) * t),
        int(c1[1] + (c2[1] - c1[1]) * t),
        int(c1[2] + (c2[2] - c1[2]) * t),
        int(c1[3] + (c2[3] - c1[3]) * t),
    )


def h2(x: int, y: int, seed: int = 0) -> float:
    n = (x * 374761393 + y * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFFFF) / float(0x1000000)


class PixelCanvas:
    def __init__(self, w: int, h: int, fill: str = "#000000", alpha: int = 255):
        self.w = w
        self.h = h
        c = hex_rgba(fill, alpha)
        self.buf = bytearray(c * (w * h))

    def px(self, x: int, y: int, col: tuple[int, int, int, int]) -> None:
        if 0 <= x < self.w and 0 <= y < self.h:
            i = (y * self.w + x) * 4
            self.buf[i : i + 4] = bytes(col)

    def rect(self, x: int, y: int, rw: int, rh: int, col: tuple[int, int, int, int]) -> None:
        for yy in range(max(0, y), min(self.h, y + rh)):
            for xx in range(max(0, x), min(self.w, x + rw)):
                i = (yy * self.w + xx) * 4
                self.buf[i : i + 4] = bytes(col)

    def border(self, x: int, y: int, rw: int, rh: int, col: tuple[int, int, int, int], t: int = 1) -> None:
        self.rect(x, y, rw, t, col)
        self.rect(x, y + rh - t, rw, t, col)
        self.rect(x, y, t, rh, col)
        self.rect(x + rw - t, y, t, rh, col)

    def bevel_panel(
        self, x: int, y: int, rw: int, rh: int,
        base: tuple[int, int, int, int], hi: tuple[int, int, int, int],
        lo: tuple[int, int, int, int], seam: tuple[int, int, int, int],
    ) -> None:
        self.rect(x, y, rw, rh, base)
        self.rect(x + 1, y + 1, rw - 2, 1, hi)
        self.rect(x + 1, y + 1, 1, rh - 2, hi)
        self.rect(x + 1, y + rh - 2, rw - 2, 1, lo)
        self.rect(x + rw - 2, y + 1, 1, rh - 2, lo)
        self.border(x, y, rw, rh, seam, 1)

    def save(self, filename: str, scale: int = 2) -> None:
        out_w, out_h = self.w * scale, self.h * scale
        out = bytearray(out_w * out_h * 4)
        for y in range(self.h):
            for x in range(self.w):
                src = (y * self.w + x) * 4
                c = self.buf[src : src + 4]
                for sy in range(scale):
                    row_off = (y * scale + sy) * out_w
                    for sx in range(scale):
                        dst = (row_off + x * scale + sx) * 4
                        out[dst : dst + 4] = c
        write_png(os.path.join(OUT_DIR, filename), out_w, out_h, out)


def write_png(filepath: str, width: int, height: int, pixels: bytearray) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack("!I", len(data)) + tag + data + struct.pack("!I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    raw = bytearray()
    stride = width * 4
    for y in range(height):
        raw.append(0)
        raw.extend(pixels[y * stride : (y + 1) * stride])
    ihdr = struct.pack("!IIBBBBB", width, height, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(filepath), exist_ok=True)
    with open(filepath, "wb") as f:
        f.write(png)


# =============================================================================
# 1. MAP 1: SUNSET HARBOR (Warm 16-bit Golden-Hour Concrete & Dockyard)
# =============================================================================
def gen_harbor_tiles() -> None:
    # Main warm sun-baked harbor concrete slabs (seamless, zero repeating drain stamp!)
    c = PixelCanvas(128, 128, "#585761")
    seam = hex_rgba("#383842")
    hi = hex_rgba("#7c777e")
    lo = hex_rgba("#464650")
    rivet = hex_rgba("#999094")
    rust = hex_rgba("#8c5e42")

    slab_tones = ["#5f5d66", "#585761", "#656169", "#54545e"]
    for gy in range(4):
        for gx in range(4):
            tone = hex_rgba(slab_tones[(gx * 3 + gy * 5) % len(slab_tones)])
            x0, y0 = gx * 32, gy * 32
            c.bevel_panel(x0, y0, 32, 32, tone, hi, lo, seam)
            for py in range(y0 + 2, y0 + 30):
                for px in range(x0 + 2, x0 + 30):
                    r = h2(px, py, 11)
                    if r > 0.945:
                        c.px(px, py, hi)
                    elif r < 0.055:
                        c.px(px, py, lo)
                    elif r < 0.068 and (gx + gy) % 2 == 0:
                        c.px(px, py, rust)
            for bx, by in [(x0 + 3, y0 + 3), (x0 + 28, y0 + 3), (x0 + 3, y0 + 28), (x0 + 28, y0 + 28)]:
                c.px(bx, by, seam)
                c.px(bx + 1, by, rivet)
            if (gx == 1 and gy == 2) or (gx == 3 and gy == 0):
                for k in range(7):
                    c.px(x0 + 10 + k, y0 + 12 + (k // 2), lo)
                    c.px(x0 + 10 + k, y0 + 13 + (k // 2), seam)

    c.save("tile_harbor_main.png", 2)

    # North Wing Tier II: Naval riveted steel dock plates
    cn = PixelCanvas(128, 128, "#3e5063")
    n_seam = hex_rgba("#273545")
    n_hi = hex_rgba("#5d758c")
    n_lo = hex_rgba("#314152")
    amber = hex_rgba("#d9983b")
    for gy in range(4):
        for gx in range(4):
            x0, y0 = gx * 32, gy * 32
            base = hex_rgba("#42566b" if (gx + gy) % 2 == 0 else "#3c4f63")
            c_hi = n_hi
            cn.bevel_panel(x0, y0, 32, 32, base, c_hi, n_lo, n_seam)
            # Subtle diamond tread pixel bumps
            for ty in range(y0 + 5, y0 + 28, 6):
                for tx in range(x0 + 5, x0 + 28, 6):
                    cn.px(tx, ty, c_hi)
                    cn.px(tx + 1, ty + 1, n_lo)
            if gy == 3:
                # Subtle amber safety trim dots along lower edge
                for tx in range(x0 + 2, x0 + 30, 6):
                    cn.rect(tx, y0 + 27, 3, 2, amber)
    cn.save("tile_harbor_north.png", 2)

    # East Sanctum Tier III: Coastal helipad & timber-trimmed tactical deck
    ce = PixelCanvas(128, 128, "#4b5566")
    e_hi = hex_rgba("#6a768a")
    e_lo = hex_rgba("#3a4352")
    e_seam = hex_rgba("#2a313d")
    cyan = hex_rgba("#4ec2d6")
    for gy in range(2):
        for gx in range(2):
            x0, y0 = gx * 64, gy * 64
            ce.bevel_panel(x0, y0, 64, 64, hex_rgba("#4f5a6b"), e_hi, e_lo, e_seam)
            for py in range(y0 + 3, y0 + 61):
                for px in range(x0 + 3, x0 + 61):
                    r = h2(px, py, 33)
                    if r > 0.95:
                        ce.px(px, py, e_hi)
                    elif r < 0.05:
                        ce.px(px, py, e_lo)
            # Recessed cyan tactical anchor corners
            ce.rect(x0 + 4, y0 + 4, 6, 2, cyan)
            ce.rect(x0 + 4, y0 + 4, 2, 6, cyan)
            ce.rect(x0 + 54, y0 + 58, 6, 2, cyan)
            ce.rect(x0 + 58, y0 + 54, 2, 6, cyan)
    ce.save("tile_harbor_east.png", 2)

    # Pixel ocean water tile for harbor vista
    cw = PixelCanvas(64, 64, "#1e3a54")
    w_mid = hex_rgba("#244663")
    w_foam = hex_rgba("#4e84a8")
    w_gold = hex_rgba("#d9a76a")
    for y in range(64):
        for x in range(64):
            v = math.sin(x * 0.25 + y * 0.12) + math.cos(y * 0.32 - x * 0.08)
            if v > 1.2:
                cw.px(x, y, w_foam)
            elif v > 0.3:
                cw.px(x, y, w_mid)
            if (x % 16 in (4, 5, 6)) and (y % 16 == (x // 16 * 5) % 16):
                cw.px(x, y, w_gold if (x + y) % 3 == 0 else w_foam)
    cw.save("water_harbor.png", 2)


# =============================================================================
# 2. MAP 2: RAIN-LIT NIGHT MARKET (HD-2D Indigo Cobblestone & Lantern Glow)
# =============================================================================
def gen_market_tiles() -> None:
    c = PixelCanvas(128, 128, "#2a2e45")
    mortar = hex_rgba("#24283d")
    hi = hex_rgba("#596085")
    lo = hex_rgba("#303552")
    bricks = ["#3e4363", "#43496b", "#393e5c", "#484e73", "#3d4160"]
    puddle_a = hex_rgba("#34446b")
    neon_pink = hex_rgba("#d95b9a")
    neon_cyan = hex_rgba("#4cc8e6")

    # Staggered hand-pixelled cobblestone bricks (16x8 each)
    bh, bw = 8, 16
    for row in range(128 // bh):
        offset = (row % 2) * 8
        for col in range(-1, 128 // bw + 1):
            x0 = col * bw + offset
            y0 = row * bh
            bcol = hex_rgba(bricks[(row * 7 + col * 11) % len(bricks)])
            for py in range(y0, y0 + bh):
                for px in range(x0, x0 + bw):
                    wx, wy = px % 128, py % 128
                    lx, ly = px - x0, py - y0
                    if lx == 0 or ly == 0:
                        c.px(wx, wy, mortar)
                    elif ly == 1 and lx < bw - 1:
                        c.px(wx, wy, hi)
                    elif ly == bh - 1 or lx == bw - 1:
                        c.px(wx, wy, lo)
                    else:
                        r = h2(wx, wy, 71)
                        if r > 0.94:
                            c.px(wx, wy, hi)
                        elif r < 0.06:
                            c.px(wx, wy, lo)
                        else:
                            c.px(wx, wy, bcol)

    # Seamless staggered indigo cobblestone (puddles are placed sparsely in shader — zero stamp grid!)
    c.save("tile_market_main.png", 2)

    # North Wing Tier II: Gilded Black-Market Courtyard Tiles
    cn = PixelCanvas(128, 128, "#332c47")
    g_seam = hex_rgba("#221c33")
    g_gold = hex_rgba("#c99846")
    g_hi = hex_rgba("#524770")
    g_lo = hex_rgba("#2b243d")
    for gy in range(4):
        for gx in range(4):
            x0, y0 = gx * 32, gy * 32
            base = hex_rgba("#3c3454" if (gx + gy) % 2 == 0 else "#362e4c")
            cn.bevel_panel(x0, y0, 32, 32, base, g_hi, g_lo, g_seam)
            # Ornamental gold pixel corner filigree
            cn.rect(x0 + 3, y0 + 3, 4, 1, g_gold)
            cn.rect(x0 + 3, y0 + 3, 1, 4, g_gold)
            cn.rect(x0 + 25, y0 + 28, 4, 1, g_gold)
            cn.rect(x0 + 28, y0 + 25, 1, 4, g_gold)
            if (gx + gy) % 2 == 0:
                cn.border(x0 + 11, y0 + 11, 10, 10, g_gold, 1)
    cn.save("tile_market_north.png", 2)

    # East Sanctum Tier III: Royal Violet Neon Mosaic Floor
    ce = PixelCanvas(128, 128, "#3d2f54")
    v_seam = hex_rgba("#261c38")
    v_hi = hex_rgba("#624d85")
    v_lo = hex_rgba("#322645")
    v_rune = hex_rgba("#c084fc")
    for gy in range(4):
        for gx in range(4):
            x0, y0 = gx * 32, gy * 32
            ce.bevel_panel(x0, y0, 32, 32, hex_rgba("#44355e"), v_hi, v_lo, v_seam)
            if (gx + gy) % 2 == 1:
                # Diamond pixel inlay
                for k in range(7):
                    ce.px(x0 + 16 - k, y0 + 9 + k, v_rune)
                    ce.px(x0 + 16 + k, y0 + 9 + k, v_rune)
                    ce.px(x0 + 16 - k, y0 + 23 - k, v_rune)
                    ce.px(x0 + 16 + k, y0 + 23 - k, v_rune)
    ce.save("tile_market_east.png", 2)


# =============================================================================
# 3. MAP 3: TITANIUM BIO-LAB (Soothing Mid-Slate Mint Sci-Fi Pixel Deck)
# =============================================================================
def gen_lab_tiles() -> None:
    c = PixelCanvas(128, 128, "#455c6e")
    seam = hex_rgba("#2c3e4d")
    hi = hex_rgba("#648196")
    lo = hex_rgba("#384c5c")
    mint = hex_rgba("#34d399")
    mint_dim = hex_rgba("#23786a")
    bolt = hex_rgba("#87a5ba")

    for gy in range(4):
        for gx in range(4):
            x0, y0 = gx * 32, gy * 32
            base = hex_rgba("#4b6478" if (gx + gy) % 2 == 0 else "#455d70")
            c.bevel_panel(x0, y0, 32, 32, base, hi, lo, seam)
            # Corner bolts
            for bx, by in [(x0 + 3, y0 + 3), (x0 + 28, y0 + 3), (x0 + 3, y0 + 28), (x0 + 28, y0 + 28)]:
                c.px(bx, by, bolt)
            # Clean recessed technical sub-seam
            c.rect(x0 + 6, y0 + 15, 20, 1, lo)
            c.rect(x0 + 6, y0 + 16, 20, 1, hi)
            # Subtle pixel grain
            for py in range(y0 + 2, y0 + 30):
                for px in range(x0 + 2, x0 + 30):
                    if h2(px, py, 97) > 0.965:
                        c.px(px, py, hi)

    # Clean seamless slate-teal deck panels (sparse muted vents added organically in shader!)
    c.save("tile_lab_main.png", 2)

    # North Wing Tier II: Bio-Cultivation Mint-Glass Floor
    cn = PixelCanvas(128, 128, "#3a5c63")
    n_seam = hex_rgba("#233c42")
    n_hi = hex_rgba("#5b878f")
    n_lo = hex_rgba("#2e4b52")
    pipe = hex_rgba("#4ade80")
    for gy in range(4):
        for gx in range(4):
            x0, y0 = gx * 32, gy * 32
            cn.bevel_panel(x0, y0, 32, 32, hex_rgba("#3e646b"), n_hi, n_lo, n_seam)
            if gx % 2 == 0:
                cn.rect(x0 + 13, y0 + 2, 6, 28, n_seam)
                cn.rect(x0 + 14, y0 + 2, 4, 28, pipe)
                for bar in range(4, 28, 5):
                    cn.rect(x0 + 13, y0 + bar, 6, 1, n_hi)
    cn.save("tile_lab_north.png", 2)

    # East Sanctum Tier III: Deep Containment Vault Deck
    ce = PixelCanvas(128, 128, "#2e4152")
    e_seam = hex_rgba("#1c2a36")
    e_hi = hex_rgba("#4b667d")
    e_lo = hex_rgba("#243442")
    glow_c = hex_rgba("#38bdf8")
    for gy in range(4):
        for gx in range(4):
            x0, y0 = gx * 32, gy * 32
            ce.bevel_panel(x0, y0, 32, 32, hex_rgba("#33485c"), e_hi, e_lo, e_seam)
            if (gx + gy) % 2 == 0:
                ce.rect(x0 + 8, y0 + 15, 16, 2, glow_c)
                ce.rect(x0 + 15, y0 + 8, 2, 16, glow_c)
    ce.save("tile_lab_east.png", 2)


# =============================================================================
# 4. PIXEL-ART ARCHITECTURAL & PROP TEXTURES (Zero Flat Untextured Boxes!)
# =============================================================================
def gen_building_textures() -> None:
    # A. Harbor Shipping Containers (3 vibrant pixel-art colors: Teal, Amber, Rust-Red)
    variants = [
        ("obs_container_teal.png", "#2b6f82", "#4094ab", "#1d4c59", "#14343d", "#e8f4f8"),
        ("obs_container_amber.png", "#b8762c", "#db9948", "#87531c", "#54320f", "#fff3d6"),
        ("obs_container_red.png", "#a33c44", "#cc5861", "#75272e", "#4a161b", "#ffe4e6"),
    ]
    for fname, base_h, hi_h, lo_h, dark_h, stencil_h in variants:
        c = PixelCanvas(64, 32, base_h)
        base, hi, lo, dark, st = hex_rgba(base_h), hex_rgba(hi_h), hex_rgba(lo_h), hex_rgba(dark_h), hex_rgba(stencil_h)
        # Corrugated vertical steel ribs
        for x in range(4, 60, 4):
            c.rect(x, 3, 1, 26, hi)
            c.rect(x + 1, 3, 1, 26, base)
            c.rect(x + 2, 3, 2, 26, lo)
        # Heavy top/bottom rails & corner steel posts
        c.rect(0, 0, 64, 3, hi)
        c.rect(0, 29, 64, 3, lo)
        c.rect(0, 0, 4, 32, lo)
        c.rect(60, 0, 4, 32, lo)
        c.border(0, 0, 64, 32, dark, 1)
        # Corner locking castings
        for cx, cy in [(1, 1), (59, 1), (1, 27), (59, 27)]:
            c.rect(cx, cy, 4, 4, dark)
            c.rect(cx + 1, cy + 1, 2, 2, hi)
        # Crisp pixel stencil cargo badge
        c.rect(8, 8, 14, 7, dark)
        c.rect(9, 9, 12, 5, st)
        c.rect(11, 11, 8, 1, dark)
        # Subtle hazard stripe along lower rail
        for hx in range(6, 56, 6):
            c.rect(hx, 26, 3, 2, st)
        c.save(fname, 2)

    # B. Night Market Pixel Shopfront (Warm glowing windows + striped awning + neon sign!)
    shop_themes = [
        ("obs_shop_a.png", "#3b3a59", "#55537a", "#26253b", "#e85d75", "#ffcf6e", "#4ee2ff"),
        ("obs_shop_b.png", "#314259", "#475f7d", "#202b3b", "#38b2ac", "#ffd166", "#ff66b2"),
    ]
    for fname, wall_h, whi_h, wdark_h, awn_h, win_h, neon_h in shop_themes:
        c = PixelCanvas(64, 48, wall_h)
        wall, whi, wdark = hex_rgba(wall_h), hex_rgba(whi_h), hex_rgba(wdark_h)
        awn, win, neon = hex_rgba(awn_h), hex_rgba(win_h), hex_rgba(neon_h)
        win_hi = hex_rgba("#fff6cc")
        # Pixel masonry brick facade
        for y in range(0, 48, 6):
            c.rect(0, y, 64, 1, wdark)
            off = (y // 6 % 2) * 8
            for x in range(off, 64, 16):
                c.rect(x, y, 1, 6, wdark)
        # Roof parapet cornice
        c.rect(0, 0, 64, 4, whi)
        c.rect(0, 4, 64, 2, wdark)
        # Upper neon signboard
        c.rect(10, 7, 44, 10, wdark)
        c.border(10, 7, 44, 10, neon, 1)
        for bx in range(14, 50, 6):
            c.rect(bx, 10, 4, 4, neon)
        # Striped shop canopy awning
        for x in range(2, 62, 4):
            col = awn if ((x // 4) % 2 == 0) else hex_rgba("#f5efe6")
            c.rect(x, 19, 4, 7, col)
        c.rect(2, 26, 60, 2, wdark)
        # Warm glowing shop windows + wooden door
        for wx in [6, 38]:
            c.rect(wx, 30, 18, 14, wdark)
            c.rect(wx + 1, 31, 16, 12, win)
            c.rect(wx + 2, 32, 6, 4, win_hi)
            c.rect(wx + 8, 31, 2, 12, wdark)
        # Central door
        c.rect(27, 30, 8, 18, wdark)
        c.rect(28, 31, 6, 16, hex_rgba("#6e4b3a"))
        c.px(32, 39, win)
        c.border(0, 0, 64, 48, wdark, 1)
        c.save(fname, 2)

    # C. Night Market Pixel Neon Billboard
    bb = PixelCanvas(48, 32, "#1c2036")
    bb.border(0, 0, 48, 32, hex_rgba("#525c85"), 2)
    bb.border(3, 3, 42, 26, hex_rgba("#ff5ca8"), 1)
    # Pixel holographic wave / cyber emblem
    for x in range(7, 41):
        y = int(16 + math.sin(x * 0.35) * 6.0)
        bb.rect(x, y, 2, 2, hex_rgba("#4deeea"))
        bb.px(x, y - 3, hex_rgba("#ff8ad4"))
    bb.rect(8, 6, 12, 3, hex_rgba("#ffd166"))
    bb.rect(28, 23, 12, 3, hex_rgba("#38f2af"))
    bb.save("obs_billboard.png", 2)

    # D. Bio-Lab Cryo Specimen Tank Facade (Glass chamber + emerald bubbles + steel rings)
    cv = PixelCanvas(48, 48, "#3c5063")
    dark, steel, hi = hex_rgba("#1e2d3b"), hex_rgba("#5a738a"), hex_rgba("#8ca7bf")
    glass_bg, fluid, fluid_hi = hex_rgba("#134047"), hex_rgba("#22c58b"), hex_rgba("#7bf5c8")
    # Heavy top & bottom metal caps
    cv.rect(0, 0, 48, 9, steel)
    cv.rect(0, 1, 48, 2, hi)
    cv.rect(0, 39, 48, 9, steel)
    cv.rect(0, 40, 48, 2, hi)
    # Glass containment chamber
    cv.rect(4, 9, 40, 30, dark)
    cv.rect(6, 11, 36, 26, glass_bg)
    cv.rect(7, 15, 34, 21, fluid)
    # Specular glass reflection streak
    cv.rect(10, 11, 3, 26, fluid_hi)
    cv.rect(15, 11, 1, 26, fluid_hi)
    # Cute pixel bubbles inside fluid
    for bx, by, br in [(22, 20, 3), (30, 27, 2), (26, 31, 2), (33, 18, 3)]:
        cv.rect(bx, by, br, br, fluid_hi)
    # Side steel struts + control LEDs
    cv.rect(0, 9, 4, 30, steel)
    cv.rect(44, 9, 4, 30, steel)
    cv.rect(18, 3, 12, 3, hex_rgba("#38bdf8"))
    cv.rect(18, 42, 4, 3, hex_rgba("#34d399"))
    cv.rect(26, 42, 4, 3, hex_rgba("#fbbf24"))
    cv.border(0, 0, 48, 48, dark, 1)
    cv.save("obs_lab_cryo.png", 2)

    # E. Bio-Lab Server Bulkhead Wall
    lb = PixelCanvas(64, 32, "#465c70")
    l_dark, l_hi, l_lo = hex_rgba("#233342"), hex_rgba("#708ca3"), hex_rgba("#354859")
    lb.bevel_panel(0, 0, 64, 32, hex_rgba("#4c647a"), l_hi, l_lo, l_dark)
    # Cooling vents
    for vx in [6, 44]:
        lb.rect(vx, 6, 14, 18, l_dark)
        for vy in range(8, 22, 3):
            lb.rect(vx + 1, vy, 12, 1, l_hi)
    # Central diagnostic screen
    lb.rect(24, 6, 16, 12, l_dark)
    lb.rect(25, 7, 14, 10, hex_rgba("#123b42"))
    lb.rect(27, 10, 10, 2, hex_rgba("#34d399"))
    lb.rect(27, 14, 6, 1, hex_rgba("#38bdf8"))
    # Bottom teal hazard bar
    for hx in range(4, 60, 6):
        lb.rect(hx, 26, 3, 3, hex_rgba("#2dd4bf"))
    lb.save("obs_lab_bulkhead.png", 2)

    # F. Sector Perimeter Wall (Clean dark-slate paneled wall with pixel rivets)
    sw = PixelCanvas(64, 32, "#3c475c")
    sw.bevel_panel(0, 0, 32, 32, hex_rgba("#435066"), hex_rgba("#64748f"), hex_rgba("#2f394a"), hex_rgba("#1f2633"))
    sw.bevel_panel(32, 0, 32, 32, hex_rgba("#3d495e"), hex_rgba("#64748f"), hex_rgba("#2f394a"), hex_rgba("#1f2633"))
    for rx in [4, 27, 36, 59]:
        sw.px(rx, 4, hex_rgba("#8a9cb8"))
        sw.px(rx, 27, hex_rgba("#8a9cb8"))
    sw.save("obs_sector_wall.png", 2)

    # G. Biome-matched Pixel Supply Crates (Harbor Wood, Market Cyber Case, Lab Steel Pod)
    cr = PixelCanvas(32, 32, "#8f6239")
    cr.bevel_panel(0, 0, 32, 32, hex_rgba("#99693d"), hex_rgba("#c28d57"), hex_rgba("#6e4726"), hex_rgba("#3b2310"))
    for y in range(6, 26, 5):
        cr.rect(3, y, 26, 1, hex_rgba("#6e4726"))
    for k in range(22):
        cr.rect(5 + k, 5 + k, 2, 2, hex_rgba("#b07b48"))
    cr.border(0, 0, 32, 32, hex_rgba("#4a5568"), 2)
    cr.save("prop_crate.png", 2)

    cm = PixelCanvas(32, 32, "#3a3554")
    cm.bevel_panel(0, 0, 32, 32, hex_rgba("#443e63"), hex_rgba("#6c6494"), hex_rgba("#2b2642"), hex_rgba("#191529"))
    cm.rect(4, 13, 24, 6, hex_rgba("#242038"))
    cm.rect(6, 15, 10, 2, hex_rgba("#ff5ea8"))
    cm.rect(18, 15, 8, 2, hex_rgba("#4deeea"))
    cm.border(0, 0, 32, 32, hex_rgba("#231f38"), 2)
    cm.save("prop_crate_market.png", 2)

    cl = PixelCanvas(32, 32, "#3c5466")
    cl.bevel_panel(0, 0, 32, 32, hex_rgba("#456075"), hex_rgba("#7092ab"), hex_rgba("#2f4454"), hex_rgba("#1c2b36"))
    cl.rect(5, 12, 22, 8, hex_rgba("#233645"))
    cl.rect(7, 14, 18, 4, hex_rgba("#2dd4bf"))
    cl.rect(14, 12, 4, 8, hex_rgba("#7092ab"))
    cl.border(0, 0, 32, 32, hex_rgba("#1c2b36"), 2)
    cl.save("prop_crate_lab.png", 2)

    sl = PixelCanvas(32, 40, "#3b2c57")
    sl.bevel_panel(0, 0, 32, 40, hex_rgba("#453466"), hex_rgba("#6e569c"), hex_rgba("#2a1e40"), hex_rgba("#150e21"))
    sl.rect(4, 4, 24, 6, hex_rgba("#e5ad3b"))
    sl.border(4, 4, 24, 6, hex_rgba("#150e21"), 1)
    sl.rect(4, 13, 24, 13, hex_rgba("#161a2e"))
    for sx in [6, 13, 20]:
        sl.rect(sx, 15, 5, 9, hex_rgba("#e8dfc8"))
        sl.rect(sx + 1, 18, 3, 3, hex_rgba("#e6395a"))
    sl.rect(8, 30, 16, 4, hex_rgba("#d99a26"))
    sl.save("prop_slot.png", 2)

    sh = PixelCanvas(32, 40, "#331e33")
    sh.bevel_panel(0, 0, 32, 40, hex_rgba("#3d243c"), hex_rgba("#613b5f"), hex_rgba("#241423"), hex_rgba("#120912"))
    for k in range(8):
        sh.rect(16 - k, 10 + k, k * 2, 1, hex_rgba("#e6395a"))
        sh.rect(16 - k, 25 - k, k * 2, 1, hex_rgba("#e6395a"))
    sh.rect(14, 15, 4, 6, hex_rgba("#ff9eb5"))
    sh.save("prop_shrine.png", 2)

    # Skyscraper pixel windows texture for Night Market skyline vista
    sk = PixelCanvas(32, 64, "#23273d")
    sk.border(0, 0, 32, 64, hex_rgba("#181b2c"), 1)
    win_cols = [hex_rgba("#f5c26b"), hex_rgba("#5ce1e6"), hex_rgba("#ff75b5"), hex_rgba("#2d3352")]
    for wy in range(4, 58, 6):
        for wx in range(4, 26, 6):
            r = h2(wx, wy, 404)
            col = win_cols[int(r * 12) % 3] if r > 0.42 else win_cols[3]
            sk.rect(wx, wy, 4, 3, col)
    sk.save("vista_skyline.png", 2)


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    gen_harbor_tiles()
    gen_market_tiles()
    gen_lab_tiles()
    gen_building_textures()
    print(f"Generated pixel-art map textures into {OUT_DIR}")


if __name__ == "__main__":
    main()
