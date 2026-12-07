-- Characterization of the selector (SF_Selection.lua, set up by SF_API.lua): which style wins per slot, the
-- activation / deactivation callbacks and their order, onStyleChanged, player choices, describe, catalogue,
-- gripsFor and the animation variables. Its styles accept only SelT.* items, so the other tests' styles never
-- compete with them; its listener only records (and fails for) its own players.

local check, SF, Item, Player, T
local pole, blade, dagger, club

local log, seen = {}, {}
local me                    -- the player the onStyleChanged listener records for
local listenerFails = false -- makes the listener fail (for me only)

local function ids(list)
    local out = {}
    for i, style in ipairs(list) do out[i] = style.id end
    return table.concat(out, ",")
end

local function active(p, slot)
    local s = SF.getActiveStyle(p, slot)
    return s and s.id or nil
end

local function registerStyles()
    local function style(def)
        def.onActivate = function(c, slot, item, loadout)
            log[#log + 1] = "+" .. def.id .. "@" .. slot
            seen.item, seen.loadout, seen.character = item, loadout, c
        end
        def.onDeactivate = function(_, slot) log[#log + 1] = "-" .. def.id .. "@" .. slot end
        SF.registerStyle(def)
    end
    local POLE = { "SelT.Pole" }
    style{ id = "selt_low", slot = "both", items = POLE, priority = 1 }
    style{ id = "selt_high", slot = "both", items = POLE, priority = 5 }
    style{ id = "selt_tie", slot = "both", items = POLE, priority = 5 }
    style{ id = "selt_unknown", slot = "both", items = POLE, priority = 10, known = function(c) return c.selKnows end }
    style{ id = "selt_matches", slot = "both", items = POLE, priority = 20,
        matches = function(c) return c.selMatches end }
    style{ id = "selt_main", slot = "primary", items = { "SelT.Blade" } }
    style{ id = "selt_aim", slot = "primary", items = { "SelT.Blade" }, match = { aiming = true }, priority = 3 }
    style{ id = "selt_off", slot = "secondary", items = { "SelT.Dagger" } }
    SF.registerStyle{ id = "selt_broken", slot = "both", items = { "SelT.Club" },
        onActivate = function() error("boom") end, onDeactivate = function() error("bust") end }
    SF.onStyleChanged(function(c, slot, new, old, loadout)
        if c ~= me then return end
        seen.changes[#seen.changes + 1] = slot .. ":" .. (old and old.id or "none") .. ">" .. (new and new.id or "none")
        seen.listenerLoadout = loadout
        if listenerFails then error("listener down") end
    end)
end

local function fresh(num)
    local p = Player(num)
    me, log, seen = p, {}, { changes = {} }
    return p
end

-- What the framework prints while fn runs (print may have been replaced by an earlier test, so capture our own).
local function capture(fn)
    local lines, saved = {}, print
    print = function(message) lines[#lines + 1] = tostring(message) end
    local ok, err = pcall(fn)
    print = saved
    assert(ok, err)
    return lines
end

local function countPrinted(lines, prefix)
    local n = 0
    for _, line in ipairs(lines) do
        if line:sub(1, #prefix) == prefix then n = n + 1 end
    end
    return n
end

local function priorities()
    local p = fresh(61)
    p:hold(pole, pole)
    check(ids(SF.getCandidates(p, "both")) == "selt_high,selt_tie,selt_low",
        "selection: candidates by priority, then registration; unknown and unmatched left out")
    SF.update(p)
    check(active(p, "both") == "selt_high", "selection: the highest priority wins, the earliest on a tie")
    check(SF.pick(p, "both").id == "selt_high" and SF.getLoadout(p).slots.both.item == pole, "selection: pick")
    check(log[1] == "+selt_high@both" and #log == 1 and seen.item == pole and seen.character == p and
        seen.loadout.slots.both.item == pole, "selection: onActivate gets the character, slot, item and loadout")
    check(seen.changes[1] == "both:none>selt_high" and #seen.changes == 1 and seen.listenerLoadout == seen.loadout,
        "selection: onStyleChanged gets the slot, new, old and loadout")
    check(p.vars.SFActive == true and p.vars.SFBothStyle == "selt_high" and p.vars.SFPrimaryStyle == "" and
        p.vars.SFSecondaryStyle == "", "selection: the variables follow the slots")
    SF.update(p)
    SF.refresh(p)
    check(#log == 1 and #seen.changes == 1, "selection: no change, no callbacks")
    p.selKnows = true
    SF.update(p)
    check(active(p, "both") == "selt_high", "selection: a known change waits for dirty or refresh")
    SF.markDirty(p)
    SF.update(p)
    check(active(p, "both") == "selt_unknown" and log[2] == "-selt_high@both" and log[3] == "+selt_unknown@both",
        "selection: markDirty re-resolves; the old style deactivates first")
    p.selMatches = true
    SF.refresh(p)
    check(active(p, "both") == "selt_matches", "selection: matches counts once it holds")
    p.selKnows, p.selMatches = false, false
    SF.refresh(p)
    return p
end

local function picks(p)
    SF.choose(p, "both", "selt_low")
    check(active(p, "both") == "selt_low" and SF.getPick(p, "both") == "selt_low" and
        SF.getPick(p, "both", "SelT.Pole") == "selt_low" and SF.getPick(p, "both", pole) == "selt_low",
        "choices: the player's pick wins over priority")
    SF.choose(p, "both", "selt_unknown")
    check(active(p, "both") == "selt_high", "choices: a pick that isn't a candidate gives way to priority")
    SF.choose(p, "both", "selt_tie", "SelT.Pole")
    check(active(p, "both") == "selt_tie", "choices: a pick for an explicit item key")
    SF.forget(p, "both")
    check(active(p, "both") == "selt_high" and SF.getPick(p, "both") == nil, "choices: forget drops the pick")
    SF.setEnabled(p, "selt_high", false)
    check(not SF.isEnabled(p, "selt_high") and active(p, "both") == "selt_tie", "choices: a disabled style is out")
    SF.setEnabled(p, "selt_high", true)
    check(SF.isEnabled(p, "selt_high") and active(p, "both") == "selt_high", "choices: enabled again")
end

local function chooseErrors(p)
    local ok, err = pcall(SF.choose, p, "both", "selt_nope")
    check(not ok and err == "StyleFramework.choose: no style 'selt_nope'", "choices: unknown style: " .. tostring(err))
    ok, err = pcall(SF.choose, p, "primary", "selt_high")
    check(not ok and err == "StyleFramework.choose: style 'selt_high' is for the both slot, not primary",
        "choices: wrong slot: " .. tostring(err))
    p:hold(blade, dagger)
    ok, err = pcall(SF.choose, p, "both", "selt_high")
    check(not ok and err == "StyleFramework.choose: the both slot isn't in use; name the item",
        "choices: slot not in use: " .. tostring(err))
    ok, err = pcall(SF.onStyleChanged, 5)
    check(not ok and err == "StyleFramework.onStyleChanged: expected a function",
        "onStyleChanged: needs a function: " .. tostring(err))
    p:hold(pole, pole)
end

local function switching(p)
    log, seen.changes = {}, {}
    p:hold(blade, dagger)
    SF.update(p)
    check(table.concat(log, " ") == "-selt_high@both +selt_main@primary +selt_off@secondary",
        "callbacks: every deactivate, then every activate, in slot order")
    check(table.concat(seen.changes, " ") == "primary:none>selt_main secondary:none>selt_off both:selt_high>none",
        "callbacks: onStyleChanged per changed slot, in slot order")
    check(p.vars.SFBothStyle == "" and p.vars.SFPrimaryStyle == "selt_main" and p.vars.SFSecondaryStyle == "selt_off",
        "callbacks: each hand's variable")
    local all = SF.getActiveStyles(p)
    check(all.primary.id == "selt_main" and all.secondary.id == "selt_off" and all.both == nil, "getActiveStyles")
    p.aiming = true
    SF.update(p)
    check(active(p, "primary") == "selt_aim", "selection: a match on the loadout (aiming)")
    p.aiming = false
    SF.update(p)
    log, seen.changes = {}, {}
    p:hold(pole, pole)
    SF.update(p)
    check(table.concat(log, " ") == "-selt_main@primary -selt_off@secondary +selt_high@both",
        "callbacks: the single hands give way before both takes over")
end

local function failures(p)
    local lines = capture(function()
        SF.trace = true
        SF.choose(p, "both", "selt_low")
        SF.trace = false
    end)
    check(lines[1] == "[StyleFramework] player 61 both: selt_high -> selt_low", "trace: " .. tostring(lines[1]))
    SF.forget(p, "both")
    lines = capture(function()
        p:hold(club, club)
        SF.update(p)
        p:hold(pole, pole)
        SF.update(p)
        p:hold(club, club)
        SF.update(p)
    end)
    check(countPrinted(lines, "[StyleFramework] style selt_broken: onActivate failed: ") == 1 and
        countPrinted(lines, "[StyleFramework] style selt_broken: onDeactivate failed: ") == 1,
        "failures: a style's failing function is reported once per phase")
    check(active(p, "both") == "selt_broken", "failures: a failing onActivate still activates")
    listenerFails = true
    lines = capture(function()
        p:hold(pole, pole)
        SF.update(p)
    end)
    listenerFails = false
    check(countPrinted(lines, "[StyleFramework] an onStyleChanged listener failed: ") == 1 and
        active(p, "both") == "selt_high", "failures: a failing listener is reported, the switch stands")
end

local function lifecycle(p)
    log = {}
    SF.reset(p)
    check(SF.getActiveStyle(p, "both") == nil and #log == 0, "reset: forgets the styles without onDeactivate")
    SF.update(p)
    check(log[1] == "+selt_high@both", "reset: the next update activates again")
    local stranger = { isPlayer = false }
    SF.update(stranger)
    SF.markDirty(stranger)
    SF.reset(stranger)
    check(SF.getActiveStyle(stranger, "both") == nil, "non-local characters get no style")
    local q = fresh(62)
    SF.initVariables(q)
    check(q.vars.SFActive == false and q.vars.SFBothStyle == "" and q.vars.SFMove == "" and q.vars.SFHeavy == false
        and q.vars.SFPrimaryLayer == "" and q.vars.SFBothLayer == "", "initVariables sets every variable")
end

local function entryFor(entries, id)
    for _, e in ipairs(entries) do
        if e.style.id == id then return e end
    end
end

local function describing(p)
    SF.choose(p, "both", "selt_low")
    SF.choose(p, "both", "selt_high")
    p.selKnows = false
    local list = SF.describe(p)
    check(#list == 3 and list[1].slot == "primary" and list[3].slot == "both" and list[3].live and
        list[3].item == pole and list[3].active.id == "selt_high" and not list[1].live, "describe: the slots")
    local high, unknown = entryFor(list[3].entries, "selt_high"), entryFor(list[3].entries, "selt_unknown")
    check(high.known and high.fits and high.enabled and high.active and high.picked, "describe: the active entry")
    check(not unknown.known and unknown.fits and unknown.enabled and not unknown.active and not unknown.picked,
        "describe: an unknown entry")
    check(entryFor(list[3].entries, "selt_matches").fits == false, "describe: fits counts matches")
    SF.forget(p, "both")
end

local function findKey(list, key)
    for _, e in ipairs(list) do
        if e.key == key then return e end
    end
end

local function catalogueCarried(list)
    local bladeEntry = findKey(list, "SelT.Blade")
    local main = bladeEntry and entryFor(bladeEntry.grips[1].entries, "selt_main")
    check(main ~= nil and main.fits == false and main.active == false and next(bladeEntry.held) == nil,
        "catalogue: an item carried, not held")
end

local function cataloguing(p)
    p:carry(blade)
    local list = SF.catalogue(p)
    local first = list[1]
    check(first.key == "SelT.Pole" and first.id == "SelT.Pole" and first.item == pole and first.name == "Pole" and
        first.held.both and first.layers == nil, "catalogue: what's held comes first")
    local slots = {}
    for i, grip in ipairs(first.grips) do slots[i] = grip.slot .. (grip.held and "*" or "") end
    check(table.concat(slots, ",") == "primary,secondary,both*", "catalogue: grips, plus the slot holding it")
    local high = entryFor(first.grips[3].entries, "selt_high")
    check(high.active and high.fits and high.known and high.enabled and not high.picked, "catalogue: a held entry")
    catalogueCarried(list)
end

local function grips()
    local function slots(item) return table.concat(SF.gripsFor(item), ",") end
    check(slots(nil) == "primary,secondary,both", "gripsFor: empty hands")
    check(slots(Item("SelT.Hat", { category = "Clothing" })) == "", "gripsFor: clothing isn't held")
    check(slots(Item("SelT.Apple", { category = "Food" })) == "", "gripsFor: edible food isn't held")
    check(slots(Item("SelT.Can", { category = "Food", cantEat = true })) == "primary,secondary",
        "gripsFor: inedible food is held")
    check(slots(Item("SelT.Log", { bothHandsOnly = true })) == "both", "gripsFor: both hands only")
    check(slots(Item("SelT.Axe", { twoHand = true })) == "primary,secondary,both", "gripsFor: two-handed")
    check(slots(blade) == "primary,secondary", "gripsFor: anything else")
end

return function(t)
    T = t
    check, SF, Item, Player = T.check, T.SF, T.Item, T.Player
    assert(type(check) == "function" and type(SF) == "table", "test_api_selection: needs T.check and T.SF")
    pole = Item("SelT.Pole", { weapon = true })
    blade = Item("SelT.Blade", { weapon = true })
    dagger = Item("SelT.Dagger", { weapon = true })
    club = Item("SelT.Club", { weapon = true })
    registerStyles()
    local p = priorities()
    picks(p)
    chooseErrors(p)
    switching(p)
    failures(p)
    lifecycle(p)
    p = fresh(61)
    SF.reset(p)
    p:hold(pole, pole)
    SF.update(p)
    describing(p)
    cataloguing(p)
    grips()
end
