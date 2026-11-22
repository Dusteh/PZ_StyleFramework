#!/usr/bin/env python3
"""Paints the Photon Sword patch's art: an ignited photon sword inside the framework's three hand slots.

    python3 -I tools/gen_art.py

Writes, for StyleFrameworkPhotonSword:
  StyleFrameworkPhotonSword/preview.png                          256x256 Workshop thumbnail (the poster, titled)
  .../Contents/mods/StyleFrameworkPhotonSword/42/poster.png      256x256 mod list poster
  .../Contents/mods/StyleFrameworkPhotonSword/42/icon.png        32x32 mod list icon (transparent)

Our own drawing: a white blade (the photon sword's white crystal) with a soft halo, a banded hilt, and behind
it three glowing arc segments -- the framework's three hand slots (main hand, off hand, both hands). Everything
is drawn upright at 4x, turned 45 degrees, and downscaled for clean edges. Needs Pillow and the DejaVu fonts
(for the preview title).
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


def main():
    poster = framed(256)
    preview = pzart.titled(poster, ("STYLE FRAMEWORK", "\u00d7 PHOTON SWORD"), shade=(4, 5, 10),
                           ink=(240, 242, 250))
    pzart.save(os.path.join(ROOT, MOD), MOD, poster, preview, icon())
    print(f"Wrote preview.png (256), poster.png (256), and icon.png (32) for {MOD}")


if __name__ == "__main__":
    main()