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
        add_cap(y0, rx0, rz0, flip=False)
    if cap_top:
        add_cap(y1, rx1, rz1, flip=False)


def compute_vertex_normals(verts, faces):
    """Area-weighted outward vertex normals for smooth PZ lighting."""
    nx = [0.0] * len(verts)
    ny = [0.0] * len(verts)
    nz = [0.0] * len(verts)
    for a, b, c in faces:
        ax, ay, az = verts[a]
        bx, by, bz = verts[b]
        cx, cy, cz = verts[c]
        ux, uy, uz = bx - ax, by - ay, bz - az
        vx, vy, vz = cx - ax, cy - ay, cz - az
        fx = uy * vz - uz * vy
        fy = uz * vx - ux * vz
        fz = ux * vy - uy * vx
        for idx in (a, b, c):
            nx[idx] += fx
            ny[idx] += fy
            nz[idx] += fz
    norms = []
    for i in range(len(verts)):
        length = math.sqrt(nx[i] * nx[i] + ny[i] * ny[i] + nz[i] * nz[i])
        if length < 1e-8:
            norms.append((0.0, 1.0, 0.0))
        else:
            norms.append((nx[i] / length, ny[i] / length, nz[i] / length))
    return norms


# Inverse bind-pose matrix of Bip01_Spine in PZ's character skeleton (lower torso hem at y = 0.556).
SPINE_OFFSET_MATRIX = (
    "-0.000000,1.000000,-0.000001,0.000000,"
    "0.998192,0.000000,0.060114,0.000000,"
    "0.060114,-0.000001,-0.998192,0.000000,"
    "-0.556411,-0.003000,-0.021048,1.000000"
)


def write_x(path, mesh_name, verts, uvs, faces, skin_bone=None, skin_matrix=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    norms = compute_vertex_normals(verts, faces)
    lines = [
        "xof 0303txt 0032",
        "",
        f"Material {mesh_name}_Material {{",
        " 1.000000;1.000000;1.000000;1.000000;;",
        " 1.000000;",
        " 0.000000;0.000000;0.000000;;",
        " 0.000000;0.000000;0.000000;;",
        "}",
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
    lines.append(" MeshNormals {")
    lines.append(f"  {len(norms)};")
    for i, (x, y, z) in enumerate(norms):
        sep = ";" if i == len(norms) - 1 else ","
        lines.append(f"  {x:.6f};{y:.6f};{z:.6f};{sep}")
    lines.append(f"  {len(faces)};")
    for i, (a, b, c) in enumerate(faces):
        sep = ";" if i == len(faces) - 1 else ","
        lines.append(f"  3;{a},{b},{c};{sep}")
    lines.append(" }")
    lines.append(" MeshMaterialList {")
    lines.append("  1;")
    lines.append(f"  {len(faces)};")
    lines.append(",\n".join("  0" for _ in faces) + ";")
    lines.append(f"  {{ {mesh_name}_Material }}")
    lines.append(" }")
    lines.append(" MeshTextureCoords {")
    lines.append(f"  {len(uvs)};")
    for i, (u, v) in enumerate(uvs):
        sep = ";" if i == len(uvs) - 1 else ","
        lines.append(f"  {u:.6f};{v:.6f};{sep}")
    lines.append(" }")
    if skin_bone and skin_matrix:
        lines.append(" XSkinMeshHeader {")
        lines.append("  1;")
        lines.append("  3;")
        lines.append("  1;")
        lines.append(" }")
        lines.append(" SkinWeights {")
        lines.append(f'  "{skin_bone}";')
        lines.append(f"  {len(verts)};")
        lines.append(",\n".join(f"  {i}" for i in range(len(verts))) + ";")
        lines.append(",\n".join("  1.000000" for _ in range(len(verts))) + ";")
        lines.append(f"  {skin_matrix};;")
        lines.append(" }")
    lines.append("}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def build_waist_stump(path):
    """Skinned waist cap weighted 100% to Bip01_Spine, sized to Bob_Idle.x's exact waist cross-section
    (x=[-0.089, 0.095], z=[-0.043, 0.094], lower torso hem y=0.555..0.625) so the torso is never hollow."""
    verts, uvs, faces = [], [], []
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.003, cz=0.025, y0=0.555, y1=0.625,
        rx0=0.092, rz0=0.068, rx1=0.100, rz1=0.074,
        segs=16, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, "SF_WaistStump", verts, uvs, faces,
            skin_bone="Bip01_Spine", skin_matrix=SPINE_OFFSET_MATRIX)


def build_severed_legs(path):
    """Static world-debris lower body (pelvis + two legs + boots) at human scale, cut waist plane at top."""
    verts, uvs, faces = [], [], []
    # Pelvis block (top cut at y = 0.88)
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.0, cz=0.0, y0=0.64, y1=0.88,
        rx0=0.20, rz0=0.135, rx1=0.19, rz1=0.13,
        segs=14, u_range=(0.0, 0.48), v_range=(0.0, 0.55),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    # Left & right legs + boots
    for side in (-1.0, 1.0):
        lx = side * 0.115
        # Thigh + shin
        add_elliptical_frustum(
            verts, uvs, faces,
            cx=lx, cz=0.0, y0=0.11, y1=0.66,
            rx0=0.068, rz0=0.072, rx1=0.095, rz1=0.10,
            segs=10, u_range=(0.0, 0.48), v_range=(0.0, 0.55),
            cap_bottom=True, cap_top=False, cap_u=(0.0, 0.48), cap_v=(0.55, 1.0),
        )
        # Boot
        add_elliptical_frustum(
            verts, uvs, faces,
            cx=lx, cz=0.035, y0=0.0, y1=0.12,
            rx0=0.072, rz0=0.125, rx1=0.068, rz1=0.078,
            segs=10, u_range=(0.0, 0.48), v_range=(0.60, 1.0),
            cap_bottom=True, cap_top=True, cap_u=(0.0, 0.48), cap_v=(0.60, 1.0),
        )
    write_x(path, "SF_SeveredLegs", verts, uvs, faces)


def paint_textures():
    tex_dir = os.path.join(MEDIA, "textures", "StyleFramework")
    os.makedirs(tex_dir, exist_ok=True)
    size = 128

    for cauterized in (False, True):
        # 1. Waist stump texture: left half = charred side rim, right half = seared cross-section
        img = Image.new("RGBA", (size, size), (28, 24, 22, 255))
        draw = ImageDraw.Draw(img)
        if cauterized:
            draw.rectangle([0, 0, size // 2, size], fill=(22, 18, 17, 255))
            draw.rectangle([size // 2, 0, size, size], fill=(18, 14, 13, 255))
            cx, cy = int(size * 0.75), size // 2
            # Subtle dark-charred center with a thin glowing ember ring
            for r, col in [(26, (62, 26, 14, 255)), (22, (190, 74, 20, 255)),
                           (18, (235, 128, 36, 255)), (14, (45, 22, 16, 255)), (9, (18, 14, 13, 255))]:
                draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        else:
            draw.rectangle([0, 0, size // 2, size], fill=(85, 78, 68, 255))
            draw.rectangle([size // 2, 0, size, size], fill=(105, 18, 16, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(26, (125, 20, 18, 255)), (16, (80, 12, 12, 255)), (5, (205, 190, 175, 255))]:
                draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        suffix = "Cauterized" if cauterized else "Bloody"
        img.save(os.path.join(tex_dir, f"SF_WaistStump_{suffix}.png"))

        # 2. Severed legs texture: neutral light-grey trousers (tinted at runtime to match zombie pants),
        # dark boots, and cut top cross-section
        legs = Image.new("RGBA", (size, size), (195, 195, 198, 255))
        ldraw = ImageDraw.Draw(legs)
        ldraw.rectangle([0, 0, size // 2, int(size * 0.58)], fill=(205, 205, 210, 255))
        ldraw.rectangle([0, int(size * 0.58), size // 2, size], fill=(58, 52, 48, 255))
        if cauterized:
            ldraw.rectangle([size // 2, 0, size, size], fill=(18, 14, 13, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(26, (62, 26, 14, 255)), (22, (190, 74, 20, 255)),
                           (18, (235, 128, 36, 255)), (14, (45, 22, 16, 255)), (9, (18, 14, 13, 255))]:
                ldraw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)
        else:
            ldraw.rectangle([size // 2, 0, size, size], fill=(105, 18, 16, 255))
            cx, cy = int(size * 0.75), size // 2
            for r, col in [(26, (125, 20, 18, 255)), (16, (80, 12, 12, 255)), (5, (205, 190, 175, 255))]:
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
        # Skinned ClothingItem (m_Static=false, weighted to Bip01_Pelvis) so PZ applies <m_Masks>
        # to hide pelvis/legs/feet on both live crawlers and IsoDeadBody corpses without base-texture fallback.
        xml = f"""<?xml version="1.0" encoding="utf-8"?>
<clothingItem>
    <m_MaleModel>StyleFramework\\SF_WaistStump</m_MaleModel>
    <m_FemaleModel>StyleFramework\\SF_WaistStump</m_FemaleModel>
    <m_GUID>{guid}</m_GUID>
    <m_Static>false</m_Static>
    <m_AllowRandomHue>false</m_AllowRandomHue>
    <m_AllowRandomTint>false</m_AllowRandomTint>
    <m_AttachBone></m_AttachBone>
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
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Bisected_Waist_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Waist Stump,
        hidden = true,
        ClothingItem = SF_Bisected_Waist_Cauterized,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    model SF_SeveredLegs_Bloody
    {
        mesh = StyleFramework/SF_SeveredLegs,
        texture = StyleFramework/SF_SeveredLegs_Bloody,
        scale = 0.55,
    }

    model SF_SeveredLegs_Cauterized
    {
        mesh = StyleFramework/SF_SeveredLegs,
        texture = StyleFramework/SF_SeveredLegs_Cauterized,
        scale = 0.55,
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
