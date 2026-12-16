-- Powers: what abilities that reach out into the world share (Awakened's spells, Photon Sword's powers): who is in
-- an area, pushing and knocking down, and timed statuses, the same for zombies and every NPC mod's NPCs.
--
--   local SF = require "StyleFramework/SF_Powers"
--
-- Who:
--   SF.isMindless(character)         a zombie that isn't an NPC: nothing left for a power of the mind to work on
--   SF.clearLine(x0, y0, x1, y1, z)  whether nothing stops a straight line on floor z (SF.edgeBlocks: walls, tall
--                                    fences, closed doors and windows; it goes over low fences and walls)
--   SF.charactersInArea(x, y, z, radius, opts)  the living characters (zombies, NPCs, players) within radius tiles,
--                                    nearest first. opts (all optional):
--       except = character           never this one (the caster)
--       cone = { dx, dy, degrees }   only those within degrees (full width) of the way (dx, dy)
--       sight = false                also those behind a wall (default: a clear line from (x, y) to each)
--       mindful = true               never the mindless (a power of the mind)
--       players = false              never real players
--       wants = function(c) end      any other test
--       max = n                      at most n
--
-- Moving them (where the world is kept: the server, or single player):
--   SF.push(target, fromX, fromY, tiles, speed, done)  slides it away from (fromX, fromY) for `tiles` at `speed`
--                                    tiles a second (default SF.PUSH_SPEED), by time, stopping at anything in the way;
--                                    done(target), if given, once it stops
--   SF.pushDown(target, fromX, fromY, tiles, attacker, speed)  a push, then a knockDown once it has landed (a body
--                                    knocked down mid-push is carried by its fall, not the push)
--   SF.knockDown(target, attacker)   knocks it off its feet: its NPC kind's knockDown, else a zombie body's
--                                    knockDown, a survivor or player body's fall (the game's BumpFall)
--   SF.disarm(target, by)            takes what it holds in its main hand out of its hands (and its inventory)
--                                    and returns that item (nil: nothing held, or its mod refused). Then, on every
--                                    client, SF.showDisarm(target, by, item) for a mod that keeps its own copy
--
-- Statuses, timed (where the world is kept):
--   SF.applyStatus(target, name, ms, source)  ok, or false and why ("mindless", "unknown", "refused")
--   SF.hasStatus(target, name)       SF.clearStatus(target, name)
--   SF.bodyToken(target), SF.sameBody(target, token)  who a body is now, and whether it still is: false once it has
--                                    left the world or the game has handed the body to someone else (pooled zombies)
--   SF.forgetCharacter(target)       its statuses ended and pushes dropped: call it before removing a body (the
--                                    game pools zombie bodies; one removed comes back as someone else). A body that
--                                    leaves the world or comes back as someone else is dropped by itself too
--   "frozen"  can't move or attack: a zombie body is the game's "useless" zombie, loses its target and is held where
--             it stands; a survivor or player body is held where it stands and kept from attacking
--   "calm"    (mind) an NPC stops fighting: its kind's way (Bandits: not hostile); for every kind, its hits do
--             nothing while it lasts (a Style Framework hit guard), and a zombie-bodied NPC drops its target
--   "fleeing" (mind) an NPC runs from `source`: its kind's way (Bandits: a run away); otherwise as calm, and a
--             zombie-bodied NPC is walked away from the source
--   "unaware" a zombie loses track of `source`, and only of them, each time it finds them (zombies only: for an NPC use
--             calm)
--   A status of the mind never takes on the mindless.
--
-- Places and things:
--   SF.reachPoint(x0, y0, x1, y1, z, opts)  the farthest point toward (x1, y1) a body could stand, stopping before
--                                    anything in the way (opts.hop: fences and low walls don't stop it; opts.gap:
--                                    empty air / floor gaps may be crossed without landing in them); x, y, or
--                                    nil when not even a step is clear
--   SF.validCrossFloorLanding(cx, cy, cz, lx, ly, lz, range)  whether (lx, ly, lz) is a valid cross-floor landing
--                                    from (cx, cy, cz) within range and SF.MAX_FLOOR_REACH (free solid floor, open
--                                    headroom/drop column, clear horizontal airspace)
--   SF.crossFloorAim(character, point, range)  resolves a cross-floor landing (x, y, z) under the cursor or point,
--                                    false when an explicit cross-floor target is blocked, or nil to stay on cz
--   SF.floorItemNear(x, y, z, maxWeight)   the floor item (its world object) nearest a point within a tile
--   SF.floorItemById(x, y, z, id)    the floor item with this item id near a point
--   SF.takeFloorItem(character, w)   moves a floor item into the character's inventory (synced); the item
--   SF.corpsesInArea(x, y, z, radius, opts)  the corpses (IsoDeadBody) lying within radius tiles on floor z, nearest
--                                    first. opts: sight = false (also behind a wall), wants = function(body) end,
--                                    max = n
--   SF.corpseId(body)                the corpse's id, the same on the server and every client (nil if none)
--   SF.corpseById(x, y, z, id, within)  the corpse with that id within `within` tiles (default 1.5) of a point
--   SF.removeCorpse(body)            (where the world is kept) takes the corpse out of the world, synced as the
--                                    game's own burying does; true when it went
--   SF.damageCharacter(attacker, c, zombieDamage, npcShare, opts)  a zombie loses health (the kill is the
--                                    attacker's), an NPC a share of its own (SF.damageNpc); ok, and for an NPC the
--                                    result to pass to SF.showNpcDamage on every client. A player is credited with
--                                    the strike and the kill (SF.creditHit, SF_Credit.lua; opts as it takes)
--
-- An NPC kind (SF.registerNpcKind) may add, for its NPCs:
--   knockDown(npc, attacker)          true when it knocked it down its own way
--   status(npc, name, on, ms, source) true when it applied (on) or ended (not on) a status its own way; a kind
--                                     without it gets the defaults above (none for calm and fleeing)
--   disarm(npc, by)                   the item it took from the NPC its own way, false to refuse, nil for the default
--   disarmShown(npc, by, fullType)    on every client after a disarm (fullType: what was taken)
--
-- Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Npcs"
require "StyleFramework/SF_Environment"
local Statuses = require "StyleFramework/SF_Statuses"
require "StyleFramework/SF_Credit"
local Npcs = SF._Npcs

local Powers = {}
SF._Powers = Powers

SF.PUSH_SPEED = 6 -- tiles a second
Powers.MAX_STEP = 0.4 -- tiles a push moves in one tick at most, so a hitch never carries a body past a wall
Powers.LINE_STEP = 0.25

Powers.FLEE_EVERY_MS = 1000
Powers.FLEE_TILES = 8

local function log(event, fields)
    local parts = { "[StyleFramework] " .. event }
    for k, v in pairs(fields or {}) do
        parts[#parts + 1] = k .. "=" .. tostring(v)
    end
    print(table.concat(parts, " "))
end

function SF.isMindless(character)
    return character ~= nil and instanceof(character, "IsoZombie") and not SF.isNpc(character)
end

-- Who --------------------------------------------------------------------------------------------------------------

SF.MAX_FLOOR_REACH = 3 -- floors above or below the caster that multi-floor aiming and 3D LOS may span

-- Whether a grid square has a solid floor/ceiling separating its Z-level from Z - 1.
function SF.floorBlocks(square)
    if not square then
        return false
    end
    if square.TreatAsSolidFloor and square:TreatAsSolidFloor() then
        return true
    end
    if IsoFlagType and IsoFlagType.solidfloor and square.Is and square:Is(IsoFlagType.solidfloor) then
        return true
    end
    return false
end

local function verticalBlocked(cell, x, y, fromZ, toZ)
    if fromZ == toZ then
        return false
    end
    local step = toZ > fromZ and 1 or -1
    local cur = fromZ
    while cur ~= toZ do
        local nextZ = cur + step
        local upper = nextZ > cur and nextZ or cur
        if SF.floorBlocks(cell:getGridSquare(x, y, upper)) then
            return true
        end
        cur = nextZ
    end
    return false
end

function SF.clearLine(x0, y0, x1, y1, z0, z1)
    local cell = getCell and getCell()
    if not cell or not cell.getGridSquare then
        return false
    end
    z0 = math.floor(z0)
    z1 = z1 ~= nil and math.floor(z1) or z0
    if math.abs(z1 - z0) > SF.MAX_FLOOR_REACH then
        return false
    end
    local dx, dy = x1 - x0, y1 - y0
    local length = math.sqrt(dx * dx + dy * dy)
    local square = cell:getGridSquare(math.floor(x0), math.floor(y0), z0)
    if not square then
        return false
    end
    if length < 0.01 then
        if z0 == z1 then
            return true
        end
        return not verticalBlocked(cell, math.floor(x0), math.floor(y0), z0, z1)
            and cell:getGridSquare(math.floor(x0), math.floor(y0), z1) ~= nil
    end
    local ux, uy = dx / length, dy / length
    local curZ = z0
    local travelled = 0
    while travelled < length do
        travelled = math.min(travelled + Powers.LINE_STEP, length)
        local nx, ny = x0 + ux * travelled, y0 + uy * travelled
        local nextZ = z0 == z1 and z0 or math.floor(z0 + 0.5 + (z1 - z0) * (travelled / length))
        if nextZ ~= curZ then
            if verticalBlocked(cell, math.floor(nx), math.floor(ny), curZ, nextZ) then
                return false
            end
            curZ = nextZ
            square = cell:getGridSquare(math.floor(nx), math.floor(ny), curZ)
            if not square then
                return false
            end
        end
        local next = cell:getGridSquare(math.floor(nx), math.floor(ny), curZ)
        if not next then
            return false
        end
        if next ~= square then
            local mx, my = math.floor(nx) - square:getX(), math.floor(ny) - square:getY()
            local stepX = mx ~= 0 and cell:getGridSquare(square:getX() + mx, square:getY(), curZ) or nil
            if mx ~= 0 and (not stepX or SF.edgeBlocks(square, stepX, mx, 0)) then
                return false
            end
            local from = stepX or square
            if my ~= 0 and SF.edgeBlocks(from, next, 0, my) then
                return false
            end
            square = next
        end
    end
    if curZ ~= z1 then
        if verticalBlocked(cell, math.floor(x1), math.floor(y1), curZ, z1) then
            return false
        end
        if not cell:getGridSquare(math.floor(x1), math.floor(y1), z1) then
            return false
        end
    end
    return true
end

local function inCone(cone, dx, dy, d)
    if not cone or d < 0.01 then
        return true
    end
    local cl = math.sqrt(cone[1] * cone[1] + cone[2] * cone[2])
    if cl < 0.01 then
        return true
    end
    local cos = (dx * cone[1] + dy * cone[2]) / (d * cl)
    return cos >= math.cos(math.rad((cone[3] or 90) / 2))
end

-- Whether o, at (dx, dy) and d from the area's centre, is one the area's opts want (and in sight unless not asked).
local function wanted(area, o, dx, dy, d)
    local opts = area.opts
    local oz = o.getZ and math.floor(o:getZ()) or area.z
    return d <= area.radius and inCone(opts.cone, dx, dy, d)
        and not (opts.mindful and SF.isMindless(o))
        and not (opts.players == false and SF.isRealPlayer(o))
        and not (opts.players == false and opts.companions ~= true and not SF.mayHitAnimal(opts.except, o))
        and (not opts.wants or opts.wants(o))
        and (opts.sight == false or SF.clearLine(area.x, area.y, o:getX(), o:getY(), area.z, oz))
end

-- Adds the living characters on square (each once, never opts.except) that the area wants to area.found.
local function scanSquare(area, square)
    local opts, seen, found = area.opts, area.seen, area.found
    local objects = square and square:getMovingObjects()
    for i = 0, (objects and objects:size() or 0) - 1 do
        local o = objects:get(i)
        if o and not seen[o] and instanceof(o, "IsoGameCharacter") and o ~= opts.except and not o:isDead() then
            seen[o] = true
            local dx, dy = o:getX() - area.x, o:getY() - area.y
            local d = math.sqrt(dx * dx + dy * dy)
            if wanted(area, o, dx, dy, d) then
                found[#found + 1] = { c = o, d = d }
            end
        end
    end
end

function SF.charactersInArea(x, y, z, radius, opts)
    opts = opts or {}
    local found = {}
    local cell = getCell()
    z = math.floor(z)
    local floors = math.max(0, math.min(tonumber(opts.floors) or 0, SF.MAX_FLOOR_REACH))
    local area = { x = x, y = y, z = z, radius = radius, opts = opts, found = found, seen = {} }
    for fz = z - floors, z + floors do
        for sx = math.floor(x - radius), math.floor(x + radius) do
            for sy = math.floor(y - radius), math.floor(y + radius) do
                scanSquare(area, cell:getGridSquare(sx, sy, fz))
            end
        end
    end
    table.sort(found, function(a, b) return a.d < b.d end)
    local list = {}
    for i = 1, math.min(#found, opts.max or #found) do
        list[i] = found[i].c
    end
    return list
end

-- Pushing ------------------------------------------------------------------------------------------------------------

local pushes = {}

-- The game pools zombie bodies: a removed one is handed out again (to a new zombie, or another mod's NPC). A push or
-- status kept on a body that has left the world, or come back as someone else, would move or hold whoever it is now.
-- Reuse keeps the body's mod data table but wipes it (IsoZombie.resetForReuse, 42.21), so the table alone can't tell:
-- a stamp written into it can, as the wipe takes the stamp too.
local STAMP = "SF_body"
local stamps = 0

-- A token for who target is now (nil when it has no mod data): give it to SF.sameBody later.
function SF.bodyToken(target)
    local ok, md = pcall(function() return target:getModData() end)
    if not ok or not md then return nil end
    if md[STAMP] == nil then
        stamps = stamps + 1
        md[STAMP] = tostring(getTimestampMs()) .. ":" .. stamps
    end
    return { md = md, stamp = md[STAMP] }
end

-- Whether target is still the character token was taken from: in the world, and not a reused body.
function SF.sameBody(target, token)
    if not target then return false end
    if target.isExistInTheWorld and not target:isExistInTheWorld() then
        return false
    end
    if token == nil then return true end
    local ok, md = pcall(function() return target:getModData() end)
    return ok and md == token.md and md[STAMP] == token.stamp
end

local sameBody = SF.sameBody
Powers.sameBody = sameBody
local bodyData = SF.bodyToken


function SF.push(target, fromX, fromY, tiles, speed, done)
    if not target or target:isDead() or not tiles or tiles <= 0 then
        return false
    end
    local dx, dy = target:getX() - fromX, target:getY() - fromY
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.01 then
        return false
    end
    pushes[#pushes + 1] = { target = target, ux = dx / length, uy = dy / length, left = tiles,
        speed = speed or SF.PUSH_SPEED, last = getTimestampMs(), done = done, md = bodyData(target) }
    return true
end

function SF.pushDown(target, fromX, fromY, tiles, attacker, speed)
    local down = function(t) SF.knockDown(t, attacker) end
    if not SF.push(target, fromX, fromY, tiles, speed, down) then
        return SF.knockDown(target, attacker)
    end
    return true
end

local function pushStep(push)
    local t = push.target
    if t:isDead() or not sameBody(t, push.md) then
        push.gone = true
        return false
    end
    local now = getTimestampMs()
    local step = math.min(push.left, push.speed * (now - push.last) / 1000, Powers.MAX_STEP)
    push.last = now
    if step <= 0 then
        return true
    end
    local x, y, z = t:getX() + push.ux * step, t:getY() + push.uy * step, t:getZ()
    local here = t:getCurrentSquare()
    local there = getCell():getGridSquare(math.floor(x), math.floor(y), math.floor(z))
    if not there or not here then
        return false
    end
    if there ~= here and (here:isBlockedTo(there) or not there:isFree(false)) then
        return false
    end
    t:setX(x)
    t:setY(y)
    push.left = push.left - step
    return push.left > 1e-4
end

function Powers.pushTick()
    for i = #pushes, 1, -1 do
        local push = pushes[i]
        local ok, more = pcall(pushStep, push)
        if not ok or not more then
            table.remove(pushes, i)
            if push.done and not push.gone and not push.target:isDead() then pcall(push.done, push.target) end
        end
    end
end

function Powers.pushing()
    return #pushes
end

function SF.knockDown(target, attacker)
    if not target or target:isDead() then
        return false
    end
    local ok, done = Npcs.callKind(target, "knockDown", target, attacker)
    if ok and done then
        return true
    end
    if instanceof(target, "IsoZombie") then
        target:knockDown(false)
        return true
    end
    if SF.isAnimal(target) then
        return false
    end
    -- A survivor or player body: the game's own fall (as its debug menu knocks a player down).
    target:setBumpType("stagger")
    target:setVariable("BumpDone", false)
    target:setVariable("BumpFall", true)
    target:setVariable("BumpFallType", "pushedFront")
    return true
end

function SF.disarm(target, by)
    if not target or target:isDead() then
        return nil
    end
    local ok, item = Npcs.callKind(target, "disarm", target, by)
    if ok and item == false then
        return nil
    end
    if not (ok and item) then
        item = target:getPrimaryHandItem()
        if not item then
            return nil
        end
        if target:getSecondaryHandItem() == item then
            target:setSecondaryHandItem(nil)
        end
        target:setPrimaryHandItem(nil)
    end
    local inventory = target.getInventory and target:getInventory()
    if inventory and inventory:contains(item) then
        inventory:Remove(item)
    end
    log("disarmed", { item = item:getFullType(), npc = SF.npcKind(target) or "-" })
    return item
end

function SF.showDisarm(target, by, fullType)
    if target then
        Npcs.callKind(target, "disarmShown", target, by, fullType)
    end
end

-- Statuses -----------------------------------------------------------------------------------------------------------

-- SF_Statuses.lua: setup defines SF.applyStatus, SF.hasStatus, SF.forgetCharacter, SF.clearStatus,
-- Powers.statusTick, Powers.pacified and Powers.pacifiedGuard, and adds the "sf_pacified" hit guard.
Statuses.setup(SF, { Powers = Powers, Npcs = Npcs, log = log, sameBody = sameBody, bodyData = bodyData,
    pushes = pushes })

-- Places and things ---------------------------------------------------------------------------------------------------

-- Whether an edge from a to b (ex, ey) stops a body: what stops a shot does, and unless walk.opts.hop, the low fences
-- and walls a shot goes over.
local function edgeStops(walk, a, b, ex, ey)
    if not walk.opts.hop and a:isBlockedTo(b) then return true end
    return SF.edgeBlocks(a, b, ex, ey)
end

-- Whether a body is stopped stepping from square into next (the square of (nx, ny)): the x edge, then the y edge.
local function crossingStops(walk, square, next, nx, ny)
    local mx, my = math.floor(nx) - square:getX(), math.floor(ny) - square:getY()
    local stepX = mx ~= 0 and walk.cell:getGridSquare(square:getX() + mx, square:getY(), walk.z) or nil
    if mx ~= 0 and (not stepX or edgeStops(walk, square, stepX, mx, 0)) then
        return true
    end
    return my ~= 0 and edgeStops(walk, stepX or square, next, 0, my)
end

-- Whether a tile entered from empty air (prevSq == nil) has a full-height wall on the side we crossed.
local function airEntryBlocked(sq, mx, my)
    if not (sq and sq.Is and IsoFlagType) then return false end
    if my > 0 and IsoFlagType.WallN and sq:Is(IsoFlagType.WallN)
            and not (IsoFlagType.HoppableN and sq:Is(IsoFlagType.HoppableN)) then
        return true
    end
    if mx > 0 and IsoFlagType.WallW and sq:Is(IsoFlagType.WallW)
            and not (IsoFlagType.HoppableW and sq:Is(IsoFlagType.HoppableW)) then
        return true
    end
    return false
end

-- Edge check for gap-crossing movement: empty air (nil) is passable, solid walls on entered squares still block.
local function gapCrossingStops(walk, prevX, prevY, prevSq, sx, sy, nextSq)
    local mx, my = sx - prevX, sy - prevY
    if mx ~= 0 then
        local stepX = walk.cell:getGridSquare(prevX + mx, prevY, walk.z)
        if prevSq and stepX and edgeStops(walk, prevSq, stepX, mx, 0) then return true end
        if not prevSq and stepX and airEntryBlocked(stepX, mx, 0) then return true end
        if my ~= 0 then
            if stepX and nextSq and edgeStops(walk, stepX, nextSq, 0, my) then return true end
            if not stepX and nextSq and airEntryBlocked(nextSq, 0, my) then return true end
        end
    elseif my ~= 0 then
        if prevSq and nextSq and edgeStops(walk, prevSq, nextSq, 0, my) then return true end
        if not prevSq and nextSq and airEntryBlocked(nextSq, 0, my) then return true end
    end
    return false
end

function SF.reachPoint(x0, y0, x1, y1, z, opts)
    opts = opts or {}
    local cell = getCell()
    local dx, dy = x1 - x0, y1 - y0
    local length = math.sqrt(dx * dx + dy * dy)
    local square = cell:getGridSquare(math.floor(x0), math.floor(y0), z)
    if not square or length < 0.01 then
        return nil
    end
    local startSquare = square
    local walk = { cell = cell, z = z, opts = opts }
    local ux, uy = dx / length, dy / length
    local bestX, bestY = nil, nil
    local prevX, prevY = math.floor(x0), math.floor(y0)
    local prevSq = square
    local travelled = 0
    while travelled < length do
        travelled = math.min(travelled + Powers.LINE_STEP, length)
        local nx, ny = x0 + ux * travelled, y0 + uy * travelled
        local sx, sy = math.floor(nx), math.floor(ny)
        local next = cell:getGridSquare(sx, sy, z)
        local air = (next == nil) or (z > 0 and not SF.floorBlocks(next))
        if air then
            if not opts.gap then
                break
            end
            if (sx ~= prevX or sy ~= prevY) and gapCrossingStops(walk, prevX, prevY, prevSq, sx, sy, next) then
                break
            end
            prevX, prevY, prevSq = sx, sy, next
        else
            if not next:isFree(next ~= startSquare) then
                break
            end
            if sx ~= prevX or sy ~= prevY then
                if opts.gap then
                    if gapCrossingStops(walk, prevX, prevY, prevSq, sx, sy, next) then
                        break
                    end
                elseif crossingStops(walk, square, next, nx, ny) then
                    break
                end
                square = next
                prevX, prevY, prevSq = sx, sy, next
            end
            bestX, bestY = nx, ny
        end
    end
    return bestX, bestY
end

-- Whether the horizontal airspace at floor z from (x0, y0) to (x1, y1) is free of full-height walls.
-- Empty air squares (nil) are passable in mid-air; low parapets/fences are hopped over via SF.edgeBlocks.
local function clearAirPath(cell, x0, y0, x1, y1, z)
    local dx, dy = x1 - x0, y1 - y0
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 0.01 then return true end
    local ux, uy = dx / length, dy / length
    local prevX, prevY = math.floor(x0), math.floor(y0)
    local prevSq = cell:getGridSquare(prevX, prevY, z)
    local travelled = 0
    while travelled < length do
        travelled = math.min(travelled + Powers.LINE_STEP, length)
        local nx, ny = x0 + ux * travelled, y0 + uy * travelled
        local sx, sy = math.floor(nx), math.floor(ny)
        if sx ~= prevX or sy ~= prevY then
            local nextSq = cell:getGridSquare(sx, sy, z)
            local mx, my = sx - prevX, sy - prevY
            if mx ~= 0 then
                local stepX = cell:getGridSquare(prevX + mx, prevY, z)
                if prevSq and stepX and SF.edgeBlocks and SF.edgeBlocks(prevSq, stepX, mx, 0) then return false end
                if not prevSq and stepX and airEntryBlocked(stepX, mx, 0) then return false end
                if my ~= 0 then
                    if stepX and nextSq and SF.edgeBlocks and SF.edgeBlocks(stepX, nextSq, 0, my) then return false end
                    if not stepX and nextSq and airEntryBlocked(nextSq, 0, my) then return false end
                end
            elseif my ~= 0 then
                if prevSq and nextSq and SF.edgeBlocks and SF.edgeBlocks(prevSq, nextSq, 0, my) then return false end
                if not prevSq and nextSq and airEntryBlocked(nextSq, 0, my) then return false end
            end
            prevX, prevY, prevSq = sx, sy, nextSq
        end
    end
    return true
end

function SF.validCrossFloorLanding(cx, cy, cz, lx, ly, lz, range)
    local maxDelta = SF.MAX_FLOOR_REACH or 3
    if lz == cz or math.abs(lz - cz) > maxDelta then return false end
    local dx, dy = lx - cx, ly - cy
    if dx * dx + dy * dy > range * range then return false end
    local cell = getCell and getCell()
    if not cell or not cell.getGridSquare then return false end
    local sq = cell:getGridSquare(math.floor(lx), math.floor(ly), lz)
    if not sq or not sq:isFree(true) then return false end
    if lz ~= 0 and not SF.floorBlocks(sq) then return false end
    if lz > cz then
        local sx, sy = math.floor(cx), math.floor(cy)
        for fz = cz + 1, lz do
            if SF.floorBlocks(cell:getGridSquare(sx, sy, fz)) then return false end
        end
        return clearAirPath(cell, cx, cy, lx, ly, lz)
    else
        local tx, ty = math.floor(lx), math.floor(ly)
        for fz = lz + 1, cz do
            if SF.floorBlocks(cell:getGridSquare(tx, ty, fz)) then return false end
        end
        return clearAirPath(cell, cx, cy, lx, ly, cz)
    end
end

local function clampToRange(cx, cy, tx, ty, range)
    local dx, dy = tx - cx, ty - cy
    local l = math.sqrt(dx * dx + dy * dy)
    if l > range then
        return cx + dx / l * range, cy + dy / l * range
    end
    return tx, ty
end

local function upperFloorAim(character, cx, cy, cz, range)
    if not (ISCoordConversion and getMouseXScaled and getMouseYScaled) then return nil end
    if character.getJoypadBind and character:getJoypadBind() ~= -1 then return nil end
    local cell = getCell and getCell()
    if not (cell and cell.getGridSquare) then return nil end
    local mx, my = getMouseXScaled(), getMouseYScaled()
    local maxDelta = SF.MAX_FLOOR_REACH or 3
    for delta = maxDelta, 1, -1 do
        local fz = cz + delta
        local ok, ux, uy = pcall(ISCoordConversion.ToWorld, mx, my, fz)
        if ok and ux and uy then
            local rawSq = cell:getGridSquare(math.floor(ux), math.floor(uy), fz)
            if SF.floorBlocks(rawSq) then
                ux, uy = clampToRange(cx, cy, ux, uy, range)
                if SF.validCrossFloorLanding(cx, cy, cz, ux, uy, fz, range) then
                    return ux, uy, fz
                end
            end
        end
    end
    return nil
end

local function lowerFloorAim(character, cx, cy, cz, range)
    if cz <= 0 then return nil end
    if not (ISCoordConversion and getMouseXScaled and getMouseYScaled) then return nil end
    if character.getJoypadBind and character:getJoypadBind() ~= -1 then return nil end
    local cell = getCell and getCell()
    if not (cell and cell.getGridSquare) then return nil end
    local mx, my = getMouseXScaled(), getMouseYScaled()
    local okCur, curX, curY = pcall(ISCoordConversion.ToWorld, mx, my, cz)
    if okCur and curX and curY then
        local curSq = cell:getGridSquare(math.floor(curX), math.floor(curY), cz)
        if SF.floorBlocks(curSq) then return nil end
    end
    local maxDelta = SF.MAX_FLOOR_REACH or 3
    for delta = 1, maxDelta do
        local fz = cz - delta
        if fz < 0 then break end
        local ok, lx, ly = pcall(ISCoordConversion.ToWorld, mx, my, fz)
        if ok and lx and ly then
            local rawSq = cell:getGridSquare(math.floor(lx), math.floor(ly), fz)
            if rawSq and (fz == 0 or SF.floorBlocks(rawSq)) then
                lx, ly = clampToRange(cx, cy, lx, ly, range)
                if SF.validCrossFloorLanding(cx, cy, cz, lx, ly, fz, range) then
                    return lx, ly, fz
                end
            end
        end
    end
    return nil
end

function SF.crossFloorAim(character, point, range)
    local cx, cy, cz = character:getX(), character:getY(), math.floor(character:getZ())
    local tx, ty = point and point.x, point and point.y
    local tz = point and tonumber(point.z) and math.floor(tonumber(point.z)) or cz
    if point and point.target and tz ~= cz and tx and ty then
        tx, ty = clampToRange(cx, cy, tx, ty, range)
        if SF.validCrossFloorLanding(cx, cy, cz, tx, ty, tz, range) then
            return tx, ty, tz
        end
        return false
    end
    local ux, uy, uz = upperFloorAim(character, cx, cy, cz, range)
    if ux then return ux, uy, uz end
    if tz ~= cz and tx and ty then
        tx, ty = clampToRange(cx, cy, tx, ty, range)
        if SF.validCrossFloorLanding(cx, cy, cz, tx, ty, tz, range) then
            return tx, ty, tz
        end
        return false
    end
    local lx, ly, lz = lowerFloorAim(character, cx, cy, cz, range)
    if lx then return lx, ly, lz end
    return nil
end

local function floorItems(x, y, z, fn)
    local cell = getCell()
    for sx = math.floor(x) - 1, math.floor(x) + 1 do
        for sy = math.floor(y) - 1, math.floor(y) + 1 do
            local square = cell:getGridSquare(sx, sy, z)
            local list = square and square:getWorldObjects()
            for i = 0, (list and list:size() or 0) - 1 do
                local w = list:get(i)
                if w and w:getItem() then fn(w) end
            end
        end
    end
end

function SF.floorItemNear(x, y, z, maxWeight)
    local best, bestD = nil, 1.01
    floorItems(x, y, z, function(w)
        if not maxWeight or w:getItem():getActualWeight() <= maxWeight then
            local d = math.sqrt((w:getWorldPosX() - x) ^ 2 + (w:getWorldPosY() - y) ^ 2)
            if d < bestD then best, bestD = w, d end
        end
    end)
    return best
end

function SF.floorItemById(x, y, z, id)
    local found = nil
    floorItems(x, y, z, function(w)
        if not found and w:getItem():getID() == id then found = w end
    end)
    return found
end

function SF.takeFloorItem(character, w)
    local item = w:getItem()
    w:getSquare():transmitRemoveItemFromSquare(w)
    w:removeFromWorld()
    w:removeFromSquare()
    item:setWorldItem(nil)
    character:getInventory():AddItem(item)
    if isServer() then
        sendAddItemToContainer(character:getInventory(), item)
    end
    log("floor_item_taken", { item = item:getFullType() })
    return item
end

-- Corpses -----------------------------------------------------------------------------------------------------------

local function eachCorpse(square, fn)
    local list = square and square.getStaticMovingObjects and square:getStaticMovingObjects()
    for i = 0, (list and list:size() or 0) - 1 do
        local o = list:get(i)
        if o and instanceof(o, "IsoDeadBody") then fn(o) end
    end
end

function SF.corpseId(body)
    if not body or not body.getObjectIDAsLong then return nil end
    local ok, id = pcall(body.getObjectIDAsLong, body)
    return ok and tonumber(id) or nil
end

function SF.corpsesInArea(x, y, z, radius, opts)
    opts = opts or {}
    z = math.floor(z)
    local cell, found, seen = getCell(), {}, {}
    for sx = math.floor(x - radius), math.floor(x + radius) do
        for sy = math.floor(y - radius), math.floor(y + radius) do
            eachCorpse(cell:getGridSquare(sx, sy, z), function(b)
                if seen[b] then return end
                seen[b] = true
                local dx, dy = b:getX() - x, b:getY() - y
                local d = math.sqrt(dx * dx + dy * dy)
                if d > radius then return end
                if opts.wants then
                    local ok, yes = pcall(opts.wants, b)
                    if not (ok and yes) then return end
                end
                if opts.sight == false or SF.clearLine(x, y, b:getX(), b:getY(), z) then
                    found[#found + 1] = { b = b, d = d }
                end
            end)
        end
    end
    table.sort(found, function(a, b) return a.d < b.d end)
    local list = {}
    for i = 1, math.min(#found, opts.max or #found) do
        list[i] = found[i].b
    end
    return list
end

function SF.corpseById(x, y, z, id, within)
    id = tonumber(id)
    if not id then return nil end
    for _, b in ipairs(SF.corpsesInArea(x, y, z, within or 1.5, { sight = false })) do
        if SF.corpseId(b) == id then return b end
    end
    return nil
end

function SF.removeCorpse(body)
    local square = body and body.getSquare and body:getSquare()
    if not square then return false end
    square:removeCorpse(body, false)
    log("corpse_removed", { x = square:getX(), y = square:getY(), z = square:getZ() })
    return true
end

function SF.damageCharacter(attacker, c, zombieDamage, npcShare, opts)
    if not c or c:isDead() then
        return false
    end
    if SF.isNpc(c) then
        local ok, result = SF.damageNpc(c, attacker, npcShare or 0, opts)
        return ok, ok and result or nil
    end
    if SF.isAnimal(c) then
        if (zombieDamage or 0) <= 0 or not SF.mayHitAnimal(attacker, c) then
            return false
        end
        local health = c:getHealth() - zombieDamage
        if c.setAttackedBy and attacker then
            pcall(c.setAttackedBy, c, attacker)
        end
        if health <= 0 then
            c:setHealth(0)
            if c.killed and attacker and SF.isRealPlayer(attacker) then
                pcall(c.killed, c, attacker)
            end
        else
            c:setHealth(health)
        end
        SF.creditHit(attacker, c, false, opts)
        return true
    end
    if not instanceof(c, "IsoZombie") or (zombieDamage or 0) <= 0 then
        return false
    end
    local health = c:getHealth() - zombieDamage
    if health <= 0 then
        SF.killCharacter(attacker, c, opts)
    else
        c:setHealth(health)
        SF.creditHit(attacker, c, false, opts)
    end
    return true
end

if Events and Events.OnTick then
    Events.OnTick.Add(function()
        if #pushes > 0 then
            Powers.pushTick()
        end
        Powers.statusTick()
    end)
end

return SF
