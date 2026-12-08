"""Runs inside Blender (pz_modtools' pipeline): authors a new action that walks (root,
pelvis and legs from the imported walk clip) while the upper body holds the standing
guard pose, so the exported clip shows the guard while walking without rooting the
player.

Composition (row-vector .x world matrices, v_world = v_local @ M_world):
- Dummy01, Translation_Data, Bip01, Bip01_Pelvis, and both legs keep their exact
  Bob_Walk world transforms.
- Bip01_Spine keeps Bob_Walk's world position and slerps its world rotation halfway
  between Bob_Walk and the standing guard, splitting any pelvis-to-chest yaw smoothly
  across the waist.
- Bip01_Spine1 and all of its descendants, plus Bip01_Prop1/Prop2 (parented to Bip01
  in PZ's skeleton), keep the standing guard's exact world orientation and rigid
  relative layout, translated rigidly to attach cleanly to the blended Bip01_Spine
  each frame.

Keys are written the way pzblend's own import_clip writes them (a fresh action,
set_pose, keyframe_insert): inserting into a copied action's slot silently does
nothing on Blender 5.3.

Usage (from make_guard_walk.py):
  blender --background --python guard_walk_mix.py --
      BLEND GUARD.x ACTION MODTOOLS WALK.x
"""

import importlib
import sys

import bpy
import numpy as np


def _from_import(package, name):
    """`from package import name`, done at runtime (after the sys.path change below).

    Mirrors the import statement: import the package, fall back to importing the
    submodule when the package has no such attribute, then bind the attribute.
    """
    module = importlib.import_module(package)
    if not hasattr(module, name):
        try:
            importlib.import_module(f"{package}.{name}")
        except ModuleNotFoundError as exc:
            if exc.name != f"{package}.{name}":
                raise
    try:
        return getattr(module, name)
    except AttributeError:
        path = getattr(module, "__file__", None)
        where = path if isinstance(path, str) else "unknown location"
        raise ImportError(f"cannot import name {name!r} from {package!r} ({where})",
                          name=package, path=path) from None


args = sys.argv[sys.argv.index("--") + 1:]
blend, guard_path, action_name, modtools, walk_path = args
sys.path.insert(0, modtools + "/blender")
sys.path.insert(0, modtools + "/common")
xfile = _from_import("pzanim", "xfile")
matrix_quat = _from_import("pzanim.rotations", "matrix_quat")
quat_matrix = _from_import("pzanim.rotations", "quat_matrix")
pzrig = _from_import("pzblend", "rig")

SPINE_BLEND = 0.5
PROPS = {"Bip01_Prop1", "Bip01_Prop2"}


def slerp_rot(r0, r1, t):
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


def is_descendant_or_self(bone, ancestor_name):
    cur = bone
    while cur is not None:
        if cur.name == ancestor_name:
            return True
        cur = cur.parent
    return False


bpy.ops.wm.open_mainfile(filepath=blend)
rig = bpy.data.objects["PZRig"]

guard = xfile.XFile(guard_path)
gworld = guard.world_matrices(guard.local_matrices(0))
g_spine1_local = gworld["Bip01_Spine1"] @ np.linalg.inv(gworld["Bip01_Spine"])

walk = xfile.XFile(walk_path)
ticks = sorted({t for keys in walk.keys.values()
                for frames in keys.values() for t, _ in frames})

upper_chest_up = {b.name for b in rig.data.bones
                  if (is_descendant_or_self(b, "Bip01_Spine1") or b.name in PROPS)
                  and b.name in gworld}

scene = bpy.context.scene
scene.render.fps, scene.render.fps_base = 30, 1
prefs = bpy.context.preferences.edit
old_interp = prefs.keyframe_new_interpolation_type
prefs.keyframe_new_interpolation_type = "LINEAR"
rig.animation_data_create()
stale = bpy.data.actions.get(action_name)   # a previous run's mix in this scratch blend
if stale:
    bpy.data.actions.remove(stale)
action = bpy.data.actions.new(action_name)
action.use_fake_user = True
rig.animation_data.action = action
previous = None
try:
    for tick in ticks:
        world = walk.world_matrices(walk.local_matrices(tick))
        spine = world["Bip01_Spine"].copy()
        spine[:3, :3] = slerp_rot(spine[:3, :3], gworld["Bip01_Spine"][:3, :3],
                                  SPINE_BLEND)
        world["Bip01_Spine"] = spine
        spine1_attach = (g_spine1_local @ spine)[3, :3]
        shift = spine1_attach - gworld["Bip01_Spine1"][3, :3]
        for bone in upper_chest_up:
            m = gworld[bone].copy()
            m[3, :3] += shift
            world[bone] = m
        previous = pzrig.set_pose(rig, world, previous)
        frame = tick * 30 / walk.ticks
        for pb in rig.pose.bones:
            for path in ("location", "rotation_quaternion", "scale"):
                pb.keyframe_insert(path, frame=frame, group=pb.name)
finally:
    prefs.keyframe_new_interpolation_type = old_interp
action["pz_ticks"] = walk.ticks
action.use_frame_range = True
action.frame_start, action.frame_end = (ticks[0] * 30 / walk.ticks,
                                       ticks[-1] * 30 / walk.ticks)

bpy.ops.wm.save_as_mainfile(filepath=blend)
print(f"guard_walk_mix action={action_name} frames={len(ticks)} "
      f"upper={len(upper_chest_up)}")
