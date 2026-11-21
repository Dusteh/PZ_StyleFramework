"""Writing a clip's animation as a .x AnimationSet, laid out as the game's own clips are (each bone's S, R and T keys,
in that order). Vendored from pz_modtools by sync.py: edit it there, not here.

    tracks = [(bone, [(tick, scale, rotation_key, translation), ...]), ...]
    text = animation_set("MyClip", tracks)

A bone's rotation keys are kept in one hemisphere (each the one of q and -q nearest the key before), so the game's
interpolation between them takes the short way round.
"""
import numpy as np

TICKS = 4800  # AnimTicksPerSecond, the game's


def fmt(values):
    return ",".join("%.6f" % v for v in values)


def animation_set(name, tracks):
    lines = ["AnimationSet %s {" % name]
    for bone, keys in tracks:
        rotations, prev = [], None
        for _, _, q, _ in keys:
            q = np.asarray(q, dtype=float)
            if prev is not None and np.dot(prev, q) < 0:
                q = -q
            rotations.append(q)
            prev = q
        lines += [" Animation {", "  { %s }" % bone]
        for kind, key_type, values in (("S", 1, [k[1] for k in keys]), ("R", 0, rotations),
                                       ("T", 2, [k[3] for k in keys])):
            lines += ["  AnimationKey %s {" % kind, "   %d;" % key_type, "   %d;" % len(keys)]
            for i, (key, v) in enumerate(zip(keys, values)):
                end = ";;;" if i == len(keys) - 1 else ";;,"
                lines.append("   %d;%d;%s%s" % (key[0], len(v), fmt(v), end))
            lines.append("  }")
        lines.append(" }")
    lines.append("}")
    return "\n".join(lines) + "\n"
