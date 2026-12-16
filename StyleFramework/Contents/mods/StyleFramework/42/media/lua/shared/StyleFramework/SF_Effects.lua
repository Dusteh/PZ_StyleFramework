-- Effects: what a style or layer does to the world, run where the world is kept and shown to everyone.
--
--   local SF = require "StyleFramework/SF_Effects"
--
--   SF.registerEffect("mymod:fire_hit", {
--       range = 3,      -- how far from the caster the effect may land (tiles); the server refuses farther ones
--       server = function(caster, target, point, data) end, -- changes the world: on the server in multiplayer,
--                       -- here in single player. target is a zombie or player (nil if it's gone), point { x, y, z }.
--                       -- It may change data (say, to what the server decided rather than what the client claimed):
--                       -- every other client's show gets data as the server left it. Returning false cancels the
--                       -- effect: no client shows it (a missed roll, say)
--       show = function(caster, target, point, data) end,   -- what everyone sees and hears (lights, sounds): on
--                       -- every client, the caster's first. caster or target may be nil when not loaded here
--       waitForServer = true, -- optional: in multiplayer the caster's client waits for the server's word before
--                       -- showing it (a beat later), instead of showing it at once; for an effect the server may
--                       -- cancel or change
--   })
--
--   SF.runEffect(character, "mymod:fire_hit", target, data) -- from the caster's client (a layer's onHit, say)
--
-- data is a flat table of numbers, booleans and short strings (at most 32). In multiplayer the client shows the
-- effect at once and sends it; the server checks it (the effect exists, the caster is alive, the point is within
-- range, at most 8 effects per 250 ms per player: a shotgun blast hits several targets), runs `server`, and passes
-- it to the other clients for `show`. Run on the server itself (a hit the game decided there, as it may for a
-- gun), it's run and passed to every client. The same effect from one caster on one target twice within 300 ms runs
-- once, so a hit both sides report counts once. Untested in real multiplayer so far.
local SF = require "StyleFramework/SF_API"

local Effects = {}
Effects.MAX_DATA = 32
Effects.BURST = 8           -- effects a player may send per window
Effects.WINDOW_MS = 250
Effects.REPEAT_MS = 300     -- the same effect, caster and target within this runs once

local effects = {} -- id -> definition

function SF.registerEffect(id, definition)
    if type(id) ~= "string" or not id:find("^[%w_%.:%-]+$") or #id > 64 then
        error("StyleFramework.registerEffect: id must be letters, digits, _ . : - (at most 64)", 2)
    end
    if effects[id] then
        error("StyleFramework.registerEffect: an effect '" .. id .. "' is already registered", 2)
    end
    if type(definition) ~= "table" or type(definition.range) ~= "number" or definition.range <= 0 then
        error("StyleFramework.registerEffect(" .. id .. "): expected { range = tiles, server = fn, show = fn }", 2)
    end
    for _, field in ipairs({ "server", "show" }) do
        if definition[field] ~= nil and type(definition[field]) ~= "function" then
            error("StyleFramework.registerEffect(" .. id .. "): " .. field .. " must be a function", 2)
        end
    end
    effects[id] = { id = id, range = definition.range, server = definition.server, show = definition.show,
        waitForServer = definition.waitForServer == true }
end

function SF.getEffect(id)
    return effects[id]
end

-- A checked copy of effect data, or nil.
function Effects.cleanData(data)
    if data == nil then
        return {}
    end
    if type(data) ~= "table" then
        return nil
    end
    local out, count = {}, 0
    for key, value in pairs(data) do
        count = count + 1
        if count > Effects.MAX_DATA or type(key) ~= "string" or not key:find("^[%w_]+$") or #key > 32 then
            return nil
        end
        local kind = type(value)
        if kind == "string" then
            if #value > 64 then
                return nil
            end
        elseif kind ~= "number" and kind ~= "boolean" then
            return nil
        end
        out[key] = value
    end
    return out
end

-- The NPC (SF_Npcs.lua) whose stable id is npcId, on the squares within 4 tiles of the point, if it's loaded here.
function Effects.findNpc(npcId, point)
    if type(npcId) ~= "string" or not point or not SF.npcId then
        return nil
    end
    local cell = getCell()
    local z = math.floor(point.z or 0)
    for x = math.floor(point.x) - 4, math.floor(point.x) + 4 do
        for y = math.floor(point.y) - 4, math.floor(point.y) + 4 do
            local square = cell and cell:getGridSquare(x, y, z)
            local objects = square and square:getMovingObjects()
            for i = 0, (objects and objects:size() or 0) - 1 do
                local o = objects:get(i)
                if o and instanceof(o, "IsoGameCharacter") and not o:isDead() and SF.npcId(o) == npcId then
                    return o
                end
            end
        end
    end
    return nil
end

-- How a target travels: its kind and online id, and an NPC's stable id. A zombie body travels as a zombie (Bandits,
-- A-Life), a real player as a player; any other NPC (Echoes' survivors, Knoxbound's player bodies) by its NPC id.
function Effects.targetRef(target)
    if target == nil then
        return "", -1
    end
    if instanceof(target, "IsoZombie") then
        return "zombie", target:getOnlineID()
    end
    local npcId = SF.npcId and SF.npcId(target) -- nil for anyone who isn't an NPC
    if npcId then
        return "npc", -1, npcId
    end
    if instanceof(target, "IsoPlayer") then
        return "player", target:getOnlineID()
    end
    return "", -1
end

-- The target a reference names, if it's loaded here: zombies and NPCs are looked for near the point.
function Effects.findTarget(kind, id, point, npcId)
    if kind == "npc" then
        return Effects.findNpc(npcId, point)
    end
    if kind == "player" then
        return getPlayerByOnlineID(id)
    end
    if kind ~= "zombie" or id < 0 then
        return nil
    end
    local zombies = getCell():getZombieList()
    for i = 0, zombies:size() - 1 do
        local zombie = zombies:get(i)
        if zombie:getOnlineID() == id then
            if not point or math.abs(zombie:getX() - point.x) + math.abs(zombie:getY() - point.y) < 4 then
                return zombie
            end
            return nil
        end
    end
    return nil
end

local function call(effect, phase, ...)
    local fn = effect[phase]
    if not fn then
        return
    end
    local ok, result = pcall(fn, ...)
    if not ok then
        if not effect[phase .. "Failed"] then
            effect[phase .. "Failed"] = true
            print("[StyleFramework] effect " .. effect.id .. "'s " .. phase .. " failed: " .. tostring(result))
        end
        return nil
    end
    return result
end
Effects.call = call

-- The message for an effect, or nil if it can't be one.
function Effects.message(id, target, point, data)
    local kind, targetId, npcId = Effects.targetRef(target)
    return { effect = id, kind = kind, target = targetId, npc = npcId, x = point.x, y = point.y, z = point.z,
        data = data }
end

-- A checked copy of a received message, or nil. (The caster is never read from it.)
function Effects.clean(args)
    if type(args) ~= "table" or type(args.effect) ~= "string" or not effects[args.effect] then
        return nil
    end
    if args.kind ~= "" and args.kind ~= "zombie" and args.kind ~= "player" and args.kind ~= "npc" then
        return nil
    end
    if args.kind == "npc" and (type(args.npc) ~= "string" or #args.npc > 64) then
        return nil
    end
    for _, field in ipairs({ "target", "x", "y", "z" }) do
        if type(args[field]) ~= "number" then
            return nil
        end
    end
    local data = Effects.cleanData(args.data)
    if not data then
        return nil
    end
    local out = { effect = args.effect, kind = args.kind, target = args.target, x = args.x, y = args.y, z = args.z,
        data = data, npc = args.kind == "npc" and args.npc or nil }
    if args.caster ~= nil then
        if type(args.caster) ~= "number" then
            return nil
        end
        out.caster = args.caster
    end
    if args.casterKind == "npc" then
        if type(args.casterNpc) ~= "string" or #args.casterNpc > 64 then
            return nil
        end
        out.casterKind = "npc"
        out.casterNpc = args.casterNpc
    end
    return out
end

-- Whether a point is within an effect's range of the caster.
function Effects.inRange(effect, caster, point)
    local dx, dy = caster:getX() - point.x, caster:getY() - point.y
    local maxZ = SF.MAX_FLOOR_REACH or 3
    return dx * dx + dy * dy <= effect.range * effect.range and math.abs(caster:getZ() - point.z) <= maxZ
end

-- The server's side: checks a message from (or for) a player, runs it and passes it to every client. Returns
-- whether it ran.
local recent = {}   -- caster id -> { times }
local repeats = {}  -- "caster|effect|kind|target" -> time
function Effects.serverRun(player, message, fromClient)
    if not message or player:isDead() then
        return false
    end
    local effect = effects[message.effect]
    local point = { x = message.x, y = message.y, z = message.z }
    if not effect or not Effects.inRange(effect, player, point) then
        return false
    end
    local id = player:getOnlineID()
    local now = getTimestampMs()
    if fromClient then
        local times = recent[id] or {}
        local kept = {}
        for _, t in ipairs(times) do
            if now - t < Effects.WINDOW_MS then
                kept[#kept + 1] = t
            end
        end
        if #kept >= Effects.BURST then
            recent[id] = kept
            return false
        end
        kept[#kept + 1] = now
        recent[id] = kept
    end
    local key = id .. "|" .. message.effect .. "|" .. message.kind .. "|" .. message.target
    if message.target >= 0 and repeats[key] and now - repeats[key] < Effects.REPEAT_MS then
        return false
    end
    repeats[key] = now
    local target = Effects.findTarget(message.kind, message.target, point, message.npc)
    if call(effect, "server", player, target, point, message.data) == false then
        return false -- cancelled by the effect: nobody shows it
    end
    -- The caster is the player the game says sent it, never an id in the message.
    message.caster = id
    sendServerCommand("StyleFramework", "effect", message)
    return true
end

local sender -- set by the client relay: sends an effect to the server in multiplayer

function Effects.setSender(fn)
    sender = fn
end

-- runEffect(character, id, target, data): runs a registered effect from the caster's side. target may be nil
-- (data.x/y/z, or the caster's own square, give the point). Returns true, or false and why not.
function SF.runEffect(character, id, target, data)
    local effect = effects[id]
    if not effect then
        return false, "no effect " .. tostring(id)
    end
    local clean = Effects.cleanData(data)
    if not clean then
        return false, "data must be a flat table of numbers, booleans and short strings"
    end
    local point
    if target then
        point = { x = target:getX(), y = target:getY(), z = target:getZ() }
    elseif type(clean.x) == "number" and type(clean.y) == "number" then
        point = { x = clean.x, y = clean.y, z = clean.z or character:getZ() }
    else
        point = { x = character:getX(), y = character:getY(), z = character:getZ() }
    end
    if not Effects.inRange(effect, character, point) then
        return false, "out of range"
    end
    if isServer() then
        return Effects.serverRun(character, Effects.message(id, target, point, clean), false)
    elseif isClient() then
        if not effect.waitForServer then
            call(effect, "show", character, target, point, clean)
        end
        if sender then
            sender(character, Effects.message(id, target, point, clean))
        end
    else
        if call(effect, "server", character, target, point, clean) == false then
            return false, "cancelled"
        end
        call(effect, "show", character, target, point, clean)
    end
    return true
end

-- Server/SP entry point for NPC-cast effects (SF_NpcAbilities.lua): runs server() and relays show() to all clients.
function Effects.runNpcEffect(npc, id, target, point, data)
    local effect = effects[id]
    if not effect or not npc or (npc.isDead and npc:isDead()) then
        return false, "no_effect_or_dead"
    end
    local clean = Effects.cleanData(data)
    if not clean then
        return false, "invalid_data"
    end
    local pt = point
    if not pt then
        if target then
            pt = { x = target:getX(), y = target:getY(), z = target:getZ() }
        elseif type(clean.x) == "number" and type(clean.y) == "number" then
            pt = { x = clean.x, y = clean.y, z = clean.z or npc:getZ() }
        else
            pt = { x = npc:getX(), y = npc:getY(), z = npc:getZ() }
        end
    end
    if not Effects.inRange(effect, npc, pt) then
        return false, "out_of_range"
    end
    if call(effect, "server", npc, target, pt, clean) == false then
        return false, "cancelled"
    end
    if isServer() then
        local msg = Effects.message(id, target, pt, clean)
        local npcId = SF.npcId and SF.npcId(npc) or nil
        if npcId then
            msg.casterKind = "npc"
            msg.casterNpc = tostring(npcId)
            sendServerCommand("StyleFramework", "effect", msg)
        end
    else
        call(effect, "show", npc, target, pt, clean)
    end
    return true
end

SF._Effects = Effects
return SF
