-- Wires attacks (SF_Attacks.lua) and layers (SF_Layers.lua) to the game: the move and the layer variables are kept
-- current every player update, with the attack button's state and the Continuous heavy attacks option (the
-- per-click gate), swings are counted from the game's own swing events, hits run the item's layer, and
-- the Heavy attacks key (SF_Options.lua, Caps Lock by default) turns heavy attacks on and off.
local SF = require "StyleFramework/SF_Attacks"
require "StyleFramework/SF_Layers"
local SFO = require "StyleFramework/SF_Options"

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

Events.OnPlayerUpdate.Add(function(character)
    if isLocal(character) then
        SF.attackInput(character, isMouseButtonDown(0),
            SFO.continuousHeavy and SFO.continuousHeavy:getValue() or false)
        SF.attackTick(character)
        SF.layerTick(character)
    end
end)

-- A hit with an item that carries a layer runs the layer's onHit.
Events.OnWeaponHitCharacter.Add(function(character, target, weapon, damage)
    SF.layerHit(character, target, weapon, damage)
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
