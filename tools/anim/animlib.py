"""Shared pieces of this repo's animation tools: the game's path, the breath every held
pose takes, a skeleton pose with world-space edits, two-bone IK, and writing a pose list as a
Project Zomboid .x clip (vanilla's skeleton and mesh, then the new animation).

A copy of photon_sword's tools/anim/animlib.py (the same family's helper, which its make_block.py and
make_dodge.py import); keep the two in step. The .x reading and writing, rotations and IK are pz_modtools'
pzanim (vendored in tools/common), shared with Tile Topology Animations; xfile is re-exported here for the
scripts that read clips.
"""

import os
import re
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "common"))
from pzanim import ik, rotations, xfile, xwrite  # noqa: E402,F401

DEFAULT_PZ = Path.home() / ".local/share/Steam/steamapps/common/ProjectZomboid/projectzomboid"
KNEE_POLE = {"R": np.array([-0.2, 0.0, -1.0]), "L": np.array([0.2, 0.0, -1.0])}   # knees forward

# The breath, one loop of the clip.
BREATH_SECONDS = 2.6   # length of one breath (the loop)
BREATH_KEYS = 20       # keyframes per loop
CHEST_DEGREES = 2.0    # chest lift on the inhale
SHOULDER_DEGREES = 3.0 # shoulders rise on the inhale
SINK = 0.012           # how far the body settles on the exhale (model units; ~2 cm)


# Column-vector rotation matrix turning direction a onto b; and by an angle (radians) about a unit axis.
rotation_between = rotations.toward
_rodrigues = rotations.rodrigues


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
    """Two-bone IK: upper and fore put the end bone at hand_world, then it takes its rotation."""
    shoulder, target = pose.position(upper), hand_world[3, :3]
    a = np.linalg.norm(pose.position(fore) - shoulder)
    b = np.linalg.norm(pose.position(hand) - pose.position(fore))
    _, elbow, _ = ik.two_bone(shoulder, target, a, b, pole_direction, a + b - 1e-4)
    pose.rotate_world(upper, rotation_between(pose.position(fore) - shoulder, elbow - shoulder))
    pose.rotate_world(fore, rotation_between(pose.position(hand) - pose.position(fore), target - pose.position(fore)))
    world = pose.world[hand].copy()
    world[:3, :3] = hand_world[:3, :3]
    pose.set_world(hand, world)


def solve_leg(pose, side, foot_world):
    solve_limb(pose, *(f"Bip01_{side}_{b}" for b in ("Thigh", "Calf", "Foot")), foot_world, KNEE_POLE[side])


def animation_set(frames, name):
    """frames: [(tick, Pose)] in order; the last should repeat the first for a seamless loop."""
    first = frames[0][1]
    tracks = []
    for bone in first.x.bones:
        if bone not in first.x.keys:
            continue
        keys = []
        for tick, pose in frames:
            m = pose.local[bone]
            scale = np.linalg.norm(m[:3, :3], axis=1)
            keys.append((tick, scale, xfile.matrix_quat(m[:3, :3] / scale[:, None]), m[3, :3]))
        tracks.append((bone, keys))
    return xwrite.animation_set(name, tracks)


def write(clip, frames, path, name):
    """Writes frames as clip name: base clip's skeleton and mesh, then the new animation."""
    start = re.search(r"^AnimationSet \w+", clip.text, re.M).start()
    text = clip.text[:start] + animation_set(frames, name)
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="latin-1", newline="\r\n") as out:  # CRLF, as vanilla
        out.write(text)
    check = xfile.XFile(path)
    error = max(np.abs(check.world_matrices(check.local_matrices(tick))[n] - pose.world[n]).max()
                for tick, pose in frames for n in pose.world)
    print(f"Wrote {path} (round-trip error {error:.2g})")
