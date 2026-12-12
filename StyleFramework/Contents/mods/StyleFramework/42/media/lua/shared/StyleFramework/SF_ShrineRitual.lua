-- What a shrine looks and sounds like while somebody uses it, on every client:
--
--   SF.registerShrineRitual("mymod_altar", {
--       start = function(r) end,          -- the action has begun
--       stop = function(r, outcome) end,  -- "done", "failed" (it ran and was refused) or "cancelled"
--   })
--
-- r is the same table for both: { character, shrineId, actionId, x, y, z (the shrine's middle), seconds, mine (this
-- client's own player), progress (0-1, kept up to date) }, and the mod may keep its own state in r.state. An action
-- with no cast time gets start and stop together. Register it from client code: what it shows is the mod's to draw
-- (SF_Glow.lua has glowing lines, rings and lightning) and to take down again after stop.
--
-- The player's own client runs it from the shrine's timed action and tells the others through the effect
-- "sf:shrine_ritual", again every few seconds while it lasts; one that isn't heard of for a while is cancelled, so a
-- lost message never leaves a ritual going. Untested in real multiplayer so far.
local SF = require "StyleFramework/SF_Effects"

local Ritual = { HEARTBEAT_MS = 3000, LAPSE_MS = 7000, OUTCOMES = { done = true, failed = true, cancelled = true } }
Ritual.EFFECT = "sf:shrine_ritual"
Ritual.RANGE = 5 -- tiles a player may be from the shrine they use

local handlers = {} -- shrine id -> { start, stop }
local going = {}    -- character -> r
local lastTick

function SF.registerShrineRitual(shrineId, definition)
    if type(shrineId) ~= "string" or type(definition) ~= "table" or type(definition.start) ~= "function"
            or type(definition.stop) ~= "function" then
        error("StyleFramework.registerShrineRitual: expected (shrine id, { start = fn, stop = fn })", 2)
    end
    handlers[shrineId] = { start = definition.start, stop = definition.stop }
end

-- shrineRitualOf(character): the ritual they're at, or nil.
function SF.shrineRitualOf(character)
    return going[character]
end

local function call(r, phase, ...)
    local handler = handlers[r.shrineId]
    if not handler then
        return
    end
    local ok, err = pcall(handler[phase], r, ...)
    if not ok then
        SF._Abilities.log("shrine_ritual_failed", { shrine = r.shrineId, phase = phase, err = err })
    end
end

-- The middle of the shrine an object is part of: between it and the tile beside it that's the same shrine's.
function Ritual.middle(object)
    local square = object and object.getSquare and object:getSquare()
    if not square then
        return nil
    end
    local x, y, z = square:getX(), square:getY(), square:getZ()
    local def = SF.getShrineForObject and SF.getShrineForObject(object)
    local cell = def and getCell and getCell()
    for _, step in ipairs(cell and { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } or {}) do
        local beside = cell:getGridSquare(x + step[1], y + step[2], z)
        local objects = beside and beside.getObjects and beside:getObjects()
        for i = 0, (objects and objects:size() or 0) - 1 do
            if SF.getShrineForObject(objects:get(i)) == def then
                return x + 0.5 + step[1] / 2, y + 0.5 + step[2] / 2, z
            end
        end
    end
    return x + 0.5, y + 0.5, z
end

local function begin(character, data, mine)
    local r = { character = character, shrineId = data.shrine, actionId = data.action, x = data.x, y = data.y,
        z = data.z, seconds = data.seconds or 0, mine = mine, progress = 0, quietMs = 0, sentMs = 0, state = {} }
    going[character] = r
    SF._Abilities.log("shrine_ritual_start", { shrine = r.shrineId, action = r.actionId, seconds = r.seconds,
        mine = mine })
    call(r, "start")
    return r
end

local function finish(r, outcome)
    going[r.character] = nil
    if outcome == "done" then
        r.progress = 1
    end
    SF._Abilities.log("shrine_ritual_stop", { shrine = r.shrineId, action = r.actionId, outcome = outcome })
    call(r, "stop", outcome)
end

local function send(r, outcome)
    r.sentMs = 0
    if isClient() then
        SF.runEffect(r.character, Ritual.EFFECT, nil, { shrine = r.shrineId, action = r.actionId, x = r.x, y = r.y,
            z = r.z, seconds = r.seconds, on = outcome == nil, outcome = outcome })
    end
end

-- The player's own side, for SF_ShrineUI.lua. start(character, shrineId, actionId, object, seconds); progress says
-- it's still going and how far; stop ends it. Each does nothing with no ritual to act on.
function Ritual.start(character, shrineId, actionId, object, seconds)
    if not character then
        return nil
    end
    Ritual.stop(character, "cancelled")
    local x, y, z = Ritual.middle(object)
    if not x then
        x, y, z = character:getX(), character:getY(), character:getZ()
    end
    local r = begin(character, { shrine = shrineId, action = actionId, x = x, y = y, z = z, seconds = seconds }, true)
    send(r)
    return r
end

function Ritual.progress(character, share)
    local r = going[character]
    if r and r.mine then
        r.quietMs = 0
        r.progress = math.max(0, math.min(1, tonumber(share) or r.progress))
    end
end

function Ritual.stop(character, outcome)
    local r = going[character]
    if r and r.mine then
        send(r, outcome)
        finish(r, outcome)
    end
end

-- Another player's, from the effect.
function Ritual.show(caster, data)
    if not caster or caster:isLocalPlayer() then
        return
    end
    local r = going[caster]
    if r and (r.shrineId ~= data.shrine or r.actionId ~= data.action) then
        finish(r, "cancelled")
        r = nil
    end
    if data.on then
        r = r or begin(caster, data, false)
        r.quietMs = 0
    elseif r or data.outcome ~= "cancelled" then -- an outcome is shown even when its start was missed
        finish(r or begin(caster, data, false), data.outcome)
    end
end

-- The time that passes is added up tick by tick and capped, so a paused or stalled game doesn't count as silence.
function Ritual.tick()
    local now = getTimestampMs()
    local passed = math.min(250, now - (lastTick or now))
    lastTick = now
    local over = {}
    for character, r in pairs(going) do
        r.quietMs, r.sentMs = r.quietMs + passed, r.sentMs + passed
        if character:isDead() or r.quietMs > Ritual.LAPSE_MS then
            over[#over + 1] = r
        elseif not r.mine then
            r.progress = math.min(1, r.progress + passed / 1000 / math.max(0.1, r.seconds))
        elseif r.sentMs >= Ritual.HEARTBEAT_MS then
            send(r)
        end
    end
    for _, r in ipairs(over) do
        if r.mine then
            send(r, "cancelled")
        end
        finish(r, "cancelled")
    end
end

SF.registerEffect(Ritual.EFFECT, {
    range = Ritual.RANGE,
    server = function(caster, _, _, data)
        return caster ~= nil and SF.getShrine ~= nil and SF.getShrine(data.shrine) ~= nil
            and type(data.x) == "number" and type(data.y) == "number" and type(data.z) == "number"
            and (data.on == true or Ritual.OUTCOMES[data.outcome] == true)
    end,
    show = function(caster, _, _, data)
        Ritual.show(caster, data)
    end,
})

if Events and Events.OnTick then
    Events.OnTick.Add(Ritual.tick)
end

SF._ShrineRitual = Ritual
return Ritual
