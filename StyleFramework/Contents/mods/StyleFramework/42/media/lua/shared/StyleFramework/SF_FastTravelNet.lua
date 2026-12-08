-- Fast Travel's multiplayer effects and tick (moved from SF_FastTravel.lua): the sf:ft_start, sf:ft_cancel and
-- sf:ft_complete effects (client -> server -> clients via SF_Effects.lua), FT.tick (the world's runs: fatal
-- interruptions and arrival; the local caster's walk cancel), FT.reset and the OnTick handler. SF_FastTravel.lua
-- requires this file and calls setup(SF, deps) at its end, where the OnTick handler used to be added. Loaded on its
-- own it defines and registers nothing.
--   deps: { FT, state, providers, nowMs, log, resolveNumber, isAlive, isInVehicle, safeCall, knows,
--           executeTeleport, applyTravelCost } (SF_FastTravel.lua's own: state holds worldRuns, clientRuns and
--           cooldowns, the tables FT.reset replaces)
local Net = {}

-- Multiplayer effects (client -> server -> clients) --------------------------------------------------------------

-- Whether the server refuses to start def's travel for caster (before the destination is read).
local function startRefused(d, caster, def)
    if not def or not d.isAlive(caster) then return true end
    if not def.allowInVehicle and d.isInVehicle(caster) then return true end
    if d.state.worldRuns[caster] then return true end
    if not d.knows(def, caster) then return true end
    return d.SF.getFastTravelCooldown(caster, def.id) > 0
end

local function serverStart(d, caster, point, data)
    local def = d.providers[data.provider]
    if startRefused(d, caster, def) then return false end
    local toX, toY, toZ = tonumber(data.toX), tonumber(data.toY), tonumber(data.toZ)
    if not toX or not toY or not toZ then return false end

    local castSec = math.max(0.1, d.resolveNumber(def.castSeconds, d.FT.DEFAULT_CAST_SECONDS, caster))
    data.castMs = math.floor(castSec * 1000)
    data.fromX, data.fromY, data.fromZ = point.x, point.y, point.z

    local from = { x = point.x, y = point.y, z = point.z }
    local to = { x = toX, y = toY, z = toZ }
    d.state.worldRuns[caster] = {
        id = def.id, def = def, from = from, to = to, name = tostring(data.name or ""),
        startedMs = d.nowMs(), castMs = data.castMs, data = data,
    }
    d.safeCall(def.onStart, "onStart", caster, from, to, data)
    d.log("fast_travel_started", {
        provider = def.id, castMs = data.castMs, toX = math.floor(toX), toY = math.floor(toY),
    })
end

local function showStart(d, caster, point, data)
    if not caster then return end
    local def = d.providers[data.provider]
    if not def then return end
    local from = {
        x = tonumber(data.fromX) or point.x,
        y = tonumber(data.fromY) or point.y,
        z = tonumber(data.fromZ) or point.z,
    }
    local to = {
        x = tonumber(data.toX) or from.x, y = tonumber(data.toY) or from.y, z = tonumber(data.toZ) or from.z,
    }
    local castMs = tonumber(data.castMs) or math.floor(d.FT.DEFAULT_CAST_SECONDS * 1000)
    d.state.clientRuns[caster] = {
        id = def.id, def = def, from = from, to = to, name = tostring(data.name or ""),
        startedMs = d.nowMs(), castMs = castMs, data = data,
    }
    d.safeCall(def.showStart, "showStart", caster, from, to, data)
end

local function serverCancel(d, caster, data)
    local run = d.state.worldRuns[caster]
    if not run then return false end
    d.state.worldRuns[caster] = nil
    data.provider = run.id
    d.safeCall(run.def.onCancel, "onCancel", caster, tostring(data.why or "cancelled"), data)
    d.log("fast_travel_cancelled", { provider = run.id, why = tostring(data.why or "cancelled") })
end

local function showCancel(d, caster, data)
    if not caster then return end
    local run = d.state.clientRuns[caster]
    d.state.clientRuns[caster] = nil
    local def = (run and run.def) or d.providers[data.provider]
    if def then
        d.safeCall(def.showCancel, "showCancel", caster, tostring(data.why or "cancelled"), data)
    end
end

local function showComplete(d, caster, data)
    if not caster then return end
    d.state.clientRuns[caster] = nil
    local def = d.providers[data.provider]
    if not def then return end
    local from = { x = tonumber(data.fromX) or 0, y = tonumber(data.fromY) or 0, z = tonumber(data.fromZ) or 0 }
    local to = { x = tonumber(data.toX) or 0, y = tonumber(data.toY) or 0, z = tonumber(data.toZ) or 0 }
    d.safeCall(def.showComplete, "showComplete", caster, from, to, data)
end

local function registerEffects(SF, d)
    local FT = d.FT
    SF.registerEffect(FT.START_EFFECT, {
        range = 5,
        waitForServer = true,
        server = function(caster, _, point, data) return serverStart(d, caster, point, data) end,
        show = function(caster, _, point, data) return showStart(d, caster, point, data) end,
    })
    SF.registerEffect(FT.CANCEL_EFFECT, {
        range = 10,
        waitForServer = true,
        server = function(caster, _, _, data) return serverCancel(d, caster, data) end,
        show = function(caster, _, _, data) return showCancel(d, caster, data) end,
    })
    SF.registerEffect(FT.COMPLETE_EFFECT, {
        range = 10,
        server = function()
            -- Always initiated from the world/server side in FT.tick; never accepted directly from clients.
            return false
        end,
        show = function(caster, _, _, data) return showComplete(d, caster, data) end,
    })
end

-- World & client tick --------------------------------------------------------------------------------------------

local function finishWorldRun(d, caster, run, now)
    local SF, FT, state = d.SF, d.FT, d.state
    state.worldRuns[caster] = nil
    local from = run.from
    local to = run.to

    d.executeTeleport(caster, to)
    d.applyTravelCost(caster, run.def)

    local cdSec = d.resolveNumber(run.def.cooldown, 0, caster)
    if cdSec > 0 then
        state.cooldowns[caster] = state.cooldowns[caster] or {}
        state.cooldowns[caster][run.id] = now + math.floor(cdSec * 1000)
    end

    d.safeCall(run.def.onComplete, "onComplete", caster, from, to, run.data)
    d.log("fast_travel_completed", {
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
        state.clientRuns[caster] = nil
        d.safeCall(run.def.showComplete, "showComplete", caster, from, to, payload)
    end
end

-- Why a world run ends early ("dead" or "in_vehicle"), or nil.
local function interruption(d, caster, run)
    if not d.isAlive(caster) then return "dead" end
    if not run.def.allowInVehicle and d.isInVehicle(caster) then return "in_vehicle" end
    return nil
end

local function cancelWorldRun(d, caster, run, why)
    local state = d.state
    state.worldRuns[caster] = nil
    d.safeCall(run.def.onCancel, "onCancel", caster, why, run.data)
    if state.clientRuns[caster] then
        state.clientRuns[caster] = nil
        d.safeCall(run.def.showCancel, "showCancel", caster, why, run.data)
    end
end

-- World/server side: check completion or fatal interruptions.
local function tickWorld(d, now)
    for caster, run in pairs(d.state.worldRuns) do
        local why = interruption(d, caster, run)
        if why then
            cancelWorldRun(d, caster, run, why)
        elseif (now - run.startedMs) >= run.castMs then
            finishWorldRun(d, caster, run, now)
        end
    end
end

-- Whether a local caster who must stand still walks or moves off the casting spot.
local function walkedOff(d, caster, run)
    if not (caster and caster.isLocalPlayer and caster:isLocalPlayer() and run.def.still) then return false end
    local dx = (caster:getX() or 0) - run.from.x
    local dy = (caster:getY() or 0) - run.from.y
    local movedDist = math.sqrt(dx * dx + dy * dy)
    local moving = caster.isPlayerMoving and caster:isPlayerMoving() == true
    return moving or movedDist > d.FT.CANCEL_DIST_TILES
end

-- Local client side: cancel if the caster walks or moves off the casting spot.
local function tickClient(d)
    for caster, run in pairs(d.state.clientRuns) do
        if walkedOff(d, caster, run) then
            d.SF.cancelFastTravel(caster, "walked")
        end
    end
end

-- Defines FT.tick and FT.reset, registers the three effects and adds the OnTick handler.
function Net.setup(SF, deps)
    local d = {}
    for k, v in pairs(deps) do d[k] = v end
    d.SF = SF
    local FT, state = d.FT, d.state
    registerEffects(SF, d)

    function FT.tick(overrideNow)
        local now = overrideNow or d.nowMs()
        tickWorld(d, now)
        tickClient(d)
    end

    function FT.reset()
        state.worldRuns = {}
        state.clientRuns = {}
        state.cooldowns = {}
    end

    if Events and Events.OnTick then
        Events.OnTick.Add(function() FT.tick() end)
    end
end

return Net
