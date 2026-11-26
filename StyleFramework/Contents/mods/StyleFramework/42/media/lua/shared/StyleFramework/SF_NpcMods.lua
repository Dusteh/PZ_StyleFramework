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

SF.registerNpcKind("knoxbound", {
    is = function(character)
        return instanceof(character, "IsoPlayer") and character:getModData().KnoxboundNpc ~= nil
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
