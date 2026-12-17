-- Environment: a strike that breaks what stands in the world, for heavy strikes, spells and the like. Each mod
-- passes its own rules (its own sandbox options), so a server can allow a spell to smash doors and still keep walls.
--
--   local SF = require "StyleFramework/SF_Environment"
--
--   SF.strikeEnvironment(character, square, dx, dy, {
--       doorsAndWindows = true, -- map doors, windows and garage doors on the edge struck
--       walls = false,          -- map walls on that edge
--       worldObjects = true,    -- map fences on the edge, and furniture, appliances and containers in the
--                               -- square beyond
--       playerBuilt = false,    -- anything a player built (IsoThumpable), whatever the above say
--       vegetation = true,      -- trees, bushes and tall grass in the square beyond
--       fire = false,           -- true: set a fire beyond the edge instead of destroying (never on `square`)
--       tool = item,            -- optional: an item whose condition the sledgehammer code mustn't wear down
--   }) -> how many things it struck
--
-- From `square`, towards the neighbour (dx, dy) (each -1, 0 or 1): breaks the opening, wall or fence on each edge
-- crossed (a diagonal crosses two), then, if nothing is left between, the topmost loose object in the square beyond
-- and its vegetation. Breaking is the game's own sledgehammer (ISDestroyStuffAction: container contents,
-- barricades, curtains, multi-tile doors and stairs), with its sounds. Never inside a safehouse the character
-- doesn't belong to. Only where the world is kept: the server, or single player; elsewhere it does nothing and
-- returns 0. Call it from an effect's server part (SF_Effects.lua).
--
-- Objects with health (player-built IsoThumpable walls, doors, furniture; doors; windows; barricades), for spells
-- that hurt or mend the world a little at a time rather than break it:
--
--   SF.edgeObject(square, dx, dy)          what stands on the edge from square to its neighbour (dx, dy) (one axis):
--                                          door, window, garage door, wall or fence, or nil
--   SF.edgeBlocks(from, to, dx, dy)        whether a shot from square `from` to its neighbour `to` (one axis, dx or
--                                          dy) is stopped: a wall or anything else isBlockedTo counts, and a closed
--                                          window or door (isBlockedTo is about walking: a closed window is climbed
--                                          through, so it lets a shot by); an open or smashed one doesn't stop it,
--                                          nor does a low obstacle (SF.lowEdge): a shot goes over it
--   SF.lowEdge(from, to, dx, dy)           whether all that stands on that edge is low, what a player vaults: a low
--                                          fence, wall, railing or gate. Never a tall fence, nor a low one with a
--                                          wall, door or window on the same edge. (Hedges and bushes never block)
--   SF.objectMaxHealth(obj)                its full health, or nil (a window has none: it can be hurt, not mended)
--   SF.objectWithHealth(obj, character)    the thing a blow at obj lands on: a barricade on character's side (as a
--                                          zombie's thumps), else obj itself when it has health; else nil
--   SF.objectNear(x, y, z, radius)         the object with health nearest (x, y) on floor z (an edge object by its
--                                          edge, anything else by its square's middle), within radius tiles
--   SF.repairObject(character, obj, share) adds share of its full health (capped there): ok, { before, after, max }
--                                          or false, "no_health" | "not_needed" | "destroyed" | "smashed" | "client"
--   SF.restoreObject(character, obj)      back to full health; a window (smashed or not) gets its glass back and
--                                          its full health (setSmashed(false), the game's reset): ok, { before,
--                                          after, unsmashed } or false and why
--   SF.damageObject(character, obj, amount) takes amount health off it; at none left it breaks (doors and
--                                          player-built objects as the sledgehammer does, windows smash, barricades
--                                          lose a plank by their own code): ok, { before, after, broke }, or false
--                                          and why ("no_health", "destroyed", "safehouse", "client")
-- Repair and damage run only where the world is kept and sync the object (sync()) to clients. Prepared for
-- multiplayer but untested.
local SF = require "StyleFramework/SF_API"
-- Breaking the environment (the edges, loose objects and vegetation a strike breaks): SF_EnvironmentBreak.lua.
local Break = require "StyleFramework/SF_EnvironmentBreak"

local Environment = {}

local canStrikeAt, destroy = Break.canStrikeAt, Break.destroy

function SF.edgeObject(square, dx, dy)
    if not square or (dx == 0) == (dy == 0) then
        return nil
    end
    local to = getCell():getGridSquare(square:getX() + dx, square:getY() + dy, square:getZ())
    if not to then
        return nil
    end
    local owner = (dx > 0 or dy > 0) and to or square
    local north = dy ~= 0
    return owner:getDoorOrWindow(north) or owner:getGarageDoor(north) or owner:getThumpableWall(north)
        or owner:getWall(north) or owner:getHoppable(north)
end

-- A closed opening: a window neither open nor smashed, a door or garage door not open.
local function closedOpening(obj)
    if not obj then
        return false
    end
    if instanceof(obj, "IsoWindow") then
        return not obj:isSmashed() and not obj:IsOpen()
    end
    if instanceof(obj, "IsoDoor") or (instanceof(obj, "IsoThumpable") and obj:isDoor()) then
        return not obj:IsOpen()
    end
    return false
end

local function isNorth(obj)
    return obj.getNorth ~= nil and obj:getNorth() == true
end

-- What obj is on its square's north (or west) edge: "low", "high" or nil (nothing there that stops anything).
local function edgeHeight(obj, north)
    local props = obj:getProperties()
    local function has(name)
        return props ~= nil and props:has(IsoFlagType[name .. (north and "N" or "W")])
    end
    if has("Hoppable") then
        return "low"
    end
    if has("TallHoppable") then
        return "high"
    end
    local window, thumpable = instanceof(obj, "IsoWindow"), instanceof(obj, "IsoThumpable")
    if (window or thumpable or instanceof(obj, "IsoDoor")) and isNorth(obj) == north then
        if thumpable and obj:isHoppable() then
            return "low"
        end
        if window or closedOpening(obj) then
            return "high"
        end
    end
    return has("collide") and "high" or nil
end

function SF.lowEdge(from, to, dx, dy)
    if not from or not to or (dx == 0) == (dy == 0) or from:isStairBlockedTo(to) then
        return false
    end
    local objects = ((dx > 0 or dy > 0) and to or from):getObjects()
    local low = false
    for i = 0, objects:size() - 1 do
        local height = edgeHeight(objects:get(i), dy ~= 0)
        if height == "high" then
            return false
        end
        low = low or height == "low"
    end
    return low
end

function SF.edgeBlocks(from, to, dx, dy)
    if not from or not to then
        return true
    end
    if from:isBlockedTo(to) or closedOpening(SF.edgeObject(from, dx, dy)) then
        return not SF.lowEdge(from, to, dx, dy)
    end
    return false
end

-- Whether something flying crosses the edge from square x, y, z one step dx, dy (one axis): SF.edgeBlocks where
-- both squares exist. Above the ground, a square no floor or object was ever put on doesn't exist (open air off a
-- roof's edge): nothing stands on an edge such a square would own, so only the other square's own edge counts, high
-- (a wall, a closed window or door) stopping it and low (a parapet, a fence) not.
function SF.flightBlocks(x, y, z, dx, dy)
    if (dx == 0) == (dy == 0) then
        return false
    end
    local cell = getCell()
    local from, to = cell:getGridSquare(x, y, z), cell:getGridSquare(x + dx, y + dy, z)
    if from and to then
        return SF.edgeBlocks(from, to, dx, dy)
    end
    local owner = (dx > 0 or dy > 0) and to or from
    if not owner then
        return false
    end
    local objects = owner:getObjects()
    for i = 0, objects:size() - 1 do
        if edgeHeight(objects:get(i), dy ~= 0) == "high" then
            return true
        end
    end
    return false
end

local HEALTH_CLASSES = { "IsoBarricade", "IsoDoor", "IsoWindow", "IsoThumpable" }

local function hasHealth(obj)
    if not obj or obj:getObjectIndex() < 0 then
        return false
    end
    for _, class in ipairs(HEALTH_CLASSES) do
        if instanceof(obj, class) then
            if class == "IsoThumpable" and not obj:isThumpable() then
                return false
            end
            return true
        end
    end
    return false
end

function SF.objectWithHealth(obj, character)
    if not obj then
        return nil
    end
    if character and obj.getBarricadeForCharacter then
        local barricade = obj:getBarricadeForCharacter(character)
        if barricade and hasHealth(barricade) then
            return barricade
        end
    end
    return hasHealth(obj) and obj or nil
end

-- Methods are checked before they're called: under -debug the game reports a missing one even inside pcall.
local function maxHealthOf(obj)
    if not obj or not obj.getMaxHealth then
        return nil -- a window has none
    end
    return tonumber(obj:getMaxHealth())
end

SF.objectMaxHealth = maxHealthOf

local function isEdgeObject(obj)
    if instanceof(obj, "IsoDoor") or instanceof(obj, "IsoWindow") then
        return true
    end
    return instanceof(obj, "IsoThumpable") and (obj:isDoor() or obj:isWindow() or obj:isWall() or obj:isHoppable())
end

-- How far (x, y) is from an object: from its edge's segment, or its square's middle.
local function distanceTo(obj, x, y)
    local square = obj:getSquare()
    local sx, sy = square:getX(), square:getY()
    if isEdgeObject(obj) then
        if isNorth(obj) then
            local cx = math.max(sx, math.min(x, sx + 1))
            return math.sqrt((x - cx) ^ 2 + (y - sy) ^ 2)
        end
        local cy = math.max(sy, math.min(y, sy + 1))
        return math.sqrt((x - sx) ^ 2 + (y - cy) ^ 2)
    end
    return math.sqrt((x - sx - 0.5) ^ 2 + (y - sy - 0.5) ^ 2)
end

function SF.objectNear(x, y, z, radius)
    local best, bestD = nil, radius
    local cell = getCell()
    for sx = math.floor(x - radius) - 1, math.floor(x + radius) + 1 do
        for sy = math.floor(y - radius) - 1, math.floor(y + radius) + 1 do
            local square = cell:getGridSquare(sx, sy, z)
            local objects = square and square:getObjects()
            for i = 0, (objects and objects:size() or 0) - 1 do
                local obj = objects:get(i)
                if hasHealth(obj) and not instanceof(obj, "IsoBarricade") then
                    local d = distanceTo(obj, x, y)
                    if d <= bestD then
                        best, bestD = obj, d
                    end
                end
            end
        end
    end
    return best
end

local function syncObject(obj)
    if isServer() and obj.sync then
        obj:sync()
    end
end

local function objectName(obj)
    local sprite = obj:getSprite()
    return tostring(sprite and sprite:getName() or obj:getObjectName())
end

function SF.repairObject(character, obj, share)
    if isClient() then
        return false, "client"
    end
    local target = SF.objectWithHealth(obj, character)
    if not target then
        return false, "no_health"
    end
    if target:isDestroyed() then
        return false, "destroyed"
    end
    if instanceof(target, "IsoWindow") and target:isSmashed() then
        return false, "smashed"
    end
    local max = maxHealthOf(target)
    if not max or max <= 0 then
        return false, "no_health"
    end
    local before = target:getHealth()
    if before >= max then
        return false, "not_needed"
    end
    local after = math.min(max, before + math.max(1, math.ceil(max * (tonumber(share) or 0))))
    target:setHealth(after)
    syncObject(target)
    if SF.trace then
        print("[StyleFramework] object_repaired object=" .. objectName(target) .. " before=" .. before
            .. " after=" .. after .. " max=" .. max)
    end
    return true, { before = before, after = after, max = max }
end

function SF.restoreObject(character, obj)
    if isClient() then
        return false, "client"
    end
    local target = SF.objectWithHealth(obj, character)
    if not target then
        return false, "no_health"
    end
    local before = target:getHealth()
    if instanceof(target, "IsoWindow") then
        -- The game's own reset: glass back (its closed or open sprite), full health, no glass on the ground.
        local was = target:isSmashed()
        target:setSmashed(false)
        syncObject(target)
        if SF.trace then
            print("[StyleFramework] object_restored object=" .. objectName(target) .. " smashed=" .. tostring(was)
                .. " before=" .. before .. " after=" .. target:getHealth())
        end
        return true, { before = before, after = target:getHealth(), unsmashed = was }
    end
    if target:isDestroyed() then
        return false, "destroyed"
    end
    local max = maxHealthOf(target)
    if not max or max <= 0 then
        return false, "no_health"
    end
    if before >= max then
        return false, "not_needed"
    end
    target:setHealth(max)
    syncObject(target)
    if SF.trace then
        print("[StyleFramework] object_restored object=" .. objectName(target) .. " before=" .. before
            .. " after=" .. max)
    end
    return true, { before = before, after = max, max = max }
end

function SF.damageObject(character, obj, amount)
    if isClient() then
        return false, "client"
    end
    local target = SF.objectWithHealth(obj, character)
    if not target then
        return false, "no_health"
    end
    if target:isDestroyed() or (instanceof(target, "IsoWindow") and target:isSmashed()) then
        return false, "destroyed"
    end
    if character and not canStrikeAt(character, target:getSquare()) then
        return false, "safehouse"
    end
    amount = math.max(0, math.floor((tonumber(amount) or 0) + 0.5))
    local name, before = objectName(target), target:getHealth()
    local after, broke = math.max(0, before - amount), false
    if instanceof(target, "IsoBarricade") then
        target:Damage(amount) -- its own code takes a plank off at none left, and syncs
        after = target:getObjectIndex() >= 0 and target:getHealth() or 0
        broke = target:getObjectIndex() < 0
    elseif after > 0 then
        target:setHealth(after)
        syncObject(target)
    elseif instanceof(target, "IsoWindow") then
        target:smashWindow()
        broke = true
    else
        destroy({ character = character, rules = {}, struck = 0 }, target)
        broke = true
    end
    if SF.trace then
        print("[StyleFramework] object_damaged object=" .. name .. " before=" .. before .. " after=" .. after
            .. " broke=" .. tostring(broke))
    end
    return true, { before = before, after = after, broke = broke }
end

-- SF_EnvironmentBreak.lua: setup defines SF.strikeEnvironment.
Break.setup(SF, {})

SF._Environment = Environment
return SF
