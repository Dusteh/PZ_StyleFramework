-- One-call in-game regression of Style Framework (dev only): every in-game suite in order, then a UI smoke pass.
--
--   SFTest.regression()  (also SFRegression.run()) runs SFTest.run, powers, minds, channel, bodies, guard, spawns
--                    and enhancements, one after the other, then opens and closes the Styles page, the ability
--                    picker, the chain editor, the fast travel window (SFTest.fastTravel) and the first registered
--                    shrine's window. Results in ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkRegression.log
--                    (~/Zomboid/Lua/ when mod storage is unavailable or refuses it) and the console, ending with
--                    "REGRESSION: N checks, F failed" then "REGRESSION DONE".
--   Auto-start:      a file regression.autorun in the mod storage starts it 5 s after OnGameStart (and is deleted).
--
-- How a suite is waited for and counted: every suite prints "[SFTest] ... N checks, F failed" when it's done
-- (SFTest.run "[SFTest] N checks, F failed", the others "[SFTest] Style Framework <name>: N checks, F failed"), at
-- once or from its own OnTick. While a suite runs, print is wrapped (and passed through) to catch that line: its N
-- and F are added to the totals. A suite that errors, or prints no summary within its timeout (its documented
-- duration plus margin), is one failed check, and the run goes on. Each UI step is one check, or a SKIP line (no
-- check) when its entry point isn't there.
--
-- This file loads before SF_DevKitRuns.lua and SF_DevKitTest.lua (by name), and SF_DevKitTest.lua makes SFTest anew:
-- nothing of SFTest or SFDevKit is kept at load time; SFTest.regression is put in at OnGameStart, and each suite and
-- entry point is looked up when the run gets to it.
local R = {}
SFRegression = R

local MOD_ID = "StyleFramework"
R.LOG_NAME = "StyleFrameworkRegression.log"
R.MARKER = "regression.autorun"
R.AUTORUN_DELAY_MS = 5000

-- The suites in order, with how long each may take to print its summary.
R.SUITES = {
    { name = "run", timeout = 10000 },
    { name = "powers", timeout = 10000 },
    { name = "minds", timeout = 10000 },
    { name = "channel", timeout = 10000 },
    { name = "bodies", timeout = 10000 },
    { name = "guard", timeout = 10000 },
    { name = "spawns", timeout = 20000 },
    { name = "enhancements", timeout = 10000 },
}

-- UI smoke steps ----------------------------------------------------------------------------------------------------
-- Each returns ok, detail; or "skip", reason when its entry point isn't there.

local function infoPanel()
    local p = getSpecificPlayer(0)
    return p and getPlayerInfoPanel(p:getPlayerNum()) or nil
end

local function closePanel(w)
    if not w then return end
    if w.close then w:close() else w:setVisible(false) end
end

local function stylesPage()
    if not (SFDevKit and SFDevKit.styles) then return "skip", "no SFDevKit.styles" end
    SFDevKit.styles()
    local w = infoPanel()
    local page = w and w.sfStylePage
    local ok = page ~= nil and page.view == "main"
    closePanel(w)
    return ok, "view " .. tostring(page and page.view)
end

local function abilityPicker()
    if not (SFDevKit and SFDevKit.abilities) then return "skip", "no SFDevKit.abilities" end
    SFDevKit.abilities()
    local w = infoPanel()
    local page = w and w.sfStylePage
    local ok = page ~= nil and page.view == "abilities"
    if page then page:setView("main") end
    closePanel(w)
    return ok, "view " .. tostring(page and page.view)
end

local function chainEditor()
    local Editor = require "StyleFramework/SF_ChainEditor"
    if not (Editor and Editor.open) then return "skip", "no SFChainEditor.open" end
    local editor = Editor.open(0, { mode = "chain" })
    local opened = editor ~= nil and Editor.instance == editor
    if editor then editor:finish() end
    return opened and Editor.instance == nil, "opened " .. tostring(opened)
end

local function fastTravelWindow()
    if not (SFTest and SFTest.fastTravel) then return "skip", "no SFTest.fastTravel" end
    return SFTest.fastTravel() == true, "SFTest.fastTravel"
end

local function shrineWindow()
    local SF = require "StyleFramework/SF_ShrineUI"
    if not (SF and SF.openShrineUI and SF.getShrines) then return "skip", "no SF.openShrineUI" end
    local def = SF.getShrines()[1]
    if not def then return "skip", "no shrine registered" end
    local win = SF.openShrineUI(getSpecificPlayer(0), nil, def)
    if win then win:close() end
    return win ~= nil, "shrine " .. tostring(def.name)
end

R.UI = {
    { name = "styles page", fn = stylesPage },
    { name = "ability picker", fn = abilityPicker },
    { name = "chain editor", fn = chainEditor },
    { name = "fast travel window", fn = fastTravelWindow },
    { name = "shrine window", fn = shrineWindow },
}

-- The log ---------------------------------------------------------------------------------------------------------

-- The log writer and where it goes; mod storage first, confirmed with exists(), else getFileWriter (as
-- SFTest._openTestLog / _writeTestLog do for StyleFrameworkTests.log).
local function writeLines(writer, lines)
    for _, line in ipairs(lines) do writer:write(line .. "\n") end
    writer:close()
end

local function writeToStorage(lines)
    if not getModStorage then return false end
    local okS, storage = pcall(getModStorage)
    if not (okS and storage) then return false end
    local okW, w = pcall(storage.writer, storage, R.LOG_NAME)
    if not (okW and w) then return false end
    writeLines(w, lines)
    local okE, kept = pcall(storage.exists, storage, R.LOG_NAME)
    if okE and kept then return true end
    print("[SFTest] mod storage refused " .. R.LOG_NAME)
    return false
end

local function writeLog(lines)
    if writeToStorage(lines) then
        print("[SFTest] log: ~/Zomboid/mod_storage/" .. MOD_ID .. "/" .. R.LOG_NAME)
        return
    end
    local ok, w = pcall(getFileWriter, R.LOG_NAME, true, false)
    if ok and w then
        writeLines(w, lines)
        print("[SFTest] log: ~/Zomboid/Lua/" .. R.LOG_NAME)
    else
        print("[SFTest] no log written (" .. R.LOG_NAME .. ")")
    end
end

-- The run ---------------------------------------------------------------------------------------------------------

local state = nil
local passPrint = print

local function add(line)
    state.lines[#state.lines + 1] = line
    print(line)
end

-- print, wrapped while a suite runs: passes everything through and catches the suite's summary line.
-- Only the running suite's own line counts (a suite that timed out may still print its summary later).
local function summaryOf(name, text)
    local prefix = name == "run" and "[SFTest] " or ("[SFTest] Style Framework " .. name .. ": ")
    if text:sub(1, #prefix) ~= prefix then return nil end
    return text:sub(#prefix + 1):match("^(%d+) checks, (%d+) failed$")
end

local function watchPrint(s)
    passPrint(s)
    local step = state and state.step
    if not step then return end
    local n, f = summaryOf(step.name, tostring(s))
    if n then
        step.checks, step.failed, step.done = tonumber(n), tonumber(f), true
    end
end

local function count(checks, failed)
    state.checks = state.checks + checks
    state.failed = state.failed + failed
end

local function endStep(step, why)
    state.step = nil
    if why then
        count((step.checks or 0) + 1, (step.failed or 0) + 1)
        add("FAIL " .. step.name .. ": " .. why)
    else
        count(step.checks, step.failed)
        add((step.failed == 0 and "PASS " or "FAIL ") .. step.name .. ": " .. step.checks .. " checks, "
            .. step.failed .. " failed")
    end
end

local function startSuite(def)
    local step = { name = def.name, timeout = def.timeout, started = getTimestampMs() }
    state.step = step
    local suite = SFTest and SFTest[def.name]
    if type(suite) ~= "function" then return endStep(step, "SFTest." .. def.name .. " isn't there") end
    local ok, err = pcall(suite)
    if not ok then return endStep(step, "error: " .. tostring(err)) end
    if step.done then endStep(step) end
end

local function runUi(def)
    local ok, result, detail = pcall(def.fn)
    if not ok then
        count(1, 1)
        return add("FAIL ui " .. def.name .. ": error: " .. tostring(result))
    end
    if result == "skip" then return add("SKIP ui " .. def.name .. ": " .. tostring(detail)) end
    count(1, result and 0 or 1)
    add((result and "PASS ui " or "FAIL ui ") .. def.name .. " (" .. tostring(detail) .. ")")
end

local tick

local function finish()
    Events.OnTick.Remove(tick)
    print = state.print
    local final = { string.format("REGRESSION: %d checks, %d failed", state.checks, state.failed),
        "REGRESSION DONE" }
    local lines = state.lines
    for _, line in ipairs(final) do lines[#lines + 1] = line end
    state = nil
    pcall(writeLog, lines)
    for _, line in ipairs(final) do print(line) end
end

-- Starts suites until one is still running (or none are left); then the UI pass and the end.
local function advance()
    while not state.step and state.next <= #R.SUITES do
        local def = R.SUITES[state.next]
        state.next = state.next + 1
        startSuite(def)
    end
    if state.step then return end
    print = state.print
    for _, def in ipairs(R.UI) do runUi(def) end
    finish()
end

tick = function()
    if not state then return Events.OnTick.Remove(tick) end
    local step = state.step
    if step and step.done then
        endStep(step)
    elseif step and getTimestampMs() - step.started >= step.timeout then
        endStep(step, "timeout after " .. step.timeout .. " ms (no summary line)")
    end
    local ok, err = pcall(advance)
    if not ok and state then
        count(1, 1)
        add("FAIL regression: error: " .. tostring(err))
        finish()
    end
end

-- Starts the regression; false if one is already running.
function R.run()
    if state then
        print("[SFTest] regression already running")
        return false
    end
    state = { lines = {}, checks = 0, failed = 0, next = 1, print = print }
    passPrint = print
    print = watchPrint
    add("REGRESSION START")
    Events.OnTick.Add(tick)
    tick()
    return true
end

-- Auto-start ------------------------------------------------------------------------------------------------------

local function takeMarker()
    if not getModStorage then return false end
    local okS, storage = pcall(getModStorage)
    if not (okS and storage) then return false end
    local okE, present = pcall(storage.exists, storage, R.MARKER)
    if not (okE and present) then return false end
    pcall(storage.delete, storage, R.MARKER)
    return true
end

local function onGameStart()
    if SFTest then SFTest.regression = R.run end
    if not takeMarker() then return end
    local at = getTimestampMs() + R.AUTORUN_DELAY_MS
    local function wait()
        if getTimestampMs() < at then return end
        Events.OnTick.Remove(wait)
        print("[SFTest] regression.autorun found: starting the regression")
        R.run()
    end
    Events.OnTick.Add(wait)
end

Events.OnGameStart.Add(onGameStart)
