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

local calmed = {} -- npc -> { banned, sneaking }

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
    hostile = function(npc, other)
        if instanceof(other, "IsoZombie") and not SF.isNpc(other) then
            return true
        end
        if npc.getAttackedBy and npc:getAttackedBy() == other then
            return true
        end
        if other.getAttackedBy and other:getAttackedBy() == npc then
            return true
        end
        return false
    end,
    faction = function(npc)
        local md = npc.getModData and npc:getModData() or nil
        if type(md) ~= "table" then return nil end
        local fid = md["EchoesOfHumanity.Npc.FactionTag"] or md["EchoesOfHumanity.Npc.FactionId"]
        if fid == nil or fid == "" then return nil end
        local idStr = tostring(fid)
        local name = idStr
        local fo = type(EchoesOfHumanity) == "table" and EchoesOfHumanity.FieldOperations or nil
        if type(fo) == "table" and type(fo.contactFactions) == "table" then
            local info = fo.contactFactions[fid]
            if type(info) == "string" and info ~= "" then
                name = info ~= idStr and (info .. " " .. idStr) or info
            elseif type(info) == "table" then
                name = info.name or info.displayName or name
            end
        end
        return idStr, name
    end,
    factions = function()
        local out, seen = {}, {}
        local fo = type(EchoesOfHumanity) == "table" and EchoesOfHumanity.FieldOperations or nil
        if type(fo) == "table" and type(fo.contactFactions) == "table" then
            for fid, info in pairs(fo.contactFactions) do
                local idStr = fid ~= nil and tostring(fid) or ""
                if idStr ~= "" and not seen[idStr] then
                    seen[idStr] = true
                    local label = idStr
                    if type(info) == "string" and info ~= "" then
                        label = info ~= idStr and (info .. " " .. idStr) or info
                    elseif type(info) == "table" then
                        label = info.name or info.displayName or idStr
                    end
                    out[#out + 1] = { id = idStr, name = tostring(label) }
                end
            end
        end
        return out
    end,
    heal = function(npc, share)
        local healed = false
        local bd = npc.getBodyDamage and npc:getBodyDamage()
        if bd then
            local parts = bd.getBodyParts and bd:getBodyParts()
            if parts then
                for i = 0, parts:size() - 1 do
                    local part = parts:get(i)
                    if part and part.getBleedingTime and part:getBleedingTime() > 0 then
                        part:setBleedingTime(0)
                        if part.setBandaged then part:setBandaged(true, 1) end
                        healed = true
                    end
                end
            end
            local before = bd.getOverallBodyHealth and tonumber(bd:getOverallBodyHealth()) or 100
            if before < 99.5 and bd.AddGeneralHealth then
                bd:AddGeneralHealth(math.max(10, share * 100))
                healed = true
            end
        end
        if npc.getHealth and npc.setHealth then
            local h = tonumber(npc:getHealth()) or 1
            if h > 0 and h < 0.995 then
                npc:setHealth(math.min(1.0, h + share))
                healed = true
            end
        end
        if not healed then return "not_needed" end
        return {}
    end,
    status = function(npc, name, on)
        if name == "calm" or name == "fleeing" then
            if on then
                if not calmed[npc] then
                    calmed[npc] = {
                        banned = npc.isBannedAttacking and npc:isBannedAttacking() or false,
                        sneaking = npc.isSneaking and npc:isSneaking() or false,
                    }
                end
                if npc.setAttackedBy then pcall(npc.setAttackedBy, npc, nil) end
                if npc.setBannedAttacking then pcall(npc.setBannedAttacking, npc, true) end
                if npc.setVariable then pcall(npc.setVariable, npc, "bAiming", false) end
                if name == "fleeing" then
                    if npc.setSneaking then pcall(npc.setSneaking, npc, true) end
                    if npc.setVariable then pcall(npc.setVariable, npc, "PSFearCower", true) end
                    local st = npc.getStats and npc:getStats()
                    if st and CharacterStat and CharacterStat.PANIC and st.add then
                        pcall(st.add, st, CharacterStat.PANIC, 100)
                    end
                end
            else
                local was = calmed[npc]
                calmed[npc] = nil
                if npc.setVariable then pcall(npc.setVariable, npc, "PSFearCower", false) end
                if was and not npc:isDead() then
                    if npc.setBannedAttacking then pcall(npc.setBannedAttacking, npc, was.banned) end
                    if name == "fleeing" and npc.setSneaking then pcall(npc.setSneaking, npc, was.sneaking) end
                end
            end
            return true
        end
        return false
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
