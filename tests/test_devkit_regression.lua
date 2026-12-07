-- dev/SF_DevKitRegression.lua's one-call regression (SFTest.regression): the in-game suites run in order, each waited
-- for (its "N checks, F failed" summary line, or a timeout), each in pcall; then the UI smoke pass; totals and the two
-- final lines in StyleFrameworkRegression.log (mod storage first) and the console; the regression.autorun marker.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, here, ...).
local GLOBALS = { "Events", "getTimestampMs", "getModStorage", "getFileWriter", "getSpecificPlayer",
    "getPlayerInfoPanel", "SFTest", "SFDevKit", "SFRegression", "print" }
local MODULES = { "StyleFramework/SF_ChainEditor", "StyleFramework/SF_ShrineUI" }

local function saveGlobals()
    local saved, mods = {}, {}
    for _, name in ipairs(GLOBALS) do saved[name] = _G[name] end
    for _, m in ipairs(MODULES) do mods[m] = package.loaded[m] end
    return function()
        for _, name in ipairs(GLOBALS) do _G[name] = saved[name] end
        for _, m in ipairs(MODULES) do package.loaded[m] = mods[m] end
    end
end

local function fileWriter(into)
    return { write = function(_, s) into[#into + 1] = s end, close = function() into.closed = true end }
end

-- ModStorage stub (B42 API: writer/exists/delete); files holds the names it has; keepsLog false refuses the log.
local function modStorage(files, keepsLog)
    local s = { files = files or {}, out = {}, deleted = {} }
    function s.writer(_, name)
        if keepsLog ~= false then s.files[name] = true end
        return fileWriter(s.out)
    end
    function s.exists(_, name) return s.files[name] == true end
    function s.delete(_, name)
        s.deleted[#s.deleted + 1] = name
        s.files[name] = nil
    end
    return s
end

-- The world: events, clock, storage, print capture, a player with its info panel.
local function stubWorld(ctx, storage)
    ctx.clock, ctx.ticks, ctx.starts, ctx.said, ctx.fw = 0, {}, {}, {}, { out = {} }
    Events = {
        OnTick = { Add = function(fn) ctx.ticks[#ctx.ticks + 1] = fn end,
            Remove = function(fn)
                for i = #ctx.ticks, 1, -1 do if ctx.ticks[i] == fn then table.remove(ctx.ticks, i) end end
            end },
        OnGameStart = { Add = function(fn) ctx.starts[#ctx.starts + 1] = fn end, Remove = function() end },
    }
    getTimestampMs = function() return ctx.clock end
    getModStorage = function() return storage end
    getFileWriter = function() return fileWriter(ctx.fw.out) end
    print = function(s) ctx.said[#ctx.said + 1] = tostring(s) end
    local page = { view = nil }
    function page.setView(self, v) self.view = v end
    ctx.panel = { sfStylePage = page, closed = 0 }
    function ctx.panel.close(self) self.closed = self.closed + 1 end
    getSpecificPlayer = function() return { getPlayerNum = function() return 0 end } end
    getPlayerInfoPanel = function() return ctx.panel end
end

-- Stub suites: run (sync), powers (async 2.2 s), minds (errors), channel (never ends), bodies, guard (sync),
-- spawns (async 12 s), enhancements (sync). ctx.order records each start.
local function stubSuites(ctx)
    ctx.order = {}
    local function sync(name, summary)
        return function()
            ctx.order[#ctx.order + 1] = name
            print("[SFTest] ok   something")
            print("[SFTest] " .. summary)
        end
    end
    local function async(name, ms, summary)
        return function()
            ctx.order[#ctx.order + 1] = name
            local started = ctx.clock
            local function tick()
                if ctx.clock - started < ms then return end
                Events.OnTick.Remove(tick)
                print("[SFTest] FAIL a check")
                print("[SFTest] " .. summary)
            end
            Events.OnTick.Add(tick)
        end
    end
    SFTest = {
        run = sync("run", "3 checks, 0 failed"),
        powers = async("powers", 2200, "Style Framework powers: 4 checks, 1 failed"),
        minds = function() ctx.order[#ctx.order + 1] = "minds" error("minds blew up") end,
        channel = function() ctx.order[#ctx.order + 1] = "channel" end,
        bodies = sync("bodies", "Style Framework bodies: 2 checks, 0 failed"),
        guard = sync("guard", "Style Framework guard: 5 checks, 2 failed"),
        spawns = async("spawns", 12000, "Style Framework spawns: 1 checks, 0 failed"),
        enhancements = sync("enhancements", "Style Framework enhancements: 6 checks, 0 failed"),
        fastTravel = function() ctx.order[#ctx.order + 1] = "fastTravel" return true end,
    }
    SFDevKit = {
        styles = function() ctx.order[#ctx.order + 1] = "styles" ctx.panel.sfStylePage:setView("main") end,
        abilities = function()
            ctx.order[#ctx.order + 1] = "abilities"
            ctx.panel.sfStylePage:setView("abilities")
        end,
    }
    package.loaded["StyleFramework/SF_ChainEditor"] = {
        open = function() ctx.order[#ctx.order + 1] = "chainEditor" error("editor broke") end }
    package.loaded["StyleFramework/SF_ShrineUI"] = { getShrines = function() return {} end }
end

local function load(check, ctx)
    local ok, err = pcall(dofile, ctx.here .. "/dev/SF_DevKitRegression.lua")
    check(ok, "regression: dev/SF_DevKitRegression.lua loads with the game stubbed: " .. tostring(err))
    return ok
end

local function tick(ctx, ms)
    ctx.clock = ctx.clock + ms
    local list = {}
    for i, fn in ipairs(ctx.ticks) do list[i] = fn end
    for _, fn in ipairs(list) do fn() end
end

local function said(ctx, line)
    for _, s in ipairs(ctx.said) do if s == line then return true end end
    return false
end

local function done(ctx) return said(ctx, "REGRESSION DONE") end

-- Ticks (100 ms each) until the run is done or n ticks pass.
local function drive(ctx, n)
    for _ = 1, n do
        if done(ctx) then return true end
        tick(ctx, 100)
    end
    return done(ctx)
end

local function startedBefore(ctx, a, b)
    local ia, ib
    for i, name in ipairs(ctx.order) do
        if name == a and not ia then ia = i end
        if name == b and not ib then ib = i end
    end
    return ia ~= nil and (ib == nil or ia < ib)
end

local EXPECT_ORDER = { "run", "powers", "minds", "channel", "bodies", "guard", "spawns", "enhancements",
    "styles", "abilities", "chainEditor", "fastTravel" }

local function checkWaiting(check, ctx)
    check(ctx.order[1] == "run" and ctx.order[2] == "powers",
        "regression: SFTest.run then powers start first: " .. table.concat(ctx.order, ","))
    for _ = 1, 10 do tick(ctx, 100) end
    check(not startedBefore(ctx, "minds", "zzz"), "regression: minds waits while powers (2.2 s) hasn't finished")
    for _ = 1, 20 do tick(ctx, 100) end
    check(startedBefore(ctx, "minds", "zzz"), "regression: minds starts once powers printed its summary")
    check(not startedBefore(ctx, "bodies", "zzz"), "regression: channel (no summary) is waited for, not skipped")
end

local function checkFullRun(check, ctx)
    local finished = drive(ctx, 2000)
    check(finished, "regression: the run reaches REGRESSION DONE")
    check(table.concat(ctx.order, ",") == table.concat(EXPECT_ORDER, ","),
        "regression: suites then UI steps run in order: " .. table.concat(ctx.order, ","))
    check(#ctx.ticks == 0, "regression: no OnTick handler is left behind (" .. #ctx.ticks .. ")")
    -- 3+4+1(minds error)+1(channel timeout)+2+5+1+6 = 23 suite checks; UI: styles, picker, editor, fast travel = 4.
    local total = "REGRESSION: 27 checks, 6 failed"
    check(said(ctx, total), "regression: console has the totals line " .. total)
    check(ctx.said[#ctx.said] == "REGRESSION DONE", "regression: the console ends with REGRESSION DONE")
    local out = ctx.storage.out
    check(out[#out] == "REGRESSION DONE\n" and out[#out - 1] == total .. "\n",
        "regression: the log ends with the totals then REGRESSION DONE: " .. tostring(out[#out - 1]))
    check(out.closed == true, "regression: the log is closed")
    check(said(ctx, "[SFTest] log: ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkRegression.log"),
        "regression: it says the log went to mod storage")
    local log = table.concat(out)
    check(log:find("minds blew up", 1, true) ~= nil, "regression: the minds error is in the log")
    check(log:find("FAIL channel", 1, true) ~= nil and log:find("timeout", 1, true) ~= nil,
        "regression: channel's timeout is a failed check in the log")
    check(log:find("FAIL ui chain editor", 1, true) ~= nil, "regression: the chain editor error is a failed UI check")
    check(log:find("SKIP ui shrine window", 1, true) ~= nil, "regression: no shrine registered is a SKIP line")
    check(ctx.panel.closed >= 2, "regression: the Styles page is closed after the smoke steps")
end

-- A full run started by hand: order, waiting, isolation, totals, final lines, log in mod storage.
local function fullRun(check, ctx)
    ctx.storage = modStorage({})
    stubWorld(ctx, ctx.storage)
    stubSuites(ctx)
    if not load(check, ctx) then return end
    for _, fn in ipairs(ctx.starts) do fn() end
    check(type(SFTest.regression) == "function", "regression: SFTest.regression is installed once the game starts")
    if type(SFTest.regression) ~= "function" then return end
    SFTest.regression()
    checkWaiting(check, ctx)
    check(SFTest.regression() == false, "regression: a second call while running is refused")
    checkFullRun(check, ctx)
end

-- Mod storage refuses the log: getFileWriter (~/Zomboid/Lua/) gets it.
local function fallbackLog(check, ctx)
    ctx.storage = modStorage({}, false)
    stubWorld(ctx, ctx.storage)
    stubSuites(ctx)
    if not load(check, ctx) then return end
    SFRegression.run()
    drive(ctx, 2000)
    local out = ctx.fw.out
    check(out[#out] == "REGRESSION DONE\n", "regression: refused by mod storage, the log goes to getFileWriter")
    check(said(ctx, "[SFTest] log: ~/Zomboid/Lua/StyleFrameworkRegression.log"),
        "regression: it says the log went to ~/Zomboid/Lua")
end

-- The marker: present, it's deleted and the run starts 5 s after OnGameStart; absent, nothing runs.
local function marker(check, ctx)
    ctx.storage = modStorage({ ["regression.autorun"] = true })
    stubWorld(ctx, ctx.storage)
    stubSuites(ctx)
    if not load(check, ctx) then return end
    check(#ctx.starts == 1, "regression: one OnGameStart handler is added")
    for _, fn in ipairs(ctx.starts) do fn() end
    check(ctx.storage.deleted[1] == "regression.autorun" and not ctx.storage.files["regression.autorun"],
        "regression: the autorun marker is deleted")
    for _ = 1, 49 do tick(ctx, 100) end
    check(#ctx.order == 0, "regression: nothing runs before 5 s")
    tick(ctx, 100)
    check(ctx.order[1] == "run", "regression: the run starts 5 s after OnGameStart")
    check(drive(ctx, 2000), "regression: the autorun reaches REGRESSION DONE")

    local quiet = {}
    ctx.storage = modStorage({})
    stubWorld(quiet, ctx.storage)
    quiet.here = ctx.here
    stubSuites(quiet)
    if not load(check, quiet) then return end
    for _, fn in ipairs(quiet.starts) do fn() end
    for _ = 1, 100 do tick(quiet, 100) end
    check(#quiet.order == 0 and #ctx.storage.deleted == 0, "regression: no marker, no run and nothing deleted")
end

return function(T)
    local check = T.check
    for _, scenario in ipairs({ fullRun, fallbackLog, marker }) do
        local restore = saveGlobals()
        local ok, err = pcall(scenario, check, { here = T.here })
        restore()
        check(ok, "regression: scenario runs without error: " .. tostring(err))
    end
end
