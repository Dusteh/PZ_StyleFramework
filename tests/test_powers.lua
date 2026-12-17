-- Characterization tests of SF_Powers.lua's SF.charactersInArea (radius, ordering, except/cone/sight/mindful/
-- players/wants/max), SF.reachPoint (stopping short of walls, holes, busy squares and edges; hops) and the timed
-- statuses (SF.applyStatus/hasStatus/clearStatus/forgetCharacter, Powers.statusTick/pacified/pacifiedGuard, now in
-- SF_Statuses.lua): every return's values and arity, and what is logged. Loaded by tests/offline.lua (T: check).
-- Stubs instanceof, getCell, getTimestampMs, isClient and isServer; all put back at the end (also on error).

local check, SF, P

local function pack(...)
    return { n = select("#", ...), ... }
end

local function listOf(items)
    return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end

-- A stub world: squares only on floor 0 (w.holes: none there), walls (not free, blocked to), busy squares (not
-- free), hops, and extra moving objects per square.
local function Square(w, x, y)
    local key = x .. "," .. y
    local s = { x = x, y = y }
    function s:getX() return self.x end
    function s:getY() return self.y end
    function s:getZ() return 0 end
    function s:isBlockedTo(o)
        local to = o.x .. "," .. o.y
        return w.walls[to] == true or w.walls[key] == true or w.hops[to] == true
    end
    function s:isFree(countChars)
        if w.walls[key] == true then return false end
        if countChars then return w.busy[key] ~= true end
        return true
    end
    function s:isStairBlockedTo() return false end
    function s:getObjects() -- a low fence on its west edge where w.hops says
        local fence = { getProperties = function() return { has = function(_, f) return f == "HoppableW" end } end }
        return listOf(w.hops[key] and { fence } or {})
    end
    function s:getDoorOrWindow() return nil end
    function s:getGarageDoor() return nil end
    function s:getThumpableWall() return nil end
    function s:getWall() return nil end
    function s:getHoppable() return nil end
    function s:getStaticMovingObjects()
        local here = {}
        for _, b in ipairs(w.corpses) do
            if math.floor(b.x) == x and math.floor(b.y) == y then here[#here + 1] = b end
        end
        return listOf(here)
    end
    function s:removeCorpse(b, remote)
        for i, o in ipairs(w.corpses) do if o == b then table.remove(w.corpses, i) end end
        w.removed[#w.removed + 1] = { b = b, remote = remote }
    end
    function s:getMovingObjects()
        local here = {}
        for _, b in ipairs(w.bodies) do
            if math.floor(b.x) == x and math.floor(b.y) == y then here[#here + 1] = b end
        end
        for _, o in ipairs(w.extra[key] or {}) do here[#here + 1] = o end
        return listOf(here)
    end
    return s
end

local function World()
    local w = { walls = {}, busy = {}, holes = {}, hops = {}, extra = {}, squares = {}, bodies = {}, corpses = {},
        removed = {} }
    function w.sq(x, y, z)
        local key = x .. "," .. y
        if z ~= 0 or w.holes[key] then return nil end
        w.squares[key] = w.squares[key] or Square(w, x, y)
        return w.squares[key]
    end
    return w
end

local function Char(w, name, kind, x, y, fields)
    local c = { ["class"] = kind, name = name, x = x, y = y, vars = {}, useless = false, md = {} }
    for k, v in pairs(fields or {}) do c[k] = v end
    function c:getX() return self.x end
    function c:getY() return self.y end
    function c:getZ() return 0 end
    function c:setX(v) self.x = v end
    function c:setY(v) self.y = v end
    function c:isDead() return self.dead == true end
    function c:getModData() return self.md end
    function c:isExistInTheWorld() return self.removed ~= true end
    function c:isUseless() return self.useless end
    function c:setUseless(v) self.useless = v end
    function c:setTarget(v) self.target, self.targetSets = v, (self.targetSets or 0) + 1 end
    function c:pathToLocationF(px, py) self.pathTo, self.paths = { px, py }, (self.paths or 0) + 1 end
    if not c.noBan then
        function c:isBannedAttacking() return self.banned == true end
        function c:setBannedAttacking(v) self.banned = v end
    end
    if not c.ghost then w.bodies[#w.bodies + 1] = c end
    return c
end

local function names(list)
    local out = {}
    for i, c in ipairs(list) do out[i] = c.name end
    return table.concat(out, ",")
end

-- charactersInArea --------------------------------------------------------------------------------------------

local function areaCast(w)
    local c = { w = w }
    c.me = Char(w, "me", "IsoPlayer", 10.5, 10.5, { isPlayer = true })
    c.a = Char(w, "a", "IsoZombie", 12.5, 10.5)                    -- d 2, east, mindless
    c.b = Char(w, "b", "IsoZombie", 10.5, 11.5, { piNpc = true })  -- d 1, south, an NPC
    c.p = Char(w, "p", "IsoPlayer", 7.6, 10.5, { isPlayer = true }) -- d 2.9, west, a real player
    c.s = Char(w, "s", "IsoPlayer", 10.5, 8.0, { piNpc = true })   -- d 2.5, north, an NPC player body
    c.e = Char(w, "e", "IsoZombie", 10.5, 13.5)                    -- d 3, on the edge
    Char(w, "far", "IsoZombie", 14.5, 10.5)
    Char(w, "dead", "IsoZombie", 11.5, 10.5, { dead = true })
    w.extra["10,11"] = { c.a, { name = "thing" } } -- a seen twice; not a character
    return c
end

local function area(...)
    local r = pack(SF.charactersInArea(...))
    check(r.n == 1 and type(r[1]) == "table", "powers area: one value, a list")
    return names(r[1])
end

local function areaBasics(c)
    check(area(10.5, 10.5, 0, 3) == "me,b,a,s,p,e", "powers area: nearest first, edge kept, dead/far not, once each")
    check(area(10.5, 10.5, 0.7, 3, {}) == "me,b,a,s,p,e", "powers area: z floored (" .. area(10.5, 10.5, 0.7, 3) .. ")")
    check(area(10.5, 10.5, 0, 3, { except = c.me }) == "b,a,s,p,e", "powers area: except")
    check(area(10.5, 10.5, 0, 2.99, { except = c.me }) == "b,a,s,p", "powers area: radius")
    check(area(10.5, 10.5, 1, 3) == "", "powers area: no squares on that floor")
    check(area(10.5, 10.5, 0, 3, { max = 2 }) == "me,b", "powers area: max")
    check(area(10.5, 10.5, 0, 3, { max = 0 }) == "", "powers area: max 0")
    check(area(10.5, 10.5, 0, 3, { max = 99 }) == "me,b,a,s,p,e", "powers area: max over")
end

local function areaCones(c)
    check(area(10.5, 10.5, 0, 3, { cone = { 0, 1, 60 } }) == "me,b,e", "powers area: cone south (caster at 0)")
    check(area(10.5, 10.5, 0, 3, { except = c.me, cone = { 1, 0 } }) == "a", "powers area: cone east, 90 default")
    check(area(10.5, 10.5, 0, 3, { except = c.me, cone = { 1, 0, 180 } }) == "a",
        "powers area: cone 180 drops the exact sides")
    check(area(10.5, 10.5, 0, 3, { except = c.me, cone = { 1, 0, 181 } }) == "b,a,s,e",
        "powers area: cone 181 keeps the sides")
    check(area(10.5, 10.5, 0, 3, { except = c.me, cone = { 0, 0, 10 } }) == "b,a,s,p,e",
        "powers area: a cone with no way is everything")
    check(area(10.5, 10.5, 0, 3, { except = c.me, cone = { -1, 0, 10 } }) == "p", "powers area: cone west")
end

local function areaFilters(c)
    check(area(10.5, 10.5, 0, 3, { mindful = true }) == "me,b,s,p", "powers area: mindful skips the mindless")
    check(area(10.5, 10.5, 0, 3, { players = false }) == "b,a,s,e", "powers area: players = false")
    check(area(10.5, 10.5, 0, 3, { players = true }) == "me,b,a,s,p,e", "powers area: players = true")
    local asked = {}
    local got = area(10.5, 10.5, 0, 3, { except = c.me, cone = { 0, 1, 60 },
        wants = function(o) asked[#asked + 1] = o.name return o ~= c.e end })
    table.sort(asked)
    check(got == "b" and table.concat(asked, ",") == "b,e", "powers area: wants, after the cone (" .. got .. ")")
    c.w.walls["12,10"] = true
    check(area(10.5, 10.5, 0, 3, { except = c.me }) == "b,s,p,e", "powers area: walls hide (sight)")
    check(area(10.5, 10.5, 0, 3, { except = c.me, sight = false }) == "b,a,s,p,e", "powers area: sight = false")
    c.w.walls["12,10"] = nil
    c.w.holes["7,10"] = true
    check(area(10.5, 10.5, 0, 3, { except = c.me, sight = false }) == "b,a,s,e", "powers area: no square, no one")
    c.w.holes["7,10"] = nil
end

local function charactersInArea(w)
    local c = areaCast(w)
    areaBasics(c)
    areaCones(c)
    areaFilters(c)
    w.bodies, w.extra = {}, {}
end

-- reachPoint ------------------------------------------------------------------------------------------------------

local function reach(...)
    local r = pack(SF.reachPoint(...))
    return r.n, r[1], r[2]
end

local function near(a, b)
    return a ~= nil and math.abs(a - b) < 1e-9
end

local function reachStraight(w)
    local n, x, y = reach(10.5, 10.5, 12.5, 10.5, 0)
    check(n == 2 and near(x, 12.5) and near(y, 10.5), "powers reach: all the way when clear")
    n, x, y = reach(10.5, 10.5, 12.5, 10.5, 0, {})
    check(n == 2 and near(x, 12.5) and near(y, 10.5), "powers reach: opts {}")
    w.walls["15,10"] = true
    n, x, y = reach(10.5, 10.5, 17.5, 10.5, 0)
    check(n == 2 and near(x, 14.75) and near(y, 10.5), "powers reach: stops before a wall " .. tostring(x))
    w.walls["15,10"] = nil
    w.busy["12,10"] = true
    n, x = reach(10.5, 10.5, 17.5, 10.5, 0)
    check(n == 2 and near(x, 11.75), "powers reach: stops before someone in the way " .. tostring(x))
    n, x, y = reach(11.9, 10.5, 17.5, 10.5, 0)
    check(n == 2 and x == nil and y == nil, "powers reach: not even a step -> nil, nil")
    w.busy["12,10"] = nil
    w.busy["10,10"] = true
    n, x, y = reach(10.5, 10.5, 12.5, 10.5, 0)
    check(n == 2 and near(x, 12.5) and near(y, 10.5), "powers reach: ignores the caster on the starting square")
    w.busy["10,10"] = nil
    w.holes["13,10"] = true
    n, x = reach(10.5, 10.5, 17.5, 10.5, 0)
    check(n == 2 and near(x, 12.75), "powers reach: stops before a hole " .. tostring(x))
    n, x = reach(10.5, 10.5, 17.5, 10.5, 0, { hop = true, gap = true })
    check(n == 2 and near(x, 17.5), "powers reach: gap=true crosses a hole to solid ground beyond " .. tostring(x))
    n, x = reach(10.5, 10.5, 13.5, 10.5, 0, { hop = true, gap = true })
    check(n == 2 and near(x, 12.75), "powers reach: gap=true never lands inside the hole itself " .. tostring(x))
    n, x = reach(13.5, 10.5, 17.5, 10.5, 0)
    check(n == 1 and x == nil, "powers reach: no start square -> one nil")
    w.holes["13,10"] = nil
end

local function reachNone()
    local n, x = reach(10.5, 10.5, 10.505, 10.5, 0)
    check(n == 1 and x == nil, "powers reach: no length -> one nil")
    n, x = reach(10.5, 10.5, 12.5, 10.5, 0.5)
    check(n == 1 and x == nil, "powers reach: z not floored -> one nil")
    local m, nx, ny = reach(10.5, 10.5, 10.5, 8.5, 0)
    check(m == 2 and nx == 10.5 and near(ny, 8.5), "powers reach: north")
end

local function reachEdges(w)
    local edgeBlocks = SF.edgeBlocks
    w.hops["13,10"] = true
    local n, x = reach(10.5, 10.5, 14.5, 10.5, 0)
    check(n == 2 and near(x, 12.75), "powers reach: a fence stops a step " .. tostring(x))
    n, x = reach(10.5, 10.5, 14.5, 10.5, 0, { hop = true })
    check(n == 2 and near(x, 14.5), "powers reach: ... not a hop " .. tostring(x))
    check(SF.clearLine(10.5, 10.5, 14.5, 10.5, 0), "powers: a shot goes over a low fence")
    w.hops["13,10"] = nil
    SF.edgeBlocks = function(_, b) return b.x == 13 end
    n, x = reach(10.5, 10.5, 14.5, 10.5, 0, { hop = true })
    check(n == 2 and near(x, 12.75), "powers reach: no hop there, stopped")
    SF.edgeBlocks = function(a, b, ex, ey) return ey == 1 and b.y == 11 and a.x == 11 end
    n, x = reach(10.5, 10.5, 12.5, 12.5, 0)
    check(n == 2 and x < 11 and x > 10.5, "powers reach: a diagonal stopped on its y edge " .. tostring(x))
    SF.edgeBlocks = edgeBlocks
    w.holes["11,10"] = true
    n, x = reach(10.5, 10.5, 12.5, 12.5, 0)
    check(n == 2 and x < 11 and x > 10.5, "powers reach: a diagonal with no square beside stops")
    w.holes["11,10"] = nil
    n, x = reach(10.5, 10.5, 12.5, 12.5, 0)
    check(n == 2 and near(x, 12.5), "powers reach: a clear diagonal")
end

-- Statuses ----------------------------------------------------------------------------------------------------------

local function registerKind(c)
    local calls = {}
    c.calls = calls
    SF.registerNpcKind("powerspin", { is = function(ch) return ch.piNpc == true end,
        status = function(npc, name, on)
            calls[#calls + 1] = npc.name .. ":" .. name .. ":" .. tostring(on)
            return npc.own == true
        end })
end

local function statusCast(c)
    local w = c.w
    c.zed = Char(w, "zed", "IsoZombie", 20.5, 20.5)
    c.npc = Char(w, "npc", "IsoZombie", 22.5, 20.5, { piNpc = true })
    c.own = Char(w, "own", "IsoZombie", 24.5, 20.5, { piNpc = true, own = true })
    c.surv = Char(w, "surv", "IsoPlayer", 26.5, 20.5, { piNpc = true, isPlayer = true })
    c.pl = Char(w, "pl", "IsoPlayer", 28.5, 20.5, { isPlayer = true })
end

local function same(r, n, a, b)
    return r.n == n and r[1] == a and r[2] == b
end

local function statusRefusals(c)
    check(same(pack(SF.applyStatus(c.zed, "bogus", 1000)), 2, false, "unknown"), "powers status: unknown")
    check(same(pack(SF.applyStatus(nil, "bogus", 1000)), 2, false, "unknown"), "powers status: unknown first")
    check(same(pack(SF.applyStatus(nil, "frozen", 1000)), 2, false, "dead"), "powers status: no target")
    c.zed.dead = true
    check(same(pack(SF.applyStatus(c.zed, "frozen", 1000)), 2, false, "dead"), "powers status: dead")
    c.zed.dead = false
    check(same(pack(SF.applyStatus(c.zed, "calm", 1000)), 2, false, "mindless"), "powers status: calm mindless")
    check(same(pack(SF.applyStatus(c.zed, "fleeing", 1000)), 2, false, "mindless"), "powers status: flee mindless")
    check(same(pack(SF.applyStatus(c.pl, "calm", 1000)), 2, false, "refused"), "powers status: not an NPC")
    check(same(pack(SF.applyStatus(c.npc, "calm", 0)), 1, true), "powers status: calm 0 ms")
    check(same(pack(SF.hasStatus(c.npc, "calm")), 1, true), "powers status: has")
    check(same(pack(SF.hasStatus(nil, "calm")), 1, false), "powers status: has nil")
    check(same(pack(SF.hasStatus(c.zed, "calm")), 1, false), "powers status: has not")
    check(pack(P.statusTick()).n == 0 and not SF.hasStatus(c.npc, "calm"), "powers status: 0 ms ends on the tick")
    check(pack(P.statusTick()).n == 0, "powers status: an idle tick returns nothing")
end

local function statusFreeze(c)
    local zed = c.zed
    zed.useless, zed.target = true, c.pl
    local printed = c.clearPrinted()
    check(same(pack(SF.applyStatus(zed, "frozen", 1000)), 1, true) and zed.useless and zed.target == nil,
        "powers freeze: a zombie, useless and no target")
    local line = printed[#printed] or ""
    check(#printed == 1 and line:find("[StyleFramework] status_applied ", 1, true) == 1
        and line:find(" status=frozen", 1, true) and line:find(" ms=1000", 1, true)
        and line:find(" npc=-", 1, true) and #line == #"[StyleFramework] status_applied status=frozen ms=1000 npc=-",
        "powers freeze: logged: " .. line)
    check(same(pack(SF.applyStatus(zed, "frozen", 500)), 1, true) and #printed == 1, "powers freeze: again, no log")
    zed.x, zed.target = 21.5, c.pl
    c.now = c.now + 900
    P.statusTick()
    check(zed.x == 20.5 and zed.target == nil and SF.hasStatus(zed, "frozen"), "powers freeze: held, max kept")
    check(same(pack(SF.applyStatus(zed, "frozen", 500)), 1, true), "powers freeze: extended")
    c.now = c.now + 300
    P.statusTick()
    check(SF.hasStatus(zed, "frozen"), "powers freeze: ... past the first end")
    c.now = c.now + 200
    P.statusTick()
    check(not SF.hasStatus(zed, "frozen") and zed.useless == true, "powers freeze: ends, put back as it was")
    zed.useless = false
    SF.applyStatus(zed, "frozen", 1000)
    zed.dead = true
    P.statusTick()
    check(not SF.hasStatus(zed, "frozen") and zed.useless == true, "powers freeze: a dead one ends, not put back")
    zed.dead, zed.useless = false, false
end

local function statusSurvivors(c)
    local pl, surv, calls = c.pl, c.surv, c.calls
    pl.banned = true
    check(SF.applyStatus(pl, "frozen", 1000) and pl.banned == true, "powers freeze: a player body")
    pl.x = 29.5
    P.statusTick()
    check(pl.x == 28.5 and pl.targetSets == nil, "powers freeze: held, its target untouched")
    check(pack(SF.clearStatus(pl, "frozen")).n == 0 and pl.banned == true, "powers freeze: cleared, put back")
    check(pack(SF.clearStatus(pl, "frozen")).n == 0, "powers status: clearing nothing")
    local ghost = Char(c.w, "ghost", "IsoPlayer", 30.5, 20.5, { noBan = true, ghost = true })
    check(SF.applyStatus(ghost, "frozen", 10) == true, "powers freeze: a body with no attack ban")
    SF.clearStatus(ghost, "frozen")
    check(SF.applyStatus(surv, "frozen", 1000) and surv.banned and calls[#calls] == "surv:frozen:true",
        "powers freeze: an NPC kind asked first, the default when it declines")
    SF.clearStatus(surv, "frozen")
    check(surv.banned == false and calls[#calls] == "surv:frozen:true", "powers freeze: default undo, kind not asked")
    check(SF.applyStatus(surv, "calm", 1000) and surv.targetSets == nil, "powers calm: a player-bodied NPC")
    SF.clearStatus(surv, "calm")
    check(SF.applyStatus(c.own, "frozen", 1000) and not c.own.useless and calls[#calls] == "own:frozen:true",
        "powers freeze: its kind's own way")
    SF.clearStatus(c.own, "frozen")
    check(calls[#calls] == "own:frozen:false", "powers freeze: ... ended its kind's way")
end

local function statusMind(c)
    local npc, pl = c.npc, c.pl
    npc.target = pl
    check(SF.applyStatus(npc, "calm", 1000) and npc.target == nil, "powers calm: a zombie-bodied NPC drops its target")
    check(same(pack(P.pacified(npc)), 1, true) and same(pack(P.pacified(nil)), 1, false)
        and same(pack(P.pacified(pl)), 1, false), "powers calm: pacified")
    check(same(pack(P.pacifiedGuard({ attacker = npc })), 1, true), "powers calm: the guard stops its hits")
    check(pack(P.pacifiedGuard({ attacker = pl })).n == 0 and pack(P.pacifiedGuard({})).n == 0,
        "powers calm: ... and returns nothing otherwise")
    check(SF.judgeHit({ attacker = npc, target = pl, source = "test" }) == true, "powers calm: the hit guard is on")
    npc.target = pl
    P.statusTick()
    check(npc.target == nil, "powers calm: kept without a target")
    SF.clearStatus(npc, "calm")
    check(SF.applyStatus(npc, "fleeing", 5000, pl) and npc.paths == nil, "powers flee: from a source")
    P.statusTick()
    check(npc.paths == 1 and near(npc.pathTo[1], 22.5 - 8) and near(npc.pathTo[2], 20.5), "powers flee: walks off")
    c.now = c.now + 999
    P.statusTick()
    check(npc.paths == 1, "powers flee: not again too soon")
    c.now = c.now + 1
    P.statusTick()
    check(npc.paths == 2, "powers flee: again a second later")
    SF.clearStatus(npc, "fleeing")
    local still = Char(c.w, "still", "IsoZombie", 28.5, 20.5, { piNpc = true, ghost = true })
    SF.applyStatus(still, "fleeing", 5000, pl)
    SF.applyStatus(npc, "fleeing", 5000)
    P.statusTick()
    check(still.paths == nil and npc.paths == 2, "powers flee: nowhere to run from, no walk")
    SF.clearStatus(still, "fleeing")
    SF.clearStatus(npc, "fleeing")
end

local function statusUnaware(c)
    local zed, target, hidden, other = c.zed, nil, { id = "hidden" }, { id = "other" }
    local hadGet, hadSet = zed.getTarget, zed.setTarget
    zed.getTarget, zed.setTarget = function() return target end, function(_, v) target = v end
    check(same(pack(SF.applyStatus(zed, "unaware", 1000)), 2, false, "refused"), "powers unaware: of nobody, refused")
    check(SF.applyStatus(zed, "unaware", 1000, hidden) == true, "powers unaware: a zombie")
    target = hidden
    P.statusTick()
    check(target == nil, "powers unaware: it loses the one it's unaware of")
    target = other
    P.statusTick()
    check(target == other, "powers unaware: and goes after anyone else")
    SF.clearStatus(zed, "unaware")
    target = hidden
    P.statusTick()
    check(target == hidden and not SF.hasStatus(zed, "unaware"), "powers unaware: over, it finds them again")
    zed.getTarget, zed.setTarget = hadGet, hadSet
end

local function statusBodies(c)
    local zed = c.zed
    SF.applyStatus(zed, "frozen", 5000)
    zed.md = {}
    local printed = c.clearPrinted()
    zed.x = 23
    check(pack(P.statusTick()).n == 0 and not SF.hasStatus(zed, "frozen") and zed.x == 23 and zed.useless,
        "powers status: a reused body is dropped, not held or put back")
    local line = printed[#printed] or ""
    check(#printed == 1 and line:find("[StyleFramework] status_dropped ", 1, true) == 1
        and line:find(" status=frozen", 1, true) and line:find(" why=body_gone", 1, true), "powers status: " .. line)
    zed.useless, zed.x = false, 20.5
    SF.applyStatus(zed, "frozen", 5000)
    SF.push(zed, 19.5, 20.5, 2, 4)
    SF.push(c.pl, 27.5, 20.5, 2, 4)
    check(pack(SF.forgetCharacter(zed)).n == 0 and not SF.hasStatus(zed, "frozen") and not zed.useless
        and P.pushing() == 1, "powers status: forgetCharacter, only its own pushes")
    check(pack(SF.forgetCharacter(zed)).n == 0, "powers status: forgetting twice")
    SF.forgetCharacter(c.pl)
    check(P.pushing() == 0, "powers status: the other push dropped")
end

-- SF_Statuses.lua, loaded on its own, defines and registers nothing.
local function standalone(T)
    local path = T.shared .. "StyleFramework/SF_Statuses.lua"
    local f = io.open(path)
    if not f then return end
    f:close()
    local before = {}
    for k in pairs(_G) do before[k] = true end
    local ticks = #Events.OnTick.fns
    local ok, mod = pcall(dofile, path)
    local added = {}
    for k in pairs(_G) do if not before[k] then added[#added + 1] = tostring(k) end end
    check(ok and type(mod) == "table" and type(mod.setup) == "function", "powers statuses: a module with setup")
    check(#added == 0 and #Events.OnTick.fns == ticks, "powers statuses: no globals or events on its own: "
        .. table.concat(added, ","))
end

local function animals(c)
    local a = Char(c.w, "dog", "IsoAnimal", 40.5, 40.5, { isPlayer = true })
    a.health = 1.0
    a.alerted = true
    function a:isLocalPlayer() return true end
    function a:getHealth() return self.health end
    function a:setHealth(h) self.health = h end
    function a:setAttackedBy(by) self.attackedBy = by end
    function a:killed(by) self.killedBy = by; self.dead = true end
    function a:setIsAlerted(v) self.alerted = v end

    check(SF.isAnimal(a) == true, "powers animal: SF.isAnimal is true")
    check(instanceof(a, "IsoPlayer") == true, "powers animal: IsoAnimal extends IsoPlayer")
    check(SF.isRealPlayer(a) == false, "powers animal: not mistaken for a real player")
    local near = SF.charactersInArea(40.5, 40.5, 0, 2, { players = false })
    check(#near == 1 and near[1] == a, "powers animal: included in charactersInArea with players=false")
    check(SF.knockDown(a, c.pl) == false, "powers animal: knockDown skips human fall anims")
    check(SF.applyStatus(a, "frozen", 1000, c.pl) == true and a.banned == true, "powers animal: frozen holds & bans")
    SF.clearStatus(a, "frozen")
    check(a.banned == false, "powers animal: frozen undo restores attack ban")
    check(SF.applyStatus(a, "calm", 1000, c.pl) == true and a.banned == true and a.alerted == false,
        "powers animal: calm bans attacking and un-alerts")
    SF.clearStatus(a, "calm")
    check(a.banned == false, "powers animal: calm undo restores attack ban")
    check(SF.damageCharacter(c.pl, a, 0.4, 0) == true and math.abs(a.health - 0.6) < 1e-4 and a.attackedBy == c.pl,
        "powers animal: non-lethal damage lowers health and records attacker")
    check(SF.damageCharacter(c.pl, a, 1.0, 0) == true and a.health == 0 and a.killedBy == c.pl,
        "powers animal: lethal damage sets health to 0 and calls killed(attacker)")

    -- Companion animal (e.g. owned CompanionDog): spared by default, hit when AbilitiesHitCompanionAnimals is true.
    local pet = Char(c.w, "pet", "IsoAnimal", 41.5, 40.5, { isPlayer = true })
    pet.health = 1.0
    pet.md.CompanionDogs = { ownerKey = "p1", ownerName = "dustin" }
    function pet:getHealth() return self.health end
    function pet:setHealth(h) self.health = h end
    function c.pl:getUsername() return "dustin" end
    local realSb = SandboxVars
    SandboxVars = { StyleFramework = { AbilitiesHitCompanionAnimals = false } }
    check(SF.isCompanionAnimal(pet, c.pl) == true, "powers animal: owned CompanionDog is recognized as companion")
    check(SF.mayHitAnimal(c.pl, pet) == false, "powers animal: companion spared by default")
    local areaOff = SF.charactersInArea(41.5, 40.5, 0, 2, { except = c.pl, players = false })
    check(#areaOff == 0, "powers animal: companion excluded from charactersInArea with players=false")
    check(SF.damageCharacter(c.pl, pet, 0.5, 0) == false and pet.health == 1.0,
        "powers animal: damageCharacter spares companion by default")
    SandboxVars.StyleFramework.AbilitiesHitCompanionAnimals = true
    check(SF.mayHitAnimal(c.pl, pet) == true, "powers animal: sandbox option allows hitting companion")
    local areaOn = SF.charactersInArea(41.5, 40.5, 0, 2, { except = c.pl, players = false })
    check(#areaOn == 1 and areaOn[1] == pet, "powers animal: sandbox option includes companion in area")
    check(SF.damageCharacter(c.pl, pet, 0.4, 0) == true and math.abs(pet.health - 0.6) < 1e-4,
        "powers animal: sandbox option allows damaging companion")
    SandboxVars = realSb
end

local function multiFloor(c)
    local w = c.w
    local zLow = Char(w, "zlow", "IsoZombie", 54.5, 50.5)
    zLow.z = 0
    function zLow:getZ() return self.z end
    local solidAt = {}
    local airAt = {} -- "x,y,z": no square at all there (open air off a roof's edge)
    local edgeAt = {} -- "x,y,z": what stands on that square's west edge: "HoppableW" (low) or "collideW" (a wall)
    local realCell = getCell
    local function mkSq(x, y, z)
        if z == 0 then return w.sq(x, y, 0) end
        if airAt[x .. "," .. y .. "," .. z] then return nil end
        local sq = { x = x, y = y, z = z }
        function sq:getX() return self.x end
        function sq:getY() return self.y end
        function sq:getZ() return self.z end
        function sq:isBlockedTo(other)
            local east = other.x > self.x and other or self
            return edgeAt[east.x .. "," .. east.y .. "," .. east.z] ~= nil
        end
        function sq:isStairBlockedTo() return false end
        function sq:getDoorOrWindow() return nil end
        function sq:getGarageDoor() return nil end
        function sq:getThumpableWall() return nil end
        function sq:getWall() return nil end
        function sq:getHoppable() return nil end
        function sq:getObjects()
            local flag = edgeAt[self.x .. "," .. self.y .. "," .. self.z]
            if not flag then return listOf({}) end
            return listOf({ { getProperties = function() return { has = function(_, f) return f == flag end } end } })
        end
        function sq:getMovingObjects() return listOf({}) end
        function sq:isFree() return true end
        function sq:TreatAsSolidFloor() return solidAt[self.x .. "," .. self.y .. "," .. self.z] == true end
        return sq
    end
    getCell = function() return { getGridSquare = function(_, x, y, z) return mkSq(x, y, z) end } end
    check(SF.clearLine(50.5, 50.5, 54.5, 50.5, 1, 0) == true,
        "powers 3d: clearLine passes down a floor over open air")
    -- Off a roof (50 to 52 on floor 1): past its edge there's no square at all, and the line goes on down through it,
    -- over a low wall on the edge, not through a high one.
    for x = 53, 60 do airAt[x .. ",50,1"] = true end
    check(SF.clearLine(50.5, 50.5, 57.5, 50.5, 1, 0) == true,
        "powers 3d: clearLine goes off a roof's edge into open air and down")
    check(SF.clearLine(50.5, 50.5, 57.5, 50.5, 1) == true, "powers 3d: and on, level, through the open air")
    edgeAt["52,50,1"] = "HoppableW"
    check(SF.clearLine(50.5, 50.5, 57.5, 50.5, 1, 0) == true, "powers 3d: over a low wall on the roof's edge")
    edgeAt["52,50,1"] = "collideW"
    check(SF.clearLine(50.5, 50.5, 57.5, 50.5, 1, 0) == false, "powers 3d: not through a high one")
    edgeAt["52,50,1"] = nil
    for x = 53, 60 do airAt[x .. ",50,1"] = nil end
    local near = SF.charactersInArea(50.5, 50.5, 1, 5, { players = false, floors = 1 })
    local found = false
    for _, o in ipairs(near) do if o == zLow then found = true end end
    check(found, "powers 3d: charactersInArea with floors=1 finds target on lower floor")
    for x = 51, 54 do solidAt[x .. ",50,1"] = true end
    check(SF.clearLine(50.5, 50.5, 54.5, 50.5, 1, 0) == false,
        "powers 3d: solid floor blocks vertical clearLine")
    local blocked = SF.charactersInArea(50.5, 50.5, 1, 5, { players = false, floors = 1 })
    local foundBlocked = false
    for _, o in ipairs(blocked) do if o == zLow then foundBlocked = true end end
    check(not foundBlocked, "powers 3d: solid floor excludes lower-floor target from charactersInArea")
    -- Cross-floor landing & cursor aiming (up and down up to 3 floors).
    for x = 52, 56 do solidAt[x .. ",50,3"] = true end
    check(SF.validCrossFloorLanding(50.5, 50.5, 0, 53.5, 50.5, 3, 8) == true,
        "powers 3d: validCrossFloorLanding allows 3-floor leap up onto solid roof")
    check(SF.validCrossFloorLanding(53.5, 50.5, 3, 50.5, 50.5, 0, 8) == true,
        "powers 3d: validCrossFloorLanding allows 3-floor drop off roof onto open ground")
    check(SF.validCrossFloorLanding(53.5, 50.5, 3, 54.5, 50.5, 0, 8) == false,
        "powers 3d: validCrossFloorLanding refuses dropping through solid roof")
    local origCoord, origMX, origMY = ISCoordConversion, getMouseXScaled, getMouseYScaled
    getMouseXScaled, getMouseYScaled = function() return 100 end, function() return 100 end
    local caster = Char(w, "cf", "IsoPlayer", 50.5, 50.5)
    caster.z = 0
    function caster:getZ() return self.z end
    function caster:getJoypadBind() return -1 end
    ISCoordConversion = { ToWorld = function(_, _, z) if z == 3 then return 53.5, 50.5 end return 50.5, 50.5 end }
    local ux, _, uz = SF.crossFloorAim(caster, { x = 51.5, y = 50.5, z = 0 }, 8)
    check(ux and uz == 3 and math.abs(ux - 53.5) < 1e-6,
        "powers 3d: crossFloorAim snaps up 3 floors onto roof under cursor")
    caster.x, caster.z = 53.5, 3
    ISCoordConversion = { ToWorld = function(_, _, z) if z == 0 then return 50.5, 50.5 end return 49.5, 50.5 end }
    local dx, _, dz = SF.crossFloorAim(caster, { x = 49.5, y = 50.5, z = 3 }, 8)
    check(dx and dz == 0 and math.abs(dx - 50.5) < 1e-6,
        "powers 3d: crossFloorAim snaps down 3 floors over open air onto ground")
    -- Roof-to-roof gap on z=2: solid roofs at x=50..51 and x=55..57 with open air at x=52..54.
    solidAt["50,50,2"], solidAt["51,50,2"] = true, true
    solidAt["55,50,2"], solidAt["56,50,2"], solidAt["57,50,2"] = true, true, true
    local rxNoGap = SF.reachPoint(50.5, 50.5, 56.5, 50.5, 2, { hop = true })
    check(rxNoGap and rxNoGap < 52, "powers 3d: reachPoint without gap stops at roof edge")
    local rxGap = SF.reachPoint(50.5, 50.5, 56.5, 50.5, 2, { hop = true, gap = true })
    check(rxGap and math.abs(rxGap - 56.5) < 1e-6, "powers 3d: reachPoint with gap=true crosses roof alley to far roof")
    local rxMidAir = SF.reachPoint(51.5, 50.5, 53.5, 50.5, 2, { hop = true, gap = true })
    check(rxMidAir and rxMidAir < 52, "powers 3d: reachPoint with gap=true never lands in mid-air over alley")
    ISCoordConversion, getMouseXScaled, getMouseYScaled = origCoord, origMX, origMY
    getCell = realCell
end

-- Corpses: nearest first, in sight unless not asked, wants under pcall, by id, removed through the square.
local function Corpse(w, name, x, y, id)
    local b = { ["corpseClass"] = "IsoDeadBody", name = name, x = x, y = y, id = id }
    function b:getX() return self.x end
    function b:getY() return self.y end
    function b:getSquare() return w.sq(math.floor(self.x), math.floor(self.y), 0) end
    if id then function b:getObjectIDAsLong() return self.id end end
    w.corpses[#w.corpses + 1] = b
    return b
end

local function corpses(c)
    local w = World()
    local realCell = getCell
    getCell = function() return { getGridSquare = function(_, x, y, z) return w.sq(x, y, z) end } end
    local far = Corpse(w, "far", 13.5, 10.5, 3)
    local close = Corpse(w, "near", 11.5, 10.5, 1)
    Corpse(w, "mid", 10.5, 12.5, 2)
    Corpse(w, "noid", 9.0, 10.5)
    Corpse(w, "out", 16.5, 10.5, 9)
    w.walls["13,10"] = true
    local function got(...) return names(SF.corpsesInArea(...)) end
    check(got(10.5, 10.5, 0, 4) == "near,noid,mid", "powers corpses: nearest first, in sight, within radius ("
        .. got(10.5, 10.5, 0, 4) .. ")")
    check(got(10.5, 10.5, 0, 4, { sight = false }) == "near,noid,mid,far", "powers corpses: sight = false")
    check(got(10.5, 10.5, 0, 4, { max = 1 }) == "near", "powers corpses: max")
    check(got(10.5, 10.5, 0, 4, { wants = function(b) return b.name ~= "near" end }) == "noid,mid",
        "powers corpses: wants")
    check(got(10.5, 10.5, 0, 4, { wants = function() error("boom") end }) == "",
        "powers corpses: a failing wants is a no")
    check(got(10.5, 10.5, 1, 4) == "", "powers corpses: none on another floor")
    check(SF.corpseId(close) == 1 and SF.corpseId({}) == nil and SF.corpseId(nil) == nil, "powers corpses: corpseId")
    check(SF.corpseById(13.4, 10.4, 0, 3) == far and SF.corpseById(10.5, 10.5, 0, 3) == nil
        and SF.corpseById(13.5, 10.5, 0, nil) == nil, "powers corpses: corpseById near the point only")
    check(SF.removeCorpse(close) == true and #w.removed == 1 and w.removed[1].b == close
        and w.removed[1].remote == false and got(10.5, 10.5, 0, 4) == "noid,mid", "powers corpses: removeCorpse")
    check(SF.removeCorpse(nil) == false, "powers corpses: nothing to remove")
    getCell = realCell
end

local function body(c)
    SF = require "StyleFramework/SF_Powers"
    P = SF._Powers
    registerKind(c)
    charactersInArea(c.w)
    reachStraight(c.w)
    reachNone()
    reachEdges(c.w)
    statusCast(c)
    statusRefusals(c)
    statusFreeze(c)
    statusSurvivors(c)
    statusMind(c)
    statusUnaware(c)
    statusBodies(c)
    animals(c)
    multiFloor(c)
    corpses(c)
    standalone(c.T)
end

return function(T)
    assert(type(T) == "table" and type(T.check) == "function", "test_powers: T.check is required")
    check = T.check
    local was = { instanceof = instanceof, getCell = getCell, getTimestampMs = getTimestampMs, isClient = isClient,
        isServer = isServer, print = print }
    instanceof = function(o, kind)
        if type(o) ~= "table" then return false end
        if kind == "IsoGameCharacter" then return o["class"] ~= nil end
        if kind == "IsoAnimal" then return o["class"] == "IsoAnimal" end
        if kind == "IsoPlayer" then return o["class"] == "IsoPlayer" or o["class"] == "IsoAnimal" end
        if kind == "IsoZombie" then return o["class"] == "IsoZombie" end
        if kind == "IsoDeadBody" then return o["corpseClass"] == "IsoDeadBody" end
        return was.instanceof(o, kind)
    end
    isClient, isServer = function() return false end, function() return false end
    local c = { T = T, now = 100000, w = World(), printed = {} }
    c.clearPrinted = function() c.printed = {} return c.printed end
    print = function(s) c.printed[#c.printed + 1] = tostring(s) end
    getTimestampMs = function() return c.now end
    getCell = function() return { getGridSquare = function(_, x, y, z) return c.w.sq(x, y, z) end } end
    local ok, err = pcall(body, c)
    instanceof, getCell, getTimestampMs, isClient, isServer = was.instanceof, was.getCell, was.getTimestampMs,
        was.isClient, was.isServer
    print = was.print
    if not ok then error(err, 0) end
end
