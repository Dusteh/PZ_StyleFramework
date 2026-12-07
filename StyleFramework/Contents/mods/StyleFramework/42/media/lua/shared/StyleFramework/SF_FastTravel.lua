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
local worldRuns = {}   -- caster -> { id, def, from, to, name, startedMs, castMs, data }
local clientRuns = {}  -- caster -> { id, def, from, to, name, startedMs, castMs, data }
local cooldowns = {}   -- caster -> providerId -> untilMs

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

function SF.registerFastTravel(id, def)
    if type(id) ~= "string" or not id:find("^[%w_%.:%-]+$") or #id > 64 then
        error("StyleFramework.registerFastTravel: id must be letters, digits, _ . : - (at most 64)", 2)
    end
    if type(def) ~= "table" then
        error("StyleFramework.registerFastTravel(" .. id .. "): expected definition table", 2)
    end
    providers[id] = {
        id = id,
        name = def.name or id,
        colour = def.colour or { 0.55, 0.75, 1.0 },
        maxAnchors = def.maxAnchors ~= nil and def.maxAnchors or FT.DEFAULT_MAX_ANCHORS,
        castSeconds = def.castSeconds ~= nil and def.castSeconds or FT.DEFAULT_CAST_SECONDS,
        drainEndurance = def.drainEndurance ~= nil and def.drainEndurance or true,
        fatigue = def.fatigue ~= nil and def.fatigue or FT.DEFAULT_FATIGUE,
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

function SF.saveTravelAnchor(character, id, name, point, opts)
    local def = providers[id]
    if not def then return nil, "unknown_provider" end
    if not isAlive(character) then return nil, "dead" end
    if not def.allowInVehicle and isInVehicle(character) then return nil, "in_vehicle" end

    local store = anchorStore(character, id, true)
    local exempt = type(opts) == "table" and opts.exemptFromLimit == true or false
    local tag = type(opts) == "table" and type(opts.tag) == "string" and opts.tag or nil
    if not exempt then
        local maxN = SF.getMaxTravelAnchors(character, id)
        local counted = 0
        for _, a in ipairs(store.list) do
            if not a.exemptFromLimit then counted = counted + 1 end
        end
        if counted >= maxN then
            return nil, "limit_reached"
        end
    end

    local x = point and tonumber(point.x) or character:getX()
    local y = point and tonumber(point.y) or character:getY()
    local z = point and tonumber(point.z) or character:getZ()
    if not x or not y or not z then return nil, "no_position" end

    local seq = store.nextSeq or (#store.list + 1)
    store.nextSeq = seq + 1
    local anchor = {
        id = "loc_" .. tostring(seq),
        name = sanitizeName(name, "Location " .. tostring(seq)),
        x = math.floor(x) + 0.5,
        y = math.floor(y) + 0.5,
        z = math.floor(z),
        savedAt = nowMs(),
        exemptFromLimit = exempt or nil,
        tag = tag,
    }
    store.list[#store.list + 1] = anchor
    log("fast_travel_anchor_saved", {
        provider = id, anchor = anchor.id, x = math.floor(anchor.x), y = math.floor(anchor.y), z = anchor.z,
        exempt = exempt and "true" or nil, tag = tag,
    })
    return {
        id = anchor.id, name = anchor.name, x = anchor.x, y = anchor.y, z = anchor.z,
        savedAt = anchor.savedAt, exemptFromLimit = anchor.exemptFromLimit, tag = anchor.tag,
    }, nil
end

function SF.removeTravelAnchorsNear(character, id, x, y, z, radius, tag)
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
    local byProv = cooldowns[character]
    local untilMs = byProv and byProv[id]
    if not untilMs then return 0 end
    local rem = (untilMs - nowMs()) / 1000
    return rem > 0 and rem or 0
end

local function applyTravelCost(caster, def)
    if not caster or not caster.getStats then return end
    local stats = caster:getStats()
    if not stats or not CharacterStat then return end

    if resolveBool(def.drainEndurance, true, caster) then
        if stats.set and CharacterStat.ENDURANCE then
            stats:set(CharacterStat.ENDURANCE, 0)
        elseif stats.remove and stats.get and CharacterStat.ENDURANCE then
            local cur = stats:get(CharacterStat.ENDURANCE) or 0
            if cur > 0 then stats:remove(CharacterStat.ENDURANCE, cur) end
        end
    end

    local targetFatigue = math.max(0, math.min(1, resolveNumber(def.fatigue, FT.DEFAULT_FATIGUE, caster)))
    if targetFatigue > 0 and CharacterStat.FATIGUE and stats.get and stats.set then
        local cur = stats:get(CharacterStat.FATIGUE) or 0
        if cur < targetFatigue then
            stats:set(CharacterStat.FATIGUE, targetFatigue)
        end
    end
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
    return (worldRuns[character] ~= nil) or (clientRuns[character] ~= nil)
end

function SF.getFastTravelState(character)
    local run = clientRuns[character] or worldRuns[character]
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

-- Multiplayer effects (client -> server -> clients) --------------------------------------------------------------

SF.registerEffect(FT.START_EFFECT, {
    range = 5,
    waitForServer = true,
    server = function(caster, _, point, data)
        local def = providers[data.provider]
        if not def or not isAlive(caster) then return false end
        if not def.allowInVehicle and isInVehicle(caster) then return false end
        if worldRuns[caster] then return false end
        if def.known then
            local ok, known = safeCall(def.known, "known", caster)
            if not ok or not known then return false end
        end
        if SF.getFastTravelCooldown(caster, def.id) > 0 then return false end
        local toX, toY, toZ = tonumber(data.toX), tonumber(data.toY), tonumber(data.toZ)
        if not toX or not toY or not toZ then return false end

        local castSec = math.max(0.1, resolveNumber(def.castSeconds, FT.DEFAULT_CAST_SECONDS, caster))
        data.castMs = math.floor(castSec * 1000)
        data.fromX, data.fromY, data.fromZ = point.x, point.y, point.z

        local from = { x = point.x, y = point.y, z = point.z }
        local to = { x = toX, y = toY, z = toZ }
        worldRuns[caster] = {
            id = def.id, def = def, from = from, to = to, name = tostring(data.name or ""),
            startedMs = nowMs(), castMs = data.castMs, data = data,
        }
        safeCall(def.onStart, "onStart", caster, from, to, data)
        log("fast_travel_started", {
            provider = def.id, castMs = data.castMs, toX = math.floor(toX), toY = math.floor(toY),
        })
    end,
    show = function(caster, _, point, data)
        if not caster then return end
        local def = providers[data.provider]
        if not def then return end
        local from = {
            x = tonumber(data.fromX) or point.x,
            y = tonumber(data.fromY) or point.y,
            z = tonumber(data.fromZ) or point.z,
        }
        local to = {
            x = tonumber(data.toX) or from.x, y = tonumber(data.toY) or from.y, z = tonumber(data.toZ) or from.z,
        }
        local castMs = tonumber(data.castMs) or math.floor(FT.DEFAULT_CAST_SECONDS * 1000)
        clientRuns[caster] = {
            id = def.id, def = def, from = from, to = to, name = tostring(data.name or ""),
            startedMs = nowMs(), castMs = castMs, data = data,
        }
        safeCall(def.showStart, "showStart", caster, from, to, data)
    end,
})

SF.registerEffect(FT.CANCEL_EFFECT, {
    range = 10,
    waitForServer = true,
    server = function(caster, _, _, data)
        local run = worldRuns[caster]
        if not run then return false end
        worldRuns[caster] = nil
        data.provider = run.id
        safeCall(run.def.onCancel, "onCancel", caster, tostring(data.why or "cancelled"), data)
        log("fast_travel_cancelled", { provider = run.id, why = tostring(data.why or "cancelled") })
    end,
    show = function(caster, _, _, data)
        if not caster then return end
        local run = clientRuns[caster]
        clientRuns[caster] = nil
        local def = (run and run.def) or providers[data.provider]
        if def then
            safeCall(def.showCancel, "showCancel", caster, tostring(data.why or "cancelled"), data)
        end
    end,
})

SF.registerEffect(FT.COMPLETE_EFFECT, {
    range = 10,
    server = function()
        -- Always initiated from the world/server side in FT.tick; never accepted directly from clients.
        return false
    end,
    show = function(caster, _, _, data)
        if not caster then return end
        clientRuns[caster] = nil
        local def = providers[data.provider]
        if not def then return end
        local from = { x = tonumber(data.fromX) or 0, y = tonumber(data.fromY) or 0, z = tonumber(data.fromZ) or 0 }
        local to = { x = tonumber(data.toX) or 0, y = tonumber(data.toY) or 0, z = tonumber(data.toZ) or 0 }
        safeCall(def.showComplete, "showComplete", caster, from, to, data)
    end,
})

-- Public triggers ------------------------------------------------------------------------------------------------

function SF.startFastTravel(character, id, anchorOrId)
    local def = providers[id]
    if not def then return false, "unknown_provider" end
    if not isAlive(character) then return false, "dead" end
    if not def.allowInVehicle and isInVehicle(character) then return false, "in_vehicle" end
    if SF.isFastTraveling(character) then return false, "already_traveling" end
    if def.known then
        local ok, known = safeCall(def.known, "known", character)
        if not ok or not known then return false, "not_known" end
    end
    if SF.getFastTravelCooldown(character, id) > 0 then
        return false, "cooldown"
    end

    local anchor = type(anchorOrId) == "table" and anchorOrId or SF.getTravelAnchor(character, id, anchorOrId)
    if not anchor or not tonumber(anchor.x) or not tonumber(anchor.y) then
        return false, "no_anchor"
    end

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

-- World & client tick --------------------------------------------------------------------------------------------

local function finishWorldRun(caster, run, now)
    worldRuns[caster] = nil
    local from = run.from
    local to = run.to

    executeTeleport(caster, to)
    applyTravelCost(caster, run.def)

    local cdSec = resolveNumber(run.def.cooldown, 0, caster)
    if cdSec > 0 then
        cooldowns[caster] = cooldowns[caster] or {}
        cooldowns[caster][run.id] = now + math.floor(cdSec * 1000)
    end

    safeCall(run.def.onComplete, "onComplete", caster, from, to, run.data)
    log("fast_travel_completed", {
        provider = run.id, toX = math.floor(to.x), toY = math.floor(to.y), toZ = math.floor(to.z),
    })

    local payload = {
        provider = run.id,
        fromX = from.x, fromY = from.y, fromZ = from.z,
        toX = to.x, toY = to.y, toZ = to.z,
        name = run.name,
    }
    -- Broadcast completion to clients via SF_Effects' relay (works in both SP and MP).
    if SF._Effects and SF._Effects.broadcast then
        SF._Effects.broadcast(caster, FT.COMPLETE_EFFECT, nil, to, payload)
    else
        clientRuns[caster] = nil
        safeCall(run.def.showComplete, "showComplete", caster, from, to, payload)
    end
end

function FT.tick(overrideNow)
    local now = overrideNow or nowMs()

    -- World/server side: check completion or fatal interruptions.
    for caster, run in pairs(worldRuns) do
        if not isAlive(caster) or (not run.def.allowInVehicle and isInVehicle(caster)) then
            worldRuns[caster] = nil
            local why = not isAlive(caster) and "dead" or "in_vehicle"
            safeCall(run.def.onCancel, "onCancel", caster, why, run.data)
            if clientRuns[caster] then
                clientRuns[caster] = nil
                safeCall(run.def.showCancel, "showCancel", caster, why, run.data)
            end
        elseif (now - run.startedMs) >= run.castMs then
            finishWorldRun(caster, run, now)
        end
    end

    -- Local client side: cancel if the caster walks or moves off the casting spot.
    for caster, run in pairs(clientRuns) do
        if caster and caster.isLocalPlayer and caster:isLocalPlayer() and run.def.still then
            local dx = (caster:getX() or 0) - run.from.x
            local dy = (caster:getY() or 0) - run.from.y
            local movedDist = math.sqrt(dx * dx + dy * dy)
            local moving = caster.isPlayerMoving and caster:isPlayerMoving() == true
            if moving or movedDist > FT.CANCEL_DIST_TILES then
                SF.cancelFastTravel(caster, "walked")
            end
        end
    end
end

function FT.reset()
    worldRuns = {}
    clientRuns = {}
    cooldowns = {}
end

if Events and Events.OnTick then
    Events.OnTick.Add(function() FT.tick() end)
end

return SF
