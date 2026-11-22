#!/usr/bin/env python3
"""Author the photon sword style's three heavy moves: an overhead slam, a wide cleave and a lunging
thrust, as one-pass Project Zomboid animations.

    python3 -I tools/anim/make_heavy.py [--pz PATH_TO_projectzomboid]

Starts from vanilla's two-handed aim (Bob_IdleAimBat, frame 0), the pose the sword is aimed in. Each
move is a weapon path (where the grip sits and where the blade points, as offsets from the aim pose)
through windup, strike, follow-through and recovery, with the torso yawing or leaning into the blow
and the body sinking into planted feet at the impact. Both arms are solved so each hand keeps its
vanilla grip on the hilt (the blade runs along Prop1's +Y), and Prop2 rides with the off hand. Where
the blade's turn would bend a wrist past WRIST_LIMIT, or turn it relative to the forearm more than
WRIST_TWIST_MARGIN past the grip's own turn, the hand's turn blends toward the neutral wrist while
its place on the hilt holds. The root stays put, as the game's own attack clips do: the power is in
the arc, the torso and the sink, not in root motion.

Writes common/media/anims_X/SFPS/SFPS_Heavy{Slam,Cleave,Thrust}.x (under common/, not 42/: the game
only loads a mod's 42/media/anims_X if common/media/anims_X exists). The AnimSet nodes that play them
are tools/gen_sfps_animsets.py's; its hit fractions match the strikes here.

Usage: make_heavy.py [--pz PATH] [--out DIR]
"""

import argparse
from pathlib import Path

import numpy as np

from animlib import xfile
from animlib import DEFAULT_PZ, Pose, rotation_between, solve_leg, solve_limb, write
from pzanim.rotations import rodrigues

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "StyleFrameworkPhotonSword/Contents/mods/StyleFrameworkPhotonSword/common/media/anims_X/SFPS"
BASE = "media/anims_X/Bob/Bob_IdleAimBat.x"
TICKS_PER_SECOND = 4800  # the game's clip tick rate (30 frames a second)
BLADE_LENGTH = 1.0       # grip to tip, for the reach metrics
WRIST_LIMIT = np.radians(35)  # most bend past the forearm line a wrist may take; the aim pose sits near 12
WRIST_TWIST_MARGIN = np.radians(35)  # most whole turn past the grip's own hand-to-forearm turn

# The model's space: +X is the character's left, +Y up, -Z forward.
UP = np.array([0.0, 1.0, 0.0])
LEFT = np.array([1.0, 0.0, 0.0])
FWD = np.array([0.0, 0.0, -1.0])
ELBOW_POLE = {"R": np.array([-0.4, -1.0, 0.2]), "L": np.array([0.4, -1.0, 0.2])}  # elbows down, a little out

# Each move: seconds, keys, and its path as (fraction, grip offset from the aim, blade direction,
# torso yaw degrees (positive turns left), torso lean degrees forward, sink). The strike is the
# third key; gen_sfps_animsets.py's hit fraction for the move matches it.
MOVES = {
    "SFPS_HeavySlam": (1.1, 33, [
        (0.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
        (0.22, (0.00, 0.28, 0.30), (0.0, 0.80, 0.60), 0, -6, 0.00),   # raised high behind the head
        (0.45, (0.00, 0.05, -0.35), (0.0, -0.60, -0.80), 0, 18, 0.06),  # slammed down in front, tip at the floor
        (0.62, (0.00, -0.05, -0.25), (0.0, -0.45, -0.89), 0, 14, 0.05),  # follow-through low, tip at the floor
        (1.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
    ]),
    "SFPS_HeavyCleave": (1.0, 30, [
        (0.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
        (0.22, (-0.28, 0.12, 0.22), (-0.70, 0.50, 0.51), -35, 0, 0.00),  # wound up to the right
        (0.50, (0.16, -0.06, -0.34), (0.85, 0.10, -0.52), 40, 4, 0.03),  # swept across to the left front
        (0.68, (0.22, -0.02, -0.10), (0.90, 0.05, 0.43), 50, 2, 0.02),  # wrapped out at the left side
        (1.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
    ]),
    "SFPS_HeavyThrust": (0.9, 27, [
        (0.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
        (0.20, (0.00, -0.06, 0.26), (0.0, 0.15, -0.99), 0, -4, 0.00),  # drawn back, blade level
        (0.50, (0.00, 0.02, -0.46), (0.0, 0.05, -1.00), 0, 12, 0.02),  # lunged out behind the point
        (0.64, (0.00, 0.02, -0.44), (0.0, 0.05, -1.00), 0, 12, 0.02),  # held extended
        (1.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
    ]),
}


def segment(keys, u):
    """The two keys around u and the eased fraction between them."""
    for (u0, *a), (u1, *b) in zip(keys, keys[1:]):
        if u <= u1:
            f = (u - u0) / (u1 - u0)
            return a, b, f * f * (3 - 2 * f)
    return keys[-2][1:], keys[-1][1:], 1.0


def lerp(a, b, f):
    return tuple(x + (y - x) * f for x, y in zip(a, b))


def axis_angle(c):
    """Axis and angle of a column-vector rotation matrix."""
    angle = np.arccos(np.clip((np.trace(c) - 1) / 2, -1, 1))
    if angle < 1e-9:
        return UP, 0.0
    axis = np.array([c[2, 1] - c[1, 2], c[0, 2] - c[2, 0], c[1, 0] - c[0, 1]])
    # Near 180 degrees the skew entries shrink with sin(angle) and lose precision; renormalize so the
    # axis stays unit, or rodrigues would shear the matrix. At exactly 180 the skew vanishes and the
    # axis is the widest column of c + I (which is 2 * axis * axis.T there).
    norm = np.linalg.norm(axis)
    if norm < 1e-9:
        axis = (c + np.eye(3))[:, int(np.argmax(np.linalg.norm(c + np.eye(3), axis=0)))]
        norm = np.linalg.norm(axis)
    return axis / norm, angle


def wrist_dev(pose, s, axis):
    """Degrees between the hand's tracking axis and the forearm's line: the wrist's bend."""
    fore = pose.position(f"Bip01_{s}_Hand") - pose.position(f"Bip01_{s}_Forearm")
    fore /= np.linalg.norm(fore)
    hand = pose.world[f"Bip01_{s}_Hand"][axis, :3]
    hand = hand / np.linalg.norm(hand)
    return np.arccos(np.clip(np.dot(hand, fore), -1, 1))


def wrist_turn(pose, s):
    """Degrees of the hand's whole turn relative to the forearm: bend and twist together. The grip
    itself turns the hand near a right angle (fingers wrap the hilt), so this is read against the aim
    pose's own turn, not against zero. A whole-angle cap needs no axis to decompose about, which a
    bend this large makes unreliable."""
    fore_rot = pose.world[f"Bip01_{s}_Forearm"][:3, :3].T
    hand_rot = pose.world[f"Bip01_{s}_Hand"][:3, :3].T
    rel = fore_rot.T @ hand_rot
    return np.arccos(np.clip((np.trace(rel) - 1) / 2, -1, 1))


def frame(base, grips, prop2, aim, keys, u, wrists):
    a, b, f = segment(keys, u)
    offset = lerp(a[0], b[0], f)
    dir_a = np.array(a[1]) if a[1] is not None else aim[1, :3]
    dir_b = np.array(b[1]) if b[1] is not None else aim[1, :3]
    direction = dir_a + (dir_b - dir_a) * f
    direction /= np.linalg.norm(direction)
    yaw, lean, sink = (a[i] + (b[i] - a[i]) * f for i in (2, 3, 4))

    pose = base.copy()
    feet = {s: base.world[f"Bip01_{s}_Foot"].copy() for s in "RL"}

    # The body sinks into the blow; the feet stay planted.
    root = pose.world["Bip01"].copy()
    root[3, 1] -= sink
    pose.set_world("Bip01", root)

    # The torso yaws and leans into it, head held level. The legs hang off the spine, so solve them after.
    q = np.eye(3)
    if yaw:
        toward = FWD * np.cos(np.radians(yaw)) + LEFT * np.sin(np.radians(yaw))
        q = rotation_between(FWD, toward) @ q
    if lean:
        toward = UP * np.cos(np.radians(lean)) + FWD * np.sin(np.radians(lean))
        q = rotation_between(UP, toward) @ q
    pose.rotate_world("Bip01_Spine", q)
    pose.rotate_world("Bip01_Head", q.T)
    for s in "RL":
        solve_leg(pose, s, feet[s])

    # The weapon along its path, both hands keeping their grip on the hilt. Where the path would put a
    # hand beyond its arm's reach (the blade can swing faster than the hands can travel), the grip is
    # drawn toward the shoulders until both hands can hold it: a hand the IK can't place slips off the
    # hilt, which reads as the sword floating. The blade keeps its direction; only the grip gives way.
    prop = aim.copy()
    prop[:3, :3] = aim[:3, :3] @ rotation_between(aim[1, :3], direction).T
    prop[3, :3] = aim[3, :3] + np.array(offset)
    reach = {s: np.linalg.norm(base.position(f"Bip01_{s}_Forearm") - base.position(f"Bip01_{s}_UpperArm"))
             + np.linalg.norm(base.position(f"Bip01_{s}_Hand") - base.position(f"Bip01_{s}_Forearm"))
             for s in "RL"}
    center = (pose.position("Bip01_L_UpperArm") + pose.position("Bip01_R_UpperArm")) / 2
    for _ in range(40):
        if all(np.linalg.norm((grips[s] @ prop)[3, :3] - pose.position(f"Bip01_{s}_UpperArm"))
               <= reach[s] * 0.98 for s in "RL"):
            break
        prop[3, :3] += (center - prop[3, :3]) * 0.15
    pose.set_world("Bip01_Prop1", prop)
    for s in "RL":
        solve_limb(pose, *(f"Bip01_{s}_{b}" for b in ("UpperArm", "Forearm", "Hand")),
                   grips[s] @ prop, ELBOW_POLE[s])
        # The grip turns the hand with the blade, and a blade that whips overhead would bend the wrist
        # back past what it can take. Past WRIST_LIMIT the hand's turn is blended toward the neutral wrist
        # (its aim-pose relationship to the forearm), just enough to stay under the limit. The hand keeps
        # its place on the hilt; only its turn gives way.
        axis, hand_local, hand_scale, turn_cap = wrists[s]
        dev = wrist_dev(pose, s, axis)
        turn = wrist_turn(pose, s)
        if dev > WRIST_LIMIT or turn > turn_cap:
            fore_rot = pose.world[f"Bip01_{s}_Forearm"][:3, :3]
            neutral = (hand_local @ fore_rot).T
            grip = (pose.world[f"Bip01_{s}_Hand"][:3, :3] / hand_scale[:, None]).T
            k, angle = axis_angle(grip @ neutral.T)

            def turn(t):
                turned = rodrigues(k, angle * t) @ neutral
                world = pose.world[f"Bip01_{s}_Hand"].copy()
                # The vanilla hand carries a row scale; keep it on the left of the turn (scale @ rotation),
                # the form the .x keys write exactly. A turn left of the scale would shear the matrix.
                world[:3, :3] = hand_scale[:, None] * turned.T
                pose.set_world(f"Bip01_{s}_Hand", world)
                return max(wrist_dev(pose, s, axis) / WRIST_LIMIT, wrist_turn(pose, s) / turn_cap)

            # Bisect the blend: t=0 is the neutral wrist, which always fits both caps, t=1 the full grip
            # turn, which does not. Proportional steps stall where bend and twist answer the blend differently.
            lo, hi = 0.0, 1.0
            for _ in range(24):
                mid = (lo + hi) / 2
                if turn(mid) <= 1:
                    lo = mid
                else:
                    hi = mid
            turn(lo)
    pose.set_world("Bip01_Prop2", prop2 @ pose.world["Bip01_L_Hand"])
    return pose


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--pz", type=Path, default=DEFAULT_PZ, help="the game's projectzomboid folder")
    parser.add_argument("--out", type=Path, default=OUT)
    args = parser.parse_args()

    clip = xfile.XFile(args.pz / BASE)
    base = Pose(clip)
    aim = base.world["Bip01_Prop1"].copy()
    grips = {s: base.world[f"Bip01_{s}_Hand"] @ np.linalg.inv(aim) for s in "RL"}
    prop2 = base.world["Bip01_Prop2"] @ np.linalg.inv(base.world["Bip01_L_Hand"])
    wrists = {}
    for s in "RL":
        fore = base.position(f"Bip01_{s}_Hand") - base.position(f"Bip01_{s}_Forearm")
        fore /= np.linalg.norm(fore)
        rot = base.world[f"Bip01_{s}_Hand"][:3, :3]
        axis = int(np.argmax([abs(np.dot(rot[i], fore)) for i in range(3)]))
        scale = np.linalg.norm(rot, axis=1)
        hand_local = (rot / scale[:, None]) @ np.linalg.inv(base.world[f"Bip01_{s}_Forearm"][:3, :3])
        wrists[s] = (axis, hand_local, scale, wrist_turn(base, s) + WRIST_TWIST_MARGIN)
    base_turn = {s: np.degrees(wrist_turn(base, s)) for s in "RL"}

    for name, (seconds, keys, path) in MOVES.items():
        ticks = round(seconds * TICKS_PER_SECOND)
        frames = [(round(ticks * i / keys), frame(base, grips, prop2, aim, path, i / keys, wrists))
                  for i in range(keys + 1)]
        slip = max(np.linalg.norm((p.world[f"Bip01_{s}_Hand"] @ np.linalg.inv(p.world["Bip01_Prop1"]))[3, :3]
                                  - grips[s][3, :3]) for _, p in frames for s in "RL")
        slide = max(np.linalg.norm(p.position(f"Bip01_{s}_Foot") - base.position(f"Bip01_{s}_Foot"))
                    for _, p in frames for s in "RL")
        tips = [p.position("Bip01_Prop1") + p.world["Bip01_Prop1"][1, :3] * BLADE_LENGTH for _, p in frames]
        low = min(t[1] for t in tips)
        reach = max(-t[2] for t in tips)
        bend = max(np.degrees(wrist_dev(p, s, wrists[s][0])) for _, p in frames for s in "RL")
        turn = max(np.degrees(wrist_turn(p, s)) - base_turn[s] for _, p in frames for s in "RL")
        print(f"{name}: {keys + 1} keys over {seconds}s; hands slip {slip:.2g}, feet slide {slide:.2g}, "
              f"lowest tip {low:.3f}, furthest reach {reach:.3f}, wrist bend {bend:.1f} deg, "
              f"turn +{turn:.1f} deg over the grip's own")
        write(clip, frames, args.out / f"{name}.x", name)


if __name__ == "__main__":
    main()