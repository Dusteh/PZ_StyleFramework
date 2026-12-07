#!/usr/bin/env python3
"""Writes Style Framework's move library: the moves a player can put in a chain of their own (SF_Moves.lua).

    python3 tools/gen_move_library.py

For each move in MOVES it writes:
  - an AnimSet node of our own in the game's melee state, media/AnimSets/player/melee/library/SFMove<Name>.xml.
    It needs only SFMove (the move's id) and AimFloorAnim false, so it plays under whichever style's chain names
    it, and carries the game's attack events, so the game's hit check, sounds and melee delay run on it. It names
    one of the game's own clips; nothing is copied from the game's nodes or clips. Library ids ("sf.") can't
    collide with a style's own move names.

    The game picks a state's node by m_ConditionPriority, then by how many conditions it has (AnimNode.
    compareSelectionConditions); m_Priority plays no part. The game's own swings (1HDefault, 2HDefault, ...) have
    two conditions and no condition priority, as many as ours, so without one ours would tie with them and lose.
    m_ConditionPriority 10 puts them above every node of the game's melee state whenever SFMove holds a library
    id, which happens only when the player chose that move.
  - its registration in media/lua/shared/StyleFramework/SF_MoveLibrary.lua (SF.registerMove), with its grip: the
    one-handed and knife swings are held in the main hand ("one"), the rest in both hands ("two"). Before each
    swing the weapon moves to that grip (SF_Grip.lua).
It also writes the guard pose library (POSES): what the character holds up while the Guard key is down
(SF.registerGuardPose, in SF_GuardLibrary.lua), each one of the game's own held aim loops named by our own nodes:
  - media/AnimSets/player/idle/SFGuard<Name>.xml standing (SFWalking false), and SFGuard<Name>Walk.xml in each
    walk-speed folder (movement, strafe, aim-strafe) playing SF_GuardWalk<Name>: the pose baked over the game's
    walk by tools/make_guard_walk.py (pz_modtools' Blender pipeline), so the guard shows while walking without
    rooting the player (a standing pose over the walk roots them). Running and sprinting keep the game's run.
They need SFGuard true and SFGuardPose (the pose's id), plus SFWalking and SFDodging false (standing) or SFWalking
true, SFDodging and sneaking false (walking). m_ConditionPriority 120 standing, 130 walking, above the game's
idles and walks and Photon Sword's held rest (80).
And the rest pose library (REST_POSES): what the character holds standing or walking with a melee weapon, not
aiming or guarding (SF.registerRestPose, in the same file), the game's own weapon idles, in idle/SFRest<Name>.xml
only (standing still: walking is driven by the walk clip's own motion, so an idle there would stop the character),
which need SFRestPose (the pose's id) and sneaking false, at m_ConditionPriority 100: above the game's idles and
Photon Sword's rest, below a guard pose. And the sneak pose library (SNEAK_POSES), the same while sneaking (the
game's sneaking idles, idle/SFSneak<Name>.xml, needing SFSneakPose and sneaking true).
Names and groups are translation keys, in shared/Translate/EN/UI.json.

Each move's hit point and zombie hit reaction are the game's own node's for that swing (the game's melee
AnimSets: 0.25 for all but the spear charge's 0.2; HeadLeft for side swings, HeadTop overheads, Uppercut
uppercuts and the knife, HeadRight the spear's thrusts). A critical-hit clip played as a move is an ordinary
hit: the game decides criticals itself. Re-run after changing MOVES; the committed files must match what it
writes.
"""

import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
MEDIA = os.path.join(ROOT, "StyleFramework", "Contents", "mods", "StyleFramework", "42", "media")
NODES = os.path.join(MEDIA, "AnimSets", "player", "melee", "library")
LUA = os.path.join(MEDIA, "lua", "shared", "StyleFramework", "SF_MoveLibrary.lua")
POSE_LUA = os.path.join(MEDIA, "lua", "shared", "StyleFramework", "SF_GuardLibrary.lua")
IDLE_DIR = os.path.join(MEDIA, "AnimSets", "player", "idle")
# Where a walking character looks for its clip: the guard-walk nodes go in each walk-speed state. Running and
# sprinting keep the game's run (the baked clips are walks).
GUARD_WALK_FOLDERS = ("movement", "strafe", "aim-strafe")

ONE_HANDED_GROUPS = {"OneHanded", "Knife"}

# (id, node name, the game's clip, grip). Held aim loops from the game's own aiming: low spear guard, the bat's
# ready, the heavy weapon's ready, and the one-handed ready.
POSES = [
    ("sf.guard_spear", "Spear", "Bob_IdleAimSpear", "two"),
    ("sf.guard_bat", "Bat", "Bob_IdleAimBat", "two"),
    ("sf.guard_heavy", "Heavy", "Bob_IdleAim2H_Heavy", "two"),
    ("sf.guard_1h", "OneHand", "Bob_IdleAim1Hand", "one"),
]

# (id, node name, the game's clip, grip). The game's own weapon idles: one-handed, two-handed (bat), heavy.
REST_POSES = [
    ("sf.rest_1h", "OneHand", "Bob_Idle", "one"),
    ("sf.rest_bat", "Bat", "Bob_IdleBat", "two"),
    ("sf.rest_heavy", "Heavy", "Bob_Idle2H_Heavy", "two"),
]

# (id, node name, the game's clip, grip). The game's own sneaking idles: one-handed, two-handed (bat), heavy.
SNEAK_POSES = [
    ("sf.sneak_1h", "OneHand", "Bob_IdleSneak", "one"),
    ("sf.sneak_bat", "Bat", "Bob_IdleSneak_Bat", "two"),
    ("sf.sneak_heavy", "Heavy", "Bob_IdleSneak_2H_Heavy", "two"),
]

# (id, node name, the game's clip, grip). The game's own aiming stances: one-handed, bat, heavy, spear.
AIM_POSES = [
    ("sf.aim_1h", "OneHand", "Bob_IdleAim1Hand", "one"),
    ("sf.aim_bat", "Bat", "Bob_IdleAimBat", "two"),
    ("sf.aim_heavy", "Heavy", "Bob_IdleAim2H_Heavy", "two"),
    ("sf.aim_spear", "Spear", "Bob_IdleAimSpear", "two"),
]

POSE_NODE = """<?xml version="1.0" encoding="utf-8"?>
<!-- Style Framework's {kind} pose "{id}" ({where}): our own node naming the clip ({clip}). It needs
     {needs}. Written by tools/gen_move_library.py. -->
<animNode>
\t<m_Name>SF{Kind}{node}{suffix}</m_Name>
\t<m_AnimName>{clip}</m_AnimName>
\t<m_Priority>260</m_Priority>
\t<m_ConditionPriority>{priority}</m_ConditionPriority>
\t<m_Looped>true</m_Looped>
\t<m_BlendTime>0.2</m_BlendTime>
\t<m_BlendOutTime>0.2</m_BlendOutTime>
{conditions}{bones}</animNode>
"""

POSE_KINDS = {
    "guard": {"Kind": "Guard", "priority": 120,
              "needs": 'SFGuard true, SFGuardPose "{id}", SFWalking false and SFDodging false',
              "conditions": (
        "\t<m_Conditions><m_Name>SFGuard</m_Name><m_Type>BOOL</m_Type><m_Value>true</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFGuardPose</m_Name><m_Type>STRING</m_Type><m_Value>{id}</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFWalking</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFDodging</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>\n")},
    # The guard while walking: the pose baked over the game's walk (tools/make_guard_walk.py, Blender pipeline),
    # so the walk's root and legs move the player while the spine up holds the guard. Above the standing node.
    "guardwalk": {"Kind": "Guard", "priority": 130,
                  "needs": 'SFGuard true, SFGuardPose "{id}", SFWalking true, SFDodging false and sneaking false',
                  "conditions": (
        "\t<m_Conditions><m_Name>SFGuard</m_Name><m_Type>BOOL</m_Type><m_Value>true</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFGuardPose</m_Name><m_Type>STRING</m_Type><m_Value>{id}</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFWalking</m_Name><m_Type>BOOL</m_Type><m_Value>true</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFDodging</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>sneaking</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>\n")},
    "rest": {"Kind": "Rest", "priority": 100, "needs": 'SFRestPose "{id}" and sneaking false', "conditions": (
        "\t<m_Conditions><m_Name>SFRestPose</m_Name><m_Type>STRING</m_Type><m_Value>{id}</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>sneaking</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>\n")},
    "sneak": {"Kind": "Sneak", "priority": 100, "needs": 'SFSneakPose "{id}" and sneaking true', "conditions": (
        "\t<m_Conditions><m_Name>SFSneakPose</m_Name><m_Type>STRING</m_Type><m_Value>{id}</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>sneaking</m_Name><m_Type>BOOL</m_Type><m_Value>true</m_Value></m_Conditions>\n")},
    "aim": {"Kind": "Aim", "priority": 85, "needs": 'SFAimPose "{id}" and SFDodging false', "conditions": (
        "\t<m_Conditions><m_Name>SFAimPose</m_Name><m_Type>STRING</m_Type><m_Value>{id}</m_Value></m_Conditions>\n"
        "\t<m_Conditions><m_Name>SFDodging</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>\n")},
}


POSE_LUA_HEADER = """-- Style Framework's pose libraries (SF_Moves.lua): the game's own held aim loops as guard poses, and its weapon
-- idles as rest poses, and its sneaking idles as sneak poses. Each has an AnimSet node in media/AnimSets/player/idle;
-- the guard also has walk nodes (its pose baked over the game's walk) in the walk-speed folders. Written by
-- tools/gen_move_library.py: change POSES there and re-run, never this file.
local SF = require "StyleFramework/SF_Moves"

"""

# (id, node name, clip, hit point, hit reaction, group, heavy). Heavy moves use the heavy swing's voice and
# land their swing sound a little into the clip. The order is the order the picker lists them in.
MOVES = [
    ("sf.1h_side", "OneHandSide", "Bob_Attack1Hand01_Hit", 0.25, "HeadLeft", "OneHanded", False),
    ("sf.1h_side_b", "OneHandSideB", "Bob_Attack1Hand01_HitB", 0.25, "HeadLeft", "OneHanded", False),
    ("sf.1h_side_c", "OneHandSideC", "Bob_Attack1Hand01_HitC", 0.25, "HeadLeft", "OneHanded", False),
    ("sf.1h_overhead", "OneHandOverhead", "Bob_Attack1Hand02_Hit", 0.25, "HeadTop", "OneHanded", False),
    ("sf.1h_uppercut", "OneHandUppercut", "Bob_Attack1Hand03_Hit", 0.25, "Uppercut", "OneHanded", False),
    ("sf.1h_side_power", "OneHandSidePower", "Bob_Attack1Hand01_CritHit", 0.25, "HeadLeft", "OneHanded", True),
    ("sf.1h_overhead_power", "OneHandOverheadPower", "Bob_Attack1Hand02_CritHit", 0.25, "HeadTop", "OneHanded", True),
    ("sf.1h_uppercut_power", "OneHandUppercutPower", "Bob_Attack1Hand03_CritHit", 0.25, "Uppercut", "OneHanded", True),
    ("sf.knife_stab", "KnifeStab", "Bob_AttackKnife01_Hit", 0.25, "Uppercut", "Knife", False),
    ("sf.2h_side", "TwoHandSide", "Bob_AttackBat01_Hit", 0.25, "HeadLeft", "TwoHanded", False),
    ("sf.2h_side_b", "TwoHandSideB", "Bob_AttackBat01_HitB", 0.25, "HeadLeft", "TwoHanded", False),
    ("sf.2h_overhead", "TwoHandOverhead", "Bob_AttackBat02_Hit", 0.25, "HeadTop", "TwoHanded", False),
    ("sf.2h_uppercut", "TwoHandUppercut", "Bob_AttackBat03_Hit", 0.25, "Uppercut", "TwoHanded", False),
    ("sf.2h_side_power", "TwoHandSidePower", "Bob_AttackBat01_CritHit", 0.25, "HeadLeft", "TwoHanded", True),
    ("sf.2h_overhead_power", "TwoHandOverheadPower", "Bob_AttackBat02_CritHit", 0.25, "HeadTop", "TwoHanded", True),
    ("sf.2h_uppercut_power", "TwoHandUppercutPower", "Bob_AttackBat03_CritHit", 0.25, "Uppercut", "TwoHanded", True),
    ("sf.spear_thrust", "SpearThrust", "Bob_AttackSpear02_Hit", 0.25, "HeadRight", "Spear", False),
    ("sf.spear_overhead", "SpearOverhead", "Bob_AttackSpear01_Hit", 0.25, "HeadRight", "Spear", False),
    ("sf.spear_thrust_power", "SpearThrustPower", "Bob_AttackSpear02_CritHit", 0.25, "HeadRight", "Spear", True),
    ("sf.spear_lunge", "SpearLunge", "Bob_AttackSpear01_CritHit", 0.2, "HeadRight", "Spear", True),
    ("sf.heavy_side", "HeavySide", "Bob_Attack2H_Heavy01_Hit", 0.25, "HeadLeft", "Heavy", False),
    ("sf.heavy_overhead", "HeavyOverhead", "Bob_Attack2H_Heavy02_Hit", 0.25, "HeadTop", "Heavy", False),
    ("sf.heavy_side_power", "HeavySidePower", "Bob_Attack2H_Heavy01_CritHit", 0.25, "HeadLeft", "Heavy", True),
    ("sf.heavy_overhead_power", "HeavyOverheadPower", "Bob_Attack2H_Heavy02_CritHit", 0.25, "HeadTop", "Heavy", True),
]

HEADER = """<?xml version="1.0" encoding="utf-8"?>
<!-- Style Framework's move library: "{id}". Our own node, which names one of the game's clips ({clip}) and the
     game's attack events, so the game's attack runs on it: the hit check (AttackCollisionCheck), swing sound,
     voice, movement lock, melee delay and the zombie's hit reaction. It needs only SFMove, so it plays under any
     style whose chain names it (SF.setChain). AimFloorAnim false leaves floor attacks to the game. Written by
     tools/gen_move_library.py. -->
"""

NODE = """<animNode>
\t<m_Name>SFMove{node}</m_Name>
\t<m_Priority>10</m_Priority>
\t<m_ConditionPriority>10</m_ConditionPriority>
\t<m_AnimName>{clip}</m_AnimName>
\t<m_Looped>false</m_Looped>
\t<m_BlendTime>0.15</m_BlendTime>
\t<m_BlendOutTime>0.25</m_BlendOutTime>
\t<m_EarlyTransitionOut>true</m_EarlyTransitionOut>
\t<m_SpeedScale>CombatSpeed</m_SpeedScale>
\t<m_Conditions><m_Name>SFMove</m_Name><m_Type>STRING</m_Type><m_Value>{id}</m_Value></m_Conditions>
\t<m_Conditions><m_Name>AimFloorAnim</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value></m_Conditions>
\t<m_Events><m_EventName>AttackAnim</m_EventName><m_Time>Start</m_Time><m_ParameterValue>TRUE</m_ParameterValue></m_Events>
{swing_sound}\
\t<m_Events><m_EventName>PlayerVoiceSound</m_EventName><m_Time>Start</m_Time><m_ParameterValue>{voice}</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>SetVariable</m_EventName><m_TimePc>0.1</m_TimePc><m_ParameterValue>ZombieHitReaction={reaction}</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>BlockMovement</m_EventName><m_TimePc>0.1</m_TimePc><m_ParameterValue>TRUE</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>AttackCollisionCheck</m_EventName><m_TimePc>{hit}</m_TimePc><m_ParameterValue>MeleeSwing</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>BlockMovement</m_EventName><m_Time>End</m_Time><m_ParameterValue>FALSE</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>AttackAnim</m_EventName><m_Time>End</m_Time><m_ParameterValue>FALSE</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>SetMeleeDelay</m_EventName><m_Time>End</m_Time><m_ParameterValue>12</m_ParameterValue></m_Events>
\t<m_SubStateBoneWeights><boneName>Bip01_Spine1</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Neck</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_BackPack</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Prop1</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Prop2</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Spine</boneName><includeDescendants>false</includeDescendants></m_SubStateBoneWeights>
</animNode>
"""

LUA_HEADER = """-- Style Framework's move library: the game's own swings as moves a player can put in a chain of their own
-- (SF_Moves.lua). Each has an AnimSet node in media/AnimSets/player/melee/library. Written by
-- tools/gen_move_library.py: change MOVES there and re-run, never this file.
local SF = require "StyleFramework/SF_Moves"

"""


def node(move_id, name, clip, hit, reaction, heavy):
    swing_sound = ("\t<m_Events><m_EventName>PlaySwingSound</m_EventName><m_TimePc>0.15</m_TimePc>"
                   "<m_ParameterValue></m_ParameterValue></m_Events>\n" if heavy else
                   "\t<m_Events><m_EventName>PlaySwingSound</m_EventName><m_Time>Start</m_Time>"
                   "<m_ParameterValue></m_ParameterValue></m_Events>\n")
    return (HEADER.format(id=move_id, clip=clip) +
            NODE.format(node=name, clip=clip, id=move_id, hit=hit, reaction=reaction, swing_sound=swing_sound,
                        voice="MeleeAttackHeavy" if heavy else "MeleeAttack"))


def main():
    os.makedirs(NODES, exist_ok=True)
    lines = [LUA_HEADER]
    for move_id, name, clip, hit, reaction, group, heavy in MOVES:
        with open(os.path.join(NODES, "SFMove" + name + ".xml"), "w", encoding="utf-8") as f:
            f.write(node(move_id, name, clip, hit, reaction, heavy))
        grip = "one" if group in ONE_HANDED_GROUPS else "two"
        lines.append(f'SF.registerMove{{\n    id = "{move_id}", name = "UI_SF_Move_{name}",\n'
                     f'    group = "UI_SF_MoveGroup_{group}", clip = "{clip}", grip = "{grip}",\n}}\n')
    with open(LUA, "w", encoding="utf-8") as f:
        f.write("".join(lines))
    pose_lines = [POSE_LUA_HEADER]
    for kind, poses in (("guard", POSES), ("rest", REST_POSES), ("sneak", SNEAK_POSES), ("aim", AIM_POSES)):
        k = POSE_KINDS[kind]
        out_dir = os.path.join(MEDIA, "AnimSets", "player", "aim") if kind == "aim" else IDLE_DIR
        where = "aiming" if kind == "aim" else "standing"
        for pose_id, name, clip, grip in poses:
            os.makedirs(out_dir, exist_ok=True)
            with open(os.path.join(out_dir, "SF" + k["Kind"] + name + ".xml"), "w", encoding="utf-8") as f:
                f.write(POSE_NODE.format(kind=kind, Kind=k["Kind"], id=pose_id, node=name, suffix="", clip=clip,
                                         where=where, needs=k["needs"].format(id=pose_id),
                                         priority=k["priority"], conditions=k["conditions"].format(id=pose_id),
                                         bones=""))
            if kind == "guard":
                kw = POSE_KINDS["guardwalk"]
                for folder in GUARD_WALK_FOLDERS:
                    directory = os.path.join(MEDIA, "AnimSets", "player", folder)
                    os.makedirs(directory, exist_ok=True)
                    with open(os.path.join(directory, "SFGuard" + name + "Walk.xml"), "w", encoding="utf-8") as f:
                        f.write(POSE_NODE.format(kind="guardwalk", Kind="Guard", id=pose_id, node=name,
                                                 suffix="Walk", clip="SF_GuardWalk" + name, where="walking",
                                                 needs=kw["needs"].format(id=pose_id), priority=kw["priority"],
                                                 conditions=kw["conditions"].format(id=pose_id), bones=""))
            pose_lines.append(f'SF.register{k["Kind"]}Pose{{\n    id = "{pose_id}", name = "UI_SF_{k["Kind"]}_{name}",\n'
                              f'    group = "UI_SF_{k["Kind"]}Group_Game", clip = "{clip}", grip = "{grip}",\n}}\n')
    with open(POSE_LUA, "w", encoding="utf-8") as f:
        f.write("".join(pose_lines))
    print(f"Wrote {len(POSES)} guard, {len(REST_POSES)} rest and {len(SNEAK_POSES)} sneak poses (one AnimSet node each) to {os.path.relpath(POSE_LUA, ROOT)}")
    print(f"Wrote {len(MOVES)} AnimSet nodes to {os.path.relpath(NODES, ROOT)} and {os.path.relpath(LUA, ROOT)}")


if __name__ == "__main__":
    main()
