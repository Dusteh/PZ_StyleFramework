-- Characterization tests of breaking the environment (SF_Environment.lua / SF_EnvironmentBreak.lua):
-- SF.strikeEnvironment (refusals, every edge direction, doors, windows, garage doors, walls, player-built walls,
-- fences, protected sprites, safehouses, fire, loose objects, vegetation, sounds, the tool's condition) and
-- SF.damageObject's breaking paths (sledgehammer, barricade, safehouse, sync to clients): every return's values and
-- arity, and the order of what happens in the world. tests/test_09_combat_npcs.lua covers mending and hurting doors
-- and windows (objects with health).
-- Loaded by tests/offline.lua (T: check). Stubs print, instanceof, isClient, isServer, SafeHouse,
-- getCell, ISDestroyStuffAction, IsoThumpable, IsoCell, IsoFireManager, IsoFlagType, IsoObjectType, syncItemFields,
-- playServerSound and package.loaded["TimedActions/ISDestroyStuffAction"]; all put back at the end (also on error).

local check, SF
local W -- the stub world of the case running

local STUBBED = { "instanceof", "isClient", "isServer", "SafeHouse", "getCell", "ISDestroyStuffAction",
    "IsoThumpable", "IsoCell", "IsoFireManager", "IsoFlagType", "IsoObjectType", "syncItemFields", "playServerSound",
    "print" }
local ACTION = "TimedActions/ISDestroyStuffAction"

local function pack(...)
    return { n = select("#", ...), ... }
end

local function say(line)
    W.log[#W.log + 1] = line
end

local function list(items)
    return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end

local function Props(flags)
    return { has = function(_, f) return flags[f] == true end }
end

-- An object of class kind; opts: sprite, flags, door, window, wall, hoppable, type, health, max, noProps.
local function Obj(kind, opts)
    opts = opts or {}
    local o = { ["class"] = kind, index = 1, sprite = opts.sprite or kind, health = opts.health, synced = 0 }
    function o:getObjectIndex() return self.index end
    function o:getSprite() return { getName = function() return o.sprite end } end
    function o:getSquare() return self.square end
    function o:getBreakSound() return kind .. "Break" end
    function o:isDoor() return opts.door == true end
    function o:isWindow() return opts.window == true end
    function o:isWall() return opts.wall == true end
    function o:isHoppable() return opts.hoppable == true end
    function o:getNorth() return opts.north == true end
    function o:IsOpen() return opts.open == true end
    function o:isSmashed() return opts.smashed == true end
    function o:isThumpable() return true end
    function o:getType() return opts.type end
    function o:getProperties() return not opts.noProps and Props(opts.flags or {}) or nil end
    function o:getHealth() return self.health end
    function o:setHealth(h) self.health = h end
    function o:getMaxHealth() return opts.max end
    function o:isDestroyed() return false end
    function o:getObjectName() return kind end
    function o:sync() self.synced = self.synced + 1 end
    function o:toppleTree() say("topple " .. self.sprite) end
    return o
end

local function Square(x, y)
    local s = { x = x, y = y, edges = { N = {}, W = {} }, objects = {}, flags = {} }
    local function edge(north, slot) return s.edges[north and "N" or "W"][slot] end
    function s:getX() return self.x end
    function s:getY() return self.y end
    function s:getZ() return 0 end
    function s:getDoorOrWindow(north) return edge(north, "door") end
    function s:getGarageDoor(north) return edge(north, "garage") end
    function s:getWall(north) return edge(north, "wall") end
    function s:getThumpableWall(north) return edge(north, "twall") end
    function s:getHoppable(north) return edge(north, "fence") end
    function s:getObjects() return list(self.objects) end
    function s:getTree() return self.tree end
    function s:isBlockedTo(o) return W.blocked[o] == true end
    function s:isStairBlockedTo(o) return W.stairs == o end
    function s:getProperties() return Props(self.flags) end
    function s:playSound(name) say("sound " .. name .. " " .. x .. "," .. y) end
    function s:transmitRemoveItemFromSquare(obj)
        for i, o in ipairs(self.objects) do
            if o == obj then table.remove(self.objects, i) end
        end
        say("remove " .. obj.sprite)
    end
    return s
end

-- The square at (x, y), made on first use.
local function sq(x, y)
    local key = x .. "," .. y
    W.squares[key] = W.squares[key] or Square(x, y)
    return W.squares[key]
end

-- Puts obj on the edge (side "N" or "W", slot door|garage|wall|twall|fence) of the square at (x, y).
local function onEdge(x, y, side, slot, obj)
    obj.square = sq(x, y)
    obj.square.edges[side][slot] = obj
    return obj
end

local function onSquare(x, y, obj)
    obj.square = sq(x, y)
    table.insert(obj.square.objects, obj)
    return obj
end

local function fresh()
    W = { squares = {}, blocked = {}, log = {}, safe = {}, server = false, client = false, voidWalls = {},
        printed = {} }
    sq(0, 0)
    return { allowed = false }, sq(0, 0)
end

local function logged()
    return table.concat(W.log, "|")
end

local function action(_, character, obj)
    local a = {}
    function a.complete()
        say("destroy " .. obj.sprite)
        obj.index = -1
        if W.wear and W.tool then W.tool.cond = W.tool.cond - 1 end
    end
    return a
end

local function install(was)
    instanceof = function(o, kind)
        return type(o) == "table" and o["class"] == kind or was.instanceof(o, kind)
    end
    isClient, isServer = function() return W.client end, function() return W.server end
    SafeHouse = { isSafeHouse = function(square)
        return W.safe[square] and { playerAllowed = function(_, c) return c.allowed == true end } or nil
    end }
    getCell = function()
        return { getGridSquare = function(_, x, y, z) return z == 0 and W.squares[x .. "," .. y] or nil end }
    end
    ISDestroyStuffAction = { new = action }
    IsoThumpable = { GetBreakFurnitureSound = function() return "BreakFurniture" end }
    IsoCell = { isBasementWallAdjacentToTheVoid_North = function(wall) return W.voidWalls[wall] == "N" end,
        isBasementWallAdjacentToTheVoid_West = function(wall) return W.voidWalls[wall] == "W" end }
    IsoFireManager = { StartFire = function(_, square, ignite, power)
        say("fire " .. square.x .. "," .. square.y .. " " .. tostring(ignite) .. " " .. power)
    end }
    IsoFlagType = { burning = "burning", solidfloor = "solidfloor", vegitation = "vegitation", cutN = "cutN",
        cutW = "cutW", HoppableN = "HoppableN", HoppableW = "HoppableW", TallHoppableN = "TallHoppableN",
        TallHoppableW = "TallHoppableW", collideN = "collideN", collideW = "collideW",
        canBeCut = "canBeCut", canBeRemoved = "canBeRemoved", climbSheetN = "climbSheetN" }
    IsoObjectType = { doorFrW = "doorFrW", doorFrN = "doorFrN" }
    syncItemFields = function(_, item) say("syncItem " .. item.cond) end
    playServerSound = function(sound, square) say("serverSound " .. sound .. " " .. square.x .. "," .. square.y) end
    package.loaded[ACTION] = true
    print = function(s) W.printed[#W.printed + 1] = tostring(s) end
end

-- Checks one strike: its single return value and what happened, in order.
local function strikes(want, wantLog, msg, ...)
    W.log = {}
    local r = pack(SF.strikeEnvironment(...))
    check(r.n == 1 and r[1] == want and logged() == wantLog, "environment: " .. msg .. " (got " .. r.n .. " "
        .. tostring(r[1]) .. " [" .. logged() .. "])")
end

local function refusals()
    local ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    local rules = { doorsAndWindows = true }
    strikes(0, "", "no character, nothing struck", nil, s, 1, 0, rules)
    strikes(0, "", "no square, nothing struck", ch, nil, 1, 0, rules)
    strikes(0, "", "rules not a table, nothing struck", ch, s, 1, 0, "doors")
    strikes(0, "", "no direction, nothing struck", ch, s, 0, 0, rules)
    strikes(0, "", "a direction not a number counts as 0", ch, s, "east", nil, rules)
    W.client = true
    strikes(0, "", "on a client it does nothing", ch, s, 1, 0, rules)
    W.client = false
    strikes(0, "", "no square beyond, nothing struck", ch, s, 0, 1, rules)
end

-- An edge belongs to the square further south or east; dx, dy are reduced to their sign.
local function directions()
    local ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor", { sprite = "doorE" }))
    strikes(1, "destroy doorE|sound IsoDoorBreak 1,0", "east: the door on the square beyond's west edge", ch, s, 5,
        0, { doorsAndWindows = true })
    ch, s = fresh()
    sq(-1, 0)
    onEdge(0, 0, "W", "door", Obj("IsoWindow", { sprite = "winW" }))
    strikes(1, "destroy winW|sound SmashWindow 0,0", "west: the window on its own west edge", ch, s, -1, 0,
        { doorsAndWindows = true })
    ch, s = fresh()
    onEdge(0, 1, "N", "garage", Obj("IsoDoor", { sprite = "garageS" }))
    strikes(1, "destroy garageS|sound IsoDoorBreak 0,1", "south: the garage door on the north edge beyond", ch, s,
        0, 0.5, { doorsAndWindows = true })
    ch, s = fresh()
    sq(0, -1)
    onEdge(0, 0, "N", "door", Obj("IsoDoor", { sprite = "doorN" }))
    strikes(1, "destroy doorN|sound IsoDoorBreak 0,0", "north: the door on its own north edge", ch, s, 0, -3,
        { doorsAndWindows = true })
end

-- An opening shields its wall; a wall its fence; each by its own rule.
local function openingsAndWalls()
    local ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    onEdge(1, 0, "W", "wall", Obj("IsoObject", { sprite = "wall" }))
    strikes(0, "", "an opening not allowed keeps its wall too", ch, s, 1, 0, { walls = true })
    ch, s = fresh()
    onEdge(1, 0, "W", "wall", Obj("IsoObject", { sprite = "wallA" }))
    onEdge(1, 0, "W", "twall", Obj("IsoThumpable", { sprite = "wallB" }))
    onEdge(1, 0, "W", "fence", Obj("IsoObject", { sprite = "fence" }))
    strikes(1, "destroy wallA|sound BreakFurniture 1,0", "a map wall before a built one", ch, s, 1, 0,
        { walls = true, worldObjects = true })
    strikes(0, "", "a struck wall is gone, and a wall not allowed keeps its fence", ch, s, 1, 0,
        { worldObjects = true })
    ch, s = fresh()
    local built = onEdge(1, 0, "W", "twall", Obj("IsoThumpable", { sprite = "built" }))
    strikes(0, "", "a player-built wall follows playerBuilt, not walls", ch, s, 1, 0, { walls = true })
    strikes(1, "destroy built|sound IsoThumpableBreak 1,0", "... and breaks with playerBuilt", ch, s, 1, 0,
        { playerBuilt = true })
    check(built.index == -1, "environment: the sledgehammer removed it")
    ch, s = fresh()
    local void = onEdge(0, 1, "N", "wall", Obj("IsoObject", { sprite = "void" }))
    W.voidWalls[void] = "N"
    strikes(0, "", "a basement wall by the void stays", ch, s, 0, 1, { walls = true })
    W.voidWalls[void] = "W"
    strikes(1, "destroy void|sound BreakFurniture 0,1", "... checked on its own side", ch, s, 0, 1, { walls = true })
end

local function fences()
    local ch, s = fresh()
    onEdge(1, 0, "W", "fence", Obj("IsoObject", { sprite = "fence_1" }))
    strikes(0, "", "a fence needs worldObjects", ch, s, 1, 0, { walls = true, doorsAndWindows = true })
    strikes(1, "destroy fence_1|sound BreakFurniture 1,0", "a fence breaks with worldObjects", ch, s, 1, 0,
        { worldObjects = true })
    ch, s = fresh()
    onEdge(1, 0, "W", "fence", Obj("IsoObject", { sprite = "d_fence" }))
    strikes(0, "", "a protected sprite stays", ch, s, 1, 0, { worldObjects = true })
    ch, s = fresh()
    onEdge(1, 0, "W", "fence", Obj("IsoObject", { sprite = "vegetation_hedge" }))
    strikes(0, "", "a vegetation sprite stays", ch, s, 1, 0, { worldObjects = true })
    ch, s = fresh()
    onEdge(1, 0, "W", "fence", Obj("IsoObject", { sprite = "vegetation_indoor_1" }))
    strikes(1, "destroy vegetation_indoor_1|sound BreakFurniture 1,0", "an indoor plant sprite doesn't", ch, s,
        1, 0, { worldObjects = true })
end

local function safehouses()
    local ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    W.safe[sq(1, 0)] = true
    strikes(0, "", "a safehouse the character doesn't belong to stays", ch, s, 1, 0, { doorsAndWindows = true })
    ch.allowed = true
    strikes(1, "destroy IsoDoor|sound IsoDoorBreak 1,0", "... and one they belong to doesn't", ch, s, 1, 0,
        { doorsAndWindows = true })
end

local function fire()
    local ch, s = fresh()
    local door = onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    sq(1, 0).tree = Obj("IsoTree", { sprite = "tree" })
    strikes(1, "fire 1,0 true 100", "fire: one fire beyond, once, instead of breaking", ch, s, 1, 0,
        { doorsAndWindows = true, fire = true, vegetation = true })
    check(door.index == 1, "environment: fire: the door still stands")
    ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    sq(1, 0).flags.burning = true
    strikes(0, "", "fire: not where one burns", ch, s, 1, 0, { doorsAndWindows = true, fire = true })
    ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    W.safe[sq(1, 0)] = true
    strikes(0, "", "fire: not in a safehouse", ch, s, 1, 0, { doorsAndWindows = true, fire = true })
end

-- A diagonal crosses both edges, then strikes the topmost loose object beyond.
local function diagonal()
    local ch, s = fresh()
    onEdge(1, 0, "W", "door", Obj("IsoDoor", { sprite = "a" }))
    onEdge(0, 1, "N", "door", Obj("IsoDoor", { sprite = "b" }))
    onSquare(1, 1, Obj("IsoObject", { sprite = "chair" }))
    onSquare(1, 1, Obj("IsoObject", { sprite = "table" }))
    strikes(3, "destroy a|sound IsoDoorBreak 1,0|destroy b|sound IsoDoorBreak 0,1|destroy table|sound "
        .. "BreakFurniture 1,1", "diagonal: both edges and the topmost object beyond", ch, s, 1, 1,
        { doorsAndWindows = true, worldObjects = true })
    W.blocked[sq(1, 1)] = true
    strikes(0, "", "diagonal: nothing beyond when the way is blocked", ch, s, 1, 1, { worldObjects = true })
end

local function looseObjects()
    local ch, s = fresh()
    onSquare(1, 0, Obj("IsoObject", { sprite = "crate" }))
    local skipped = { Obj("IsoTree"), Obj("IsoWorldInventoryObject"), Obj("IsoThumpable", { door = true }),
        Obj("IsoObject", { wall = true }), Obj("IsoObject", { hoppable = true }),
        Obj("IsoObject", { type = "doorFrW" }),
        Obj("IsoObject", { noProps = true }), Obj("IsoObject", { flags = { solidfloor = true } }),
        Obj("IsoObject", { flags = { climbSheetN = true } }), Obj("IsoObject", { sprite = "f_floor" }) }
    for _, o in ipairs(skipped) do onSquare(1, 0, o) end
    strikes(0, "", "loose objects need worldObjects or playerBuilt", ch, s, 1, 0, { vegetation = true })
    strikes(1, "destroy crate|sound BreakFurniture 1,0", "floors, trees, doors, walls, sheets aren't loose", ch, s,
        1, 0, { worldObjects = true })
    ch, s = fresh()
    onSquare(1, 0, Obj("IsoThumpable", { sprite = "shelf" }))
    strikes(0, "", "a built object needs playerBuilt", ch, s, 1, 0, { worldObjects = true })
    strikes(1, "destroy shelf|sound IsoThumpableBreak 1,0", "... and breaks with it", ch, s, 1, 0,
        { playerBuilt = true })
    ch, s = fresh()
    onSquare(1, 0, Obj("IsoObject", { sprite = "sofa" }))
    W.safe[sq(1, 0)] = true
    strikes(0, "", "no loose object in a safehouse", ch, s, 1, 0, { worldObjects = true })
end

local function vegetation()
    local ch, s = fresh()
    sq(1, 0).tree = Obj("IsoTree", { sprite = "pine" })
    onSquare(1, 0, Obj("IsoObject", { sprite = "grass", flags = { canBeRemoved = true } }))
    onSquare(1, 0, Obj("IsoObject", { sprite = "bush", flags = { canBeCut = true } }))
    strikes(0, "", "vegetation needs its rule", ch, s, 1, 0, { worldObjects = false })
    strikes(2, "topple pine|remove bush|remove grass|sound BreakPlant 1,0", "trees fall, bushes and grass go", ch, s,
        1, 0, { vegetation = true })
    ch, s = fresh()
    onSquare(1, 0, Obj("IsoObject", { sprite = "grass", flags = { canBeRemoved = true } }))
    W.server = true
    strikes(1, "remove grass|serverSound RemovePlant 1,0", "grass alone: its sound, sent from a server", ch, s, 1,
        0, { vegetation = true })
    ch, s = fresh()
    sq(1, 0).tree = Obj("IsoTree", { sprite = "oak" })
    W.safe[sq(1, 0)] = true
    strikes(0, "", "no vegetation cleared in a safehouse", ch, s, 1, 0, { vegetation = true })
end

-- The sledgehammer code wears the held weapon; the tool's condition is put back and synced.
local function tool()
    local ch, s = fresh()
    W.tool = { cond = 10 }
    function W.tool:getCondition() return self.cond end
    function W.tool:setCondition(c) say("setCondition " .. c) self.cond = c end
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    W.wear = true
    strikes(1, "destroy IsoDoor|sound IsoDoorBreak 1,0|setCondition 10|syncItem 10", "a worn tool is put back",
        ch, s, 1, 0, { doorsAndWindows = true, tool = W.tool })
    onEdge(1, 0, "W", "door", Obj("IsoDoor"))
    W.wear, W.log = false, {}
    strikes(1, "destroy IsoDoor|sound IsoDoorBreak 1,0", "an unworn one is left alone", ch, s, 1, 0,
        { doorsAndWindows = true, tool = W.tool })
end

local function damaged(msg, want, ...)
    local r = pack(SF.damageObject(...))
    local ok = r.n == 2 and r[1] == want[1]
    if type(want[2]) == "table" then
        ok = ok and type(r[2]) == "table" and r[2].before == want[2].before and r[2].after == want[2].after
            and r[2].broke == want[2].broke
    else
        ok = ok and r[2] == want[2]
    end
    check(ok, "environment: damage: " .. msg .. " (got " .. r.n .. " " .. tostring(r[1]) .. ")")
end

local function damage()
    local ch = fresh()
    local shelf = onSquare(0, 0, Obj("IsoThumpable", { sprite = "shelf", health = 10, max = 100 }))
    local printed = W.printed
    local quiet = onSquare(1, 0, Obj("IsoThumpable", { sprite = "crate", health = 50, max = 100 }))
    local before = #printed
    SF.damageObject(ch, quiet, 5)
    check(#printed == before, "environment: damage: no log line unless SF.trace is on")
    local trace = SF.trace; SF.trace = true
    damaged("a built object at none left breaks as the sledgehammer does", { true,
        { before = 10, after = 0, broke = true } }, ch, shelf, 14.6)
    SF.trace = trace
    check(logged() == "destroy shelf|sound IsoThumpableBreak 0,0" and printed[#printed]
        == "[StyleFramework] object_damaged object=shelf before=10 after=0 broke=true",
        "environment: damage: the sledgehammer and the log line [" .. logged() .. "] " .. tostring(printed[#printed]))
    local door = onSquare(0, 0, Obj("IsoDoor", { health = 100, max = 400 }))
    W.safe[sq(0, 0)] = true
    damaged("not in a safehouse", { false, "safehouse" }, ch, door, 10)
    damaged("no character: no safehouse check", { true, { before = 100, after = 89, broke = false } }, nil, door,
        10.5)
    check(door.synced == 0, "environment: damage: single player doesn't sync")
    W.server = true
    damaged("on a server", { true, { before = 89, after = 79, broke = false } }, nil, door, 10.4)
    check(door.synced == 1, "environment: damage: a server syncs it to clients")
    local plank = onSquare(0, 0, Obj("IsoBarricade", { health = 5, max = 1000 }))
    function plank:Damage(a) self.health = self.health - a if self.health <= 0 then self.index = -1 end end
    damaged("a barricade's own code takes the plank", { true, { before = 5, after = 0, broke = true } }, nil, plank,
        7)
    damaged("a gone barricade has no health", { false, "no_health" }, nil, plank, 7)
    W.client = true
    damaged("not on a client", { false, "client" }, nil, door, 1)
end

-- What stops a shot on the edge from (0, 0) to its neighbour (dx, dy), objects standing on the owning square. Walking
-- is blocked there (isBlockedTo) whatever they are.
local function shots()
    local function flags(...)
        local f = {}
        for _, name in ipairs({ ... }) do f[name] = true end
        return { flags = f }
    end
    local function case(msg, want, dx, dy, ...)
        fresh()
        local from, to = sq(0, 0), sq(dx, dy)
        local owner = (dx > 0 or dy > 0) and to or from
        for _, obj in ipairs({ ... }) do onSquare(owner.x, owner.y, obj) end
        W.blocked[to] = true
        check(SF.edgeBlocks(from, to, dx, dy) == want and SF.lowEdge(from, to, dx, dy) == not want,
            "environment: shots: " .. msg)
    end
    local function low(side) return Obj("IsoObject", flags("Hoppable" .. side, "collide" .. side)) end
    local function wall(side) return Obj("IsoObject", flags("collide" .. side)) end
    case("over a low fence, east", false, 1, 0, low("W"))
    case("over a low fence, west", false, -1, 0, low("W"))
    case("over a low fence, south", false, 0, 1, low("N"))
    case("over a low fence, north", false, 0, -1, low("N"))
    case("not through a wall", true, 1, 0, wall("W"))
    case("not over a tall fence", true, 1, 0, Obj("IsoObject", flags("TallHoppableW", "collideW")))
    case("not where a wall stands behind the low fence", true, 1, 0, low("W"), wall("W"))
    case("a low fence on the square's other edge doesn't count", true, 1, 0, low("N"), wall("W"))
    case("a wall on the square's other edge doesn't count", false, 1, 0, low("W"), wall("N"))
    case("over a built low fence", false, 1, 0, Obj("IsoThumpable", { hoppable = true }))
    case("over a closed low gate", false, 1, 0, Obj("IsoDoor", flags("HoppableW")))
    case("not through a closed door", true, 1, 0, Obj("IsoDoor"))
    case("not through a closed window over a low wall", true, 1, 0, low("W"), Obj("IsoWindow"))
    case("nothing known there: stopped", true, 1, 0)
    fresh()
    local from, to = sq(0, 0), sq(1, 0)
    onSquare(1, 0, low("W"))
    W.blocked[to], W.stairs = true, to
    check(SF.edgeBlocks(from, to, 1, 0), "environment: shots: a staircase still stops it")
    fresh()
    onSquare(0, 0, Obj("IsoObject", flags("vegitation", "canBeCut")))
    check(not SF.edgeBlocks(sq(0, 0), sq(1, 0), 1, 0), "environment: shots: a bush or hedge stops nothing")
end

local function body()
    shots()
    refusals()
    directions()
    openingsAndWalls()
    fences()
    safehouses()
    fire()
    diagonal()
    looseObjects()
    vegetation()
    tool()
    damage()
end

return function(t)
    check = t.check
    SF = require "StyleFramework/SF_Environment"
    local was = {}
    for _, name in ipairs(STUBBED) do was[name] = _G[name] end
    local wasAction = package.loaded[ACTION]
    install(was)
    local ok, err = pcall(body)
    for _, name in ipairs(STUBBED) do _G[name] = was[name] end
    package.loaded[ACTION] = wasAction
    if not ok then error(err, 0) end
end
