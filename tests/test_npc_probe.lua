-- dev/SF_NpcProbe.lua's modSigns and dev/SF_NpcProbeRunner.lua's runner (NPCProbe.run / list / spawn / cleanup and
-- its OnTick step), loaded with the game stubbed: the console lines and the results log they write.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, here, ...).

-- A private Events table (Add / Remove), so the probe's handlers never join the shared stubs' events.
local function privateEvents()
    return setmetatable({}, { __index = function(t, name)
        local event = { fns = {} }
        function event.Add(fn) event.fns[#event.fns + 1] = fn end
        function event.Remove(fn)
            for i, f in ipairs(event.fns) do
                if f == fn then table.remove(event.fns, i) return end
            end
        end
        rawset(t, name, event)
        return event
    end })
end

-- What the probe prints (print is replaced while it's loaded and checked).
local said = {}
local function clearSaid()
    said = {}
    return said
end

local GLOBALS = { "print", "NPCProbe", "Events", "getPlayer", "isClient", "isServer", "getModStorage", "getFileWriter",
    "EchoesOfHumanity", "ProjectALife" }

-- Loads the three probe files with their requires stubbed; returns NPCProbe and the restore function.
local function loadProbe(T, logOut)
    local saved, savedLoaded = {}, {}
    for _, name in ipairs(GLOBALS) do saved[name] = _G[name] end
    local mods = { "StyleFramework/SF_NpcProbe", "StyleFramework/SF_NpcProbeRunner" }
    for _, m in ipairs(mods) do savedLoaded[m] = package.loaded[m] end
    NPCProbe, Events = nil, privateEvents()
    print = function(s) said[#said + 1] = tostring(s) end
    getPlayer = function() return nil end
    isClient = function() return false end
    isServer = function() return false end
    getModStorage = nil
    getFileWriter = function()
        return { write = function(_, s) logOut[#logOut + 1] = s end, close = function() logOut.closed = true end }
    end
    EchoesOfHumanity, ProjectALife = nil, nil
    local function restore()
        for _, name in ipairs(GLOBALS) do _G[name] = saved[name] end
        for _, m in ipairs(mods) do package.loaded[m] = savedLoaded[m] end
    end
    local ok, err = pcall(function()
        dofile(T.here .. "/dev/SF_NpcProbe.lua")
        package.loaded["StyleFramework/SF_NpcProbe"] = true
        dofile(T.here .. "/dev/SF_NpcProbeRunner.lua")
        package.loaded["StyleFramework/SF_NpcProbeRunner"] = true
        dofile(T.here .. "/dev/SF_NpcProbeTest.lua")
    end)
    T.check(ok, "npc probe: the probe, runner and test files load with the game stubbed: " .. tostring(err))
    return ok and NPCProbe or nil, restore
end

local function has(list, text)
    for _, line in ipairs(list) do
        if line == text then return true end
    end
    return false
end

local function modSignsChecks(T, P)
    local signs = P._modSigns
    T.check(type(signs) == "function", "npc probe: NPCProbe._modSigns is exposed")
    if type(signs) ~= "function" then return end
    local body = { getVariableString = function() return "strike" end, isAiming = function() return true end,
        getModData = function()
            return { brain = { program = { name = "Bandit" }, tasks = { { action = "Hit" } } } }
        end }
    T.check(signs(body, "alife") == "phase=strike anim=-", "npc probe: alife signs without A-Life's animations")
    ProjectALife = { Animations = { current = { [body] = "Slash" } } }
    T.check(signs(body, "alife") == "phase=strike anim=Slash", "npc probe: alife signs with its current animation")
    ProjectALife = nil
    T.check(signs({}, "alife") == "phase=nil anim=-", "npc probe: alife signs on a body without the method")
    T.check(signs(body, "bandits") == "program=Bandit task=Hit", "npc probe: bandits signs from its brain")
    local bare = { getModData = function() return { brain = "x" } end }
    T.check(signs(bare, "bandits") == "program=- task=-", "npc probe: bandits signs without a brain table")
    local empty = { getModData = function() return { brain = { program = {}, tasks = {} } } end }
    T.check(signs(empty, "bandits") == "program=- task=-", "npc probe: bandits signs with an empty brain")
    T.check(signs(body, "echoes") == "aiming=true", "npc probe: echoes signs")
    T.check(signs(body, "knoxbound") == "", "npc probe: no signs for other kinds")
end

-- Runs OnTick until the run ends (or n ticks), advancing the clock by ms per tick.
local function tickAll(T, n, ms)
    for _ = 1, n do
        for _, fn in ipairs(Events.OnTick.fns) do pcall(fn) end
        T.advanceClock(ms or 100)
    end
end

local function runnerChecks(T, P)
    local R = P.runner
    T.check(type(R) == "table" and type(R.tests) == "table", "npc probe: NPCProbe.runner holds the tests")
    if type(R) ~= "table" or type(R.tests) ~= "table" then return end
    local realTests = R.tests
    R.tests = {
        { name = "fake_pass", available = function() return true end, fn = function(t) t.wait(50) t.note("n1") end },
        { name = "fake_abort", available = function() return true end, fn = function(t) t.need(false, "nope") end },
        { name = "fake_skip", available = function() return true end, fn = function(t) t.skip("why") end },
        { name = "fake_error", available = function() return true end, fn = function() error("boom", 0) end },
        { name = "fake_gone", available = function() return false end, fn = function() end },
        { name = "fake_hidden", available = function() return true end, fn = function() end, byNameOnly = true },
        { name = "fake_slow", available = function() return true end,
            fn = function(t) t.waitFor(function() end, 1e9) end },
    }
    local printed = clearSaid()
    P.list()
    T.check(has(printed, "[NPCProbe] test fake_hidden (by name only)") and has(printed, "[NPCProbe] test fake_pass"),
        "npc probe: list prints every test")
    printed = clearSaid()
    P.run()
    T.check(has(printed, "[NPCProbe] NPCProbe: running 5 tests"), "npc probe: run queues the available tests")
    T.check(has(printed, "[NPCProbe] result test=fake_gone status=skip reason=\"its NPC mod isn't loaded\""),
        "npc probe: run skips a test whose mod isn't loaded")
    P.run()
    T.check(has(printed, "[NPCProbe] NPCProbe tests are already running"), "npc probe: no second run")
    tickAll(T, 20, 100)
    tickAll(T, 1, 120001)
    tickAll(T, 5, 100)
    local expect = {
        "[NPCProbe] result test=fake_pass status=pass notes=\"n1\"",
        "[NPCProbe] result test=fake_abort status=fail failures=\"nope\"",
        "[NPCProbe] result test=fake_skip status=skip reason=\"why\"",
        "[NPCProbe] result test=fake_error status=fail failures=\"error: boom\"",
        "[NPCProbe] result test=fake_slow status=fail failures=\"timed out\"",
        "[NPCProbe] NPCProbe: 1 passed, 3 failed, 2 skipped",
    }
    for _, line in ipairs(expect) do T.check(has(printed, line), "npc probe: run prints " .. line) end
    R.tests = realTests
end

local function commandChecks(T, P, logOut)
    T.check(logOut[1] == "NPCProbe run all\n" and logOut[#logOut] == "NPCProbe: 1 passed, 3 failed, 2 skipped\n"
        and logOut.closed == true, "npc probe: the results log holds the run, then its summary")
    local printed = clearSaid()
    isClient = function() return true end
    P.run()
    isClient = function() return false end
    T.check(has(printed, "[NPCProbe] NPCProbe tests run in single player only"), "npc probe: single player only")
    P.spawn("bogus")
    T.check(has(printed, "[NPCProbe] NPCProbe.spawn: eoh_melee, eoh_ranged or alife"), "npc probe: spawn kinds")
    P.spawn("eoh_melee")
    T.check(has(printed, "[NPCProbe] Echoes of Humanity isn't loaded"), "npc probe: spawn needs EoH")
    P.spawn("alife")
    T.check(has(printed, "[NPCProbe] A-Life's DebugService isn't loaded"), "npc probe: spawn needs A-Life")
    P.cleanup()
    T.check(has(printed, "[NPCProbe] NPCProbe: removed the kit's NPCs"), "npc probe: cleanup")
end

return function(T)
    local logOut = {}
    local P, restore = loadProbe(T, logOut)
    if P then
        local ok, err = pcall(function()
            modSignsChecks(T, P)
            runnerChecks(T, P)
            commandChecks(T, P, logOut)
        end)
        T.check(ok, "npc probe: checks run without error: " .. tostring(err))
    end
    restore()
end
