-- Powers: what abilities that reach out into the world share (Awakened's spells, Photon Sword's powers): who is in
-- an area, pushing and knocking down, and timed statuses, the same for zombies and every NPC mod's NPCs.
--
--   local SF = require "StyleFramework/SF_Powers"
--
-- Who:
--   SF.isMindless(character)         a zombie that isn't an NPC: nothing left for a power of the mind to work on
--   SF.clearLine(x0, y0, x1, y1, z)  whether nothing stops a straight line on floor z (SF.edgeBlocks: walls, closed
--                                    doors and windows)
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
--   A status of the mind never takes on the mindless.
--
-- Places and things:
--   SF.reachPoint(x0, y0, x1, y1, z, opts)  the farthest point toward (x1, y1) a body could stand, stopping before
--                                    anything in the way (opts.hop: fences and low walls don't stop it); x, y, or
--                                    nil when not even a step is clear
--   SF.floorItemNear(x, y, z, maxWeight)   the floor item (its world object) nearest a point within a tile
--   SF.floorItemById(x, y, z, id)    the floor item with this item id near a point
--   SF.takeFloorItem(character, w)   moves a floor item into the character's inventory (synced); the item
--   SF.damageCharacter(attacker, c, zombieDamage, npcShare)  a zombie loses health (the kill is the attacker's), an
--                                    NPC a share of its own (SF.damageNpc); ok, and for an NPC the result to pass to
--                                    SF.showNpcDamage on every client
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
local Npcs = SF._Npcs

local Powers = {}
SF._Powers = Powers

SF.PUSH_SPEED = 6 -- tiles a second
Powers.MAX_STEP = 0.4 -- tiles a push moves in one tick at most, so a hitch never carries a body past a wall
Powers.LINE_STEP = 0.25

local MIND = { calm = true, fleeing = true }
Powers.FLEE_EVERY_MS = 1000
Powers.FLEE_TILES = 8
local KNOWN = { frozen = true, calm = true, fleeing = true }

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

function SF.clearLine(x0, y0, x1, y1, z)
    local cell = getCell()
    local dx, dy = x1 - x0, y1 - y0
    local length = math.sqrt(dx * dx + dy * dy)
    local square = cell:getGridSquare(math.floor(x0), math.floor(y0), z)
    if length < 0.01 or not square then
        return square ~= nil
    end
    local ux, uy = dx / length, dy / length
    local travelled = 0
    while travelled < length do
        travelled = math.min(travelled + Powers.LINE_STEP, length)
        local nx, ny = x0 + ux * travelled, y0 + uy * travelled
        local next = cell:getGridSquare(math.floor(nx), math.floor(ny), z)
        if not next then
            return false
        end
        if next ~= square then
            local mx, my = math.floor(nx) - square:getX(), math.floor(ny) - square:getY()
            local stepX = mx ~= 0 and cell:getGridSquare(square:getX() + mx, square:getY(), z) or nil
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

function SF.charactersInArea(x, y, z, radius, opts)
    opts = opts or {}
    local found, seen = {}, {}
    local cell = getCell()
    z = math.floor(z)
    for sx = math.floor(x - radius), math.floor(x + radius) do
        for sy = math.floor(y - radius), math.floor(y + radius) do
            local square = cell:getGridSquare(sx, sy, z)
            local objects = square and square:getMovingObjects()
            for i = 0, (objects and objects:size() or 0) - 1 do
                local o = objects:get(i)
                if o and not seen[o] and instanceof(o, "IsoGameCharacter") and o ~= opts.except and not o:isDead() then
                    seen[o] = true
                    local dx, dy = o:getX() - x, o:getY() - y
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d <= radius and inCone(opts.cone, dx, dy, d)
                            and not (opts.mindful and SF.isMindless(o))
                            and not (opts.players == false and SF.isRealPlayer(o))
                            and (not opts.wants or opts.wants(o))
                            and (opts.sight == false or SF.clearLine(x, y, o:getX(), o:getY(), z)) then
                        found[#found + 1] = { c = o, d = d }
                    end
                end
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

local statuses = {} -- target -> name -> { untilMs, undo }
local statusCount = 0

-- calm and fleeing for any NPC: its hits do nothing (the guard below), a zombie body forgets its target, and a
-- fleeing zombie body is walked away from the source.
local function defaultMind(target, name, source)
    if instanceof(target, "IsoZombie") then
        target:setTarget(nil)
    end
    local flee = nil
    if name == "fleeing" and source and instanceof(target, "IsoZombie") then
        flee = { fromX = source:getX(), fromY = source:getY(), nextMs = 0 }
    end
    return function() end, nil, flee
end

local function defaultFreeze(target)
    if instanceof(target, "IsoZombie") then
        -- Useless only stops it choosing a target, so it also loses the one it has and is held where it stands.
        local was = target:isUseless()
        target:setUseless(true)
        target:setTarget(nil)
        return function() if not target:isDead() then target:setUseless(was) end end,
            { x = target:getX(), y = target:getY(), zombie = true }
    end
    local x, y = target:getX(), target:getY()
    local banned = target.isBannedAttacking and target:isBannedAttacking() or false
    if target.setBannedAttacking then target:setBannedAttacking(true) end
    return function()
        if target.setBannedAttacking then target:setBannedAttacking(banned) end
    end, { x = x, y = y }
end

function SF.applyStatus(target, name, ms, source)
    if not KNOWN[name] then
        return false, "unknown"
    end
    if not target or target:isDead() then
        return false, "dead"
    end
    if MIND[name] and SF.isMindless(target) then
        return false, "mindless"
    end
    local now = getTimestampMs()
    local mine = statuses[target]
    local entry = mine and mine[name]
    if entry then
        entry.untilMs = math.max(entry.untilMs, now + ms)
        return true
    end
    local undo, hold, flee
    local ok, done = Npcs.callKind(target, "status", target, name, true, ms, source)
    if ok and done then
        undo = function() Npcs.callKind(target, "status", target, name, false, 0, source) end
    elseif name == "frozen" then
        undo, hold = defaultFreeze(target)
    elseif MIND[name] and SF.isNpc(target) then
        undo, hold, flee = defaultMind(target, name, source)
    else
        return false, "refused"
    end
    if not mine then
        mine = {}
        statuses[target] = mine
    end
    mine[name] = { untilMs = now + ms, undo = undo, hold = hold, flee = flee, md = bodyData(target) }
    statusCount = statusCount + 1
    log("status_applied", { status = name, ms = ms, npc = SF.npcKind(target) or "-" })
    return true
end

function SF.hasStatus(target, name)
    local mine = statuses[target]
    return mine ~= nil and mine[name] ~= nil
end

local function finish(target, mine, name)
    local entry = mine[name]
    mine[name] = nil
    statusCount = statusCount - 1
    if entry.undo then
        pcall(entry.undo)
    end
end

-- Before a mod removes a body (a test's zombie, say): its statuses ended (put back) and its pushes dropped, so
-- nothing acts on the body once the game hands it out again.
function SF.forgetCharacter(target)
    local mine = statuses[target]
    if mine then
        for name in pairs(mine) do finish(target, mine, name) end
        statuses[target] = nil
    end
    for i = #pushes, 1, -1 do
        if pushes[i].target == target then table.remove(pushes, i) end
    end
end

function SF.clearStatus(target, name)
    local mine = statuses[target]
    if mine and mine[name] then
        finish(target, mine, name)
    end
end

function Powers.statusTick()
    if statusCount <= 0 then
        return
    end
    local now = getTimestampMs()
    for target, mine in pairs(statuses) do
        local dead = target:isDead()
        local any = false
        for name, entry in pairs(mine) do
            if not sameBody(target, entry.md) then
                -- Gone from the world, or someone else now: dropped, nothing put back on whoever it is.
                mine[name] = nil
                statusCount = statusCount - 1
                log("status_dropped", { status = name, why = "body_gone" })
            elseif dead or now >= entry.untilMs then
                finish(target, mine, name)
            else
                any = true
                if entry.hold then
                    target:setX(entry.hold.x)
                    target:setY(entry.hold.y)
                    if entry.hold.zombie then target:setTarget(nil) end
                end
                if MIND[name] and instanceof(target, "IsoZombie") then
                    target:setTarget(nil)
                end
                local f = entry.flee
                if f and now >= f.nextMs then
                    f.nextMs = now + Powers.FLEE_EVERY_MS
                    local dx, dy = target:getX() - f.fromX, target:getY() - f.fromY
                    local l = math.sqrt(dx * dx + dy * dy)
                    if l > 0.01 then
                        target:pathToLocationF(target:getX() + dx / l * Powers.FLEE_TILES,
                            target:getY() + dy / l * Powers.FLEE_TILES, target:getZ())
                    end
                end
            end
        end
        if not any then
            statuses[target] = nil
        end
    end
end

-- A calm or fleeing NPC's hits do nothing, whatever mod lands them.
function Powers.pacified(character)
    return character ~= nil and (SF.hasStatus(character, "calm") or SF.hasStatus(character, "fleeing"))
end

function Powers.pacifiedGuard(hit)
    if hit.attacker and Powers.pacified(hit.attacker) then
        return true
    end
end

if SF.addHitGuard then
    SF.addHitGuard("sf_pacified", Powers.pacifiedGuard)
end

-- Places and things ----------------------------------------------------------------------------------------------------

function SF.reachPoint(x0, y0, x1, y1, z, opts)
    opts = opts or {}
    local cell = getCell()
    local dx, dy = x1 - x0, y1 - y0
    local length = math.sqrt(dx * dx + dy * dy)
    local square = cell:getGridSquare(math.floor(x0), math.floor(y0), z)
    if not square or length < 0.01 then
        return nil
    end
    local ux, uy = dx / length, dy / length
    local bestX, bestY = nil, nil
    local travelled = 0
    while travelled < length do
        travelled = math.min(travelled + Powers.LINE_STEP, length)
        local nx, ny = x0 + ux * travelled, y0 + uy * travelled
        local next = cell:getGridSquare(math.floor(nx), math.floor(ny), z)
        if not next or not next:isFree(false) then
            break
        end
        if next ~= square then
            local mx, my = math.floor(nx) - square:getX(), math.floor(ny) - square:getY()
            local stepX = mx ~= 0 and cell:getGridSquare(square:getX() + mx, square:getY(), z) or nil
            local function blocked(a, b, ex, ey)
                if opts.hop and a:isHoppableTo(b) then return false end
                return SF.edgeBlocks(a, b, ex, ey)
            end
            if mx ~= 0 and (not stepX or blocked(square, stepX, mx, 0)) then
                break
            end
            if my ~= 0 and blocked(stepX or square, next, 0, my) then
                break
            end
            square = next
        end
        bestX, bestY = nx, ny
    end
    return bestX, bestY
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

function SF.damageCharacter(attacker, c, zombieDamage, npcShare)
    if not c or c:isDead() then
        return false
    end
    if SF.isNpc(c) then
        local ok, result = SF.damageNpc(c, attacker, npcShare or 0)
        return ok, ok and result or nil
    end
    if not instanceof(c, "IsoZombie") or (zombieDamage or 0) <= 0 then
        return false
    end
    local health = c:getHealth() - zombieDamage
    if health <= 0 then
        c:Kill(attacker)
    else
        c:setHealth(health)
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
