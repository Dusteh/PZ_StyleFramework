-- Style Framework's pose libraries (SF_Moves.lua): the game's own held aim loops as guard and aim poses, its
-- weapon idles as rest and sneak poses, and its walks as walk and sneak walk poses. Each has an AnimSet node in
-- media/AnimSets/player (idle, movement or aim); the guard also has walk nodes
-- (its pose baked over the game's walk) in the walk-speed folders. Written by
-- tools/gen_move_library.py: change POSES there and re-run, never this file.
local SF = require "StyleFramework/SF_Moves"

SF.registerGuardPose{
    id = "sf.guard_spear", name = "UI_SF_Guard_Spear",
    group = "UI_SF_GuardGroup_Game", clip = "Bob_IdleAimSpear", grip = "two",
}
SF.registerGuardPose{
    id = "sf.guard_bat", name = "UI_SF_Guard_Bat",
    group = "UI_SF_GuardGroup_Game", clip = "Bob_IdleAimBat", grip = "two",
}
SF.registerGuardPose{
    id = "sf.guard_heavy", name = "UI_SF_Guard_Heavy",
    group = "UI_SF_GuardGroup_Game", clip = "Bob_IdleAim2H_Heavy", grip = "two",
}
SF.registerGuardPose{
    id = "sf.guard_1h", name = "UI_SF_Guard_OneHand",
    group = "UI_SF_GuardGroup_Game", clip = "Bob_IdleAim1Hand", grip = "one",
}
SF.registerRestPose{
    id = "sf.rest_1h", name = "UI_SF_Rest_OneHand",
    group = "UI_SF_RestGroup_Game", clip = "Bob_Idle", grip = "one",
}
SF.registerRestPose{
    id = "sf.rest_bat", name = "UI_SF_Rest_Bat",
    group = "UI_SF_RestGroup_Game", clip = "Bob_IdleBat", grip = "two",
}
SF.registerRestPose{
    id = "sf.rest_heavy", name = "UI_SF_Rest_Heavy",
    group = "UI_SF_RestGroup_Game", clip = "Bob_Idle2H_Heavy", grip = "two",
}
SF.registerSneakPose{
    id = "sf.sneak_1h", name = "UI_SF_Sneak_OneHand",
    group = "UI_SF_SneakGroup_Game", clip = "Bob_IdleSneak", grip = "one",
}
SF.registerSneakPose{
    id = "sf.sneak_bat", name = "UI_SF_Sneak_Bat",
    group = "UI_SF_SneakGroup_Game", clip = "Bob_IdleSneak_Bat", grip = "two",
}
SF.registerSneakPose{
    id = "sf.sneak_heavy", name = "UI_SF_Sneak_Heavy",
    group = "UI_SF_SneakGroup_Game", clip = "Bob_IdleSneak_2H_Heavy", grip = "two",
}
SF.registerWalkPose{
    id = "sf.walk_1h", name = "UI_SF_Walk_OneHand",
    group = "UI_SF_WalkGroup_Game", clip = "Bob_Walk", grip = "one",
}
SF.registerWalkPose{
    id = "sf.walk_bat", name = "UI_SF_Walk_Bat",
    group = "UI_SF_WalkGroup_Game", clip = "Bob_WalkBat", grip = "two",
}
SF.registerWalkPose{
    id = "sf.walk_heavy", name = "UI_SF_Walk_Heavy",
    group = "UI_SF_WalkGroup_Game", clip = "Bob_Walk2H_Heavy", grip = "two",
}
SF.registerSneakWalkPose{
    id = "sf.sneakwalk_1h", name = "UI_SF_SneakWalk_OneHand",
    group = "UI_SF_SneakWalkGroup_Game", clip = "Bob_WalkSneak", grip = "one",
}
SF.registerSneakWalkPose{
    id = "sf.sneakwalk_bat", name = "UI_SF_SneakWalk_Bat",
    group = "UI_SF_SneakWalkGroup_Game", clip = "Bob_WalkSneak_Bat", grip = "two",
}
SF.registerSneakWalkPose{
    id = "sf.sneakwalk_heavy", name = "UI_SF_SneakWalk_Heavy",
    group = "UI_SF_SneakWalkGroup_Game", clip = "Bob_WalkSneak_2H_Heavy", grip = "two",
}
SF.registerAimPose{
    id = "sf.aim_1h", name = "UI_SF_Aim_OneHand",
    group = "UI_SF_AimGroup_Game", clip = "Bob_IdleAim1Hand", grip = "one",
}
SF.registerAimPose{
    id = "sf.aim_bat", name = "UI_SF_Aim_Bat",
    group = "UI_SF_AimGroup_Game", clip = "Bob_IdleAimBat", grip = "two",
}
SF.registerAimPose{
    id = "sf.aim_heavy", name = "UI_SF_Aim_Heavy",
    group = "UI_SF_AimGroup_Game", clip = "Bob_IdleAim2H_Heavy", grip = "two",
}
SF.registerAimPose{
    id = "sf.aim_spear", name = "UI_SF_Aim_Spear",
    group = "UI_SF_AimGroup_Game", clip = "Bob_IdleAimSpear", grip = "two",
}
