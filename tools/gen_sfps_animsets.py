#!/usr/bin/env python3
"""Writes the Photon Sword style's AnimSet nodes from its move list.

    python3 -I tools/gen_sfps_animsets.py

Each move is one complete node of our own in the game's two-handed melee state: \
it names a clip (the game's
own two-handed clips as stand-ins until the style has its own), \
needs the style's slot variable (SFBothStyle)
and SFMove, and carries the game's attack events, \
so the game's hit check, sounds and melee delay run on it.
AimFloorAnim false leaves floor attacks to the game. \
Priority 10 is above the game's two-handed swings (4).
Re-run after changing MOVES; the committed XML must match what it writes.
"""

import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = os.path.join(ROOT, "StyleFrameworkPhotonSword", "Contents", "mods",
                   "StyleFrameworkPhotonSword", "42", "media", "AnimSets",
                   "player", "melee", "2handed")
STYLE = "sfps_photon_sword"

# move -> (node name suffix, clip, hit point as a fraction of the clip, heavy).
# All are the game's own katana clips (the katana swings as a bat) as stand-ins
# until the style has its own: the cuts its three swings, the heavies their
# critical-hit versions, at vanilla's hit point (0.25). The game has no
# two-handed thrust, so the thrust uses the uppercut. tools/anim/make_heavy.py's
# own heavies are set aside until their grip holds steady in the hands.
MOVES = {
    "cut1": ("Cut1", "Bob_AttackBat01_Hit", 0.25, False),
    "cut2": ("Cut2", "Bob_AttackBat03_Hit", 0.25, False),
    "cut3": ("Cut3", "Bob_AttackBat02_Hit", 0.25, False),
    "slam": ("Slam", "Bob_AttackBat02_CritHit", 0.25, True),
    "cleave": ("Cleave", "Bob_AttackBat01_CritHit", 0.25, True),
    "thrust": ("Thrust", "Bob_AttackBat03_CritHit", 0.25, True),
}

HEADER = """<?xml version="1.0" encoding="utf-8"?>
<!-- Style Framework - Photon Sword: the photon sword style's "{move}" move. \
Our own node, which names {clip_note}
     and the game's attack events, so the game's attack runs on it: \
the hit check (AttackCollisionCheck), swing
     sound, voice, movement lock, melee delay and the zombie's hit reaction. \
AimFloorAnim false leaves floor
     attacks to the game. Priority 10 is above the game's two-handed swings (4) \
while the style is active.
     Written by tools/gen_sfps_animsets.py. -->
"""

NODE = """<animNode>
\t<m_Name>SFPSPhotonSword{suffix}</m_Name>
\t<m_Priority>10</m_Priority>
\t<m_AnimName>{clip}</m_AnimName>
\t<m_Looped>false</m_Looped>
\t<m_BlendTime>0.15</m_BlendTime>
\t<m_BlendOutTime>0.25</m_BlendOutTime>
\t<m_EarlyTransitionOut>true</m_EarlyTransitionOut>
\t<m_SpeedScale>CombatSpeed</m_SpeedScale>
\t<m_Conditions><m_Name>SFBothStyle</m_Name><m_Type>STRING</m_Type>\
<m_Value>{style}</m_Value></m_Conditions>
\t<m_Conditions><m_Name>SFMove</m_Name><m_Type>STRING</m_Type>\
<m_Value>{move}</m_Value></m_Conditions>
\t<m_Conditions><m_Name>AimFloorAnim</m_Name><m_Type>BOOL</m_Type>\
<m_Value>false</m_Value></m_Conditions>
\t<m_Events><m_EventName>AttackAnim</m_EventName><m_Time>Start</m_Time>\
<m_ParameterValue>TRUE</m_ParameterValue></m_Events>
{swing_sound}\
\t<m_Events><m_EventName>PlayerVoiceSound</m_EventName><m_Time>Start</m_Time>\
<m_ParameterValue>{voice}</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>SetVariable</m_EventName><m_TimePc>0.1</m_TimePc>\
<m_ParameterValue>ZombieHitReaction=HeadLeft</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>BlockMovement</m_EventName><m_TimePc>0.1</m_TimePc>\
<m_ParameterValue>TRUE</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>AttackCollisionCheck</m_EventName>\
<m_TimePc>{hit}</m_TimePc><m_ParameterValue>MeleeSwing</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>BlockMovement</m_EventName><m_Time>End</m_Time>\
<m_ParameterValue>FALSE</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>AttackAnim</m_EventName><m_Time>End</m_Time>\
<m_ParameterValue>FALSE</m_ParameterValue></m_Events>
\t<m_Events><m_EventName>SetMeleeDelay</m_EventName><m_Time>End</m_Time>\
<m_ParameterValue>12</m_ParameterValue></m_Events>
\t<m_SubStateBoneWeights><boneName>Bip01_Spine1</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Neck</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_BackPack</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Prop1</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Prop2</boneName></m_SubStateBoneWeights>
\t<m_SubStateBoneWeights><boneName>Bip01_Spine</boneName>\
<includeDescendants>false</includeDescendants></m_SubStateBoneWeights>
</animNode>
"""


def node(move, suffix, clip, hit, heavy):
    # A heavy swing's sound lands a little into the clip, and its voice is the
    # heavy attack's.
    swing_sound = ("\t<m_Events><m_EventName>PlaySwingSound</m_EventName>"
                   "<m_TimePc>0.15</m_TimePc>"
                   "<m_ParameterValue></m_ParameterValue></m_Events>\n" if heavy else
                   "\t<m_Events><m_EventName>PlaySwingSound</m_EventName>"
                   "<m_Time>Start</m_Time>"
                   "<m_ParameterValue></m_ParameterValue></m_Events>\n")
    clip_note = (f"the style's own clip ({clip}, by tools/anim/make_heavy.py)"
                 if clip.startswith("SFPS_")
                 else f"one of the game's clips ({clip}, "
                      f"a stand-in until the style has its own)")
    return (HEADER.format(move=move, clip_note=clip_note) +
            NODE.format(suffix=suffix, clip=clip, style=STYLE, move=move, hit=hit,
                        swing_sound=swing_sound,
                        voice="MeleeAttackHeavy" if heavy else "MeleeAttack"))


def main():
    os.makedirs(OUT, exist_ok=True)
    for move, (suffix, clip, hit, heavy) in MOVES.items():
        path = os.path.join(OUT, "SFPSPhotonSword" + suffix + ".xml")
        with open(path, "w", encoding="utf-8") as f:
            f.write(node(move, suffix, clip, hit, heavy))
    print(f"Wrote {len(MOVES)} AnimSet nodes to {os.path.relpath(OUT, ROOT)}")


if __name__ == "__main__":
    main()
