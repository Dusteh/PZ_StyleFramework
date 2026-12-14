#!/usr/bin/env python3
"""Generates Style Framework's bisection 3D meshes, textures, clothing XMLs, GUID table, and item scripts.

    python3 tools/gen_bisection_models.py

Writes (under StyleFramework/Contents/mods/StyleFramework/42/media):
  models_X/StyleFramework/SF_WaistStump.x
  models_X/StyleFramework/SF_LowerStump.x
  textures/StyleFramework/SF_WaistStump_Bloody.png
  textures/StyleFramework/SF_WaistStump_Cauterized.png
  clothing/clothingItems/SF_Bisected_Waist.xml
  clothing/clothingItems/SF_Bisected_Waist_Cauterized.xml
  clothing/clothingItems/SF_Bisected_Lower.xml
  clothing/clothingItems/SF_Bisected_Lower_Cauterized.xml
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
GUID_LOWER_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f03"
GUID_LOWER_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f04"
GUID_NECK_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f05"
GUID_NECK_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f06"
GUID_HEAD_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f07"
GUID_HEAD_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f08"
GUID_ARM_L_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f09"
GUID_ARM_L_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f0a"
GUID_ARM_R_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f0b"
GUID_ARM_R_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f0c"
GUID_LEG_L_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f0d"
GUID_LEG_L_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f0e"
GUID_LEG_R_BLOODY = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f0f"
GUID_LEG_R_CAUTERIZED = "6b41c7d2-8e9a-4f13-b205-9a1e3c4d5f10"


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
        add_cap(y1, rx1, rz1, flip=True)


def add_elliptical_frustum_x(verts, uvs, faces, x0, x1, cy, cz, ry0, rz0, ry1, rz1, segs, u_range, v_range,
                             cap_u=(0.52, 1.0), cap_v=(0.0, 1.0)):
    """Appends an elliptical frustum along X (arm axis in PZ bind pose) with double-sided end caps."""
    base = len(verts)
    u0, u1 = u_range
    v0, v1 = v_range
    for x, ry, rz, v in [(x0, ry0, rz0, v0), (x1, ry1, rz1, v1)]:
        for s in range(segs + 1):
            a = 2.0 * math.pi * s / segs
            verts.append((x, cy + math.cos(a) * ry, cz + math.sin(a) * rz))
            uvs.append((u0 + (u1 - u0) * (s / segs), v))
    stride = segs + 1
    for s in range(segs):
        a = base + s
        b = base + s + 1
        c = base + stride + s + 1
        d = base + stride + s
        faces.append((a, c, b))
        faces.append((a, d, c))

    def add_cap_x(x, ry, rz, flip):
        cu0, cu1 = cap_u
        cv0, cv1 = cap_v
        center = len(verts)
        verts.append((x, cy, cz))
        uvs.append(((cu0 + cu1) * 0.5, (cv0 + cv1) * 0.5))
        ring_start = len(verts)
        for s in range(segs + 1):
            a = 2.0 * math.pi * s / segs
            ca, sa = math.cos(a), math.sin(a)
            verts.append((x, cy + ca * ry, cz + sa * rz))
            uvs.append((cu0 + (cu1 - cu0) * (0.5 + 0.48 * ca), cv0 + (cv1 - cv0) * (0.5 + 0.48 * sa)))
        for s in range(segs):
            i0 = ring_start + s
            i1 = ring_start + s + 1
            faces.append((center, i1, i0) if flip else (center, i0, i1))

    for x, ry, rz in ((x0, ry0, rz0), (x1, ry1, rz1)):
        add_cap_x(x, ry, rz, flip=True)
        add_cap_x(x, ry, rz, flip=False)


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

# Inverse bind-pose matrix of Bip01_Pelvis in PZ's character skeleton (pelvis bounds y = 0.443..0.619).
PELVIS_OFFSET_MATRIX = (
    "-0.000001,1.000000,0.000003,0.000000,"
    "1.000000,0.000001,0.000000,0.000000,"
    "-0.000000,0.000003,-1.000000,0.000000,"
    "-0.505041,-0.003001,0.012353,1.000000"
)

# Inverse bind-pose matrix of Bip01_Neck in PZ's character skeleton (neck bounds y = 0.815..0.837).
NECK_OFFSET_MATRIX = (
    "0.000000,1.000000,-0.000001,0.000000,"
    "0.968422,-0.000001,-0.249315,0.000000,"
    "-0.249315,-0.000001,-0.968422,0.000000,"
    "-0.757289,0.000001,0.235275,1.000000"
)

# Inverse bind-pose matrix of Bip01_Head in PZ's character skeleton (head bounds y = 0.815..0.968).
HEAD_OFFSET_MATRIX = (
    "0.000000,1.000000,-0.000001,0.000000,"
    "1.000000,-0.000000,0.000001,0.000000,"
    "0.000001,-0.000001,-1.000000,0.000000,"
    "-0.824644,0.000000,0.030645,1.000000"
)

# Inverse bind-pose matrices of upper arms and thighs (copied verbatim from FemaleBody.x).
ARM_L_OFFSET_MATRIX = (
    "0.993964,0.068098,-0.086020,0.000000,"
    "-0.058860,0.992654,0.105705,0.000000,"
    "0.092586,-0.100004,0.990670,0.000000,"
    "-0.047079,-0.764089,-0.112115,1.000000"
)
ARM_R_OFFSET_MATRIX = (
    "-0.993964,0.068098,0.086017,0.000000,"
    "-0.058860,-0.992654,0.105705,0.000000,"
    "0.092583,0.100004,0.990670,0.000000,"
    "-0.047078,0.764089,-0.112115,1.000000"
)
LEG_L_OFFSET_MATRIX = (
    "0.115781,-0.993257,0.005905,0.000000,"
    "-0.991969,-0.115932,-0.050572,0.000000,"
    "0.050916,-0.000002,-0.998703,0.000000,"
    "0.494046,0.113412,0.037408,1.000000"
)
LEG_R_OFFSET_MATRIX = (
    "-0.115782,-0.993257,-0.005902,0.000000,"
    "-0.991969,0.115932,-0.050572,0.000000,"
    "0.050915,-0.000001,-0.998703,0.000000,"
    "0.494046,-0.113412,0.037408,1.000000"
)


# Minimal DirectX .x templates + PZ character bone hierarchy (copied verbatim from FemaleBody.x)
# so Assimp parses SkinWeights and binds Bip01_Pelvis / Bip01_Spine instead of falling back to root bone 0.
SKIN_TEMPLATES = """template Matrix4x4 {
 <f6f23f45-7686-11cf-8f52-0040333594a3>
 array FLOAT matrix[16];
}

template XSkinMeshHeader {
 <3cf169ce-ff7c-44ab-93c0-f78f62d172e2>
 WORD nMaxSkinWeightsPerVertex;
 WORD nMaxSkinWeightsPerFace;
 WORD nBones;
}

template SkinWeights {
 <6f0d123b-bad2-4167-a0d0-80224f25fabb>
 STRING transformNodeName;
 DWORD nWeights;
 array DWORD vertexIndices[nWeights];
 array FLOAT weights[nWeights];
 Matrix4x4 matrixOffset;
}

Frame Dummy01 {
 FrameTransformMatrix {
  1.000000,0.000000,0.000000,0.000000,0.000000,-0.000000,-1.000000,0.000000,0.000000,1.000000,-0.000000,0.000000,0.000000,0.000000,0.000000,1.000000;;
 }
 Frame Bip01 {
  FrameTransformMatrix {
   -0.087155,0.982405,-0.165183,0.000000,-0.000001,0.165814,0.986157,0.000000,0.996195,0.085949,-0.014450,0.000000,-0.010000,-0.012284,0.490453,1.000000;;
  }
  Frame Bip01_Pelvis {
   FrameTransformMatrix {
    0.000000,1.000000,-0.000001,0.000000,-0.000001,0.000001,1.000000,0.000000,1.000000,0.000000,0.000001,0.000000,0.000000,0.000000,0.000000,1.000000;;
   }
   Frame Bip01_Spine {
    FrameTransformMatrix {
     0.984686,0.000002,-0.174337,0.000000,-0.000001,1.000000,0.000004,0.000000,0.174337,-0.000004,0.984686,0.000000,0.051619,0.000000,-0.000083,1.000000;;
    }
    Frame Bip01_Spine1 {
     FrameTransformMatrix {
      0.997819,0.052687,0.039774,0.000000,-0.044862,0.983198,-0.176942,0.000000,-0.048428,0.174771,0.983417,0.000000,0.106484,-0.000015,-0.000083,1.000000;;
     }
     Frame Bip01_Neck {
      FrameTransformMatrix {
       0.966067,-0.020835,0.257451,0.000000,0.025191,0.999590,-0.013632,0.000000,-0.257061,0.019655,0.966195,0.000000,0.130511,-0.000001,0.004626,1.000000;;
      }
      Frame Bip01_Head {
       FrameTransformMatrix {
        0.989321,-0.051753,-0.136255,0.000000,0.064251,0.993958,0.088989,0.000000,0.130826,-0.096793,0.986669,0.000000,0.033674,-0.000000,0.000000,1.000000;;
       }
      }
      Frame Bip01_L_Clavicle {
       FrameTransformMatrix {
        -0.205975,0.976135,0.068811,0.000000,0.943873,0.216738,-0.249254,0.000000,-0.258220,0.013609,-0.965990,0.000000,-0.024734,0.015166,0.002017,1.000000;;
       }
       Frame Bip01_L_UpperArm {
        FrameTransformMatrix {
         0.385871,-0.777669,0.496320,0.000000,0.922466,0.332598,-0.196046,0.000000,-0.012616,0.533487,0.845714,0.000000,0.073469,0.000000,-0.000000,1.000000;;
        }
       }
      }
      Frame Bip01_R_Clavicle {
       FrameTransformMatrix {
        -0.028509,-0.999573,-0.006461,0.000000,-0.965665,0.025871,0.258498,0.000000,-0.258220,0.013609,-0.965990,0.000000,-0.024080,-0.016250,0.001399,1.000000;;
       }
       Frame Bip01_R_UpperArm {
        FrameTransformMatrix {
         0.221390,0.975047,0.016433,0.000000,-0.974986,0.221654,-0.016512,0.000000,-0.019742,-0.012366,0.999728,0.000000,0.073469,0.000000,-0.000000,1.000000;;
        }
       }
      }
     }
    }
   }
   Frame Bip01_L_Thigh {
    FrameTransformMatrix {
     -0.888504,0.030427,0.457858,0.000000,-0.032107,-0.999476,0.004114,0.000000,0.457744,-0.011045,0.889016,0.000000,-0.050843,0.055225,-0.008917,1.000000;;
    }
   }
   Frame Bip01_R_Thigh {
    FrameTransformMatrix {
     -0.996965,0.030321,-0.071704,0.000000,-0.029454,-0.999480,-0.013113,0.000000,-0.072065,-0.010961,0.997340,0.000000,-0.050843,-0.055225,-0.008917,1.000000;;
    }
   }
  }
 }
}
"""


def write_x(path, mesh_name, verts, uvs, faces, skin_bone=None, skin_matrix=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    norms = compute_vertex_normals(verts, faces)
    skinned = bool(skin_bone and skin_matrix)
    lines = [
        "xof 0303txt 0032",
        "",
    ]
    if skinned:
        lines.append(SKIN_TEMPLATES)
    lines += [
        f"Material {mesh_name}_Material {{",
        " 1.000000;1.000000;1.000000;1.000000;;",
        " 1.000000;",
        " 0.000000;0.000000;0.000000;;",
        " 0.000000;0.000000;0.000000;;",
        "}",
        "",
    ]
    if skinned:
        lines += [
            f"Frame {mesh_name}_Frame {{",
            " FrameTransformMatrix {",
            "  1.000000,0.000000,0.000000,0.000000,0.000000,1.000000,0.000000,0.000000,0.000000,0.000000,1.000000,0.000000,0.000000,0.000000,0.000000,1.000000;;",
            " }",
        ]
    lines += [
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
    if skinned:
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
    if skinned:
        lines.append("}")
    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")


def build_waist_stump(path):
    """Thin skinned waist seam weighted 100% to Bip01_Spine (y=0.560..0.572) flush against the torso/shirt hem."""
    verts, uvs, faces = [], [], []
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.003, cz=0.025, y0=0.560, y1=0.572,
        rx0=0.086, rz0=0.062, rx1=0.088, rz1=0.064,
        segs=16, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, "SF_WaistStump", verts, uvs, faces,
            skin_bone="Bip01_Spine", skin_matrix=SPINE_OFFSET_MATRIX)


def build_lower_stump(path):
    """Thin skinned pelvis seam weighted 100% to Bip01_Pelvis (y=0.528..0.540) capping the lower half's cut."""
    verts, uvs, faces = [], [], []
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.003, cz=0.025, y0=0.528, y1=0.540,
        rx0=0.088, rz0=0.064, rx1=0.086, rz1=0.062,
        segs=16, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, "SF_LowerStump", verts, uvs, faces,
            skin_bone="Bip01_Pelvis", skin_matrix=PELVIS_OFFSET_MATRIX)


def build_neck_stump(path):
    """Thin skinned neck seam weighted 100% to Bip01_Neck (y=0.812..0.822) capping a decapitated body."""
    verts, uvs, faces = [], [], []
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.000, cz=0.035, y0=0.812, y1=0.822,
        rx0=0.035, rz0=0.031, rx1=0.033, rz1=0.029,
        segs=14, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, "SF_NeckStump", verts, uvs, faces,
            skin_bone="Bip01_Neck", skin_matrix=NECK_OFFSET_MATRIX)


def build_head_stump(path):
    """Thin skinned neck-base seam weighted 100% to Bip01_Head (y=0.815..0.825) capping a severed head."""
    verts, uvs, faces = [], [], []
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=0.000, cz=0.035, y0=0.815, y1=0.825,
        rx0=0.033, rz0=0.029, rx1=0.035, rz1=0.031,
        segs=14, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, "SF_HeadStump", verts, uvs, faces,
            skin_bone="Bip01_Head", skin_matrix=HEAD_OFFSET_MATRIX)


def build_arm_stump(path, side):
    """Thin skinned shoulder seam weighted 100% to Bip01_{L|R}_UpperArm."""
    verts, uvs, faces = [], [], []
    if side == "L":
        x0, x1 = 0.088, 0.098
        bone, mat = "Bip01_L_UpperArm", ARM_L_OFFSET_MATRIX
    else:
        x0, x1 = -0.098, -0.088
        bone, mat = "Bip01_R_UpperArm", ARM_R_OFFSET_MATRIX
    add_elliptical_frustum_x(
        verts, uvs, faces,
        x0=x0, x1=x1, cy=0.769, cz=0.044,
        ry0=0.032, rz0=0.032, ry1=0.032, rz1=0.032,
        segs=12, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
    )
    write_x(path, f"SF_ArmStump_{side}", verts, uvs, faces, skin_bone=bone, skin_matrix=mat)


def build_leg_stump(path, side):
    """Thin skinned upper-thigh seam weighted 100% to Bip01_{L|R}_Thigh."""
    verts, uvs, faces = [], [], []
    cx = 0.055 if side == "L" else -0.055
    bone = f"Bip01_{side}_Thigh"
    mat = LEG_L_OFFSET_MATRIX if side == "L" else LEG_R_OFFSET_MATRIX
    add_elliptical_frustum(
        verts, uvs, faces,
        cx=cx, cz=0.034, y0=0.480, y1=0.490,
        rx0=0.048, rz0=0.048, rx1=0.048, rz1=0.048,
        segs=14, u_range=(0.0, 0.48), v_range=(0.0, 1.0),
        cap_bottom=True, cap_top=True, cap_u=(0.52, 1.0), cap_v=(0.0, 1.0),
    )
    write_x(path, f"SF_LegStump_{side}", verts, uvs, faces, skin_bone=bone, skin_matrix=mat)


def paint_textures():
    tex_dir = os.path.join(MEDIA, "textures", "StyleFramework")
    os.makedirs(tex_dir, exist_ok=True)
    size = 128

    for cauterized in (False, True):
        # Waist stump texture (shared by SF_WaistStump and SF_LowerStump):
        # left half = charred/flesh side rim, right half = seared/bloody cross-section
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


def write_clothing_and_scripts():
    ci_dir = os.path.join(MEDIA, "clothing", "clothingItems")
    os.makedirs(ci_dir, exist_ok=True)
    # CharacterMask.Part indices:
    # Lower body (hidden on crawling upper half; keep 13=Waist visible so the torso never looks hollow):
    #   2=Pelvis, 7=LeftLeg, 8=LeftFoot, 9=RightLeg, 10=RightFoot, 11=Dress, 14=Belt, 15=Crotch
    lower_masks = "\n".join(f"    <m_Masks>{m}</m_Masks>" for m in (2, 7, 8, 9, 10, 11, 14, 15))
    # Upper body (hidden on severed lower-half IsoDeadBody):
    #   0=Head, 1=Torso, 3=LeftArm, 4=LeftHand, 5=RightArm, 6=RightHand, 12=Chest
    upper_masks = "\n".join(f"    <m_Masks>{m}</m_Masks>" for m in (0, 1, 3, 4, 5, 6, 12))
    # Head only (hidden on decapitated body): 0=Head
    head_mask = "    <m_Masks>0</m_Masks>"
    # Everything except head (hidden on living/severed head): 1..15
    body_only_masks = "\n".join(f"    <m_Masks>{m}</m_Masks>" for m in range(1, 16))
    # Individual limb masks:
    arm_l_masks = "    <m_Masks>3</m_Masks>\n    <m_Masks>4</m_Masks>"
    arm_r_masks = "    <m_Masks>5</m_Masks>\n    <m_Masks>6</m_Masks>"
    leg_l_masks = "    <m_Masks>7</m_Masks>\n    <m_Masks>8</m_Masks>"
    leg_r_masks = "    <m_Masks>9</m_Masks>\n    <m_Masks>10</m_Masks>"

    items = [
        ("SF_Bisected_Waist", GUID_BLOODY, r"StyleFramework\SF_WaistStump",
         r"StyleFramework\SF_WaistStump_Bloody", lower_masks),
        ("SF_Bisected_Waist_Cauterized", GUID_CAUTERIZED, r"StyleFramework\SF_WaistStump",
         r"StyleFramework\SF_WaistStump_Cauterized", lower_masks),
        ("SF_Bisected_Lower", GUID_LOWER_BLOODY, r"StyleFramework\SF_LowerStump",
         r"StyleFramework\SF_WaistStump_Bloody", upper_masks),
        ("SF_Bisected_Lower_Cauterized", GUID_LOWER_CAUTERIZED, r"StyleFramework\SF_LowerStump",
         r"StyleFramework\SF_WaistStump_Cauterized", upper_masks),
        ("SF_Decapitated_Neck", GUID_NECK_BLOODY, r"StyleFramework\SF_NeckStump",
         r"StyleFramework\SF_WaistStump_Bloody", head_mask),
        ("SF_Decapitated_Neck_Cauterized", GUID_NECK_CAUTERIZED, r"StyleFramework\SF_NeckStump",
         r"StyleFramework\SF_WaistStump_Cauterized", head_mask),
        ("SF_Severed_Head", GUID_HEAD_BLOODY, r"StyleFramework\SF_HeadStump",
         r"StyleFramework\SF_WaistStump_Bloody", body_only_masks),
        ("SF_Severed_Head_Cauterized", GUID_HEAD_CAUTERIZED, r"StyleFramework\SF_HeadStump",
         r"StyleFramework\SF_WaistStump_Cauterized", body_only_masks),
        ("SF_Severed_Arm_L", GUID_ARM_L_BLOODY, r"StyleFramework\SF_ArmStump_L",
         r"StyleFramework\SF_WaistStump_Bloody", arm_l_masks),
        ("SF_Severed_Arm_L_Cauterized", GUID_ARM_L_CAUTERIZED, r"StyleFramework\SF_ArmStump_L",
         r"StyleFramework\SF_WaistStump_Cauterized", arm_l_masks),
        ("SF_Severed_Arm_R", GUID_ARM_R_BLOODY, r"StyleFramework\SF_ArmStump_R",
         r"StyleFramework\SF_WaistStump_Bloody", arm_r_masks),
        ("SF_Severed_Arm_R_Cauterized", GUID_ARM_R_CAUTERIZED, r"StyleFramework\SF_ArmStump_R",
         r"StyleFramework\SF_WaistStump_Cauterized", arm_r_masks),
        ("SF_Severed_Leg_L", GUID_LEG_L_BLOODY, r"StyleFramework\SF_LegStump_L",
         r"StyleFramework\SF_WaistStump_Bloody", leg_l_masks),
        ("SF_Severed_Leg_L_Cauterized", GUID_LEG_L_CAUTERIZED, r"StyleFramework\SF_LegStump_L",
         r"StyleFramework\SF_WaistStump_Cauterized", leg_l_masks),
        ("SF_Severed_Leg_R", GUID_LEG_R_BLOODY, r"StyleFramework\SF_LegStump_R",
         r"StyleFramework\SF_WaistStump_Bloody", leg_r_masks),
        ("SF_Severed_Leg_R_Cauterized", GUID_LEG_R_CAUTERIZED, r"StyleFramework\SF_LegStump_R",
         r"StyleFramework\SF_WaistStump_Cauterized", leg_r_masks),
    ]
    for name, guid, model, tex, masks in items:
        # Skinned ClothingItem (m_Static=false) so PZ applies <m_Masks> on both live crawlers and IsoDeadBody corpses.
        xml = f"""<?xml version="1.0" encoding="utf-8"?>
<clothingItem>
    <m_MaleModel>{model}</m_MaleModel>
    <m_FemaleModel>{model}</m_FemaleModel>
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

    guid_entries = "\n".join(
        f"""    <files>
        <path>media/clothing/clothingItems/{name}.xml</path>
        <guid>{guid}</guid>
    </files>"""
        for name, guid, _, _, _ in items
    )
    guid_xml = f"""<?xml version="1.0" encoding="utf-8"?>
<fileGuidTable>
{guid_entries}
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

    item SF_Bisected_Lower
    {
        ItemType = base:Clothing,
        DisplayName = Bisected Lower Stump,
        hidden = true,
        ClothingItem = SF_Bisected_Lower,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Bisected_Lower_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Lower Stump,
        hidden = true,
        ClothingItem = SF_Bisected_Lower_Cauterized,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Decapitated_Neck
    {
        ItemType = base:Clothing,
        DisplayName = Decapitated Neck Stump,
        hidden = true,
        ClothingItem = SF_Decapitated_Neck,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Decapitated_Neck_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Neck Stump,
        hidden = true,
        ClothingItem = SF_Decapitated_Neck_Cauterized,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Head
    {
        ItemType = base:Clothing,
        DisplayName = Severed Head Mask,
        hidden = true,
        ClothingItem = SF_Severed_Head,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Head_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Severed Head Mask,
        hidden = true,
        ClothingItem = SF_Severed_Head_Cauterized,
        BodyLocation = StyleFramework:BisectMask,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Arm_L
    {
        ItemType = base:Clothing,
        DisplayName = Severed Left Arm Stump,
        hidden = true,
        ClothingItem = SF_Severed_Arm_L,
        BodyLocation = StyleFramework:BisectArmL,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Arm_L_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Left Arm Stump,
        hidden = true,
        ClothingItem = SF_Severed_Arm_L_Cauterized,
        BodyLocation = StyleFramework:BisectArmL,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Arm_R
    {
        ItemType = base:Clothing,
        DisplayName = Severed Right Arm Stump,
        hidden = true,
        ClothingItem = SF_Severed_Arm_R,
        BodyLocation = StyleFramework:BisectArmR,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Arm_R_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Right Arm Stump,
        hidden = true,
        ClothingItem = SF_Severed_Arm_R_Cauterized,
        BodyLocation = StyleFramework:BisectArmR,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Leg_L
    {
        ItemType = base:Clothing,
        DisplayName = Severed Left Leg Stump,
        hidden = true,
        ClothingItem = SF_Severed_Leg_L,
        BodyLocation = StyleFramework:BisectLegL,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Leg_L_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Left Leg Stump,
        hidden = true,
        ClothingItem = SF_Severed_Leg_L_Cauterized,
        BodyLocation = StyleFramework:BisectLegL,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Leg_R
    {
        ItemType = base:Clothing,
        DisplayName = Severed Right Leg Stump,
        hidden = true,
        ClothingItem = SF_Severed_Leg_R,
        BodyLocation = StyleFramework:BisectLegR,
        Weight = 0,
        CanHaveHoles = false,
    }

    item SF_Severed_Leg_R_Cauterized
    {
        ItemType = base:Clothing,
        DisplayName = Cauterized Right Leg Stump,
        hidden = true,
        ClothingItem = SF_Severed_Leg_R_Cauterized,
        BodyLocation = StyleFramework:BisectLegR,
        Weight = 0,
        CanHaveHoles = false,
    }
}
"""
    with open(os.path.join(scripts_dir, "SF_Bisection.txt"), "w", encoding="utf-8") as f:
        f.write(script)


def main():
    models_dir = os.path.join(MEDIA, "models_X", "StyleFramework")
    build_waist_stump(os.path.join(models_dir, "SF_WaistStump.x"))
    build_lower_stump(os.path.join(models_dir, "SF_LowerStump.x"))
    build_neck_stump(os.path.join(models_dir, "SF_NeckStump.x"))
    build_head_stump(os.path.join(models_dir, "SF_HeadStump.x"))
    build_arm_stump(os.path.join(models_dir, "SF_ArmStump_L.x"), "L")
    build_arm_stump(os.path.join(models_dir, "SF_ArmStump_R.x"), "R")
    build_leg_stump(os.path.join(models_dir, "SF_LegStump_L.x"), "L")
    build_leg_stump(os.path.join(models_dir, "SF_LegStump_R.x"), "R")
    paint_textures()
    write_clothing_and_scripts()
    print("Generated StyleFramework bisection assets.")


if __name__ == "__main__":
    main()
