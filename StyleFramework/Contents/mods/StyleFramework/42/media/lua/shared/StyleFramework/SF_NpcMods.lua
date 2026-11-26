-- The NPC mods Style Framework knows (SF_Combat.lua): their kinds, and adapters for the ones that wound players their
-- own way. Each does nothing unless its mod is loaded. Verified in single player on 2026-11-25 (NPCBridgeProbe):
--
--   echoes     Echoes of Humanity: survivor bodies (IsoSurvivor). Its fights land through the game's Hit, so the
--              OnWeaponHitCharacter catcher covers them. In multiplayer its server decides players' hits on them.
--   knoxbound  Knoxbound Survivors: player bodies marked KnoxboundNpc in modData. Its NPCs hit through the game's
--              Hit, from Lua.
--   alife      Project A-Life: actors (ProjectALife.HumanDamage.isActor). It wounds players with
--              BodyDamage.DamageFromWeapon (caught by SF_Combat), so its shooters are noted (SF.withAttacker)
--              around the calls that lead there: Combat.resolveAttack, ModuleGunner.grazePlayer and
--              Executor.woundPlayer. It weighs players' blows on its NPCs itself (AIFence.weighBlow, asking
--              Fence.shield whether armor stopped one), so guards are asked there too (source "alife_fence"). A hit
--              on its NPC goes through its own damage (HumanDamage.apply), and a stopped hit mutes the player's
--              pain cry.
--   bandits    Bandits (and mods built on it): zombie bodies with a brain in modData. Its NPCs hit players on the
--              client that runs them, through PlayerDamageModel.BulletHit, MeleeHit and BareHandHit, wrapped here
--              (source "bandits"); a stopped hit mutes the pain cry and blood splash after it. A hit on a bandit
--              from a client syncs its health the way Bandits does.
local SF = require "StyleFramework/SF_Combat"

local MUTE_MS = 250

local function pack(...)
    return { n = select("#", ...), ... }
end

-- Replaces owner[key] with wrapper(original, ...); false when it isn't there.
local function wrap(owner, key, wrapper)
    if type(owner) ~= "table" or type(owner[key]) ~= "function" then
        return false
    end
    local original = owner[key]
    owner[key] = function(...)
        return wrapper(original, ...)
    end
    return true
end

local function logPatched(mod, names, done)
    local missing = {}
    for i, ok in ipairs(done) do
        if not ok then
            missing[#missing + 1] = names[i]
        end
    end
    print("[StyleFramework] npc_mod_patched mod=" .. mod .. " missing=" ..
        (#missing > 0 and table.concat(missing, ",") or "none"))
end

-- Echoes of Humanity -------------------------------------------------------------------------------------------------

SF.registerNpcKind("echoes", {
    is = function(character)
        return instanceof(character, "IsoSurvivor")
    end,
    serverHits = true,
})

-- Knoxbound Survivors ------------------------------------------------------------------------------------------------

SF.registerNpcKind("knoxbound", {
    is = function(character)
        return instanceof(character, "IsoPlayer") and character:getModData().KnoxboundNpc ~= nil
    end,
})

-- Project A-Life -----------------------------------------------------------------------------------------------------

local function alifeDamage()
    local A = ProjectALife
    local HumanDamage = type(A) == "table" and A.HumanDamage or nil
    return type(HumanDamage) == "table" and HumanDamage or nil
end

SF.registerNpcKind("alife", {
    is = function(character)
        local HumanDamage = alifeDamage()
        return HumanDamage ~= nil and type(HumanDamage.isActor) == "function" and HumanDamage.isActor(character) == true
    end,
    -- As A-Life presents its own hits: one the NPC's armor stopped lands on the body.
    hit = function(npc, attacker, weapon)
        local HumanDamage = alifeDamage()
        if not attacker or type(HumanDamage.apply) ~= "function" then
            return false
        end
        local applied, dealt, zone, outcome = HumanDamage.apply(attacker, npc, weapon, 1)
        if not applied then
            return false
        end
        local Combat = ProjectALife.Combat
        if type(Combat) == "table" and type(Combat.presentHumanHit) == "function" and type(Combat.nowMs) == "function" then
            pcall(Combat.presentHumanHit, npc, attacker, dealt, outcome == "blocked" and "body" or zone, true,
                Combat.nowMs())
        end
        return true
    end,
})

local function painCry(source, sound)
    return SF.justStopped(source, MUTE_MS) and type(sound) == "string" and sound:find("PainFrom") ~= nil
end

local wielder = nil -- who struck the blow AIFence.weighBlow is weighing

local function installALife()
    local A = ProjectALife
    if type(A) ~= "table" then
        return
    end
    local Fence = A.AIFence
    local done = {
        wrap(A.Combat, "resolveAttack", function(original, actor, shell, ...)
            return SF.withAttacker(shell, original, actor, shell, ...)
        end),
        wrap(A.ModuleGunner, "grazePlayer", function(original, shell, ...)
            return SF.withAttacker(shell, original, shell, ...)
        end),
        wrap(A.Executor, "woundPlayer", function(original, victim, weaponType, issuedWeapon, part, attacker, ...)
            return SF.withAttacker(attacker, original, victim, weaponType, issuedWeapon, part, attacker, ...)
        end),
        wrap(A.AudioPolicy, "playFrom", function(original, source, sound, ...)
            if painCry(source, sound) then
                return
            end
            return original(source, sound, ...)
        end),
        wrap(A.SoundVolume, "playSource", function(original, category, source, name, ...)
            if painCry(source, name) then
                return
            end
            return original(category, source, name, ...)
        end),
        wrap(Fence, "weighBlow", function(original, shell, by, ...)
            local previous = wielder
            wielder = by
            local result = pack(pcall(original, shell, by, ...))
            wielder = previous
            if not result[1] then
                error(result[2], 0)
            end
            return unpack(result, 2, result.n)
        end),
        wrap(Fence, "shield", function(original, shell, bodyPart, weapon, ...)
            if wielder and instanceof(wielder, "IsoPlayer") then
                local blade = weapon or (type(Fence.heldWeapon) == "function" and Fence.heldWeapon(wielder)) or nil
                local Combat = SF._Combat
                if SF.judgeHit(Combat.hitOf(wielder, shell, blade, nil, true, "alife_fence")) then
                    return true, true
                end
            end
            return original(shell, bodyPart, weapon, ...)
        end),
    }
    logPatched("alife", { "Combat.resolveAttack", "ModuleGunner.grazePlayer", "Executor.woundPlayer",
        "AudioPolicy.playFrom", "SoundVolume.playSource", "AIFence.weighBlow", "AIFence.shield" }, done)
end

-- Bandits ------------------------------------------------------------------------------------------------------------

local function bandits()
    return type(BanditUtils) == "table"
end

SF.registerNpcKind("bandits", {
    is = function(character)
        return bandits() and instanceof(character, "IsoZombie") and character:getModData().brain ~= nil
    end,
    hit = function(npc, attacker, weapon, damage)
        if attacker then
            npc:setAttackedBy(attacker)
        end
        npc:Hit(weapon, attacker, damage or 1, false, 1, false)
        if isClient() and attacker and instanceof(attacker, "IsoPlayer") and attacker:isLocalPlayer()
                and type(BanditUtils.GetCharacterID) == "function" then
            sendClientCommand(attacker, "Sync", "Health", { id = BanditUtils.GetCharacterID(npc), h = npc:getHealth() })
        end
        return true
    end,
})

-- A hit Bandits lands on player: the guards' answer, or nil when it isn't this side's to settle.
local function judgeBandit(shooter, player, weapon)
    local side = player and SF._Combat.woundSide(player)
    if side == nil then
        return nil
    end
    return SF.judgeHit(SF._Combat.hitOf(shooter, player, weapon, nil, side, "bandits"))
end

-- Wraps BanditCompatibility[name](player, ...) to do nothing just after a hit on player was stopped.
local function muteAfterStop(name)
    return wrap(BanditCompatibility, name, function(original, player, ...)
        if SF.justStopped(player, MUTE_MS) then
            return
        end
        return original(player, ...)
    end)
end

local function installBandits()
    local Model = PlayerDamageModel
    if type(Model) ~= "table" then
        return
    end
    local done = {
        -- Bandits lands a whole blast as one hit: a soaked one lands, then gives back the share.
        wrap(Model, "BulletHit", function(original, shooter, item, player, ...)
            local stopped, share = judgeBandit(shooter, player, item)
            if stopped then
                return
            end
            if share and share > 0 then
                return SF.soak(player, share, original, shooter, item, player, ...)
            end
            return original(shooter, item, player, ...)
        end),
        wrap(Model, "MeleeHit", function(original, shooter, player, item, ...)
            if judgeBandit(shooter, player, item) then
                return
            end
            return original(shooter, player, item, ...)
        end),
        wrap(Model, "BareHandHit", function(original, shooter, player, ...)
            if judgeBandit(shooter, player, nil) then
                return
            end
            return original(shooter, player, ...)
        end),
        muteAfterStop("PlayerVoiceSound"),
        muteAfterStop("Splash"),
    }
    logPatched("bandits", { "PlayerDamageModel.BulletHit", "PlayerDamageModel.MeleeHit",
        "PlayerDamageModel.BareHandHit", "BanditCompatibility.PlayerVoiceSound", "BanditCompatibility.Splash" }, done)
end

-- Installed once the game (or server) has loaded every mod's Lua.
local installed = false
local function install()
    if installed then
        return
    end
    installed = true
    installALife()
    installBandits()
end
SF._Combat.installNpcMods = install
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(install)
end
if Events and Events.OnServerStarted then
    Events.OnServerStarted.Add(install)
end

return SF
