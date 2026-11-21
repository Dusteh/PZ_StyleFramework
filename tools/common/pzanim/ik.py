"""Two-bone inverse kinematics (an arm or a leg). Vendored from pz_modtools by sync.py: edit it there, not here."""
import numpy as np


def two_bone(root, target, a, b, pole, max_reach):
    """A limb of bones a and b long from root reaching for target, its joint bending toward pole: (the upper bone's
    direction, the joint's position, where the end lands). A target farther than max_reach (just short of a + b, so
    the joint stays bent) is reached for along the same line."""
    d = target - root
    dist = min(np.linalg.norm(d), max_reach)
    dd = d / np.linalg.norm(d)
    perp = pole - dd * np.dot(pole, dd)
    n = np.linalg.norm(perp)
    perp = perp / n if n > 1e-9 else perp  # a pole along the reach: no bend to take
    cos_a = np.clip((a * a + dist * dist - b * b) / (2 * a * dist), -1, 1)
    upper = dd * cos_a + perp * np.sqrt(1 - cos_a * cos_a)
    return upper, root + upper * a, root + dd * dist
