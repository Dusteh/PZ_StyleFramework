-- Keeps each local player's active style current. Equipment can change by many paths (timed actions, drops,
-- breaks, other mods), and the game fires an event for only some, so this polls a cheap loadout signature every few
-- updates, and the events it does fire make the next update re-resolve at once.
local SF = require "StyleFramework/SF_API"

local POLL_EVERY = 6 -- player updates between loadout checks (about a tenth of a second)
local countdown = {}

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

local function onPlayerUpdate(player)
    if not isLocal(player) then
        return
    end
    local num = player:getPlayerNum()
    local left = (countdown[num] or 0) - 1
    if left > 0 then
        countdown[num] = left
        return
    end
    countdown[num] = POLL_EVERY
    SF.update(player)
end

local function onEquip(character)
    if isLocal(character) then
        SF.markDirty(character)
        countdown[character:getPlayerNum()] = 0
    end
end

local function onCreatePlayer(num, player)
    SF.reset(player)
    SF.initVariables(player)
    countdown[num] = 0
end

local function onPlayerDeath(player)
    if isLocal(player) then
        SF.reset(player)
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
Events.OnEquipPrimary.Add(onEquip)
Events.OnEquipSecondary.Add(onEquip)
Events.OnClothingUpdated.Add(onEquip)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnPlayerDeath.Add(onPlayerDeath)
