-- Grip: the chain decides how the weapon is held. Between swings, while aiming, a local player's melee weapon moves
-- to the grip of the move the next swing plays (SF.getNextStep: "two" both hands, "one" the main hand); while the
-- Guard key is held, to the guard pose's grip (SF.getGuardPose); at rest (neither), to its rest, sneak or walk pose's
-- grip (SF.restGrip), so the hands match the pose, or else the next move's grip. So the game's own hand indicators,
-- its idle and aim, and its damage rules for a two-handed weapon in one hand follow the chain. A move
-- with no grip leaves it as it is, and:
--   - an item the game marks two-handed only (a sledgehammer: isRequiresEquippedBothHands) stays in both hands;
--   - a two-handed move with something else in the off hand swings one-handed: the off-hand item is never moved;
--   - nothing changes during a swing, a timed action, in a vehicle, or within GAP_MS of the last change.
--
--   SF.wantedGrip(character)        the grip the weapon should be in now, or nil
--   SF.applyGrip(character, grip)   moves the weapon to it here and now, if the rules allow; true if it moved
--   SF.gripTick(character)          every update, from the client (SF_AttackInput.lua)
--
-- Multiplayer: the client moves the weapon at once and sends the "sf:grip" effect; the server checks the weapon is
-- the one in the player's main hand, applies the same rules to its copy and sends the hands to everyone
-- (sendEquip, as the game's equip action does). Prepared for multiplayer but untested.
require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Guard"
local SF = require "StyleFramework/SF_Effects"

local GAP_MS = 250
local EFFECT = "sf:grip"

local last = {} -- local player num -> time of the last change

local function log(character, grip, item)
    if SF.trace then
        print("[StyleFramework] grip to=" .. grip .. " item=" .. tostring(item and item:getFullType()) ..
            " player=" .. tostring(character:getPlayerNum()))
    end
end

function SF.applyGrip(character, grip)
    local weapon = character:getPrimaryHandItem()
    if not SF.isMeleeWeapon(weapon) then
        return false
    end
    local off = character:getSecondaryHandItem()
    if grip == "two" then
        if off ~= nil then
            return false -- already in both hands, or the off hand is busy
        end
        character:setSecondaryHandItem(weapon)
    elseif grip == "one" then
        if off ~= weapon or weapon:isRequiresEquippedBothHands() then
            return false
        end
        character:setSecondaryHandItem(nil)
    else
        return false
    end
    return true
end

function SF.wantedGrip(character)
    local weapon = character:getPrimaryHandItem()
    if not SF.isMeleeWeapon(weapon) then
        return nil
    end
    if SF.isGuarding(character) then
        local pose = SF.getGuardPose(character, SF.getHold(character))
        return pose and pose.grip or nil
    end
    if not character:isAiming() then
        local rest = SF.restGrip(character, weapon)
        if rest then
            return rest
        end
    end
    local step = SF.getNextStep(character)
    return step and step.grip or nil
end

local function busy(character)
    return character:isDead() or character:getVehicle() ~= nil or SF.isSwinging(character)
        or character:getVariableBoolean("PerformingAction") or not character:getCharacterActions():isEmpty()
end

function SF.gripTick(character)
    if not (instanceof(character, "IsoPlayer") and character:isLocalPlayer()) then
        return
    end
    local grip = SF.wantedGrip(character)
    if not grip or busy(character) then
        return
    end
    local num = character:getPlayerNum()
    local now = getTimestampMs()
    if last[num] and now - last[num] < GAP_MS then
        return
    end
    local weapon = character:getPrimaryHandItem()
    if not SF.applyGrip(character, grip) then
        return
    end
    last[num] = now
    log(character, grip, weapon)
    if isClient() then
        SF.runEffect(character, EFFECT, nil, { item = weapon:getID(), two = grip == "two" })
    end
end

-- guardPoseTick(character): keeps the pose variables current, each the pose of what's held (SF_Poses.lua) or "" for
-- the game's own animation: SFGuardPose while guarding (SFWalking picks its standing node or its walk), SFAimPose
-- while aiming, else by what the character does: SFRestPose standing, SFSneakPose crouched, SFWalkPose walking and
-- SFSneakWalkPose walking crouched. None but the guard's shows during an action, and none at all while a pose blocker
-- says so (SF.addPoseBlocker). Running and sprinting keep the game's own.
local shown = {} -- variable -> { local player num -> its value }
local function set(character, variable, value)
    local mine = shown[variable]
    if not mine then
        mine = {}
        shown[variable] = mine
    end
    local num = character:getPlayerNum()
    if mine[num] ~= value then
        mine[num] = value
        character:setVariable(variable, value)
    end
end

local function getShown(character, variable)
    return shown[variable] and shown[variable][character:getPlayerNum()]
end

-- The kind a free character (not guarding, acting or blocked) shows now, or nil.
local function freeKind(character, walking)
    if character:isAiming() then
        return not (SF.isDodging and SF.isDodging(character) == true) and "aimPose" or nil
    elseif character:isSneaking() then
        return walking and "sneakWalkPose" or "sneakPose"
    end
    return walking and "walkPose" or "restPose"
end

local GETTERS = { aimPose = "getAimPose", sneakWalkPose = "getSneakWalkPose", sneakPose = "getSneakPose",
    walkPose = "getWalkPose", restPose = "getRestPose" }
local FREE_KINDS = { "restPose", "sneakPose", "walkPose", "sneakWalkPose", "aimPose" }

-- A picked walk is one clip, where the game blends its walk with a slow one by WalkSpeed (load, tiredness, injury)
-- and with limps by WalkInjury. So its node plays at the speed that blend would move at, and a limp is the game's.
local WALK, WALK_SLOW = 1.04, 0.625         -- the game's walk node's speed; its slow walk's share of the walk's stride
local SNEAK_SLOW, LOW_SLOW = 0.75, 0.80     -- the same for its sneak walks, and those low by a wall or furniture
local SCALE_STEP = 0.02                     -- changes smaller than this aren't worth setting

local function limping(character)
    return math.abs(character:getVariableFloat("WalkInjury", 0)) > 0.01
end

local function showScale(character, kind)
    local speed = math.max(0, math.min(1, character:getVariableFloat("WalkSpeed", 1)))
    local variable, scale
    if kind == "walkPose" then
        variable, scale = SF.VARIABLES.walkScale, WALK * (WALK_SLOW + (1 - WALK_SLOW) * speed)
    else
        variable = SF.VARIABLES.sneakWalkScale
        local slow = character:getVariableBoolean("nearWallCrouching") and LOW_SLOW or SNEAK_SLOW
        scale = character:getVariableFloat("sneakLimpSpeedScale", 1) * (slow + (1 - slow) * speed)
    end
    local now = getShown(character, variable)
    if now == nil or math.abs(now - scale) >= SCALE_STEP then
        set(character, variable, scale)
    end
end

-- The pose of that kind for what's held, or nil: a pose made for the hold, or any with a melee weapon.
local function freePose(character, kind)
    local hold = SF.getHold(character)
    local melee = SF.isMeleeWeapon(character:getPrimaryHandItem())
    if not melee and not SF.isPoseHold(hold) then
        return nil
    end
    local pose = SF[GETTERS[kind]](character, hold)
    if not pose or not (melee or pose.holds) then
        return nil
    end
    if kind == "walkPose" or kind == "sneakWalkPose" then
        if limping(character) and not pose.limps then
            return nil
        end
        showScale(character, kind)
    end
    return pose
end

function SF.guardPoseTick(character)
    if not (instanceof(character, "IsoPlayer") and character:isLocalPlayer()) then
        return
    end
    local blocked = SF.posesBlocked(character)
    local guarding = SF.isGuarding(character)
    local guard = guarding and not blocked and SF.getGuardPose(character, SF.getHold(character)) or nil
    set(character, SF.VARIABLES.guardPose, guard and guard.id or "")
    local walking = character:isPlayerMoving() == true
    set(character, SF.VARIABLES.guardWalking, walking)
    local acting = character:getVariableBoolean("PerformingAction") or not character:getCharacterActions():isEmpty()
    local kind = not (guarding or blocked or acting) and freeKind(character, walking) or nil
    local pose = kind and freePose(character, kind)
    for _, each in ipairs(FREE_KINDS) do
        set(character, SF.VARIABLES[each], pose and each == kind and pose.id or "")
    end
end

-- What a local player shows now ("" with none), for the relay: SF.getShownGuardPose(character) and so on.
for name, variable in pairs({ Guard = "guardPose", Rest = "restPose", Sneak = "sneakPose", Walk = "walkPose",
    SneakWalk = "sneakWalkPose", Aim = "aimPose" }) do
    SF["getShown" .. name .. "Pose"] = function(character)
        return getShown(character, SF.VARIABLES[variable]) or ""
    end
end

-- Whether a local player is on the move (SFWalking), for the relay: it picks their guard-walk nodes.
function SF.getShownGuardWalking(character)
    return getShown(character, SF.VARIABLES.guardWalking) == true
end

SF.registerEffect(EFFECT, {
    range = 1,
    server = function(caster, _, _, data)
        local weapon = caster and caster:getPrimaryHandItem()
        if not weapon or weapon:getID() ~= data.item then
            return false
        end
        if SF.applyGrip(caster, data.two == true and "two" or "one") and isServer() then
            sendEquip(caster) -- the game's own: the server sends a player's hands to every client
        end
        return false -- nothing to show: the hands reach everyone through sendEquip
    end,
    show = function() end,
})

return SF
