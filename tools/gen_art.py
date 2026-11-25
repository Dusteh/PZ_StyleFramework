#!/usr/bin/env python3
"""Paints the art of Style Framework's companion mods: the Photon Sword patch and the Preview mod.

    python3 -I tools/gen_art.py

Writes, for StyleFrameworkPhotonSword and StyleFrameworkPreview (each its own Workshop folder):
  StyleFrameworkPhotonSword/preview.png                          256x256 Workshop thumbnail (the poster, titled)
  .../Contents/mods/StyleFrameworkPhotonSword/42/poster.png      256x256 mod list poster
  .../Contents/mods/StyleFrameworkPhotonSword/42/icon.png        32x32 mod list icon (transparent)

Our own drawing: a white blade (the photon sword's white crystal) with a soft halo, a banded hilt, and behind
it three glowing arc segments -- the framework's three hand slots (main hand, off hand, both hands). Everything
is drawn upright at 4x, turned 45 degrees, and downscaled for clean edges.

The Preview mod's (our own drawing too): the chain editor's preview panel, a dressed character in it (hair,
shirt and trousers: the player, not the game's mannequin) swinging a blade with a glowing swing trail, on a
turntable ring (the preview turns). The same 4x drawing and downscale. Needs Pillow and the DejaVu fonts (for the
preview titles).
"""

import math
import os
import sys

from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "common"))
import pzart  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
MOD = "StyleFrameworkPhotonSword"
SS = 4  # supersampling
COLOR = (225, 235, 250)  # the white crystal's blade
OUTLINE = (8, 10, 18)

# The sword's own silhouette, in meters along the blade (tip up) and radius across it.
POMMEL_Y, EMITTER_Y, TIP_Y = -0.16, 0.12, 1.02
BLADE_RADIUS = 0.016
PROFILE = [(-0.160, 0.014), (-0.155, 0.021), (-0.140, 0.023), (-0.050, 0.021), (0.055, 0.021),
           (0.060, 0.025), (0.090, 0.025), (0.095, 0.022), (0.120, 0.022)]


def mix(a, b, t):
    return tuple(int(x + (y - x) * t) for x, y in zip(a, b))


def render_sword(size, radial, glow, fill=0.8):
    """The sword upright on a transparent square canvas size*SS wide, then turned 45 degrees so the tip
    points to the top right. radial widens hilt and blade; glow scales the blade's halo."""
    side = size * SS
    k = fill * side * math.sqrt(2) / (TIP_Y - POMMEL_Y)  # px per meter along the blade
    mid = (POMMEL_Y + TIP_Y) / 2
    big = int(side * math.sqrt(2)) + 2  # room to turn without clipping
    cx = big / 2

    def row(y):
        return big / 2 - (y - mid) * k

    def across(r):
        return r * k * radial

    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))

    # Blade: a soft halo in the blade color, the blade itself lifted toward white, and a white core.
    blade_w = across(BLADE_RADIUS) * 2
    top, bottom = row(TIP_Y) + blade_w / 2, row(EMITTER_Y)

    def capsule(draw, width, fill_color):
        draw.line([(cx, top), (cx, bottom)], fill=fill_color, width=int(width))
        draw.ellipse([cx - width / 2, top - width / 2, cx + width / 2, top + width / 2], fill=fill_color)

    for width, blur, alpha in ((3.2, 0.9, 150), (1.9, 0.45, 210), (1.25, 0.18, 255)):
        halo = Image.new("RGBA", img.size, COLOR + (0,))
        mask = Image.new("L", img.size, 0)
        capsule(ImageDraw.Draw(mask), blade_w * width * glow, alpha)
        mask = mask.filter(ImageFilter.GaussianBlur(blade_w * blur * glow))
        halo.putalpha(mask)
        img = Image.alpha_composite(img, halo)
    draw = ImageDraw.Draw(img)
    capsule(draw, blade_w, mix(COLOR, (255, 255, 255), 0.45) + (255,))
    capsule(draw, blade_w * 0.5, (255, 255, 255, 255))

    # Hilt: the silhouette outlined, filled with paint bands, shaded round.
    outline_pts = [(cx + across(r), row(y)) for y, r in PROFILE]
    outline_pts += [(cx - across(r), row(y)) for y, r in reversed(PROFILE)]
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).polygon(outline_pts, fill=255)
    edge = max(3, int(across(0.0035)))
    ring = mask.filter(ImageFilter.MaxFilter(edge * 2 + 1))
    img.paste(Image.new("RGBA", img.size, OUTLINE + (255,)), (0, 0), ring)

    paint = Image.new("RGBA", img.size, (0, 0, 0, 255))
    pd = ImageDraw.Draw(paint)
    wide = across(0.03)

    def band(y0, y1, c, x0=-wide, x1=wide):
        pd.rectangle([cx + x0, row(y1), cx + x1, row(y0)], fill=c)

    band(POMMEL_Y, -0.140, (78, 80, 88))  # pommel steel
    band(-0.140, 0.055, (26, 26, 30))  # rubber grip
    y = -0.135
    while y < 0.050:
        band(y + 0.004, y + 0.009, (58, 58, 64))  # grip ridges
        y += 0.014
    band(0.055, 0.095, (166, 169, 176))  # body
    band(0.062, 0.064, (60, 60, 66))  # seam
    band(0.068, 0.088, (34, 34, 40), -across(0.008), across(0.008))  # control plate
    band(0.073, 0.083, (200, 35, 35), -across(0.004), across(0.004))  # activation button
    band(0.095, EMITTER_Y, (206, 208, 214))  # emitter shroud
    for i in range(-2, 3):
        x = across(0.0062) * i
        band(0.100, 0.115, (40, 40, 46), x - across(0.0016), x + across(0.0016))  # vent slots

    shade = Image.new("RGBA", img.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(shade)
    for (y0, r0), (y1, r1) in zip(PROFILE, PROFILE[1:]):
        if y0 == y1:
            continue
        sd.polygon([(cx - across(r0) * 0.62, row(y0)), (cx - across(r0) * 0.28, row(y0)),
                    (cx - across(r1) * 0.28, row(y1)), (cx - across(r1) * 0.62, row(y1))],
                   fill=(255, 255, 255, 70))
        sd.polygon([(cx + across(r0) * 0.45, row(y0)), (cx + across(r0), row(y0)),
                    (cx + across(r1), row(y1)), (cx + across(r1) * 0.45, row(y1))],
                   fill=(0, 0, 0, 95))
    paint = Image.alpha_composite(paint, shade)
    img.paste(paint, (0, 0), mask)

    # A bloom where the blade leaves the emitter.
    bloom = Image.new("RGBA", img.size, (255, 255, 255, 0))
    bm = Image.new("L", img.size, 0)
    r = blade_w * 1.1 * glow
    ImageDraw.Draw(bm).ellipse([cx - r, bottom - r, cx + r, bottom + r], fill=150)
    bloom.putalpha(bm.filter(ImageFilter.GaussianBlur(r * 0.7)))
    img = Image.alpha_composite(img, bloom)

    img = img.rotate(-45, resample=Image.BICUBIC)
    off = (big - side) // 2
    return img.crop((off, off, off + side, off + side))


def background(size):
    """Deep navy, lighter at the center, tinted toward the blade color."""
    side = size * SS
    grad = Image.radial_gradient("L").resize((side, side), Image.BICUBIC)  # 0 center, 255 edge
    inner = mix((22, 28, 52), COLOR, 0.18)
    outer = (5, 6, 12)
    return Image.composite(Image.new("RGBA", (side, side), outer + (255,)),
                           Image.new("RGBA", (side, side), inner + (255,)), grad)


def slots(img, side):
    """The framework's three hand slots: three glowing arc segments of one ring round the sword."""
    cx = cy = side / 2
    radius = side * 0.40
    for i in range(3):
        start = 90 + i * 120 + 12
        end = 90 + (i + 1) * 120 - 12
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(layer).arc([cx - radius, cy - radius, cx + radius, cy + radius], start, end,
                                  fill=mix(COLOR, (255, 255, 255), 0.3) + (200,), width=int(side * 0.016))
        halo = Image.new("RGBA", img.size, COLOR + (0,))
        halo.putalpha(layer.getchannel("A").filter(ImageFilter.GaussianBlur(side * 0.014)))
        img.alpha_composite(halo)
        img.alpha_composite(layer)


def framed(size):
    img = background(size)
    slots(img, size * SS)
    img = Image.alpha_composite(img, render_sword(size, radial=1.9, glow=1.0))
    return img.resize((size, size), Image.LANCZOS)


def icon():
    # Chunkier and with a tighter halo than the poster, so it reads at 32 pixels.
    return render_sword(32, radial=3.2, glow=0.55, fill=0.86).resize((32, 32), Image.LANCZOS)


# The Preview mod --------------------------------------------------------------------------------------------

PREVIEW_MOD = "StyleFrameworkPreview"
PV_BG_INNER, PV_BG_OUTER = (28, 46, 58), (5, 9, 13)
PV_FRAME = (150, 200, 215)
PV_TRAIL = (150, 225, 255)
SKIN, HAIR = (226, 186, 148), (52, 36, 26)
SHIRT, SHIRT_DARK = (196, 92, 54), (140, 60, 36)
PANTS, BOOTS = (54, 62, 86), (30, 26, 24)
STEEL = (232, 238, 246)
INK = (8, 10, 14)

# The figure, in a unit square (y down): a two-handed swing coming down from over the right shoulder.
FIGURE = {
    "head": (0.475, 0.235, 0.058),
    "torso": [(0.405, 0.330), (0.560, 0.322), (0.540, 0.520), (0.430, 0.524)],
    "leg_l": [(0.448, 0.515), (0.395, 0.640), (0.355, 0.760)],
    "leg_r": [(0.520, 0.515), (0.575, 0.635), (0.620, 0.755)],
    "arm_back": [(0.420, 0.345), (0.505, 0.300), (0.640, 0.265)],
    "arm_front": [(0.545, 0.340), (0.615, 0.320), (0.650, 0.270)],
    "blade": [(0.645, 0.268), (0.835, 0.115)],
    "turntable": (0.488, 0.765, 0.215, 0.050),
    "trail": (0.505, 0.400, 0.345, -52, 58),  # center, radius, from and to (degrees, clockwise from 3 o'clock)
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


def render_figure(side, chunky=1.0, frame=True, trail=True, turntable=True):
    """The preview panel and the swinging figure on a transparent canvas side pixels wide."""
    img = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    unit = side
    line = side * 0.011 * chunky

    if frame:
        layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(layer).rounded_rectangle([side * 0.13, side * 0.07, side * 0.87, side * 0.86],
                                                radius=side * 0.05, outline=PV_FRAME + (150,), width=int(line))
        _glow(img, layer, side * 0.01, PV_FRAME)

    if turntable:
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
        d.polygon([(tip[0] - s * 0.2, tip[1] - s * 0.9), (tip[0] + s * 0.25, tip[1] + s * 0.75),
                   (tip[0] - s * 1.1, tip[1] + s * 0.15)], fill=PV_FRAME + (230,))
        _glow(img, layer, side * 0.008, PV_FRAME)

    if trail:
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
            d.arc(box, start, end, fill=PV_TRAIL + (int(210 * (1 - t) ** 1.4) + 20,), width=max(1, int(width)))
        _glow(img, layer, side * 0.02, PV_TRAIL)

    d = ImageDraw.Draw(img)
    limb = side * 0.052 * chunky
    # Back to front: the far leg and arm, the body, the near leg, the blade, the near arm, the head.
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
        d.ellipse([x - w, y - w * 0.45, x + w, y + w * 0.55], fill=BOOTS, outline=INK, width=int(line))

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
        bd.line([(gx - nx / n * g, gy - ny / n * g), (gx + nx / n * g, gy + ny / n * g)], fill=INK + (255,),
                width=int(bw * 1.1))
    _glow(img, blade, side * 0.012, STEEL)
    d = ImageDraw.Draw(img)

    _limb(d, side, FIGURE["arm_front"], limb * 0.86, SHIRT, line)
    hx, hy = _px(side, FIGURE["arm_front"][-1])
    hw = limb * 0.5
    d.ellipse([hx - hw, hy - hw, hx + hw, hy + hw], fill=SKIN, outline=INK, width=int(line))

    hx, hy, hr = FIGURE["head"]
    x, y, r = hx * unit, hy * unit, hr * unit * chunky ** 0.5
    d.ellipse([x - r - line, y - r - line, x + r + line, y + r + line], fill=INK)
    d.ellipse([x - r, y - r, x + r, y + r], fill=SKIN)
    d.chord([x - r, y - r, x + r, y + r * 0.9], 180, 360, fill=HAIR)  # hair: the head's top half
    d.ellipse([x - r * 1.02, y - r * 1.05, x + r * 0.75, y - r * 0.05], fill=HAIR)
    return img


def preview_background(side):
    grad = Image.radial_gradient("L").resize((side, side), Image.BICUBIC)
    return Image.composite(Image.new("RGBA", (side, side), PV_BG_OUTER + (255,)),
                           Image.new("RGBA", (side, side), PV_BG_INNER + (255,)), grad)


def preview_art():
    side = 256 * SS
    img = preview_background(side)
    img.alpha_composite(render_figure(side))
    poster = img.resize((256, 256), Image.LANCZOS)
    preview = pzart.titled(poster, ("STYLE FRAMEWORK", "PREVIEW"), shade=(3, 6, 9), ink=(238, 244, 248))
    # The icon: the figure, its blade and trail, chunkier, no panel or turntable, so it reads at 32 pixels.
    icon = render_figure(32 * SS * 2, chunky=1.6, frame=False, turntable=False)
    icon = icon.crop((int(icon.width * 0.12), int(icon.height * 0.02), int(icon.width * 0.92),
                      int(icon.height * 0.82))).resize((32, 32), Image.LANCZOS)
    return poster, preview, icon


def main():
    poster = framed(256)
    preview = pzart.titled(poster, ("STYLE FRAMEWORK", "\u00d7 PHOTON SWORD"), shade=(4, 5, 10),
                           ink=(240, 242, 250))
    pzart.save(os.path.join(ROOT, MOD), MOD, poster, preview, icon())
    print(f"Wrote preview.png (256), poster.png (256), and icon.png (32) for {MOD}")
    poster, preview, icon_img = preview_art()
    pzart.save(os.path.join(ROOT, PREVIEW_MOD), PREVIEW_MOD, poster, preview, icon_img)
    print(f"Wrote preview.png (256), poster.png (256), and icon.png (32) for {PREVIEW_MOD}")


if __name__ == "__main__":
    main()