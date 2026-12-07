-- Style Framework's NPC probe: the test runner and console commands (dev kit only, never published). Single player.
-- NPCProbe.run(filter) / list() / spawn(kind) / cleanup(): see SF_NpcProbeTest.lua, which requires this file and
-- fills NPCProbe.runner: its tests (runner.tests) and the kit the commands use (runner.kit: context, spawnEoH,
-- spawnALife, eohKinds, hasEoH, removeBody). The commands read them when called, so load order doesn't matter.
require "StyleFramework/SF_NpcProbe"
local P = NPCProbe

local TEST_TIMEOUT_MS = 120000
-- What a test yields to the runner to end early: failed (t.need) or skipped (t.skip).
local R = { ABORT = {}, SKIP = {}, tests = {}, kit = {}, spawned = {} }
P.runner = R
local ABORT, SKIP = R.ABORT, R.SKIP

function R.say(text)
    print("[NPCProbe] " .. text)
    local p = getPlayer()
    if p and HaloTextHelper and HaloTextHelper.addGoodText then HaloTextHelper.addGoodText(p, text) end
end
local say = R.say

local run = nil

local function writeLog(lines)
    local writer = nil
    if getModStorage then
        local okS, storage = pcall(getModStorage)
        if okS and storage then
            local okW, w = pcall(storage.writer, storage, "NPCProbeResults.log")
            if okW and w then writer = w end
        end
    end
    if not writer then
        local ok, w = pcall(getFileWriter, "NPCProbeResults.log", true, false)
        if ok then writer = w end
    end
    if writer then
        for _, line in ipairs(lines) do writer:write(line .. "\n") end
        writer:close()
    end
end

local function finish(entry, status)
    local t = entry.t
    for _, fn in ipairs(t.undo) do pcall(fn) end
    if status == "pass" and #t.failures > 0 then status = "fail" end
    local line = string.format("result test=%s status=%s%s%s", entry.test.name, status,
        #t.failures > 0 and (" failures=\"" .. table.concat(t.failures, "; ") .. "\"") or "",
        (#t.notes > 0 and (" notes=\"" .. table.concat(t.notes, "; ") .. "\"") or "") ..
        (t.skipped and (" reason=\"" .. t.skipped .. "\"") or ""))
    print("[NPCProbe] " .. line)
    run.lines[#run.lines + 1] = line
    run.counts[status] = (run.counts[status] or 0) + 1
end

local function start(entry)
    entry.t = R.kit.context(entry.test)
    entry.co = coroutine.create(function() entry.test.fn(entry.t) end)
    entry.deadline = getTimestampMs() + TEST_TIMEOUT_MS
    entry.waiting = nil
    print("[NPCProbe] test " .. entry.test.name)
end

-- Ends the run: its summary, to the log and the console.
local function endRun()
    local summary = string.format("NPCProbe: %d passed, %d failed, %d skipped", run.counts.pass or 0,
        run.counts.fail or 0, run.counts.skip or 0)
    run.lines[#run.lines + 1] = summary
    writeLog(run.lines)
    say(summary)
    run = nil
end

-- Steps a started test: its status once it ends ("pass", "fail", "skip"), else nil (it waits on).
local function step(entry)
    if getTimestampMs() > entry.deadline then
        entry.t.ok(false, "timed out")
        return "fail"
    end
    if entry.waiting and not entry.waiting() then return nil end
    local ok, yielded = coroutine.resume(entry.co)
    if not ok then
        entry.t.ok(false, "error: " .. tostring(yielded))
        return "fail"
    end
    if coroutine.status(entry.co) == "dead" then return "pass" end
    if yielded == ABORT then return "fail" end
    if yielded == SKIP then return "skip" end
    entry.waiting = type(yielded) == "function" and yielded or nil
    return nil
end

Events.OnTick.Add(function()
    if not run then return end
    local entry = run.queue[run.index]
    if not entry then return endRun() end
    if not entry.co then start(entry) end
    local status = step(entry)
    if status then
        finish(entry, status)
        run.index = run.index + 1
    end
end)

-- Whether a run with this filter takes the test: by name when filtered, else all but the by-name-only ones.
local function chosen(tst, filter)
    if filter then return tst.name:lower():find(filter:lower(), 1, true) ~= nil end
    return not tst.byNameOnly
end

function P.run(filter)
    if isClient() or isServer() then
        return say("NPCProbe tests run in single player only")
    end
    if run then
        return say("NPCProbe tests are already running")
    end
    run = { queue = {}, index = 1, counts = {}, lines = { "NPCProbe run " .. tostring(filter or "all") } }
    for _, tst in ipairs(R.tests) do
        if chosen(tst, filter) then
            if tst.available() then
                run.queue[#run.queue + 1] = { test = tst }
            else
                local line = "result test=" .. tst.name .. " status=skip reason=\"its NPC mod isn't loaded\""
                print("[NPCProbe] " .. line)
                run.lines[#run.lines + 1] = line
                run.counts.skip = (run.counts.skip or 0) + 1
            end
        end
    end
    say("NPCProbe: running " .. #run.queue .. " tests")
end

function P.list()
    for _, tst in ipairs(R.tests) do
        print("[NPCProbe] test " .. tst.name .. (tst.byNameOnly and " (by name only)" or ""))
    end
end

function P.spawn(kind)
    local kit = R.kit
    if kind == "alife" then
        local r, why = kit.spawnALife()
        return say(r and "A-Life NPC on its way" or why)
    end
    if not kit.eohKinds[kind] then
        return say("NPCProbe.spawn: eoh_melee, eoh_ranged or alife")
    end
    if not kit.hasEoH() then return say("Echoes of Humanity isn't loaded") end
    local find, why = kit.spawnEoH(kind)
    if not find then return say(why) end
    local untilMs = getTimestampMs() + 15000
    local function watch()
        if find() or getTimestampMs() > untilMs then Events.OnTick.Remove(watch) end
    end
    Events.OnTick.Add(watch)
    say(kind .. " on its way")
end

function P.cleanup()
    for _, b in ipairs(R.spawned) do pcall(R.kit.removeBody, b) end
    R.spawned = {}
    say("NPCProbe: removed the kit's NPCs")
end
