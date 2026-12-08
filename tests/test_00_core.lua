-- Moved from tests/offline.lua: the last inline sections (Loadout, Matching, Validation); runs (sorted) first of
-- the modular tests, before test_01_selection.lua, in the same order and with the same messages as inline.

local check, SF, Match, Player
local katana, crowbar, pistol, wand, ring

local function matches(match, player)
    local fn, problem = Match.compile(match)
    assert(fn, problem)
    return fn(player, SF.getLoadout(player))
end

-- Loadout ------------------------------------------------------------------------------------------------------

local function grip(l)
    return (l.emptyHanded and "E" or "") .. (l.oneHanded and "1" or "") .. (l.twoHanded and "2" or "") ..
        (l.offHanded and "O" or "")
end

-- The slots: both hands, or the two single hands.
local function live(l)
    return (l.slots.both.live and "B" or "") .. (l.slots.primary.live and "P" or "") ..
        (l.slots.secondary.live and "S" or "")
end

local function loadoutGrips(p)
    check(grip(SF.getLoadout(p)) == "E", "empty hands are emptyHanded only")
    p:hold(katana, katana)
    check(grip(SF.getLoadout(p)) == "2", "the same item in both hands is twoHanded only")
    p:hold(katana, nil)
    check(grip(SF.getLoadout(p)) == "1", "a main-hand item alone is oneHanded only")
    p:hold(katana, crowbar)
    check(grip(SF.getLoadout(p)) == "O", "two different items are offHanded, not oneHanded")
    p:hold(nil, crowbar)
    check(grip(SF.getLoadout(p)) == "O", "an off-hand item alone is offHanded only")
end

local function loadoutSlots(p)
    p:hold(nil, nil)
    check(live(SF.getLoadout(p)) == "B" and SF.getLoadout(p).slots.both.item == nil, "empty hands: both, empty")
    p:hold(katana, katana)
    check(live(SF.getLoadout(p)) == "B" and SF.getLoadout(p).slots.both.item == katana, "two hands: both")
    p:hold(katana, nil)
    local l = SF.getLoadout(p)
    check(live(l) == "PS" and l.slots.primary.item == katana and l.slots.secondary.item == nil,
        "one hand: the two single hands, the off hand empty")
    p:hold(nil, crowbar)
    l = SF.getLoadout(p)
    check(live(l) == "PS" and l.slots.primary.item == nil and l.slots.secondary.item == crowbar,
        "off hand only: the two single hands, the main hand empty")
end

local function loadoutSignature(p)
    p:hold(katana, katana)
    p:wear("base:right_ringfinger", ring)
    local before = SF.getLoadout(p).signature
    check(SF.getLoadout(p).worn["base:right_ringfinger"] == ring, "worn items are keyed by location id")
    p.aiming = true
    check(SF.getLoadout(p).signature ~= before, "aiming changes the signature")
    p.aiming = false
    check(SF.getLoadout(p).signature == before, "the signature is stable while nothing changes")
end

-- Matching -----------------------------------------------------------------------------------------------------

local function matchingTwoHanded(p)
    p:hold(katana, katana)
    check(matches({ primary = { types = { "Base.Katana" } } }, p), "types match the full type")
    check(not matches({ primary = { types = { "Base.Spear" } } }, p), "types refuse another type")
    check(matches({ primary = { categories = { "base:longblade" } } }, p), "categories match")
    check(not matches({ primary = { categories = { "base:spear" } } }, p), "categories refuse another category")
    check(matches({ twoHanded = true }, p), "twoHanded = true holds for a two-handed grip")
    check(not matches({ oneHanded = true }, p), "a two-handed grip isn't oneHanded")
    p:hold(katana, nil)
    check(matches({ primary = { types = { "Base.Katana" } }, oneHanded = true }, p), "oneHanded matches one hand")
    p:hold(katana, crowbar)
    check(matches({ primary = { categories = { "base:longblade" } }, secondary = { tags = { "base:crowbar" } },
        offHanded = true }, p), "dual wielding: a primary spec, a secondary spec and offHanded")
end

local function matchingClauses(p)
    p:hold(katana, katana)
    check(not matches({ twoHanded = false }, p), "twoHanded = false fails for a two-handed grip")
    check(matches({ either = { types = { "Base.Katana" } } }, p), "either looks at both hands")
    check(matches({ primary = { ranged = false } }, p), "a katana isn't ranged")
    check(matches({ { emptyHanded = true }, { primary = { types = { "Base.Katana" } } } }, p),
        "a list of clauses matches when any holds")
    check(not matches({ primary = { types = { "Base.Katana" } }, aiming = true }, p),
        "every field of a clause must hold")
    check(matches({ primary = { test = function(item) return item == katana end } }, p), "test runs on the item")
    check(not matches({ primary = { categories = { "mymod:nothing" } } }, p), "an unknown category matches nothing")
end

local function matchingItems(p)
    p:hold(pistol, nil)
    check(matches({ primary = { ranged = true } }, p), "a pistol is ranged")
    check(not matches({ secondary = { types = { "Base.Pistol" } } }, p), "an empty hand meets no item spec")

    p:hold(crowbar, nil)
    check(matches({ primary = { tags = { "base:crowbar" } } }, p), "tags match")
    p:hold(wand, nil)
    check(matches({ primary = { tags = { "mymod:focus" } } }, p), "a mod's own tag matches")
    check(not matches({ primary = { categories = { "base:longblade" } } }, p), "a non-weapon has no categories")
end

local function matchingWorn(p)
    p:hold(nil, nil)
    check(not matches({ worn = { location = "base:right_ringfinger" } }, p), "nothing worn at the location")
    p:wear("base:right_ringfinger", ring)
    check(matches({ worn = { location = "base:right_ringfinger" } }, p), "worn at the location")
    check(matches({ worn = { types = { "Base.Ring_Right_RingFinger_Gold" } } }, p), "worn anywhere")
    check(not matches({ worn = { location = "base:left_ringfinger" } }, p), "worn at another location")
    check(not matches({ worn = { { location = "base:right_ringfinger" }, { location = "base:neck" } } }, p),
        "every worn spec in a list must be met")
end

-- Validation ---------------------------------------------------------------------------------------------------

local function refused(match, why)
    local fn, problem = Match.compile(match)
    check(fn == nil and problem ~= nil, "refused: " .. why)
end

local function refusedStyle(def, why)
    check(not pcall(SF.registerStyle, def), "registerStyle refuses " .. why)
end

local function validationMatches()
    refused({ primry = { types = { "Base.Katana" } } }, "a misspelt clause field")
    refused({ primary = { type = { "Base.Katana" } } }, "a misspelt spec field")
    refused({ primary = { types = "Base.Katana" } }, "types given as a string")
    refused({ primary = { types = {} } }, "an empty types list")
    refused({ twoHanded = "yes" }, "a non-boolean state")
    refused({}, "an empty clause")
    refused({ primary = { location = "base:neck" } }, "location outside worn")
    refused({ primary = { empty = true, types = { "Base.Katana" } } }, "empty = true with another field")
    refused({ worn = { empty = true } }, "a worn empty = true without a location")
    check(Match.compile({ worn = { empty = true, location = "base:neck" } }) ~= nil, "nothing worn at a location")
end

local function validationStyles()
    refusedStyle({ id = "bad", slot = "both", match = { primry = {} } }, "a bad match")
    refusedStyle({ id = "oldItem", slot = "both", item = { types = { "Base.Katana" } } }, "the old item spec")
    refusedStyle({ id = "noItems", slot = "secondary" }, "a catch-all style with no items")
    refusedStyle({ id = "emptyItems", slot = "secondary", items = {} }, "an empty acceptance list")
    refusedStyle({ id = "badKey", slot = "secondary", items = { "Katana" } }, "an item that isn't a full type")
    refusedStyle({ id = "badKey2", slot = "secondary", items = { "Base.Katana", 5 } }, "a non-string item")
    refusedStyle({ id = "noslot", items = { "empty" } }, "a style without a slot")
    refusedStyle({ id = "badslot", slot = "left", items = { "empty" } }, "an unknown slot")
    refusedStyle({ slot = "both", items = { "empty" } }, "a style without id")
    refusedStyle({ id = "badprio", slot = "both", priority = "high" }, "a non-number priority")
end

local function take(T)
    for _, k in ipairs({ "check", "Player" }) do
        assert(type(T[k]) == "function", "test_00: T." .. k .. " must be a function")
    end
    for _, k in ipairs({ "SF", "Match", "katana", "crowbar", "pistol", "wand", "ring" }) do
        assert(type(T[k]) == "table", "test_00: T." .. k .. " must be a table")
    end
    check, SF, Match, Player = T.check, T.SF, T.Match, T.Player
    katana, crowbar, pistol, wand, ring = T.katana, T.crowbar, T.pistol, T.wand, T.ring
end

return function(T)
    take(T)
    local p = Player(0)
    loadoutGrips(p)
    loadoutSlots(p)
    loadoutSignature(p)
    p = Player(0)
    matchingTwoHanded(p)
    matchingClauses(p)
    matchingItems(p)
    matchingWorn(p)
    validationMatches()
    validationStyles()
end
