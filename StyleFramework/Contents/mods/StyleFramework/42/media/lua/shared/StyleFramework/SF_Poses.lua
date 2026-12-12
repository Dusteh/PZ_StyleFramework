-- Poses: how a character holds what's in their hands, picked by the player per hold. SF_Moves.lua loads this; the
-- pose shown now, and its grip, are SF_Grip.lua's.
--
-- Six kinds, built the same way (SF.POSE_KINDS): Guard (the Guard key held), Rest (standing still), Sneak (crouched
-- still), Walk, SneakWalk (walking crouched) and Aim. Each has its registry, the player's picks, and a style field
-- naming a default (guard, rest, sneak, walk, sneakWalk, aim). For each kind, with Rest as the example:
--
--   SF.registerRestPose{ id = "mymod.low", name, group, description, clip, grip = "one" | "two", holds = { ... } }
--   SF.getRestPoseInfo(id)                  a registered pose
--   SF.getRestPoses(hold)                   every pose, or the ones that fit a hold
--   SF.setRestPose(character, hold, id)     the player's pick; SF.STOCK_POSE for the game's own, nil to forget it
--   SF.getRestPick(character, hold)         the pick as stored, loaded or not, or nil
--   SF.getRestPose(character, hold)         the pose in use (nil: the game's own), and whether it's a pick
--   SF.defaultRestPose(character, hold)     the style's default, or nil
--
-- A hold is what's in both hands (SF.getHold): one item's full type, in one hand or both (the pose's grip decides
-- which), or two items' as "main+off", with "empty" for an empty main hand: "Base.Katana", "Base.Katana+Base.Torch",
-- "empty+Base.Torch". Wherever a hold goes, an item works too: that item by itself.
--
-- A pose with holds is made for exactly those, and is offered and used with nothing else. One without fits any melee
-- weapon in the main hand, whatever the other holds, but those in without = { holds } (it has one of its own for them).
-- A pose may have to be earned: known = function(character) -> boolean, and locked, what it takes, shown in the picker
-- until then. A pick of one not known (a save's, say) isn't used (SF.poseKnown). A hold of two items with no pick of
-- its own uses the main item's, when that pose fits. With no pick and no style default, the game's own animation plays:
-- the default everywhere.
--
-- A Walk or SneakWalk pose's clip must be a whole walk, with the game's own motion: it moves the character. Its nodes
-- go in the movement state, with m_SpeedScale SFWalkScale or SFSneakWalkScale (SF_Grip.lua). While the character limps
-- the game's own walk plays instead, unless the pose says limps = true: its node blends limps itself, by WalkInjury.
local SF = require "StyleFramework/SF_API"

SF.STOCK_POSE = "stock"
SF.POSE_KINDS = {
    { name = "Guard", field = "guard", picks = "guards" },
    { name = "Rest", field = "rest", picks = "rests" },
    { name = "Sneak", field = "sneak", picks = "sneaks" },
    { name = "Walk", field = "walk", picks = "walks" },
    { name = "SneakWalk", field = "sneakWalk", picks = "sneakWalks" },
    { name = "Aim", field = "aim", picks = "aims" },
}

local Poses = {}
local madeFor = {} -- hold -> true: some pose names it

-- What the character holds, as poses are picked by.
function SF.getHold(character)
    local main, off = character:getPrimaryHandItem(), character:getSecondaryHandItem()
    if off == nil or off == main then
        return SF.itemKey(main)
    end
    return SF.itemKey(main) .. "+" .. SF.itemKey(off)
end

-- Whether a pose was made for exactly this hold, so it counts even with no melee weapon in the main hand.
function SF.isPoseHold(hold)
    return madeFor[hold] == true
end

local function holdKey(item)
    if type(item) == "string" then
        return item
    end
    return item and item:getFullType() or nil
end

local function mainOf(hold)
    return hold:match("^[^+]+") or hold
end

function SF.poseFits(pose, hold)
    if pose.holds then
        return pose.holds[hold] == true
    end
    if pose.without and pose.without[hold] then
        return false
    end
    return mainOf(hold) ~= "empty"
end

-- Whether the character may use a pose: any without `known`, else when that says so.
function SF.poseKnown(character, pose)
    if not pose.known then
        return true
    end
    local ok, result = pcall(pose.known, character)
    return ok and result == true
end

-- A pose's holds as a set, or nil.
local function holdSet(api, holds)
    if holds == nil then
        return nil
    end
    local set, any = {}, false
    for _, hold in ipairs(type(holds) == "table" and holds or {}) do
        if type(hold) ~= "string" or hold == "" then
            error(api .. ": holds must be a list of holds (\"Base.Katana\", \"Base.Katana+Base.Torch\")", 3)
        end
        set[hold], any = true, true
    end
    if not any then
        error(api .. ": holds must be a list of holds (\"Base.Katana\", \"Base.Katana+Base.Torch\")", 3)
    end
    return set
end

local function defineRegistry(kind, checks)
    local registry, order = {}, {}
    local Name = kind.name
    local api = "StyleFramework.register" .. Name .. "Pose"

    SF["register" .. Name .. "Pose"] = function(definition)
        if type(definition) ~= "table" then
            error(api .. ": expected a table", 2)
        end
        checks.id(Name .. "Pose", definition.id)
        checks.grip(Name .. "Pose", definition.grip)
        if registry[definition.id] then
            error(api .. ": a pose '" .. definition.id .. "' is already registered", 2)
        end
        local pose = checks.copy(definition)
        pose.holds, pose.without = holdSet(api, definition.holds), holdSet(api, definition.without)
        if pose.known ~= nil and type(pose.known) ~= "function" then
            error(api .. ": known must be a function of the character", 2)
        end
        for hold in pairs(pose.holds or {}) do
            madeFor[hold] = true
        end
        pose.index = #order + 1
        pose.kind = kind.field
        registry[pose.id] = pose
        order[#order + 1] = pose.id
        return pose
    end

    SF["get" .. Name .. "PoseInfo"] = function(id)
        return registry[id]
    end

    SF["get" .. Name .. "Poses"] = function(hold)
        local list = {}
        for _, id in ipairs(order) do
            if hold == nil or SF.poseFits(registry[id], hold) then
                list[#list + 1] = registry[id]
            end
        end
        return list
    end
    return registry
end

local function definePicks(kind, registry)
    local Name, field = kind.name, kind.field
    local api = "StyleFramework.set" .. Name .. "Pose"

    local function getPick(character, item)
        local hold = holdKey(item)
        return hold and SF._choices(character)[kind.picks][hold] or nil
    end
    SF["get" .. Name .. "Pick"] = getPick

    SF["set" .. Name .. "Pose"] = function(character, item, id)
        local hold = holdKey(item)
        if not hold then
            error(api .. ": name the item", 2)
        end
        if id ~= nil and id ~= SF.STOCK_POSE and not registry[id] then
            error(api .. ": no " .. field .. " pose '" .. tostring(id) .. "'", 2)
        end
        SF._choices(character)[kind.picks][hold] = id
    end

    -- The style field of the first style that accepts the main item and names a loaded pose that fits.
    local function default(character, item)
        local hold = holdKey(item) or "empty"
        local style = SF.itemStyles(character, mainOf(hold), function(s)
            local pose = type(s[field]) == "string" and registry[s[field]]
            return pose and SF.poseFits(pose, hold) and SF.poseKnown(character, pose) or false
        end)[1]
        return style and registry[style[field]] or nil
    end
    SF["default" .. Name .. "Pose"] = default

    SF["get" .. Name .. "Pose"] = function(character, item)
        local hold = holdKey(item) or "empty"
        local main = mainOf(hold)
        for _, key in ipairs(main ~= hold and main ~= "empty" and { hold, main } or { hold }) do
            local id = getPick(character, key)
            if id == SF.STOCK_POSE then
                return nil, true
            end
            local pose = id and registry[id]
            if pose and SF.poseFits(pose, hold) and SF.poseKnown(character, pose) then
                return pose, true
            end
        end
        return default(character, hold), false
    end
end

-- setup(checks): puts every kind's functions on SF. checks = { id, grip, copy }: SF_Moves.lua's, shared with moves.
function Poses.setup(checks)
    for _, kind in ipairs(SF.POSE_KINDS) do
        definePicks(kind, defineRegistry(kind, checks))
    end
end

-- The grip an item rests in, not aiming or guarding: its walk's while walking, else its sneak or rest pose's, or nil
-- (leave it as it is).
function SF.restGrip(character, item)
    local hold = item ~= nil and item == character:getPrimaryHandItem() and SF.getHold(character) or item
    local sneaking = character.isSneaking ~= nil and character:isSneaking()
    if character.isPlayerMoving ~= nil and character:isPlayerMoving() == true then
        local walk
        if sneaking then
            walk = SF.getSneakWalkPose(character, hold)
        else
            walk = SF.getWalkPose(character, hold)
        end
        if walk and walk.grip then
            return walk.grip
        end
    end
    local pose
    if sneaking then
        pose = SF.getSneakPose(character, hold)
    else
        pose = SF.getRestPose(character, hold)
    end
    return pose and pose.grip or nil
end

-- Pose blockers: while any says yes, no pose shows and the game (or the mod that said so) animates the character.
-- For mods that put the body somewhere a standing pose would be wrong: SF.addPoseBlocker("mymod", fn(character)).
local blockers = {}
local reported = {}

function SF.addPoseBlocker(id, fn)
    if type(id) ~= "string" or type(fn) ~= "function" then
        error("StyleFramework.addPoseBlocker: expected an id and a function", 2)
    end
    blockers[id] = fn
end

function SF.posesBlocked(character)
    for id, fn in pairs(blockers) do
        local ok, result = pcall(fn, character)
        if ok and result == true then
            return true
        elseif not ok and not reported[id] then
            reported[id] = true
            print("[StyleFramework] pose blocker " .. id .. " failed: " .. tostring(result))
        end
    end
    return false
end

-- Hardship: Inertia (HardshipInertia): lying, crawling, sitting against a wall or on a fence, its own poses play.
-- Inert without it. Its start and stop steps are below a picked pose's nodes, so a pick holds through them.
SF.addPoseBlocker("HardshipInertia", function(character)
    local HI = rawget(_G, "HardshipInertia")
    return HI ~= nil and type(HI.offFeet) == "function" and HI.offFeet(character) == true
end)

return Poses
