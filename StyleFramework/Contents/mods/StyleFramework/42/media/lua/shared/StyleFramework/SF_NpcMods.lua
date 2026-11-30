-- The NPC mods Style Framework knows, for its combat (SF_Combat.lua) and its NPC layer (SF_Npcs.lua): their kinds,
-- and adapters for the ways each one fights, arms and animates its NPCs. Each does nothing unless its mod is loaded.
-- Damage paths verified in single player on 2026-11-25 (the dev kit's NPC probe, dev/SF_NpcProbe.lua):
--
--   echoes     Echoes of Humanity (SF_NpcEchoes.lua): survivor bodies; its fights land through the game's Hit.
--   alife      Project A-Life (SF_NpcALife.lua): actors on zombie bodies; it wounds and weighs blows its own way.
--   bandits    Bandits, and mods built on it (SF_NpcBandits.lua): zombie bodies with a brain; it hits players on
--              the client that runs them.
--   knoxbound  Knoxbound Survivors (here): player bodies marked KnoxboundNpc in modData. Its NPCs hit through the
--              game's Hit, from Lua.
--
-- The adapters' patches are installed once every mod's Lua has loaded, server Lua included: at OnGameStart (single
-- player, a client) or OnServerStarted (a server), before the NPC mods build their NPCs.
local SF = require "StyleFramework/SF_Npcs"
require "StyleFramework/SF_NpcEchoes"
require "StyleFramework/SF_NpcALife"
require "StyleFramework/SF_NpcBandits"
local Npcs = SF._Npcs

-- Knoxbound's survivors are player bodies outside the cell's zombie and survivor lists, so SF.forEachBody needs
-- them from Knoxbound itself: its Director keeps each survivor (npc.player, the body). Found missing 2026-11-27: the
-- scans (powers' areas aside, which read squares) never saw a Knoxbound NPC.
local function knoxboundDirector()
    local director = rawget(_G, "Knoxbound") and Knoxbound.Director
    return type(director) == "table" and director or nil
end

SF.registerNpcKind("knoxbound", {
    is = function(character)
        return instanceof(character, "IsoPlayer") and character:getModData().KnoxboundNpc ~= nil
    end,
    present = function()
        return knoxboundDirector() ~= nil
    end,
    bodies = function()
        local list, director = {}, knoxboundDirector()
        for _, npc in ipairs(director and type(director.npcs) == "table" and director.npcs or {}) do
            local body = type(npc) == "table" and npc.player or nil
            if body and not body:isDead() then list[#list + 1] = body end
        end
        return list
    end,
    fighting = function(npc)
        return (npc.isAiming and npc:isAiming()) or (npc.getAttackedBy and npc:getAttackedBy() ~= nil) or false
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
        local kn = type(md) == "table" and md.KnoxboundNpc or nil
        local fid = type(kn) == "table" and (kn.faction or kn.group or kn.factionId) or nil
        if fid == nil or fid == "" then return nil end
        return tostring(fid), tostring(fid)
    end,
})

local installed = false
local function install()
    if installed then
        return
    end
    installed = true
    for _, installer in ipairs(Npcs.installers) do
        local ok, err = pcall(installer.fn)
        if not ok then
            print("[StyleFramework] npc_mod_install_failed mod=" .. installer.name .. " error=" .. tostring(err))
        end
    end
end
SF._Combat.installNpcMods = install
for _, event in ipairs({ "OnGameStart", "OnServerStarted" }) do
    if Events and Events[event] then
        Events[event].Add(install)
    end
end

return SF
