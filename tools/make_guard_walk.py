#!/usr/bin/env python3
"""Author SF_GuardWalkSpear/Bat/Heavy/OneHand: the guard poses baked over the game's walk, so the guard shows
while walking without rooting the player (a standing pose node out-prioritizes the walk; a bone mask over the
walk does not move them either).

Uses pz_modtools' Blender pipeline (blender/pzblend.sh, checked with Blender 5.3): import Bob_Walk as a rig and
action, hold the guard pose's upper body over it at every frame in Blender (tools/guard_walk_mix.py), export the
action as the clip. The walk nodes the generators write (movement, strafe, aim-strafe) play these clips while
SFWalking is true; the standing idle nodes play the pose clips while it is false.

Usage: make_guard_walk.py   (writes common/media/anims_X/SF/SF_GuardWalk*.x; scratch blends in .working/guardwalk)
"""

import os
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
MOD = ROOT / "StyleFramework/Contents/mods/StyleFramework"
OUT = MOD / "common/media/anims_X/SF"
WORK = ROOT / ".working/guardwalk"
MODTOOLS = Path.home() / "projects/pz_modtools"
PZ = Path.home() / ".local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid"
WALK = PZ / "media/anims_X/Bob/Bob_Walk.x"
BLENDER = os.environ.get("BLENDER", "blender")
POSES = [("Spear", "Bob_IdleAimSpear"), ("Bat", "Bob_IdleAimBat"),
         ("Heavy", "Bob_IdleAim2H_Heavy"), ("OneHand", "Bob_IdleAim1Hand")]
LEG_ROOT = {"Dummy01", "Bip01", "Translation_Data", "Bip01_Pelvis"}


def is_leg(name):
    return any(s in name for s in ("_Thigh", "_Calf", "_Foot", "_Toe"))


def verify(clip_path, guard_path):
    sys.path.insert(0, str(ROOT / "tools/common"))
    from pzanim import xfile
    made = xfile.XFile(clip_path)
    walk = xfile.XFile(WALK)
    guard = xfile.XFile(guard_path)
    gworld = guard.world_matrices(guard.local_matrices(0))
    ticks = sorted({t for kinds in walk.keys.values() for ks in kinds.values() for t, _ in ks})
    err_leg = err_up = 0.0
    for t in ticks:
        # World space, not local: the game's thighs hang off the spine, so a guard-posed spine re-keys the leg
        # locals to keep their world path; only world matrices compare across the two sources.
        m = made.world_matrices(made.local_matrices(t))
        w = walk.world_matrices(walk.local_matrices(t))
        onto_walk = w["Bip01"] @ np.linalg.inv(gworld["Bip01"])
        for bone in w:
            if bone not in m:   # the export's skeleton carries nubs and a placeholder, not the walk's mesh bone
                continue
            upper = bone not in LEG_ROOT and not is_leg(bone) and bone in gworld
            target = onto_walk @ gworld[bone] if upper else w[bone]
            d = abs(m[bone] - target).max()
            if upper:
                err_up = max(err_up, d)
            else:
                err_leg = max(err_leg, d)
    print(f"{clip_path.name}: walk/legs error {err_leg:.2g}, guard upper body error {err_up:.2g}")
    if err_leg > 1e-4 or err_up > 1e-4:
        sys.exit(f"{clip_path.name}: the mix drifted from its sources")


def main():
    WORK.mkdir(parents=True, exist_ok=True)
    pzblend = ["bash", str(MODTOOLS / "blender/pzblend.sh")]
    for name, clip in POSES:
        action = f"SF_GuardWalk{name}"
        blend = WORK / f"{action}.blend"
        guard = PZ / f"media/anims_X/Bob/{clip}.x"
        subprocess.run(pzblend + ["import", str(WALK), str(blend)], check=True)
        subprocess.run([BLENDER, "--background", "--python", str(ROOT / "tools/guard_walk_mix.py"), "--",
                        str(blend), str(guard), action, str(MODTOOLS), str(WALK)], check=True)
        subprocess.run(pzblend + ["export", str(blend), str(OUT), "--action", action], check=True)
        verify(OUT / f"{action}.x", guard)
    print(f"Wrote {len(POSES)} guard-walk clips to {OUT}")


if __name__ == "__main__":
    main()