#!/usr/bin/env python3
"""Draws the Tile Topology family's art: each mod's poster (poster.png, 256x256) and icon (icon.png, 64x64) beside
its mod.info, and the Workshop preview (preview.png, 256x256: the game's uploader takes no other size) beside
workshop.txt. Drawn from scratch: an isometric emblem and the name. Vendored from pz_modtools by sync.py: edit it
there, not here. Usage, in any of the family's repos:

    python3 tools/common/tile_topology_art.py

Paints every mod in the repo's modtools.conf that it has an emblem for (MODS).
"""
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import pzart  # noqa: E402
from check_mods import ROOT, read_conf  # noqa: E402

FONT = "/usr/share/fonts/truetype/noto/NotoSans-Bold.ttf"
SCALE = 4  # drawn this many times larger, then shrunk, for smooth edges

MODS = {
    "tile_topology": {"id": "TileTopology", "title": ("TILE", "TOPOLOGY"), "accent": (64, 196, 180)},
    "tile_topology_animations": {"id": "TileTopologyAnimations", "title": ("TILE TOPOLOGY", "ANIMATIONS"),
                                 "accent": (232, 140, 64)},
    "tile_topology_hills": {"id": "TileTopologyHills", "title": ("TILE TOPOLOGY", "HILLS"), "accent": (124, 196, 92)},
    "tile_topology_land": {"id": "TileTopologyLand", "title": ("TILE TOPOLOGY", "LAND"), "accent": (214, 176, 96)},
    "tile_topology_animations_alife": {"id": "TileTopologyAnimationsALife", "title": ("TILE TOPOLOGY ANIMATIONS",
                                       "\u00d7 PROJECT A-LIFE"), "accent": (77, 255, 89)},
}


def iso(cx, cy, s, x, y, z):
    """A point x, y on the grid, z up, as drawn: s is half a tile's width."""
    return cx + (x - y) * s, cy + (x + y) * s / 2 - z * s


def background(d, size):
    for y in range(size):
        t = y / size
        d.line([(0, y), (size, y)], fill=(int(30 + 14 * t), int(34 + 12 * t), int(40 + 10 * t)))


def emblem_tile_topology(d, cx, cy, s, accent):
    """A grid of tiles with a gable roof on it, its surface traced in contour lines."""
    grid = (90, 98, 108)
    for i in range(-2, 3):
        d.line([iso(cx, cy, s, i, -2, 0), iso(cx, cy, s, i, 3, 0)], fill=grid, width=SCALE)
        d.line([iso(cx, cy, s, -2, i, 0), iso(cx, cy, s, 3, i, 0)], fill=grid, width=SCALE)
    # The roof over the middle 2x3 tiles: the ridge along y, at x = .5, a tile high.
    for k in range(0, 9):
        u = k / 8
        h = 1 - abs(u - .5) * 2
        x = -.5 + u * 2
        d.line([iso(cx, cy, s, x, -1, h), iso(cx, cy, s, x, 2, h)], fill=accent, width=2 * SCALE)
    for y in (-1, 2):
        d.line([iso(cx, cy, s, -.5, y, 0), iso(cx, cy, s, .5, y, 1), iso(cx, cy, s, 1.5, y, 0)], fill=accent,
               width=3 * SCALE)


def emblem_tile_topology_animations(d, cx, cy, s, accent):
    """A house with a gable roof, a figure hanging from the eave over its front wall."""
    X0, X1, Y0, Y1, H, R = -1, 1, -1.5, 1.5, 1, .9  # walls x0..x1 by y0..y1, H high; ridge R over the eaves
    def p(x, y, z):
        return iso(cx, cy, s, x, y, z)
    wall, wall_dark, roof_far = (150, 120, 104), (118, 92, 80), (78, 66, 62)
    # The right wall (x = X1) and the end wall (y = Y1) with its gable, then the roof's two slopes.
    d.polygon([p(X1, Y0, 0), p(X1, Y1, 0), p(X1, Y1, H), p(X1, Y0, H)], fill=wall)
    d.polygon([p(X0, Y1, 0), p(X1, Y1, 0), p(X1, Y1, H), p(0, Y1, H + R), p(X0, Y1, H)], fill=wall_dark)
    d.polygon([p(0, Y0, H + R), p(0, Y1, H + R), p(X0, Y1, H), p(X0, Y0, H)], fill=roof_far)
    slope = [p(0, Y0, H + R), p(0, Y1, H + R), p(X1, Y1, H), p(X1, Y0, H)]
    d.polygon(slope, fill=tuple(int(c * .6) for c in accent))
    d.line(slope + [slope[0]], fill=accent, width=2 * SCALE)
    # Hanging from the eave at x = X1: hands on it, arms up, body down the wall.
    hx, hy = p(X1, .2, H)
    r = s * .13
    lw = max(SCALE, int(r * .5))
    figure = (240, 236, 228)
    d.line([(hx - r * .8, hy), (hx - r * .1, hy + r * 2.2)], fill=figure, width=lw)
    d.line([(hx + r * .8, hy), (hx + r * .1, hy + r * 2.2)], fill=figure, width=lw)
    d.ellipse([hx - r, hy + r * 1.6, hx + r, hy + r * 3.6], fill=figure)
    top, body = hy + r * 3.6, s * .75
    d.line([(hx, top), (hx, top + body * .55)], fill=figure, width=lw)
    d.line([(hx, top + body * .55), (hx - r * .7, top + body)], fill=figure, width=lw)
    d.line([(hx, top + body * .55), (hx + r * .5, top + body)], fill=figure, width=lw)


def emblem_tile_topology_hills(d, cx, cy, s, accent):
    """A stepped hill on the grid, each step's outline traced, with water at its foot."""
    s *= .72
    cy += s * .5
    grid = (90, 98, 108)
    for i in range(-3, 4):
        d.line([iso(cx, cy, s, i, -3, 0), iso(cx, cy, s, i, 3, 0)], fill=grid, width=SCALE)
        d.line([iso(cx, cy, s, -3, i, 0), iso(cx, cy, s, 3, i, 0)], fill=grid, width=SCALE)
    water = (64, 132, 196)
    d.polygon([iso(cx, cy, s, x, y, 0) for x, y in ((1, 1.5), (3, 1.5), (3, 3), (1, 3))], fill=water)
    # Rings of slope, each a band higher and a step smaller: their tops filled, darkest at the foot.
    for k, (r, h) in enumerate(((2.5, 0), (1.9, .3), (1.3, .6), (.7, .9))):
        top = [iso(cx, cy, s, x, y, h) for x, y in ((-r, -r), (r * .6, -r), (r * .6, r * .6), (-r, r * .6))]
        shade = .35 + .18 * k
        d.polygon(top, fill=tuple(int(c * shade) for c in accent))
        d.line(top + [top[0]], fill=accent, width=2 * SCALE)
        if h:  # the step's front faces, down to the ring below
            for a, b in ((top[1], top[2]), (top[2], top[3])):
                d.line([a, (a[0], a[1] + .3 * s)], fill=accent, width=SCALE)
                d.line([b, (b[0], b[1] + .3 * s)], fill=accent, width=SCALE)


def emblem_tile_topology_land(d, cx, cy, s, accent):
    """Rolling ground as a wireframe: a heightfield's grid lines, raised where the land is."""
    n, span = 12, 5.0
    def height(x, y):
        return .55 * math.exp(-((x + .8) ** 2 + (y + .6) ** 2) / 1.6) + .35 * math.exp(-((x - 1.4) ** 2 + (y - 1) ** 2) / 1.1)
    def p(i, j):
        x, y = -span / 2 + span * i / n, -span / 2 + span * j / n
        return iso(cx, cy + s * .3, s * .7, x, y, height(x, y) * 2.2)
    for i in range(n + 1):
        d.line([p(i, j) for j in range(n + 1)], fill=accent, width=SCALE + SCALE // 2)
        d.line([p(j, i) for j in range(n + 1)], fill=tuple(int(c * .7) for c in accent), width=SCALE + SCALE // 2)


def emblem_tile_topology_animations_alife(d, cx, cy, s, accent):
    """Tile Topology Animations' house and hanging figure, over Project A-Life's heartbeat."""
    beat, base, w = cx + s * .9, cy + s * 1.45, s * 3.2
    shape = [(-1, 0), (-.45, 0), (-.35, -.08), (-.25, 0), (-.12, 0), (-.06, .12), (0, -.6), (.08, .35), (.16, 0),
             (.3, 0), (.38, -.12), (.46, 0), (1, 0)]
    d.line([(beat + x * w, base + y * s) for x, y in shape], fill=accent, width=3 * SCALE, joint="curve")
    emblem_tile_topology_animations(d, cx, cy, s, (232, 140, 64))


EMBLEMS = {"tile_topology": emblem_tile_topology, "tile_topology_animations": emblem_tile_topology_animations,
           "tile_topology_hills": emblem_tile_topology_hills, "tile_topology_land": emblem_tile_topology_land,
           "tile_topology_animations_alife": emblem_tile_topology_animations_alife}


def draw(mod, size, text):
    m = MODS[mod]
    big = size * SCALE
    img = Image.new("RGB", (big, big))
    d = ImageDraw.Draw(img)
    background(d, big)
    cy = big * ((.38 if text else .5) + (.06 if mod.startswith("tile_topology_animations") else 0))
    EMBLEMS[mod](d, big / 2, cy, big * (.12 if text else .2), m["accent"])
    if text:
        y = big * .67
        for line in m["title"]:
            points = int(big * .1)
            font = ImageFont.truetype(FONT, points)
            while d.textlength(line, font=font) > big * .9:  # shrunk to fit the width
                points -= SCALE
                font = ImageFont.truetype(FONT, points)
            w = d.textlength(line, font=font)
            d.text(((big - w) / 2, y), line, font=font, fill=(240, 236, 228))
            y += big * .115
    d.rectangle([0, 0, big - 1, big - 1], outline=m["accent"], width=big // 64)
    return img.resize((size, size), Image.LANCZOS)


def main():
    keys = {m["id"]: key for key, m in MODS.items()}
    painted = 0
    for mod, folder in read_conf(ROOT):
        if mod in keys:
            poster = draw(keys[mod], 256, True)
            pzart.save(folder, mod, poster, poster, draw(keys[mod], 64, False), optimize=False)
            print("drew " + mod + "'s poster, icon and preview")
            painted += 1
    if not painted:
        sys.exit("no Tile Topology mod in this repo's modtools.conf")


if __name__ == "__main__":
    main()
