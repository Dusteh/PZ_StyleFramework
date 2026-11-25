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
  - its registration in media/lua/shared/StyleFramework/SF_MoveLibrary.lua (SF.registerMove).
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
        lines.append(f'SF.registerMove{{ id = "{move_id}", name = "UI_SF_Move_{name}", '
                     f'group = "UI_SF_MoveGroup_{group}", clip = "{clip}" }}\n')
    with open(LUA, "w", encoding="utf-8") as f:
        f.write("".join(lines))
    print(f"Wrote {len(MOVES)} AnimSet nodes to {os.path.relpath(NODES, ROOT)} and {os.path.relpath(LUA, ROOT)}")


if __name__ == "__main__":
    main()
