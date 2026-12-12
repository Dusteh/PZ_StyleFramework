-- Poses by hold (SF_Poses.lua): what's in both hands picks the pose, the poses offered fit it, stock is the default
-- and a pick of its own, and the two walk kinds; with the poses' nodes against Hardship: Inertia's.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, Item, SF, ...).

local function ids(list)
    local out = {}
    for _, pose in ipairs(list) do out[#out + 1] = pose.id end
    return table.concat(out, " ")
end

local function holds(T, p, rod, tome)
    local check, SF = T.check, T.SF
    local function hold(main, off)
        p.primary, p.secondary = main, off
        return SF.getHold(p)
    end
    check(hold(nil, nil) == "empty" and hold(rod, nil) == "PH.Rod" and hold(rod, rod) == "PH.Rod", "hold: one item")
    check(hold(rod, tome) == "PH.Rod+PH.Tome" and hold(tome, rod) == "PH.Tome+PH.Rod" and
        hold(nil, tome) == "empty+PH.Tome", "hold: two items, and the off hand alone")
end

local function fitting(T)
    local check, SF = T.check, T.SF
    SF.registerRestPose{ id = "ph.tome", clip = "PH_Tome", grip = "one", holds = { "PH.Tome" } }
    SF.registerRestPose{ id = "ph.tome_off", clip = "PH_TomeL", holds = { "empty+PH.Tome" } }
    SF.registerRestPose{ id = "ph.both", clip = "PH_Both", holds = { "PH.Rod+PH.Tome" } }
    check(ids(SF.getRestPoses("PH.Tome")):find("ph.tome$") and not ids(SF.getRestPoses("PH.Tome")):find("ph.both"),
        "poses for a hold: any weapon's, and its own")
    check(ids(SF.getRestPoses("PH.Rod+PH.Tome")):find("ph.both$") and
        ids(SF.getRestPoses("PH.Rod+PH.Tome")):find("sf.rest_1h"),
        "poses for two items: any weapon's, and the pair's own")
    check(ids(SF.getRestPoses("empty+PH.Tome")) == "ph.tome_off" and ids(SF.getRestPoses("empty")) == "",
        "poses for the off hand alone: only its own; empty hands have none")
    check(SF.isPoseHold("empty+PH.Tome") and not SF.isPoseHold("empty+PH.Rod"), "which holds have poses of their own")
    check(not pcall(SF.registerRestPose, { id = "ph.bad", holds = {} }) and
        not pcall(SF.registerRestPose, { id = "ph.bad", holds = "PH.Tome" }), "holds must be a list")
end

local function picks(T, p)
    local check, SF = T.check, T.SF
    local pair = "PH.Rod+PH.Tome"
    for _, kind in ipairs(SF.POSE_KINDS) do
        local pose, picked = SF["get" .. kind.name .. "Pose"](p, pair)
        check(pose == nil and picked == false, "stock is the default: " .. kind.name)
    end
    SF.setRestPose(p, "PH.Tome", "ph.tome")
    check(SF.getRestPose(p, pair) == nil and SF.getRestPose(p, "PH.Tome").id == "ph.tome",
        "a pick is its hold's: the tome's isn't the pair's")
    SF.setRestPose(p, "PH.Rod", "sf.rest_bat")
    check(SF.getRestPose(p, pair).id == "sf.rest_bat", "a pair without a pick uses the main item's, when it fits")
    SF.setRestPose(p, pair, "ph.both")
    check(SF.getRestPose(p, pair).id == "ph.both" and SF.getRestPose(p, "PH.Rod").id == "sf.rest_bat",
        "a pair's own pick comes first, and leaves the main item's alone")
    SF.setRestPose(p, pair, SF.STOCK_POSE)
    local pose, picked = SF.getRestPose(p, pair)
    check(pose == nil and picked == true, "stock picked for the pair: not the main item's pick")
    SF.setRestPose(p, pair, nil)
    SF.setRestPose(p, "PH.Rod", nil)
    SF.registerStyle{ id = "ph_style", slot = "primary", items = { "PH.Rod", "PH.Tome" }, rest = "ph.tome" }
    check(SF.getRestPose(p, "PH.Tome").id == "ph.tome" and SF.getRestPose(p, pair) == nil,
        "a style's default only where it fits")
    SF.setRestPose(p, "PH.Tome", SF.STOCK_POSE)
    check(SF.getRestPose(p, "PH.Tome") == nil, "stock picked over a style's default")
end

local function shows(T, p, rod, tome)
    local check, SF = T.check, T.SF
    p.primary, p.secondary = nil, tome
    SF.setRestPose(p, SF.getHold(p), "ph.tome_off")
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "ph.tome_off", "the off hand alone shows its pose")
    p.primary = rod
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "", "another hold: stock again")
    p.moving = true
    SF.setWalkPose(p, SF.getHold(p), "sf.walk_bat")
    SF.setSneakWalkPose(p, SF.getHold(p), "sf.sneakwalk_1h")
    SF.guardPoseTick(p)
    check(p.vars.SFWalkPose == "sf.walk_bat" and p.vars.SFWalkScale == 1.04 and SF.restGrip(p, rod) == "two",
        "walking: the walk pose, its speed and its grip")
    p.sneaking = true
    SF.guardPoseTick(p)
    check(p.vars.SFSneakWalkPose == "sf.sneakwalk_1h" and p.vars.SFWalkPose == "" and SF.restGrip(p, rod) == "one",
        "walking crouched: the sneak walk")
    p.sneaking = false
    HardshipInertia = { offFeet = function() return true end }
    SF.guardPoseTick(p)
    check(p.vars.SFWalkPose == "", "on the floor with Hardship: Inertia: its poses, not ours")
    HardshipInertia = nil
    SF.addPoseBlocker("ph_broken", function() error("no") end)
    SF.guardPoseTick(p)
    check(p.vars.SFWalkPose == "sf.walk_bat", "a broken pose blocker doesn't block")
    SF.addPoseBlocker("ph_broken", function() return false end)
end

-- A remote player gets the walks through the relay.
local function relayed(T)
    local Relay = require "StyleFramework/SF_Relay"
    local other = T.Player(452)
    local state = Relay.clean({ walkPose = "sf.walk_1h", sneakWalkPose = "sf.sneakwalk_1h" })
    Relay.apply(other, state)
    T.check(other.vars.SFWalkPose == "sf.walk_1h" and other.vars.SFSneakWalkPose == "sf.sneakwalk_1h" and
        not Relay.same(state, Relay.clean({})), "relay: the walks reach a remote player")
end

-- Our nodes against Hardship: Inertia's start and stop steps, at 99 and 100.
local function nodes(T)
    local dir = T.here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/AnimSets/player/"
    for _, file in ipairs({ "idle/SFRestBat", "idle/SFSneakBat", "movement/SFWalkBat", "movement/SFSneakWalkBat" }) do
        local f = io.open(dir .. file .. ".xml")
        local xml = f and f:read("*a") or ""
        if f then f:close() end
        T.check((tonumber(xml:match("<m_ConditionPriority>(%d+)<")) or 0) > 100, "above Inertia's steps: " .. file)
        if file:find("movement") then
            T.check(xml:find("WalkScale</m_SpeedScale>", 1, true) and xml:find("Footstep", 1, true) and
                xml:find("<m_Name>isTurningAround</m_Name>", 1, true), "a walk node's speed, steps and turns: " .. file)
        end
    end
    -- Crouched beside a wall or low furniture the game has another crouch: each pose has a node for it, or stock shows.
    for _, file in ipairs({ "idle/SFSneak", "movement/SFSneakWalk" }) do
        for _, name in ipairs({ "OneHand", "Bat", "Heavy" }) do
            for suffix, low in pairs({ [""] = "false", Low = "true" }) do
                local f = io.open(dir .. file .. name .. suffix .. ".xml")
                local xml = f and f:read("*a") or ""
                if f then f:close() end
                T.check(xml:find("<m_Name>nearWallCrouching</m_Name><m_Type>BOOL</m_Type><m_Value>" .. low, 1, true)
                    and (xml:find("LowSneak", 1, true) ~= nil) == (low == "true"),
                    "sneak node: " .. file .. name .. suffix)
            end
        end
    end
end

return function(T)
    local p = T.Player(451)
    local rod, tome = T.Item("PH.Rod", { weapon = true }), T.Item("PH.Tome", { weapon = true })
    holds(T, p, rod, tome)
    fitting(T)
    picks(T, p)
    shows(T, p, rod, tome)
    relayed(T)
    nodes(T)
end
