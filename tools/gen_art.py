#!/usr/bin/env python3
"""Paints the art of Style Framework and its Preview companion mod.

    python3 -I tools/gen_art.py

The framework's own (StyleFramework/preview.png, 42/poster.png, 42/icon.png): the
three hand slots as a ring of three arcs, each its own colour (main hand, off hand,
both hands), round a chain of moves rising to the one that plays, lit. The icon
keeps the ring and a shorter chain.

The Preview mod's (our own drawing too): the chain editor's preview panel, a
dressed character in it (hair, shirt and trousers: the player, not the game's
mannequin) swinging a blade with a glowing swing trail, on a turntable ring (the
preview turns). The same 4x drawing and downscale. Needs Pillow and the DejaVu
fonts (for the preview titles).
"""

import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "common")
)
import pzart

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SS = 4  # supersampling


CORE_MOD = "StyleFramework"
# The three hand slots, each in its own colour (main hand, off hand, both hands),
# round a chain of four moves.
CORE_SLOTS = [(255, 196, 92), (96, 220, 210), (186, 140, 255)]
CORE_BG = ((26, 30, 48), (5, 6, 12))


def core_emblem(side, chunky=1.0, nodes=4, panel=True):
    """The slot ring and a chain of moves, on a transparent (panel=False) or dark
    square side pixels wide."""
    if panel:
        grad = Image.radial_gradient("L").resize((side, side), Image.BICUBIC)
        img = Image.composite(
            Image.new("RGBA", (side, side), CORE_BG[1] + (255,)),
            Image.new("RGBA", (side, side), CORE_BG[0] + (255,)),
            grad,
        )
    else:
        img = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    c = side / 2
    radius = side * (0.40 if panel else 0.42)
    for i, color in enumerate(CORE_SLOTS):
        start, end = 90 + i * 120 + 12, 90 + (i + 1) * 120 - 12
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(layer).arc(
            [c - radius, c - radius, c + radius, c + radius],
            start,
            end,
            fill=color + (235,),
            width=int(side * 0.022 * chunky),
        )
        halo = Image.new("RGBA", img.size, color + (0,))
        halo.putalpha(
            layer.getchannel("A").filter(ImageFilter.GaussianBlur(side * 0.016))
        )
        img.alpha_composite(halo)
        img.alpha_composite(layer)
    # The chain: moves as rounded squares on a rising diagonal, linked, the last
    # (the one playing) lit.
    span = side * (0.40 if nodes > 2 else 0.30)
    pts = [
        (c - span / 2 + span * k / (nodes - 1), c + span / 2 - span * k / (nodes - 1))
        for k in range(nodes)
    ]
    link = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(link).line(
        pts, fill=(200, 208, 230, 220), width=int(side * 0.014 * chunky)
    )
    img.alpha_composite(link)
    half = side * 0.045 * chunky
    for k, (x, y) in enumerate(pts):
        lit = k == nodes - 1
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        h = half * (1.25 if lit else 1.0)
        d.rounded_rectangle(
            [x - h, y - h, x + h, y + h],
            radius=h * 0.35,
            fill=(255, 255, 255, 255) if lit else (34, 40, 64, 255),
            outline=(236, 240, 250, 255),
            width=max(1, int(side * 0.010 * chunky)),
        )
        if lit:
            glow = Image.new("RGBA", img.size, (255, 255, 255, 0))
            glow.putalpha(
                layer.getchannel("A").filter(ImageFilter.GaussianBlur(side * 0.025))
            )
            img.alpha_composite(glow)
        img.alpha_composite(layer)
    return img


def core_art():
    poster = core_emblem(256 * SS).resize((256, 256), Image.LANCZOS)
    preview = pzart.titled(
        poster, ("STYLE FRAMEWORK",), shade=(4, 5, 10), ink=(240, 242, 250)
    )
    icon_img = core_emblem(32 * SS * 2, chunky=1.8, nodes=3, panel=False).resize(
        (32, 32), Image.LANCZOS
    )
    return poster, preview, icon_img


# The Preview mod ----------------------------------------------------------------

PREVIEW_MOD = "StyleFrameworkPreview"
PV_BG_INNER, PV_BG_OUTER = (28, 46, 58), (5, 9, 13)
PV_FRAME = (150, 200, 215)
PV_TRAIL = (150, 225, 255)
SKIN, HAIR = (226, 186, 148), (52, 36, 26)
SHIRT, SHIRT_DARK = (196, 92, 54), (140, 60, 36)
PANTS, BOOTS = (54, 62, 86), (30, 26, 24)
STEEL = (232, 238, 246)
INK = (8, 10, 14)

# The figure, in a unit square (y down): a two-handed swing coming down from over
# the right shoulder.
FIGURE = {
    "head": (0.475, 0.235, 0.058),
    "torso": [(0.405, 0.330), (0.560, 0.322), (0.540, 0.520), (0.430, 0.524)],
    "leg_l": [(0.448, 0.515), (0.395, 0.640), (0.355, 0.760)],
    "leg_r": [(0.520, 0.515), (0.575, 0.635), (0.620, 0.755)],
    "arm_back": [(0.420, 0.345), (0.505, 0.300), (0.640, 0.265)],
    "arm_front": [(0.545, 0.340), (0.615, 0.320), (0.650, 0.270)],
    "blade": [(0.645, 0.268), (0.835, 0.115)],
    "turntable": (0.488, 0.765, 0.215, 0.050),
    # center, radius, from and to (degrees, clockwise from 3 o'clock)
    "trail": (0.505, 0.400, 0.345, -52, 58),
}


def _px(side, point):
    return (point[0] * side, point[1] * side)


def _limb(draw, side, points, width, color, outline):
    """A limb: a thick polyline with round joints, outlined."""
    pts = [_px(side, p) for p in points]
    for w, c in ((width + outline * 2, INK), (width, color)):
        draw.line(pts, fill=c, width=int(w), joint="curve")
        for x, y in (pts[0], pts[-1]):
            draw.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=c)


def _glow(img, layer, radius, color):
    halo = Image.new("RGBA", img.size, color + (0,))
    halo.putalpha(layer.getchannel("A").filter(ImageFilter.GaussianBlur(radius)))
    img.alpha_composite(halo)
    img.alpha_composite(layer)


def _draw_frame(img, side, line):
    """The preview panel's glowing frame."""
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(layer).rounded_rectangle(
        [side * 0.13, side * 0.07, side * 0.87, side * 0.86],
        radius=side * 0.05,
        outline=PV_FRAME + (150,),
        width=int(line),
    )
    _glow(img, layer, side * 0.01, PV_FRAME)


def _draw_turntable(img, side, unit, line, chunky):
    """The turntable ring under the figure, with an arrowhead: it turns."""
    cx, cy, rx, ry = FIGURE["turntable"]
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    box = [(cx - rx) * unit, (cy - ry) * unit, (cx + rx) * unit, (cy + ry) * unit]
    d.ellipse(box, fill=PV_FRAME + (40,))
    d.arc(box, 200, 520, fill=PV_FRAME + (220,), width=int(line * 1.2))
    # An arrowhead at the ring's front-right end: it turns.
    a = math.radians(160)
    tip = ((cx + rx * math.cos(a)) * unit, (cy + ry * math.sin(a)) * unit)
    s = side * 0.028 * chunky
    d.polygon(
        [
            (tip[0] - s * 0.2, tip[1] - s * 0.9),
            (tip[0] + s * 0.25, tip[1] + s * 0.75),
            (tip[0] - s * 1.1, tip[1] + s * 0.15),
        ],
        fill=PV_FRAME + (230,),
    )
    _glow(img, layer, side * 0.008, PV_FRAME)


def _draw_trail(img, side, unit, chunky):
    """The blade's glowing swing trail, fading along the arc."""
    cx, cy, r, a0, a1 = FIGURE["trail"]
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    box = [(cx - r) * unit, (cy - r) * unit, (cx + r) * unit, (cy + r) * unit]
    steps = 24
    for i in range(steps):
        t = i / steps
        start = a0 + (a1 - a0) * t
        end = a0 + (a1 - a0) * (t + 1 / steps) + 0.5
        width = side * (0.055 * (1 - t) + 0.006) * chunky
        d.arc(
            box,
            start,
            end,
            fill=PV_TRAIL + (int(210 * (1 - t) ** 1.4) + 20,),
            width=max(1, int(width)),
        )
    _glow(img, layer, side * 0.02, PV_TRAIL)


def _draw_body(img, side, chunky, line):
    """The legs, far arm, torso and boots; returns the limb width."""
    d = ImageDraw.Draw(img)
    limb = side * 0.052 * chunky
    # Back to front: the far leg and arm, the body, the near leg, the blade, the near
    # arm, the head.
    _limb(d, side, FIGURE["leg_l"], limb, PANTS, line)
    _limb(d, side, FIGURE["arm_back"], limb * 0.82, SHIRT_DARK, line)
    torso = [_px(side, p) for p in FIGURE["torso"]]
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).polygon(torso, fill=255)
    ring = mask.filter(ImageFilter.MaxFilter(int(line * 2) | 1))
    img.paste(Image.new("RGBA", img.size, INK + (255,)), (0, 0), ring)
    img.paste(Image.new("RGBA", img.size, SHIRT + (255,)), (0, 0), mask)
    d = ImageDraw.Draw(img)
    _limb(d, side, FIGURE["leg_r"], limb, PANTS, line)
    for foot in (FIGURE["leg_l"][-1], FIGURE["leg_r"][-1]):
        x, y = _px(side, foot)
        w = limb * 0.75
        d.ellipse(
            [x - w, y - w * 0.45, x + w, y + w * 0.55],
            fill=BOOTS,
            outline=INK,
            width=int(line),
        )
    return limb


def _draw_blade(img, side, chunky, line):
    """The blade, its guard (not on the chunky icon) and its glow."""
    blade = Image.new("RGBA", img.size, (0, 0, 0, 0))
    bd = ImageDraw.Draw(blade)
    (x0, y0), (x1, y1) = (_px(side, p) for p in FIGURE["blade"])
    bw = side * 0.022 * chunky ** 1.4
    bd.line([(x0, y0), (x1, y1)], fill=INK + (255,), width=int(bw + line * 2))
    bd.line([(x0, y0), (x1, y1)], fill=STEEL + (255,), width=int(bw))
    gx, gy = x0 + (x1 - x0) * 0.08, y0 + (y1 - y0) * 0.08  # the guard
    nx, ny = -(y1 - y0), x1 - x0
    n = math.hypot(nx, ny)
    g = side * 0.035 * chunky
    if chunky <= 1.0:  # the guard muddies the icon at 32 pixels
        bd.line(
            [(gx - nx / n * g, gy - ny / n * g), (gx + nx / n * g, gy + ny / n * g)],
            fill=INK + (255,),
            width=int(bw * 1.1),
        )
    _glow(img, blade, side * 0.012, STEEL)


def render_figure(side, chunky=1.0, frame=True, trail=True, turntable=True):
    """The preview panel and the swinging figure on a transparent canvas side
    pixels wide."""
    img = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    unit = side
    line = side * 0.011 * chunky

    if frame:
        _draw_frame(img, side, line)

    if turntable:
        _draw_turntable(img, side, unit, line, chunky)

    if trail:
        _draw_trail(img, side, unit, chunky)

    limb = _draw_body(img, side, chunky, line)

    _draw_blade(img, side, chunky, line)
    d = ImageDraw.Draw(img)

    _limb(d, side, FIGURE["arm_front"], limb * 0.86, SHIRT, line)
    hx, hy = _px(side, FIGURE["arm_front"][-1])
    hw = limb * 0.5
    d.ellipse(
        [hx - hw, hy - hw, hx + hw, hy + hw], fill=SKIN, outline=INK, width=int(line)
    )

    hx, hy, hr = FIGURE["head"]
    x, y, r = hx * unit, hy * unit, hr * unit * chunky ** 0.5
    d.ellipse([x - r - line, y - r - line, x + r + line, y + r + line], fill=INK)
    d.ellipse([x - r, y - r, x + r, y + r], fill=SKIN)
    # hair: the head's top half
    d.chord([x - r, y - r, x + r, y + r * 0.9], 180, 360, fill=HAIR)
    d.ellipse([x - r * 1.02, y - r * 1.05, x + r * 0.75, y - r * 0.05], fill=HAIR)
    return img


def preview_background(side):
    grad = Image.radial_gradient("L").resize((side, side), Image.BICUBIC)
    return Image.composite(
        Image.new("RGBA", (side, side), PV_BG_OUTER + (255,)),
        Image.new("RGBA", (side, side), PV_BG_INNER + (255,)),
        grad,
    )


def preview_art():
    side = 256 * SS
    img = preview_background(side)
    img.alpha_composite(render_figure(side))
    poster = img.resize((256, 256), Image.LANCZOS)
    preview = pzart.titled(
        poster, ("STYLE FRAMEWORK", "PREVIEW"), shade=(3, 6, 9), ink=(238, 244, 248)
    )
    # The icon: the figure, its blade and trail, chunkier, no panel or turntable, so
    # it reads at 32 pixels.
    icon = render_figure(32 * SS * 2, chunky=1.6, frame=False, turntable=False)
    icon = icon.crop(
        (
            int(icon.width * 0.12),
            int(icon.height * 0.02),
            int(icon.width * 0.92),
            int(icon.height * 0.82),
        )
    ).resize((32, 32), Image.LANCZOS)
    return poster, preview, icon


def beam():
    """SF_Glow.lua's line: even along its length, brightest along its middle and fading to nothing at both edges."""
    width, height = 64, 32
    img = Image.new("RGBA", (width, height), (255, 255, 255, 0))
    for y in range(height):
        off = abs(y - (height - 1) / 2) / (height / 2)
        shade = round(255 * max(0.0, 1 - off) ** 2)
        for x in range(width):
            img.putpixel((x, y), (255, 255, 255, shade))
    return img


def main():
    poster, preview, icon_img = core_art()
    pzart.save(os.path.join(ROOT, CORE_MOD), CORE_MOD, poster, preview, icon_img)
    print(
        f"Wrote preview.png (256), poster.png (256), and icon.png (32) for {CORE_MOD}"
    )
    poster, preview, icon_img = preview_art()
    pzart.save(os.path.join(ROOT, PREVIEW_MOD), PREVIEW_MOD, poster, preview, icon_img)
    print(
        "Wrote preview.png (256), poster.png (256), and icon.png (32) for "
        f"{PREVIEW_MOD}"
    )
    textures = os.path.join(ROOT, CORE_MOD, "Contents", "mods", CORE_MOD, "42", "media", "textures")
    os.makedirs(textures, exist_ok=True)
    beam().save(os.path.join(textures, "SF_Beam.png"))
    print("Wrote SF_Beam.png (64 x 32)")


if __name__ == "__main__":
    main()
