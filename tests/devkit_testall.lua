-- Offline test of SFDevKit.testAll's sequencing and the death report (dev/SF_DevKitRuns.lua, on top of
-- dev/SF_DevKit.lua), with the game and Style Framework stubbed.
--   lua5.1 tests/devkit_testall.lua
local here = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local fails, checks = 0, 0
local function check(ok, msg) checks = checks + 1 if not ok then fails = fails + 1 print("FAIL " .. msg) end end
local quiet = print
print = function(s) if tostring(s):find("FAIL") then quiet(s) end end

-- Anything not stubbed is a no-op function that returns a no-op table.
local function anything()
    return setmetatable({}, { __index = function() return function() return anything() end end,
        __call = function() return anything() end })
end
local ticks = {}
Events = setmetatable({ OnTick = { Add = function(fn) ticks[#ticks + 1] = fn end } },
    { __index = function() return { Add = function() end, Remove = function() end } end })
local SF = setmetatable({}, { __index = function() return function() return nil end end })
local npcNear = false
local banditNear = false
local function body(kind)
    return { kind = kind, DistTo = function() return 3 end, isDead = function() return false end }
end
SF.forEachNpc = function(fn)
    if npcNear then fn(body("alife")) end
    if banditNear then fn(body("bandits")) end
end
SF.npcKind = function(o) return o.kind end
package.preload["StyleFramework/SF_Attacks"] = function() return SF end
package.preload["StyleFramework/SF_Abilities"] = function() return SF end
setmetatable(_G, { __index = function(_, k) return anything() end })
local now = 0
getTimestampMs = function() return now end
isClient, isServer = function() return false end, function() return false end
getSpecificPlayer = function() return {} end
HaloTextHelper = nil
ProjectALife = nil
-- The other NPC mods aren't loaded (false: the stubbed globals would answer anything).
BanditCustom, Knoxbound, EchoesOfHumanity = false, false, false
-- The death report's hooks, caught so the report can be driven by hand.
local onDamage, onDeath = nil, nil
Events.OnPlayerGetDamage = { Add = function(fn) onDamage = fn end }
Events.OnPlayerDeath = { Add = function(fn) onDeath = fn end }
dofile(here .. "/dev/SF_DevKit.lua")
dofile(here .. "/dev/SF_DevKitRuns.lua")
local function tick() for _, fn in ipairs(ticks) do fn() end end

local order = {}
local function run(name, ord, steps)
    local left = nil
    return { order = ord,
        start = function() order[#order + 1] = "start " .. name left = steps end,
        busy = function() left = left - 1 return left > 0 end,
        counts = function() return { PASS = 2, FAIL = name == "B" and 1 or 0, SKIP = 1 } end,
        after = function() order[#order + 1] = "after " .. name end }
end
SFDevRuns = { B = run("B", 20, 2), A = run("A", 10, 3) }
SFDevKit.testAll()
-- No NPC and no A-Life: it goes straight on.
for _ = 1, 20 do tick() end
check(table.concat(order, ",") == "start A,start B,after A,after B",
    "each run in order, one after the other, then each setup: " .. table.concat(order, ","))
local t = SFDevKit.lastAll and SFDevKit.lastAll.total
check(t and t.PASS == 4 and t.FAIL == 1 and t.SKIP == 2, "the totals add up")

-- With an NPC spawner that works, it waits for the NPC (up to NPC_WAIT_MS) before each run.
order = {}
SFDevRuns = { A = run("A", 10, 1) }
local spawned = 0
SFDevKit.spawnNpc = function() spawned = spawned + 1 return { ok = true } end
SFDevKit.testAll()
tick()
tick()
check(#order == 0, "waits for the spawned NPC before starting")
npcNear = true
for _ = 1, 5 do tick() end
check(order[1] == "start A", "starts once an NPC is near")
for _ = 1, 5 do tick() end
order = {}
npcNear = false
SFDevKit.testAll()
tick()
now = now + SFDevKit.NPC_WAIT_MS + 1
for _ = 1, 5 do tick() end
check(order[1] == "start A", "goes on without one once the wait is over")
-- Two runs, the NPC gone after the first: another is spawned before the second.
for _ = 1, 5 do tick() end
order, spawned, npcNear = {}, 0, false
SFDevRuns = { A = run("A", 10, 3), B = run("B", 20, 1) }
SFDevKit.testAll()
for _ = 1, 3 do tick() end
npcNear = true
tick()
check(order[1] == "start A" and spawned == 1, "an NPC for the first run")
npcNear = false
for _ = 1, 5 do tick() end
check(spawned == 2 and order[2] == nil, "the NPC gone: another spawned before the second run, which waits")
npcNear = true
for _ = 1, 8 do tick() end
check(order[2] == "start B", "the second run starts once it's near")
for _ = 1, 5 do tick() end
-- A second NPC mod loaded: one of each kind before a run, and it waits for both.
order, npcNear, banditNear = {}, true, false
local bandits = 0
SFDevKit.spawners.bandits = function() bandits = bandits + 1 return true end
SFDevRuns = { A = run("A", 10, 1) }
SFDevKit.testAll()
for _ = 1, 3 do tick() end
check(bandits == 1 and #order == 0, "a bandit spawned, and the run waits for it though an A-Life NPC is near")
banditNear = true
for _ = 1, 3 do tick() end
check(order[1] == "start A", "starts once both kinds are near")
for _ = 1, 5 do tick() end
SFDevKit.spawners.bandits = function() return nil, "Bandits isn't loaded" end
order, banditNear = {}, false
SFDevKit.testAll()
for _ = 1, 3 do tick() end
check(order[1] == "start A", "a mod that isn't loaded isn't waited for")
for _ = 1, 5 do tick() end
SFDevRuns = {}
SFDevKit.testAll()
check(SFDevKit.lastAll ~= nil, "with no runs it says so and doesn't hang")

-- The death report: its console lines and DeathReport.log, pinned line for line.
local function list(items)
    return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end
local function part(kind, health, bleeding, burn)
    return { getType = function() return kind end, getHealth = function() return health end,
        bleeding = function() return bleeding end, getBurnTime = function() return burn end }
end
local function held(fullType)
    return fullType and { getFullType = function() return fullType end } or nil
end
local function someone(cls, kind, dist, item, dead)
    return { cls = cls, kind = kind, DistTo = function() return dist end, isDead = function() return dead end,
        getPrimaryHandItem = function() return held(item) end }
end
instanceof = function(o, cls)
    if cls == "IsoGameCharacter" then return o.cls ~= nil end
    return o.cls == cls
end
CharacterStat = { POISON = "poison", PANIC = "panic" }
local zombie = someone("IsoZombie", nil, 2.5, nil, false)
local victim = { cls = "IsoPlayer", isLocalPlayer = function() return true end,
    getUsername = function() return "Tester" end, getX = function() return 10.5 end,
    getY = function() return 10.5 end, getZ = function() return 0.2 end, isOnFire = function() return false end,
    getAttackedBy = function() return zombie end, isDead = function() return false end }
victim.getBodyDamage = function()
    return { getOverallBodyHealth = function() return 42.5 end, IsInfected = function() return false end,
        getBodyParts = function()
            return list({ part("Head", 100, false, 0), part("Hand_L", 60, true, 1.5), part("Foot_R", 100, false, 2) })
        end }
end
victim.getStats = function() return { get = function(_, stat) return stat == "poison" and 0.25 or 1.5 end } end
local squares = {
    ["12,10"] = list({ zombie, someone("IsoPlayer", "bandits", 4, "Base.Axe", false) }),
    ["10,10"] = list({ victim, someone("IsoZombie", nil, 1, nil, true), { cls = nil } }),
}
getCell = function()
    return { getGridSquare = function(_, x, y, z)
        local objects = z == 0 and squares[x .. "," .. y]
        return objects and { getMovingObjects = function() return objects end } or nil
    end }
end
local written, writtenName = {}, nil
getModStorage = function()
    return { appender = function(_, name)
        writtenName = name
        return { write = function(_, s) written[#written + 1] = s end, close = function() end }
    end }
end
local consoleLines = {}
print = function(s)
    s = tostring(s)
    if s:find("^%[SFDevKit%] death: ") then consoleLines[#consoleLines + 1] = s end
    if s:find("FAIL") then quiet(s) end
end
local realDate = os.date
os.date = function() return "2026-01-02 03:04:05" end
now = 100000
onDamage({ isLocalPlayer = function() return false end }, "FALL", 9)
onDamage(victim, "ZOMBIE", 12.345)
now = 102500
onDeath(victim)
os.date = realDate
local expected = {
    "---- 2026-01-02 03:04:05 Tester",
    "last damage (newest last):",
    "  2.5 s before: ZOMBIE 12.35 (health then 42.5)",
    "health 42.5, infected false",
    "  Hand_L: health 60 bleeding true burn 1.5",
    "  Foot_R: health 100 bleeding false burn 2.0",
    "  POISON 0.25",
    "  PANIC 1.50",
    "on fire: false",
    "attacked by: zombie 2.5 tiles",
    "within 15 tiles:",
    "  zombie 2.5 tiles, holding -",
    "  bandits 4.0 tiles, holding Base.Axe",
}
local wantFile, wantConsole = {}, {}
for i, line in ipairs(expected) do
    wantFile[i] = line .. "\n"
    wantConsole[i] = "[SFDevKit] death: " .. line
end
check(table.concat(consoleLines, "|") == table.concat(wantConsole, "|"),
    "death report console lines: " .. table.concat(consoleLines, "|"))
check(writtenName == "DeathReport.log" and table.concat(written) == table.concat(wantFile),
    "death report appended to DeathReport.log: " .. tostring(writtenName) .. " " .. table.concat(written, "|"))
victim.getAttackedBy = function() return nil end
squares = {}
consoleLines = {}
local lines = SFDevKit.deathReport(victim)
check(lines[10] == "attacked by: -" and lines[11] == "within 15 tiles:" and #lines == 11,
    "death report with no attacker and nobody near: " .. table.concat(lines, "|"))

print = quiet
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
