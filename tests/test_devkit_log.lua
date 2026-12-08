-- dev/SF_DevKitTest.lua's test log: mod storage first (~/Zomboid/mod_storage/StyleFramework/), confirmed with
-- exists(), else getFileWriter (~/Zomboid/Lua/); each run prints where its log went.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, here, ...).
local MOD_LINE = "[SFTest] log: ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkTests.log"
local LUA_LINE = "[SFTest] log: ~/Zomboid/Lua/StyleFrameworkTests.log"
local REFUSED_LINE = "[SFTest] mod storage refused StyleFrameworkTests.log"

-- Loads dev/SF_DevKitTest.lua with its requires stubbed; returns SFTest, or nil if it can't be tested.
local function loadDevKit(check, here, saved)
    local mods = { "StyleFramework/SF_Attacks", "StyleFramework/SF_Abilities", "StyleFramework/SF_Match" }
    local savedLoaded = {}
    for _, m in ipairs(mods) do
        savedLoaded[m] = package.loaded[m]
        package.loaded[m] = {}
    end
    local loaded, loadErr = pcall(dofile, here .. "/dev/SF_DevKitTest.lua")
    local Test = SFTest
    for _, m in ipairs(mods) do package.loaded[m] = savedLoaded[m] end
    SFTest = saved.SFTest
    check(loaded, "devkit log: dev/SF_DevKitTest.lua loads with the game stubbed: " .. tostring(loadErr))
    if not loaded then return nil end
    check(type(Test._openTestLog) == "function", "devkit log: SFTest._openTestLog is exposed")
    check(type(Test._writeTestLog) == "function", "devkit log: SFTest._writeTestLog is exposed")
    if type(Test._openTestLog) ~= "function" or type(Test._writeTestLog) ~= "function" then return nil end
    return Test
end

local function fileWriter(into)
    return { write = function(_, s) into[#into + 1] = s end, close = function() into.closed = true end }
end

-- A ModStorage stub: writer/appender/exists, as the B42 API (no path accessor).
local function modStorage(keeps)
    local s = { calls = {}, out = {} }
    function s.writer(_, name) s.calls[#s.calls + 1] = "writer " .. name return fileWriter(s.out) end
    function s.appender(_, name) s.calls[#s.calls + 1] = "appender " .. name return fileWriter(s.out) end
    function s.exists(_, name)
        s.calls[#s.calls + 1] = "exists " .. name
        if keeps == "error" then error("exists blew up") end
        return keeps
    end
    return s
end

-- Stubs getModStorage/getFileWriter (the caller puts them back); ctx.fw records the getFileWriter calls.
local function stubGame(ctx, storage, writerWorks)
    local fw = { calls = {}, out = {} }
    ctx.fw = fw
    if storage == false then
        getModStorage = nil
    elseif storage == "error" then
        getModStorage = function() error("no storage") end
    else
        getModStorage = function() return storage end
    end
    getFileWriter = function(name, create, append)
        fw.calls[#fw.calls + 1] = { name = name, create = create, append = append }
        if not writerWorks then error("no writer") end
        return fileWriter(fw.out)
    end
end

-- Runs writeTestLog with print captured into ctx.said (print is put back before returning).
local function run(ctx, lines, append)
    local said = {}
    ctx.said = said
    print = function(s) said[#said + 1] = tostring(s) end
    local ok, err = pcall(ctx.Test._writeTestLog, lines, append)
    print = ctx.saved.print
    return ok, err
end

local function saidLine(ctx, line)
    for _, s in ipairs(ctx.said) do if s == line then return true end end
    return false
end

-- Mod storage works: it's used first, confirmed, and the console says where.
local function modStorageOk(check, ctx)
    local st = modStorage(true)
    stubGame(ctx, st, true)
    local w, dest = ctx.Test._openTestLog(true)
    check(w ~= nil and dest == "mod_storage" and st.calls[1] == "appender StyleFrameworkTests.log",
        "devkit log: openTestLog appends through mod storage first and says so: " .. tostring(dest))
    check(#ctx.fw.calls == 0, "devkit log: getFileWriter isn't touched while mod storage works")
    st = modStorage(true)
    stubGame(ctx, st, true)
    local ok, err = run(ctx, { "a", "b" }, false)
    check(ok, "devkit log: writeTestLog runs: " .. tostring(err))
    check(st.calls[1] == "writer StyleFrameworkTests.log" and table.concat(st.out) == "a\nb\n" and st.out.closed,
        "devkit log: a fresh log is written through storage:writer and closed")
    check(st.calls[2] == "exists StyleFrameworkTests.log", "devkit log: the file is confirmed with storage:exists()")
    check(#ctx.fw.calls == 0 and saidLine(ctx, MOD_LINE) and #ctx.said == 1,
        "devkit log: mod storage kept it: prints the mod_storage path only: " .. table.concat(ctx.said, " | "))
end

-- Mod storage refuses the file (exists() false): it says so and falls back to getFileWriter.
local function modStorageRefused(check, ctx)
    stubGame(ctx, modStorage(false), true)
    local ok, err = run(ctx, { "x" }, true)
    local fw = ctx.fw
    check(ok, "devkit log: writeTestLog runs with storage refusing: " .. tostring(err))
    check(saidLine(ctx, REFUSED_LINE), "devkit log: a refusal is printed: " .. table.concat(ctx.said, " | "))
    check(fw.calls[1] and fw.calls[1].name == "StyleFrameworkTests.log" and fw.calls[1].append == true
        and table.concat(fw.out) == "x\n" and fw.out.closed,
        "devkit log: refused, the lines go through getFileWriter (appending)")
    check(saidLine(ctx, LUA_LINE) and not saidLine(ctx, MOD_LINE), "devkit log: refused, the Lua path is printed")
end

-- exists() erroring counts as a refusal too.
local function existsError(check, ctx)
    stubGame(ctx, modStorage("error"), true)
    local ok = run(ctx, { "y" }, false)
    local fw = ctx.fw
    check(ok and saidLine(ctx, REFUSED_LINE) and saidLine(ctx, LUA_LINE) and fw.calls[1]
        and fw.calls[1].append == false,
        "devkit log: exists() failing falls back to getFileWriter: " .. table.concat(ctx.said, " | "))
end

-- No getModStorage (or it fails): getFileWriter, and the Lua path.
local function noModStorage(check, ctx)
    stubGame(ctx, false, true)
    local w, dest = ctx.Test._openTestLog(false)
    check(w ~= nil and dest == "lua",
        "devkit log: no getModStorage: openTestLog uses getFileWriter: " .. tostring(dest))
    stubGame(ctx, false, true)
    local ok = run(ctx, { "z" }, true)
    check(ok and saidLine(ctx, LUA_LINE) and not saidLine(ctx, REFUSED_LINE) and table.concat(ctx.fw.out) == "z\n",
        "devkit log: no getModStorage: the Lua path is printed: " .. table.concat(ctx.said, " | "))
    stubGame(ctx, "error", true)
    ok = run(ctx, { "z" }, true)
    check(ok and saidLine(ctx, LUA_LINE), "devkit log: getModStorage failing falls back to getFileWriter")
end

-- Nothing can write: no path is claimed.
local function nothingWrites(check, ctx)
    stubGame(ctx, false, false)
    local w, dest = ctx.Test._openTestLog(true)
    check(w == nil and dest == nil, "devkit log: nothing to write with: openTestLog returns nil")
    local ok = run(ctx, { "q" }, true)
    check(ok and not saidLine(ctx, LUA_LINE) and not saidLine(ctx, MOD_LINE),
        "devkit log: nothing written: no log path printed: " .. table.concat(ctx.said, " | "))
end

return function(T)
    local check = T.check
    -- The game, stubbed for the load (put back afterwards).
    local saved = { SFTest = SFTest, getModStorage = getModStorage, getFileWriter = getFileWriter, print = print }
    local Test = loadDevKit(check, T.here, saved)
    if not Test then return end

    local ctx = { Test = Test, saved = saved }
    modStorageOk(check, ctx)
    modStorageRefused(check, ctx)
    existsError(check, ctx)
    noModStorage(check, ctx)
    nothingWrites(check, ctx)

    getModStorage, getFileWriter, print = saved.getModStorage, saved.getFileWriter, saved.print
end
