-- Moved from tests/offline.lua: from "Acceptance lists" to the end of "Attacks" (acceptance lists, selection,
-- describe, catalogue, attacks); runs (sorted) first of the modular tests, before test_02_attacks.lua, which gets
-- its T.active from here. The styles registered here (fists, blade, ..., atk_spear) and the onStyleChanged
-- callback stay registered for the files after it, as inline.

local check, SF, Item, Player, fire, printed, advanceClock
local katana, spear, crowbar, pistol

-- Acceptance lists ---------------------------------------------------------------------------------------------

local function acceptanceLists()
    check(not pcall(SF.acceptItems, "x", { "nope" }), "acceptItems refuses an item that isn't a full type")
    check(not pcall(SF.acceptItems, nil, { "Base.Katana" }), "acceptItems needs a style id")
    -- Before the style exists: the items wait for it.
    SF.acceptItems("late_style", { "Base.Spear" })
    check(#SF.getAcceptedItems("late_style") == 0, "nothing is accepted for a style not registered yet")
    SF.registerStyle{ id = "late_style", slot = "both", items = { "MyMod.Wand" } }
    check(table.concat(SF.getAcceptedItems("late_style"), ",") == "Base.Spear,MyMod.Wand",
        "items accepted before registering join the style's own")
    SF.acceptItems("late_style", { "Base.Pistol" })
    check(SF.accepts("late_style", pistol) and SF.accepts("late_style", "Base.Spear") and
        not SF.accepts("late_style", katana) and not SF.accepts("late_style", nil),
        "accepts, for an item, a full type and an empty hand")
    check(not SF.accepts("no_such_style", katana), "an unknown style accepts nothing")

    -- Accepting an item later re-resolves players at once.
    local p = Player(7)
    p:hold(crowbar, crowbar)
    SF.update(p)
    check(SF.getActiveStyle(p, "both") == nil, "nothing accepts a crowbar in both hands yet")
    SF.acceptItems("late_style", { "Base.Crowbar" })
    SF.update(p)
    check(SF.getActiveStyle(p, "both") and SF.getActiveStyle(p, "both").id == "late_style",
        "after acceptItems, the crowbar in both hands gets the style")
end

-- How many lines printed so far contain `text` (and, if given, don't contain `unless`).
local function countPrinted(text, unless)
    local n = 0
    for _, line in ipairs(printed) do
        if line:find(text, 1, true) and not (unless and line:find(unless, 1, true)) then n = n + 1 end
    end
    return n
end

local function acceptanceWarnings()
    -- Unknown types are warned about once the game starts (item scripts are loaded by then), once each.
    SF.acceptItems("late_style", { "Base.Missing", "Base.Missing" })
    local function warnings()
        return countPrinted("no item Base.Missing")
    end
    check(warnings() == 0, "no warning before the game starts")
    fire("OnGameStart")
    check(warnings() == 1, "an unknown type is warned about once at game start")
    local others = countPrinted("no item ", "Base.Missing")
    check(others == 0, "known types aren't warned about")
    SF.acceptItems("late_style", { "Base.Missing2" })
    local after = countPrinted("no item Base.Missing2")
    check(after == 1, "after game start, an unknown type is warned about at once")
end

-- Selection ----------------------------------------------------------------------------------------------------

local log = {}
local changes = {}

local function active(p, slot)
    local s = SF.getActiveStyle(p, slot)
    return s and s.id or nil
end

local function selectionStyles()
    local function logged(id)
        return function(_, slot) log[#log + 1] = "+" .. id .. "@" .. slot end,
            function(_, slot) log[#log + 1] = "-" .. id .. "@" .. slot end
    end
    local function style(def)
        def.onActivate, def.onDeactivate = logged(def.id)
        SF.registerStyle(def)
    end
    local BLADE = { "Base.Katana" }
    style{ id = "fists", slot = "both", items = { "empty" } }
    style{ id = "secret", slot = "both", items = { "empty" }, priority = 9, known = function(c) return c.knows end }
    style{ id = "blade2h", slot = "both", items = BLADE, priority = 1 }
    style{ id = "blade2h_alt", slot = "both", items = BLADE }
    style{ id = "blade", slot = "primary", items = BLADE, priority = 1 }
    style{ id = "blade_alt", slot = "primary", items = BLADE }
    style{ id = "freemain", slot = "primary", items = { "empty" } }
    style{ id = "crowbar_off", slot = "secondary", items = { "Base.Crowbar" }, priority = 1 }
    style{ id = "off_aiming", slot = "secondary", items = { "Base.Crowbar" }, match = { aiming = true },
        priority = 5 }
    SF.onStyleChanged(function(_, slot, new, old)
        changes[#changes + 1] = slot .. ":" .. (old and old.id or "none") .. ">" .. (new and new.id or "none")
    end)
end

local function selectionSlots()
    check(not pcall(SF.registerStyle, { id = "fists", slot = "both", items = { "empty" } }),
        "a duplicate id is refused")

    local p = Player(1)
    SF.initVariables(p)
    check(p.vars.SFActive == false and p.vars.SFPrimaryStyle == "" and p.vars.SFSecondaryStyle == "" and
        p.vars.SFBothStyle == "", "initVariables sets every variable")

    SF.update(p)
    check(active(p, "both") == "fists" and not active(p, "primary") and not active(p, "secondary"),
        "empty hands: the both slot's unarmed style, nothing in the single hands")
    check(p.vars.SFActive == true and p.vars.SFBothStyle == "fists" and p.vars.SFPrimaryStyle == "",
        "variables follow the slots")

    p:hold(katana, katana)
    SF.update(p)
    check(active(p, "both") == "blade2h", "a katana in both hands: the both slot, priority picks blade2h")
    check(log[#log - 1] == "-fists@both" and log[#log] == "+blade2h@both", "the old style deactivates first")

    log = {}
    p:hold(katana, nil)
    SF.update(p)
    check(not active(p, "both") and active(p, "primary") == "blade" and not active(p, "secondary"),
        "a katana in one hand: the main hand's style; the empty off hand has none that fits")
    check(log[1] == "-blade2h@both" and log[2] == "+blade@primary",
        "both gives way before the single hands take over")
    return p
end

local function selectionHands(p)
    p:hold(katana, crowbar)
    SF.update(p)
    check(active(p, "primary") == "blade" and active(p, "secondary") == "crowbar_off",
        "a style in each hand at once")
    check(p.vars.SFPrimaryStyle == "blade" and p.vars.SFSecondaryStyle == "crowbar_off" and p.vars.SFBothStyle == "",
        "each hand's variable")
    p.aiming = true
    SF.update(p)
    check(active(p, "secondary") == "off_aiming", "a match on the loadout (aiming) counts too")
    p.aiming = false
    SF.update(p)

    p:hold(nil, crowbar)
    SF.update(p)
    check(active(p, "primary") == "freemain" and active(p, "secondary") == "crowbar_off",
        "an empty main hand is a slot of its own")
end

local function selectionPicks(p)
    -- Picks are per item, per slot.
    p:hold(katana, nil)
    SF.update(p)
    SF.choose(p, "primary", "blade_alt")
    check(active(p, "primary") == "blade_alt", "a pick wins over priority")
    check(p.modData.StyleFramework.picks.primary["Base.Katana"] == "blade_alt", "picks persist per slot and item")
    p:hold(katana, katana)
    SF.update(p)
    check(active(p, "both") == "blade2h", "a main-hand pick doesn't carry to both hands")
    SF.choose(p, "both", "blade2h_alt")
    check(active(p, "both") == "blade2h_alt", "both hands get their own pick")
    p:hold(katana, nil)
    SF.update(p)
    check(active(p, "primary") == "blade_alt", "the main-hand pick holds when the item comes back")
    check(SF.getPick(p, "primary") == "blade_alt" and SF.getPick(p, "primary", "Base.Spear") == nil,
        "getPick, for what's held or a named item")
    SF.forget(p, "primary")
    check(active(p, "primary") == "blade", "forget hands the pick back to priority")
    SF.choose(p, "primary", "blade_alt", "Base.Katana")
    check(active(p, "primary") == "blade_alt", "choose with a named item")

    check(not pcall(SF.choose, p, "secondary", "blade"), "choose refuses a style from another slot")
    check(not pcall(SF.choose, p, "both", "blade2h"), "choose refuses a slot not in use without an item")
    check(pcall(SF.choose, p, "both", "blade2h", "Base.Katana"), "choose for a slot not in use, naming the item")
    check(not pcall(SF.choose, p, "primary", "nope"), "choose refuses an unknown style")
end

local function selectionEnabledAndKnown(p)
    SF.setEnabled(p, "blade_alt", false)
    check(active(p, "primary") == "blade", "a disabled pick is passed over")
    SF.setEnabled(p, "blade", false)
    check(active(p, "primary") == nil and p.vars.SFPrimaryStyle == "", "every fitting style disabled: no style")
    SF.setEnabled(p, "blade", true)
    SF.setEnabled(p, "blade_alt", true)
    check(active(p, "primary") == "blade_alt" and p.modData.StyleFramework.disabled.blade_alt == nil,
        "enabling again restores the pick")

    p:hold(nil, nil)
    p.knows = true
    SF.refresh(p)
    check(active(p, "both") == "secret", "known lets a style in")
    p.knows = false
    SF.refresh(p)
    check(active(p, "both") == "fists", "known = false keeps it out")

    local count = #changes
    SF.update(p)
    check(#changes == count, "an unchanged loadout doesn't re-resolve")
end

local function selectionPlayers(p)
    local q = Player(2)
    q:hold(katana, katana)
    SF.update(q)
    check(active(q, "both") == "blade2h" and active(p, "both") == "fists", "players are separate")

    SF.reset(p)
    check(active(p, "both") == nil, "reset forgets the active styles")

    local zombie = { isPlayer = false }
    check(SF.getActiveStyle(zombie, "both") == nil, "a non-player has no style")
    SF.update(zombie)
    SF.markDirty(zombie)

    -- Old (version 1) choices are dropped, not misread.
    local old = Player(3)
    old.modData.StyleFramework = { version = 1, recent = { "blade" }, disabled = { crowbar_off = true } }
    SF.update(old)
    check(old.modData.StyleFramework.recent == nil and old.modData.StyleFramework.picks.both ~= nil and
        not SF.isEnabled(old, "crowbar_off"), "version 1 choices: recent dropped, disabled kept")
end

-- describe -----------------------------------------------------------------------------------------------------

local function describeSlots()
    local p = Player(1)
    p:hold(katana, nil)
    SF.update(p)
    SF.choose(p, "primary", "blade_alt")
    local bySlot = {}
    for _, slot in ipairs(SF.describe(p)) do
        bySlot[slot.slot] = slot
    end
    check(bySlot.primary.live and bySlot.secondary.live and not bySlot.both.live, "describe: which slots are live")
    check(bySlot.primary.item == katana and bySlot.secondary.item == nil, "describe: what each slot holds")
    local entries = {}
    for _, e in ipairs(bySlot.primary.entries) do
        entries[e.style.id] = e
    end
    check(entries.blade_alt.active and entries.blade_alt.picked and entries.blade_alt.fits,
        "describe: the picked, active style")
    check(entries.blade.fits and not entries.blade.active and not entries.blade.picked, "describe: a fitting rival")
    check(not entries.freemain.fits, "describe: a style that doesn't fit")
    check(entries.fists == nil, "describe: a slot lists only its own styles")
    local both = {}
    for _, e in ipairs(bySlot.both.entries) do
        both[e.style.id] = e
    end
    check(both.secret.known == false and not both.blade2h.fits, "describe: unknown, and not fitting a dead slot")
end

-- catalogue ----------------------------------------------------------------------------------------------------

local function grips(entry)
    local out = {}
    for _, g in ipairs(entry.grips) do out[#out + 1] = g.slot .. (g.held and "*" or "") .. "=" .. #g.entries end
    return table.concat(out, ",")
end

local function catalogueList()
    local p = Player(4)
    local torch = Item("Base.HandTorch")
    local machete = Item("Base.Machete", { weapon = true, categories = { "base:longblade" } })
    local bag = Item("Base.Bag_School", { category = "Container" })
    bag.bagItems = { machete, Item("Base.Machete", { weapon = true, categories = { "base:longblade" } }) }
    function bag:getInventory() return p.container(self.bagItems) end
    local generator = Item("Base.Generator", { bothHandsOnly = true })
    p:carry(katana, crowbar, torch, bag, generator, Item("Base.Katana", { weapon = true, twoHand = true,
        categories = { "base:longblade" } }), Item("Base.Shirt", { category = "Clothing" }),
        Item("Base.Apple", { category = "Food" }), Item("Base.DogfoodCan", { category = "Food", cantEat = true }))
    p:hold(crowbar, nil)
    SF.update(p)
    local list = SF.catalogue(p)
    local keys, byKey = {}, {}
    for _, e in ipairs(list) do
        keys[#keys + 1] = e.key
        byKey[e.key] = e
    end
    check(table.concat(keys, ",") == "Base.Crowbar,empty,Base.Bag_School,Base.DogfoodCan,Base.Generator," ..
        "Base.HandTorch,Base.Katana,Base.Machete", "catalogue: everything holdable, held first, then empty hands, " ..
        "then by name; each type once; bags searched; clothing and edible food left out (" ..
        table.concat(keys, ",") .. ")")
    check(grips(byKey["Base.Crowbar"]) == "primary*=0,secondary=2", "catalogue: the crowbar, held, one-handed ("
        .. grips(byKey["Base.Crowbar"]) .. ")")
    check(byKey["Base.Crowbar"].held.primary, "catalogue: the crowbar is held in the main hand")
    check(grips(byKey["Base.Katana"]) == "primary=2,secondary=0,both=2", "catalogue: a two-handed weapon's grips ("
        .. grips(byKey["Base.Katana"]) .. ")")
    check(grips(byKey["Base.Generator"]) == "both=0", "catalogue: an item requiring both hands")
    check(grips(byKey["Base.HandTorch"]) == "primary=0,secondary=0", "catalogue: an item with no styles is listed")
    check(grips(byKey.empty):find("^primary=1,secondary%*=0,both=%d$") ~= nil and not byKey.empty.held.secondary,
        "catalogue: empty hands, and an empty off hand with no style isn't 'held' (" .. grips(byKey.empty) .. ")")
    check(byKey["Base.Katana"].grips[1].entries[1].fits == false, "catalogue: an item not in hand fits nothing now")
    return p, byKey
end

local function cataloguePicks(p, byKey)
    SF.choose(p, "both", "blade2h_alt", "Base.Katana")
    local picked
    for _, g in ipairs(byKey["Base.Katana"].grips) do
        for _, e in ipairs(g.entries) do if e.picked then picked = true end end
    end
    for _, e in ipairs(SF.catalogue(p)) do
        if e.key == "Base.Katana" then
            for _, g in ipairs(e.grips) do
                for _, x in ipairs(g.entries) do
                    if x.picked then picked = g.slot .. ":" .. x.style.id end
                end
            end
        end
    end
    check(picked == "both:blade2h_alt", "catalogue: a pick made for an item not in hand shows on it")
    p:hold(katana, katana)
    SF.update(p)
    check(active(p, "both") == "blade2h_alt", "that pick is used once the item is held that way")
end

-- A mod's replacement gripsFor is used; SF.gripsFor is put back even if a check errors.
local function catalogueGripsFor(p)
    local old = SF.gripsFor
    SF.gripsFor = function(item)
        if item and item:getFullType() == "Base.HandTorch" then return { "secondary" } end
        return old(item)
    end
    local ok, err = pcall(function()
        for _, e in ipairs(SF.catalogue(p)) do
            if e.key == "Base.HandTorch" then
                check(grips(e) == "secondary=0", "catalogue: a mod can replace gripsFor")
            end
        end
    end)
    SF.gripsFor = old
    if not ok then error(err, 0) end
end

-- Attacks ------------------------------------------------------------------------------------------------------

local function attacksRefused()
    local function refusedStyle(attacks, why)
        check(not pcall(SF.registerStyle, { id = "atk_bad", slot = "both", items = { "Base.Spear" },
            attacks = attacks }), "attacks refused: " .. why)
    end
    refusedStyle({}, "no combo")
    refusedStyle({ combo = { "cut 1" } }, "a move name with a space")
    refusedStyle({ combo = { "cut1" }, heavy = "heavy" }, "heavy given as a string")
    refusedStyle({ combo = { "cut1" }, heavy = { move = "heavy", endurance = 2 } }, "a cost above 1")
    refusedStyle({ combo = { "cut1" }, heavy = { move = "heavy", stamina = 0.1 } }, "an unknown heavy field")
    refusedStyle({ combo = { "cut1" }, chain = true }, "an unknown attacks field")
    check(not pcall(SF.registerStyle, { id = "atk_off", slot = "secondary", items = { "Base.Spear" },
        attacks = { combo = { "cut1" } } }), "attacks refused on the off hand")
end

local function attacksSetup()
    local swings = {}
    SF.registerStyle{ id = "atk_spear", slot = "both", items = { "Base.Spear" }, priority = 100,
        attacks = { combo = { "s1", "s2", "s3" }, window = 1.0,
            heavy = { move = "big", endurance = 0.1, fatigue = 0.01 },
            onSwing = function(_, slot, move) swings[#swings + 1] = slot .. ":" .. move end } }
    local p = Player(8)
    SF.initVariables(p)
    check(p.vars.SFMove == "" and p.vars.SFHeavy == false, "initVariables sets SFMove and SFHeavy")
    p:hold(spear, spear)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
    check(SF.getAttackStyle(p) and SF.getAttackStyle(p).id == "atk_spear", "the attacking style is both hands'")
    check(p.vars.SFMove == "s1", "aiming: the chain's first move is ready")
    return p, swings
end

-- A whole swing of p's spear (optionally a floor attack or a shove), returning the move ready after it.
local function swinger(p)
    return function(opts)
        opts = opts or {}
        SF.attackSwing(p, spear)
        p.vars.AimFloorAnim = opts.floor == true
        p.shove = opts.shove == true
        advanceClock(100)
        SF.attackTick(p)
        advanceClock(400)
        SF.attackFinished(p, spear)
        p.vars.AimFloorAnim, p.shove = false, false
        return p.vars.SFMove
    end
end

local function attacksChain(p, swing, swings)
    local before = p.vars.SFMove
    SF.attackSwing(p, spear)
    advanceClock(100)
    SF.attackTick(p)
    check(p.vars.SFMove == before, "SFMove doesn't change during a swing")
    advanceClock(400)
    SF.attackFinished(p, spear)
    check(p.vars.SFMove == "s2", "after a swing, the next move is ready at once")
    check(swing() == "s3" and swing() == "s1", "the chain runs through and starts over")
    check(table.concat(swings, ",") == "both:s1,both:s2,both:s3", "onSwing gets each counted swing")

    swing()
    advanceClock(1500)
    SF.attackTick(p)
    check(p.vars.SFMove == "s1", "no swing within the window: the chain starts over")
    swing()
    p.aiming = false
    SF.attackTick(p)
    check(p.vars.SFMove == "s2", "letting go of aim keeps the chain: clicking without aim goes on through it")
    p.aiming = true
    advanceClock(1500)
    SF.attackTick(p)

    swing()
    check(swing({ floor = true }) == "s2", "a floor attack isn't counted")
    check(swing({ shove = true }) == "s2", "a shove isn't counted")
end

local function attacksHeavy(p, swing)
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "big" and p.vars.SFHeavy == true and SF.isHeavyMode(p), "heavy on: the heavy move")
    local endurance, fatigue = p.stats.ENDURANCE, p.stats.FATIGUE
    swing()
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.1)) < 1e-9 and math.abs(p.stats.FATIGUE - (fatigue + 0.01))
        < 1e-9, "a heavy swing costs endurance and adds fatigue")
    swing({ floor = true })
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.1)) < 1e-9, "a floor attack with heavy on costs nothing")
    SF.setHeavyMode(p, false)
    check(p.vars.SFMove == "s1" and p.vars.SFHeavy == false, "heavy off: back to the chain, from its start")

    -- Heavy turned on mid-swing doesn't change that swing's cost.
    SF.attackSwing(p, spear)
    SF.setHeavyMode(p, true)
    advanceClock(100)
    SF.attackTick(p)
    SF.attackFinished(p, spear)
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.1)) < 1e-9, "heavy turned on mid-swing doesn't charge it")
    SF.setHeavyMode(p, false)
end

local function attacksTimeoutAndLoadout(p)
    -- An interrupted swing (never finishes) stops counting after a while.
    local was = p.vars.SFMove
    SF.attackSwing(p, spear)
    advanceClock(6000)
    SF.attackTick(p)
    check(p.vars.SFMove ~= was and p.vars.SFMove ~= "",
        "a swing that never finishes is counted, then times out so the next move is set")

    -- A loadout without an attacking style clears SFMove.
    p:hold(katana, nil)
    SF.update(p)
    SF.attackTick(p)
    check(p.vars.SFMove == "" and SF.getAttackStyle(p) == nil, "no attacking style: SFMove is empty")
    p:hold(spear, spear)
    SF.update(p)
    SF.attackTick(p)
    check(p.vars.SFMove == "s1", "back to the spear: its chain from the start")
    SF.setHeavyMode({ isPlayer = false }, true)
    check(not SF.isHeavyMode({ isPlayer = false }), "a non-player has no heavy mode")
    p:hold(nil, nil)
    SF.update(p)
end

local function take(T)
    for _, k in ipairs({ "check", "Item", "Player", "fire", "advanceClock" }) do
        assert(type(T[k]) == "function", "test_01: T." .. k .. " must be a function")
    end
    for _, k in ipairs({ "SF", "printed", "katana", "spear", "crowbar", "pistol" }) do
        assert(type(T[k]) == "table", "test_01: T." .. k .. " must be a table")
    end
    check, SF, Item, Player, fire = T.check, T.SF, T.Item, T.Player, T.fire
    printed, advanceClock = T.printed, T.advanceClock
    katana, spear, crowbar, pistol = T.katana, T.spear, T.crowbar, T.pistol
end

return function(T)
    take(T)
    -- What test_02_attacks.lua (and later files) use: the selection's active-style helper.
    T.active = active
    acceptanceLists()
    acceptanceWarnings()
    selectionStyles()
    local p = selectionSlots()
    selectionHands(p)
    selectionPicks(p)
    selectionEnabledAndKnown(p)
    selectionPlayers(p)
    describeSlots()
    local cp, byKey = catalogueList()
    cataloguePicks(cp, byKey)
    catalogueGripsFor(cp)
    attacksRefused()
    local ap, swings = attacksSetup()
    local swing = swinger(ap)
    attacksChain(ap, swing, swings)
    attacksHeavy(ap, swing)
    attacksTimeoutAndLoadout(ap)
end
