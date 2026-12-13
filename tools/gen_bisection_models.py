#!/usr/bin/env python3
"""Generates Style Framework's bisection 3D meshes, textures, clothing XMLs, GUID table, and item scripts.

    python3 tools/gen_bisection_models.py

Writes (under StyleFramework/Contents/mods/StyleFramework/42/media):
  models_X/StyleFramework/SF_WaistStump.x
  models_X/StyleFramework/SF_SeveredLegs.x
  textures/StyleFramework/SF_WaistStump_Bloody.png
  textures/StyleFramework/SF_WaistStump_Cauterized.png
  textures/StyleFramework/SF_SeveredLegs_Bloody.png
  textures/StyleFramework/SF_SeveredLegs_Cauterized.png
  clothing/clothingItems/SF_Bisected_Waist.xml
  clothing/clothingItems/SF_Bisected_Waist_Cauterized.xml
  fileGuidTable.xml
  scripts/SF_Bisection.txt
"""
import math
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.abspath(__file__))
MEDIA = os.path.join(ROOT, "..", "StyleFramework", "Contents", "mods", "StyleFramework", "42", "media")

GUID_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f01"
GUID_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f02"


def add_elliptical_frustum(verts, uvs, faces, cx, cz, y0, y1, rx0, rz0, rx1, rz1, segs, u_range, v_range,
                           cap_bottom=False, cap_top=False, cap_u=(0.5, 1.0), cap_v=(0.0, 1.0)):
    """Appends an elliptical frustum along Y (PZ up axis in models_X)."""
    base = len(verts)
    u0, u1 = u_range
    v0, v1 = v_range
    for ring_i, (y, rx, rz, v) in enumerate([(y0, rx0, rz0, v0), (y1, rx1, rz1, v1)]):
        for s in range(segs + 1):
            a = 2.0 * math.pi * s / segs
            verts.append((cx + math.cos(a) * rx, y, cz + math.sin(a) * rz))
            uvs.append((u0 + (u1 - u0) * (s / segs), v))
    stride = segs + 1
    for s in range(segs):
        a = base + s
        b = base + s + 1
        c = base + stride + s + 1
        d = base + stride + s
        faces.append((a, c, b))
        faces.append((a, d, c))

    def add_cap(y, rx, rz, flip):
        cu0, cu1 = cap_u
        cv0, cv1 = cap_v
        center = len(verts)
        verts.append((cx, y, cz))
        uvs.append(((cu0 + cu1) * 0.5, (cv0 + cv1) * 0.5))
        ring_start = len(verts)
        for s in range(segs + 1):
            a = 2.0 * math.pi * s / segs
            ca, sa = math.cos(a), math.sin(a)
            verts.append((cx + ca * rx, y, cz + sa * rz))
            uvs.append((cu0 + (cu1 - cu0) * (0.5 + 0.48 * ca), cv0 + (cv1 - cv0) * (0.5 + 0.48 * sa)))
        for s in range(segs):
            i0 = ring_start + s
            i1 = ring_start + s + 1
            if flip:
                faces.append((center, i1, i0))
            else:
                faces.append((center, i0, i1))

    if cap_bottom:
        add_cap(y0, rx0, rz0, flip=True)
    if cap_top:
        add_cap(y1, rx1, rz1, flip=False)


def write_x(path, mesh_name, verts, uvs, faces):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    lines = [
        "xof 0303txt 0032",
        "",
        f"Mesh {mesh_name} {{",
        f" {len(verts)};",
    ]
    for i, (x, y, z) in enumerate(verts):
        sep = ";" if i == len(verts) - 1 else ","
        lines.append(f" {x:.6f};{y:.6f};{z:.6f};{sep}")
    lines.append(f" {len(faces)};")
    for i, (a, b, c) in enumerate(faces):
        sep = ";" if i == len(faces) - 1 else ","
        lines.append(f" 3;{a},{b},{c};{sep}")
    lines.append(" MeshTextureCoords {")
    lines.append(f"  {len(uvs)};")
    for i, (u, v) in enumerate(uvs):
        sep = ";" if i == len(uvs) - 1 else ","
        lines.append(f"  {u:.6f};{v:.6f};{sep}")
    lines.append(" }")
    lines.append("}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def build_waist_stump(path):
    """Short oval waist cap attached to Bip01_Pelvis; hides the open bottom of the masked torso."""
    verts, uvs, faces = [], [], []
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.0, cz=0.0, y0=-0.04, y1=0.05,
        rx0=0.135, rz0=0.095, rx1=0.145, rz1=0.105,
        segs=16, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, "SF_WaistStump", verts, uvs, faces)


def build_severed_legs(path):
    """Static world-debris lower body (pelvis + two legs + boots) with cut waist plane at top."""
    verts, uvs, faces = [], [], []
    # Pelvis block (top cut at y = 0.56)
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.0, cz=0.0, y0=0.40, y1=0.56,
        rx0=0.145, rz0=0.10, rx1=0.14, rz1=0.095,
        segs=14, u_range=(0.0, 0.48), v_range=(0.0, 0.55),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    # Left & right legs + boots
    for side in (-1.0, 1.0):
        lx = side * 0.085
        # Thigh + shin
        add_elliptical_frustum(
            verts, uvs, faces,
            cx=lx, cz=0.0, y0=0.08, y1=0.42,
            rx0=0.052, rz0=0.055, rx1=0.072, rz1=0.075,
            segs=10, u_range=(0.0, 0.48), v_range=(0.0, 0.55),
            cap_bottom=True, cap_top=False, cap_u=(0.0, 0.48), cap_v=(0.55, 1.0),
        )
        # Boot
        add_elliptical_frustum(
            verts, uvs, faces,
            cx=lx, cz=0.025, y0=0.0, y1=0.09,
            rx0=0.055, rz0=0.095, rx1=0.052, rz1=0.060,
            segs=10, u_range=(0.0, 0.48), v_range=(0.60, 1.0),
            cap_bottom=True, cap_top=True, cap_u=(0.0, 0.48), cap_v=(0.60, 1.0),
        )
    write_x(path, "SF_SeveredLegs", verts, uvs, faces)


def paint_textures():
    tex_dir = os.path.join(MEDIA, "textures", "StyleFramework")
    os.makedirs(tex_dir, exist_ok=True)
    size = 128

    for cauterized in (False, True):
        # 1. Waist stump texture: left half = side rim, right half = cut cross-section
        img = Image.new("RGBA", (size, size), (40, 32, 30, 255))
        draw = ImageDraw.Draw(img)
        if cauterized:
            draw.rectangle([0, 0, size // 2, size], fill=(28, 22, 20, 255))
            draw.rectangle([size // 2, 0, size, size], fill=(22, 16, 14, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(28, (255, 110, 24, 255)), (23, (255, 185, 65, 255)),
                           (17, (120, 42, 18, 255)), (11, (30, 20, 18, 255))]:
                draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        else:
            draw.rectangle([0, 0, size // 2, size], fill=(85, 78, 68, 255))
            draw.rectangle([size // 2, 0, size, size], fill=(115, 20, 18, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(26, (140, 22, 20, 255)), (16, (90, 12, 12, 255)), (6, (215, 200, 185, 255))]:
                draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        suffix = "Cauterized" if cauterized else "Bloody"
        img.save(os.path.join(tex_dir, f"SF_WaistStump_{suffix}.png"))

        # 2. Severed legs texture: left-top = trousers, left-bottom = boots, right half = cut top
        legs = Image.new("RGBA", (size, size), (45, 52, 68, 255))
        ldraw = ImageDraw.Draw(legs)
        ldraw.rectangle([0, 0, size // 2, int(size * 0.58)], fill=(48, 56, 72, 255))
        ldraw.rectangle([0, int(size * 0.58), size // 2, size], fill=(32, 26, 22, 255))
        if cauterized:
            ldraw.rectangle([size // 2, 0, size, size], fill=(24, 18, 16, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(28, (255, 110, 24, 255)), (22, (255, 185, 65, 255)),
                           (16, (110, 38, 16, 255)), (10, (28, 18, 16, 255))]:
                ldraw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        else:
            ldraw.rectangle([size // 2, 0, size, size], fill=(115, 20, 18, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(26, (140, 22, 20, 255)), (16, (90, 12, 12, 255)), (6, (215, 200, 185, 255))]:
                ldraw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        legs.save(os.path.join(tex_dir, f"SF_SeveredLegs_{suffix}.png"))


def write_clothing_and_scripts():
    ci_dir = os.path.join(MEDIA, "clothing", "clothingItems")
    os.makedirs(ci_dir, exist_ok=True)
    # CharacterMask.Part indices for lower body:
    # 2=Pelvis, 7=LeftLeg, 8=LeftFoot, 9=RightLeg, 10=RightFoot, 11=Dress, 13=Waist, 14=Belt, 15=Crotch
    masks = "\n".join(f"    <m_Masks>{m}</m_Masks>" for m in (2, 7, 8, 9, 10, 11, 13, 14, 15))
    for name, guid, tex in [
        ("SF_Bisected_Waist", GUID_BLOODY, r"StyleFramework\SF_WaistStump_Bloody"),
        ("SF_Bisected_Waist_Cauterized", GUID_CAUTERIZED, r"StyleFramework\SF_WaistStump_Cauterized"),
    ]:
        xml = f"""<?xml version="1.0" encoding="utf-8"?>
<clothingItem>
    <m_MaleModel>StyleFramework\\SF_WaistStump</m_MaleModel>
    <m_FemaleModel>StyleFramework\\SF_WaistStump</m_FemaleModel>
    <m_GUID>{guid}</m_GUID>
    <m_Static>true</m_Static>
    <m_AllowRandomHue>false</m_AllowRandomHue>
    <m_AllowRandomTint>false</m_AllowRandomTint>
    <m_AttachBone>Bip01_Pelvis</m_AttachBone>
    <m_MasksFolder>none</m_MasksFolder>
    <textureChoices>{tex}</textureChoices>
{masks}
</clothingItem>
"""
        with open(os.path.join(ci_dir, f"{name}.xml"), "w", encoding="utf-8") as f:
            f.write(xml)

    guid_xml = f"""<?xml version="1.0" encoding="utf-8"?>
<fileGuidTable>
    <files>
        <path>media/clothing/clothingItems/SF_Bisected_Waist.xml</path>
        <guid>{GUID_BLOODY}</guid>
    </files>
    <files>
        <path>media/clothing/clothingItems/SF_Bisected_Waist_Cauterized.xml</path>
        <guid>{GUID_CAUTERIZED}</guid>
    </files>
</fileGuidTable>
"""
    with open(os.path.join(MEDIA, "fileGuidTable.xml"), "w", encoding="utf-8") as f:
        f.write(guid_xml)

    scripts_dir = os.path.join(MEDIA, "scripts")
    os.makedirs(scripts_dir, exist_ok=True)
    script = """module StyleFramework
{
    imports { Base }

    item SF_Bisected_Waist
    {
        ItemType = base:Clothing,
        DisplayName = Bisected Waist Stump,
        hidden = true,
        ClothingItem = SF_Bisected_Waist,
        BodyLocation = UnderwearBottom,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Bisected_Waist_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Waist Stump,
        hidden = true,
        ClothingItem = SF_Bisected_Waist_Cauterized,
        BodyLocation = UnderwearBottom,
        Weight = 0,
        CanHaveHoles = false,
    }

    model SF_SeveredLegs_Bloody
    {
        mesh = StyleFramework/SF_SeveredLegs,
        texture = StyleFramework/SF_SeveredLegs_Bloody,
        scale = 1.0,
    }

    model SF_SeveredLegs_Cauterized
    {
        mesh = StyleFramework/SF_SeveredLegs,
        texture = StyleFramework/SF_SeveredLegs_Cauterized,
        scale = 1.0,
    }

    item SF_SeveredLegs
    {
        ItemType = base:Normal,
        DisplayName = Severed Lower Body,
        hidden = true,
        Weight = 20.0,
        Icon = MeatPatty,
        WorldStaticModel = StyleFramework.SF_SeveredLegs_Bloody,
    }

    item SF_SeveredLegs_Cauterized
    {
        ItemType = base:Normal,
        DisplayName = Cauterized Lower Body,
        hidden = true,
        Weight = 20.0,
        Icon = MeatPatty,
        WorldStaticModel = StyleFramework.SF_SeveredLegs_Cauterized,
    }
}
"""
    with open(os.path.join(scripts_dir, "SF_Bisection.txt"), "w", encoding="utf-8") as f:
        f.write(script)


def main():
    models_dir = os.path.join(MEDIA, "models_X", "StyleFramework")
    build_waist_stump(os.path.join(models_dir, "SF_WaistStump.x"))
    build_severed_legs(os.path.join(models_dir, "SF_SeveredLegs.x"))
    paint_textures()
    write_clothing_and_scripts()
    print("Generated StyleFramework bisection assets.")


if __name__ == "__main__":
    main()
