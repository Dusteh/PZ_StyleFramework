-- Combat: one place to stop or soften a hit on anyone, whichever mod lands it. A shield spell, a sword's guard or a
-- parry registers a guard once, and it sees the game's own hits and every supported NPC mod's.
--
--   local SF = require "StyleFramework/SF_Combat"
--
--   SF.addHitGuard("mymod_shield", function(hit)
--       -- hit.attacker   who struck or fired (nil when the mod that landed it doesn't say)
--       -- hit.target     who is hit: a player, a zombie, or an NPC
--       -- hit.weapon     the weapon (nil for bare hands)
--       -- hit.damage     what it would deal, when known
--       -- hit.ranged     a shot; hit.spread: a shot of several pellets (a shotgun blast)
--       -- hit.authority  true: settled here for good (the server, single player, or the client where a player's hit
--       --                on a zombie is decided). false: a multiplayer client's own view of an NPC's hit at its
--       --                local player (some NPC mods hurt players on the client): roll and show, but ask the server
--       --                for anything that must last (a shield's strength, say)
--       -- hit.source     "hit" (the game's Hit), "wounds" (BodyDamage.DamageFromWeapon from Lua), or what an NPC
--       --                adapter reports ("bandits", "alife_fence")
--       -- hit.npc        the attacker's NPC kind (SF.npcKind), nil for a player or a zombie
--       return true      -- stop the hit: it deals nothing
--       -- or a number 0-1: the share soaked (a blast's pellets each stopped with that chance, a wound given back
--       -- that share of its damage); nil or false: no say
--   end)
--   SF.removeHitGuard("mymod_shield")
--
-- Guards run in the order they were added; the first to stop a hit ends it, otherwise the largest share is soaked.
-- The same attacker on the same target within REPEAT_MS is one hit (a blast's pellets, a hit two paths report):
-- the guards run once, and the repeats get the same answer. Each guard runs under pcall; a failing one is reported
-- once and has no say.
--
-- NPC kinds: each NPC mod's characters, so guards and effects can tell NPCs from players and zombies, and so an
-- effect can hurt an NPC the way its mod expects (SF_NpcMods.lua registers the ones Style Framework knows):
--
--   SF.registerNpcKind("mymod", {
--       is = function(character) return character:getModData().MyModNpc ~= nil end,
--       hit = function(npc, attacker, weapon, damage) return true end, -- optional: deal a hit its mod's way;
--                       -- return true when done, else the game's Hit is used
--       serverHits = true, -- optional: in multiplayer, players' hits on these NPCs are decided on the server
--       -- and present, id, bodies, fighting, react, for SF_Npcs.lua (NPC ids, scans, weapons, reactions)
--   })
--   SF.npcKind(character)     the kind's id, or nil (a player, a zombie, anything else)
--   SF.isNpc(character)       whether any kind claims it
--   SF.isAnimal(character)     a B42 animal (IsoAnimal, which extends IsoPlayer in Java)
--   SF.isCompanionAnimal(animal, player)  whether animal is a friendly companion owned by player (e.g. CompanionDogs)
--   SF.mayHitAnimal(attacker, animal)     whether attacker's ability may hit animal (respects AbilitiesHitCompanionAnimals)
--   SF.isRealPlayer(character) a player, not an animal or an NPC built on a player body
--   SF.hitNpc(npc, attacker, weapon, damage)  deals a weapon hit to an NPC (or a zombie) its own mod's way; an NPC
--                                            hit by a real player takes SF.npcDamageScale(attacker) of the damage
--   SF.npcDamageScale(attacker)  the NPC Damage from Players sandbox option (StyleFramework.NpcDamageFromPlayers,
--                                percent, default 100) as a multiplier when attacker is a real player, else 1
--
-- For NPC adapters (SF_NpcMods.lua, or another mod's for an NPC mod it supports):
--   SF.judgeHit(hit)                       runs the guards on a hit an adapter caught: stopped, share
--   SF.withAttacker(attacker, fn, ...)     runs fn(...) with attacker noted for the wound calls inside it that don't
--                                          say who struck (BodyDamage.DamageFromWeapon)
--   SF.soak(character, share, fn, ...)     runs fn(...), which hurts character, and gives back share of what it took
--   SF.justStopped(target, ms)             whether a hit on target was stopped within ms (to mute its pain cry)
--
-- Where hits are caught:
--   OnWeaponHitCharacter: the game's Hit, which the game's own attacks, Echoes of Humanity and Knoxbound Survivors
--     land through; a stopped hit sets the target's avoidDamage, which Hit reads right after the event. Never
--     Hook.WeaponHitCharacter: while any function is on that hook, the game cancels every weapon hit, whatever the
--     function returns.
--   BodyDamage.DamageFromWeapon, replaced for Lua callers (Project A-Life wounds players through it).
--   The NPC adapters, for mods that wound players their own way (Bandits).
-- Each side settles the hits that are its own (Combat.side). Untested in real multiplayer so far.
local SF = require "StyleFramework/SF_API"

local Combat = {}
Combat.REPEAT_MS = 150

local guards, guardOrder = {}, {}
local kinds, kindOrder = {}, {}
local reported = {}
local recent = setmetatable({}, { __mode = "k" })    -- target -> the last hit's answer
local stoppedAt = setmetatable({}, { __mode = "k" }) -- target -> when a hit on it was last stopped
local noted = nil                                    -- the attacker SF.withAttacker noted

local function pack(...)
    return { n = select("#", ...), ... }
end

local function report(what, id, err)
    local key = what .. "|" .. id
    if reported[key] then
        return
    end
    reported[key] = true
    print("[StyleFramework] " .. what .. " id=" .. id .. " error=" .. tostring(err))
end

local function checkId(fnName, id)
    if type(id) ~= "string" or not id:find("^[%w_%.:%-]+$") or #id > 64 then
        error("StyleFramework." .. fnName .. ": id must be letters, digits, _ . : - (at most 64)", 3)
    end
end

function SF.addHitGuard(id, fn)
    checkId("addHitGuard", id)
    if type(fn) ~= "function" then
        error("StyleFramework.addHitGuard(" .. id .. "): expected a function", 2)
    end
    if not guards[id] then
        guardOrder[#guardOrder + 1] = id
    end
    guards[id] = fn
end

function SF.removeHitGuard(id)
    if not guards[id] then
        return
    end
    guards[id] = nil
    for i, other in ipairs(guardOrder) do
        if other == id then
            table.remove(guardOrder, i)
            break
        end
    end
end

function SF.registerNpcKind(id, definition)
    checkId("registerNpcKind", id)
    if kinds[id] then
        error("StyleFramework.registerNpcKind: a kind '" .. id .. "' is already registered", 2)
    end
    if type(definition) ~= "table" or type(definition.is) ~= "function" then
        error("StyleFramework.registerNpcKind(" .. id .. "): expected { is = function(character) }", 2)
    end
    definition.kindId = id
    kinds[id] = definition
    kindOrder[#kindOrder + 1] = id
end

function SF.npcKind(character)
    if character == nil then
        return nil
    end
    for _, id in ipairs(kindOrder) do
        local ok, yes = pcall(kinds[id].is, character)
        if not ok then
            report("npc_kind_failed", id, yes)
        elseif yes then
            return id
        end
    end
    return nil
end

function SF.isNpc(character)
    return SF.npcKind(character) ~= nil
end

function SF.isAnimal(character)
    return character ~= nil and instanceof(character, "IsoAnimal")
end

-- Whether an IsoAnimal is a friendly companion of `player` (or any player when `player` is nil): checks CompanionDogs
-- (by global name at run time, never required) and its modData record, plus vanilla heldBy. A disloyal dog is not
-- protected; wild/feral/unowned animals always return false.
function SF.isCompanionAnimal(animal, player)
    if not SF.isAnimal(animal) then
        return false
    end
    if player and animal.heldBy ~= nil and animal.heldBy == player then
        return true
    end
    local cd = _G.CompanionDogs
    if type(cd) == "table" then
        if type(cd.isDisloyal) == "function" then
            local okD, disloyal = pcall(cd.isDisloyal, animal)
            if okD and disloyal then
                return false
            end
        end
        if player and type(cd.isOwnedBy) == "function" then
            local okO, owned = pcall(cd.isOwnedBy, animal, player)
            if okO and owned then
                return true
            end
        end
    end
    local okMd, md = pcall(function() return animal:getModData() end)
    local rec = okMd and type(md) == "table" and md.CompanionDogs
    if type(rec) == "table" and (rec.ownerKey ~= nil or rec.ownerName ~= nil) then
        if not player then
            return true
        end
        local okU, uname = pcall(function() return player.getUsername and player:getUsername() end)
        if okU and uname and rec.ownerName ~= nil then
            return rec.ownerName == uname
        end
        return rec.ownerKey ~= nil
    end
    return false
end

function SF.mayHitAnimal(attacker, animal)
    if not SF.isAnimal(animal) then
        return true
    end
    local page = SandboxVars and SandboxVars.StyleFramework
    if page and page.AbilitiesHitCompanionAnimals == true then
        return true
    end
    return not SF.isCompanionAnimal(animal, attacker)
end

function SF.isRealPlayer(character)
    return character ~= nil and instanceof(character, "IsoPlayer")
        and not SF.isAnimal(character) and not SF.isNpc(character)
end

SF.DEFAULT_NPC_DAMAGE_FROM_PLAYERS = 100

function SF.npcDamageScale(attacker)
    if not SF.isRealPlayer(attacker) then
        return 1
    end
    local page = SandboxVars and SandboxVars.StyleFramework
    local percent = tonumber(page and page.NpcDamageFromPlayers) or SF.DEFAULT_NPC_DAMAGE_FROM_PLAYERS
    return math.max(0, percent) / 100
end

function SF.hitNpc(npc, attacker, weapon, damage)
    if not npc or not weapon or npc:isDead() then
        return false
    end
    local id = SF.npcKind(npc)
    if id then
        damage = (damage or 1) * SF.npcDamageScale(attacker)
    end
    local kind = id and kinds[id]
    if kind and kind.hit then
        local ok, done = pcall(kind.hit, npc, attacker, weapon, damage)
        if not ok then
            report("npc_hit_failed", id, done)
        elseif done then
            return true
        end
    end
    if attacker then
        npc:setAttackedBy(attacker)
    end
    npc:Hit(weapon, attacker, damage or 1, false, 1, false)
    return true
end

local function now()
    return getTimestampMs()
end

function SF.judgeHit(hit)
    if #guardOrder == 0 or type(hit) ~= "table" or not hit.target then
        return false, 0
    end
    local t = now()
    local last = recent[hit.target]
    if last and last.attacker == hit.attacker and t - last.at <= Combat.REPEAT_MS then
        return last.stopped, last.share
    end
    hit.npc = SF.npcKind(hit.attacker)
    local stopped, share = false, 0
    for _, id in ipairs(guardOrder) do
        local ok, result = pcall(guards[id], hit)
        if not ok then
            report("hit_guard_failed", id, result)
        elseif result == true then
            stopped = true
            break
        elseif type(result) == "number" and result == result and result > share then
            share = math.min(1, result)
        end
    end
    if share >= 1 then
        stopped = true
    end
    if stopped then
        share = 1
        stoppedAt[hit.target] = t
    end
    recent[hit.target] = { attacker = hit.attacker, at = t, stopped = stopped, share = share }
    return stopped, share
end

function SF.withAttacker(attacker, fn, ...)
    local previous = noted
    noted = attacker
    local result = pack(pcall(fn, ...))
    noted = previous
    if not result[1] then
        error(result[2], 0)
    end
    return unpack(result, 2, result.n)
end

function SF.soak(character, share, fn, ...)
    local parts = character:getBodyDamage():getBodyParts()
    local before = {}
    for i = 0, parts:size() - 1 do
        before[i] = parts:get(i):getHealth()
    end
    local result = pack(fn(...))
    for i = 0, parts:size() - 1 do
        local lost = before[i] - parts:get(i):getHealth()
        if lost > 0 then
            parts:get(i):AddHealth(lost * share)
        end
    end
    return unpack(result, 1, result.n)
end

function SF.justStopped(target, ms)
    local at = target and stoppedAt[target]
    return at ~= nil and now() - at <= (ms or 250)
end

local function singlePlayer()
    return not isClient() and not isServer()
end

local function localPlayer(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

-- Combat.side(attacker, target): whether this side settles a hit the game's Hit reports: true with authority, false
-- for a client's own view of an NPC's (or zombie's) hit at its local player, nil when it's not this side's.
--   A player hit: on the server (or single player); on a client only when an NPC or a zombie hits its own player.
--   A zombie or NPC hit: on the attacking player's client, as the game decides players' hits on zombies, or on the
--   server for an NPC kind whose hits the server decides (serverHits), and for hits no player struck.
function Combat.side(attacker, target)
    if singlePlayer() then
        return true
    end
    if SF.isRealPlayer(target) then
        if isServer() then
            return true
        end
        if target:isLocalPlayer() and not SF.isRealPlayer(attacker) then
            return false
        end
        return nil
    end
    local kind = kinds[SF.npcKind(target) or ""]
    local serverHits = kind ~= nil and kind.serverHits == true
    if isServer() then
        return (serverHits or not SF.isRealPlayer(attacker)) and true or nil
    end
    if not serverHits and localPlayer(attacker) then
        return true
    end
    return nil
end

local function isRanged(weapon)
    return weapon ~= nil and instanceof(weapon, "HandWeapon") and weapon:isRanged()
end

local function hitOf(attacker, target, weapon, damage, authority, source)
    local ranged = isRanged(weapon)
    return { attacker = attacker, target = target, weapon = weapon, damage = damage, ranged = ranged,
        spread = ranged and weapon:getProjectileCount() > 1, authority = authority, source = source }
end
Combat.hitOf = hitOf

-- OnWeaponHitCharacter: a stopped hit, and each pellet of a soaked blast with the soaked share's chance, sets the
-- target's avoidDamage (one-shot: Hit clears it).
function Combat.onWeaponHit(attacker, target, weapon, damage)
    if #guardOrder == 0 or not target or not weapon then
        return
    end
    local side = Combat.side(attacker, target)
    if side == nil then
        return
    end
    local stopped, share = SF.judgeHit(hitOf(attacker, target, weapon, damage, side, "hit"))
    if stopped or share > 0 and ZombRandFloat(0, 1) < share then
        target:setAvoidDamage(true)
    end
end

-- Who settles a wound on character from DamageFromWeapon: the server (or single player), or a client for its own
-- player.
local function woundSide(character)
    if not isClient() then
        return true
    end
    if localPlayer(character) then
        return false
    end
    return nil
end
Combat.woundSide = woundSide

local function damageFromWeapon(original)
    return function(body, weapon, part, ...)
        if #guardOrder == 0 then
            return original(body, weapon, part, ...)
        end
        local target = body:getParentChar()
        local side = target and woundSide(target)
        if side == nil then
            return original(body, weapon, part, ...)
        end
        local stopped, share = SF.judgeHit(hitOf(noted, target, weapon, nil, side, "wounds"))
        if stopped then
            return
        end
        if share > 0 then
            return SF.soak(target, share, original, body, weapon, part, ...)
        end
        return original(body, weapon, part, ...)
    end
end

-- BodyDamage's methods table for Lua callers, or nil.
local function bodyDamageMethods()
    local all = __classmetatables
    local entry = type(all) == "table" and BodyDamage ~= nil and BodyDamage.class ~= nil and all[BodyDamage.class]
    local methods = type(entry) == "table" and entry.__index or nil
    return type(methods) == "table" and methods or nil
end

-- Replaces DamageFromWeapon once; a Lua reload wraps the same original again (kept on the methods table).
function Combat.installWounds()
    local methods = bodyDamageMethods()
    local original = methods and (methods.__sfDamageFromWeapon or methods.DamageFromWeapon)
    if type(original) ~= "function" then
        print("[StyleFramework] combat_wounds_not_patched reason=no_DamageFromWeapon")
        return false
    end
    methods.__sfDamageFromWeapon = original
    methods.DamageFromWeapon = damageFromWeapon(original)
    print("[StyleFramework] combat_wounds_patched")
    return true
end

if Events and Events.OnWeaponHitCharacter then
    Events.OnWeaponHitCharacter.Add(Combat.onWeaponHit)
end
local woundsInstalled = false
local function installOnce()
    if not woundsInstalled then
        woundsInstalled = Combat.installWounds()
    end
end
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(installOnce)
end
if Events and Events.OnServerStarted then
    Events.OnServerStarted.Add(installOnce)
end

Combat.kinds = kinds
Combat.kindOrder = kindOrder
SF._Combat = Combat
return SF
