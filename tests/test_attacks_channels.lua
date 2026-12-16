-- Characterization tests for SF_Attacks.lua's settle (light/heavy/shove/floor swings, combo step advance, heavy
-- costs, onSwing then the progression award, the per-click gate, the trace line) and SF_Channels.lua's
-- Channels.clientTick (upkeep, gone/time/walked/moved/spent/ended, the stop effect and its log line). They extend
-- test_02_attacks.lua (heavy chains) and test_05_tags_layers.lua (channels) with the paths those don't pin.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, Item, SF, ...).

-- Runs body(), then restore(), rethrowing any error once the globals are back.
local function guarded(body, restore)
    local ok, err = pcall(body)
    restore()
    if not ok then error(err, 0) end
end

-- What the framework prints while this file runs (print is replaced in the returned runner, and put back).
local captured = { lines = {} }
local function clearPrinted()
    captured.lines = {}
    return captured.lines
end

-- Attacks ----------------------------------------------------------------------------------------------------------

local function newFighter(T, num, weapon)
    local p = T.Player(num)
    T.SF.initVariables(p)
    p:hold(weapon, weapon)
    p.aiming = true
    T.SF.update(p)
    T.SF.attackTick(p)
    return p
end

-- One click: press, OnWeaponSwing, the next tick settles it, it strikes a body (not on the floor), then it finishes.
local function click(T, p, weapon, opts)
    opts = opts or {}
    T.SF.attackInput(p, true, false)
    T.SF.attackSwing(p, weapon)
    p.shove = opts.shove == true
    p.vars.AimFloorAnim = opts.floor == true
    T.advanceClock(100)
    T.SF.attackTick(p)
    if not opts.floor then T.SF.attackHit(p, {}, weapon) end
    T.advanceClock(100)
    T.SF.attackFinished(p, weapon)
    p.shove = false
    p.vars.AimFloorAnim = nil
    if opts.release ~= false then T.SF.attackInput(p, false, false) end
end

local function lightSwings(T, events)
    local check, SF = T.check, T.SF
    local blade = T.Item("Base.AcLightBlade", { weapon = true, twoHand = true })
    local p = newFighter(T, 91, blade)
    check(p.vars.SFMove == "a1", "settle: the light chain's first step is ready")
    click(T, p, blade)
    check(p.vars.SFMove == "a2", "settle: a light swing advances the chain a step")
    check(#events == 2 and events[1].what == "onSwing" and events[2].what == "award",
        "settle: onSwing runs, then the hit's progression award")
    local e = events[1]
    check(e.character == p and e.slot == "both" and e.move == "a1" and e.weapon == blade,
        "settle: onSwing gets (character, slot, move, weapon)")
    check(events[2].weapon == blade, "hit: the award gets the swing's weapon")
    click(T, p, blade, { shove = true })
    check(p.vars.SFMove == "a2" and #events == 2, "settle: a shove isn't counted: no step, no onSwing, no award")
    click(T, p, blade, { floor = true })
    check(p.vars.SFMove == "a2" and #events == 2, "settle: a floor attack isn't counted either")
    local endurance, fatigue = p.stats.ENDURANCE, p.stats.FATIGUE
    click(T, p, blade)
    click(T, p, blade)
    check(p.vars.SFMove == "a1" and #events == 6, "settle: the chain wraps from its last step to the first")
    check(p.stats.ENDURANCE == endurance and p.stats.FATIGUE == fatigue, "settle: light swings cost nothing")
    -- Heavy mode on, but the attacking style has no heavy: counted as a light swing, free.
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "a1", "settle: heavy on with no heavy style keeps the chain")
    click(T, p, blade, { release = false })
    check(p.vars.SFMove == "a2" and not p.banned and p.stats.ENDURANCE == endurance,
        "settle: a heavy-mode swing without a heavy advances the chain, costs nothing, bans nothing")
    SF.attackInput(p, false, false)
    SF.setHeavyMode(p, false)
end

local function traceLine(T)
    local check, SF = T.check, T.SF
    local blade = T.Item("Base.AcTraceBlade", { weapon = true, twoHand = true })
    local p = newFighter(T, 92, blade)
    local _, source = SF.getCombo(p)
    local traceWas = SF.trace
    local printed
    guarded(function()
        SF.trace = true
        printed = clearPrinted()
        click(T, p, blade)
    end, function() SF.trace = traceWas end)
    local want = "[StyleFramework] swing source=" .. tostring(source) .. " move=t1 heavy=false next step=2"
    local found = false
    for _, line in ipairs(printed) do
        if line == want then found = true end
    end
    check(found, "settle: the trace line is exact: " .. want)
    printed = clearPrinted()
    click(T, p, blade)
    local any = false
    for _, line in ipairs(printed) do
        if line:find("swing source=", 1, true) then any = true end
    end
    check(not any, "settle: no trace line with tracing off")
end

local function heavyMove(T, events)
    local check, SF = T.check, T.SF
    local blade = T.Item("Base.AcHeavyBlade", { weapon = true, twoHand = true })
    local p = newFighter(T, 93, blade)
    click(T, p, blade)
    check(p.vars.SFMove == "b2", "heavy: a light swing first, to step 2")
    local before = #events
    local endurance, fatigue = p.stats.ENDURANCE, p.stats.FATIGUE
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "bbig", "heavy: the single heavy move is ready")
    click(T, p, blade, { release = false })
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.2)) < 1e-9 and p.stats.FATIGUE == fatigue,
        "heavy: costs its endurance; no fatigue when it has none")
    check(p.banned, "heavy: the click is spent: held after it, attacking is banned")
    check(#events == before + 2 and events[before + 1].move == "bbig" and events[before + 2].what == "award",
        "heavy: onSwing gets the heavy move, then the award")
    SF.attackInput(p, false, false)
    check(not p.banned and p.vars.SFMove == "bbig", "heavy: release lifts the ban; the single heavy stays ready")
    SF.setHeavyMode(p, false)
    check(p.vars.SFMove == "b1", "heavy: a heavy restarts the normal chain at step 1")
end

local function heavyCombo(T)
    local check, SF = T.check, T.SF
    local blade = T.Item("Base.AcHeavyCombo", { weapon = true, twoHand = true })
    local p = newFighter(T, 94, blade)
    local endurance, fatigue = p.stats.ENDURANCE, p.stats.FATIGUE
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "x1", "heavy combo: its first heavy is ready")
    click(T, p, blade)
    check(p.vars.SFMove == "x2", "heavy combo: a heavy advances the heavy step")
    check(p.stats.ENDURANCE == endurance and math.abs(p.stats.FATIGUE - (fatigue + 0.05)) < 1e-9,
        "heavy combo: costs its fatigue; no endurance when it has none")
    click(T, p, blade, { shove = true })
    check(p.vars.SFMove == "x2" and math.abs(p.stats.FATIGUE - (fatigue + 0.05)) < 1e-9,
        "heavy combo: a shove in heavy mode costs nothing and doesn't advance")
    click(T, p, blade)
    check(p.vars.SFMove == "x1", "heavy combo: wraps to its first heavy")
    SF.setHeavyMode(p, false)
end

-- SF.registerSwing: each swing heard once, the tick after it starts, with what it was; a shove (the shove key, or a mod
-- such as Push Vehicle shoving) says so, before the chain moves on.
local function swingHandlers(T)
    local check, SF = T.check, T.SF
    local blade = T.Item("Base.AcLightBlade", { weapon = true, twoHand = true })
    local p = newFighter(T, 96, blade)
    local heard = {}
    SF.registerSwing("ac_swings", function(character, weapon, kind)
        heard[#heard + 1] = { character = character, weapon = weapon, kind = kind, move = SF.getNextMove(character) }
    end)
    SF.registerSwing("ac_broken", function() error("boom") end)
    SF.attackInput(p, true, false)
    SF.attackSwing(p, blade)
    check(#heard == 0, "swing handlers: nothing on the game's OnWeaponSwing itself")
    p.shove = true
    T.advanceClock(50)
    SF.attackTick(p)
    check(#heard == 1 and heard[1].kind == "shove" and heard[1].weapon == blade and heard[1].character == p,
        "swing handlers: a shove is heard as a shove, with its weapon")
    SF.attackTick(p)
    check(#heard == 1, "swing handlers: each swing is heard once")
    SF.attackFinished(p, blade)
    p.shove = false
    SF.attackInput(p, false, false)
    local found = false
    for _, line in ipairs(captured.lines) do
        if line:find("swing_handler_failed id=ac_broken", 1, true) then found = true end
    end
    check(found, "swing handlers: one that fails is logged, and the others still run")
    click(T, p, blade, { floor = true })
    check(#heard == 2 and heard[2].kind == "floor", "swing handlers: a floor attack is heard as one")
    local before = p.vars.SFMove
    click(T, p, blade)
    check(#heard == 3 and heard[3].kind == "attack", "swing handlers: an attack is heard as one")
    check(heard[3].move == before and p.vars.SFMove ~= before,
        "swing handlers: run before the chain moves on (the move this swing plays)")
    -- The swing that never finished: the next swing tells it first.
    SF.attackInput(p, true, false)
    SF.attackSwing(p, blade)
    SF.attackSwing(p, blade)
    check(#heard == 4 and heard[4].kind == "attack", "swing handlers: a swing cut short is still heard")
    SF.attackTick(p)
    SF.attackFinished(p, blade)
    SF.attackInput(p, false, false)
    check(#heard == 5, "swing handlers: and so is the one after it")
    SF.registerSwing("ac_swings", function() end)
    SF.registerSwing("ac_broken", function() end)
    check(not pcall(SF.registerSwing, "x"), "swing handlers: registering without a function is an error")
end

local function attacks(T)
    local SF = T.SF
    local events = {}
    local onSwing = function(character, slot, move, weapon)
        events[#events + 1] = { what = "onSwing", character = character, slot = slot, move = move, weapon = weapon }
    end
    SF.registerStyle{ id = "ac_light", slot = "both", items = { "Base.AcLightBlade" }, priority = 1100,
        attacks = { combo = { "a1", "a2", "a3" }, onSwing = onSwing } }
    SF.registerStyle{ id = "ac_trace", slot = "both", items = { "Base.AcTraceBlade" }, priority = 1100,
        attacks = { combo = { "t1", "t2" } } }
    SF.registerStyle{ id = "ac_heavy", slot = "both", items = { "Base.AcHeavyBlade" }, priority = 1100,
        attacks = { combo = { "b1", "b2" }, heavy = { move = "bbig", endurance = 0.2 }, onSwing = onSwing } }
    SF.registerStyle{ id = "ac_heavy_combo", slot = "both", items = { "Base.AcHeavyCombo" }, priority = 1100,
        attacks = { combo = { "c1" }, heavy = { combo = { "x1", "x2" }, fatigue = 0.05 } } }
    local realFind = SF.findTracksForItem
    guarded(function()
        SF.findTracksForItem = function(weapon)
            events[#events + 1] = { what = "award", weapon = weapon }
            return {}
        end
        lightSwings(T, events)
        heavyMove(T, events)
    end, function() SF.findTracksForItem = realFind end)
    traceLine(T)
    heavyCombo(T)
    swingHandlers(T)
end

-- Channels ---------------------------------------------------------------------------------------------------------

local function newCaster(T, num)
    local c = T.Player(num)
    c.x, c.y = 5, 5
    function c:getX() return self.x end
    function c:getY() return self.y end
    function c:getZ() return 0 end
    c.stats.ENDURANCE = 1
    return c
end

local function lastEnded(printed)
    for i = #printed, 1, -1 do
        if printed[i]:find("channel_ended", 1, true) then return printed[i] end
    end
    return nil
end

local function upkeepPaths(T, C, H)
    local check, SF = T.check, T.SF
    local c = newCaster(T, 95)
    c.stats.ENDURANCE = 0.5
    SF.followChannel(c, "ac_regen", nil, { k = 1 })
    T.advanceClock(1000)
    C.clientTick(T.now())
    check(math.abs(c.stats.ENDURANCE - 0.6) < 1e-9 and H.calls[#H.calls].seconds == 1,
        "clientTick: a negative upkeep gives endurance back; clientTick gets the seconds")
    check(H.perSecond[#H.perSecond].data.k == 1, "clientTick: a function upkeep gets (caster, data)")
    -- Zero upkeep: nothing paid.
    SF.stopChannel(c, "ac_regen")
    c.stats.ENDURANCE = 0
    SF.followChannel(c, "ac_free", nil, nil)
    T.advanceClock(500)
    C.clientTick(T.now())
    check(SF.isChanneling(c, "ac_free") and c.stats.ENDURANCE == 0, "clientTick: zero upkeep needs no endurance")
    -- Spent: not enough for the upkeep, nothing taken, it ends.
    SF.stopChannel(c, "ac_free")
    c.stats.ENDURANCE = 0.05
    SF.followChannel(c, "ac_paid", nil, nil)
    local printed = clearPrinted()
    T.advanceClock(1000)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_paid") and c.stats.ENDURANCE == 0.05, "clientTick: out of endurance, it ends")
    check(lastEnded(printed) == "[StyleFramework] channel_ended channel=ac_paid drift=0.00 seconds=1.0 side=client "
        .. "walking=false why=spent", "clientTick: the spent log line is exact: " .. tostring(lastEnded(printed)))
    local effect = H.effects[#H.effects]
    check(effect.id == C.STOP_EFFECT and effect.data.id == "ac_paid" and effect.data.why == "spent",
        "clientTick: the world's side is told (stop effect with id and why)")
end

local function endedPaths(T, C, H)
    local check, SF = T.check, T.SF
    local c = newCaster(T, 96)
    H.answer = false
    SF.followChannel(c, "ac_free", nil, nil)
    local printed = clearPrinted()
    T.advanceClock(1000)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_free") and H.effects[#H.effects].data.why == "ended",
        "clientTick: a clientTick false ends it")
    check(lastEnded(printed) == "[StyleFramework] channel_ended channel=ac_free drift=0.00 seconds=1.0 side=client "
        .. "walking=false why=ended", "clientTick: the ended log line is exact")
    H.answer = "boom"
    SF.followChannel(c, "ac_free", nil, nil)
    T.advanceClock(100)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_free") and H.effects[#H.effects].data.why == "ended",
        "clientTick: a failing clientTick ends it")
    H.answer = nil
    -- Gone: a dead target (not the caster), then a dead caster, before time.
    local target = newCaster(T, 97)
    SF.followChannel(c, "ac_free", target, nil)
    target.dead = true
    T.advanceClock(100)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_free") and H.effects[#H.effects].data.why == "gone",
        "clientTick: a dead target ends it (gone)")
    SF.followChannel(c, "ac_short", c, nil)
    c.dead = true
    T.advanceClock(5000)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_short") and H.effects[#H.effects].data.why == "gone",
        "clientTick: a dead caster ends it (gone), ahead of time")
end

local function timeAndMovePaths(T, C, H)
    local check, SF = T.check, T.SF
    local c = newCaster(T, 98)
    SF.followChannel(c, "ac_short", nil, nil)
    T.advanceClock(1999)
    C.clientTick(T.now())
    check(SF.isChanneling(c, "ac_short"), "clientTick: just under its time, it goes on")
    T.advanceClock(1)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_short") and H.effects[#H.effects].data.why == "time",
        "clientTick: at exactly its time, it ends")
    -- move = false: never moved; still = false: walking doesn't end it.
    SF.followChannel(c, "ac_roam", nil, nil)
    c.x, c.moving = 50, true
    for _ = 1, 3 do T.advanceClock(300) C.clientTick(T.now()) end
    check(SF.isChanneling(c, "ac_roam"), "clientTick: move=false and still=false: carried and walking, it goes on")
    H.answer = false
    local printed = clearPrinted()
    T.advanceClock(100)
    C.clientTick(T.now())
    check(lastEnded(printed) == "[StyleFramework] channel_ended channel=ac_roam drift=45.00 seconds=1.0 "
        .. "side=client walking=false why=ended", "clientTick: drift is logged; walking=false when still=false")
    H.answer = nil
    c.x, c.moving = 5, false
    -- A custom move: carried a tile past half a tile ends it (moved).
    SF.followChannel(c, "ac_tight", nil, nil)
    c.y = 6
    printed = clearPrinted()
    T.advanceClock(100)
    C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_tight") and lastEnded(printed) == "[StyleFramework] channel_ended "
        .. "channel=ac_tight drift=1.00 seconds=0.1 side=client walking=false why=moved",
        "clientTick: past its own move distance, it ends (moved)")
    c.y = 5
end

local function walkPaths(T, C, H)
    local check, SF = T.check, T.SF
    local c = newCaster(T, 99)
    SF.followChannel(c, "ac_free", nil, nil)
    c.moving = true
    T.advanceClock(100) C.clientTick(T.now())
    T.advanceClock(200) C.clientTick(T.now())
    c.moving = false
    T.advanceClock(100) C.clientTick(T.now())
    c.moving = true
    T.advanceClock(100) C.clientTick(T.now())
    T.advanceClock(200) C.clientTick(T.now())
    check(SF.isChanneling(c, "ac_free"), "clientTick: stopping resets the walk: two short walks don't end it")
    local printed = clearPrinted()
    T.advanceClock(100) C.clientTick(T.now())
    check(not SF.isChanneling(c, "ac_free") and lastEnded(printed) == "[StyleFramework] channel_ended "
        .. "channel=ac_free drift=0.00 seconds=0.8 side=client walking=true why=walked",
        "clientTick: walking WALK_MS ends it (walked), logged walking=true")
    c.moving = false
    check(#H.effects > 0, "clientTick: stop effects recorded")
end

local function worldOnly(T, C, H)
    local check, SF = T.check, T.SF
    local c = newCaster(T, 100)
    local calls = #H.calls
    SF.startChannel(c, "ac_free", nil, nil)
    T.advanceClock(100)
    C.clientTick(T.now())
    check(SF.isChanneling(c, "ac_free") and #H.calls == calls,
        "clientTick: a world-side run isn't ticked by the client")
    H.answer = false
    C.worldTick(T.now())
    H.answer = nil
    check(not SF.isChanneling(c, "ac_free"), "worldTick: its tick's false ends the world-side run")
end

-- hold: true for every run, or a function deciding for each caster's run (none running: false).
local function holdPaths(T)
    local check, SF = T.check, T.SF
    local c = newCaster(T, 100)
    check(SF.isHoldChannel("ac_held") and not SF.isHoldChannel("ac_free") and not SF.isHoldChannel("ac_nope"),
        "isHoldChannel: hold = true, none, unknown")
    check(not SF.isHoldChannel("ac_held_heavy", c), "isHoldChannel: a function's hold with no run is false")
    SF.followChannel(c, "ac_held_heavy", nil, { heavy = true })
    check(SF.isHoldChannel("ac_held_heavy", c), "isHoldChannel: the function holds this run (heavy)")
    check(not SF.isHoldChannel("ac_held_heavy"), "isHoldChannel: no caster, no run, no hold")
    SF.stopChannel(c, "ac_held_heavy", "released")
    SF.followChannel(c, "ac_held_heavy", nil, { heavy = false })
    check(not SF.isHoldChannel("ac_held_heavy", c), "isHoldChannel: the function lets this run go on (not heavy)")
    SF.stopChannel(c, "ac_held_heavy", "released")
    SF.followChannel(c, "ac_held_boom", nil, {})
    check(not SF.isHoldChannel("ac_held_boom", c), "isHoldChannel: a failing hold function is a no")
    SF.stopChannel(c, "ac_held_boom", "released")
end

local function channelDefs(SF, H)
    local function clientTick(_, _, _, seconds)
        H.calls[#H.calls + 1] = { seconds = seconds }
        if H.answer == "boom" then error("boom") end
        return H.answer
    end
    local function worldTick() return H.answer end
    SF.registerChannel("ac_regen", { maxSeconds = 10, clientTick = clientTick,
        endurancePerSecond = function(caster, data)
            H.perSecond[#H.perSecond + 1] = { caster = caster, data = data }
            return -0.1
        end })
    SF.registerChannel("ac_free", { maxSeconds = 10, clientTick = clientTick, tick = worldTick })
    SF.registerChannel("ac_paid", { maxSeconds = 10, endurancePerSecond = 0.1, clientTick = clientTick })
    SF.registerChannel("ac_short", { maxSeconds = 2 })
    SF.registerChannel("ac_held", { maxSeconds = 10, hold = true })
    SF.registerChannel("ac_held_heavy", { maxSeconds = 10, hold = function(_, data) return data.heavy == true end })
    SF.registerChannel("ac_held_boom", { maxSeconds = 10, hold = function() error("boom") end })
    SF.registerChannel("ac_roam", { maxSeconds = 10, move = false, still = false, clientTick = clientTick })
    SF.registerChannel("ac_tight", { maxSeconds = 10, move = 0.5 })
end

local function channels(T)
    local SF = require "StyleFramework/SF_Channels"
    local C = SF._Channels
    local H = { calls = {}, perSecond = {}, effects = {} }
    channelDefs(SF, H)
    local realRun = SF.runEffect
    guarded(function()
        SF.runEffect = function(caster, id, target, data)
            H.effects[#H.effects + 1] = { caster = caster, id = id, target = target, data = data }
            return true
        end
        upkeepPaths(T, C, H)
        endedPaths(T, C, H)
        timeAndMovePaths(T, C, H)
        walkPaths(T, C, H)
        worldOnly(T, C, H)
        holdPaths(T)
    end, function() SF.runEffect = realRun end)
end

return function(T)
    local printWas = print
    guarded(function()
        print = function(message) captured.lines[#captured.lines + 1] = tostring(message) end
        attacks(T)
        channels(T)
    end, function() print = printWas end)
end
