"""Shared pieces of the mods' art generators (each repo's tools/gen_art.py or tools/art/): the Workshop preview's
title over a dark fade, and writing a mod's three images where the game and its uploader look. Vendored from
pz_modtools by sync.py: edit it there, not here.

    import sys; sys.path.insert(0, "<repo>/tools/common")
    import pzart
    pzart.save(folder, mod, poster, pzart.titled(poster, ("TITLE", "SUBTITLE")), icon)

Each generator draws its own emblem; the sizes are the game's: preview.png exactly 256x256 (the uploader refuses any
other), poster.png 256x256 and icon.png small and square (32 or 64) beside mod.info.
"""
import os

from PIL import Image, ImageDraw, ImageFont

FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
PREVIEW = 256
POSTER = 256


def titled(art, lines, sizes=(22, 14), shade=(4, 5, 8), ink=(240, 240, 244), font=FONT):
    """The poster with its title over a dark fade at the bottom, for the Workshop thumbnail. sizes: the first line's
    point size and the rest's; each line shrinks until it fits the width."""
    img = art.copy()
    w, h = img.size
    fade = Image.linear_gradient("L").resize((w, h // 3))
    img.paste(Image.new("RGBA", fade.size, shade + (255,)), (0, h - fade.height), fade.point(lambda v: v * 0.9))
    d = ImageDraw.Draw(img)
    y = h - 12
    for i in reversed(range(len(lines))):
        size = sizes[min(i, 1)]
        face = ImageFont.truetype(font, size)
        while d.textlength(lines[i], font=face) > w - 20:  # shrink to fit the width
            size -= 1
            face = ImageFont.truetype(font, size)
        y -= face.size + 4
        d.text((w / 2, y), lines[i], font=face, fill=ink, anchor="mt", stroke_width=2, stroke_fill=shade)
    return img


def save(folder, mod, poster, preview, icon, optimize=True):
    """Writes folder/preview.png and the mod's 42/poster.png and 42/icon.png (folder: the mod's Workshop folder, the
    one holding workshop.txt and Contents/). The poster and preview are saved without alpha, the icon with it."""
    if preview.size != (PREVIEW, PREVIEW):
        raise ValueError(f"{mod}'s preview is {preview.size}; the uploader takes {PREVIEW}x{PREVIEW}")
    if poster.size != (POSTER, POSTER):
        raise ValueError(f"{mod}'s poster is {poster.size}, not {POSTER}x{POSTER}")
    if icon.size[0] != icon.size[1] or icon.size[0] > 128:
        raise ValueError(f"{mod}'s icon is {icon.size}; make it small and square")
    info_dir = os.path.join(folder, "Contents", "mods", mod, "42")
    preview.convert("RGB").save(os.path.join(folder, "preview.png"), optimize=optimize)
    poster.convert("RGB").save(os.path.join(info_dir, "poster.png"), optimize=optimize)
    icon.save(os.path.join(info_dir, "icon.png"), optimize=optimize)
