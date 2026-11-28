"""Runs inside Blender (pz_modtools' pipeline): authors a new action that walks (root and legs from the imported
walk clip) while the spine up holds the guard pose, so the exported clip shows the guard while walking without
rooting the player (a standing pose node out-prioritizes the walk; a bone mask over the walk does not move them
either).

Keys are written the way pzblend's own import_clip writes them (a fresh action, set_pose, keyframe_insert):
inserting into a copied action's slot silently does nothing on Blender 5.3. The guard's upper body rides the
walk's root: each frame its world matrices are re-based from the guard's root onto the walk's root at that tick.

Usage (from make_guard_walk.py):
  blender --background --python guard_walk_mix.py -- BLEND GUARD.x ACTION MODTOOLS WALK.x
"""

import sys

import bpy
import numpy as np

args = sys.argv[sys.argv.index("--") + 1:]
blend, guard_path, action_name, modtools, walk_path = args
sys.path.insert(0, modtools + "/blender")
sys.path.insert(0, modtools + "/common")
from pzanim import xfile  # noqa: E402
from pzblend import rig as pzrig  # noqa: E402

bpy.ops.wm.open_mainfile(filepath=blend)
rig = bpy.data.objects["PZRig"]

guard = xfile.XFile(guard_path)
gworld = guard.world_matrices(guard.local_matrices(0))
walk = xfile.XFile(walk_path)
ticks = sorted({t for keys in walk.keys.values() for frames in keys.values() for t, _ in frames})

# The walk keeps the root, the pelvis and the legs; everything else holds the guard.
EXCLUDE = {"Dummy01", "Bip01", "Translation_Data", "Bip01_Pelvis"}
upper = {b.name for b in rig.data.bones
         if b.name not in EXCLUDE and b.name in gworld and
         not any(s in b.name for s in ("_Thigh", "_Calf", "_Foot", "_Toe"))}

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
        onto_walk = world["Bip01"] @ np.linalg.inv(gworld["Bip01"])
        for bone in upper:
            world[bone] = onto_walk @ gworld[bone]
        previous = pzrig.set_pose(rig, world, previous)
        frame = tick * 30 / walk.ticks
        for pb in rig.pose.bones:
            for path in ("location", "rotation_quaternion", "scale"):
                pb.keyframe_insert(path, frame=frame, group=pb.name)
finally:
    prefs.keyframe_new_interpolation_type = old_interp
action["pz_ticks"] = walk.ticks
action.use_frame_range = True
action.frame_start, action.frame_end = ticks[0] * 30 / walk.ticks, ticks[-1] * 30 / walk.ticks

bpy.ops.wm.save_as_mainfile(filepath=blend)
print(f"guard_walk_mix action={action_name} frames={len(ticks)} upper={len(upper)}")