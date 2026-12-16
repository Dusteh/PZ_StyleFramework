-- The NPC layer's reactions, finding and healing (moved from SF_Npcs.lua, which requires this file and calls
-- Reactions.setup(SF, deps) once; mods use them through SF_Npcs.lua as before). Loading this file alone defines
-- nothing: setup puts the functions on SF and SF._Npcs, and joins the tick and the relay to their events.
--
-- Reactions: a short animation an NPC plays (a parry), its mod's way: a zombie-bodied NPC by BumpType (in the
-- zombie "bumped" state; Project A-Life's as one of its own animation presets), a survivor-bodied one by hit
-- reaction (the game's hitreaction state). While it plays, the NPC mod's hurt reactions and next swing wait.
--   SF.registerNpcReaction("mymod.parry", { bumpType = "MyParry", hitReaction = "MyParry", ms = 850 })
--   SF.playNpcReaction(npc, id)      plays it; true when it's playing (or relayed to the clients that draw it)
--   SF.npcReacting(npc, id)          whether a reaction (that one, or any) is playing
--   SF.onNpcReactionEnd(fn)          fn(npc, id, outcome) when a hit reaction ends: outcome.how "played" (its node
--                                    ended it), "replaced" (another took over) or "stuck" (the backstop ended it)
-- Multiplayer: the server plays a reaction where it decides the hit, and relays a survivor's to the clients, which
-- draw it ("npcReaction"). Prepared for multiplayer but untested.
--
-- Healing and finding (for abilities that touch NPCs, SF_Abilities.lua):
--   SF.characterAt(x, y, z, radius, wants)  the living character (NPC, player or zombie) nearest a point, within
--                                    radius tiles on its floor; wants(character), when given, must say yes
--   SF.healNpc(npc, share)           its kind's heal: ok, result. ok is false with "not_needed" or "no_heal" (its
--                                    kind heals like a player: use its body damage)
--   SF.showNpcHeal(npc, result)      its kind's healShown, on a client
--   SF.damageNpc(npc, attacker, share)  hurts an NPC by share of its full health, its kind's way, else through its
--                                    body damage (as a player's): ok, result (flat, for showNpcDamage). A real
--                                    player's share is scaled by SF.npcDamageScale (NPC Damage from Players)
--   SF.npcWouldDie(npc, attacker, share)  whether SF.damageNpc with the same would kill it
--   SF.killNpc(npc, attacker)        kills it its kind's way, whatever its health: true once it's dead
--                                    (both credit a player with the strike and kill: SF.creditHit, SF_Credit.lua)
--   SF.showNpcDamage(npc, result)    its kind's damageShown, on a client
--   SF.characterUnderCursor(character, wants)  for a local mouse player: the living character whose body is under
--                                    the mouse cursor (its feet, or any part of it up to head height), nearest
--                                    first; wants(character), when given, must say yes
-- And for NPC ability brains (SF_NpcAbilities.lua): SF.npcHostile(npc, other), SF.npcHealthShare(npc),
-- SF.npcTarget(npc, maxRange, allowPlayers).
local Reactions = {}

-- Set by Reactions.setup: the framework, SF_Npcs.lua's Npcs (SF._Npcs) and SF._Combat, and SF_Npcs.lua's call
-- (an NPC kind's hook, called safely).
local SF, Npcs, Combat, call

-- The functions setup puts on SF (api) and on Npcs (internal).
local api, internal = {}, {}

-- Reactions ------------------------------------------------------------------------------------------------------

local reactions, reacting, endListeners -- made by setup: id -> def; npc -> { id, untilMs }; fn list
local BACKSTOP_EXTRA_MS = 600 -- a hit reaction still on this long past its clip is ended
local TICK_CAP_MS = 100       -- a reaction's time counts game ticks, each at most this (a pause isn't the clip)
local running, runningCount -- made by setup: hit reactions being watched: npc -> { id, ms, last, entered }

function api.registerNpcReaction(id, def)
    if type(id) ~= "string" or type(def) ~= "table" or type(def.ms) ~= "number" then
        error("StyleFramework.registerNpcReaction: expected (id, { bumpType, hitReaction, ms })", 2)
    end
    def.id = id
    reactions[id] = def
end

function internal.reaction(id)
    return reactions[id]
end

function api.npcReacting(npc, id)
    local r = npc and reacting[npc]
    if not r or getTimestampMs() > r.untilMs then
        return false
    end
    return id == nil or r.id == id
end

function api.onNpcReactionEnd(fn)
    endListeners[#endListeners + 1] = fn
end

local function ended(npc, how, run)
    running[npc] = nil
    runningCount = runningCount - 1
    local outcome = { how = how, ms = run.ms, entered = run.entered }
    if SF.trace then
        if SF.trace then
            print(string.format("[StyleFramework] npc_reaction_end id=%s npc=%s how=%s ms=%d entered=%s", run.id,
                tostring(SF.npcId(npc)), how, run.ms, tostring(run.entered)))
        end
    end
    for _, fn in ipairs(endListeners) do
        pcall(fn, npc, run.id, outcome)
    end
end

local function playerBodied(npc)
    return instanceof(npc, "IsoSurvivor") or instanceof(npc, "IsoPlayer")
end

-- The default, for an NPC whose kind doesn't play it its own way.
local function playDefault(npc, def)
    if playerBodied(npc) then
        if not def.hitReaction or isServer() then
            return false
        end
        -- A player's hit reaction is cleared by the game's PlayerHitReactionState, which survivors don't get: the
        -- reaction's node clears it at the clip's end, and the tick below does if that hasn't happened in time.
        npc:setHitReaction(def.hitReaction)
        if not running[npc] then
            runningCount = runningCount + 1
        end
        running[npc] = { id = def.id, ms = 0, last = getTimestampMs(), entered = false }
        return true
    end
    if not def.bumpType then
        return false
    end
    npc:setBumpType(def.bumpType)
    pcall(npc.setBumpDone, npc, false)
    npc:setVariable("BumpAnimFinished", false)
    return true
end

local function play(npc, def)
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if kind then
        local ok, done = call(kind, "react", npc, def)
        if ok and done then
            return true
        end
    end
    return playDefault(npc, def)
end

function api.playNpcReaction(npc, id)
    local def = reactions[id]
    if not def or not npc or npc:isDead() or npc:isOnFloor() then
        return false
    end
    reacting[npc] = { id = id, untilMs = getTimestampMs() + def.ms }
    local played = play(npc, def)
    if isServer() and playerBodied(npc) and def.hitReaction then
        sendServerCommand("StyleFramework", "npcReaction", { id = npc:getOnlineID(), reaction = id })
        played = true
    end
    if SF.trace then
        if SF.trace then
            print("[StyleFramework] npc_reaction id=" .. id .. " npc=" .. tostring(SF.npcId(npc)) .. " played=" ..
                tostring(played))
        end
    end
    return played
end

local function onTick()
    if runningCount == 0 then
        return
    end
    local now = getTimestampMs()
    for npc, run in pairs(running) do
        run.ms, run.last = run.ms + math.min(now - run.last, TICK_CAP_MS), now
        run.entered = run.entered or npc:getActionStateName() == "hitreaction"
        local def = reactions[run.id]
        local reaction = npc:getHitReaction()
        if not def or reaction ~= def.hitReaction then
            ended(npc, (reaction == nil or reaction == "") and "played" or "replaced", run)
        elseif npc:isDead() or run.ms >= def.ms + BACKSTOP_EXTRA_MS then
            npc:setHitReaction("")
            ended(npc, "stuck", run)
        end
    end
end

-- A client plays a survivor's reaction the server relayed.
local function onServerCommand(module, command, args)
    if module ~= "StyleFramework" or command ~= "npcReaction" or type(args) ~= "table"
            or type(args.id) ~= "number" or not reactions[args.reaction] then
        return
    end
    SF.forEachNpc(function(npc)
        local def = reactions[args.reaction]
        reacting[npc] = { id = def.id, untilMs = getTimestampMs() + def.ms }
        playDefault(npc, def)
    end, function(body)
        return body:getOnlineID() == args.id
    end)
end

internal.onTick = onTick
internal.onServerCommand = onServerCommand

-- Finding and healing ---------------------------------------------------------------------------------------------

-- The squared distance from (x, y) to o when o is a living character that's within bestD and that wants accepts;
-- else nil.
local function nearerCharacter(o, x, y, bestD, wants)
    if o and instanceof(o, "IsoGameCharacter") and not o:isDead() then
        local dx, dy = o:getX() - x, o:getY() - y
        local d = dx * dx + dy * dy
        if d <= bestD and (not wants or wants(o)) then
            return d
        end
    end
    return nil
end

-- The squares' moving objects catch every kind of body: zombies, survivors, players, and an NPC mod's player bodies.
function api.characterAt(x, y, z, radius, wants)
    local cell = getCell()
    if not cell or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    radius = tonumber(radius) or 0.75
    z = math.floor(tonumber(z) or 0)
    local best, bestD = nil, radius * radius
    local reach = math.ceil(radius)
    for sx = math.floor(x) - reach, math.floor(x) + reach do
        for sy = math.floor(y) - reach, math.floor(y) + reach do
            local square = cell:getGridSquare(sx, sy, z)
            local objects = square and square:getMovingObjects()
            for i = 0, (objects and objects:size() or 0) - 1 do
                local o = objects:get(i)
                local d = nearerCharacter(o, x, y, bestD, wants)
                if d then
                    best, bestD = o, d
                end
            end
        end
    end
    return best
end

function api.healNpc(npc, share)
    if not npc or npc:isDead() then
        return false, "not_needed"
    end
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if not kind or type(kind.heal) ~= "function" then
        return false, "no_heal"
    end
    share = math.max(0, math.min(tonumber(share) or 0, 1))
    local ok, result = call(kind, "heal", npc, share)
    if not ok then
        return false, "failed"
    end
    if result == nil then
        return false, "no_heal"
    end
    if type(result) ~= "table" then
        return false, tostring(result)
    end
    if SF.trace then
        print("[StyleFramework] npc_healed mod=" .. kindId .. " share=" .. string.format("%.2f", share))
    end
    return true, result
end

function api.showNpcHeal(npc, result)
    local kindId = npc and SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if kind then
        call(kind, "healShown", npc, result or {})
    end
end

-- The default: an NPC with the game's body damage (survivors, player bodies) is hurt like a player.
local function bodyDamage(npc, attacker, share)
    local damage = npc.getBodyDamage and npc:getBodyDamage()
    if not damage then
        return nil
    end
    damage:ReduceGeneralHealth(share * 100)
    if attacker then
        pcall(npc.setAttackedBy, npc, attacker)
    end
    if damage:getOverallBodyHealth() <= 0 and not npc:isDead() then
        npc:Kill(attacker)
    end
    return {}
end

-- A player's share, as NPC Damage from Players scales it.
local function scaled(share, attacker)
    return math.max(0, math.min((tonumber(share) or 0) * SF.npcDamageScale(attacker), 1))
end

function api.npcWouldDie(npc, attacker, share)
    if not npc or npc:isDead() or not SF.isNpc(npc) then return false end
    share = scaled(share, attacker)
    return share > 0 and share >= SF.npcHealthShare(npc)
end

-- Both credit a player with the strike and the kill (SF.creditHit, SF_Credit.lua).
function api.killNpc(npc, attacker, opts)
    if not npc or npc:isDead() or not SF.isNpc(npc) then return false end
    Npcs.callKind(npc, "damage", npc, attacker, 1)
    if not npc:isDead() then npc:Kill(attacker) end
    if SF.trace then
        print("[StyleFramework] npc_killed mod=" .. tostring(SF.npcKind(npc)))
    end
    if SF.creditHit then SF.creditHit(attacker, npc, true, opts) end
    return npc:isDead()
end

local damageNpc

function api.damageNpc(npc, attacker, share, opts)
    local ok, result = damageNpc(npc, attacker, share)
    if ok and SF.creditHit then SF.creditHit(attacker, npc, npc:isDead(), opts) end
    return ok, result
end

damageNpc = function(npc, attacker, share)
    if not npc or npc:isDead() then
        return false, "dead"
    end
    share = scaled(share, attacker)
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if not kind then
        return false, "not_npc"
    end
    local ok, result = call(kind, "damage", npc, attacker, share)
    if ok and type(result) == "table" then
        if SF.trace then
            print("[StyleFramework] npc_damaged mod=" .. kindId .. " share=" .. string.format("%.2f", share))
        end
        return true, result
    end
    local okBody, body = pcall(bodyDamage, npc, attacker, share)
    if okBody and body then
        if SF.trace then
            print("[StyleFramework] npc_damaged mod=" .. kindId .. " share=" .. string.format("%.2f", share)
                .. " via=body")
        end
        return true, body
    end
    return false, okBody and "no_damage" or "failed"
end

function api.showNpcDamage(npc, result)
    local kindId = npc and SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if kind then
        call(kind, "damageShown", npc, result or {})
    end
end

local function cursorOnFloor(character, mx, my, floorZ, wants, checkLine)
    local cx = checkLine and character.getX and character:getX() or nil
    local cy = checkLine and character.getY and character:getY() or nil
    local z0 = math.floor(character:getZ())
    local best, bestD = nil, nil
    for _, height in ipairs(SF.CURSOR_HEIGHTS) do
        local ok, wx, wy = pcall(ISCoordConversion.ToWorld, mx, my, floorZ + height)
        if ok and wx and wy then
            local found = SF.characterAt(wx, wy, floorZ, SF.CURSOR_REACH, function(o)
                if o == character or (wants and not wants(o)) then
                    return false
                end
                if checkLine and cx and cy and SF.clearLine
                        and not SF.clearLine(cx, cy, o:getX(), o:getY(), z0, floorZ) then
                    return false
                end
                return true
            end)
            if found then
                local d = (found:getX() - wx) ^ 2 + (found:getY() - wy) ^ 2
                if not bestD or d < bestD then
                    best, bestD = found, d
                end
            end
        end
    end
    return best
end

function api.characterUnderCursor(character, wants, opts)
    if not character or not ISCoordConversion or not getMouseXScaled then
        return nil
    end
    local z0 = math.floor(character:getZ())
    local mx, my = getMouseXScaled(), getMouseYScaled()
    -- Same floor always wins when a character is directly under the cursor.
    local same = cursorOnFloor(character, mx, my, z0, wants, false)
    if same or (opts and opts.sameFloorOnly) then
        return same
    end
    local maxDelta = tonumber(opts and opts.maxFloorDelta) or SF.MAX_FLOOR_REACH or 3
    for delta = 1, maxDelta do
        for _, sign in ipairs({ -1, 1 }) do
            local found = cursorOnFloor(character, mx, my, z0 + sign * delta, wants, true)
            if found then
                return found
            end
        end
    end
    return nil
end

-- Hostility, target discovery, and normalized health for NPC ability brains (SF_NpcAbilities.lua).
function api.npcHostile(npc, other)
    if not npc or not other or npc == other then
        return false
    end
    if other.isDead and other:isDead() then
        return false
    end
    local ok, ans = Npcs.callKind(npc, "hostile", npc, other)
    if ok and type(ans) == "boolean" then
        return ans
    end
    -- Default fallback: regular zombies (non-NPC) and anyone currently attacking this NPC are hostile.
    if instanceof(other, "IsoZombie") and not SF.isNpc(other) then
        return true
    end
    if npc.getAttackedBy and npc:getAttackedBy() == other then
        return true
    end
    if other.getAttackedBy and other:getAttackedBy() == npc then
        return true
    end
    return false
end

function api.npcHealthShare(npc)
    if not npc then return 1 end
    local ok, share = Npcs.callKind(npc, "healthShare", npc)
    if ok and type(share) == "number" then
        return math.max(0, math.min(1, share))
    end
    if npc.getBodyDamage then
        local bd = npc:getBodyDamage()
        if bd and bd.getOverallBodyHealth then
            local oh = tonumber(bd:getOverallBodyHealth())
            if oh then return math.max(0, math.min(1, oh / 100)) end
        end
    end
    if npc.getHealth then
        local h = tonumber(npc:getHealth())
        if h then return math.max(0, math.min(1, h)) end
    end
    return 1
end

function api.npcTarget(npc, maxRange, allowPlayers)
    if not npc or (npc.isDead and npc:isDead()) then return nil end
    local range = tonumber(maxRange) or 10
    local rangeSq = range * range
    local x, y, z = npc:getX(), npc:getY(), math.floor(npc:getZ())

    local function eligible(other)
        if not other or other == npc or (other.isDead and other:isDead()) then return false end
        if allowPlayers == false and SF.isRealPlayer(other) then return false end
        if math.floor(other:getZ()) ~= z then return false end
        local dx, dy = other:getX() - x, other:getY() - y
        if dx * dx + dy * dy > rangeSq then return false end
        if not SF.npcHostile(npc, other) then return false end
        if SF.clearLine and not SF.clearLine(x, y, other:getX(), other:getY(), z) then return false end
        return true
    end

    local ok, direct = Npcs.callKind(npc, "target", npc)
    if ok and eligible(direct) then
        return direct
    end

    local best, bestD = nil, rangeSq + 1
    local function consider(other)
        if not eligible(other) then return end
        local dx, dy = other:getX() - x, other:getY() - y
        local d = dx * dx + dy * dy
        if d < bestD then
            best, bestD = other, d
        end
    end

    SF.forEachBody(consider)
    if allowPlayers ~= false then
        if getOnlinePlayers then
            local players = getOnlinePlayers()
            for i = 0, (players and players:size() or 0) - 1 do
                consider(players:get(i))
            end
        end
        if getNumActivePlayers and getSpecificPlayer then
            for i = 0, getNumActivePlayers() - 1 do
                consider(getSpecificPlayer(i))
            end
        end
    end
    return best
end

-- Puts the functions above on sf (and sf's Npcs, deps.Npcs), with fresh state, and joins the tick and the relay to
-- their events. deps: { Npcs = SF._Npcs, Combat = SF._Combat, call = SF_Npcs.lua's call(kind, field, ...) }.
function Reactions.setup(sf, deps)
    SF, Npcs, Combat, call = sf, deps.Npcs, deps.Combat, deps.call
    reactions, endListeners = {}, {}
    reacting = setmetatable({}, { __mode = "k" })
    running, runningCount = {}, 0
    for name, fn in pairs(api) do
        SF[name] = fn
    end
    for name, fn in pairs(internal) do
        Npcs[name] = fn
    end
    -- A character's body stands up from its feet: the mouse over its chest is over a floor point up-screen of its
    -- feet. So the cursor is read at several heights above the floor (ToWorld takes a height), and a character whose
    -- feet are near the point at any of them is under the cursor. Heights in floors (a character is about 0.6 of
    -- one tall).
    SF.CURSOR_HEIGHTS = { 0, 0.15, 0.3, 0.45, 0.6 }
    SF.CURSOR_REACH = 0.55 -- tiles from that point to a character's feet
    if Events and Events.OnTick then
        Events.OnTick.Add(onTick)
    end
    if Events and Events.OnServerCommand then
        Events.OnServerCommand.Add(onServerCommand)
    end
end

return Reactions
