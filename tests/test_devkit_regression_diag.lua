-- dev/SF_DevKitRegression.lua's diagnostics (gm-9oi.20): the autorun marker is looked for in mod storage AND
-- ~/Zomboid/Lua (getFileReader), with one "[SFTest] autorun marker: ..." line on OnGameStart either way; the log
-- falls back from mod storage to getFileWriter with each attempt reported (or "log write FAILED"); every failing
-- check is its own "[SFTest] FAIL <name>: <reason>" console line, and the totals are followed by the failing names.
local GLOBALS = { "Events", "getTimestampMs", "getModStorage", "getFileWriter", "getFileReader",
    "getSpecificPlayer", "getPlayerInfoPanel", "SFTest", "SFDevKit", "SFRegression", "print" }

local STORAGE_MARKER = "~/Zomboid/mod_storage/StyleFramework/regression.autorun"
local LUA_MARKER = "~/Zomboid/Lua/regression.autorun"

local function saveGlobals()
    local saved = {}
    for _, name in ipairs(GLOBALS) do saved[name] = _G[name] end
    return function()
        for _, name in ipairs(GLOBALS) do _G[name] = saved[name] end
    end
end

local function sink(into)
    return {
        write = function(_, s) into[#into + 1] = s end,
        flush = function() into.flushed = true end,
        close = function() into.closed = true end,
    }
end

-- ctx.luaFiles: name -> content of ~/Zomboid/Lua files (getFileReader/getFileWriter); ctx.fwFails makes
-- getFileWriter return nil. storage: a mod storage stub, or nil for no getModStorage at all.
local function stubWorld(ctx, storage)
    ctx.clock, ctx.ticks, ctx.starts, ctx.said, ctx.out = 0, {}, {}, {}, {}
    ctx.luaFiles = ctx.luaFiles or {}
    Events = {
        OnTick = { Add = function(fn) ctx.ticks[#ctx.ticks + 1] = fn end,
            Remove = function(fn)
                for i = #ctx.ticks, 1, -1 do if ctx.ticks[i] == fn then table.remove(ctx.ticks, i) end end
            end },
        OnGameStart = { Add = function(fn) ctx.starts[#ctx.starts + 1] = fn end, Remove = function() end },
    }
    getTimestampMs = function() return ctx.clock end
    getModStorage = storage and function() return storage end or nil
    getFileReader = function(name)
        local content = ctx.luaFiles[name]
        if content == nil then return nil end
        local first = content:match("^([^\n]*)")
        local done = false
        return { readLine = function()
            if done or content == "" then return nil end
            done = true
            return first
        end, close = function() end }
    end
    getFileWriter = function(name)
        if ctx.fwFails then return nil end
        ctx.luaFiles[name] = ""
        local out = {}
        ctx.out[name] = out
        return { write = function(_, s)
            out[#out + 1] = s
            ctx.luaFiles[name] = ctx.luaFiles[name] .. s
        end, close = function() out.closed = true end }
    end
    print = function(s) ctx.said[#ctx.said + 1] = tostring(s) end
    getSpecificPlayer = function() return nil end
    getPlayerInfoPanel = function() return nil end
    SFDevKit = nil
end

local function modStorage(files, writerErrors, readLines)
    local s = { files = files or {}, out = {}, deleted = {} }
    function s.writer(_, name)
        if writerErrors then error("writer exploded") end
        s.files[name] = true
        return sink(s.out)
    end
    function s.exists(_, name) return s.files[name] == true end
    function s.delete(_, name)
        s.deleted[#s.deleted + 1] = name
        s.files[name] = nil
    end
    if readLines ~= nil then
        function s.reader(_, name)
            if not s.files[name] then return nil end
            local lines = readLines == "out" and s.out or readLines
            local i = 0
            return {
                readLine = function()
                    i = i + 1
                    local line = lines[i]
                    return line and line:gsub("\r?\n$", "") or nil
                end,
                close = function() end,
            }
        end
    end
    return s
end

-- Two suites (run: one named FAIL; powers: errors) and two UI steps (one fails), set after the file loads.
local function stubSuites(ctx)
    ctx.order = {}
    SFTest = {
        run = function()
            ctx.order[#ctx.order + 1] = "run"
            print("[SFTest] ok   fine")
            print("[SFTest] FAIL grip moves to secondary")
            print("[SFTest] 2 checks, 1 failed")
        end,
        powers = function() ctx.order[#ctx.order + 1] = "powers" error("powers blew up") end,
    }
end

local function load(check, ctx)
    local ok, err = pcall(dofile, ctx.here .. "/dev/SF_DevKitRegression.lua")
    check(ok, "regression diag: dev/SF_DevKitRegression.lua loads: " .. tostring(err))
    if not ok then return false end
    SFRegression.SUITES = { { name = "run", timeout = 1000 }, { name = "powers", timeout = 1000 } }
    SFRegression.UI = {
        { name = "good window", fn = function() return true, "fine" end },
        { name = "bad window", fn = function() return false, "never opened" end },
    }
    return true
end

local function tick(ctx, ms)
    ctx.clock = ctx.clock + ms
    local list = {}
    for i, fn in ipairs(ctx.ticks) do list[i] = fn end
    for _, fn in ipairs(list) do fn() end
end

local function indexOf(ctx, line)
    for i, s in ipairs(ctx.said) do if s == line then return i end end
    return nil
end

local function saidMatching(ctx, pattern)
    for _, s in ipairs(ctx.said) do if s:find(pattern) then return s end end
    return nil
end

local function drive(ctx)
    for _ = 1, 200 do
        if indexOf(ctx, "REGRESSION DONE") then return true end
        tick(ctx, 100)
    end
    return indexOf(ctx, "REGRESSION DONE") ~= nil
end

local function gameStart(ctx)
    for _, fn in ipairs(ctx.starts) do fn() end
end

-- Marker only in ~/Zomboid/Lua: found there, consumed, and the run starts 5 s later.
local function markerInLuaDir(check, ctx)
    ctx.luaFiles = { ["regression.autorun"] = "autorun\n" }
    stubWorld(ctx, modStorage({}))
    stubSuites(ctx)
    if not load(check, ctx) then return end
    gameStart(ctx)
    check(indexOf(ctx, "[SFTest] autorun marker: found at " .. LUA_MARKER) ~= nil,
        "regression diag: the marker in ~/Zomboid/Lua is found and said: " .. tostring(ctx.said[1]))
    check(ctx.luaFiles["regression.autorun"] == "", "regression diag: the ~/Zomboid/Lua marker is consumed (emptied)")
    for _ = 1, 51 do tick(ctx, 100) end
    check(ctx.order[1] == "run", "regression diag: the run starts from the ~/Zomboid/Lua marker")
end

-- Marker in mod storage: found there (the existing path), and said.
local function markerInStorage(check, ctx)
    stubWorld(ctx, modStorage({ ["regression.autorun"] = true }))
    stubSuites(ctx)
    if not load(check, ctx) then return end
    gameStart(ctx)
    check(indexOf(ctx, "[SFTest] autorun marker: found at " .. STORAGE_MARKER) ~= nil,
        "regression diag: the marker in mod storage is found and said")
end

-- No marker anywhere (and an empty, already-consumed one in ~/Zomboid/Lua): one "not found" line naming both paths.
local function markerAbsent(check, ctx)
    ctx.luaFiles = { ["regression.autorun"] = "" }
    stubWorld(ctx, modStorage({}))
    stubSuites(ctx)
    if not load(check, ctx) then return end
    gameStart(ctx)
    local line = saidMatching(ctx, "^%[SFTest%] autorun marker: not found %(checked ")
    check(line ~= nil and line:find(STORAGE_MARKER, 1, true) ~= nil and line:find(LUA_MARKER, 1, true) ~= nil,
        "regression diag: not found names both checked paths: " .. tostring(line))
    for _ = 1, 100 do tick(ctx, 100) end
    check(#ctx.order == 0, "regression diag: no marker, no run")

    local bare = { here = ctx.here }
    stubWorld(bare, nil)
    stubSuites(bare)
    if not load(check, bare) then return end
    gameStart(bare)
    line = saidMatching(bare, "^%[SFTest%] autorun marker: not found")
    check(line ~= nil and line:find("getModStorage", 1, true) ~= nil,
        "regression diag: without getModStorage the line says why: " .. tostring(line))
end

-- Mod storage's writer errors: the attempt is reported and getFileWriter gets the log.
local function logFallback(check, ctx)
    stubWorld(ctx, modStorage({}, true))
    stubSuites(ctx)
    if not load(check, ctx) then return end
    SFRegression.run()
    check(drive(ctx), "regression diag: the run finishes")
    local out = ctx.out["StyleFrameworkRegression.log"]
    check(out ~= nil and out[#out] == "REGRESSION DONE\n",
        "regression diag: the log goes to getFileWriter when the storage writer errors")
    check(saidMatching(ctx, "^%[SFTest%] log: mod storage failed: .*writer exploded") ~= nil,
        "regression diag: the mod storage failure is reported with its reason")
    check(indexOf(ctx, "[SFTest] log: ~/Zomboid/Lua/StyleFrameworkRegression.log") ~= nil,
        "regression diag: the final log path is said")

    local none = { here = ctx.here, fwFails = true }
    stubWorld(none, nil)
    stubSuites(none)
    if not load(check, none) then return end
    SFRegression.run()
    drive(none)
    check(saidMatching(none, "^%[SFTest%] log write FAILED: ") ~= nil,
        "regression diag: no writer at all says log write FAILED")
end

-- Every failing check is its own console line, and the totals are followed by the failing names.
local function failLines(check, ctx)
    stubWorld(ctx, modStorage({}))
    stubSuites(ctx)
    if not load(check, ctx) then return end
    SFRegression.run()
    check(drive(ctx), "regression diag: the run finishes")
    local expect = { "[SFTest] FAIL run: grip moves to secondary", "[SFTest] FAIL powers: error: ",
        "[SFTest] FAIL ui bad window: never opened" }
    for _, prefix in ipairs(expect) do
        check(saidMatching(ctx, "^" .. prefix:gsub("%p", "%%%0")) ~= nil,
            "regression diag: console has " .. prefix)
    end
    check(saidMatching(ctx, "^%[SFTest%] FAIL ui good window") == nil, "regression diag: passing UI has no FAIL")
    local total = indexOf(ctx, "REGRESSION: 5 checks, 3 failed")
    local doneAt = indexOf(ctx, "REGRESSION DONE")
    check(total ~= nil and doneAt ~= nil and total < doneAt, "regression diag: totals then REGRESSION DONE")
    local names = {}
    for i = (total or 0) + 1, (doneAt or 0) - 1 do names[#names + 1] = ctx.said[i] end
    local list = table.concat(names, "\n")
    check(list:find("failing checks (3)", 1, true) ~= nil and list:find("run: grip moves to secondary", 1, true)
        and list:find("powers: error", 1, true) and list:find("ui bad window", 1, true),
        "regression diag: the failing names follow the totals: " .. list)
end

-- Mod storage succeeds: flushes before closing, verifies reader content, and mirrors to ~/Zomboid/Lua.
local function storageMirrorAndFlush(check, ctx)
    local st = modStorage({}, false, "out")
    stubWorld(ctx, st)
    stubSuites(ctx)
    if not load(check, ctx) then return end
    SFRegression.run()
    check(drive(ctx), "regression diag: mirror run finishes")
    check(st.out.flushed == true and st.out.closed == true,
        "regression diag: mod storage writer is flushed and closed")
    local luaOut = ctx.out["StyleFrameworkRegression.log"]
    check(luaOut ~= nil and luaOut[#luaOut] == "REGRESSION DONE\n",
        "regression diag: log is also mirrored to ~/Zomboid/Lua when mod storage succeeds")
    check(indexOf(ctx, "[SFTest] log: ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkRegression.log") ~= nil,
        "regression diag: mod storage path is reported")
    check(indexOf(ctx, "[SFTest] log: ~/Zomboid/Lua/StyleFrameworkRegression.log") ~= nil,
        "regression diag: mirrored ~/Zomboid/Lua path is also reported")
end

-- Mod storage claims exists() == true but reader sees empty/incomplete file: reported as failure and falls back.
local function storageEmptyFallback(check, ctx)
    local st = modStorage({}, false, {})
    stubWorld(ctx, st)
    stubSuites(ctx)
    if not load(check, ctx) then return end
    SFRegression.run()
    check(drive(ctx), "regression diag: empty storage run finishes")
    check(saidMatching(ctx, "^%[SFTest%] log: mod storage failed: .*REGRESSION DONE") ~= nil,
        "regression diag: empty/incomplete mod storage file is caught by reader check")
    check(indexOf(ctx, "[SFTest] log: ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkRegression.log") == nil,
        "regression diag: empty/incomplete mod storage file is not reported as written")
    local luaOut = ctx.out["StyleFrameworkRegression.log"]
    check(luaOut ~= nil and luaOut[#luaOut] == "REGRESSION DONE\n",
        "regression diag: incomplete mod storage falls back to getFileWriter")
    check(indexOf(ctx, "[SFTest] log: ~/Zomboid/Lua/StyleFrameworkRegression.log") ~= nil,
        "regression diag: fallback ~/Zomboid/Lua path is reported")
end

return function(T)
    local check = T.check
    for _, scenario in ipairs({ markerInLuaDir, markerInStorage, markerAbsent, logFallback, failLines,
        storageMirrorAndFlush, storageEmptyFallback }) do
        local restore = saveGlobals()
        local ok, err = pcall(scenario, check, { here = T.here })
        restore()
        check(ok, "regression diag: scenario runs without error: " .. tostring(err))
    end
end
