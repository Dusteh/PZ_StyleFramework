-- Echoes of Humanity's NPCs (SF_NpcMods.lua loads this): survivor bodies (IsoSurvivor) its Java runs.
--
--   Hits      its fights land through the game's Hit, so SF_Combat's OnWeaponHitCharacter catcher covers every one
--             (NPC on player, player on NPC, NPC on NPC). In multiplayer its server decides players' hits on them.
--   Ids       each body carries its NPC's instance id in modData (EchoesOfHumanity.Npc.InstanceId), kept for good.
--   Bodies    EoH builds them with a constructor that doesn't put them in the cell's survivor list
--             (IsoSurvivor(SurvivorDesc, IsoCell, x, y, z, bool); only IsoSurvivor(IsoCell) adds itself), so they're
--             found in the cell's moving objects (getObjectListForLua, a copy), walked at most every BODIES_MS.
--   Fighting  striking, aiming, or for a moment after it's hit.
--   Weapons   EoH arms its NPCs in Java, so they're looked over every ARM_MS where EoH runs them (single player,
--             or the server): SF.armNpcHolding.
--   Reactions the default: a survivor's hit reaction, drawn on the clients in multiplayer.
local SF = require "StyleFramework/SF_Npcs"
local Npcs = SF._Npcs

local ID_KEY = "EchoesOfHumanity.Npc.InstanceId"
local BODIES_MS = 250
local ARM_MS = 2000

local function present()
    return type(EchoesOfHumanity) == "table"
end

local function instanceId(character)
    local id = character:getModData()[ID_KEY]
    if id == nil or id == "" then
        return nil
    end
    return tostring(id)
end

local bodies, bodiesMs, bodiesCell = {}, -BODIES_MS, nil
local function eohBodies()
    local now, cell = getTimestampMs(), getCell()
    if cell == bodiesCell and now - bodiesMs < BODIES_MS then
        return bodies
    end
    bodies, bodiesMs, bodiesCell = {}, now, cell
    local list = cell and cell:getObjectListForLua()
    for i = 0, (list and list:size() or 0) - 1 do
        local object = list:get(i)
        if instanceof(object, "IsoSurvivor") and instanceId(object) then
            bodies[#bodies + 1] = object
        end
    end
    return bodies
end

SF.registerNpcKind("echoes", {
    is = function(character)
        return instanceof(character, "IsoSurvivor")
    end,
    serverHits = true,
    present = present,
    id = instanceId,
    bodies = eohBodies,
    fighting = function(npc)
        return npc:isAiming() or npc:getAttackedBy() ~= nil
    end,
})

local nextArm = 0
local function onTick()
    if Npcs.off.echoes or not Npcs.hasWeapons() or not present() then
        return
    end
    local now = getTimestampMs()
    if now < nextArm then
        return
    end
    nextArm = now + ARM_MS
    for _, npc in ipairs(eohBodies()) do
        local id = not npc:isDead() and instanceId(npc)
        if id then
            SF.armNpcHolding(npc, id)
        end
    end
end
Npcs.echoesArmTick = onTick

Npcs.addInstaller("echoes", function()
    if not present() then
        return
    end
    if not isClient() and Events and Events.OnTick then
        Events.OnTick.Add(onTick)
    end
    print("[StyleFramework] npc_mod_patched mod=echoes missing=none")
end)

return SF
