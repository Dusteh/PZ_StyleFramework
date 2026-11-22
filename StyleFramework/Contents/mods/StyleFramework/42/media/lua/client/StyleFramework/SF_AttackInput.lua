-- Wires attacks (SF_Attacks.lua) to the game: the move is kept current every player update, swings are counted from
-- the game's own swing events, and the Heavy attacks key (SF_Options.lua, Caps Lock by default) turns heavy attacks
-- on and off.
local SF = require "StyleFramework/SF_Attacks"
local SFO = require "StyleFramework/SF_Options"

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

Events.OnPlayerUpdate.Add(function(character)
    if isLocal(character) then
        SF.attackTick(character)
    end
end)

Events.OnWeaponSwing.Add(function(character, weapon)
    if isLocal(character) then
        SF.attackSwing(character, weapon)
    end
end)

Events.OnPlayerAttackFinished.Add(function(character, weapon)
    if isLocal(character) then
        SF.attackFinished(character, weapon)
    end
end)

Events.OnCreatePlayer.Add(function(_, character)
    SF.resetAttacks(character)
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
