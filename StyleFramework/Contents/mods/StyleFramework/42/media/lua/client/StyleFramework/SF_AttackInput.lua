-- Wires attacks (SF_Attacks.lua) and layers (SF_Layers.lua) to the game: the move and the layer variables are kept
-- current every player update, with the attack button's state and the Continuous heavy attacks option (the
-- per-click gate), swings are counted from the game's own swing events, hits run the item's layer, and
-- the Heavy attacks key (SF_Options.lua, Caps Lock by default) turns heavy attacks on and off, and the guard is up
-- while the Guard key is held (the keyboard player only; not while a placement cursor or the chat has the key), with
-- the item's guard pose (SFGuardPose) and, at rest, its rest pose (SFRestPose), and the weapon is kept in the next
-- move's grip (SF_Grip.lua).
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Guard"
require "StyleFramework/SF_Grip"
require "StyleFramework/SF_Techniques"
local SFO = require "StyleFramework/SF_Options"

-- Why the Guard key is the game's just now, or nil: a placement cursor (furniture, 3D items, building) takes Tab to
-- change its mode, and the chat's text box to switch streams while you type. (Not ISChat.focused: a pinned, unlocked
-- chat window keeps that true all the time.)
local function keyBusy(character)
    local cell = getCell()
    if cell and cell:getDrag(character:getPlayerNum()) ~= nil then
        return "cursor"
    end
    local chat = ISChat and ISChat.instance
    local entry = chat and chat.textEntry
    if entry and type(entry.isFocused) == "function" and entry:isFocused() then
        return "chat"
    end
    return nil
end

local lastGuardLog = nil -- what the last guard log line said, so each change is logged once

local function logGuard(state)
    if state ~= lastGuardLog then
        lastGuardLog = state
        if SF.trace then
            print("[StyleFramework] guard state=" .. state)
        end
    end
end

-- The keyboard player's guard: up while the Guard key is held, unless the game has the key.
local function guardHeld(character)
    local key = SFO.guardKey and SFO.guardKey:getValue() or Keyboard.KEY_NONE
    if character:getPlayerNum() ~= 0 or key == Keyboard.KEY_NONE or not isKeyDown(key) then
        if lastGuardLog then logGuard("down") end
        return false
    end
    if character:isDead() or isGamePaused() then
        return false
    end
    local busy = keyBusy(character)
    if busy then
        logGuard("ignored reason=" .. busy)
        return false
    end
    logGuard("up key=" .. tostring(key))
    return true
end

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

Events.OnPlayerUpdate.Add(function(character)
    if isLocal(character) then
        SF.attackInput(character, isMouseButtonDown(0),
            SFO.continuousHeavy and SFO.continuousHeavy:getValue() or false)
        SF.attackTick(character)
        SF.layerTick(character)
        SF.setGuarding(character, guardHeld(character))
        SF.guardPoseTick(character)
        SF.gripTick(character)
        if SF.sneakTick then SF.sneakTick(character) end
    end
end)

-- The attack ban, kept last: handlers run in the order they were added, which is the mods' load order, and the game
-- reads the ban right after them. Added again as a game starts, so it's after every mod's.
local keptLogged = false
local function keepBan(character)
    if isLocal(character) and SF.keepAttackBan(character) and not keptLogged then
        keptLogged = true
        print("[StyleFramework] attack_ban_kept reason=another_mod_clears_it")
    end
end

Events.OnPlayerUpdate.Add(keepBan)
Events.OnGameStart.Add(function()
    Events.OnPlayerUpdate.Remove(keepBan)
    Events.OnPlayerUpdate.Add(keepBan)
end)

-- A hit with an item that carries a layer runs the layer's onHit; a swing's first counts toward the item's tracks.
Events.OnWeaponHitCharacter.Add(function(character, target, weapon, damage)
    SF.layerHit(character, target, weapon, damage)
    if isLocal(character) then
        SF.attackHit(character, target, weapon)
    end
    if SF._Techniques then
        SF._Techniques.onHit(character, target, weapon, damage)
    end
end)

Events.OnWeaponSwing.Add(function(character, weapon)
    if isLocal(character) then
        SF.attackSwing(character, weapon)
    end
end)

-- A technique's swings are the item's: a shove (the shove key, or a mod shoving) uses none up.
SF.registerSwing("sf_techniques", function(character, _, kind)
    if kind ~= "shove" and SF._Techniques then
        SF._Techniques.onSwing(character)
    end
end)

Events.OnPlayerAttackFinished.Add(function(character, weapon)
    if isLocal(character) then
        SF.attackFinished(character, weapon)
    end
end)

Events.OnCreatePlayer.Add(function(_, character)
    SF.resetAttacks(character)
    SF.resetLayers(character)
end)

Events.OnKeyPressed.Add(function(key)
    if key == Keyboard.KEY_NONE or key ~= SFO.heavyKey:getValue() then
        return
    end
    local player = getSpecificPlayer(0)
    if not player or player:isDead() then
        return
    end
    local on = not SF.isHeavyMode(player)
    SF.setHeavyMode(player, on)
    player:setHaloNote(getText(on and "UI_SF_Heavy_On" or "UI_SF_Heavy_Off"))
end)
