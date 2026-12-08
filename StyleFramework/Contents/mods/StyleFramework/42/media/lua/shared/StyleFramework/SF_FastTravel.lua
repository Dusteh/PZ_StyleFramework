-- Fast Travel: reusable anchor storage (per-player modData, multi-slot CRUD with configurable limit) and
-- channeled teleportation with multiplayer relay (client -> server -> clients via SF_Effects.lua).
--
--   local SF = require "StyleFramework/SF_FastTravel"
--
--   SF.registerFastTravel("mymod_recall", {
--       name = "UI_MyMod_Recall",
--       colour = { 0.55, 0.75, 1.0 },
--       maxAnchors = 3,                     -- or function(character) -> number (default 3)
--       castSeconds = 3.0,                  -- or function(character) -> seconds (default 3.0)
--       drainEndurance = true,              -- or function(character) -> boolean (default true: drains to 0)
--       fatigue = 0.75,                     -- or function(character) -> number (default 0.75: Tired)
--       cooldown = 30,                      -- or function(character) -> seconds (default 0)
--       still = true,                       -- walking or moving off the spot cancels the cast (default true)
--       allowInVehicle = false,             -- default false
--       known = function(character) return true end, -- optional
--       onStart = function(caster, from, to, data) end,    -- world/server side
--       onComplete = function(caster, from, to, data) end, -- world/server side
--       onCancel = function(caster, why, data) end,        -- world/server side
--       showStart = function(caster, from, to, data) end,    -- every client
--       showComplete = function(caster, from, to, data) end, -- every client
--       showCancel = function(caster, why, data) end,        -- every client
--   })
--
-- Anchor CRUD (per character, stored in character:getModData().SFFastTravel[providerId]):
--   SF.getTravelAnchors(character, id)
--   SF.getTravelAnchor(character, id, anchorId)
--   SF.getMaxTravelAnchors(character, id)
--   SF.saveTravelAnchor(character, id, name, point)
--   SF.updateTravelAnchor(character, id, anchorId, fields)
--   SF.removeTravelAnchor(character, id, anchorId)
--
-- Travel lifecycle:
--   SF.startFastTravel(character, id, anchorOrId)
--   SF.cancelFastTravel(character, why)
--   SF.isFastTraveling(character)
--   SF.getFastTravelState(character)
--
-- Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Effects"
local Net = require "StyleFramework/SF_FastTravelNet"

local FT = {}
SF._FastTravel = FT

FT.START_EFFECT = "sf:ft_start"
FT.CANCEL_EFFECT = "sf:ft_cancel"
FT.COMPLETE_EFFECT = "sf:ft_complete"
FT.DEFAULT_MAX_ANCHORS = 3
FT.DEFAULT_CAST_SECONDS = 3.0
FT.DEFAULT_FATIGUE = 0.75
FT.CANCEL_DIST_TILES = 0.45

local providers = {}   -- id -> def
-- Shared with SF_FastTravelNet.lua (FT.reset replaces the tables):
--   worldRuns, clientRuns: caster -> { id, def, from, to, name, startedMs, castMs, data }
--   cooldowns: caster -> providerId -> untilMs
local state = { worldRuns = {}, clientRuns = {}, cooldowns = {} }

local function nowMs()
    if getTimestampMs then
        return getTimestampMs()
    end
    return math.floor((os.clock() or 0) * 1000)
end

local function log(event, fields)
    if SF._Abilities and SF._Abilities.log then
        SF._Abilities.log(event, fields)
    elseif SF.log then
        SF.log(event, fields)
    end
end

local function resolveNumber(v, default, character)
    if type(v) == "function" then
        local ok, r = pcall(v, character)
        return (ok and tonumber(r)) or default
    end
    return tonumber(v) or default
end

local function resolveBool(v, default, character)
    if v == nil then return default end
    if type(v) == "function" then
        local ok, r = pcall(v, character)
        return ok and (r == true) or default
    end
    return v == true
end

local function isAlive(character)
    return character ~= nil and (not character.isDead or not character:isDead())
end

local function isInVehicle(character)
    return character ~= nil and character.getVehicle ~= nil and character:getVehicle() ~= nil
end

local function safeCall(fn, label, ...)
    if type(fn) ~= "function" then return true, nil end
    local ok, res = pcall(fn, ...)
    if not ok then
        log("fast_travel_hook_failed", { hook = label, error = tostring(res) })
        return false, res
    end
    return true, res
end

local function anchorStore(character, id, create)
    if not character or not character.getModData then return nil end
    local md = character:getModData()
    if not md.SFFastTravel then
        if not create then return nil end
        md.SFFastTravel = {}
    end
    if not md.SFFastTravel[id] then
        if not create then return nil end
        md.SFFastTravel[id] = { nextSeq = 1, list = {} }
    end
    return md.SFFastTravel[id]
end

local function sanitizeName(name, fallback)
    local s = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" then s = fallback or "Location" end
    if #s > 40 then s = s:sub(1, 40) end
    return s
end

-- Registration ---------------------------------------------------------------------------------------------------

-- v unless it is nil or false (as `v ~= nil and v or default`), else default. Only for the number fields, where
-- false means "use the default"; boolean fields test `== nil` so false is kept.
local function orDefault(v, default)
    return v ~= nil and v or default
end

-- Raises registerFastTravel's errors at registerFastTravel's caller (level 3: this, registerFastTravel, caller).
local function checkRegistration(id, def)
    if type(id) ~= "string" or not id:find("^[%w_%.:%-]+$") or #id > 64 then
        error("StyleFramework.registerFastTravel: id must be letters, digits, _ . : - (at most 64)", 3)
    end
    if type(def) ~= "table" then
        error("StyleFramework.registerFastTravel(" .. id .. "): expected definition table", 3)
    end
end

function SF.registerFastTravel(id, def)
    checkRegistration(id, def)
    providers[id] = {
        id = id,
        name = def.name or id,
        colour = def.colour or { 0.55, 0.75, 1.0 },
        maxAnchors = orDefault(def.maxAnchors, FT.DEFAULT_MAX_ANCHORS),
        castSeconds = orDefault(def.castSeconds, FT.DEFAULT_CAST_SECONDS),
        drainEndurance = def.drainEndurance == nil or def.drainEndurance, -- nil -> true; false is kept
        fatigue = orDefault(def.fatigue, FT.DEFAULT_FATIGUE),
        cooldown = def.cooldown or 0,
        still = def.still ~= false,
        allowInVehicle = def.allowInVehicle == true,
        known = def.known,
        onStart = def.onStart,
        onComplete = def.onComplete,
        onCancel = def.onCancel,
        showStart = def.showStart,
        showComplete = def.showComplete,
        showCancel = def.showCancel,
    }
    return providers[id]
end

function SF.getFastTravel(id)
    return providers[id]
end

function SF.getFastTravelProviders()
    return providers
end

-- Anchor CRUD ----------------------------------------------------------------------------------------------------

function SF.getMaxTravelAnchors(character, id)
    local def = providers[id]
    local maxN = def and resolveNumber(def.maxAnchors, FT.DEFAULT_MAX_ANCHORS, character) or FT.DEFAULT_MAX_ANCHORS
    return math.max(1, math.floor(maxN))
end

function SF.getTravelAnchors(character, id)
    local store = anchorStore(character, id, false)
    if not store or not store.list then return {} end
    local out = {}
    for i, a in ipairs(store.list) do
        out[i] = {
            id = a.id, name = a.name, x = a.x, y = a.y, z = a.z,
            savedAt = a.savedAt, exemptFromLimit = a.exemptFromLimit == true or nil, tag = a.tag,
        }
    end
    return out
end

function SF.getTravelAnchor(character, id, anchorId)
    local store = anchorStore(character, id, false)
    if not store or not store.list then return nil end
    for _, a in ipairs(store.list) do
        if a.id == anchorId then
            return {
                id = a.id, name = a.name, x = a.x, y = a.y, z = a.z,
                savedAt = a.savedAt, exemptFromLimit = a.exemptFromLimit == true or nil, tag = a.tag,
            }
        end
    end
    return nil
end

-- Why character can't save an anchor for def (checked in this order), or nil.
local function saveRefusal(character, def)
    if not def then return "unknown_provider" end
    if not isAlive(character) then return "dead" end
    if not def.allowInVehicle and isInVehicle(character) then return "in_vehicle" end
    return nil
end

-- saveTravelAnchor's opts: exempt (only when exemptFromLimit is true) and tag (only a string).
local function anchorOptions(opts)
    if type(opts) ~= "table" then return false, nil end
    return opts.exemptFromLimit == true, type(opts.tag) == "string" and opts.tag or nil
end

-- Whether list's counted (not exempt) anchors already reach character's limit for provider id.
local function limitReached(character, id, list)
    local maxN = SF.getMaxTravelAnchors(character, id)
    local counted = 0
    for _, a in ipairs(list) do
        if not a.exemptFromLimit then counted = counted + 1 end
    end
    return counted >= maxN
end

-- The point's numeric x, y, z, each falling back to the character's own.
local function anchorPosition(character, point)
    local x = point and tonumber(point.x) or character:getX()
    local y = point and tonumber(point.y) or character:getY()
    local z = point and tonumber(point.z) or character:getZ()
    return x, y, z
end

-- Appends a new anchor at pos { x, y, z, exempt, tag } to store (taking the next sequence number), returning it.
local function addAnchor(store, name, pos)
    local seq = store.nextSeq or (#store.list + 1)
    store.nextSeq = seq + 1
    local anchor = {
        id = "loc_" .. tostring(seq),
        name = sanitizeName(name, "Location " .. tostring(seq)),
        x = math.floor(pos.x) + 0.5,
        y = math.floor(pos.y) + 0.5,
        z = math.floor(pos.z),
        savedAt = nowMs(),
        exemptFromLimit = pos.exempt or nil,
        tag = pos.tag,
    }
    store.list[#store.list + 1] = anchor
    return anchor
end

function SF.saveTravelAnchor(character, id, name, point, opts)
    local why = saveRefusal(character, providers[id])
    if why then return nil, why end

    local store = anchorStore(character, id, true)
    local exempt, tag = anchorOptions(opts)
    if not exempt and limitReached(character, id, store.list) then
        return nil, "limit_reached"
    end

    local x, y, z = anchorPosition(character, point)
    if not x or not y or not z then return nil, "no_position" end

    local anchor = addAnchor(store, name, { x = x, y = y, z = z, exempt = exempt, tag = tag })
    log("fast_travel_anchor_saved", {
        provider = id, anchor = anchor.id, x = math.floor(anchor.x), y = math.floor(anchor.y), z = anchor.z,
        exempt = exempt and "true" or nil, tag = tag,
    })
    return {
        id = anchor.id, name = anchor.name, x = anchor.x, y = anchor.y, z = anchor.z,
        savedAt = anchor.savedAt, exemptFromLimit = anchor.exemptFromLimit, tag = anchor.tag,
    }, nil
end

-- removeTravelAnchorsNear(character, id, x, y, z, radius, tag): radius and tag come through ... (positional).
function SF.removeTravelAnchorsNear(character, id, x, y, z, ...)
    local radius, tag = ...
    if not providers[id] then return 0 end
    local store = anchorStore(character, id, false)
    if not store or not store.list then return 0 end
    local r = tonumber(radius) or 3
    local r2 = r * r
    local removed = 0
    for i = #store.list, 1, -1 do
        local a = store.list[i]
        local tagOk = (tag == nil) or (a.tag == tag)
        local zOk = (z == nil) or (math.floor(a.z) == math.floor(z))
        if tagOk and zOk then
            local dx = (a.x or 0) - x
            local dy = (a.y or 0) - y
            if (dx * dx + dy * dy) <= r2 then
                table.remove(store.list, i)
                removed = removed + 1
                log("fast_travel_anchor_removed", { provider = id, anchor = a.id, reason = "near_removed" })
            end
        end
    end
    return removed
end

function SF.updateTravelAnchor(character, id, anchorId, fields)
    if not providers[id] then return nil, "unknown_provider" end
    if type(fields) ~= "table" then return nil, "invalid_fields" end
    local store = anchorStore(character, id, false)
    if not store or not store.list then return nil, "not_found" end
    for _, a in ipairs(store.list) do
        if a.id == anchorId then
            if fields.name ~= nil then
                a.name = sanitizeName(fields.name, a.name)
            end
            if tonumber(fields.x) then a.x = math.floor(tonumber(fields.x)) + 0.5 end
            if tonumber(fields.y) then a.y = math.floor(tonumber(fields.y)) + 0.5 end
            if tonumber(fields.z) then a.z = math.floor(tonumber(fields.z)) end
            log("fast_travel_anchor_updated", { provider = id, anchor = a.id })
            return { id = a.id, name = a.name, x = a.x, y = a.y, z = a.z, savedAt = a.savedAt }, nil
        end
    end
    return nil, "not_found"
end

function SF.removeTravelAnchor(character, id, anchorId)
    local store = anchorStore(character, id, false)
    if not store or not store.list then return false end
    for i, a in ipairs(store.list) do
        if a.id == anchorId then
            table.remove(store.list, i)
            log("fast_travel_anchor_removed", { provider = id, anchor = anchorId })
            return true
        end
    end
    return false
end

-- Cost, cooldown & teleport execution ----------------------------------------------------------------------------

function SF.getFastTravelCooldown(character, id)
    local byProv = state.cooldowns[character]
    local untilMs = byProv and byProv[id]
    if not untilMs then return 0 end
    local rem = (untilMs - nowMs()) / 1000
    return rem > 0 and rem or 0
end

-- Empties the endurance stat (set to 0, or remove what is left when stats has no set).
local function drainAllEndurance(stats)
    if stats.set and CharacterStat.ENDURANCE then
        stats:set(CharacterStat.ENDURANCE, 0)
    elseif stats.remove and stats.get and CharacterStat.ENDURANCE then
        local cur = stats:get(CharacterStat.ENDURANCE) or 0
        if cur > 0 then stats:remove(CharacterStat.ENDURANCE, cur) end
    end
end

-- Raises the caster's fatigue to def's (0..1), never lowering it.
local function raiseFatigue(stats, caster, def)
    local targetFatigue = math.max(0, math.min(1, resolveNumber(def.fatigue, FT.DEFAULT_FATIGUE, caster)))
    if targetFatigue > 0 and CharacterStat.FATIGUE and stats.get and stats.set then
        local cur = stats:get(CharacterStat.FATIGUE) or 0
        if cur < targetFatigue then
            stats:set(CharacterStat.FATIGUE, targetFatigue)
        end
    end
end

local function applyTravelCost(caster, def)
    if not caster or not caster.getStats then return end
    local stats = caster:getStats()
    if not stats or not CharacterStat then return end

    if resolveBool(def.drainEndurance, true, caster) then
        drainAllEndurance(stats)
    end
    raiseFatigue(stats, caster, def)
end

local function executeTeleport(caster, to)
    if not caster or not to then return false end
    if caster.teleportTo then
        caster:teleportTo(to.x, to.y, to.z)
    else
        if caster.setX then caster:setX(to.x) end
        if caster.setY then caster:setY(to.y) end
        if caster.setZ then caster:setZ(to.z) end
        if caster.setLx then caster:setLx(to.x) end
        if caster.setLy then caster:setLy(to.y) end
        if caster.setLz then caster:setLz(to.z) end
    end
    return true
end

-- State queries --------------------------------------------------------------------------------------------------

function SF.isFastTraveling(character)
    return (state.worldRuns[character] ~= nil) or (state.clientRuns[character] ~= nil)
end

function SF.getFastTravelState(character)
    local run = state.clientRuns[character] or state.worldRuns[character]
    if not run then return nil end
    local elapsed = math.max(0, nowMs() - run.startedMs)
    local progress = run.castMs > 0 and math.min(1, elapsed / run.castMs) or 1
    return {
        provider = run.id,
        from = run.from,
        to = run.to,
        name = run.name,
        startedMs = run.startedMs,
        castMs = run.castMs,
        progress = progress,
    }
end

-- Public triggers ------------------------------------------------------------------------------------------------

-- Whether character knows def (true when def has no known hook).
local function knows(def, character)
    if not def.known then return true end
    local ok, known = safeCall(def.known, "known", character)
    return ok and known
end

-- Why character can't start def's travel now (checked in this order), or nil.
local function startRefusal(character, def, id)
    if not def then return "unknown_provider" end
    if not isAlive(character) then return "dead" end
    if not def.allowInVehicle and isInVehicle(character) then return "in_vehicle" end
    if SF.isFastTraveling(character) then return "already_traveling" end
    if not knows(def, character) then return "not_known" end
    if SF.getFastTravelCooldown(character, id) > 0 then return "cooldown" end
    return nil
end

-- The anchor to travel to (a table, or a saved anchor's id) if it has a numeric x and y, or nil.
local function travelAnchor(character, id, anchorOrId)
    local anchor = type(anchorOrId) == "table" and anchorOrId or SF.getTravelAnchor(character, id, anchorOrId)
    if not anchor or not tonumber(anchor.x) or not tonumber(anchor.y) then return nil end
    return anchor
end

function SF.startFastTravel(character, id, anchorOrId)
    local why = startRefusal(character, providers[id], id)
    if why then return false, why end
    local anchor = travelAnchor(character, id, anchorOrId)
    if not anchor then return false, "no_anchor" end

    local ok = SF.runEffect(character, FT.START_EFFECT, nil, {
        provider = id,
        toX = anchor.x,
        toY = anchor.y,
        toZ = anchor.z or 0,
        name = tostring(anchor.name or ""),
    })
    return ok ~= false, ok == false and "effect_refused" or nil
end

function SF.cancelFastTravel(character, why)
    if not character or not SF.isFastTraveling(character) then return false end
    SF.runEffect(character, FT.CANCEL_EFFECT, nil, { why = tostring(why or "cancelled") })
    return true
end

-- Multiplayer effects (client -> server -> clients) and the world & client tick ----------------------------------

-- SF_FastTravelNet.lua: setup registers sf:ft_start, sf:ft_cancel and sf:ft_complete, defines FT.tick and FT.reset
-- and adds the OnTick handler.
Net.setup(SF, { FT = FT, state = state, providers = providers, nowMs = nowMs, log = log,
    resolveNumber = resolveNumber, isAlive = isAlive, isInVehicle = isInVehicle, safeCall = safeCall, knows = knows,
    executeTeleport = executeTeleport, applyTravelCost = applyTravelCost })

return SF
