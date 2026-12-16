-- Channels: an ability that goes on after it's used, for as long as the caster keeps it up and pays for it
-- (Photon Sword's Grip and Meditate). It runs on both sides: where the world is kept (the server, or single player)
-- its tick works on the world, and on the caster's client its upkeep is spent each moment and it's watched. It ends
-- when the caster uses the ability again, walks, is carried off the spot, runs out of endurance, its time is up, or
-- its tick says so.
--
--   local SF = require "StyleFramework/SF_Channels"
--
--   SF.registerChannel("mymod_hold", {         -- the ability's own id
--       maxSeconds = 10,                        -- or function(caster, data) -> seconds
--       endurancePerSecond = 0.03,              -- upkeep (share of full endurance); negative gives it back. Or
--                                               -- function(caster, data) -> that
--       still = true,                           -- walking (the player moving under its own control for WALK_MS)
--                                               -- ends it (default true; false for a channel you run with)
--       move = 2,                               -- tiles the caster may be carried from where it began, walking or
--                                               -- not (a push, a knockback, an animation's drift): default
--                                               -- DRIFT_TILES; false never
--       hold = true,                            -- the slot's key must be kept down: letting go ends it ("released").
--                                               -- Or function(caster, data) -> that, for one cast at a time (a
--                                               -- spell held only when heavy)
--       tick = function(caster, target, data, seconds) end, -- the world's side, each tick; false ends it
--       stop = function(caster, target, data, why) end,     -- the world's side, once, as it ends
--       clientTick = function(caster, target, data, seconds) end, -- the caster's client, each tick; false ends it
--   })
--
-- From the ability: its server calls SF.startChannel(caster, id, target, data); its show, on the caster's client
-- (caster:isLocalPlayer()), calls SF.followChannel(caster, id, target, data). Using the ability again while it runs
-- ends it (no cost, no cooldown). SF.isChanneling(caster, id) on either side. Why it ended: "released", "walked",
-- "moved" (carried too far),
-- "spent", "time", "ended" (a tick's false), "gone" (caster or target dead).
--
-- Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_Powers"
local Abilities = SF._Abilities

local Channels = {}
SF._Channels = Channels
Channels.STOP_EFFECT = "sf:channel_stop"
Channels.SLACK_SECONDS = 1 -- the world's side outlasts the client's by this, then ends it itself
Channels.WALK_MS = 250     -- walking this long ends a still channel
Channels.DRIFT_TILES = 2   -- how far a channel lets its caster be carried, by default

local defs = {}
local world = {}  -- caster -> id -> run (where the world is kept)
local here = {}   -- caster -> id -> run (the caster's client)

local function log(event, fields)
    Abilities.log(event, fields)
end

local function value(v, caster, data)
    if type(v) == "function" then
        local ok, r = pcall(v, caster, data)
        return ok and tonumber(r) or 0
    end
    return tonumber(v) or 0
end

function SF.registerChannel(id, def)
    if type(id) ~= "string" or type(def) ~= "table" then
        error("StyleFramework.registerChannel: expected (abilityId, { maxSeconds, tick, ... })", 2)
    end
    defs[id] = def
    return def
end

local function alive(c)
    return c ~= nil and not c:isDead()
end

local function finish(runs, caster, id, why, side, extra)
    local mine = runs[caster]
    local run = mine and mine[id]
    if not run then return end
    mine[id] = nil
    local any = false
    for _ in pairs(mine) do any = true break end -- luacheck: ignore 512
    if not any then runs[caster] = nil end
    if side == "world" and run.def.stop then
        local ok, err = pcall(run.def.stop, caster, run.target, run.data, why)
        if not ok then log("channel_stop_failed", { channel = id, error = err }) end
    end
    local fields = { channel = id, why = why, side = side,
        seconds = string.format("%.1f", (getTimestampMs() - run.fromMs) / 1000) }
    for k, v in pairs(extra or {}) do fields[k] = v end
    log("channel_ended", fields)
end

function SF.startChannel(caster, id, target, data)
    local def = defs[id]
    if not def or not alive(caster) then return false end
    world[caster] = world[caster] or {}
    world[caster][id] = { def = def, target = target, data = data or {}, fromMs = getTimestampMs(),
        last = getTimestampMs(), max = value(def.maxSeconds, caster, data) + Channels.SLACK_SECONDS }
    log("channel_started", { channel = id, side = "world" })
    return true
end

function SF.followChannel(caster, id, target, data)
    local def = defs[id]
    if not def or not alive(caster) then return false end
    here[caster] = here[caster] or {}
    here[caster][id] = { def = def, target = target, data = data or {}, fromMs = getTimestampMs(),
        last = getTimestampMs(), x = caster:getX(), y = caster:getY(), max = value(def.maxSeconds, caster, data) }
    return true
end

function SF.isChannelAbility(id)
    return defs[id] ~= nil
end

-- Whether letting go of the key ends it: for a hold given as a function, the caster's run of it now (none: false).
function SF.isHoldChannel(id, caster)
    local def = defs[id]
    if def == nil then return false end
    if type(def.hold) ~= "function" then return def.hold == true end
    local run = caster and here[caster] and here[caster][id]
    if not run then return false end
    local ok, held = pcall(def.hold, caster, run.data)
    return ok and held == true
end

function SF.isChanneling(caster, id)
    local a, b = here[caster], world[caster]
    return (a ~= nil and a[id] ~= nil) or (b ~= nil and b[id] ~= nil)
end

-- From the caster's client: ends it here and tells the world's side.
function SF.stopChannel(caster, id, why, extra)
    if not (here[caster] and here[caster][id]) then return false end
    finish(here, caster, id, why or "released", "client", extra)
    SF.runEffect(caster, Channels.STOP_EFFECT, nil, { id = id, why = why or "released" })
    return true
end

-- SF.useAbility asks this first: the ability used again while it runs ends it.
function Abilities.channelRelease(character, id)
    if here[character] and here[character][id] then
        return SF.stopChannel(character, id, "released")
    end
    return false
end

SF.registerEffect(Channels.STOP_EFFECT, {
    range = 2,
    server = function(caster, target, point, data)
        if caster and type(data.id) == "string" then
            finish(world, caster, data.id, tostring(data.why or "released"), "world")
        end
    end,
})

function Channels.worldTick(now)
    for caster, mine in pairs(world) do
        for id, run in pairs(mine) do
            local seconds = (now - run.last) / 1000
            run.last = now
            local why = nil
            if not alive(caster) or (run.target and run.target ~= caster and not alive(run.target)) then
                why = "gone"
            elseif (now - run.fromMs) / 1000 > run.max then
                why = "time"
            elseif run.def.tick then
                local ok, more = pcall(run.def.tick, caster, run.target, run.data, seconds)
                if not ok then
                    log("channel_tick_failed", { channel = id, error = more })
                    why = "ended"
                elseif more == false then
                    why = "ended"
                end
            end
            if why then finish(world, caster, id, why, "world") end
        end
    end
end

-- Whether a still channel's caster is walking now; keeps when that walk began (run.walkingFrom).
local function trackWalking(caster, run, now)
    local walking = run.def.still ~= false and caster.isPlayerMoving ~= nil and caster:isPlayerMoving()
    if walking then
        run.walkingFrom = run.walkingFrom or now
    else
        run.walkingFrom = nil
    end
    return walking
end

-- Why a client-side run ends by its caster, target or time ("gone", "time", "walked"), or nil.
local function lifeEnded(caster, run, now)
    if not alive(caster) or (run.target and run.target ~= caster and not alive(run.target)) then
        return "gone"
    elseif (now - run.fromMs) / 1000 >= run.max then
        return "time"
    elseif run.walkingFrom and now - run.walkingFrom >= Channels.WALK_MS then
        return "walked"
    end
    return nil
end

-- Why a client-side run ends by its drift or upkeep ("moved", "spent"), or nil.
local function placeOrPurseEnded(stats, upkeep, dx, dy, move)
    if move and dx * dx + dy * dy > move * move then
        return "moved"
    elseif upkeep > 0 and stats:get(CharacterStat.ENDURANCE) < upkeep then
        return "spent"
    end
    return nil
end

-- Pays (or gives back) a moment's upkeep and runs the client's tick: "ended" when it fails or says false, else nil.
local function payAndTick(caster, run, stats, upkeep, seconds)
    if upkeep > 0 then
        stats:remove(CharacterStat.ENDURANCE, upkeep)
    elseif upkeep < 0 then
        stats:add(CharacterStat.ENDURANCE, -upkeep)
    end
    if run.def.clientTick then
        local ok, more = pcall(run.def.clientTick, caster, run.target, run.data, seconds)
        if not ok or more == false then return "ended" end
    end
    return nil
end

local function clientTickRun(caster, id, run, now)
    local seconds = (now - run.last) / 1000
    run.last = now
    local stats = caster:getStats()
    local upkeep = value(run.def.endurancePerSecond, caster, run.data) * seconds
    local dx, dy = caster:getX() - run.x, caster:getY() - run.y
    local move = run.def.move
    if move == nil then move = Channels.DRIFT_TILES end
    local walking = trackWalking(caster, run, now)
    local why = lifeEnded(caster, run, now) or placeOrPurseEnded(stats, upkeep, dx, dy, move)
        or payAndTick(caster, run, stats, upkeep, seconds)
    if why then
        SF.stopChannel(caster, id, why, { drift = string.format("%.2f", math.sqrt(dx * dx + dy * dy)),
            walking = walking })
    end
end

function Channels.clientTick(now)
    for caster, mine in pairs(here) do
        for id, run in pairs(mine) do
            clientTickRun(caster, id, run, now)
        end
    end
end

if Events and Events.OnTick then
    Events.OnTick.Add(function()
        local now = getTimestampMs()
        for _ in pairs(world) do Channels.worldTick(now) break end -- luacheck: ignore 512
        for _ in pairs(here) do Channels.clientTick(now) break end -- luacheck: ignore 512
    end)
end

return SF
