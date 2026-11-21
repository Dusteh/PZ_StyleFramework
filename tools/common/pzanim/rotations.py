"""Rotations for .x animation work: axis-angle, the smallest rotation between two directions, and quaternion keys.

Matrices in .x files are row-vector (DirectX) matrices: a point p in a bone's space is p @ local @ parent's world.
A rotation key (w, x, y, z) is the quaternion of the local matrix's 3x3 read as a column-vector matrix (checked
against the game's own clips by both repos' tools). Vendored from pz_modtools by sync.py: edit it there, not here.
"""
import numpy as np


def rodrigues(axis, angle):
    """Column-vector rotation by angle (radians) about a unit axis."""
    k = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    return np.eye(3) + np.sin(angle) * k + (1 - np.cos(angle)) * k @ k


def toward(a, b, flip_axis=None):
    """The smallest column-vector rotation taking direction a onto direction b. Opposite directions turn half way
    round flip_axis (a unit axis across a; default one worked out from a)."""
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    v = np.cross(a, b)
    c = float(a @ b)
    if np.linalg.norm(v) < 1e-9:
        if c > 0:
            return np.eye(3)
        if flip_axis is None:
            other = np.array([1., 0., 0.]) if abs(a[0]) < .9 else np.array([0., 1., 0.])
            flip_axis = np.cross(a, other)
            flip_axis /= np.linalg.norm(flip_axis)
        return rodrigues(flip_axis, np.pi)
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


def quat_matrix(q):
    """The rotation (row-vector form) of a .x rotation key (w, x, y, z)."""
    w, x, y, z = q
    # .x keys store the rotation's conjugate relative to the usual column-vector form, so the usual column-vector
    # matrix is the row-vector matrix here.
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
        [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
        [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)],
    ])


def matrix_quat(m, positive_w=False):
    """The .x rotation key of a rotation matrix (inverse of quat_matrix); with positive_w, the one of the pair
    (q, -q) whose w isn't negative."""
    m = np.asarray(m)[:3, :3]
    trace = m[0, 0] + m[1, 1] + m[2, 2]
    if trace > 0:
        s = np.sqrt(trace + 1) * 2
        q = [s / 4, (m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s]
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = np.sqrt(1 + m[0, 0] - m[1, 1] - m[2, 2]) * 2
        q = [(m[2, 1] - m[1, 2]) / s, s / 4, (m[0, 1] + m[1, 0]) / s, (m[0, 2] + m[2, 0]) / s]
    elif m[1, 1] > m[2, 2]:
        s = np.sqrt(1 + m[1, 1] - m[0, 0] - m[2, 2]) * 2
        q = [(m[0, 2] - m[2, 0]) / s, (m[0, 1] + m[1, 0]) / s, s / 4, (m[1, 2] + m[2, 1]) / s]
    else:
        s = np.sqrt(1 + m[2, 2] - m[0, 0] - m[1, 1]) * 2
        q = [(m[1, 0] - m[0, 1]) / s, (m[0, 2] + m[2, 0]) / s, (m[1, 2] + m[2, 1]) / s, s / 4]
    q = np.array(q)
    q = q / np.linalg.norm(q)
    return -q if positive_w and q[0] < 0 else q


def srt_matrix(s, r, t):
    """A local matrix from a .x key's scale, rotation key and translation."""
    m = np.eye(4)
    m[:3, :3] = np.diag(s) @ quat_matrix(r)
    m[3, :3] = t
    return m
