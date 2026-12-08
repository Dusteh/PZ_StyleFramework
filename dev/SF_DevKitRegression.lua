-- One-call in-game regression of Style Framework (dev only): every in-game suite in order, then a UI smoke pass.
--
--   SFTest.regression()  (also SFRegression.run()) runs SFTest.run, powers, minds, channel, bodies, guard, spawns
--                    and enhancements, one after the other, then opens and closes the Styles page, the ability
--                    picker, the chain editor, the fast travel window (SFTest.fastTravel) and the first registered
--                    shrine's window. Results in ~/Zomboid/mod_storage/StyleFramework/StyleFrameworkRegression.log
--                    (~/Zomboid/Lua/ when mod storage is unavailable or refuses it) and the console, ending with
--                    "REGRESSION: N checks, F failed" then "REGRESSION DONE".
--   Auto-start:      a file regression.autorun in the mod storage (deleted) or a non-empty one in ~/Zomboid/Lua
--                    (emptied) starts it 5 s after OnGameStart; OnGameStart always prints
--                    "[SFTest] autorun marker: found at <path>" or "... not found (checked <paths and why>)".
--   Failures:        each failing check is its own console line "[SFTest] FAIL <name>: <reason>", and the totals
--                    line is followed by "[SFTest] failing checks (F):" and the names.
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
-- SFTest._openTestLog / _writeTestLog do for StyleFrameworkTests.log). Each attempt that fails says why on the
-- console; the one that works says its path; none working says "[SFTest] log write FAILED: <reasons>".
R.STORAGE_DIR = "~/Zomboid/mod_storage/" .. MOD_ID .. "/"
R.LUA_DIR = "~/Zomboid/Lua/"

-- Writes lines, flushes if supported, and closes; nil on success, else the error.
local function writeLines(writer, lines)
    local ok, err = pcall(function()
        for _, line in ipairs(lines) do writer:write(line .. "\n") end
        if writer.flush then writer:flush() end
        writer:close()
    end)
    if not ok then return "write error: " .. tostring(err) end
    return nil
end

-- Confirms mod storage actually persisted REGRESSION DONE when storage:reader() is available.
local function storageHasDone(storage, name)
    if type(storage.reader) ~= "function" then return true end
    local okR, reader = pcall(storage.reader, storage, name)
    if not okR then return false, "reader error: " .. tostring(reader) end
    if not reader then return false, "reader returned nil after writing " .. name end
    local found = false
    local okRead, err = pcall(function()
        while true do
            local line = reader:readLine()
            if not line then break end
            if line:gsub("\r$", "") == "REGRESSION DONE" then found = true break end
        end
    end)
    pcall(reader.close, reader)
    if not okRead then return false, "readLine error: " .. tostring(err) end
    if not found then return false, "wrote " .. name .. " but reader did not find REGRESSION DONE" end
    return true
end

-- The mod storage, or nil and why not.
local function modStorage()
    if not getModStorage then return nil, "getModStorage unavailable" end
    local ok, storage = pcall(getModStorage)
    if not ok then return nil, "getModStorage error: " .. tostring(storage) end
    if not storage then return nil, "getModStorage returned nil" end
    return storage
end

-- nil on success, else why it failed.
local function writeToStorage(lines)
    local storage, why = modStorage()
    if not storage then return why end
    local okW, w = pcall(storage.writer, storage, R.LOG_NAME)
    if not okW then return "writer error: " .. tostring(w) end
    if not w then return "writer returned nil" end
    local err = writeLines(w, lines)
    if err then return err end
    local okE, kept = pcall(storage.exists, storage, R.LOG_NAME)
    if not okE then return "exists error: " .. tostring(kept) end
    if not kept then return "refused " .. R.LOG_NAME .. " (exists() false after writing)" end
    local okDone, whyDone = storageHasDone(storage, R.LOG_NAME)
    if not okDone then return whyDone end
    return nil
end

local function writeToLuaDir(lines)
    if not getFileWriter then return "getFileWriter unavailable" end
    local ok, w = pcall(getFileWriter, R.LOG_NAME, true, false)
    if not ok then return "getFileWriter error: " .. tostring(w) end
    if not w then return "getFileWriter returned nil" end
    return writeLines(w, lines)
end

local function writeLog(lines)
    local why = writeToStorage(lines)
    if not why then
        print("[SFTest] log: " .. R.STORAGE_DIR .. R.LOG_NAME)
        if not writeToLuaDir(lines) then
            print("[SFTest] log: " .. R.LUA_DIR .. R.LOG_NAME)
        end
        return true
    end
    print("[SFTest] log: mod storage failed: " .. why .. "; trying " .. R.LUA_DIR .. R.LOG_NAME)
    local whyLua = writeToLuaDir(lines)
    if not whyLua then
        print("[SFTest] log: " .. R.LUA_DIR .. R.LOG_NAME)
        return true
    end
    print("[SFTest] log write FAILED: mod storage: " .. why .. "; " .. R.LUA_DIR .. ": " .. whyLua)
    return false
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
    if not step or step.done then return end
    local text = tostring(s)
    local n, f = summaryOf(step.name, text)
    if n then
        step.checks, step.failed, step.done = tonumber(n), tonumber(f), true
        return
    end
    local failed = text:match("^%[SFTest%] FAIL%s+(.*)$")
    if failed then step.fails[#step.fails + 1] = failed end
end

local function count(checks, failed)
    state.checks = state.checks + checks
    state.failed = state.failed + failed
end

-- One failing check: its own console line "[SFTest] FAIL <name>: <reason>", and kept for the final list.
local function failed(name, reason)
    local label = name .. ": " .. reason
    state.failures[#state.failures + 1] = label
    print("[SFTest] FAIL " .. label)
end

local function endStep(step, why)
    state.step = nil
    for _, reason in ipairs(step.fails) do failed(step.name, reason) end
    if why then
        count((step.checks or 0) + 1, (step.failed or 0) + 1)
        add("FAIL " .. step.name .. ": " .. why)
        failed(step.name, why)
    else
        count(step.checks, step.failed)
        add((step.failed == 0 and "PASS " or "FAIL ") .. step.name .. ": " .. step.checks .. " checks, "
            .. step.failed .. " failed")
        local unnamed = step.failed - #step.fails
        if unnamed > 0 then failed(step.name, unnamed .. " failed check(s) not named on the console") end
    end
end

local function startSuite(def)
    local step = { name = def.name, timeout = def.timeout, started = getTimestampMs(), fails = {} }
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
        add("FAIL ui " .. def.name .. ": error: " .. tostring(result))
        return failed("ui " .. def.name, "error: " .. tostring(result))
    end
    if result == "skip" then return add("SKIP ui " .. def.name .. ": " .. tostring(detail)) end
    count(1, result and 0 or 1)
    add((result and "PASS ui " or "FAIL ui ") .. def.name .. " (" .. tostring(detail) .. ")")
    if not result then failed("ui " .. def.name, tostring(detail)) end
end

local tick

local function finish()
    Events.OnTick.Remove(tick)
    print = state.print
    local total = string.format("REGRESSION: %d checks, %d failed", state.checks, state.failed)
    local lines, failures = state.lines, state.failures
    lines[#lines + 1] = total
    lines[#lines + 1] = "REGRESSION DONE"
    state = nil
    local ok, err = pcall(writeLog, lines)
    if not ok then print("[SFTest] log write FAILED: " .. tostring(err)) end
    -- On the console: the totals, then the failing check names (console.txt alone tells which failed), then DONE.
    print(total)
    if #failures > 0 then
        print("[SFTest] failing checks (" .. #failures .. "):")
        for _, label in ipairs(failures) do print("[SFTest]   - " .. label) end
    end
    print("REGRESSION DONE")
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
    state = { lines = {}, checks = 0, failed = 0, next = 1, print = print, failures = {} }
    passPrint = print
    print = watchPrint
    add("REGRESSION START")
    Events.OnTick.Add(tick)
    tick()
    return true
end

-- Auto-start ------------------------------------------------------------------------------------------------------

-- The marker is looked for where tools/hitl_regression.sh writes it: mod storage, then ~/Zomboid/Lua (read with
-- getFileReader; Lua can't delete there, so it's consumed by emptying it: an empty file is no marker).
-- Each returns true when found (and consumed), else false and why not.
local function takeStorageMarker()
    local storage, why = modStorage()
    if not storage then return false, why end
    local okE, present = pcall(storage.exists, storage, R.MARKER)
    if not okE then return false, "exists error: " .. tostring(present) end
    if not present then return false, "absent" end
    local okD, err = pcall(storage.delete, storage, R.MARKER)
    if not okD then print("[SFTest] autorun marker: couldn't delete " .. R.STORAGE_DIR .. R.MARKER .. ": "
        .. tostring(err)) end
    return true
end

local function takeLuaDirMarker()
    if not getFileReader then return false, "getFileReader unavailable" end
    local okR, reader = pcall(getFileReader, R.MARKER, false)
    if not okR then return false, "getFileReader error: " .. tostring(reader) end
    if not reader then return false, "absent" end
    local okL, line = pcall(reader.readLine, reader)
    pcall(reader.close, reader)
    if not okL then return false, "readLine error: " .. tostring(line) end
    if not line or line:match("^%s*$") then return false, "empty (already used)" end
    local okW, w = pcall(getFileWriter, R.MARKER, true, false)
    local err
    if okW and w then err = writeLines(w, {}) else err = "getFileWriter failed: " .. tostring(w) end
    if err then print("[SFTest] autorun marker: couldn't consume " .. R.LUA_DIR .. R.MARKER .. ": " .. err) end
    return true
end

-- Always says one line: found at <path>, or not found with every checked path and why.
local function takeMarker()
    local places = { { R.STORAGE_DIR .. R.MARKER, takeStorageMarker }, { R.LUA_DIR .. R.MARKER, takeLuaDirMarker } }
    local checked, foundAt = {}, {}
    for _, place in ipairs(places) do -- every place, so no leftover marker starts the next game too
        local okT, found, why = pcall(place[2])
        if okT and found then
            foundAt[#foundAt + 1] = place[1]
        else
            checked[#checked + 1] = place[1] .. ": " .. tostring(okT and why or ("error: " .. tostring(found)))
        end
    end
    if #foundAt > 0 then
        print("[SFTest] autorun marker: found at " .. table.concat(foundAt, " and "))
        return true
    end
    print("[SFTest] autorun marker: not found (checked " .. table.concat(checked, "; ") .. ")")
    return false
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
