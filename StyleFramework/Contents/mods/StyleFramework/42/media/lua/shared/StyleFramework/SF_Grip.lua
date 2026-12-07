-- Grip: the chain decides how the weapon is held. Between swings, while aiming, a local player's melee weapon moves
-- to the grip of the move the next swing plays (SF.getNextStep: "two" both hands, "one" the main hand); while the
-- Guard key is held, to the guard pose's grip (SF.getGuardPose); at rest (neither), to its rest pose's grip
-- (SF.getRestPose, SF.restGrip), so the hands match the rest pose, or else the next move's grip. So the game's own
-- hand indicators, its idle and aim, and its
-- damage rules for a two-handed weapon in one hand follow the chain. A move with no grip leaves it as it is, and:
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
        local pose = SF.getGuardPose(character, weapon)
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

-- guardPoseTick(character): keeps SFGuardPose and SFRestPose current: the held item's guard pose while guarding
-- (standing or walking: SFWalking picks the standing node or the guard-walk clip, whose walk keeps the player
-- moving), its rest pose (its sneak pose, SFSneakPose, while sneaking) while holding a melee weapon standing still,
-- and not aiming, guarding or busy with an action ("" otherwise:
-- the game's own walk, run, sneak and actions play). Running and sprinting keep the game's run: the guard-walk
-- clips are walks.
local shownGuard, shownRest, shownSneak, shownAim, shownWalking = {}, {}, {}, {}, {}
local function show(character, shown, variable, pose)
    local id = pose and pose.id or ""
    local num = character:getPlayerNum()
    if shown[num] ~= id then
        shown[num] = id
        character:setVariable(variable, id)
    end
end

-- SFWalking, set only when it changes.
local function showWalking(character, walking)
    local num = character:getPlayerNum()
    if shownWalking[num] ~= walking then
        shownWalking[num] = walking
        character:setVariable(SF.VARIABLES.guardWalking, walking)
    end
end

-- The rest pose, or the sneak pose while sneaking, when still ("" otherwise).
local function showStill(character, weapon, still)
    local sneaking = character:isSneaking()
    show(character, shownRest, SF.VARIABLES.restPose,
        still and not sneaking and SF.getRestPose(character, weapon) or nil)
    show(character, shownSneak, SF.VARIABLES.sneakPose,
        still and sneaking and SF.getSneakPose(character, weapon) or nil)
end

-- The aim pose when ready to aim and not dodging ("" otherwise).
local function showAim(character, weapon, ready)
    local dodging = SF.isDodging and SF.isDodging(character) == true
    show(character, shownAim, SF.VARIABLES.aimPose,
        ready and not dodging and SF.getAimPose(character, weapon) or nil)
end

function SF.guardPoseTick(character)
    if not (instanceof(character, "IsoPlayer") and character:isLocalPlayer()) then
        return
    end
    local weapon = character:getPrimaryHandItem()
    local guarding = SF.isGuarding(character)
    show(character, shownGuard, SF.VARIABLES.guardPose, guarding and SF.getGuardPose(character, weapon) or nil)
    local walking = character:isPlayerMoving() == true
    showWalking(character, walking)
    local acting = character:getVariableBoolean("PerformingAction") or not character:getCharacterActions():isEmpty()
    local melee = SF.isMeleeWeapon(weapon)
    local aiming = character:isAiming()
    local free = not guarding and melee and not acting
    showStill(character, weapon, free and not aiming and not walking)
    showAim(character, weapon, free and aiming)
end

-- The guard and rest poses a local player shows now ("" with none), for the relay.
function SF.getShownGuardPose(character)
    return shownGuard[character:getPlayerNum()] or ""
end

-- Whether a local player is on the move (SFWalking), for the relay: it picks their guard-walk nodes.
function SF.getShownGuardWalking(character)
    return shownWalking[character:getPlayerNum()] == true
end

function SF.getShownRestPose(character)
    return shownRest[character:getPlayerNum()] or ""
end

function SF.getShownSneakPose(character)
    return shownSneak[character:getPlayerNum()] or ""
end

function SF.getShownAimPose(character)
    return shownAim[character:getPlayerNum()] or ""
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
