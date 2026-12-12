-- Characterization tests of SF_AbilityInput.lua's OnTick hotkey poll (isKeyDown per slot: fresh press casts, hold
-- repeats, release stops a hold channel; every early return; the calls made, in order, and that it returns
-- nothing). The shrine window's are in tests/test_shrine_window.lua.
-- Each file is run fresh with loadfile; the globals, SF fields and events it touches are put back afterwards.

local check, SF, here

-- The values and their count, so a trailing nil shows up.
local function pack(...)
    return { n = select("#", ...), ... }
end

-- Saves the named fields of t, returning a function that puts them back.
local function saver(t, names)
    local was = {}
    for _, k in ipairs(names) do was[k] = rawget(t, k) end
    return function()
        for _, k in ipairs(names) do rawset(t, k, was[k]) end
    end
end

-- Runs a client file fresh, then drops the event handlers it added (returning them by event name).
local function runClient(file, events)
    local before = {}
    for _, name in ipairs(events) do before[name] = #Events[name].fns end
    local chunk = assert(loadfile(here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/"
        .. file))
    chunk()
    local added = {}
    for _, name in ipairs(events) do
        local fns = Events[name].fns
        added[name] = {}
        for i = before[name] + 1, #fns do added[name][#added[name] + 1] = fns[i] end
        for i = #fns, before[name] + 1, -1 do table.remove(fns, i) end
    end
    return added
end

-- SF_AbilityInput.lua: the OnTick poll ---------------------------------------------------------------------------

local INPUT_GLOBALS = { "isGamePaused", "isKeyDown", "getSpecificPlayer", "ISChat", "Keyboard", "IsoUtils",
    "getRenderer", "HaloTextHelper", "getCore", "getCameraOffX", "getCameraOffY" }
local INPUT_SF = { "abilitySlotKeyName", "reportAbility", "useAbilityWithFeedback", "isAbilityHeld",
    "getAbilitySlot", "isHoldChannel", "isChanneling", "stopChannel", "useAbilitySlot", "isChannelAbility",
    "abilityCooldownLeft", "abilityCooldown", "attacksHeld", "cooldownBarBox" }
local INPUT_EVENTS = { "OnKeyPressed", "OnTick", "OnPreUIDraw", "EveryOneMinute", "OnCreatePlayer" }

local function option(key)
    return { getValue = function() return key end }
end

-- The world the poll sees: w.keys (key -> down), w.slots (slot -> ability), w.channel (id -> true),
-- w.holdChannel (id -> true), w.chanAbility (id -> true), w.cool (id -> seconds), w.use (slot -> ok, why, arg).
local function inputWorld()
    local w = { log = {}, keys = {}, slots = {}, channel = {}, holdChannel = {}, chanAbility = {}, cool = {},
        use = {}, paused = false }
    local function log(s) w.log[#w.log + 1] = s end
    w.p = { isDead = function() return w.dead == true end }
    isGamePaused = function() return w.paused end
    isKeyDown = function(key) return w.keys[key] == true end
    getSpecificPlayer = function() log("player"); return w.player end
    Keyboard = { KEY_NONE = 0 }
    ISChat = nil
    SF.getAbilitySlot = function(_, slot) log("slot" .. slot); return w.slots[slot] end
    SF.isHoldChannel = function(id) log("isHold:" .. id); return w.holdChannel[id] == true end
    SF.isChanneling = function(_, id) log("chan:" .. id); return w.channel[id] == true end
    SF.stopChannel = function(c, id, why) log("stop:" .. id .. ":" .. why .. ":" .. tostring(c == w.p)) end
    SF.isChannelAbility = function(id) log("isChanAb:" .. id); return w.chanAbility[id] == true end
    SF.abilityCooldownLeft = function(_, id) log("cool:" .. id); return w.cool[id] or 0 end
    SF.useAbilitySlot = function(c, slot)
        log("use" .. slot .. ":" .. tostring(c == w.p))
        local r = w.use[slot] or { true }
        return r[1], r[2], r[3]
    end
    SF.reportAbility = function(c, ok, why, arg)
        log("report:" .. tostring(c == w.p) .. ":" .. tostring(ok) .. ":" .. tostring(why) .. ":" .. tostring(arg))
    end
    w.player = w.p
    return w
end

local function tick(w, fn)
    w.log = {}
    local r = pack(fn())
    check(r.n == 0, "input tick: returns nothing (got " .. r.n .. ")")
    return table.concat(w.log, ",")
end

-- Whether slot's ability counts as held (slotDown and slotHold/channel), as SF.isAbilityHeld sees it.
local function held(w, id)
    local log = w.log
    local r = SF.isAbilityHeld(w.p, id)
    w.log = log
    return r
end

local function inputEarlyReturns(w, fn)
    w.paused = true
    check(tick(w, fn) == "", "input tick: paused does nothing")
    w.paused = false
    local kd = isKeyDown
    isKeyDown = nil
    check(tick(w, fn) == "", "input tick: no isKeyDown does nothing")
    isKeyDown = kd
    -- Press slot 1, then each of: no player, dead, chat focused clears it.
    local resets = {
        { function() w.player = nil end, function() w.player = w.p end, "no player" },
        { function() w.dead = true end, function() w.dead = false end, "dead" },
        { function() ISChat = { instance = { textEntry = { isFocused = function() return true end } } } end,
            function() ISChat = nil end, "chat focused" },
    }
    for _, r in ipairs(resets) do
        w.keys[51] = true
        tick(w, fn)
        check(held(w, "ia_a"), "input tick: setup press holds (" .. r[3] .. ")")
        r[1]()
        local got = tick(w, fn)
        check(got == "player", "input tick: " .. r[3] .. " stops after the player check (" .. got .. ")")
        r[2]()
        w.keys[51] = nil
        check(not held(w, "ia_a") and tick(w, fn) == "player", "input tick: " .. r[3] .. " clears held slots")
    end
    -- Chat open but not focused (or isFocused not a function, or a non-true answer) doesn't stop the poll.
    for _, entry in ipairs({ { isFocused = 1 }, { isFocused = function() return 1 end }, {} }) do
        ISChat = { instance = { textEntry = entry } }
        check(tick(w, fn) == "player", "input tick: an unfocused chat entry lets the poll run")
    end
    ISChat = { instance = {} }
    check(tick(w, fn) == "player", "input tick: no chat entry lets the poll run")
    ISChat = nil
end

local function inputPress(w, fn, pre)
    -- Fresh press: cast, report, arm the hold (repeatable ability, ok).
    w.keys[51] = true
    local got = tick(w, fn)
    check(got == "player,use1:true,report:true:true:nil:nil,slot1,isChanAb:ia_a",
        "input tick: fresh press casts, reports, checks the ability (" .. got .. ")")
    check(held(w, "ia_a") and held(w) and not held(w, "ia_b"), "input tick: a fresh ok press arms the hold")
    -- Held, cooling down: checks cooldown only.
    w.cool.ia_a = 2
    got = tick(w, fn)
    check(got == "player,slot1,isChanAb:ia_a,cool:ia_a", "input tick: held while cooling waits (" .. got .. ")")
    -- Held, ready: casts again silently.
    w.cool.ia_a = 0
    got = tick(w, fn)
    check(got == "player,slot1,isChanAb:ia_a,cool:ia_a,use1:true", "input tick: held and ready recasts (" .. got
        .. ")")
    check(pre() == 1, "input tick: a recast marks the slot last used")
    -- Held, recast refused by recharging: keeps the hold, no report.
    w.use[1] = { false, "UI_SF_Ability_Recharging" }
    got = tick(w, fn)
    check(got == "player,slot1,isChanAb:ia_a,cool:ia_a,use1:true" and held(w, "ia_a"),
        "input tick: a recharging recast keeps the hold (" .. got .. ")")
    -- Held, recast refused otherwise: reports and drops the hold.
    w.use[1] = { false, "UI_No", 5 }
    got = tick(w, fn)
    check(got == "player,slot1,isChanAb:ia_a,cool:ia_a,use1:true,report:true:false:UI_No:5"
        and not held(w, "ia_a"), "input tick: a refused recast reports and drops the hold (" .. got .. ")")
    -- Still down, hold dropped: nothing more.
    got = tick(w, fn)
    check(got == "player", "input tick: held without the hold does nothing (" .. got .. ")")
    -- Release (not a hold channel: checks isHoldChannel only).
    w.keys[51] = nil
    got = tick(w, fn)
    check(got == "player,slot1,isHold:ia_a", "input tick: release checks for a hold channel (" .. got .. ")")
    got = tick(w, fn)
    check(got == "player", "input tick: up and not down before does nothing (" .. got .. ")")
    w.use[1] = nil
end

local function inputHoldArming(w, fn)
    local cases = {
        { { false, "UI_SF_Ability_Recharging" }, nil, true, "recharging arms the hold" },
        { { false, "UI_X", "a" }, nil, false, "a refusal doesn't arm the hold" },
        { { true }, { holdRepeat = false }, false, "holdRepeat = false doesn't arm the hold" },
        { { true }, { chan = true }, false, "a channel ability doesn't arm the hold" },
    }
    for _, c in ipairs(cases) do
        w.use[1] = c[1]
        w.slots[1].holdRepeat = c[2] and c[2].holdRepeat
        w.chanAbility.ia_a = c[2] and c[2].chan or nil
        w.keys[51] = true
        local got = tick(w, fn)
        check(got:find("^player,use1:true,report:true:") ~= nil, "input tick: " .. c[4] .. " (" .. got .. ")")
        check(held(w, "ia_a") == c[3], "input tick: " .. c[4] .. " (held)")
        w.keys[51] = nil
        tick(w, fn)
    end
    w.use[1], w.slots[1].holdRepeat, w.chanAbility.ia_a = nil, nil, nil
    -- No ability in the slot: cast still tried, no hold.
    local ab = w.slots[1]
    w.slots[1] = nil
    w.keys[51] = true
    local got = tick(w, fn)
    check(got == "player,use1:true,report:true:true:nil:nil,slot1" and not held(w),
        "input tick: an empty slot casts without a hold (" .. got .. ")")
    w.keys[51] = nil
    check(tick(w, fn) == "player,slot1", "input tick: releasing an empty slot")
    w.slots[1] = ab
    -- Armed hold whose ability stops repeating: hold dropped without a cooldown check.
    w.keys[51] = true
    tick(w, fn)
    w.slots[1].holdRepeat = false
    got = tick(w, fn)
    check(got == "player,slot1" and not held(w, "ia_a"), "input tick: held, no longer repeatable, drops (" .. got
        .. ")")
    w.slots[1].holdRepeat = nil
    w.keys[51] = nil
    tick(w, fn)
end

local function inputRelease(w, fn)
    -- A hold channel, channeling, released: stopChannel(..., "released").
    w.chanAbility.ia_b, w.holdChannel.ia_b = true, true
    w.keys[52] = true
    tick(w, fn)
    w.channel.ia_b = true
    check(held(w, "ia_b") and not held(w, "ia_a"), "input tick: a channeling held slot counts as held")
    w.keys[52] = nil
    local got = tick(w, fn)
    check(got == "player,slot2,isHold:ia_b,chan:ia_b,stop:ia_b:released:true",
        "input tick: releasing a hold channel stops it (" .. got .. ")")
    -- Hold channel not channeling: no stop.
    w.channel.ia_b = nil
    w.keys[52] = true
    tick(w, fn)
    w.keys[52] = nil
    got = tick(w, fn)
    check(got == "player,slot2,isHold:ia_b,chan:ia_b", "input tick: no channel, no stop (" .. got .. ")")
    -- No isHoldChannel: release only clears.
    local ihc = SF.isHoldChannel
    SF.isHoldChannel = nil
    w.keys[52] = true
    tick(w, fn)
    w.keys[52] = nil
    got = tick(w, fn)
    check(got == "player,slot2", "input tick: no SF.isHoldChannel, release just clears (" .. got .. ")")
    SF.isHoldChannel = ihc
    w.chanAbility.ia_b, w.holdChannel.ia_b = nil, nil
end

local function inputKeys(w, fn, SFO)
    -- Unbound (KEY_NONE / nil value) slots never read isKeyDown; slot 3 key 53.
    local seen = {}
    local kd = isKeyDown
    isKeyDown = function(key) seen[#seen + 1] = key; return kd(key) end
    SFO.abilityKeys = { option(0), option(nil), option(53) }
    tick(w, fn)
    check(table.concat(seen, ",") == "53", "input tick: only bound keys are read (" .. table.concat(seen, ",") .. ")")
    w.keys[53] = true
    local got = tick(w, fn)
    check(got == "player,use3:true,report:true:true:nil:nil,slot3,isChanAb:ia_c",
        "input tick: slot 3's key casts slot 3 (" .. got .. ")")
    w.keys[53] = nil
    tick(w, fn)
    SFO.abilityKeys = nil
    seen = {}
    check(tick(w, fn) == "player" and #seen == 0, "input tick: no abilityKeys reads nothing")
    isKeyDown = kd
end

-- The overhead bar, drawn at several zooms: wholly under the line the game's overhead text stands on (128 pixels above
-- the feet, less the player's own offset), above the head (115), and centred on the player.
local function inputBarClearOfText(w, draw)
    w.player = { isDead = function() return false end, getX = function() return 10 end, getY = function() return 20 end,
        getZ = function() return 1 end, getOffsetX = function() return 3 end, getOffsetY = function() return 5 end }
    w.slots, w.cool = { { id = "ia_bar" } }, { ia_bar = 5 }
    SF.abilityCooldown = function() return 10 end
    SF.attacksHeld = function() return false end
    IsoUtils = { XToScreen = function(x, y) return (x - y) * 64 end,
        YToScreen = function(x, y, z) return (x + y) * 32 - z * 192 end }
    getCameraOffX, getCameraOffY = function() return -900 end, function() return 100 end
    for _, zoom in ipairs({ 0.5, 1, 1.75, 2.5 }) do
        getCore = function() return { getZoom = function() return zoom end } end
        local drawn = {}
        getRenderer = function()
            return { render = function(_, _, x, y, width, height) drawn[#drawn + 1] = { x, y, width, height } end }
        end
        draw()
        local feetX, feetY = (-640 + 900 - 3) / zoom, (960 - 192 - 100 - 5) / zoom
        local back = drawn[1] or { 0, 0, 0, 0 }
        local at = "cooldown bar at zoom " .. zoom .. ": "
        check(#drawn == 2, at .. "its back and its fill are drawn")
        check(back[2] >= feetY - 128 / zoom, at .. "under the overhead text")
        check(back[2] + back[4] <= feetY - 115 / zoom + 1, at .. "above the head")
        check(math.abs(back[1] + back[3] / 2 - feetX) < 0.01, at .. "centred on the player")
        check(math.abs(drawn[2][3] - 28 / zoom) < 0.01, at .. "half full at half the cooldown")
    end
end

local function testAbilityInput()
    local restoreG = saver(_G, INPUT_GLOBALS)
    local restoreSF = saver(SF, INPUT_SF)
    local restoreA = saver(SF._Abilities, { "announce" })
    local SFO = { abilityKeys = { option(51), option(52), option(53) } }
    local loaded = package.loaded["StyleFramework/SF_Options"]
    package.loaded["StyleFramework/SF_Options"] = SFO
    local ok, err = pcall(function()
        local added = runClient("StyleFramework/SF_AbilityInput.lua", INPUT_EVENTS)
        local w = inputWorld()
        local fn = added.OnTick[1]
        -- The overhead bar's first getAbilitySlot asks for the last used slot (or slot 1 when none).
        local pre = function()
            local log = w.log; w.log = {}
            IsoUtils, getRenderer = {}, function() end
            added.OnPreUIDraw[1]()
            IsoUtils, getRenderer = nil, nil
            local first = tonumber((w.log[2] or ""):match("^slot(%d+)$"))
            w.log = log
            return first
        end
        check(#added.OnTick == 1 and pre() == 1, "input tick: one OnTick handler, nothing used yet")
        w.slots = { { id = "ia_a" }, { id = "ia_b" }, { id = "ia_c" } }
        inputEarlyReturns(w, fn)
        inputPress(w, fn, pre)
        inputHoldArming(w, fn)
        inputRelease(w, fn)
        check(pre() == 2, "input tick: a fresh press marks the slot last used")
        inputKeys(w, fn, SFO)
        check(pre() == 3, "input tick: slot 3's press marks it last used")
        inputBarClearOfText(w, added.OnPreUIDraw[1])
    end)
    package.loaded["StyleFramework/SF_Options"] = loaded
    restoreA(); restoreSF(); restoreG()
    check(ok, "input tick: runs without error: " .. tostring(err))
end

return function(T)
    check, SF, here = T.check, T.SF, T.here
    require "StyleFramework/SF_Abilities"
    testAbilityInput()
end
