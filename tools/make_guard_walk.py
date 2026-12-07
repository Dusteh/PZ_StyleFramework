#!/usr/bin/env python3
"""Author SF_GuardWalkSpear/Bat/Heavy/OneHand: the guard poses baked over the game's
walk, so the guard shows while walking without rooting the player (a standing pose
node out-prioritizes the walk; a bone mask over the walk does not move them either).

Uses pz_modtools' Blender pipeline (blender/pzblend.sh, checked with Blender 5.3):
import Bob_Walk as a rig and action, hold the guard pose's upper body over it at every
frame in Blender (tools/guard_walk_mix.py), export the action as the clip. The walk
nodes the generators write (movement, strafe, aim-strafe) play these clips while
SFWalking is true; the standing idle nodes play the pose clips while it is false.

Usage: make_guard_walk.py
  (writes common/media/anims_X/SF/SF_GuardWalk*.x; scratch blends in
  .working/guardwalk)
"""

import os
import subprocess
import sys
from collections import namedtuple
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "StyleFramework/Contents/mods/StyleFramework"
OUT = MOD / "common/media/anims_X/SF"
WORK = ROOT / ".working/guardwalk"
MODTOOLS = ROOT.parent / "pz_modtools"
PZ = (Path.home()
      / ".local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid")
WALK = PZ / "media/anims_X/Bob/Bob_Walk.x"
BLENDER = os.environ.get("BLENDER", "blender")
POSES = [("Spear", "Bob_IdleAimSpear"), ("Bat", "Bob_IdleAimBat"),
         ("Heavy", "Bob_IdleAim2H_Heavy"), ("OneHand", "Bob_IdleAim1Hand")]
SPINE_BLEND = 0.5


def is_descendant_or_self(bones, name, ancestor):
    cur = bones.get(name)
    while cur is not None:
        if cur.name == ancestor:
            return True
        cur = cur.parent
    return False


def slerp_rot(r0, r1, t, matrix_quat, quat_matrix):
    q0 = matrix_quat(r0)
    q1 = matrix_quat(r1)
    dot = float(np.dot(q0, q1))
    if dot < 0.0:
        q1, dot = -q1, -dot
    dot = float(np.clip(dot, -1.0, 1.0))
    if dot > 0.9995:
        q = q0 + t * (q1 - q0)
    else:
        theta = np.arccos(dot)
        q = ((np.sin((1.0 - t) * theta) * q0 + np.sin(t * theta) * q1)
             / np.sin(theta))
    return quat_matrix(q / np.linalg.norm(q))


# Everything verify's per-tick checks read; built once per clip in verify.
_VerifyCtx = namedtuple(
    "_VerifyCtx",
    "made walk gworld g_spine1_local g_grip upper_chest_up matrix_quat quat_matrix")


def _upper_chest_up(made, gworld):
    props = {"Bip01_Prop1", "Bip01_Prop2"}
    return {n for n in made.bones
            if (is_descendant_or_self(made.bones, n, "Bip01_Spine1") or n in props)
            and n in gworld}


def _fold_upper(ctx, m, shift, err_up):
    for bone in ctx.upper_chest_up:
        target = ctx.gworld[bone].copy()
        target[3, :3] += shift
        err_up = max(err_up, abs(m[bone] - target).max())
    return err_up


def _fold_legs(ctx, m, w, err_leg):
    for bone in w:
        if bone not in m or bone == "Bip01_Spine" or bone in ctx.upper_chest_up:
            continue
        err_leg = max(err_leg, abs(m[bone] - w[bone]).max())
    return err_leg


def _fold_grip(ctx, m, err_grip):
    for s, g_rel in ctx.g_grip.items():
        cur_grip = m[f"Bip01_{s}_Hand"] @ np.linalg.inv(m["Bip01_Prop1"])
        err_grip = max(err_grip, abs(cur_grip - g_rel).max())
    return err_grip


def _fold_tick(ctx, errs, t):
    """One tick of verify's loop: returns the updated running maxima (same order)."""
    err_leg, err_spine, err_up, err_grip, err_root = errs
    gworld = ctx.gworld
    m = ctx.made.world_matrices(ctx.made.local_matrices(t))
    w = ctx.walk.world_matrices(ctx.walk.local_matrices(t))
    spine_target = w["Bip01_Spine"].copy()
    spine_target[:3, :3] = slerp_rot(spine_target[:3, :3],
                                     gworld["Bip01_Spine"][:3, :3],
                                     SPINE_BLEND, ctx.matrix_quat, ctx.quat_matrix)
    spine1_attach = (ctx.g_spine1_local @ spine_target)[3, :3]
    shift = spine1_attach - gworld["Bip01_Spine1"][3, :3]
    err_spine = max(err_spine, abs(m["Bip01_Spine"] - spine_target).max())
    err_root = max(err_root,
                   abs(m["Translation_Data"] - w["Translation_Data"]).max())
    err_up = _fold_upper(ctx, m, shift, err_up)
    err_leg = _fold_legs(ctx, m, w, err_leg)
    err_grip = _fold_grip(ctx, m, err_grip)
    return err_leg, err_spine, err_up, err_grip, err_root


def verify(clip_path, guard_path):
    sys.path.insert(0, str(ROOT / "tools/common"))
    from pzanim import xfile
    from pzanim.rotations import matrix_quat, quat_matrix
    made = xfile.XFile(clip_path)
    walk = xfile.XFile(WALK)
    guard = xfile.XFile(guard_path)
    gworld = guard.world_matrices(guard.local_matrices(0))
    g_spine1_local = gworld["Bip01_Spine1"] @ np.linalg.inv(gworld["Bip01_Spine"])
    g_grip = {s: gworld[f"Bip01_{s}_Hand"] @ np.linalg.inv(gworld["Bip01_Prop1"])
              for s in "RL" if "Bip01_Prop1" in gworld}
    upper_chest_up = _upper_chest_up(made, gworld)
    ticks = sorted({t for kinds in walk.keys.values()
                    for ks in kinds.values() for t, _ in ks})
    ctx = _VerifyCtx(made, walk, gworld, g_spine1_local, g_grip, upper_chest_up,
                     matrix_quat, quat_matrix)
    errs = (0.0, 0.0, 0.0, 0.0, 0.0)
    for t in ticks:
        errs = _fold_tick(ctx, errs, t)
    err_leg, err_spine, err_up, err_grip, err_root = errs
    print(f"{clip_path.name}: legs={err_leg:.2g}, root={err_root:.2g}, "
          f"spine={err_spine:.2g}, "
          f"upper={err_up:.2g}, hand_grip={err_grip:.2g}")
    if max(err_leg, err_root, err_spine, err_up, err_grip) > 1e-4:
        sys.exit(f"{clip_path.name}: verification failed")


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    pzblend = ["bash", str(MODTOOLS / "blender/pzblend.sh")]
    for name, clip in POSES:
        action = f"SF_GuardWalk{name}"
        blend = WORK / f"{action}.blend"
        guard = PZ / f"media/anims_X/Bob/{clip}.x"
        subprocess.run(pzblend + ["import", str(WALK), str(blend)], check=True)
        subprocess.run([BLENDER, "--background", "--python",
                        str(ROOT / "tools/guard_walk_mix.py"), "--",
                        str(blend), str(guard), action, str(MODTOOLS), str(WALK)],
                       check=True)
        subprocess.run(pzblend + ["export", str(blend), str(OUT), "--action", action],
                       check=True)
        verify(OUT / f"{action}.x", guard)
    print(f"Wrote {len(POSES)} guard-walk clips to {OUT}")


if __name__ == "__main__":
    main()
