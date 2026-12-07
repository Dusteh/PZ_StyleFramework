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
--                                          through, so it lets a shot by); an open or smashed one doesn't stop it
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

local Environment = {}

-- Sprites vanilla's sledgehammer refuses (ISDestroyCursor:canDestroy): billboard and street-light bases, water,
-- ground overlays, curbs and litter.
local PROTECTED_SPRITES = { advertising_01_14 = true, lighting_outdoor_01_16 = true, lighting_outdoor_01_17 = true }
local PROTECTED_PREFIXES = { "blends_natural_02", "blends_grassoverlays", "d_", "e_", "f_", "trash_01", "street_curbs" }

local function starts(s, prefix)
    return s:sub(1, #prefix) == prefix
end

local function isProtectedSprite(obj)
    local name = obj:getSprite() and obj:getSprite():getName()
    if not name then
        return false
    end
    if PROTECTED_SPRITES[name] then
        return true
    end
    for _, prefix in ipairs(PROTECTED_PREFIXES) do
        if starts(name, prefix) then
            return true
        end
    end
    return starts(name, "vegetation_") and not (starts(name, "vegetation_indoor") or starts(name, "vegetation_drying"))
end

-- Player-built objects follow their own rule; everything else its category's.
local function allowed(ctx, obj, rule)
    if not obj or obj:getObjectIndex() < 0 then
        return false
    end
    if instanceof(obj, "IsoThumpable") then
        return ctx.rules.playerBuilt == true
    end
    return ctx.rules[rule] == true
end

local function canStrikeAt(character, square)
    local safe = SafeHouse.isSafeHouse(square, nil, false)
    return not safe or safe:playerAllowed(character)
end

-- A sound at a square for everyone near: sent to clients from a server, played here in single player.
local function playAt(sound, square)
    if not sound or sound == "" or not square then
        return
    end
    if isServer() then
        playServerSound(sound, square)
    else
        square:playSound(sound)
    end
end

-- The sound an object makes breaking, as vanilla picks it for a sledgehammer (ISDestroyStuffAction:perform).
local function breakSound(obj)
    if instanceof(obj, "IsoWindow") then
        return "SmashWindow"
    end
    if instanceof(obj, "IsoDoor") or instanceof(obj, "IsoThumpable") then
        return obj:getBreakSound()
    end
    return IsoThumpable.GetBreakFurnitureSound(obj:getSprite())
end

-- Removes an object the way a sledgehammer does. That code wears down the held weapon, so the tool's condition is
-- put back afterwards.
local function destroy(ctx, obj)
    require "TimedActions/ISDestroyStuffAction"
    local sound, square = breakSound(obj), obj:getSquare()
    local action = ISDestroyStuffAction:new(ctx.character, obj)
    action.hasSledgehammerInRange = function() return true end
    local tool = ctx.rules.tool
    local condition = tool and tool:getCondition()
    action:complete()
    playAt(sound, square)
    if tool and tool:getCondition() ~= condition then
        tool:setCondition(condition)
        syncItemFields(ctx.character, tool)
    end
    ctx.struck = ctx.struck + 1
end

-- A vanilla fire on a square, once per strike, and not where one already burns.
local function ignite(ctx, square)
    if not square or ctx.lit[square] or not canStrikeAt(ctx.character, square) then
        return
    end
    ctx.lit[square] = true
    if square:getProperties():has(IsoFlagType.burning) then
        return
    end
    IsoFireManager.StartFire(getCell(), square, true, 100)
    ctx.struck = ctx.struck + 1
end

local function strike(ctx, obj, fireSquare)
    if ctx.rules.fire then
        ignite(ctx, fireSquare)
    else
        destroy(ctx, obj)
    end
end

local function isBasementVoidWall(wall, north)
    if north then
        return IsoCell.isBasementWallAdjacentToTheVoid_North(wall)
    end
    return IsoCell.isBasementWallAdjacentToTheVoid_West(wall)
end

-- Doors, windows, walls and fences sit on a square's north or west edge, so the edge between two neighbours belongs
-- to whichever is further south or east. A door or window stands in a wall, so the wall comes out on a later strike.
local function strikeEdge(ctx, from, dx, dy)
    local to = getCell():getGridSquare(from:getX() + dx, from:getY() + dy, from:getZ())
    if not to then
        return
    end
    local owner = (dx > 0 or dy > 0) and to or from
    local north = dy ~= 0
    if not canStrikeAt(ctx.character, owner) then
        return
    end
    local opening = owner:getDoorOrWindow(north) or owner:getGarageDoor(north)
    if opening then
        if allowed(ctx, opening, "doorsAndWindows") then
            strike(ctx, opening, to)
        end
        return
    end
    local wall = owner:getWall(north) or owner:getThumpableWall(north)
    if wall then
        if allowed(ctx, wall, "walls") and not isBasementVoidWall(wall, north) then
            strike(ctx, wall, to)
        end
        return
    end
    local fence = owner:getHoppable(north)
    if fence and allowed(ctx, fence, "worldObjects") and not isProtectedSprite(fence) then
        strike(ctx, fence, to)
    end
end

-- Furniture, appliances, containers and the like standing in a square. Edges are strikeEdge's; floors, vegetation
-- and sheet ropes are never struck here.
local SHEET_FLAGS = { "climbSheetN", "climbSheetW", "climbSheetE", "climbSheetS", "climbSheetTopN", "climbSheetTopW",
    "climbSheetTopE", "climbSheetTopS" }
local function isLooseObject(obj)
    if not obj:getSprite() or isProtectedSprite(obj) then
        return false
    end
    for _, class in ipairs({ "IsoWorldInventoryObject", "IsoTree", "IsoDoor", "IsoWindow", "IsoBarricade", "IsoFire",
            "IsoZombie", "IsoPlayer", "IsoDeadBody" }) do
        if instanceof(obj, class) then
            return false
        end
    end
    if instanceof(obj, "IsoThumpable") and (obj:isDoor() or obj:isWindow()) then
        return false
    end
    if obj:isWall() or obj:isHoppable() then
        return false
    end
    local type = obj:getType()
    if type == IsoObjectType.doorFrW or type == IsoObjectType.doorFrN then
        return false
    end
    local props = obj:getProperties()
    if not props then
        return false
    end
    for _, flag in ipairs({ IsoFlagType.solidfloor, IsoFlagType.vegitation, IsoFlagType.cutN, IsoFlagType.cutW,
            IsoFlagType.canBeCut, IsoFlagType.canBeRemoved }) do
        if props:has(flag) then
            return false
        end
    end
    for _, name in ipairs(SHEET_FLAGS) do
        if IsoFlagType[name] and props:has(IsoFlagType[name]) then
            return false
        end
    end
    return true
end

local function strikeObject(ctx, square)
    if not (ctx.rules.worldObjects or ctx.rules.playerBuilt) or not canStrikeAt(ctx.character, square) then
        return
    end
    local objects = square:getObjects()
    for i = objects:size() - 1, 0, -1 do
        local obj = objects:get(i)
        if isLooseObject(obj) and allowed(ctx, obj, "worldObjects") then
            strike(ctx, obj, square)
            return
        end
    end
end

local function hasVegetation(square)
    if square:getTree() then
        return true
    end
    local objects = square:getObjects()
    for i = 0, objects:size() - 1 do
        local props = objects:get(i):getProperties()
        if props and (props:has(IsoFlagType.canBeCut) or props:has(IsoFlagType.canBeRemoved)) then
            return true
        end
    end
    return false
end

-- Fells the tree and clears bushes (canBeCut) and tall grass (canBeRemoved) on a square.
local function clearVegetation(ctx, square)
    if not canStrikeAt(ctx.character, square) then
        return
    end
    local tree = square:getTree()
    if tree then
        tree:toppleTree(ctx.character)
        ctx.struck = ctx.struck + 1
    end
    local bush, grass = false, false
    local objects = square:getObjects()
    for i = objects:size() - 1, 0, -1 do
        local obj = objects:get(i)
        local props = obj:getProperties()
        if props and props:has(IsoFlagType.canBeCut) then
            square:transmitRemoveItemFromSquare(obj)
            bush = true
        elseif props and props:has(IsoFlagType.canBeRemoved) then
            square:transmitRemoveItemFromSquare(obj)
            grass = true
        end
    end
    if bush or grass then
        ctx.struck = ctx.struck + 1
        playAt(bush and "BreakPlant" or "RemovePlant", square)
    end
end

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

function SF.edgeBlocks(from, to, dx, dy)
    if not from or not to then
        return true
    end
    if from:isBlockedTo(to) then
        return true
    end
    return closedOpening(SF.edgeObject(from, dx, dy))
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

local function isNorth(obj)
    return obj.getNorth ~= nil and obj:getNorth() == true
end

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
    print("[StyleFramework] object_repaired object=" .. objectName(target) .. " before=" .. before .. " after=" .. after
        .. " max=" .. max)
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
        print("[StyleFramework] object_restored object=" .. objectName(target) .. " smashed=" .. tostring(was)
            .. " before=" .. before .. " after=" .. target:getHealth())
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
    print("[StyleFramework] object_restored object=" .. objectName(target) .. " before=" .. before .. " after=" .. max)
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
    print("[StyleFramework] object_damaged object=" .. name .. " before=" .. before .. " after=" .. after
        .. " broke=" .. tostring(broke))
    return true, { before = before, after = after, broke = broke }
end

local function sign(v)
    if type(v) ~= "number" or v == 0 then
        return 0
    end
    return v > 0 and 1 or -1
end

function SF.strikeEnvironment(character, square, dx, dy, rules)
    if isClient() or not character or not square or type(rules) ~= "table" then
        return 0
    end
    dx, dy = sign(dx), sign(dy)
    if dx == 0 and dy == 0 then
        return 0
    end
    local ctx = { character = character, rules = rules, lit = {}, struck = 0 }
    if dx ~= 0 then
        strikeEdge(ctx, square, dx, 0)
    end
    if dy ~= 0 then
        strikeEdge(ctx, square, 0, dy)
    end
    local beyond = getCell():getGridSquare(square:getX() + dx, square:getY() + dy, square:getZ())
    local reachable = beyond and not square:isBlockedTo(beyond)
    if reachable then
        strikeObject(ctx, beyond)
        if rules.vegetation and hasVegetation(beyond) then
            if rules.fire then
                ignite(ctx, beyond)
            else
                clearVegetation(ctx, beyond)
            end
        end
    end
    return ctx.struck
end

SF._Environment = Environment
return SF
