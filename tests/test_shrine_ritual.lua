-- What a shrine shows while it's used (SF_ShrineRitual.lua): start, progress and stop on the player's own client from
-- the timed action, the multiplayer relay both ways, and lapsing; and the glow drawing (SF_Glow.lua). Loaded by
-- tests/offline.lua, which passes a shared table of helpers. Every global it changes is put back.

local CLIENT = "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/StyleFramework/"

local function person(isLocal)
    local p = { dead = false, x = 10, y = 11, z = 0 }
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    function p:isDead() return self.dead end
    function p:isLocalPlayer() return isLocal end
    function p:getOnlineID() return 5 end
    return p
end

-- A shrine of two tiles, (10,10) and (11,10).
local function shrineObjects()
    local squares = {}
    local function object(x, y)
        local o = {}
        local square = { getX = function() return x end, getY = function() return y end, getZ = function() return 0 end,
            getObjects = function() return { size = function() return 1 end, get = function() return o end } end }
        o.getSquare = function() return square end
        o.getSprite = function() return { getName = function() return "rt_shrine_" .. x end } end
        squares[x .. "," .. y] = square
        return o
    end
    local a, b = object(10, 10), object(11, 10)
    getCell = function() return { getGridSquare = function(_, x, y) return squares[x .. "," .. y] end } end
    return a, b
end

local function ownSide(T, Ritual, seen)
    local check, SF, p = T.check, T.SF, person(true)
    local a, b = shrineObjects()
    local x, y = Ritual.middle(a)
    local x2 = Ritual.middle(b)
    check(x == 11 and y == 10.5 and x2 == 11, "shrine ritual: its middle is between both its tiles")
    local r = Ritual.start(p, "rt_shrine", "act", a, 10)
    check(#seen == 1 and seen[1][1] == "start" and r.mine and r.seconds == 10 and r.x == 11
        and SF.shrineRitualOf(p) == r,
        "shrine ritual: starting tells the mod, with where the shrine is")
    Ritual.progress(p, 0.4)
    check(r.progress == 0.4, "shrine ritual: progress is the action's")
    Ritual.stop(p, "done")
    check(seen[2][1] == "stop" and seen[2][2] == "done" and r.progress == 1 and SF.shrineRitualOf(p) == nil,
        "shrine ritual: stopping tells it how it ended")
    Ritual.stop(p, "cancelled")
    check(#seen == 2, "shrine ritual: it ends once")
    Ritual.start(p, "rt_shrine", "act", a, 10)
    Ritual.start(p, "rt_shrine", "act", a, 10)
    check(#seen == 5 and seen[4][2] == "cancelled", "shrine ritual: a new one ends the one before it")
    Ritual.tick()
    for _ = 1, 25 do -- an action that vanished without a word
        T.advanceClock(250)
        Ritual.tick()
    end
    check(SF.shrineRitualOf(p) ~= nil, "shrine ritual: it waits a while for a word")
    T.advanceClock(60000)
    Ritual.tick()
    check(SF.shrineRitualOf(p) ~= nil, "shrine ritual: a paused game isn't silence")
    for _ = 1, 8 do
        T.advanceClock(250)
        Ritual.tick()
    end
    check(SF.shrineRitualOf(p) == nil and seen[6][2] == "cancelled", "shrine ritual: then it lapses")
    Ritual.start(p, "rt_shrine", "act", a, 10)
    p.dead = true
    Ritual.tick()
    check(SF.shrineRitualOf(p) == nil, "shrine ritual: it ends with the player's death")
end

local function relay(T, Ritual, seen)
    local check, SF, p = T.check, T.SF, person(true)
    local a = shrineObjects()
    local Effects = SF._Effects
    local sent = {}
    isClient = function() return true end
    local run = SF.runEffect
    SF.runEffect = function(who, id, _, data) sent[#sent + 1] = { who, id, data } end
    Ritual.start(p, "rt_shrine", "act", a, 10)
    for _ = 1, 13 do
        T.advanceClock(250)
        Ritual.progress(p, 0.1)
        Ritual.tick()
    end
    Ritual.stop(p, "failed")
    SF.runEffect = run
    isClient = function() return false end
    check(#sent == 3 and sent[1][2] == Ritual.EFFECT and sent[1][3].on and sent[2][3].on and sent[3][3].on == false
        and sent[3][3].outcome == "failed", "shrine ritual: start, a heartbeat and the end are sent (" .. #sent .. ")")
    local start, stop = Effects.cleanData(sent[1][3]), Effects.cleanData(sent[3][3])
    check(start ~= nil and stop ~= nil, "shrine ritual: what's sent passes the effect's checks")
    local effect = SF.getEffect(Ritual.EFFECT)
    check(effect.server(p, nil, nil, start) and effect.server(p, nil, nil, stop),
        "shrine ritual: the server lets it through")
    check(not effect.server(p, nil, nil, { shrine = "nope", on = true, x = 1, y = 1, z = 0 })
        and not effect.server(p, nil, nil, { shrine = "rt_shrine", on = false, outcome = "odd", x = 1, y = 1, z = 0 }),
        "shrine ritual: but no shrine or ending it doesn't know")

    local other = person(false)
    local before = #seen
    effect.show(p, nil, nil, start)
    check(#seen == before, "shrine ritual: the player's own client doesn't show it twice")
    effect.show(other, nil, nil, start)
    effect.show(other, nil, nil, start)
    local r = SF.shrineRitualOf(other)
    check(#seen == before + 1 and r and not r.mine, "shrine ritual: others see it start once, heartbeats and all")
    T.advanceClock(250)
    Ritual.tick()
    check(r.progress > 0.02 and r.progress < 0.03, "shrine ritual: and work out its progress from the time")
    effect.show(other, nil, nil, stop)
    check(seen[#seen][2] == "failed" and SF.shrineRitualOf(other) == nil, "shrine ritual: and see it end")
    effect.show(other, nil, nil, { shrine = "rt_shrine", action = "act", on = false, outcome = "done", x = 1, y = 1,
        z = 0 })
    check(seen[#seen - 1][1] == "start" and seen[#seen][2] == "done",
        "shrine ritual: an ending whose start was missed shows")
    effect.show(nil, nil, nil, start)
end

-- The real timed action and an instant one, through the shrine window's code.
local function actions(T, seen)
    local check, SF = T.check, T.SF
    local p = person(true)
    function p:faceLocation() end
    local a = shrineObjects()
    local function Base()
        local b = {}
        function b:derive() local c = setmetatable({}, { __index = b }) c.__index = c return c end
        function b.new(class, who) return setmetatable({ character = who }, class) end
        return b
    end
    ISBaseTimedAction, ISCollapsableWindow, UIFont = Base(), Base(), {}
    function ISBaseTimedAction.stop() end
    function ISBaseTimedAction.perform() end
    for _, name in ipairs({ "ISUI/ISCollapsableWindow", "ISUI/ISButton", "ISUI/ISScrollingListBox",
        "TimedActions/ISBaseTimedAction" }) do
        package.loaded[name] = package.loaded[name] or true
    end
    dofile(T.here .. CLIENT .. "SF_ShrineUI.lua")
    local act = SF.getShrine("rt_shrine").actions[1]
    local function action()
        local o = SFShrineTimedAction:new(p, "rt_shrine", "act", a, act, nil, function() end)
        o.setActionAnim = function() end
        o.getJobDelta = function() return 0.6 end
        o.action = {}
        return o
    end
    local first = #seen
    local o = action()
    o:start()
    o:update()
    check(#seen == first + 1 and SF.shrineRitualOf(p).progress == 0.6,
        "shrine ritual: the timed action starts it and keeps it")
    o:stop()
    check(seen[#seen][2] == "cancelled", "shrine ritual: walking off breaks it off")
    o = action()
    o:start()
    o:perform()
    check(seen[#seen][2] == "done", "shrine ritual: finishing lands it")
    T.refuse = true
    o = action()
    o:start()
    o:perform()
    check(seen[#seen][2] == "failed", "shrine ritual: refused, it fails")
    T.refuse = false
    local count = #seen
    local win = setmetatable({ currentAction = SF.getShrine("rt_shrine").actions[2], player = p, shrineObj = a,
        shrineDef = SF.getShrine("rt_shrine"), refreshPicker = function() end }, SFShrineWindow)
    win:onExecute()
    check(#seen == count + 2 and seen[#seen][2] == "done",
        "shrine ritual: one with no cast time starts and lands at once")
end

local function glow(T)
    local check, SF = T.check, T.SF
    local drawn, additive, bad = 0, false, 0
    getCore = function() return { getZoom = function() return 0.5 end } end
    getCameraOffX, getCameraOffY = function() return 0 end, function() return 0 end
    IsoUtils = { XToScreen = function(x, y) return (x - y) * 64 end,
        YToScreen = function(x, y, z) return (x + y) * 32 - z * 192 end }
    getTexture = function(path) return path end
    local edge = {}
    getRenderer = function()
        return { glBlendFunc = function(_, _, to) additive = to == 1 end, renderPoly = function(_, texture, ...)
            drawn = drawn + 1
            local n = { ... }
            for i = 1, 12 do if n[i] ~= n[i] or type(n[i]) ~= "number" then bad = bad + 1 end end
            if not additive or texture ~= SF._Glow.BEAM or n[12] > 1 then bad = bad + 1 end
            edge[#edge + 1] = (n[1] + n[7]) / 2
        end }
    end
    dofile(T.here .. CLIENT .. "SF_Glow.lua")
    local at = SF.glowPoint(3, 2, 0)
    check(at.x == 128 and at.y == 320 and at.across == 128 and at.down == 64 and at.up == 384,
        "glow: a point's place and axes on screen, at the zoom")
    SF.glow(function() SF.glowRing(at, 1, { parts = 40 }) end)
    local widest = 0
    for _, x in ipairs(edge) do widest = math.max(widest, math.abs(x - at.x)) end
    check(drawn == 80 and bad == 0 and math.abs(widest - 181) < 2,
        "glow: a ring a tile round, all of it drawn as light")
    local whole = drawn
    drawn = 0
    SF.glow(function() SF.glowRing(at, 1, { parts = 40, height = 0.3, body = true }) end)
    check(drawn > 50 and drawn < whole, "glow: behind a body, part of it isn't")
    check(not additive, "glow: the game's blending is back")
    local ok = pcall(SF.glow, function() error("x") end)
    check(not ok and not additive, "glow: and after an error too")
    drawn = 0
    local from, to = { x = 0, y = 0, z = 1 }, { x = 2, y = 1, z = 0 }
    local path = SF.boltPath(from, to, { forks = 2 })
    local trunk = path[1]
    check(#path == 3 and #trunk == 17 and trunk[1] == from and trunk[17] == to,
        "glow: lightning goes from end to end, forking")
    SF.glow(SF.glowBolt, path, { colour = { 1, 0, 1 } })
    check(drawn > 40 and bad == 0, "glow: and is drawn")
end

local GLOBALS = { "getCell", "isClient", "getCore", "getCameraOffX", "getCameraOffY", "IsoUtils", "getTexture",
    "getRenderer", "ISBaseTimedAction", "ISCollapsableWindow", "UIFont", "SFShrineTimedAction", "SFShrineWindow",
    "ISTimedActionQueue" }

return function(T)
    local SF = T.SF
    local was = {}
    for _, name in ipairs(GLOBALS) do was[name] = rawget(_G, name) end
    local openUI, shrineUI = SF.openShrineUI, SF._ShrineUI
    isClient = function() return false end
    require "StyleFramework/SF_Shrines"
    local Ritual = SF._ShrineRitual
    local seen = {}
    local glowLoaded = package.loaded["StyleFramework/SF_Glow"]
    package.loaded["StyleFramework/SF_Glow"] = true
    SF.registerShrine("rt_shrine", { spritePrefix = "rt_shrine_", actions = {
        { id = "act", castSeconds = 10, execute = function() return not T.refuse, "" end },
        { id = "quick", castSeconds = 0, kind = "instant", execute = function() return true, "" end } } })
    T.check(not pcall(SF.registerShrineRitual, "rt_shrine", {}), "shrine ritual: needs both its functions")
    SF.registerShrineRitual("rt_shrine", { start = function() seen[#seen + 1] = { "start" } end,
        stop = function(_, outcome) seen[#seen + 1] = { "stop", outcome } end })
    local ok, err = pcall(function()
        ownSide(T, Ritual, seen)
        relay(T, Ritual, seen)
        actions(T, seen)
        glow(T)
        SF.registerShrineRitual("rt_shrine", { start = function() error("boom") end, stop = function() end })
        Ritual.start(person(true), "rt_shrine", "act", nil, 1)
    end)
    for _, name in ipairs(GLOBALS) do _G[name] = was[name] end
    SF.openShrineUI, SF._ShrineUI = openUI, shrineUI
    package.loaded["StyleFramework/SF_Glow"] = glowLoaded
    T.check(ok, "shrine ritual: runs without error, a mod's own error and all: " .. tostring(err))
end
