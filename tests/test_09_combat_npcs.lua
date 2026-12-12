-- Moved from tests/offline.lua (the tail of "Combat: hit guards, NPC kinds, the catchers and the NPC adapters"):
-- objects with health (SF_Environment) and powers (SF_Powers).
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, ... }.
-- Numbered so it runs before test_10_combat_block.lua, keeping the original inline execution order.
-- Stubs instanceof, isClient, isServer, SafeHouse, getCell and getTimestampMs; all put back at the end (also on error).

-- Runs body(c), then restore(), rethrowing any error once the globals are back.
local function guarded(body, c, restore)
    local ok, err = pcall(body, c)
    restore()
    if not ok then error(err, 0) end
end

-- Objects with health (SF_Environment): mending and hurting doors, barricades and windows a little at a time. ----

local function Thing(kind, health, max)
    local o = { ["class"] = kind, health = health, max = max, index = 1, synced = 0 }
    function o:getObjectIndex() return self.index end
    function o:getHealth() return self.health end
    function o:setHealth(h) self.health = h end
    function o:getMaxHealth() return self.max end
    function o:isDestroyed() return false end
    function o:isThumpable() return true end
    function o:getSquare() return { getX = function() return 0 end, getY = function() return 0 end } end
    function o:getSprite() return { getName = function() return kind end } end
    function o:getObjectName() return kind end
    function o:sync() self.synced = self.synced + 1 end
    return o
end

local function objectsDoors(c)
    local check, SFE = c.check, c.SFE
    local door = Thing("IsoDoor", 100, 400)
    c.door = door
    local ok, r = SFE.repairObject(nil, door, 0.25)
    check(ok and door.health == 200 and r.before == 100 and r.after == 200, "objects: Mend's share repairs a door")
    door.health = 390
    SFE.repairObject(nil, door, 0.25)
    check(door.health == 400, "objects: ... never past its full health")
    check(select(2, SFE.repairObject(nil, door, 0.25)) == "not_needed", "objects: ... and a whole one needs nothing")
    local plank = Thing("IsoBarricade", 500, 1000)
    function door:getBarricadeForCharacter() return plank end
    SFE.repairObject({}, door, 0.1)
    check(plank.health == 600 and door.health == 400, "objects: a barricade on the caster's side is mended first")
    door.getBarricadeForCharacter = nil
    ok, r = SFE.damageObject(nil, door, 50)
    check(ok and door.health == 350 and not r.broke, "objects: a bolt takes health off a door")
end

local function objectsWindows(c)
    local check, SFE = c.check, c.SFE
    local window = Thing("IsoWindow", 30, nil)
    c.window = window
    function window:isSmashed() return self.smashed == true end
    function window:smashWindow() self.smashed = true end
    check(select(2, SFE.repairObject(nil, window, 0.5)) == "no_health",
        "objects: a window has no full health to mend to")
    local ok, r = SFE.damageObject(nil, window, 50)
    check(ok and window.smashed and r.broke, "objects: ... and smashes at none left")
    check(select(2, SFE.damageObject(nil, window, 50)) == "destroyed", "objects: ... after which it can't be hurt")
    check(select(2, SFE.repairObject(nil, Thing("IsoObject", 0, 0), 0.5)) == "no_health",
        "objects: a map wall has no health")
end

-- A full restore: a door to its full health, a smashed window its glass back (the game's setSmashed(false)).
local function objectsRestore(c)
    local check, SFE, door, window = c.check, c.SFE, c.door, c.window
    door.health = 10
    local ok, r = SFE.restoreObject(nil, door)
    check(ok and door.health == 400 and r.after == 400, "objects: a restore puts a door back to full health")
    function window:setSmashed(v) self.smashed = v if not v then self.health = 50 end end
    ok, r = SFE.restoreObject(nil, window)
    check(ok and not window.smashed and window.health == 50 and r.unsmashed, "objects: ... and a smashed window whole")
    isClient = function() return true end
    check(select(2, SFE.repairObject(nil, door, 0.5)) == "client", "objects: only where the world is kept")
end

local function objectsBody(c)
    objectsDoors(c)
    objectsWindows(c)
    objectsRestore(c)
end

local function objects(T)
    local was = { instanceof = instanceof, isClient = isClient, isServer = isServer, SafeHouse = SafeHouse }
    instanceof = function(o, kind)
        return type(o) == "table" and o["class"] == kind or was.instanceof(o, kind)
    end
    isClient, isServer = function() return false end, function() return false end
    SafeHouse = { isSafeHouse = function() return nil end }
    local c = { check = T.check }
    c.SFE = require "StyleFramework/SF_Environment"
    guarded(objectsBody, c, function()
        instanceof, isClient, isServer, SafeHouse = was.instanceof, was.isClient, was.isServer, was.SafeHouse
    end)
end

-- Powers (SF_Powers): who is in an area, pushing, knocking down and timed statuses. -----------------------------

local function listOf(items)
    return { size = function() return #items end,
        get = function(_, i) return items[i + 1] end }
end

-- A square of the stub world: walls, hops, floor items and the bodies standing on it.
local function Square(w, x, y)
    local key = x .. "," .. y
    local s = { x = x, y = y }
    function s:getX() return self.x end
    function s:getY() return self.y end
    function s:getZ() return 0 end
    function s:isBlockedTo(o)
        return w.walls[o.x .. "," .. o.y] == true or w.walls[self.x .. "," .. self.y] == true
            or w.hops[o.x .. "," .. o.y] == true
    end
    function s:isFree() return w.walls[key] ~= true end
    function s:isStairBlockedTo() return false end
    function s:getObjects() -- a low fence on its west edge where w.hops says
        local fence = { getProperties = function() return { has = function(_, f) return f == "HoppableW" end } end }
        return listOf(w.hops[key] and { fence } or {})
    end
    s.floor = {}
    function s:getWorldObjects()
        return listOf(self.floor)
    end
    function s:transmitRemoveItemFromSquare(item)
        for i, o in ipairs(self.floor) do if o == item then table.remove(self.floor, i) end end
    end
    function s:getDoorOrWindow() return nil end
    function s:getGarageDoor() return nil end
    function s:getThumpableWall() return nil end
    function s:getWall() return nil end
    function s:getHoppable() return nil end
    function s:getMovingObjects()
        local onSquare = {}
        for _, b in ipairs(w.bodies) do
            if math.floor(b.x) == x and math.floor(b.y) == y then
                onSquare[#onSquare + 1] = b
            end
        end
        return listOf(onSquare)
    end
    return s
end

local function World()
    local w = { walls = {}, squares = {}, bodies = {}, hops = {} }
    function w.sq(x, y)
        local key = x .. "," .. y
        if not w.squares[key] then
            w.squares[key] = Square(w, x, y)
        end
        return w.squares[key]
    end
    return w
end

local function Char(w, kind, x, y, fields)
    local c = { ["class"] = kind, x = x, y = y, vars = {}, useless = false }
    for k, v in pairs(fields or {}) do c[k] = v end
    function c:getX() return self.x end
    function c:getY() return self.y end
    function c:getZ() return 0 end
    function c:setX(v) self.x = v end
    function c:setY(v) self.y = v end
    function c:isDead() return self.dead == true end
    function c:getCurrentSquare() return w.sq(math.floor(self.x), math.floor(self.y)) end
    c.md = c.md or {}
    function c:getModData() return self.md end
    function c:isExistInTheWorld() return self.removed ~= true end
    function c:isUseless() return self.useless end
    function c:setUseless(v) self.useless = v end
    function c:knockDown() self.down = true end
    function c:setBumpType(v) self.bump = v end
    function c:setVariable(k, v) self.vars[k] = v end
    function c:isBannedAttacking() return self.banned == true end
    function c:setTarget(v) self.target = v end
    function c:pathToLocationF(px, py) self.pathTo = { px, py } end
    function c:getHealth() return self.health or 1 end
    function c:setHealth(v) self.health = v end
    function c:Kill(by) self.dead, self.killedBy = true, by end
    function c:setBannedAttacking(v) self.banned = v end
    w.bodies[#w.bodies + 1] = c
    return c
end

local function powersCast(c)
    local w = c.w
    local SFP = c.SFP
    c.kindCalls = {}
    local kindCalls = c.kindCalls
    SFP.registerNpcKind("powertest", { is = function(ch) return ch.ptNpc == true end,
        status = function(npc, name, on)
            kindCalls[#kindCalls + 1] = name .. ":" .. tostring(on)
            return name ~= "frozen"
        end,
        knockDown = function(npc) npc.ownDown = true return true end })
    c.caster = Char(w, "IsoPlayer", 10.5, 10.5, { isPlayer = true })
    c.zed = Char(w, "IsoZombie", 12.5, 10.5)
    c.npc = Char(w, "IsoZombie", 10.5, 12.5, { ptNpc = true })
    c.survivor = Char(w, "IsoPlayer", 8.5, 10.5, { ptNpc = true, isPlayer = true })
    Char(w, "IsoZombie", 16.5, 10.5) -- the far one
end

local function powersArea(c)
    local check, SFP, caster, zed, npc, walls = c.check, c.SFP, c.caster, c.zed, c.npc, c.w.walls
    local around = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster })
    check(#around == 3, "powers: the area holds the three within 3 tiles, not the caster or the far one")
    local east = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster, cone = { 1, 0, 90 } })
    check(#east == 1 and east[1] == zed, "powers: a cone east holds only the zombie east")
    local minds = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster, mindful = true })
    check(#minds == 2 and SFP.isMindless(zed) and not SFP.isMindless(npc),
        "powers: a power of the mind skips the mindless zombie")
    walls["12,10"] = true
    local seen = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster })
    local hidden = true
    for _, ch in ipairs(seen) do if ch == zed then hidden = false end end
    check(hidden and #SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster, sight = false }) == 3,
        "powers: one behind a wall is out of sight (unless sight = false)")
    walls["12,10"] = nil
end

-- Pushing: by time, stopping at a wall.
local function powersPush(c)
    local check, SFP, P, zed, walls = c.check, c.SFP, c.P, c.zed, c.w.walls
    check(SFP.push(zed, 10.5, 10.5, 2, 4), "powers: a push starts")
    for _ = 1, 5 do c.now = c.now + 50 P.pushTick() end
    check(math.abs(zed.x - 13.5) < 1e-6, "powers: a quarter second at 4 tiles a second moves it a tile")
    walls["14,10"] = true
    for _ = 1, 5 do c.now = c.now + 50 P.pushTick() end
    check(zed.x < 14 and P.pushing() == 0, "powers: a wall stops it, and the push ends")
    walls["14,10"] = nil
end

-- Knocking down: a kind's own way, a zombie body's knockDown, a player body's fall.
local function powersKnockDown(c)
    local check, SFP, P, zed, npc, caster = c.check, c.SFP, c.P, c.zed, c.npc, c.caster
    SFP.knockDown(zed)
    SFP.knockDown(npc)
    c.plainSurvivor = Char(c.w, "IsoPlayer", 9.5, 9.5, { isPlayer = true })
    SFP.knockDown(c.plainSurvivor)
    check(zed.down and npc.ownDown and not npc.down and c.plainSurvivor.vars.BumpFall == true,
        "powers: knockDown goes the kind's way, else the body's")
    -- pushDown: knocked down only once the push has landed.
    zed.down = false
    local px = zed.x
    check(SFP.pushDown(zed, zed.x - 1, zed.y, 1, caster, 4), "powers: a push-down starts")
    c.now = c.now + 50 P.pushTick()
    check(not zed.down and zed.x > px, "powers: ... still sliding, still standing")
    for _ = 1, 6 do c.now = c.now + 50 P.pushTick() end
    check(zed.down and P.pushing() == 0 and math.abs(zed.x - (px + 1)) < 1e-6, "powers: ... landed, then knocked down")
    zed.x, zed.down = px, false
end

-- Statuses.
local function powersStatuses(c)
    local check, SFP, P, zed, npc, caster = c.check, c.SFP, c.P, c.zed, c.npc, c.caster
    local survivor, kindCalls = c.survivor, c.kindCalls
    check(SFP.applyStatus(zed, "frozen", 1000) and zed.useless, "powers: a frozen zombie is useless")
    check(select(2, SFP.applyStatus(zed, "calm", 1000)) == "mindless", "powers: calm never takes on a zombie")
    check(SFP.applyStatus(npc, "calm", 1000) and kindCalls[1] == "calm:true", "powers: an NPC is calmed its kind's way")
    check(select(2, SFP.applyStatus(c.plainSurvivor, "fleeing", 1000)) == "refused", "powers: no default for fleeing")
    local sx = survivor.x
    check(SFP.applyStatus(survivor, "frozen", 1000) and survivor.banned, "powers: a frozen survivor body can't attack")
    survivor.x = sx + 1
    local zx = zed.x
    zed.x, zed.target = zx + 1, caster
    P.statusTick()
    check(survivor.x == sx, "powers: ... and is held where it stood")
    check(zed.x == zx and zed.target == nil, "powers: a frozen zombie is held where it stood and loses its target")
    c.now = c.now + 1500
    P.statusTick()
    check(not zed.useless and not survivor.banned and kindCalls[#kindCalls] == "calm:false"
        and not SFP.hasStatus(zed, "frozen"), "powers: statuses end on time, put back")
end

-- Pooled bodies: a status or push on a body that left the world, or came back as someone else, is dropped.
local function powersPooled(c)
    local check, SFP, P = c.check, c.SFP, c.P
    local pooled = Char(c.w, "IsoZombie", 13.5, 13.5)
    c.pooled = pooled
    SFP.applyStatus(pooled, "frozen", 5000)
    pooled.removed = true
    P.statusTick()
    check(not SFP.hasStatus(pooled, "frozen"), "powers: a removed body's status is dropped")
    pooled.removed, pooled.useless = false, false
    SFP.applyStatus(pooled, "frozen", 5000)
    pooled.md = {} -- handed out again as someone else
    local px2 = pooled.x
    pooled.x = px2 + 2
    P.statusTick()
    check(not SFP.hasStatus(pooled, "frozen") and pooled.x == px2 + 2,
        "powers: a body back as someone else is let go, not held")
    SFP.push(pooled, pooled.x - 1, pooled.y, 2, 4)
    pooled.md = {}
    c.now = c.now + 50 P.pushTick()
    check(P.pushing() == 0 and pooled.x == px2 + 2, "powers: ... and isn't pushed")
end

-- The game's own reuse keeps the table and wipes it (IsoZombie.resetForReuse): the stamp goes with the wipe.
local function powersReuse(c)
    local check, SFP, P, pooled = c.check, c.SFP, c.P, c.pooled
    pooled.useless = false
    SFP.applyStatus(pooled, "frozen", 5000)
    local token = SFP.bodyToken(pooled)
    check(SFP.sameBody(pooled, token), "powers: a body is the same one its token was taken from")
    for k in pairs(pooled.md) do pooled.md[k] = nil end
    check(not SFP.sameBody(pooled, token), "powers: a body whose mod data was wiped in place is someone else")
    local px3 = pooled.x
    pooled.x = px3 + 2
    P.statusTick()
    check(not SFP.hasStatus(pooled, "frozen") and pooled.x == px3 + 2,
        "powers: ... and its status is dropped, not held")
    pooled.useless = false
    SFP.applyStatus(pooled, "frozen", 5000)
    SFP.push(pooled, pooled.x - 1, pooled.y, 2, 4)
    SFP.forgetCharacter(pooled)
    check(not SFP.hasStatus(pooled, "frozen") and P.pushing() == 0 and pooled.useless == false,
        "powers: forgetCharacter ends its statuses (put back) and drops its pushes")
end

-- Disarming: the default takes the main hand's item out of the hands and the inventory.
local function powersDisarm(c)
    local check, SFP, zed = c.check, c.SFP, c.zed
    local blade = { getFullType = function() return "Base.Katana" end }
    local held = { blade }
    function zed:getPrimaryHandItem() return self.primary end
    function zed:setPrimaryHandItem(v) self.primary = v end
    function zed:getSecondaryHandItem() return self.secondary end
    function zed:setSecondaryHandItem(v) self.secondary = v end
    function zed:getInventory()
        return { contains = function(_, i) return held[1] == i end, Remove = function(_, i) held[1] = nil end }
    end
    zed.primary, zed.secondary, zed.dead = blade, blade, false
    check(SFP.disarm(zed) == blade and zed.primary == nil and zed.secondary == nil and held[1] == nil,
        "powers: disarm takes the held item out of both hands and the inventory")
    check(SFP.disarm(zed) == nil, "powers: nothing held, nothing taken")
    if SFP._Npcs.banditForget then
        local brain = { weapons = { melee = "Base.Katana",
            primary = { name = "Base.Pistol", bulletsLeft = 5, magCount = 2, ammoCount = 1 },
            secondary = { name = "Base.Shotgun", bulletsLeft = 2, magCount = 0, ammoCount = 0 } } }
        local bandit = { getModData = function() return { brain = brain } end }
        SFP._Npcs.banditForget(bandit, "Base.Katana")
        SFP._Npcs.banditForget(bandit, "Base.Pistol")
        check(brain.weapons.melee == "Base.BareHands" and brain.weapons.primary.bulletsLeft == 0
            and brain.weapons.primary.magCount == 0 and brain.weapons.secondary.bulletsLeft == 2,
            "powers: a disarmed bandit's brain forgets the weapon taken (melee to bare hands, a gun runs dry)")
    end
end

-- Calm and fleeing for any NPC kind without its own way: its hits are stopped, a zombie body drops its target,
-- and a fleeing one walks away.
local function powersCalm(c)
    local check, SFP, P, caster = c.check, c.SFP, c.P, c.caster
    SFP.registerNpcKind("plainkind", { is = function(ch) return ch.plainNpc == true end })
    local calmNpc = Char(c.w, "IsoZombie", 11.5, 11.5, { plainNpc = true, target = caster })
    check(SFP.applyStatus(calmNpc, "calm", 1000) and calmNpc.target == nil, "powers: a calmed NPC drops its target")
    check(SFP.judgeHit({ attacker = calmNpc, target = caster, source = "test" }) == true,
        "powers: a calmed NPC's hit is stopped (the pacified guard)")
    SFP.clearStatus(calmNpc, "calm")
    local plainTarget = Char(c.w, "IsoPlayer", 1, 1, { isPlayer = true })
    check(SFP.judgeHit({ attacker = calmNpc, target = plainTarget, source = "test" }) ~= true,
        "powers: no longer calm, its hits land")
    c.now = c.now + 2000
    check(SFP.applyStatus(calmNpc, "fleeing", 3000, caster), "powers: an NPC can be made to flee")
    P.statusTick()
    check(calmNpc.pathTo and calmNpc.pathTo[1] > calmNpc.x and calmNpc.pathTo[2] > calmNpc.y,
        "powers: ... and walks away from the source")
    SFP.clearStatus(calmNpc, "fleeing")
    calmNpc.dead = true
end

local function powersBanditMind(c)
    local check, SFP = c.check, c.SFP
    if SFP._Npcs.banditMind then
        local brain = { hostile = true, hostileP = true }
        local b = { getModData = function() return { brain = brain } end }
        local bu = BanditUtils
        BanditUtils = BanditUtils or {}
        SFP._Npcs.banditMind(b, "calm", true)
        check(brain.hostile == false and brain.hostileP == false, "powers: a calmed bandit stops being hostile")
        SFP._Npcs.banditMind(b, "calm", false)
        check(brain.hostile == true and brain.hostileP == true, "powers: ... and is hostile again after")
        BanditUtils = bu
    end
end

-- Reaching a point: stops before a wall, hops a fence when asked.
local function powersReach(c)
    local check, SFP, walls, hops = c.check, c.SFP, c.w.walls, c.w.hops
    walls["15,10"] = true
    local rx = SFP.reachPoint(10.5, 10.5, 17.5, 10.5, 0)
    check(rx and rx < 15 and rx > 14, "powers: reaching stops before something in the way (" .. tostring(rx) .. ")")
    walls["15,10"] = nil
    hops["13,10"] = true
    local plain = SFP.reachPoint(10.5, 10.5, 14.5, 10.5, 0)
    local hop = SFP.reachPoint(10.5, 10.5, 14.5, 10.5, 0, { hop = true })
    check(plain < 13 and hop > 14, "powers: a fence stops a step, not a hop")
    hops["13,10"] = nil
end

-- Floor items.
local function powersFloorItems(c)
    local check, SFP, caster, sq = c.check, c.SFP, c.caster, c.w.sq
    local taken = {}
    local thing = { getID = function() return 9 end, getFullType = function() return "Base.Hammer" end,
        getActualWeight = function() return 2 end, setWorldItem = function() end }
    local w = { getItem = function() return thing end, getWorldPosX = function() return 12.4 end,
        getWorldPosY = function() return 10.6 end, getSquare = function() return sq(12, 10) end,
        removeFromWorld = function() end, removeFromSquare = function() end }
    sq(12, 10).floor = { w }
    check(SFP.floorItemNear(12.5, 10.5, 0) == w and SFP.floorItemNear(12.5, 10.5, 0, 1) == nil,
        "powers: the floor item near a point (not one over the weight)")
    check(SFP.floorItemById(12, 10, 0, 9) == w, "powers: a floor item by its id")
    caster.getInventory = function()
        return { AddItem = function(_, i)
            taken[#taken + 1] = i
        end }
    end
    check(SFP.takeFloorItem(caster, w) == thing and taken[1] == thing and #sq(12, 10).floor == 0,
        "powers: taking one moves it off the floor into the inventory")
end

-- Damage for a zombie or an NPC.
local function powersDamage(c)
    local check, SFP, caster = c.check, c.SFP, c.caster
    local hurtZed = Char(c.w, "IsoZombie", 11, 11, { health = 1 })
    check(SFP.damageCharacter(caster, hurtZed, 0.4) and math.abs(hurtZed.health - 0.6) < 1e-9,
        "powers: a zombie loses health")
    SFP.damageCharacter(caster, hurtZed, 1)
    check(hurtZed.dead and hurtZed.killedBy == caster, "powers: ... and dies the attacker's kill")
end

local function powersBody(c)
    c.SFP = require "StyleFramework/SF_Powers"
    c.P = c.SFP._Powers
    powersCast(c)
    powersArea(c)
    powersPush(c)
    powersKnockDown(c)
    powersStatuses(c)
    powersPooled(c)
    powersReuse(c)
    powersDisarm(c)
    powersCalm(c)
    powersBanditMind(c)
    powersReach(c)
    powersFloorItems(c)
    powersDamage(c)
end

local function stubCharacterKinds(was)
    instanceof = function(o, kind)
        if type(o) ~= "table" then return false end
        if kind == "IsoGameCharacter" then return o["class"] ~= nil end
        if kind == "IsoZombie" then return o["class"] == "IsoZombie" end
        if kind == "IsoPlayer" then return o["class"] == "IsoPlayer" end
        return was.instanceof(o, kind)
    end
end

local function powers(T)
    local was = { instanceof = instanceof, getCell = getCell, getTimestampMs = getTimestampMs, isClient = isClient,
        isServer = isServer }
    stubCharacterKinds(was)
    isClient, isServer = function() return false end, function() return false end
    local c = { check = T.check, now = 1000, w = World() }
    getTimestampMs = function() return c.now end
    local w = c.w
    getCell = function() return { getGridSquare = function(_, x, y) return w.sq(x, y) end } end
    guarded(powersBody, c, function()
        instanceof, getCell, getTimestampMs, isClient, isServer = was.instanceof, was.getCell, was.getTimestampMs,
            was.isClient, was.isServer
    end)
end

return function(T)
    assert(type(T) == "table" and type(T.check) == "function", "test_09_combat_npcs: T.check is required")
    objects(T)
    powers(T)
end
