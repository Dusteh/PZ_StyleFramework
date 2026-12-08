#!/usr/bin/env python3
"""Author SF_DodgeLeft, SF_DodgeRight, SF_DodgeBack and SF_DodgeFront: \
the framework's dodges, a leap
with the weapon held in the sword hand.

Starts from vanilla's one-handed aim (Bob_IdleAim1Hand, frame 0), the pose a \
hilt is aimed in. Each
dodge crouches to load, leaps (the root travels DISTANCE along the dodge's \
direction on an arc, the
feet tucked up and carried over, the body leaning into the leap and the off \
arm thrown out for
balance), lands on bent knees, and rises back to the aim. The weapon bone \
(Bip01_Prop1) hangs off
the root, not the hand, so every key puts it back on the sword hand as in the \
vanilla pose, keeping
the hilt in the fist.

The root's travel is the clip's root motion (the AnimSet node uses deferred \
movement on Bip01), and
the clip matches the length the framework's dodge tick expects (26 frames at \
30 fps).

Restored from the discontinued Photon Sword Forms' tools/anim/make_dodge.py \
(its PSF_Dodge* clips are
these clips' ancestors); the pose helpers below are that tool's animlib, \
which each mod repo keeps its
own copy of over pz_modtools' pzanim (tools/common). The .x internal \
AnimationSet name is the clip
name: the game registers clips by it, so it must match the file name and the \
node's m_AnimName.

Usage: make_dodge.py [--pz PATH_TO_projectzomboid] [--out DIR]   \
(default: the mod's anims_X/SF)
"""

import argparse
import itertools
import os
import re
import sys
from pathlib import Path

import numpy as np

sys.path.insert(
    0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "common")
)
from pzanim import ik, rotations, xfile, xwrite

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "StyleFramework/Contents/mods/StyleFramework/common/media/anims_X/SF"
BASE = "media/anims_X/Bob/Bob_IdleAim1Hand.x"
DEFAULT_PZ = (
    Path.home()
    / ".local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid"
)
KNEE_POLE = {  # knees forward
    "R": np.array([-0.2, 0.0, -1.0]),
    "L": np.array([0.2, 0.0, -1.0]),
}

rotation_between = rotations.toward

# The model's space: +X is the character's left, +Y up, -Z forward.
DODGES = {
    "SF_DodgeLeft": np.array([1.0, 0.0, 0.0]),
    "SF_DodgeRight": np.array([-1.0, 0.0, 0.0]),
    "SF_DodgeBack": np.array([0.0, 0.0, 1.0]),
    "SF_DodgeFront": np.array([0.0, 0.0, -1.0]),
}
DISTANCE = 1.23        # root travel in model units (~2 tiles, as the Forms dodges)
TICKS = 4160           # clip length: 26 frames at 30 fps (4800 ticks a second)
KEYS = 26              # keyframe intervals over the clip

# Phases, as fractions of the clip.
TAKEOFF, LANDING = 0.20, 0.60
# The root's height over the standing pose through the dodge: (fraction, model
# units). Crouch to load, arc up through the leap, absorb the landing, rise.
HEIGHT = [(0.0, 0.0), (0.14, -0.07), (0.22, 0.0), (0.40, 0.10), (0.58, 0.01),
          (0.68, -0.09), (0.82, -0.04), (0.96, 0.0), (1.0, 0.0)]
# How much of the distance the root has covered: a little in the crouch, most in
# the air, the rest sliding out of the landing.
TRAVEL = [(0.0, 0.0), (0.14, 0.04), (TAKEOFF, 0.10), (LANDING, 0.90),
          (0.80, 1.0), (1.0, 1.0)]
FOOT_LIFT = 0.13       # how high the feet tuck up at the top of the leap
# degrees the torso leans into the leap at its height
LEAN = {"side": 14.0, "back": 10.0}
OFF_ARM = 40.0         # degrees the off arm swings out for balance at the leap's height


class Pose:
    def __init__(self, clip):
        self.x = clip
        self.local = {name: m.copy() for name, m in clip.local_matrices(0).items()}
        self.update()

    def update(self):
        self.world = self.x.world_matrices(self.local)

    def parent_world(self, name):
        parent = self.x.bones[name].parent
        return self.world[parent.name] if parent else np.eye(4)

    def set_world(self, name, world):
        self.local[name] = world @ np.linalg.inv(self.parent_world(name))
        self.update()

    def rotate_world(self, name, q):
        """Applies column-vector world rotation q to a bone, keeping its position."""
        world = self.world[name].copy()
        world[:3, :3] = world[:3, :3] @ q.T
        self.set_world(name, world)

    def position(self, name):
        return self.world[name][3, :3].copy()

    def copy(self):
        pose = Pose.__new__(Pose)
        pose.x, pose.local = self.x, {name: m.copy() for name, m in self.local.items()}
        pose.update()
        return pose


def solve_limb(pose, upper, fore, hand, hand_world, pole_direction):
    """Two-bone IK: upper and fore put the end bone at hand_world, then it takes \
its rotation."""
    shoulder, target = pose.position(upper), hand_world[3, :3]
    a = np.linalg.norm(pose.position(fore) - shoulder)
    b = np.linalg.norm(pose.position(hand) - pose.position(fore))
    _, elbow, _ = ik.two_bone(shoulder, target, a, b, pole_direction, a + b - 1e-4)
    pose.rotate_world(
        upper,
        rotation_between(pose.position(fore) - shoulder, elbow - shoulder),
    )
    pose.rotate_world(
        fore,
        rotation_between(
            pose.position(hand) - pose.position(fore),
            target - pose.position(fore),
        ),
    )
    world = pose.world[hand].copy()
    world[:3, :3] = hand_world[:3, :3]
    pose.set_world(hand, world)


def solve_leg(pose, side, foot_world):
    solve_limb(
        pose,
        *(f"Bip01_{side}_{b}" for b in ("Thigh", "Calf", "Foot")),
        foot_world,
        KNEE_POLE[side],
    )


def animation_set(frames, name):
    """frames: [(tick, Pose)] in order; the last should repeat the first for a \
seamless loop."""
    first = frames[0][1]
    tracks = []
    for bone in first.x.bones:
        if bone not in first.x.keys:
            continue
        keys = []
        for tick, pose in frames:
            m = pose.local[bone]
            scale = np.linalg.norm(m[:3, :3], axis=1)
            keys.append((
                tick,
                scale,
                xfile.matrix_quat(m[:3, :3] / scale[:, None]),
                m[3, :3],
            ))
        tracks.append((bone, keys))
    return xwrite.animation_set(name, tracks)


def write(clip, frames, path, name):
    """Writes frames as clip name: base clip's skeleton and mesh, then the new \
animation."""
    start = re.search(r"^AnimationSet \w+", clip.text, re.MULTILINE).start()
    text = clip.text[:start] + animation_set(frames, name)
    path.parent.mkdir(parents=True, exist_ok=True)
    # CRLF, as vanilla
    with open(path, "w", encoding="latin-1", newline="\r\n") as out:
        out.write(text)
    check = xfile.XFile(path)
    error = max(
        np.abs(
            check.world_matrices(check.local_matrices(tick))[n] - pose.world[n]
        ).max()
        for tick, pose in frames for n in pose.world
    )
    print(f"Wrote {path} (round-trip error {error:.2g})")


def curve(points, u):
    """Eased curve through (fraction, value) points: smoothstep between each pair."""
    for (u0, v0), (u1, v1) in itertools.pairwise(points):
        if u <= u1:
            f = (u - u0) / (u1 - u0)
            return v0 + (v1 - v0) * f * f * (3 - 2 * f)
    return points[-1][1]


def bump(u, start, peak, end):
    """0 outside start-end, rising smoothly to 1 at peak."""
    if u <= start or u >= end:
        return 0.0
    f = (u - start) / (peak - start) if u < peak else (end - u) / (end - peak)
    return f * f * (3 - 2 * f)


def tilt(direction, degrees):
    """Column-vector rotation tipping up (+Y) toward direction by degrees."""
    a = np.radians(degrees)
    return rotation_between(
        np.array([0, 1.0, 0]),
        np.array([0, np.cos(a), 0]) + direction * np.sin(a),
    )


def frame(base, holds, direction, u):
    pose = base.copy()
    step = direction * DISTANCE
    side = "back" if direction[2] > 0 else "side"

    # The root along its path and arc.
    root = base.world["Bip01"].copy()
    root[3, :3] += step * curve(TRAVEL, u) + np.array([0, curve(HEIGHT, u), 0])
    pose.set_world("Bip01", root)

    # Lean into the leap, head held level. The thighs hang off the spine, so the
    # legs are solved after.
    lean = LEAN[side] * bump(u, 0.10, 0.40, 0.75)
    q = tilt(direction, lean)
    pose.rotate_world("Bip01_Spine", q)
    pose.rotate_world("Bip01_Head", q.T)

    # Feet: planted until takeoff, carried over (tucked up) in the air, planted
    # again on landing.
    air = min(1.0, max(0.0, (u - TAKEOFF) / (LANDING - TAKEOFF)))
    carry = air * air * (3 - 2 * air)
    for s in "RL":
        foot = base.world[f"Bip01_{s}_Foot"].copy()
        foot[3, :3] += (
            step * carry + np.array([0, FOOT_LIFT * np.sin(np.pi * air), 0])
        )
        solve_leg(pose, s, foot)

    # The off arm swings out to the side for balance.
    swing = OFF_ARM * bump(u, 0.12, 0.40, 0.80)
    arm = pose.world["Bip01_L_UpperArm"]
    hang = pose.position("Bip01_L_Forearm") - arm[3, :3]
    out = np.array([1.0, 0.0, 0.0])
    pose.rotate_world(
        "Bip01_L_UpperArm",
        rotation_between(
            hang,
            hang * np.cos(np.radians(swing))
            + np.linalg.norm(hang) * out * np.sin(np.radians(swing)),
        ),
    )

    # The hilt stays in the sword fist, and Prop2 with the off hand, as in the
    # vanilla pose.
    pose.set_world(
        "Bip01_Prop1", holds["Bip01_Prop1"] @ pose.world["Bip01_R_Hand"]
    )
    pose.set_world(
        "Bip01_Prop2", holds["Bip01_Prop2"] @ pose.world["Bip01_L_Hand"]
    )
    return pose


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--pz", type=Path, default=DEFAULT_PZ,
        help="the game's projectzomboid folder",
    )
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args()

    clip = xfile.XFile(args.pz / BASE)
    base = Pose(clip)
    holds = {
        "Bip01_Prop1":
            base.world["Bip01_Prop1"] @ np.linalg.inv(base.world["Bip01_R_Hand"]),
        "Bip01_Prop2":
            base.world["Bip01_Prop2"] @ np.linalg.inv(base.world["Bip01_L_Hand"]),
    }
    for name, direction in DODGES.items():
        frames = [
            (round(TICKS * i / KEYS), frame(base, holds, direction, i / KEYS))
            for i in range(KEYS + 1)
        ]
        grip = max(
            np.linalg.norm(
                (p.world["Bip01_Prop1"]
                 @ np.linalg.inv(p.world["Bip01_R_Hand"]))[3, :3]
                - holds["Bip01_Prop1"][3, :3]
            )
            for _, p in frames
        )
        travel = (
            frames[-1][1].position("Bip01") - frames[0][1].position("Bip01")
        )
        low = min(
            min(p.position(f"Bip01_{s}_Foot")[1] for s in "RL")
            for _, p in frames
        )
        print(f"{name}: root travels {np.round(travel, 3)}, "
              f"hilt slips {grip:.2g} from the fist, "
              f"lowest foot {low:.3f}")
        write(clip, frames, args.out / f"{name}.x", name)


if __name__ == "__main__":
    main()
