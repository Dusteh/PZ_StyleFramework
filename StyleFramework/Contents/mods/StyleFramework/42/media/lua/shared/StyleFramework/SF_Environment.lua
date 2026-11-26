-- Environment: a strike that breaks what stands in the world, for heavy strikes, spells and the like. Each mod
-- passes its own rules (its own sandbox options), so a server can allow a spell to smash doors and still keep walls.
--
--   local SF = require "StyleFramework/SF_Environment"
--
--   SF.strikeEnvironment(character, square, dx, dy, {
--       doorsAndWindows = true, -- map doors, windows and garage doors on the edge struck
--       walls = false,          -- map walls on that edge
--       worldObjects = true,    -- map fences on the edge, and furniture, appliances and containers in the square beyond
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
