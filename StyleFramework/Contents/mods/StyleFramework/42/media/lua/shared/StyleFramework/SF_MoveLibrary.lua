-- Style Framework's move library: the game's own swings as moves a player can put in a chain of their own
-- (SF_Moves.lua). Each has an AnimSet node in media/AnimSets/player/melee/library. Written by
-- tools/gen_move_library.py: change MOVES there and re-run, never this file.
local SF = require "StyleFramework/SF_Moves"

SF.registerMove{
    id = "sf.1h_side", name = "UI_SF_Move_OneHandSide",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand01_Hit", grip = "one",
}
SF.registerMove{
    id = "sf.1h_side_b", name = "UI_SF_Move_OneHandSideB",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand01_HitB", grip = "one",
}
SF.registerMove{
    id = "sf.1h_side_c", name = "UI_SF_Move_OneHandSideC",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand01_HitC", grip = "one",
}
SF.registerMove{
    id = "sf.1h_overhead", name = "UI_SF_Move_OneHandOverhead",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand02_Hit", grip = "one",
}
SF.registerMove{
    id = "sf.1h_uppercut", name = "UI_SF_Move_OneHandUppercut",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand03_Hit", grip = "one",
}
SF.registerMove{
    id = "sf.1h_side_power", name = "UI_SF_Move_OneHandSidePower",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand01_CritHit", grip = "one",
}
SF.registerMove{
    id = "sf.1h_overhead_power", name = "UI_SF_Move_OneHandOverheadPower",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand02_CritHit", grip = "one",
}
SF.registerMove{
    id = "sf.1h_uppercut_power", name = "UI_SF_Move_OneHandUppercutPower",
    group = "UI_SF_MoveGroup_OneHanded", clip = "Bob_Attack1Hand03_CritHit", grip = "one",
}
SF.registerMove{
    id = "sf.knife_stab", name = "UI_SF_Move_KnifeStab",
    group = "UI_SF_MoveGroup_Knife", clip = "Bob_AttackKnife01_Hit", grip = "one",
}
SF.registerMove{
    id = "sf.2h_side", name = "UI_SF_Move_TwoHandSide",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat01_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.2h_side_b", name = "UI_SF_Move_TwoHandSideB",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat01_HitB", grip = "two",
}
SF.registerMove{
    id = "sf.2h_overhead", name = "UI_SF_Move_TwoHandOverhead",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat02_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.2h_uppercut", name = "UI_SF_Move_TwoHandUppercut",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat03_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.2h_side_power", name = "UI_SF_Move_TwoHandSidePower",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat01_CritHit", grip = "two",
}
SF.registerMove{
    id = "sf.2h_overhead_power", name = "UI_SF_Move_TwoHandOverheadPower",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat02_CritHit", grip = "two",
}
SF.registerMove{
    id = "sf.2h_uppercut_power", name = "UI_SF_Move_TwoHandUppercutPower",
    group = "UI_SF_MoveGroup_TwoHanded", clip = "Bob_AttackBat03_CritHit", grip = "two",
}
SF.registerMove{
    id = "sf.spear_thrust", name = "UI_SF_Move_SpearThrust",
    group = "UI_SF_MoveGroup_Spear", clip = "Bob_AttackSpear02_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.spear_overhead", name = "UI_SF_Move_SpearOverhead",
    group = "UI_SF_MoveGroup_Spear", clip = "Bob_AttackSpear01_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.spear_thrust_power", name = "UI_SF_Move_SpearThrustPower",
    group = "UI_SF_MoveGroup_Spear", clip = "Bob_AttackSpear02_CritHit", grip = "two",
}
SF.registerMove{
    id = "sf.spear_lunge", name = "UI_SF_Move_SpearLunge",
    group = "UI_SF_MoveGroup_Spear", clip = "Bob_AttackSpear01_CritHit", grip = "two",
}
SF.registerMove{
    id = "sf.heavy_side", name = "UI_SF_Move_HeavySide",
    group = "UI_SF_MoveGroup_Heavy", clip = "Bob_Attack2H_Heavy01_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.heavy_overhead", name = "UI_SF_Move_HeavyOverhead",
    group = "UI_SF_MoveGroup_Heavy", clip = "Bob_Attack2H_Heavy02_Hit", grip = "two",
}
SF.registerMove{
    id = "sf.heavy_side_power", name = "UI_SF_Move_HeavySidePower",
    group = "UI_SF_MoveGroup_Heavy", clip = "Bob_Attack2H_Heavy01_CritHit", grip = "two",
}
SF.registerMove{
    id = "sf.heavy_overhead_power", name = "UI_SF_Move_HeavyOverheadPower",
    group = "UI_SF_MoveGroup_Heavy", clip = "Bob_Attack2H_Heavy02_CritHit", grip = "two",
}
