-- Style Framework - Photon Sword: the photon sword's style on Style Framework. The ignited blade is its own
-- item (Photon Sword swaps hilt and blade in Lua), so the acceptance filter alone keeps the style to a lit
-- sword, and the both-hands slot to one held two-handed. Between moves the sword's own stance holds
-- (PhotonSword's PS_Stance.lua); this style adds the attack chain. Its moves are the AnimSet nodes in
-- media/AnimSets/player/melee/2handed, which name the game's two-handed clips as stand-ins until the style
-- has its own. Effects (what the lit blade does to the world) come later, through SF_Effects.
local SF = require "StyleFramework/SF_API"

SFPS = SFPS or {}
SFPS.trace = SFPS.trace or false

SF.registerStyle{
    id = "sfps_photon_sword",
    slot = "both",
    items = { "PhotonSword.PhotonSword" },
    name = "UI_SFPS_Style_PhotonSword",
    description = "UI_SFPS_Style_PhotonSword_Desc",
    attacks = {
        combo = { "cut1", "cut2", "cut3" },
        -- The clips our nodes play (tools/gen_sfps_animsets.py's MOVES), for the chain editor's preview.
        clips = { cut1 = "Bob_AttackBat01_Hit", cut2 = "Bob_AttackBat03_Hit", cut3 = "Bob_AttackBat02_Hit" },
        window = 1.0,
        -- One heavy per click (Continuous heavy attacks off, the framework's default): an overhead slam, a
        -- wide cleave, then a lunging thrust, each its own clip in common/media/anims_X/SFPS.
        heavy = { combo = { "slam", "cleave", "thrust" }, endurance = 0.10, fatigue = 0.005 },
        onSwing = function(_, slot, move)
            if SFPS.trace then
                print("[SFPS] swing: " .. move .. " (" .. slot .. ")")
            end
        end,
    },
}