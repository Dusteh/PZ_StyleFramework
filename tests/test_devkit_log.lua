-- dev/SF_DevKitTest.lua's test log: mod storage first (~/Zomboid/mod_storage/StyleFramework/), confirmed with
-- exists(), else getFileWriter (~/Zomboid/Lua/); each run prints where its log went.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, here, ...).
return function(T)
    local check, here = T.check, T.here
    local MOD_LINE = "[SFTest] log: ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkTests.log"
    local LUA_LINE = "[SFTest] log: ~/Zomboid/Lua/StyleFrameworkTests.log"
    local REFUSED_LINE = "[SFTest] mod storage refused StyleFrameworkTests.log"

    -- The game, stubbed for the load (put back afterwards).
    local saved = { SFTest = SFTest, getModStorage = getModStorage, getFileWriter = getFileWriter, print = print }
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
    if not loaded then return end
    check(type(Test._openTestLog) == "function", "devkit log: SFTest._openTestLog is exposed")
    check(type(Test._writeTestLog) == "function", "devkit log: SFTest._writeTestLog is exposed")
    if type(Test._openTestLog) ~= "function" or type(Test._writeTestLog) ~= "function" then return end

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
    local fw
    local function stubGame(storage, writerWorks)
        fw = { calls = {}, out = {} }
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
    local said
    local function run(lines, append)
        said = {}
        print = function(s) said[#said + 1] = tostring(s) end
        local ok, err = pcall(Test._writeTestLog, lines, append)
        print = saved.print
        return ok, err
    end
    local function saidLine(line)
        for _, s in ipairs(said) do if s == line then return true end end
        return false
    end

    -- Mod storage works: it's used first, confirmed, and the console says where.
    local st = modStorage(true)
    stubGame(st, true)
    local w, dest = Test._openTestLog(true)
    check(w ~= nil and dest == "mod_storage" and st.calls[1] == "appender StyleFrameworkTests.log",
        "devkit log: openTestLog appends through mod storage first and says so: " .. tostring(dest))
    check(#fw.calls == 0, "devkit log: getFileWriter isn't touched while mod storage works")
    st = modStorage(true)
    stubGame(st, true)
    local ok, err = run({ "a", "b" }, false)
    check(ok, "devkit log: writeTestLog runs: " .. tostring(err))
    check(st.calls[1] == "writer StyleFrameworkTests.log" and table.concat(st.out) == "a\nb\n" and st.out.closed,
        "devkit log: a fresh log is written through storage:writer and closed")
    check(st.calls[2] == "exists StyleFrameworkTests.log", "devkit log: the file is confirmed with storage:exists()")
    check(#fw.calls == 0 and saidLine(MOD_LINE) and #said == 1,
        "devkit log: mod storage kept it: prints the mod_storage path only: " .. table.concat(said, " | "))

    -- Mod storage refuses the file (exists() false): it says so and falls back to getFileWriter.
    st = modStorage(false)
    stubGame(st, true)
    ok, err = run({ "x" }, true)
    check(ok, "devkit log: writeTestLog runs with storage refusing: " .. tostring(err))
    check(saidLine(REFUSED_LINE), "devkit log: a refusal is printed: " .. table.concat(said, " | "))
    check(fw.calls[1] and fw.calls[1].name == "StyleFrameworkTests.log" and fw.calls[1].append == true
        and table.concat(fw.out) == "x\n" and fw.out.closed,
        "devkit log: refused, the lines go through getFileWriter (appending)")
    check(saidLine(LUA_LINE) and not saidLine(MOD_LINE), "devkit log: refused, the Lua path is printed")

    -- exists() erroring counts as a refusal too.
    st = modStorage("error")
    stubGame(st, true)
    ok = run({ "y" }, false)
    check(ok and saidLine(REFUSED_LINE) and saidLine(LUA_LINE) and fw.calls[1] and fw.calls[1].append == false,
        "devkit log: exists() failing falls back to getFileWriter: " .. table.concat(said, " | "))

    -- No getModStorage (or it fails): getFileWriter, and the Lua path.
    stubGame(false, true)
    w, dest = Test._openTestLog(false)
    check(w ~= nil and dest == "lua",
        "devkit log: no getModStorage: openTestLog uses getFileWriter: " .. tostring(dest))
    stubGame(false, true)
    ok = run({ "z" }, true)
    check(ok and saidLine(LUA_LINE) and not saidLine(REFUSED_LINE) and table.concat(fw.out) == "z\n",
        "devkit log: no getModStorage: the Lua path is printed: " .. table.concat(said, " | "))
    stubGame("error", true)
    ok = run({ "z" }, true)
    check(ok and saidLine(LUA_LINE), "devkit log: getModStorage failing falls back to getFileWriter")

    -- Nothing can write: no path is claimed.
    stubGame(false, false)
    w, dest = Test._openTestLog(true)
    check(w == nil and dest == nil, "devkit log: nothing to write with: openTestLog returns nil")
    ok = run({ "q" }, true)
    check(ok and not saidLine(LUA_LINE) and not saidLine(MOD_LINE),
        "devkit log: nothing written: no log path printed: " .. table.concat(said, " | "))

    getModStorage, getFileWriter, print = saved.getModStorage, saved.getFileWriter, saved.print
end
