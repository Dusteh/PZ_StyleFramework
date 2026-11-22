#!/usr/bin/env python3
"""Author the photon sword style's three heavy moves: an overhead slam, a wide cleave and a lunging
thrust, as one-pass Project Zomboid animations.

    python3 -I tools/anim/make_heavy.py [--pz PATH_TO_projectzomboid]

Starts from vanilla's two-handed aim (Bob_IdleAimBat, frame 0), the pose the sword is aimed in. Each
move is a weapon path (where the grip sits and where the blade points, as offsets from the aim pose)
through windup, strike, follow-through and recovery, with the torso yawing or leaning into the blow
and the body sinking into planted feet at the impact. Both arms are solved so each hand keeps its
vanilla grip on the hilt, turned as the grip turns it (the blade runs along Prop1's +Y), and Prop2
rides with the off hand. The blade's turn is taken by the arm, not the wrist: each frame the elbow
swings around the shoulder-to-hand line and the forearm rolls about its own (as a real arm takes a
twist) to keep the wrist as near its aim-pose turn as it can. The root stays put, as the game's own attack clips do: the power is in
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
from animlib import DEFAULT_PZ, Pose, ik, rotation_between, solve_leg, write
from pzanim.rotations import rodrigues

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "StyleFrameworkPhotonSword/Contents/mods/StyleFrameworkPhotonSword/common/media/anims_X/SFPS"
BASE = "media/anims_X/Bob/Bob_IdleAimBat.x"
BIND = "media/models_X/Skinned/MaleBody.x"
TICKS_PER_SECOND = 4800  # the game's clip tick rate (30 frames a second)
BLADE_LENGTH = 1.0       # grip to tip, for the reach metrics
BLADE_STEPS = 240        # steps the blade's turn is carried along its path over a whole move
# The arm that holds each grip. The hand may turn round the hilt (SPINS) and the elbow swing around the
# shoulder-to-hand line (SWINGS); the pick is the cheapest, costed in radians: twist past the aim pose's
# (split FOREARM_SHARE to the forearm's roll, the rest to the wrist; dearer past FREE_TWIST), wrist bend
# strain past FREE_STRAIN of WRIST_RANGE (a bent wrist reads worse than a turned forearm), how far
# the hand and elbow moved from their aim-pose places, and how far they moved since the last frame.
# Vanilla's own two-handed attacks bend the wrist up to about 65 degrees and twist the forearm and
# wrist about 100 past their aim; the costs keep ours well inside that.
SPINS = np.radians(np.arange(-120, 121, 10))
FULL_SPINS = np.radians(np.arange(-180, 180, 10))  # a carried blade (the slam) may need the hands all the way round
SWINGS = np.radians(np.arange(-80, 81, 10))
TWIST_STEP = np.radians(15)
TWISTS = np.arange(-np.pi, np.pi, TWIST_STEP)
FOREARM_SHARE = 0.5
# Wrist range from the bind pose (radians): vanilla's own two-handed and spear attacks stay within about
# this (Bob_Attack2H_Heavy*, Bob_AttackBat03, Bob_AttackSpear*), and the share of it that's free.
WRIST_RANGE = {"flex": np.radians(45), "extend": np.radians(60), "radial": np.radians(45), "ulnar": np.radians(55)}
FREE_STRAIN = 0.6
TWIST_COST = 0.3
FREE_TWIST = np.radians(120)
OVER_TWIST_COST = 3.0
BEND_COST = 2.0
SPIN_COST = 0.1
SWING_COST = 0.1
STEADY_COST = 1.5
MAX_STEP = np.radians(61)
BONE_STEP = np.radians(40)
BONE_STEP_PER_BLADE = 1.0

# The model's space: +X is the character's left, +Y up, -Z forward.
UP = np.array([0.0, 1.0, 0.0])
LEFT = np.array([1.0, 0.0, 0.0])
FWD = np.array([0.0, 0.0, -1.0])
CHEST = "Bip01_Spine1"  # the frame the elbows' swing is read in

# Each move: seconds, keys, whether the blade's roll is carried along its path (blade_turn; for a path that
# heads near the opposite of the aim, as the slam's strike does), and its path as (fraction, grip offset from the aim, blade direction,
# torso yaw degrees (positive turns left), torso lean degrees forward, sink). The strike is the
# third key; gen_sfps_animsets.py's hit fraction for the move matches it.
THROUGH = "through"  # a key's optional last field: the motion passes through it without stopping

MOVES = {
    # The aim grip sits at head height, about 0.15 right of the centre line; shoulder to wrist is only
    # about 0.27. The chop lifts the hands above the forehead on the centre line and drives them down to
    # the belly with the arms near straight.
    "SFPS_HeavySlam": (1.1, 33, True, [
        (0.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
        (0.22, (0.14, 0.12, 0.03), (0.0, 0.45, 0.89), 0, -6, 0.00),    # hands above the forehead, blade back
        (0.34, (0.15, 0.10, -0.03), (0.0, 0.97, -0.26), 0, 4, 0.02, THROUGH),  # over the top, swept through
        (0.45, (0.15, -0.20, -0.14), (0.0, -0.50, -0.87), 0, 18, 0.06),  # driven down to the belly, tip low
        (0.62, (0.15, -0.23, -0.11), (0.0, -0.70, -0.71), 0, 14, 0.05),  # follow-through, tip toward the floor
        (0.82, (0.10, 0.08, 0.03), (0.0, 0.80, 0.60), 0, -3, 0.00),    # raised back overhead, retracing the chop
        (1.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
    ]),
    "SFPS_HeavyCleave": (1.0, 30, False, [
        (0.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
        (0.22, (-0.28, 0.12, 0.22), (-0.70, 0.50, 0.51), -35, 0, 0.00),  # wound up to the right
        (0.50, (0.16, -0.06, -0.34), (0.85, 0.10, -0.52), 40, 4, 0.03),  # swept across to the left front
        (0.68, (0.22, -0.02, -0.10), (0.90, 0.05, 0.43), 50, 2, 0.02),  # wrapped out at the left side
        (1.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
    ]),
    "SFPS_HeavyThrust": (0.9, 27, False, [
        (0.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
        (0.20, (0.00, -0.06, 0.26), (0.0, 0.15, -0.99), 0, -4, 0.00),  # drawn back, blade level
        (0.50, (0.00, 0.00, -0.46), (0.0, 0.05, -1.00), 0, 14, 0.03),  # lunged out behind the point
        (0.64, (0.00, 0.00, -0.44), (0.0, 0.05, -1.00), 0, 14, 0.03),  # held extended
        (1.00, (0.00, 0.00, 0.00), None, 0, 0, 0.00),
    ]),
}


def through(key):
    return key[-1] == THROUGH


def key_turn(a, b):
    """How far the blade turns between two keys, the weight of their part of a stroke."""
    if a[2] is None or b[2] is None:
        return None
    da, db = np.array(a[2], float), np.array(b[2], float)
    return np.arccos(np.clip(np.dot(da, db) / np.linalg.norm(da) / np.linalg.norm(db), -1, 1))


def segment(keys, u):
    """The two keys around u and the eased fraction between them.

    A run of keys joined by through keys is one stroke: eased in at its first key and out at its last,
    and spread over its inner keys by how far the blade turns in each part, so it keeps its speed
    through them rather than stopping at each.
    """
    if u >= keys[-1][0]:
        return keys[-2][1:], keys[-1][1:], 1.0
    i = next(i for i in range(len(keys) - 1) if u <= keys[i + 1][0])
    start, end = i, i + 1
    while start > 0 and through(keys[start]):
        start -= 1
    while end < len(keys) - 1 and through(keys[end]):
        end += 1
    f = (u - keys[start][0]) / (keys[end][0] - keys[start][0])
    f = f * f * (3 - 2 * f)
    parts = [key_turn(a, b) for a, b in zip(keys[start:end], keys[start + 1:end + 1])]
    if any(w is None for w in parts):  # no blade to measure by: spread by time
        parts = [b[0] - a[0] for a, b in zip(keys[start:end], keys[start + 1:end + 1])]
    parts = [max(w, 1e-6) for w in parts]
    at = f * sum(parts)
    for j, w in enumerate(parts):
        if at <= w or j == len(parts) - 1:
            return keys[start + j][1:], keys[start + j + 1][1:], min(at / w, 1.0)
        at -= w


def lerp(a, b, f):
    return tuple(x + (y - x) * f for x, y in zip(a, b))


def unit_rot(m):
    """Column-vector rotation of a row-vector world matrix, its row scale removed."""
    r = m[:3, :3]
    return (r / np.linalg.norm(r, axis=1)[:, None]).T


def angle_of(c):
    return np.arccos(np.clip((np.trace(c) - 1) / 2, -1, 1))


def frame_from(local_a, local_b, world_a, world_b):
    """The rotation turning local direction a onto world a with local b, as near as it can, onto world b."""
    def basis(x, y):
        x = x / np.linalg.norm(x)
        y = y - x * np.dot(x, y)
        y /= np.linalg.norm(y)
        return np.column_stack([x, y, np.cross(x, y)])
    return basis(world_a, world_b) @ basis(local_a, local_b).T


def twist_split(d, axis):
    """d = Rot(axis, twist) @ swing: the twist (radians) about axis, and the swing's angle."""
    best = min((angle_of(rodrigues(axis, -r) @ d), r) for r in TWISTS)
    lo, hi = best[1] - TWIST_STEP, best[1] + TWIST_STEP
    for _ in range(20):  # golden refinement around the grid's best
        m1, m2 = lo + (hi - lo) * 0.382, lo + (hi - lo) * 0.618
        if angle_of(rodrigues(axis, -m1) @ d) < angle_of(rodrigues(axis, -m2) @ d):
            hi = m2
        else:
            lo = m1
    r = (lo + hi) / 2
    return r, angle_of(rodrigues(axis, -r) @ d)


class Arm:
    """One arm's structure. The elbow is a hinge, its axis fixed in both bones' frames (read from the
    aim pose, where the elbow is bent), so a solved arm never twists at the elbow by accident; what
    twist the grip needs goes, on purpose, FOREARM_SHARE to the forearm's roll (pronation, as a real
    forearm turns) and the rest to the wrist. The wrist's bend is judged anatomically, from the bind
    pose (hand straight, palm down): flexion, extension, and deviation toward the thumb or little finger."""

    def __init__(self, base, bind, s, spins=None):
        self.s = s
        self.spins = SPINS if spins is None else spins
        self.names = tuple(f"Bip01_{s}_{b}" for b in ("UpperArm", "Forearm", "Hand"))
        S, E, W = (base.position(n) for n in self.names)
        U, F, H = (unit_rot(base.world[n]) for n in self.names)
        self.a, self.b = np.linalg.norm(E - S), np.linalg.norm(W - E)
        hinge = np.cross(E - S, W - E)
        hinge /= np.linalg.norm(hinge)
        self.upper_local = (U.T @ (E - S) / self.a, U.T @ hinge)
        self.fore_local = (F.T @ (W - E) / self.b, F.T @ hinge)
        self.fore_axis = self.fore_local[0]   # the forearm's line, in its own frame
        self.hand_rel = F.T @ H                # the aim pose's hand turn against the forearm
        # The aim pose's elbow direction off the shoulder-to-hand line, in the chest's frame so it
        # turns with the torso: swing 0 is the aim pose's own elbow.
        line = (W - S) / np.linalg.norm(W - S)
        out = (E - S) - line * np.dot(E - S, line)
        self.pole_local = unit_rot(base.world[CHEST]).T @ (out / np.linalg.norm(out))
        # The bind pose's wrist: palm down. Flexion turns about palm x line, deviation about the palm's
        # normal (toward the thumb is positive on the right hand, negative on the left).
        Fb, Hb = (unit_rot(bind[n]) for n in self.names[1:])
        self.bind_rel = Fb.T @ Hb
        palm = Fb.T @ -UP
        palm -= self.fore_axis * np.dot(palm, self.fore_axis)
        self.palm = palm / np.linalg.norm(palm)
        self.flex_axis = np.cross(self.fore_axis, self.palm)
        self.radial_sign = 1.0 if s == "R" else -1.0

    def wrist(self, F, H):
        """(flexion, radial deviation) in radians of hand H on forearm F, twist taken out."""
        d = (F.T @ H) @ self.bind_rel.T
        twist, _ = twist_split(d, self.fore_axis)
        sw = rodrigues(self.fore_axis, -twist) @ d
        angle = angle_of(sw)
        if angle < 1e-6:
            return 0.0, 0.0
        v = np.array([sw[2, 1] - sw[1, 2], sw[0, 2] - sw[2, 0], sw[1, 0] - sw[0, 1]])
        v *= angle / np.linalg.norm(v)
        return float(np.dot(v, self.flex_axis)), float(np.dot(v, self.palm)) * self.radial_sign

    def strain(self, F, H):
        """How far the wrist is toward its limits: 1 at the edge of WRIST_RANGE."""
        flex, radial = self.wrist(F, H)
        f = flex / (WRIST_RANGE["flex"] if flex > 0 else WRIST_RANGE["extend"])
        r = radial / (WRIST_RANGE["radial"] if radial > 0 else WRIST_RANGE["ulnar"])
        return np.hypot(f, r)

    def solve(self, pose, target, swing):
        """The hinge arm reaching target, its elbow swung by swing around the shoulder-to-hand line:
        (upper, forearm) world rotations and the twist past the aim pose's the grip needs."""
        S = pose.position(self.names[0])
        line = (target[3, :3] - S) / np.linalg.norm(target[3, :3] - S)
        pole = rodrigues(line, swing) @ (unit_rot(pose.world[CHEST]) @ self.pole_local)
        _, E, W = ik.two_bone(S, target[3, :3], self.a, self.b, pole, (self.a + self.b) * 0.999)
        hinge = np.cross(E - S, W - E)
        if np.linalg.norm(hinge) < 1e-6:
            hinge = np.cross(E - S, pole)
        U = frame_from(*self.upper_local, E - S, hinge)
        F = frame_from(*self.fore_local, W - E, hinge)
        twist, _ = twist_split((F.T @ unit_rot(target)) @ self.hand_rel.T, self.fore_axis)
        return U, F @ rodrigues(self.fore_axis, twist * FOREARM_SHARE), twist

    def candidates(self, pose, grip, prop):
        """Every way to hold the grip this frame: the hand turned round the hilt (still wrapped round
        it, as a real hand regrips) and the elbow swung. Each is (spin, swing, twist, cost, placement)."""
        out = []
        for spin in self.spins:
            target = spun(grip, spin) @ prop
            H = unit_rot(target)
            for swing in SWINGS:
                U, F, twist = self.solve(pose, target, swing)
                cost = (TWIST_COST * abs(twist) + OVER_TWIST_COST * max(0.0, abs(twist) - FREE_TWIST)
                        + BEND_COST * max(0.0, self.strain(F, H) - FREE_STRAIN)
                        + SPIN_COST * abs(spin) + SWING_COST * abs(swing))
                out.append((spin, swing, twist, cost, (U, F, target)))
        return out

    def apply(self, pose, placement):
        U, F, target = placement
        for name, rot in zip(self.names[:2], (U, F)):
            world = pose.world[name].copy()
            world[:3, :3] = rot.T * np.linalg.norm(world[:3, :3], axis=1)[:, None]
            pose.set_world(name, world)
        pose.set_world(self.names[2], target)


def steadiest(frames, blade_steps):
    """The cheapest run of candidates through the move (Viterbi), pinned to the aim pose's own arm at
    the first and last frames, paying STEADY_COST per radian the hand, elbow or twist moves between
    frames, and never more than MAX_STEP of hand turn or elbow swing between two keys, nor a forearm or hand
    turning more than BONE_STEP plus BONE_STEP_PER_BLADE times the blade's own turn that key (blade_steps). A twist is never wrapped: a jump across
    half a turn costs the whole turn."""
    pinned = lambda c: abs(c[0]) < 1e-9 and abs(c[1]) < 1e-9
    total = np.array([c[3] if pinned(c) else np.inf for c in frames[0]])
    back = []
    for prev, cur, blade in zip(frames, frames[1:], blade_steps):
        pv = np.array([[c[0], c[1], c[2]] for c in prev])
        cv = np.array([[c[0], c[1], c[2]] for c in cur])
        step_size = np.abs(cv[:, None, :] - pv[None, :, :])
        move = STEADY_COST * step_size.sum(axis=2)
        # A hand that turns round the hilt or an elbow that swings more than MAX_STEP in a key reads as a
        # regrip snapping; no run may take one.
        # What shows is each bone's own turn: no forearm or hand may turn more than BONE_STEP, plus
        # BONE_STEP_PER_BLADE times the blade's own turn that key (fast swings hide a little regrip).
        limit = BONE_STEP + BONE_STEP_PER_BLADE * blade
        for bones in (lambda c: c[4][1], lambda c: unit_rot(c[4][2])):  # forearm, then hand
            pf = np.array([bones(c).reshape(-1) for c in prev])
            cf = np.array([bones(c).reshape(-1) for c in cur])
            # trace(A.T @ B) is the elementwise product summed: the turn between every pair at once.
            move[np.arccos(np.clip((cf @ pf.T - 1) / 2, -1, 1)) > limit] = np.inf
        step = total[None, :] + move
        back.append(step.argmin(axis=1))
        total = step.min(axis=1) + np.array([c[3] for c in cur])
    total = np.where([pinned(c) for c in frames[-1]], total, np.inf)
    path = [int(total.argmin())]
    for b in reversed(back):
        path.append(int(b[path[-1]]))
    return [frame[i] for frame, i in zip(frames, reversed(path))]


def spun(grip, spin):
    """A grip turned about the hilt's line (Prop1's +Y through its origin): the hand wrapped round the
    hilt at another angle, still on it."""
    c, n = np.cos(spin), np.sin(spin)
    turn = np.eye(4)
    turn[0, 0], turn[0, 2], turn[2, 0], turn[2, 2] = c, -n, n, c
    return grip @ turn


def blade_direction(aim, keys, u, arc=True):
    """The blade's direction at u: along the great circle between the keys around it (arc), or a straight
    blend of the two. A straight blend between near-opposite directions cuts through the sphere and whips
    the blade over in a frame."""
    a, b, f = segment(keys, u)
    da = np.array(a[1], float) if a[1] is not None else aim[1, :3]
    db = np.array(b[1], float) if b[1] is not None else aim[1, :3]
    if not arc:
        d = da + (db - da) * f
        return d / np.linalg.norm(d)
    da, db = da / np.linalg.norm(da), db / np.linalg.norm(db)
    angle = np.arccos(np.clip(np.dot(da, db), -1, 1))
    if angle < 1e-6:
        return da
    return (np.sin((1 - f) * angle) * da + np.sin(f * angle) * db) / np.sin(angle)


def blade_turn(aim, keys, u, steps=BLADE_STEPS):
    """The blade's world turn at u (row-vector form: the aim's matrix times it), carried along its path from
    the aim by small steps (parallel transport), so the blade never rolls about its own line. Turning the
    aim's blade straight onto each frame's direction instead spins its roll wherever the path heads near
    the opposite of the aim, as the slam does. What roll the closed path leaves at its end is spread over
    the move, so the clip still ends on the aim pose."""
    def carry(upto):
        turn, prev = np.eye(3), aim[1, :3] / np.linalg.norm(aim[1, :3])
        n = max(1, int(np.ceil(steps * upto)))
        for i in range(1, n + 1):
            d = blade_direction(aim, keys, upto * i / n)
            turn = rotation_between(prev, d) @ turn
            prev = d
        return turn, prev
    turn, d = carry(u)
    end, _ = carry(1.0)
    axis0 = aim[1, :3] / np.linalg.norm(aim[1, :3])
    c = end  # a pure roll about the aim's blade line, when the path closes
    leftover = np.arctan2(np.dot(axis0, [c[2, 1] - c[1, 2], c[0, 2] - c[2, 0], c[1, 0] - c[0, 1]]),
                          np.trace(c) - 1)
    turn = rodrigues(d, -leftover * u) @ turn
    return turn.T


def body(base, grips, aim, keys, u, carried):
    """One frame's body and weapon, arms not yet placed: (pose, Prop1's world)."""
    a, b, f = segment(keys, u)
    offset = lerp(a[0], b[0], f)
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
    if carried:
        prop[:3, :3] = aim[:3, :3] @ blade_turn(aim, keys, u)
    else:
        prop[:3, :3] = aim[:3, :3] @ rotation_between(aim[1, :3], blade_direction(aim, keys, u, False)).T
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
    return pose, prop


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
    # The bind pose, from the body model's skin offsets: an animation's own offsets are its first frame.
    bind = {n: np.linalg.inv(o) for n, _, _, o in xfile.XFile(args.pz / BIND).skins}
    for name, (seconds, keys, carried, path) in MOVES.items():
        ticks = round(seconds * TICKS_PER_SECOND)
        arms = {s: Arm(base, bind, s, FULL_SPINS if carried else None) for s in "RL"}
        bodies = [body(base, grips, aim, path, i / keys, carried) for i in range(keys + 1)]
        blade_steps = [angle_of(unit_rot(a).T @ unit_rot(b)) for (_, a), (_, b) in zip(bodies, bodies[1:])]
        for s in "RL":
            for (pose, _), pick in zip(bodies, steadiest([arms[s].candidates(pose, grips[s], prop)
                                                          for pose, prop in bodies], blade_steps)):
                arms[s].apply(pose, pick[4])
        for pose, _ in bodies:
            pose.set_world("Bip01_Prop2", prop2 @ pose.world["Bip01_L_Hand"])
        frames = [(round(ticks * i / keys), pose) for i, (pose, _) in enumerate(bodies)]
        # A hand may turn round the hilt, so slip is its distance off the hilt's line, not off its grip.
        def off_line(p, s):
            rel = (p.world[f"Bip01_{s}_Hand"] @ np.linalg.inv(p.world["Bip01_Prop1"]))[3, :3]
            return abs(np.hypot(rel[0], rel[2]) - np.hypot(grips[s][3, 0], grips[s][3, 2]))
        slip = max(off_line(p, s) for _, p in frames for s in "RL")
        slide = max(np.linalg.norm(p.position(f"Bip01_{s}_Foot") - base.position(f"Bip01_{s}_Foot"))
                    for _, p in frames for s in "RL")
        tips = [p.position("Bip01_Prop1") + p.world["Bip01_Prop1"][1, :3] * BLADE_LENGTH for _, p in frames]
        low = min(t[1] for t in tips)
        reach = max(-t[2] for t in tips)
        worst = {}
        for _, p in frames:
            for s in "RL":
                arm = arms[s]
                F, H = (unit_rot(p.world[n]) for n in arm.names[1:])
                twist, _ = twist_split((F.T @ H) @ arm.hand_rel.T, arm.fore_axis)
                flex, radial = arm.wrist(F, H)
                w = worst.setdefault(s, [0.0, 0.0, 0.0])
                w[0] = max(w[0], abs(np.degrees(twist)))
                w[1] = max(w[1], abs(np.degrees(flex)))
                w[2] = max(w[2], abs(np.degrees(radial)))
        wrist = ", ".join(f"{s} twist {w[0]:.0f} flex {w[1]:.0f} dev {w[2]:.0f}" for s, w in worst.items())
        print(f"{name}: {keys + 1} keys over {seconds}s; hands slip {slip:.2g}, feet slide {slide:.2g}, "
              f"lowest tip {low:.3f}, furthest reach {reach:.3f}; wrists (deg): {wrist}")
        write(clip, frames, args.out / f"{name}.x", name)


if __name__ == "__main__":
    main()