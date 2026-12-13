-- Progression at work: what awards a track's points, and what its equipped enhancements are worth. The registries,
-- points and slots are SF_Enhancements.lua's.
--
--   local SF = require "StyleFramework/SF_Progression"
--
--   SF.getAbilityStat(character, abilityId, "pierce") -- the sum of a stat over the enhancements equipped in the
--                       -- ability's tracks that touch it; 0 with none. Read it in the ability's server function (or
--                       -- its aim): the equipped enhancements are known there and on the caster's client. What the
--                       -- other clients must draw goes in the effect's data
--   SF.getTrackStat(character, trackId, "guard")      -- the same over one track, for what isn't an ability
--   SF.awardAbilityProgression(character, abilityId)  -- one use's points, for a use the framework doesn't see itself
--   SF.awardProgression(character, trackId, amount)   -- points scaled by the Progression Rate sandbox option
--
-- Points are awarded where the world is kept, and saved there with the character: in single player here, in
-- multiplayer on the server, which tells the player's own client (the relay's "progress" message). Points are for doing
-- something: an ability's come once its effect has run and found something to work on (SF_Abilities.lua), so a refused
-- use and one at nothing give none, and a swing's once it strikes a body. In multiplayer the server counts a swing from
-- its own OnWeaponHitCharacter (the game applies every hit there too), by what the player holds there, at most one hit
-- each HIT_GAP_MS; a client never asks for one, so no client can claim hits it didn't make. Prepared for multiplayer
-- but untested.
local SF = require "StyleFramework/SF_Enhancements"
require "StyleFramework/SF_Mastery"

local Progression = {}
SF._Progression = Progression

Progression.HIT_GAP_MS = 250
Progression.LEAST_SHARE = 0.1 -- cost and cooldown never go below this share of their own

local lastHit = {} -- online id -> ms, on the server

local function number(value)
    if type(value) == "function" then
        local ok, result = pcall(value)
        value = ok and result or 0
    end
    return tonumber(value) or 0
end

-- How fast tracks grow: the Progression Rate sandbox option (1 by default, 0 stops them).
function SF.progressionRate()
    local vars = SandboxVars and SandboxVars.StyleFramework
    local rate = vars and tonumber(vars.ProgressionRate)
    return rate and math.max(0, rate) or 1
end

local function touches(enhancement, abilityId)
    if not enhancement.abilities or not abilityId then
        return true
    end
    for _, id in ipairs(enhancement.abilities) do
        if id == abilityId then
            return true
        end
    end
    return false
end

local function sum(character, trackId, stat, abilityId)
    local total = 0
    for _, id in ipairs(SF.getEquippedEnhancements(character, trackId)) do
        local enhancement = SF.getEnhancement(id)
        local value = enhancement and enhancement.stats and enhancement.stats[stat]
        if value ~= nil and touches(enhancement, abilityId) then
            total = total + number(value)
        end
    end
    return total
end

function SF.getTrackStat(character, trackId, stat)
    return sum(character, trackId, stat, nil)
end

function SF.getAbilityStat(character, abilityId, stat)
    local total = 0
    for _, trackId in ipairs(SF.findTracksForAbility(abilityId)) do
        total = total + sum(character, trackId, stat, abilityId)
    end
    return total
end

-- What an ability's cost or cooldown is multiplied by, from the percent its enhancements give.
function Progression.share(character, abilityId, stat)
    return math.max(Progression.LEAST_SHARE, 1 + SF.getAbilityStat(character, abilityId, stat) / 100)
end

-- Whether a track concerns a character: they have points in it, or know one of its abilities.
function SF.hasProgressionTrack(character, trackId)
    local track, progress = SF.getProgressionTrack(trackId), SF.getProgression(character, trackId)
    if not track then
        return false
    end
    if progress.points > 0 then
        return true
    end
    for abilityId in pairs(track.abilityPoints) do
        if SF.knowsAbility and SF.knowsAbility(character, abilityId) then
            return true
        end
    end
    return false
end

-- What the server tells a player's own client of one track: its points and what's in its slots.
local function send(character, trackId, quiet)
    if not SF.getProgressionTrack(trackId) then
        return
    end
    local equipped = {}
    for _, id in ipairs(SF.getEquippedEnhancements(character, trackId)) do
        equipped[#equipped + 1] = { slot = SF.getEnhancementSlot(character, trackId, id), id = id }
    end
    sendServerCommand(character, "StyleFramework", "progress", { player = character:getOnlineID(),
        track = trackId, quiet = quiet == true, points = SF.getProgression(character, trackId).points,
        equipped = equipped })
end
Progression.send = send

-- Every track a joining player has points in. Their client may have nothing saved of its own.
function Progression.sendAll(character)
    for _, trackId in ipairs(SF.getProgressionTracks()) do
        if SF.getProgression(character, trackId).points > 0 then
            send(character, trackId, true)
        end
    end
end

-- The server's word on one track, on the client of the player it's about.
function Progression.receive(character, args)
    if type(args) ~= "table" or not SF.getProgressionTrack(args.track) then
        return false
    end
    local told = {}
    for _, entry in ipairs(type(args.equipped) == "table" and args.equipped or {}) do
        told[entry.slot] = entry.id
    end
    for slot = 1, #SF.getProgressionTrack(args.track).thresholds do
        SF.applyEnhancement(character, args.track, slot, told[slot])
    end
    return SF.setProgressionPoints(character, args.track, args.points, args.quiet == true)
end

function SF.awardProgression(character, trackId, amount)
    local track = SF.getProgressionTrack(trackId)
    if not track or not character or isClient() or (SF.isNpc and SF.isNpc(character)) then
        return false
    end
    local points = (amount or track.pointsPerUse) * SF.progressionRate()
    if points <= 0 then
        return false
    end
    SF.addProgressionPoints(character, trackId, points)
    if isServer() then
        send(character, trackId, false)
    end
    return true
end

-- One use of an ability, to every track that has it and every mastery it trains (SF_Mastery.lua). The framework calls
-- it once an ability's effect has run (SF_Abilities.lua), unless it returned SF.NO_TARGET; a mod calls it, where the
-- world is kept, for one whose work is done some other way (SF.awardOnce, for one that lands later).
function SF.awardAbilityProgression(caster, abilityId)
    for _, trackId in ipairs(SF.findTracksForAbility(abilityId)) do
        SF.awardProgression(caster, trackId, SF.getProgressionTrack(trackId).abilityPoints[abilityId])
    end
    SF.awardAbilityMastery(caster, abilityId)
end

-- A swing that struck a body (SF_Attacks.lua): awarded here. A multiplayer client leaves it to the server, which
-- sees the same hit (SF_RelayServer.lua's OnWeaponHitCharacter calls Progression.serverHit).
function Progression.hit(character, weapon)
    if isClient() then
        return
    end
    local tracks = SF.findTracksForItem(weapon)
    if #tracks == 0 then
        return
    end
    for _, trackId in ipairs(tracks) do
        SF.awardProgression(character, trackId)
    end
end

-- A hit the server saw itself (SF_RelayServer.lua): judged by what the player holds here.
function Progression.serverHit(player)
    local id, now = player:getOnlineID(), getTimestampMs()
    local weapon = player:getPrimaryHandItem()
    if player:isDead() or not weapon or (lastHit[id] and now - lastHit[id] < Progression.HIT_GAP_MS) then
        return false
    end
    lastHit[id] = now
    Progression.hit(player, weapon)
    return true
end

return SF
