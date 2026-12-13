#!/usr/bin/env python3
"""Build Star Candy Swarm's original pixel cast. Run from the repo: python3 tools/generate_star_candy.py

The source art is in the stamps below, not sampled from bitmaps. Each short name
retains its historical texture path for old save files. The grid origin is between
the character's eyes; the body takes one step per frame and ears, tails and props
follow on a secondary beat. Atlas dimensions stay compatible with the old imports.
"""
from generate_placeholder_sprites import OUT_DIR, write_png_rgba
from pathlib import Path

INK = "281c47"
WHITE = "fffdf0"
PINK = "ff859c"
GOLD = "ffc44a"
CREAM = "fff0be"
BASE = dict(o=INK, w=WHITE, r=PINK, y=GOLD, c=CREAM, n="603762", p="ff517a", g="ffd987")
# main coat, shadow, rim, accent, trim, belly
COATS = {
    "yasuo": ("67c9ff", "4170c5", "b6f8ff", "3472db", "60f3ee", "fff9ed"),
    "briar": ("ff677b", "bf305b", "ffa4a0", "ac2659", "ff677b", "fff3e0"),
    "riven": ("fbfff3", "8cdcc5", "fbfff3", "149e99", "58f2bd", "fff8e8"),
    "leona": ("ffce64", "da7637", "ffef97", "e57734", "ffe665", "fff0c3"),
    "jinx": ("ff90b5", "db4398", "ffd2de", "ca398d", "6df3f5", "fff5de"),
    "xayah": ("bc92ff", "8053cd", "ebcaff", "6d43af", "ec7cdc", "fff5df"),
}


class Frame:
    """Small pixel stamps with a shared outline and an adjustable anchor."""
    def __init__(self, w, h, x, y, /, **palette):
        self.w, self.h, self.x, self.y = w, h, x, y
        self.pal = {**BASE, **palette}
        self.pixels = [[None] * w for _ in range(h)]

    def mark(self, x, y, art, flip=False):
        for dy, row in enumerate(art.split()):
            for dx, key in enumerate(row):
                if key == ".":
                    continue
                ix, iy = self.x + x + (-dx if flip else dx), self.y + y + dy
                assert 0 <= ix < self.w and 0 <= iy < self.h, (x, y, ix, iy, self.w, self.h)
                self.pixels[iy][ix] = self.pal[key]

    def pair(self, x, y, art):
        self.mark(x, y, art)
        self.mark(-x, y, art, True)

    def oval(self, x, y, rx, ry, key):
        for j in range(-ry, ry + 1):
            for i in range(-rx, rx + 1):
                if (i/(rx+.35))**2 + (j/(ry+.35))**2 <= 1:
                    self.mark(x+i, y+j, key)

    def finish(self):
        # A single dark outer stroke survives both light floors and bright bloom.
        result = [row.copy() for row in self.pixels]
        for y, row in enumerate(self.pixels):
            for x, px in enumerate(row):
                if not px:
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    u, v = x+dx, y+dy
                    assert 0 <= u < self.w and 0 <= v < self.h, (x,y,self.w,self.h)
                    if result[v][u] is None:
                        result[v][u] = INK
        return result


def emit(name, frames, scale=2, pad=0):
    grids = [frame.finish() for frame in frames]
    if len(grids) == 2:
        assert grids[0] != grids[1], name
    width = frames[0].w * scale * len(frames)
    height = frames[0].h * scale + pad
    buf = bytearray(width * pad * 4)
    for rows in zip(*grids):
        line = bytearray()
        for row in rows:
            for color in row:
                line.extend((bytes.fromhex(color+"ff") if color else bytes(4)) * scale)
        buf.extend(line * scale)
    assert len(buf) == width*height*4
    write_png_rgba(str(Path(OUT_DIR) / f"{name}.png"), width, height, buf)


def star(c, x, y):
    c.mark(x-2, y-2, "..w.. .cwc. ycwwy .cyy. ..y..")


def ears(c, z, pointed=True, high=False):
    if pointed:
        for s in (-1, 1):
            c.mark(-9*s,-12 + (not high) + z*(s==1), """
                .hh......
                .hfh.....
                hfffh....
                hfrpfh...
                ffrppff..
                ffrpppff.
                sfffffffs
                .sssffss.
            """, s < 0)
    else:
        for s in (-1,1):
            c.oval(s*7,-6+z,3,3,"s")
            c.oval(s*7,-7+z,3,2,"h")
            c.oval(s*7,-6+z,2,2,"f")
            c.oval(s*7,-6+z,1,1,"a")


def body(c, z):
    # Boots swap supporting foot. The feet stay in contact with the floor.
    for s in (-1, 1):
        lifted = ((s == -1) == z)
        c.mark((4 if lifted else 3)*s-2, 8-lifted+z, """
            .ooo.
            hhvfs
            hhffs
            sssso
        """, s < 0)
    c.mark(-6, 3, """
        ..ooooooooo..
        .ossssssssso.
        .offfvvvfffo.
        osfffvvvfffso
        osffvvvvvffso
        .osffvvvffso.
        ..osaayaaso..
    """)
    # Candy ribbon and bell
    c.mark(-6, 4, "ooooooooooooo .attaaaaaata. .aatooyoataa. ..aooycyaoa..")


def face(c, kind):
    c.mark(-9,-8, """
        ......hhhhhhh......
        ....hhfffffffhh....
        ...hfffffffffffs...
        ..hfffffffffffffs..
        .hfffffffffffffffs.
        .hfffffffffffffffs.
        hfffffffffffffffffs
        hfffffffffffffffffs
        ffffffffffffffffffs
        ffffffffffffffffffs
        sffffffffffffffffss
        .sffffffffffffffss.
        ..ssffffffffffsss..
        ....sssssssssss....
        ......ooooooo......
    """)
    # A milk moustache and an eye mask. The owl and bear have distinct muzzles.
    if kind == "xayah":
        for s in (-1,1):
            c.oval(4*s,0,4,4,"v")
        c.mark(-7,-5,"hhh.........hhh .fffsssssssfff. ...hfffffffh... ......fff...... .......f.......")
    elif kind == "leona":
        c.oval(0,2,5,2,"v")
        c.mark(-6,-6, "hhh.....hhh ..h.....h..")
    else:
        c.mark(-8,-3,"""
            .vvvvv.....vvvvv.
            vvvvvvv...vvvvvvv
            vvvvvvvv.vvvvvvvv
            vvvvvvvvvvvvvvvvv
            vvvvvvvvvvvvvvvvv
            vvvvvvvvvvvvvvvvv
            .vvvvvvvvvvvvvvv.
            ..vvvvvvvvvvvvv..
            ....vvvvvvvvv....
        """)
    # Eye lights remain on screen-left in both irises.
    for x in (-4,4):
        c.mark(x-1,-2,".oo owo ooo ono")
    c.pair(-8,2,"rrr .r.")
    if kind == "xayah":
        c.mark(-1,0,"yyy gyg .a.")
    elif kind == "briar":
        c.mark(-2,1,"..n.. ooooo wnnpw")
    elif kind == "riven":
        c.mark(-1,1,".p. n.n")
    elif kind == "leona":
        c.mark(-1,1,"ooo .n. n.n")
    elif kind == "jinx":
        c.mark(-2,1,"..n.. .n.n. ..p..")
    else:
        c.mark(-2,1,"..o.. .non. ..r..")


def fox(c, z):
    # A gust-shaped tail with a cream tip. Cherry blossom keeps this silhouette
    # recognizable even when the character is standing still.
    c.mark(-16, -2 + 2*z,"""
        ..w.......
        .ww.......
        wwwv......
        wwwwv.....
        hwhvvhh...
        hfhffffh..
        .hfffffff.
        .hfffffff.
        ..fffffff.
        ...sftttta
        ....ssaaaa
        ......sss.
    """)
    c.mark(-14,6-z,"..ttttttta. .ttaataaata aat...aaatt")
    ears(c, z, high=True)
    face(c, "yasuo")
    c.mark(-9,-8,"..ww... .wrrwr. wrrprrw .rpyrw. .wrrrw. ..w.w..")
    c.mark(-1,-7,"..h.h .tth. ..t..")
    c.mark(5, -3+z,"""
        ...........w
        ..........ww
        .........wwh
        ........wwht
        .......wwht.
        ......wwht..
        .....wwht...
        ....wwht....
        ..ywght.....
        ..oyyw......
        .osaoyy.....
        osao..o.....
        oo..........
    """)
    c.mark(4,5+z,".ooo. ohvvo ofvso .oso.")
    c.mark(-8,5-z,".ooo. ohvvo ofvso .oso.")


def berry(c,z):
    ears(c, z)
    face(c, "briar")
    c.mark(-4,-12+z,".ll...L.. ..ll.LL.. ..lLLLll. lLLllLLLl .L..l..L.")
    c.mark(-6,-7,".c....c..... .g....g..c.. ...c.....g.. ...g........")
    for s in (-1,1):
        c.mark(-13*s, 2+(2*z if s==1 else 2-2*z), """
            .oo.oo.oo.
            owoowoowo.
            ocococogo.
            .ofhfffso.
            .ohhhhffso
            .ofrrrrfso
            ..osffsss.
            ...ooooo..
        """,s<0)


def bunny(c,z):
    for s in (-1,1):
        c.mark(-8*s,-15+(1 if (s == 1) == z else 0),"""
            .ff...
            ffff..
            ffrrf.
            ffrpf.
            .frpf.
            .frpf.
            .ffrrf
            ..fffv
            ..sssf
        """,s<0)
    c.mark(-13,5+z, "..hhh. .hffff hfffff hfffff .ssss.")
    face(c, "riven")
    c.mark(-9,-7,".ttt..t. .tattata tttaattt .ttaattt ..t..tt.")
    c.mark(5,-5+z, """
        .......ttt..
        ......twwww.
        ......twwwtt
        .....twhttat
        .....twtatat
        ....twtttata
        ...twttttaa.
        ...twthtaa..
        ..twhhhaa...
        ..wtttaa....
        y..tata.....
        .yyaaa......
        .oyyy.......
        oao.yy......
        oo..........
    """)
    c.mark(3,6+z, ".ooo. ohhvo offso .oso.")
    c.mark(-9,4-z, ".ooo. ohhvo offso .oso.")


def bear(c,z):
    ears(c, z, False)
    face(c, "leona")
    c.mark(-4,-12,"....w.... w..wyw..w ywyyyyywy .yyypyyy. .ccyyyyy. .aaaaaaa.")
    c.mark(-9,5-z,".ooo. ohvvo offso .oso.")
    c.mark(4, z, """
        ....oooyo....
        ..ooyywwwoo..
        ooyccyyyyyyoo
        oycyyaaaaayyo
        oyyyaaayyaayo
        oyyyaaaaaaayo
        .oyyaaaaaayo.
        .oyyaaaaaayo.
        ..oyyaaaayo..
        ...oyyyyyo...
        ....oyyyo....
        .....ooo.....
    """)
    star(c,10,5+z)


def cat(c,z):
    c.mark(-14,-1+z,"""
        .hh......
        hffh.....
        fcsf.....
        fchf.....
        fff......
        fcc......
        ffc......
        sffh.....
        .hccfff..
        .hffffffs
        ..ssffsss
        ....ssss.
    """)
    ears(c,z,high=True)
    face(c, "jinx")
    c.mark(-6,-10, ".......... .h..h..h.. .t..t..t.. .a..a..a..")
    # Popcorn puff perched between the ears.
    c.mark(-5,-14,"""
        ....www....
        .wwwwcc....
        wwwwwccwww.
        wcccwwwwccw
        .ycwwwccccw
        ..yyyccyyg.
        ...pppppa..
        ...pwppwp..
        ...awppwa..
    """)
    c.mark(-9,-6, ".rr..r. .rprrpr. prrpprrp .pprrprp .pp..pp.")
    c.mark(-8,6-z,".ooo. ohvvo offso .oso.")
    c.mark(1,3+z,"""
        ..........ooo.
        ...ooooooottoo
        .oorrrprrotwto
        oorrcttppotwto
        oaaptttaaotwto
        oaaappaaaottoo
        .oaaaoooottoo.
        ..ooo....ooo..
    """)
    c.mark(1,6+z,".ooo. ohvvo offso .oso.")


def owl(c,z):
    c.mark(-16, -8+z, """
        .h............
        .hh...........
        .hfh..........
        .hffh.........
        ..hffh........
        ..hfsfh.......
        ...hfsfh......
        ...hffsfh.....
        h...hffsfh....
        .hhh.hffsfh...
        ..hffhfffffh..
        ...hffssfsssh.
        ....httttttss.
        ......hfsffssa
        .......shffssa
        ........ssffsa
    """)
    c.pair(-10,-9, "hh..... hffhh.. .hfffhh .hffssf ..hsff.")
    face(c,"xayah")
    c.mark(-2,-8, ".yy.. yy... yc... ycy.y .yyy.")
    c.mark(-9, 3-z, "hh.... .hhh.. .hffs. ..hfss ..htts ...ss.")
    c.mark(5,-1+z,"""
        ...........w
        .........whh
        .....w..whff
        ....wh.whff.
        ...whfwhff.h
        ...hffhhf.hh
        ..whfhff.hf.
        .ohfhffhhf..
        ohfttttsf...
        oshhffs.....
        .ossss......
    """)


def hero(kind, z):
    w, h, face_y = {
        "yasuo": (36,28,14), "briar": (36,26,13), "riven": (36,30,17),
        "leona": (36,28,14), "jinx": (32,32,17), "xayah": (36,28,14),
    }[kind]
    c = Frame(w, h, (w-1)//2, face_y-z, L="1da295", l="89f497",
              **dict(zip("fshatv", COATS[kind])))
    body(c,z)
    artist = {"yasuo":fox,"briar":berry,"riven":bunny,"leona":bear,"jinx":cat,"xayah":owl}[kind]
    artist(c,z)
    return c

def ink_king(angry, z):
    # An ink puddle with a stolen crown. In the second act the crown melts,
    # the wing tips flare and the ink turns hot cherry red.
    colors = ("f64673", "b72b6e", "781f59", "531d57", "fff785", "ff913e") if angry else (
        "9c83ff", "654dc5", "453188", "30225a", "79faff", "e779fd")
    c = Frame(55,32,27,17-z,**dict(zip("hfsaet",colors)))
    for s in (-1,1):
        c.mark(-26*s,-10+z*2, """
            ..hh............
            .hhfh...........
            .hffh...h.......
            .hffh...hh......
            .hfffh..hfh.....
            hffffh..hffh....
            hffsffhhffffh...
            hffssfffffffhh..
            hfffssfffsfffhh.
            hhhfffsssssfffhh
            ..hhffssssssffff
            ....hfsssaasssff
            ....hhfsaaaassss
            .....hhfssaaaass
            ......hhffssaaaa
            ........hffssaaa
            ..........hhfssa
            .............hfs
        """,s<0)
        c.mark(-25*s,-6+2*z,".t...... .tt..... .ttt..t. ..tt..t. ..t.ttt. ......t.",s<0)
        # Curling ink feet and a secondary ring of droplets.
        c.mark(-23*s, 2+(1 if (s == 1) == z else 0), """
            ...........hffssss
            .........hhfffssss
            ........hhffssssss
            ..hh...hhhffsssaff
            .hee.hhhfffsssaaff
            heeehffssssssaafff
            heeffssssaaaafffss
            hffsssaaaaaffffsss
            .fssssaa...ffssss.
            ..aaaa......aaaa..
        """,s<0)
        c.mark(-25*s,-13+z,".h. hth .f.",s<0)
    c.oval(0,2,14,10,"a")
    c.oval(0,0,14,10,"s")
    c.oval(0,-1,13,9,"f")
    c.oval(0,-2,12,8,"h")
    c.oval(0,-1,12,7,"f")
    c.oval(0,1,11,6,"s")
    c.oval(0,1,10,5,"a")
    c.mark(-11,-6,".wwh. hh... h....")
    for s in (-1,1):
        # Eyes sharpen in phase two and are bright enough to read under flashes.
        mask = ("eww.... eewwe.. .weeeww ..eeee. ...ee.." if angry else
                "...ee.. .eewee. .eewee. .eeeee. ..eee..")
        c.mark(-8*s,-2,mask,s<0)
        c.mark(-9*s,3,"ttt",s<0)
        c.mark(-6*s,7,"hfff. hfffs .fssa .assa ..aa.",s<0)
    c.mark(-3, 3, "wcccccw .wpapw. ..ppp.." if angry else "w.....w .w...w. ..www..")
    c.mark(-8,-15+z, """
        ........w........
        .w.....wyw.....w.
        .ww...wycyw...ww.
        .wyy.yyycyyy.yyy.
        ..yyyyywpwyyyyy..
        ..ycyywpwpwyyyy..
        ...ycyywpwyyyy...
        ...gccccccgggg...
        ....ggggggggg....
    """)
    if angry:
        c.pair(-16,-14+z,".w.... .wy... .yyt.. wyyth. .yttth ..tthh ...hh.")
        c.mark(-1,-7,".y. yty .t.")
    return c


def icon():
    # Standalone app badge, not an atlas, with a cat-shaped star candy.
    c = Frame(32,32,15,15)
    c.oval(0,0,14,14,"o")
    c.oval(0,0,13,13,"p")
    c.oval(0,-1,13,12,"r")
    c.mark(-13,-13,"""
        .............w.............
        ............www............
        ............wyw............
        ...........wyyyw...........
        ...........wyyyw...........
        ..........wyyyyyw..........
        ..........wyyyyyw..........
        .......wwwyyyyyyywww.......
        ....wwwyyyyyyyyyyyyywww....
        .wwwyyyyyyyyyyyyyyyyyyywww.
        wyyyyyyyyyyyyyyyyyyyyyyyyyw
        wyyyyyyyyyyyyyyyyyyyyyyyyyw
        .wyccyyyyyyyyyyyyyyyyyyyyw.
        ..wyccyyyyyyyyyyyyyyyyyyw..
        ...wyyyyyyyyyyyyyyyyyyyw...
        ....wyyyyyyyyyyyyyyyyyw....
        .....wyyyyyyyyyyyyyyyw.....
        .....wyyyyyyyyyyyyyyyw.....
        .....wyyyyyyyyyyyyyyyw.....
        ....wyyyyyyyyyyyyyyyyyw....
        ....wyyyyyyyyyyyyyyyyyw....
        ....wyyyyyyyyyyyyyyyyyw....
        ...wyyyyyyywwwwwyyyyyyyw...
        ...wyyyywww.....wwwyyyyw...
        ...wwwww...........wwwww...
    """)
    for s in (-1,1):
        c.oval(4*s,0,1,2,"o")
        c.mark(4*s-1,-1,"w")
        c.mark(6*s-1,2,"ppp")
    c.mark(-2,1,".ooo. ..o.. .o.o.")
    c.mark(-10,-10,".w. www .w.")
    c.mark(8,-10,".w. www .w.")
    return c


def mech(z):
    c = Frame(32, 24, 15, 11-z, f="fe8e4e", s="ae4d34", t="62fbfb", a="345680")
    for sign in (-1, 1):
        # Alternating boots and over-sized robotic gloves are out of phase.
        lifted = (sign == 1) == z
        c.mark(-7*sign, 6+z-lifted, """
            oaaaao
            offffo
            soooo.
            ffffs.
            sssso.
        """, sign<0)
        c.oval(7*sign, -6, 3, 3, "y")
        c.oval(7*sign, -6, 2, 2, "s")
        c.oval(7*sign, -6, 1, 1, "r")
        c.mark(-14*sign, -1+lifted*2, """
            .cccc...
            yyyyyy..
            fffffsso
            aaaaasso
            yyyyyfoo
            cccfffso
            yyfyffso
            ffssssso
            .sssss..
        """, sign<0)
    c.oval(0, 4, 6, 4, "s")
    c.oval(0, 3, 6, 4, "f")
    c.mark(-3, 4, ".aaaaa. aototoa aaotoaa .aaoaa.")
    c.oval(0, -2, 9, 6, "s")
    c.oval(0, -3, 9, 5, "y")
    c.oval(0, -2, 8, 4, "f")
    c.oval(0, -1, 7, 3, "a")
    c.oval(0, -1, 6, 2, "o")
    c.pair(-5, -2, "wt tt tt")
    c.mark(-2, -1, ".ccc. ccncc .cnc.")
    c.mark(-5, -7, ".wwww wcc..")
    return c


def elite(z):
    c = Frame(36, 24, 17, 11-z, f="985dd6", s="583b9c", h="d7a6ff", a="422366")
    for sign in (-1, 1):
        lifted = (sign == 1) == z
        c.mark(-10*sign, 5+z-lifted, "...ffff ..hfsso .hfssso hfsssso yyyyaao yyyaaa.", sign<0)
        c.mark(-16*sign, -6+lifted, """
            .c........
            .cy.......
            .ygy..hf..
            ..gyyhfff.
            .hhyyyyfs.
            hfffggffss
            fffffffsss
            fffsssssaa
            .ssssaaaa.
            ..oooosso.
            .hfffffsso
            hffpprfssa
            fffppffssa
            syfyyfyysa
            .y.yy.y...
        """, sign<0)
    c.oval(0, 1, 9, 7, "a")
    c.oval(0, 0, 9, 6, "s")
    c.oval(0, -2, 8, 6, "f")
    c.oval(0, -3, 7, 5, "h")
    c.oval(0, -1, 7, 5, "f")
    c.oval(0, -1, 7, 3, "o")
    c.pair(-6, -2, "rrp.. .rwpp ..prp")
    c.mark(-2, 1, "c...c .ccc.")
    c.mark(-3, -9, "...w... ..wyw.. .wyyyw. ..ypy.. ...y...")
    c.mark(-5, 3, "yyaaaaaaayy .yyyaaayyy. ...yyyyy... ....yyy.... .....y.....")
    return c


def beetle(z):
    c = Frame(28, 16, 13, 7-z, f="e67d39", s="ab482e", a="56ffd9")
    for sign in (-1, 1):
        jump = (sign == 1) == z
        c.mark(-12*sign, 3+jump+z, ".y...y.. .fy..fy. ff.fff..", sign<0)
        c.mark(-11*sign, -3+jump, "ww.... wcc... .ccc.. ..gcyy ...yyf", sign<0)
        c.oval(8*sign, 0, 2, 1, "f")
    c.oval(0, 1, 8, 5, "s")
    c.oval(0, 0, 8, 5, "y")
    c.oval(0, 1, 7, 4, "f")
    c.oval(0, 2, 6, 2, "o")
    c.pair(-4, 1, "wa aa")
    c.mark(-4, -5, "..ccccc.. .ccyyycy. ccyyyyyyy cyyfffyyy yyfffffyy .yfyyyfy.")
    star(c, 0, -3)
    return c


def main():
    for key in COATS:
        emit(key,[hero(key, z) for z in (0,1)])
    emit("icon", [icon()])
    for name, artist in (("tibbers", mech), ("elite_bruiser", elite), ("loot_beetle", beetle)):
        emit(name, [artist(z) for z in (0, 1)])
    for index,key in enumerate(("boss_sovereign","boss_p2")):
        emit(key,[ink_king(index, z) for z in (0,1)],pad=1)


if __name__ == "__main__":
    main()
