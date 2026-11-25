-- Offline tests of Style Framework's core: loads the mod's shared Lua with the game stubbed, and checks matching,
-- validation, selection, player choices, the animation variables and callbacks. The Photon Sword patch's style
-- is loaded too, and checked on the framework the same way.
--
--   lua5.1 tests/offline.lua
local here = arg[0]:match("^(.*)/tests/[^/]+$") or "."
local shared = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/shared/"
package.path = shared .. "?.lua;" .. package.path

local fails, checks = 0, 0
local function check(ok, msg)
    checks = checks + 1
    if not ok then
        fails = fails + 1
        -- io.write, not print: print is replaced below to capture what the framework prints.
        io.write("FAIL: " .. msg .. "\n")
    end
end

-- Game stubs ---------------------------------------------------------------------------------------------------

local printed = {}
local realPrint = print
print = function(message)
    printed[#printed + 1] = tostring(message)
end

-- Registries: ids that exist, as the game's ItemTag / WeaponCategory registries would hold them.
local function Registry(ids)
    local registry = { known = {} }
    for _, id in ipairs(ids) do
        registry.known[id] = { id = id }
    end
    function registry.get(location)
        local found = registry.known[location.id]
        if not found then
            error("no such id " .. location.id)
        end
        return found
    end
    return registry
end
ItemTag = Registry({ "base:crowbar", "mymod:focus" })
WeaponCategory = Registry({ "base:longblade", "base:spear" })
ResourceLocation = { of = function(id) return { id = id } end }

local nextID = 1
local function Item(fullType, options)
    options = options or {}
    local item = { fullType = fullType, id = nextID, tags = {}, categories = {}, weapon = options.weapon,
        ranged = options.ranged, modData = {} }
    nextID = nextID + 1
    for _, t in ipairs(options.tags or {}) do item.tags[t] = true end
    for _, c in ipairs(options.categories or {}) do item.categories[c] = true end
    function item:getID() return self.id end
    function item:getModData() return self.modData end
    function item:getFullType() return self.fullType end
    function item:hasTag(tag) return self.tags[tag.id] == true end
    function item:isOfWeaponCategory(category) return self.categories[category.id] == true end
    function item:isRanged() return self.ranged == true end
    function item:getDisplayName() return options.name or fullType:match("[^.]+$") end
    function item:getCategory() return options.category or (options.weapon and "Weapon" or "Item") end
    function item:getScriptItem()
        return { isCantEat = function() return options.cantEat == true end, getOpeningRecipe = function() end }
    end
    function item:isRequiresEquippedBothHands() return options.bothHandsOnly == true end
    function item:isTwoHandWeapon() return options.twoHand == true end
    return item
end

function instanceof(object, class)
    if class == "InventoryContainer" then return type(object) == "table" and object.bagItems ~= nil end
    if class == "HandWeapon" then return type(object) == "table" and object.weapon == true end
    if class == "IsoPlayer" then return type(object) == "table" and object.isPlayer == true end
    return false
end

local function Player(num)
    local p = { isPlayer = true, num = num, modData = {}, vars = {}, worn = {}, aiming = false, sneaking = false }
    function p:getPrimaryHandItem() return self.primary end
    function p:getSecondaryHandItem() return self.secondary end
    function p:isAiming() return self.aiming end
    function p:isSneaking() return self.sneaking end
    function p:getVehicle() return self.vehicle end
    function p:getModData() return self.modData end
    function p:setVariable(name, value) self.vars[name] = value end
    function p:getVariableBoolean(name) return self.vars[name] == true end
    function p:isDoShove() return self.shove == true end
    p.stats = { ENDURANCE = 1, FATIGUE = 0 }
    function p:getStats()
        local stats = self.stats
        return {
            get = function(_, stat) return stats[stat] end,
            add = function(_, stat, v) stats[stat] = stats[stat] + v end,
            remove = function(_, stat, v) stats[stat] = stats[stat] - v end,
        }
    end
    function p:isLocalPlayer() return true end
    function p:getPlayerNum() return self.num end
    p.banned = false
    function p:isBannedAttacking() return self.banned end
    function p:setBannedAttacking(on) self.banned = on == true end
    function p:getWornItems()
        local worn = self.worn
        return {
            size = function() return #worn end,
            get = function(_, i)
                local entry = worn[i + 1]
                return { getItem = function() return entry.item end,
                    getLocation = function() return { toString = function() return entry.location end } end }
            end,
        }
    end
    function p:wear(location, item) self.worn[#self.worn + 1] = { location = location, item = item } end
    function p:hold(primary, secondary) self.primary, self.secondary = primary, secondary end
    -- The inventory: a list of items; a bag is { bag = true, items = {...} }.
    p.carried = {}
    local function container(list)
        return { getItems = function()
            return { size = function() return #list end, get = function(_, i)
                local entry = list[i + 1]
                return entry
            end }
        end }
    end
    function p:getInventory() return container(self.carried) end
    function p:carry(...) for _, item in ipairs({ ... }) do self.carried[#self.carried + 1] = item end end
    p.container = container
    return p
end

-- tostring() on a body location goes through its toString, as Kahlua does for Java objects.
local realTostring = tostring
tostring = function(value)
    if type(value) == "table" and value.toString then return value.toString() end
    return realTostring(value)
end

-- Events and item scripts, for the check of accepted item types at game start.
-- Events: every Events.X.Add(fn) is kept, so tests can fire them (fire("OnGameStart", ...)).
Events = setmetatable({}, { __index = function(t, name)
    local event = { fns = {} }
    function event.Add(fn) event.fns[#event.fns + 1] = fn end
    rawset(t, name, event)
    return event
end })
local function fire(name, ...)
    for _, fn in ipairs(Events[name].fns) do fn(...) end
end
local knownScripts = { ["Base.Katana"] = true, ["Base.Crowbar"] = true, ["Base.Spear"] = true,
    ["Base.Pistol"] = true, ["MyMod.Wand"] = true }
getScriptManager = function()
    return { FindItem = function(_, key) return knownScripts[key] and {} or nil end }
end

local clock = 0
getTimestampMs = function() return clock end
CharacterStat = { ENDURANCE = "ENDURANCE", FATIGUE = "FATIGUE" }

local SF = require "StyleFramework/SF_API"
require "StyleFramework/SF_Attacks"
local Match = require "StyleFramework/SF_Match"

local katana = Item("Base.Katana", { weapon = true, twoHand = true, categories = { "base:longblade" } })
local spear = Item("Base.Spear", { weapon = true, categories = { "base:spear" } })
local pistol = Item("Base.Pistol", { weapon = true, ranged = true })
local crowbar = Item("Base.Crowbar", { weapon = true, tags = { "base:crowbar" } })
local wand = Item("MyMod.Wand", { tags = { "mymod:focus" } })
local ring = Item("Base.Ring_Right_RingFinger_Gold")

local function matches(match, player)
    local fn, problem = Match.compile(match)
    assert(fn, problem)
    return fn(player, SF.getLoadout(player))
end

-- Loadout ------------------------------------------------------------------------------------------------------

do
    local p = Player(0)
    local function grip(l)
        return (l.emptyHanded and "E" or "") .. (l.oneHanded and "1" or "") .. (l.twoHanded and "2" or "") ..
            (l.offHanded and "O" or "")
    end
    check(grip(SF.getLoadout(p)) == "E", "empty hands are emptyHanded only")
    p:hold(katana, katana)
    check(grip(SF.getLoadout(p)) == "2", "the same item in both hands is twoHanded only")
    p:hold(katana, nil)
    check(grip(SF.getLoadout(p)) == "1", "a main-hand item alone is oneHanded only")
    p:hold(katana, crowbar)
    check(grip(SF.getLoadout(p)) == "O", "two different items are offHanded, not oneHanded")
    p:hold(nil, crowbar)
    check(grip(SF.getLoadout(p)) == "O", "an off-hand item alone is offHanded only")
    -- The slots: both hands, or the two single hands.
    local function live(l)
        return (l.slots.both.live and "B" or "") .. (l.slots.primary.live and "P" or "") ..
            (l.slots.secondary.live and "S" or "")
    end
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

do
    local p = Player(0)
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

    p:hold(pistol, nil)
    check(matches({ primary = { ranged = true } }, p), "a pistol is ranged")
    check(not matches({ secondary = { types = { "Base.Pistol" } } }, p), "an empty hand meets no item spec")

    p:hold(crowbar, nil)
    check(matches({ primary = { tags = { "base:crowbar" } } }, p), "tags match")
    p:hold(wand, nil)
    check(matches({ primary = { tags = { "mymod:focus" } } }, p), "a mod's own tag matches")
    check(not matches({ primary = { categories = { "base:longblade" } } }, p), "a non-weapon has no categories")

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

do
    local function refused(match, why)
        local fn, problem = Match.compile(match)
        check(fn == nil and problem ~= nil, "refused: " .. why)
    end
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

    local function refusedStyle(def, why)
        check(not pcall(SF.registerStyle, def), "registerStyle refuses " .. why)
    end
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

-- Acceptance lists ---------------------------------------------------------------------------------------------

do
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

    -- Unknown types are warned about once the game starts (item scripts are loaded by then), once each.
    SF.acceptItems("late_style", { "Base.Missing", "Base.Missing" })
    local function warnings()
        local n = 0
        for _, line in ipairs(printed) do
            if line:find("no item Base.Missing", 1, true) then n = n + 1 end
        end
        return n
    end
    check(warnings() == 0, "no warning before the game starts")
    fire("OnGameStart")
    check(warnings() == 1, "an unknown type is warned about once at game start")
    local others = 0
    for _, line in ipairs(printed) do
        if line:find("no item ", 1, true) and not line:find("Base.Missing", 1, true) then others = others + 1 end
    end
    check(others == 0, "known types aren't warned about")
    SF.acceptItems("late_style", { "Base.Missing2" })
    local after = 0
    for _, line in ipairs(printed) do
        if line:find("no item Base.Missing2", 1, true) then after = after + 1 end
    end
    check(after == 1, "after game start, an unknown type is warned about at once")
end

-- Selection ----------------------------------------------------------------------------------------------------

local log = {}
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
local changes = {}
SF.onStyleChanged(function(_, slot, new, old)
    changes[#changes + 1] = slot .. ":" .. (old and old.id or "none") .. ">" .. (new and new.id or "none")
end)

local function active(p, slot)
    local s = SF.getActiveStyle(p, slot)
    return s and s.id or nil
end

do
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

do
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

do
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
    local function grips(entry)
        local out = {}
        for _, g in ipairs(entry.grips) do out[#out + 1] = g.slot .. (g.held and "*" or "") .. "=" .. #g.entries end
        return table.concat(out, ",")
    end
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

    local old = SF.gripsFor
    SF.gripsFor = function(item)
        if item and item:getFullType() == "Base.HandTorch" then return { "secondary" } end
        return old(item)
    end
    for _, e in ipairs(SF.catalogue(p)) do
        if e.key == "Base.HandTorch" then check(grips(e) == "secondary=0", "catalogue: a mod can replace gripsFor") end
    end
    SF.gripsFor = old
end

-- Attacks ------------------------------------------------------------------------------------------------------

do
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

    local function swing(opts)
        opts = opts or {}
        SF.attackSwing(p, spear)
        p.vars.AimFloorAnim = opts.floor == true
        p.shove = opts.shove == true
        clock = clock + 100
        SF.attackTick(p)
        clock = clock + 400
        SF.attackFinished(p, spear)
        p.vars.AimFloorAnim, p.shove = false, false
        return p.vars.SFMove
    end
    local before = p.vars.SFMove
    SF.attackSwing(p, spear)
    clock = clock + 100
    SF.attackTick(p)
    check(p.vars.SFMove == before, "SFMove doesn't change during a swing")
    clock = clock + 400
    SF.attackFinished(p, spear)
    check(p.vars.SFMove == "s2", "after a swing, the next move is ready at once")
    check(swing() == "s3" and swing() == "s1", "the chain runs through and starts over")
    check(table.concat(swings, ",") == "both:s1,both:s2,both:s3", "onSwing gets each counted swing")

    swing()
    clock = clock + 1500
    SF.attackTick(p)
    check(p.vars.SFMove == "s1", "no swing within the window: the chain starts over")
    swing()
    p.aiming = false
    SF.attackTick(p)
    check(p.vars.SFMove == "s1", "letting go of aim starts the chain over")
    p.aiming = true

    swing()
    check(swing({ floor = true }) == "s2", "a floor attack isn't counted")
    check(swing({ shove = true }) == "s2", "a shove isn't counted")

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
    clock = clock + 100
    SF.attackTick(p)
    SF.attackFinished(p, spear)
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.1)) < 1e-9, "heavy turned on mid-swing doesn't charge it")
    SF.setHeavyMode(p, false)

    -- An interrupted swing (never finishes) stops counting after a while.
    local was = p.vars.SFMove
    SF.attackSwing(p, spear)
    clock = clock + 6000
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

-- Heavy chains and the per-click gate ------------------------------------------------------------------------------

do
    local function refused(heavy, why)
        check(not pcall(SF.registerStyle, { id = "hc_bad", slot = "both", items = { "Base.Spear" },
            attacks = { combo = { "c1" }, heavy = heavy } }), "heavy refused: " .. why)
    end
    refused({ move = "h", combo = { "h1" } }, "move and combo together")
    refused({ combo = {} }, "an empty combo")
    refused({ combo = { "h 1" } }, "a move name with a space")
    refused({ endurance = 0.1 }, "neither move nor combo")
    refused({ combo = { "h1" }, endurance = 2 }, "a cost above 1")

    local swings = {}
    SF.registerStyle{ id = "hc_sledge", slot = "both", items = { "Base.Sledgehammer" },
        attacks = { combo = { "s1", "s2" }, window = 1.0,
            heavy = { combo = { "h1", "h2", "h3" }, endurance = 0.1, fatigue = 0.01 },
            onSwing = function(_, _, move) swings[#swings + 1] = move end } }
    local hammer = Item("Base.Sledgehammer", { weapon = true, twoHand = true })
    local p = Player(10)
    SF.initVariables(p)
    p:hold(hammer, hammer)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)

    -- A click: press, swing, finish. With continuous off, holding after it bans attacking until release.
    local function click()
        SF.attackInput(p, true, false)
        SF.attackSwing(p, hammer)
        clock = clock + 100
        SF.attackTick(p)
        clock = clock + 400
        SF.attackFinished(p, hammer)
    end
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "h1", "heavy chain: the first heavy is ready")
    local endurance, fatigue = p.stats.ENDURANCE, p.stats.FATIGUE
    click()
    check(p.vars.SFMove == "h2" and p.banned, "a click fires the first heavy; holding after it bans attacking")
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(p.banned and p.vars.SFMove == "h2", "held: the ban stays and the next heavy waits")
    SF.attackInput(p, false, false)
    check(not p.banned, "release lifts the ban")
    click()
    check(p.vars.SFMove == "h3", "the next click fires the next heavy")
    SF.attackInput(p, false, false)
    click()
    check(p.vars.SFMove == "h1", "the heavy chain runs through and starts over")
    check(table.concat(swings, ",") == "h1,h2,h3", "onSwing gets each heavy")
    check(math.abs(p.stats.ENDURANCE - (endurance - 0.3)) < 1e-9 and
        math.abs(p.stats.FATIGUE - (fatigue + 0.03)) < 1e-9, "every heavy swing costs its endurance and fatigue")
    SF.attackInput(p, false, false)

    -- The game's own ban is never cleared by us, and a ban we set is kept while the gate holds.
    p:setBannedAttacking(true) -- as a vanilla timed action would
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(p.banned, "a ban the game set stays while we gate too")
    SF.attackInput(p, false, false)
    check(p.banned, "release doesn't clear a ban the game set")
    p:setBannedAttacking(false)
    click()
    p:setBannedAttacking(false) -- as a vanilla UI page would, mid-gate
    SF.attackInput(p, true, false)
    check(p.banned, "while the gate holds, a ban we own is set again if the game clears it")
    SF.attackInput(p, false, false)
    check(not p.banned, "and lifted on release")

    -- Continuous on: held swings chain heavies, no ban.
    SF.attackInput(p, false, true)
    SF.attackInput(p, true, true)
    SF.attackSwing(p, hammer)
    clock = clock + 100
    SF.attackTick(p)
    clock = clock + 400
    SF.attackFinished(p, hammer)
    SF.attackInput(p, true, true)
    SF.attackTick(p)
    check(not p.banned and p.vars.SFMove == "h3", "continuous on: held swings chain heavies, no ban")
    SF.setHeavyMode(p, false)
    check(not p.banned and p.vars.SFMove == "s1", "heavy off: the ban lifts and the normal chain is ready")
    p:hold(nil, nil)
    SF.update(p)
end

-- Multiplayer relay ------------------------------------------------------------------------------------------------

do
    local Relay = require "StyleFramework/SF_Relay"
    check(Relay.clean({ primary = "a b" }) == nil, "relay: a malformed id is refused")
    check(Relay.clean({ move = string.rep("x", 65) }) == nil, "relay: an overlong value is refused")
    check(Relay.clean({ id = "7" }) == nil, "relay: a non-number id is refused")
    check(Relay.clean("nope") == nil, "relay: a non-table is refused")
    local c = Relay.clean({ both = "sf_dev_katana", move = "cut1", heavy = "yes" })
    check(c and c.primary == "" and c.heavy == false, "relay: missing fields are empty, heavy only true when true")

    -- One server and two clients, in one Lua state: the network calls are stubbed, and each side's handlers are
    -- loaded from the mod's own files.
    local lua = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/"
    local mode = "client"
    isClient = function() return mode == "client" end
    isServer = function() return mode == "server" end
    local toServer, toClients = {}, {}
    sendClientCommand = function(player, module, command, args)
        toServer[#toServer + 1] = { player = player, module = module, command = command, args = args }
    end
    sendServerCommand = function(a, b, c, d)
        if type(a) == "string" then
            toClients[#toClients + 1] = { module = a, command = b, args = c }
        else
            toClients[#toClients + 1] = { to = a, module = b, command = c, args = d }
        end
    end
    local byOnlineID = {}
    getPlayerByOnlineID = function(id) return byOnlineID[id] end
    dofile(lua .. "server/StyleFramework/SF_RelayServer.lua")
    dofile(lua .. "client/StyleFramework/SF_RelayClient.lua")

    local me = Player(9)
    function me:getOnlineID() return 42 end
    me:hold(spear, spear)
    me.aiming = true
    SF.update(me)
    SF.attackTick(me)
    fire("OnPlayerUpdate", me)
    check(#toServer == 1 and toServer[1].command == "state" and toServer[1].args.both == "atk_spear" and
        toServer[1].args.move == "s1", "relay: a local player's state goes to the server")
    fire("OnPlayerUpdate", me)
    check(#toServer == 1, "relay: an unchanged state isn't sent again")
    SF.setHeavyMode(me, true)
    fire("OnPlayerUpdate", me)
    check(#toServer == 2 and toServer[2].args.heavy == true and toServer[2].args.move == "big",
        "relay: a change is sent")

    -- The server stamps the sender's id and passes it on; ids claimed in the message are ignored.
    mode = "server"
    toServer[2].args.id = 999
    fire("OnClientCommand", toServer[2].module, toServer[2].command, me, toServer[2].args)
    check(#toClients == 1 and toClients[1].to == nil and toClients[1].args.id == 42,
        "relay: the server passes the state to every client, with the sender's own id")
    fire("OnClientCommand", Relay.MODULE, "state", me, { both = "bad id!" })
    check(#toClients == 1, "relay: the server drops a malformed state")

    -- Another client: the remote player gets the variables, and they're set again later.
    mode = "client"
    local other = Player(10)
    function other:isLocalPlayer() return false end
    byOnlineID[42] = other
    fire("OnServerCommand", toClients[1].module, toClients[1].command, toClients[1].args)
    check(other.vars.SFBothStyle == "atk_spear" and other.vars.SFMove == "big" and other.vars.SFHeavy == true and
        other.vars.SFActive == true and other.vars.SFPrimaryStyle == "", "relay: the remote player's variables")
    other.vars.SFMove = "lost"
    for _ = 1, 30 do fire("OnTick") end
    check(other.vars.SFMove == "big", "relay: remote states are set again every 30 ticks")
    byOnlineID[42] = me
    me.vars.SFMove = "mine"
    fire("OnServerCommand", toClients[1].module, toClients[1].command, toClients[1].args)
    check(me.vars.SFMove == "mine", "relay: a local player's own variables are never overwritten")

    -- A client joining says hello, and gets every state the server holds, just for it.
    local joiner = Player(11)
    fire("OnCreatePlayer", 0, joiner)
    check(toServer[#toServer].command == "hello", "relay: a new local player says hello")
    mode = "server"
    local before = #toClients
    fire("OnClientCommand", Relay.MODULE, "hello", joiner, {})
    check(#toClients == before + 1 and toClients[#toClients].to == joiner and toClients[#toClients].args.id == 42,
        "relay: hello is answered with every state, to that client only")
    local sender = Player(3)
    function sender:isLocalPlayer() return false end
    function sender:getOnlineID() return 77 end
    check(not SF.isHeavyMode(sender), "relay: a remote player isn't heavy before any state")
    fire("OnClientCommand", Relay.MODULE, "state", sender, { both = "", primary = "", secondary = "", move = "",
        heavy = true, primaryLayer = "", secondaryLayer = "", bothLayer = "" })
    check(SF.isHeavyMode(sender), "relay: the server's copy of the sender gets its state, so it knows heavy mode")

    -- Single player: nothing is sent, and the server side does nothing.
    mode = "single"
    local count = #toServer
    SF.setHeavyMode(me, false)
    fire("OnPlayerUpdate", me)
    check(#toServer == count, "relay: single player sends nothing")
    local clients = #toClients
    fire("OnClientCommand", Relay.MODULE, "state", me, { both = "x" })
    check(#toClients == clients, "relay: the server side does nothing outside a server")
    me:hold(nil, nil)
    SF.update(me)
end

-- Failing styles -----------------------------------------------------------------------------------------------

do
    SF.registerStyle{ id = "broken", slot = "both", items = { "empty" }, priority = 50,
        matches = function() error("boom") end }
    local p = Player(3)
    p:hold(nil, nil)
    SF.update(p)
    check(active(p, "both") == "fists", "a style whose matches fails is passed over")
    SF.refresh(p)
    local reports = 0
    for _, line in ipairs(printed) do
        if line:find("broken: matches failed", 1, true) then reports = reports + 1 end
    end
    check(reports == 1, "a failure is reported once")
end

do
    local warnings = 0
    for _, line in ipairs(printed) do
        if line:find("unknown weapon category mymod:nothing", 1, true) then warnings = warnings + 1 end
    end
    check(warnings == 1, "an unknown category is warned about once")
end

-- Moves and chains of the player's own (SF_Moves.lua, SF_MoveLibrary.lua) -------------------------------------

do
    require "StyleFramework/SF_MoveLibrary"
    local media = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/"
    local library = SF.getMoves()
    check(#library == 24, "the library has the game's 24 swings (" .. #library .. ")")
    -- Each library move has its node: needing SFMove = its id, naming its clip, with the hit check.
    local nodes = 0
    for _, move in ipairs(library) do
        for line in io.popen('grep -l "<m_Value>' .. move.id .. '</m_Value>" "' .. media .. 'AnimSets/player/melee/library/"*.xml'):lines() do
            local text = io.open(line):read("*a")
            if text:find("<m_AnimName>" .. move.clip .. "</m_AnimName>", 1, true) and text:find("AttackCollisionCheck", 1, true)
                and text:find("<m_ConditionPriority>10</m_ConditionPriority>", 1, true)
                and not text:find("SFBothStyle", 1, true) and not text:find("SFPrimaryStyle", 1, true) then
                nodes = nodes + 1
            end
        end
    end
    check(nodes == #library, "every library move has its own node, needing only SFMove, with the condition priority that beats the game's " ..
        "swings (" .. nodes .. ")")

    check(not pcall(SF.registerMove, { id = "nodot" }), "a move id needs a mod prefix and a dot")
    check(not pcall(SF.registerMove, { id = "sf.2h_side" }), "a move id can't be registered twice")
    check(not pcall(SF.registerMove, { id = "my mod.cut" }), "a move id is letters, digits, _ . -")
    SF.registerMove{ id = "mymod.spin", name = "Spin", group = "My mod" }
    check(SF.getMove("mymod.spin").name == "Spin" and SF.getMoves()[25].id == "mymod.spin", "other mods add moves")

    local pipe = Item("Base.Pipe", { name = "Pipe" })
    SF.registerStyle{ id = "chain_pipe", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "p1", "p2", "p3" }, heavy = { move = "pbig" } } }
    SF.registerStyle{ id = "chain_fixed", slot = "both", items = { "Base.Pipe" }, priority = -1,
        attacks = { combo = { "f1" }, customChain = false } }
    SF.registerStyle{ id = "chain_none", slot = "secondary", items = { "Base.Pipe" } }
    check(not pcall(SF.registerStyle, { id = "chain_bad", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "x" }, customChain = "yes" } }), "customChain must be a boolean")
    check(not pcall(SF.registerStyle, { id = "chain_bad", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "x" }, clips = { x = 3 } } }), "attacks.clips must name clips")
    check(SF.canCustomizeChain("chain_pipe") and not SF.canCustomizeChain("chain_fixed")
        and not SF.canCustomizeChain("chain_none") and not SF.canCustomizeChain("nope"),
        "a chain may be built for a style with attacks, unless it says customChain = false")
    local offered = SF.chainMoves("chain_pipe")
    check(#offered == 25 + 3 and offered[1].id == "sf.1h_side" and offered[26].id == "p1" and offered[26].own,
        "a chain may use the library, then the style's own moves")
    check(offered[1].clip == "Bob_Attack1Hand01_Hit" and offered[26].clip == nil,
        "each offered move carries its clip, for the preview")

    local p = Player(31)
    check(not pcall(SF.setChain, p, "chain_pipe", { "sf.2h_side", "p1", "p2" }), "a chain is exactly four moves")
    check(not pcall(SF.setChain, p, "chain_pipe", { "sf.2h_side", "p1", "p2", "f1" }),
        "a chain can't use another style's own moves")
    check(not pcall(SF.setChain, p, "chain_fixed", { "f1", "f1", "f1", "f1" }), "nor be set for a fixed style")
    check(SF.getChain(p, "chain_pipe") == nil, "no chain until one is set")

    SF.initVariables(p)
    p:hold(pipe, pipe)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
    check(p.vars.SFMove == "p1", "without a chain, the style's own combo")
    local chain = { "sf.2h_side", "sf.2h_overhead", "p2", "mymod.spin" }
    SF.setChain(p, "chain_pipe", chain)
    chain[1] = "changed"
    check(SF.getChain(p, "chain_pipe")[1] == "sf.2h_side", "the chain is copied, not kept by reference")
    check(p:getModData().StyleFramework.chains.chain_pipe[4] == "mymod.spin", "it's kept in the player's modData")
    SF.attackTick(p)
    local function swing()
        SF.attackSwing(p, pipe)
        clock = clock + 100
        SF.attackTick(p)
        clock = clock + 400
        SF.attackFinished(p, pipe)
        return p.vars.SFMove
    end
    local seen = { p.vars.SFMove }
    for _ = 1, 4 do seen[#seen + 1] = swing() end
    check(table.concat(seen, ",") == "sf.2h_side,sf.2h_overhead,p2,mymod.spin,sf.2h_side",
        "the swings go through the four moves of the chain, then start over (" .. table.concat(seen, ",") .. ")")
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "pbig", "the heavy attack is still the style's own")
    SF.setHeavyMode(p, false)
    check(p.vars.SFMove == "sf.2h_side", "and heavy off goes back to the chain's start")

    -- A move that isn't loaded (its mod removed): the chain is kept, the style's own combo plays.
    p:getModData().StyleFramework.chains.chain_pipe[2] = "gone.move"
    SF.attackTick(p)
    check(p.vars.SFMove == "p1" and SF.getChain(p, "chain_pipe")[2] == "gone.move",
        "a chain with a move not loaded is kept but unused")
    SF.setChain(p, "chain_pipe", nil)
    check(SF.getChain(p, "chain_pipe") == nil and #SF.getCombo(p, SF.getStyle("chain_pipe")) == 3,
        "clearing the chain goes back to the style's own")

    -- Nothing new over the network: a library move is a move id the relay already passes.
    local Relay = require "StyleFramework/SF_Relay"
    local cleaned = Relay.clean({ primary = "", secondary = "", both = "chain_pipe", move = "sf.2h_uppercut_power" })
    check(cleaned and cleaned.move == "sf.2h_uppercut_power", "the relay passes a library move's id")
    p:hold(nil, nil)
    SF.update(p)
end

-- The Styles page, against stubbed UI classes: builds, refreshes, draws every row and detail, and clicks each
-- button. It can't show the page looks right, only that none of its code paths fail.
do
    package.path = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/?.lua;" .. package.path
    package.preload["ISUI/ISPanelJoypad"] = function() end
    package.preload["ISUI/ISScrollingListBox"] = function() end
    package.preload["ISUI/ISButton"] = function() end
    package.preload["Vehicles/ISUI/ISUI3DScene"] = function() end
    UIFont = { Small = "small" }
    getTextManager = function()
        return {
            getFontHeight = function() return 16 end,
            MeasureStringX = function(_, _, text) return #text * 7 end,
            -- Wraps at 7 px a character, like MeasureStringX, so long lines come back split.
            WrapText = function(_, _, text, width)
                local per, out, line = math.floor(width / 7), {}, ""
                for word in text:gmatch("%S+") do
                    if line ~= "" and #line + 1 + #word > per then
                        out[#out + 1] = line
                        line = word
                    else
                        line = line == "" and word or (line .. " " .. word)
                    end
                end
                out[#out + 1] = line
                return table.concat(out, "\n")
            end,
        }
    end
    getText = function(key, a, b) return key .. (a and (" " .. tostring(a)) or "") .. (b and (" " .. tostring(b)) or "") end
    getTextOrNull = function(key) return key:find("^UI_") and ("T:" .. key) or nil end
    local drawn = {}
    local function Element(x, y, w, h)
        local e = { x = x, y = y, width = w, height = h, children = {} }
        function e:instantiate() end
        function e:addChild(child) self.children[#self.children + 1] = child; child.parent = self end
        function e:setHeight(v) self.height = v end
        function e:setWidth(v) self.width = v end
        function e:getWidth() return self.width end
        function e:drawText(text) drawn[#drawn + 1] = text end
        function e:drawTextCentre(text) drawn[#drawn + 1] = text end
        function e:drawRectBorder() end
        function e:drawSelection() end
        function e:drawMouseOverHighlight() end
        function e:isMouseOver() return false end
        function e:isMouseOverScrollBar() return false end
        function e:isVScrollBarVisible() return false end
        function e:setWidthAndParentWidth(v) self.width = v end
        function e:setHeightAndParentHeight(v) self.height = v end
        return e
    end
    ISPanelJoypad = {}
    function ISPanelJoypad:derive(_)
        local class = {}
        setmetatable(class, { __index = ISPanelJoypad })
        class.__index = class
        return class
    end
    function ISPanelJoypad.new(class, x, y, w, h)
        local o = Element(x, y, w, h)
        return setmetatable(o, { __index = function(t, k) return rawget(class, k) or ISPanelJoypad[k] end })
    end
    for _, name in ipairs({ "createChildren", "prerender", "render", "initialise" }) do
        ISPanelJoypad[name] = function() end
    end
    ISScrollingListBox = {
        new = function(_, x, y, w, h)
            local l = Element(x, y, w, h)
            l.items, l.count, l.selected, l.yscroll = {}, 0, -1, 0
            function l:initialise() end
            function l:clear() self.items, self.count = {}, 0 end
            function l:addItem(text, item)
                local i = { text = text, item = item, itemindex = self.count + 1, height = 24 }
                self.items[#self.items + 1] = i
                self.count = self.count + 1
                return i
            end
            function l:getYScroll() return self.yscroll end
            function l:setYScroll(v) self.yscroll = v end
            function l:setOnMouseDownFunction(target, fn) self.target, self.onmousedown = target, fn end
            return l
        end,
    }
    -- The game's 3D scene: the commands it was sent, by name (the last arguments of each).
    ISUI3DScene = {}
    function ISUI3DScene:derive(_)
        local class = {}
        setmetatable(class, { __index = ISUI3DScene })
        class.__index = class
        return class
    end
    function ISUI3DScene.new(class, x, y, w, h)
        local o = Element(x, y, w, h)
        o.sent, o.calls = {}, {}
        local function record(name, ...)
            o.sent[name] = { ... }
            o.calls[#o.calls + 1] = name
        end
        o.javaObject = {}
        for n = 0, 6 do
            o.javaObject["fromLua" .. n] = function(_, name, ...) record(name, ...) end
        end
        return setmetatable(o, { __index = function(t, k) return rawget(class, k) or ISUI3DScene[k] end })
    end
    function ISUI3DScene:initialise() end
    function ISUI3DScene:setView(v) self.view = v end
    ISButton = {
        new = function(_, x, y, w, h, title, target, onclick)
            local b = Element(x, y, w, h)
            b.title, b.target, b.onclick, b.enabled = title, target, onclick, true
            function b:initialise() end
            function b:setEnable(v) self.enabled = v end
            function b:setTitle(v) self.title = v end
            function b:setTooltip(v) self.tooltip = v end
            function b:click() if self.enabled then self.onclick(self.target) end end
            return b
        end,
    }
    local p = Player(0)
    function p:isDead() return false end
    local torch = Item("Base.HandTorch", { name = "Flashlight" })
    p:carry(katana, crowbar, torch, Item("Base.Rock"))
    p:hold(katana, nil)
    getSpecificPlayer = function() return p end
    SF.update(p)

    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 0)
    page:initialise()
    page:createChildren()
    local function rows()
        local out = {}
        for _, row in ipairs(page.list.items) do
            local r = row.item
            out[#out + 1] = r.item and ("I:" .. r.item.entry.key .. (r.item.expanded and "+" or "-")) or
                r.style and ("S:" .. r.style.style.id) or r.grip and ("G:" .. r.grip.slot) or "?"
        end
        return table.concat(out, " ")
    end
    check(rows():find("^I:Base.Katana%+ G:primary S:blade S:blade_alt G:secondary %? G:both S:blade2h " ..
        "S:blade2h_alt I:empty%- I:Base.Crowbar%- I:Base.HandTorch%- I:Base.Rock%-$") ~= nil, "page: held item expanded first, then empty hands, then carried ("
        .. rows() .. ")")
    check(page.list.items[5].item.grip and page.list.items[6].text == "UI_SF_BaseGame",
        "page: a grip with no learned style says base game")
    check(not rows():find("secret", 1, true), "page: unlearned styles aren't listed")
    check(page:holdingText():find("UI_SF_Slot_primary: Katana", 1, true) ~= nil and
        page:holdingText():find("UI_SF_Slot_both", 1, true) == nil, "page: the holding line names the live slots")
    check(page:selectedRow() ~= nil and page:selectedRow().active, "page: starts on the style in use")

    local function find(pattern)
        for i, row in ipairs(page.list.items) do
            local r = row.item
            local label = r.item and ("I:" .. r.item.entry.key) or r.style and (r.entry.key .. "/" .. r.grip.slot ..
                "/" .. r.style.style.id) or r.grip and ("G:" .. r.grip.slot) or ""
            if label == pattern then return i, row end
        end
    end
    local function click(pattern)
        local i, row = find(pattern)
        if not i then return false end
        page.list.selected = i
        page:onSelect(row.item)
        return true
    end

    -- Expand / collapse.
    check(click("I:Base.Crowbar") and rows():find("I:Base.Crowbar%+ G:primary %? G:secondary S:crowbar_off S:off_aiming I:Base.HandTorch") ~= nil,
        "page: clicking an item expands it")
    check(page:selectedRow() ~= nil, "page: clicking an item keeps the selected style")
    click("I:Base.Crowbar")
    check(rows():find("I:Base.Crowbar%- I:Base.HandTorch") ~= nil, "page: clicking it again collapses it")
    click("I:Base.Katana")
    check(rows():find("^I:Base.Katana%- I:empty") ~= nil, "page: a held item can be collapsed too")
    click("I:Base.Katana")

    local ok, problem = pcall(function()
        for _, row in ipairs(page.list.items) do
            SFStylePage.drawRow(page.list, 0, row, false)
            if row.item.style then
                page.list.selected = row.itemindex
                page:render()
            end
        end
    end)
    check(ok, "page: every row and its details draw (" .. tostring(problem) .. ")")
    local widest, most = 0, 0
    for _, row in ipairs(page.list.items) do
        if row.item.style then
            local lines = page:detailLines(row.item.style, row.item.grip, row.item.entry)
            most = math.max(most, #lines)
            for _, line in ipairs(lines) do widest = math.max(widest, #line.text * 7) end
        end
    end
    check(widest <= 440 and most <= 4, "page: detail lines wrap to the page (" .. widest .. " px, " .. most .. " lines)")

    -- Picks, in hand and not.
    SF.forget(p, "primary", "Base.Katana")
    page:refresh(true)
    check(click("Base.Katana/primary/blade_alt"), "page: blade_alt is listed for the katana in the main hand")
    check(page.enableButton.enabled and page.disableButton.enabled, "page: an unpicked style offers both buttons")
    page.enableButton:click()
    check(active(p, "primary") == "blade_alt" and SF.getPick(p, "primary") == "blade_alt",
        "page: Enable picks it for the katana in the main hand")
    check(not page.enableButton.enabled, "page: after Enable, Enable has nothing left to do")
    click("Base.Katana/both/blade2h")
    page.enableButton:click()
    check(SF.getPick(p, "both", "Base.Katana") == "blade2h" and active(p, "primary") == "blade_alt",
        "page: Enable for a grip not in use picks it for later, without changing what's in use")
    click("I:Base.Crowbar")
    check(click("Base.Crowbar/secondary/off_aiming"), "page: a carried item's styles can be picked")
    page.enableButton:click()
    check(SF.getPick(p, "secondary", "Base.Crowbar") == "off_aiming", "page: picked for the crowbar in the off hand")

    click("Base.Katana/primary/blade_alt")
    page.disableButton:click()
    check(not SF.isEnabled(p, "blade_alt") and active(p, "primary") == "blade", "page: Disable falls back")
    check(page.enableButton.enabled and not page.disableButton.enabled, "page: a disabled style offers only Enable")
    click("Base.Katana/primary/blade")
    page.disableButton:click()
    check(active(p, "primary") == nil, "page: every style disabled leaves the base game")
    page.enableButton:click()
    click("Base.Katana/primary/blade_alt")
    page.enableButton:click()
    check(active(p, "primary") == "blade_alt", "page: Enable on a disabled style turns it on and picks it")

    -- Chain: offered for a style with attacks; the editor builds one and the details show it.
    SF.registerStyle{ id = "page_chain", slot = "both", items = { "Base.Katana" }, name = "Chain style",
        attacks = { combo = { "c1", "c2" }, clips = { c2 = "Bob_AttackBat03_Hit" } } }
    function ISPanelJoypad:addToUIManager() self.shown = true end
    function ISPanelJoypad:removeFromUIManager() self.shown = false end
    function ISPanelJoypad:setVisible(v) self.visible = v end
    getCore = function() return { getScreenWidth = function() return 1920 end } end
    function katana:getStaticModel() return "Katana" end
    function katana:getModule() return "Base" end
    function p:isFemale() return false end
    local scripts = getScriptManager
    getScriptManager = function()
        local m = scripts()
        function m:getModelScript(name) return name == "Base.Katana" and {} or nil end
        return m
    end
    page:refresh(true)
    check(click("Base.Katana/both/blade2h") and not page.chainButton.enabled, "page: no Chain for a style without attacks")
    check(click("Base.Katana/both/page_chain") and page.chainButton.enabled, "page: Chain for a style with attacks")
    local chainLine
    for _, line in ipairs(page:detailLines(page:selectedRow())) do
        if line.text:find("UI_SF_Detail_Chain", 1, true) then chainLine = line.text end
    end
    check(chainLine == "UI_SF_Detail_ChainStyle c1 > c2", "page: the details show the style's own chain (" .. tostring(chainLine) .. ")")
    page.chainButton:click()
    local SFChainEditor = require "StyleFramework/SF_ChainEditor"
    local editor = SFChainEditor.instance
    check(editor and editor.shown and editor.styleId == "page_chain", "page: Chain opens the editor for the style")
    editor:createChildren()
    check(editor.slotButtons[1].title == "> UI_SF_ChainSwing 1 c1 (Chain style)" and editor.chain[3] == "c1"
        and editor.chain[4] == "c2", "editor: starts from the style's own combo, repeated to four swings (" ..
        editor.slotButtons[1].title .. ")")
    local function pick(id)
        for _, row in ipairs(editor.list.items) do
            if row.item.move and row.item.move.id == id then editor:onPick(row.item) return true end
        end
        return false
    end
    local headings = 0
    for _, row in ipairs(editor.list.items) do if row.item.heading then headings = headings + 1 end end
    check(headings == 7, "editor: the moves are listed under their groups (the five of the library, the test mod's), the style's own last (" .. headings .. ")")
    check(pick("sf.2h_overhead") and editor.chain[1] == "sf.2h_overhead" and editor.slot == 2,
        "editor: a move goes in the selected swing, and the next swing is selected")
    editor:onSlot(editor.slotButtons[4])
    check(pick("sf.spear_lunge") and editor.chain[4] == "sf.spear_lunge" and editor.slot == 1, "editor: any swing can be picked")
    editor:onPick({ heading = true })
    check(editor.slot == 1, "editor: a heading does nothing")

    -- The preview: a mannequin of the player's sex holding the katana they hold, looping the clip of the move
    -- just picked (or of the swing clicked); a style's own move previews by its attacks.clips.
    local preview = editor.preview
    check(preview.sent.createCharacter and preview.sent.setCharacterAnimSet[2] == "player-editor"
        and preview.sent.setCharacterState[2] == "runtime" and preview.sent.setCharacterFemale[2] == false,
        "preview: a mannequin of the player's sex, in the editor AnimSet that loops a clip")
    check(preview.held.primary == "Base.Katana" and preview.sent.createModel[2] == "Base.Katana"
        and preview.sent.setObjectParent[4] == "Bip01_Prop1" and preview.sent.setModelWeaponRotationHack[2] == true
        and preview.held.secondary == nil, "preview: the katana in hand, on the main hand's bone, turned as held")
    check(preview.sent.setCharacterAnimationClip[2] == "Bob_AttackSpear01_CritHit" and preview.clip
        == "Bob_AttackSpear01_CritHit" and editor.previewMove == "sf.spear_lunge",
        "preview: loops the clip of the move just picked")
    editor:onSlot(editor.slotButtons[2])
    check(preview.clip == "Bob_AttackBat03_Hit" and editor.slot == 2,
        "preview: clicking a swing shows its move, a style's own by its attacks.clips")
    editor:onSlot(editor.slotButtons[3])
    check(preview.clip == nil and preview.sent.setCharacterAnimationClip[2] == "Bob_Idle",
        "preview: a move without a clip: the mannequin stands")
    check(preview.dressed == false, "preview: without the Preview mod's Java, the mannequin")
    local dressedWith
    StyleFrameworkPreview = { dress = function(scene, id, character)
        dressedWith = { scene, id, character }
        return true
    end }
    preview:setup(p)
    check(preview.dressed and dressedWith[1] == preview.javaObject and dressedWith[2] == "sfPreviewCharacter"
        and dressedWith[3] == p, "preview: with it, the scene's character is dressed as the player")
    StyleFrameworkPreview = { dress = function() error("boom") end }
    preview:setup(p)
    check(preview.dressed == false, "preview: a failing helper leaves the mannequin, without an error")
    StyleFrameworkPreview = nil
    editor:onSlot(editor.slotButtons[1])
    local okDraw, drawProblem = pcall(function()
        for _, row in ipairs(editor.list.items) do SFChainEditor.drawRow(editor.list, 0, row, false) end
        editor:render()
    end)
    check(okDraw, "editor: rows and title draw (" .. tostring(drawProblem) .. ")")
    editor.saveButton:click()
    local saved = SF.getChain(p, "page_chain")
    check(saved and table.concat(saved, ",") == "sf.2h_overhead,c2,c1,sf.spear_lunge" and SFChainEditor.instance == nil
        and not editor.shown, "editor: Save keeps the chain and closes")
    chainLine = nil
    for _, line in ipairs(page:detailLines(page:selectedRow())) do
        if line.text:find("UI_SF_Detail_Chain", 1, true) then chainLine = line.text end
    end
    check(chainLine and chainLine:find("^UI_SF_Detail_ChainOwn T:UI_SF_Move_TwoHandOverhead > c2") ~= nil,
        "page: the details show the player's chain (" .. tostring(chainLine) .. ")")
    page.chainButton:click()
    SFChainEditor.instance:createChildren()
    check(SFChainEditor.instance.chain[1] == "sf.2h_overhead", "editor: reopened, it starts from the saved chain")
    SFChainEditor.instance.cancelButton:click()
    check(SF.getChain(p, "page_chain") ~= nil and SFChainEditor.instance == nil, "editor: Cancel changes nothing")
    page.chainButton:click()
    SFChainEditor.instance:createChildren()
    SFChainEditor.instance.ownButton:click()
    check(SF.getChain(p, "page_chain") == nil, "editor: Style's own forgets the chain")
    SF.setEnabled(p, "page_chain", false)

    -- A carried item that's no longer carried drops out.
    p.carried = { katana }
    page:refresh(false)
    check(not rows():find("Crowbar", 1, true), "page: an item no longer carried drops out")

    local ok2, problem2 = pcall(function() page:prerender() page:render() end)
    check(ok2, "page: prerender and render run (" .. tostring(problem2) .. ")")
    p.carried = {}
    page:refresh(true)
    check(rows():find("I:empty", 1, true) ~= nil, "page: empty hands stay listed with nothing carried")
    p:hold(nil, nil)
    SF.update(p)
end

-- Tags, layers and effects ------------------------------------------------------------------------------------

do
    require "StyleFramework/SF_Layers"
    require "StyleFramework/SF_Effects"
    local Effects = SF._Effects
    local mode = "single"
    isClient = function() return mode == "client" end
    isServer = function() return mode == "server" end
    local toServer, toClients, synced = {}, {}, {}
    sendClientCommand = function(player, module, command, args)
        toServer[#toServer + 1] = { player = player, module = module, command = command, args = args }
    end
    sendServerCommand = function(a, b, c, d)
        if type(a) == "string" then
            toClients[#toClients + 1] = { module = a, command = b, args = c }
        else
            toClients[#toClients + 1] = { to = a, module = b, command = c, args = d }
        end
    end
    syncItemModData = function(player, item) synced[#synced + 1] = item end
    local oldInstanceof = instanceof
    instanceof = function(object, class)
        if class == "IsoZombie" then return type(object) == "table" and object.isZombie == true end
        return oldInstanceof(object, class)
    end
    local zombies = {}
    getCell = function()
        return { getZombieList = function()
            return { size = function() return #zombies end, get = function(_, i) return zombies[i + 1] end }
        end }
    end
    local function Zombie(id, x, y)
        local z = { isZombie = true, onlineID = id, x = x, y = y, z = 0 }
        function z:getOnlineID() return self.onlineID end
        function z:getX() return self.x end
        function z:getY() return self.y end
        function z:getZ() return self.z end
        function z:isDead() return false end
        zombies[#zombies + 1] = z
        return z
    end
    local function place(p, x, y, onlineID)
        p.x, p.y = x, y
        function p:getX() return self.x end
        function p:getY() return self.y end
        function p:getZ() return 0 end
        function p:isDead() return false end
        function p:getOnlineID() return onlineID end
        function p:getInventory()
            local c = self.container(self.carried)
            local carried = self.carried
            c.getItemWithIDRecursiv = function(_, id)
                for _, it in ipairs(carried) do if it:getID() == id then return it end end
            end
            return c
        end
    end

    -- Tags.
    check(not pcall(SF.registerTag, "bad tag", { test = function() return true end }), "tags: a bad id is refused")
    check(not pcall(SF.registerTag, "sft:focus", {}), "tags: a tag needs a test")
    SF.registerTag("sft:focus", { test = function(item) return item:getModData().focus == true end,
        label = "Focus" })
    check(not pcall(SF.registerTag, "sft:focus", { test = function() end }), "tags: ids are unique")
    SF.registerTag("sft:broken", { test = function() error("boom") end })
    local focus = Item("Base.Katana", { weapon = true, twoHand = true, categories = { "base:longblade" } })
    focus.modData.focus = true
    local plain = Item("Base.Katana", { weapon = true, twoHand = true, categories = { "base:longblade" } })
    printed = {}
    check(SF.hasTag(focus, "sft:focus") and not SF.hasTag(plain, "sft:focus"), "tags: the test decides")
    check(table.concat(SF.getItemTags(focus), ",") == "sft:focus", "tags: an item's tags")
    SF.getItemTags(focus)
    local reports = 0
    for _, line in ipairs(printed) do if line:find("sft:broken", 1, true) then reports = reports + 1 end end
    check(reports == 1, "tags: a failing test counts as no, reported once")

    -- Layers.
    check(not pcall(SF.registerLayer, { id = "x", items = { "katana" } }), "layers: items must be types or tags")
    check(not pcall(SF.registerLayer, { id = "x", items = { "tag:sft:focus" }, onHit = 1 }),
        "layers: onHit must be a function")
    check(not pcall(SF.registerLayer, { id = "bad id", items = { "tag:sft:focus" } }), "layers: a bad id is refused")
    SF.acceptLayerItems("sft_fire", { "Base.Crowbar" })
    local hits = {}
    SF.registerLayer{ id = "sft_fire", items = { "tag:sft:focus" }, name = "Fire",
        onHit = function(character, target, info) hits[#hits + 1] = { target = target, info = info } end }
    local learned = false
    SF.registerLayer{ id = "sft_secret", items = { "tag:sft:focus" }, known = function() return learned end }
    check(SF.layerAccepts("sft_fire", focus) and not SF.layerAccepts("sft_fire", plain),
        "layers: a tag accepts the tagged item only")
    check(SF.layerAccepts("sft_fire", crowbar), "layers: items accepted before the layer registered count")

    local p = Player(20)
    place(p, 10, 10, 77)
    p:carry(focus, plain)
    check(not SF.assignLayer(p, plain, "sft_fire"), "layers: can't go on an item it doesn't accept")
    check(not SF.assignLayer(p, focus, "sft_secret"), "layers: can't assign one the player doesn't know")
    check(not SF.assignLayer(p, focus, "nope"), "layers: can't assign an unknown layer")
    check(SF.assignLayer(p, focus, "sft_fire") and focus.modData.SFLayer == "sft_fire" and
        SF.getItemLayer(focus, p).id == "sft_fire", "layers: assigned, and stored on the item")
    focus.modData.focus = false
    check(SF.getItemLayer(focus, p) == nil and SF.getAssignedLayerId(focus) == "sft_fire",
        "layers: an item that loses its tag keeps the assignment, but the layer doesn't apply")
    focus.modData.focus = true

    -- Variables and hits.
    p:hold(focus, focus)
    SF.update(p)
    SF.layerTick(p)
    check(p.vars.SFBothLayer == "sft_fire", "layers: SFBothLayer names the held item's layer")
    local zombie = Zombie(5, 11, 10)
    SF.layerHit(p, zombie, focus, 0.5)
    check(#hits == 0, "layers: onHit waits until the game has finished the hit")
    SF.runLayerHits()
    hits = {}
    SF.layerHit(p, zombie, focus, 0.5)
    SF.runLayerHits()
    check(#hits == 1 and hits[1].target == zombie and hits[1].info.slot == "both" and hits[1].info.damage == 0.5
        and hits[1].info.heavy == false, "layers: a hit with the item runs onHit, on the next tick")
    SF.setHeavyMode(p, true)
    hits = {}
    SF.layerHit(p, zombie, focus, 0.5)
    SF.runLayerHits()
    SF.setHeavyMode(p, false)
    check(#hits == 1 and hits[1].info.heavy == true, "layers: a hit with heavy attacks on says so")
    p.shove = true
    SF.layerHit(p, zombie, focus, 0)
    SF.runLayerHits()
    p.shove = false
    SF.layerHit(p, zombie, plain, 0.5)
    SF.runLayerHits()
    check(#hits == 1, "layers: a shove, or a hit with another item, runs nothing")
    p:hold(plain, plain)
    SF.update(p)
    SF.layerTick(p)
    check(p.vars.SFBothLayer == "", "layers: an item without one clears it")

    -- The catalogue: a layered item is its own entry.
    p:hold(focus, focus)
    SF.update(p)
    local list = SF.catalogue(p)
    local focusEntry, plainEntry
    for _, e in ipairs(list) do
        if e.id == "Base.Katana#" .. focus:getID() then focusEntry = e end
        if e.id == "Base.Katana" then plainEntry = e end
    end
    check(focusEntry and focusEntry.key == "Base.Katana" and focusEntry.name == "Katana (Focus)" and
        focusEntry.layers and focusEntry.layers.assigned == "sft_fire", "catalogue: a focus has its own entry")
    check(focusEntry and focusEntry.held.both and plainEntry and not plainEntry.held.both and
        plainEntry.layers == nil, "catalogue: only the focus itself counts as held")
    local names = {}
    for _, e in ipairs(focusEntry.layers.entries) do names[#names + 1] = e.layer.id .. (e.known and "+" or "-") end
    check(table.concat(names, ",") == "sft_fire+,sft_secret-", "catalogue: the layers for it, known or not")
    p:hold(plain, plain)
    SF.update(p)
    for _, e in ipairs(SF.catalogue(p)) do
        if e.id == "Base.Katana#" .. focus:getID() then
            check(not e.held.both, "catalogue: holding another katana doesn't make the focus held")
        end
    end
    p:hold(focus, focus)
    SF.update(p)

    -- Effects.
    check(not pcall(SF.registerEffect, "x", { server = function() end }), "effects: range is required")
    local ran = {}
    SF.registerEffect("sft:burn", { range = 3,
        server = function(caster, target, point, data) ran[#ran + 1] = "server:" .. tostring(data.power) end,
        show = function(caster, target, point, data) ran[#ran + 1] = "show" end })
    check(SF.runEffect(p, "sft:burn", zombie, { power = 2 }) and table.concat(ran, ",") == "server:2,show",
        "effects: single player runs server, then show")
    local far = Zombie(6, 30, 10)
    check(not SF.runEffect(p, "sft:burn", far) and #ran == 2, "effects: out of range is refused")
    check(not SF.runEffect(p, "sft:burn", zombie, { nested = {} }), "effects: data must be flat")

    -- Multiplayer: the client shows it and sends it; the server checks it, runs it, and passes it on.
    mode = "client"
    ran = {}
    SF.runEffect(p, "sft:burn", zombie, { power = 3 })
    local sent = toServer[#toServer]
    check(table.concat(ran, ",") == "show" and sent.command == "effect" and sent.args.kind == "zombie" and
        sent.args.target == 5, "effects: a client shows it at once and sends it")
    mode = "server"
    ran = {}
    clock = clock + 1000
    sent.args.caster = 999
    fire("OnClientCommand", sent.module, sent.command, p, sent.args)
    local passed = toClients[#toClients]
    check(table.concat(ran, ",") == "server:3" and passed.command == "effect" and passed.args.caster == 77,
        "effects: the server runs it, and passes it on with the sender's own id")
    local count = #toClients
    fire("OnClientCommand", sent.module, sent.command, p, sent.args)
    check(#toClients == count, "effects: the same effect on the same target twice within 300 ms runs once")
    clock = clock + 1000
    local burst = {}
    for i = 1, 9 do burst[i] = Zombie(100 + i, 11, 10) end
    for i = 1, 9 do
        fire("OnClientCommand", sent.module, "effect", p,
            Effects.message("sft:burn", burst[i], { x = 11, y = 10, z = 0 }, {}))
    end
    check(#toClients == count + 8, "effects: a burst of 8 (a shotgun blast) runs, the 9th within 250 ms doesn't")
    count = #toClients
    clock = clock + 1000
    local farArgs = Effects.message("sft:burn", far, { x = 30, y = 10, z = 0 }, {})
    fire("OnClientCommand", sent.module, "effect", p, farArgs)
    check(#toClients == count, "effects: the server refuses one out of range")
    fire("OnClientCommand", sent.module, "effect", p, { effect = "sft:burn", kind = "zombie" })
    check(#toClients == count, "effects: the server refuses a malformed one")

    mode = "client"
    ran = {}
    local other = Player(21)
    function other:isLocalPlayer() return false end
    getPlayerByOnlineID = function(id) if id == 77 then return other end end
    local shownTarget
    SF.getEffect("sft:burn").show = function(caster, target) shownTarget = target ran[#ran + 1] = "show" end
    fire("OnServerCommand", passed.module, passed.command, passed.args)
    check(#ran == 1 and shownTarget == zombie, "effects: other clients show it, on the target they have")
    getPlayerByOnlineID = function(id) if id == 77 then return p end end
    fire("OnServerCommand", passed.module, passed.command, passed.args)
    check(#ran == 1, "effects: the caster's client doesn't show it twice")

    -- An effect the server may cancel: it waits for the server's word, and a cancelled one shows nowhere.
    local allow = true
    local waited = {}
    SF.registerEffect("sft:chance", { range = 3, waitForServer = true,
        server = function() if not allow then return false end end,
        show = function() waited[#waited + 1] = "show" end })
    mode = "client"
    SF.runEffect(p, "sft:chance", zombie, {})
    local chanceMsg = toServer[#toServer]
    check(#waited == 0 and chanceMsg.args.effect == "sft:chance", "effects: waitForServer: the caster doesn't show it yet")
    mode = "server"
    clock = clock + 1000
    local beforeChance = #toClients
    allow = false
    fire("OnClientCommand", chanceMsg.module, chanceMsg.command, p, chanceMsg.args)
    check(#toClients == beforeChance, "effects: the server cancelling it sends it to nobody")
    clock = clock + 1000
    allow = true
    fire("OnClientCommand", chanceMsg.module, chanceMsg.command, p, chanceMsg.args)
    check(#toClients == beforeChance + 1, "effects: allowed, it goes to every client")
    mode = "client"
    getPlayerByOnlineID = function(id) if id == 77 then return p end end
    fire("OnServerCommand", toClients[#toClients].module, toClients[#toClients].command, toClients[#toClients].args)
    check(#waited == 1, "effects: and the caster's client shows it when the server's word comes back")
    mode = "single"
    allow = false
    local okRun, why = SF.runEffect(p, "sft:chance", zombie, {})
    check(not okRun and why == "cancelled" and #waited == 1, "effects: single player: cancelled, it isn't shown")
    allow = true
    mode = "client"

    -- A hit the game decided on the server (as it may for a gun) runs the layer there, and every client shows it.
    mode = "server"
    clock = clock + 1000
    hits = {}
    local remotePlayer = Player(22)
    place(remotePlayer, 10, 10, 88)
    function remotePlayer:isLocalPlayer() return false end
    remotePlayer:hold(focus, focus)
    SF.layerHit(remotePlayer, zombie, focus, 0.4)
    SF.runLayerHits()
    check(#hits == 1, "layers: on a server, a remote player's hit runs the layer")
    SF.getLayer("sft_fire").onHit = function(character, target) SF.runEffect(character, "sft:burn", target, {}) end
    ran = {}
    local before = #toClients
    SF.layerHit(remotePlayer, zombie, focus, 0.4)
    SF.runLayerHits()
    check(table.concat(ran, ",") == "server:nil" and #toClients == before + 1 and
        toClients[#toClients].args.caster == 88, "effects: run on the server, it's run there and sent to every client")
    fire("OnClientCommand", sent.module, "effect", remotePlayer,
        Effects.message("sft:burn", zombie, { x = 11, y = 10, z = 0 }, {}))
    check(#toClients == before + 1, "effects: the same hit reported by the client too runs once")
    mode = "client"
    local other2 = Player(23)
    place(other2, 10, 10, 99)
    function other2:isLocalPlayer() return false end
    other2:hold(focus, focus)
    SF.layerHit(other2, zombie, focus, 0.4)
    SF.runLayerHits()
    check(#ran == 1, "layers: a client ignores hits by players that aren't its own")

    -- Layer assignments in multiplayer.
    SF.assignLayer(p, focus, nil)
    local ask = toServer[#toServer]
    check(focus.modData.SFLayer == nil and ask.command == "layer" and ask.args.item == focus:getID() and
        ask.args.layer == "", "layers: a client clears it at once and asks the server")
    mode = "server"
    fire("OnClientCommand", ask.module, "layer", p, { item = focus:getID(), layer = "sft_fire" })
    check(focus.modData.SFLayer == "sft_fire" and synced[#synced] == focus, "layers: the server stores and syncs it")
    local before = #synced
    fire("OnClientCommand", ask.module, "layer", p, { item = plain:getID(), layer = "sft_fire" })
    fire("OnClientCommand", ask.module, "layer", p, { item = 123456, layer = "sft_fire" })
    check(#synced == before and plain.modData.SFLayer == nil,
        "layers: the server refuses an item it doesn't accept, or one not in the sender's inventory")
    mode = "single"

    -- The page: a focus has a Layer section with Assign and Remove.
    getSpecificPlayer = function() return p end
    function p:isDead() return false end
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 20)
    page:initialise()
    page:createChildren()
    local labels = {}
    local fireRow
    for i, row in ipairs(page.list.items) do
        local r = row.item
        labels[#labels + 1] = r.item and ("I:" .. r.item.entry.id) or r.layerHead and "L" or
            r.layer and ("Y:" .. r.layer.layer.id) or r.style and "S" or r.grip and "G" or r.info and "?" or "x"
        if r.layer and r.layer.layer.id == "sft_fire" then fireRow = i end
    end
    local shown = table.concat(labels, " ")
    check(shown:find("I:Base.Katana#" .. focus:getID() .. " G", 1, true) == 1 and shown:find(" L Y:sft_fire ", 1,
        true) ~= nil and not shown:find("sft_secret", 1, true), "page: a focus lists its known layers (" .. shown .. ")")
    page.list.selected = fireRow
    page:onSelect(page.list.items[fireRow].item)
    check(page.enableButton.title == "UI_SF_Assign" and not page.enableButton.enabled and page.disableButton.enabled,
        "page: an assigned layer offers Remove")
    page.disableButton:click()
    check(focus.modData.SFLayer == nil, "page: Remove takes it off")
    page.enableButton:click()
    check(focus.modData.SFLayer == "sft_fire", "page: Assign puts it on")
    local drew = pcall(function()
        for _, row in ipairs(page.list.items) do SFStylePage.drawRow(page.list, 0, row, false) end
        page:render()
    end)
    check(drew, "page: layer rows and their details draw")
    p:hold(nil, nil)
    SF.update(p)
    instanceof = oldInstanceof
end

-- Kahlua differences the stubs can't reproduce ---------------------------------------------------------------

-- next() misbehaved in the game's Kahlua (it returned nil for a table with fields), so the mod's Lua must not use it.
do
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua"
    local patch = here .. "/StyleFrameworkPhotonSword/Contents/mods/StyleFrameworkPhotonSword/42/media/lua"
    local files = io.popen('find "' .. root .. '" "' .. here .. '/dev" "' .. patch .. '" -name "*.lua"')
    local offenders, scanned = {}, 0
    for path in files:lines() do
        scanned = scanned + 1
        local n = 0
        for line in io.lines(path) do
            n = n + 1
            local code = line:gsub("%-%-.*$", "")
            if code:find("%f[%w_]next%s*%(") then
                offenders[#offenders + 1] = path:sub(#here + 2) .. ":" .. n
            end
        end
    end
    files:close()
    check(scanned > 0 and #offenders == 0, "no mod Lua calls next() (Kahlua mishandles it): " ..
        table.concat(offenders, ", "))
end

-- Item skills: the game skill an item's hits train, and the character's level in it.
do
    Perks = { Aiming = "Aiming", Axe = "Axe", Blunt = "Blunt", Spear = "Spear", LongBlade = "LongBlade",
        SmallBlade = "SmallBlade", SmallBlunt = "SmallBlunt", Maintenance = "Maintenance" }
    WeaponCategory = { AXE = "axe", BLUNT = "blunt", SPEAR = "spear", LONG_BLADE = "longblade",
        SMALL_BLADE = "smallblade", SMALL_BLUNT = "smallblunt" }
    local function weapon(fullType, categories, ranged)
        local w = { weapon = true }
        function w:getFullType() return fullType end
        function w:isRanged() return ranged == true end
        function w:getScriptItem()
            return { containsWeaponCategory = function(_, c)
                for _, mine in ipairs(categories) do if mine == c then return true end end
                return false
            end }
        end
        return w
    end
    local katana = weapon("Base.Katana", { "longblade" })
    local pistol = weapon("Base.Pistol", {}, true)
    local keyring = { getFullType = function() return "Base.KeyRing" end }
    local levels = { LongBlade = 6, Aiming = 3, Axe = 2, Blunt = 4 }
    local who = { getPerkLevel = function(_, perk) return levels[perk] or 0 end }
    check(SF.getItemSkills(katana)[1] == "LongBlade" and #SF.getItemSkills(katana) == 1, "a katana trains Long Blade")
    check(SF.getItemSkills(pistol)[1] == "Aiming", "a gun trains Aiming")
    check(#SF.getItemSkills(keyring) == 0 and SF.getItemSkillLevel(who, keyring) == 0,
        "a keyring trains nothing: level 0")
    check(SF.getItemSkillLevel(who, katana) == 6 and SF.getItemSkillLevel(who, pistol) == 3,
        "the level is the character's in that skill")
    check(SF.getItemSkillLevel(who, weapon("Base.Thing", { "axe", "blunt" })) == 4,
        "with several skills, the highest level counts")
    SF.setItemSkills("Base.KeyRing", { Perks.Maintenance })
    levels.Maintenance = 5
    check(SF.getItemSkillLevel(who, keyring) == 5, "a mod can set a type's skill")
    SF.setItemSkills("Base.KeyRing", nil)
    Perks, WeaponCategory = nil, nil
end

-- An effect's server part can change data, and the clients see it as the server left it.
do
    local sent
    local realSend = sendServerCommand
    sendServerCommand = function(_, _, message) sent = message end
    SF.registerEffect("test:adjust", { range = 50, server = function(_, _, _, data) data.level = 2 end })
    local caster = Player(0)
    function caster:getX() return 0 end
    function caster:getY() return 0 end
    function caster:getZ() return 0 end
    function caster:getOnlineID() return 1 end
    function caster:isDead() return false end
    local wasServer = isServer
    isServer = function() return true end
    SF.runEffect(caster, "test:adjust", nil, { level = 9 })
    isServer = wasServer
    sendServerCommand = realSend
    check(sent and sent.data.level == 2, "the server's change to data is what the clients get")
end

-- The Photon Sword patch: its style registers on the framework and fights an ignited blade in both hands.
do
    local patch = here ..
        "/StyleFrameworkPhotonSword/Contents/mods/StyleFrameworkPhotonSword/42/media/lua/shared/"
    package.path = patch .. "?.lua;" .. package.path
    require "StyleFrameworkPhotonSword/SFPS_Style"
    local style = SF.getStyle("sfps_photon_sword")
    -- The clips the chain editor previews its moves by are the clips its nodes play.
    local sfpsNodes = here .. "/StyleFrameworkPhotonSword/Contents/mods/StyleFrameworkPhotonSword/42/media/AnimSets/player/melee/2handed/"
    local clipsMatch = 0
    for move, clip in pairs(style.attacks.clips) do
        local f = io.open(sfpsNodes .. "SFPSPhotonSword" .. move:gsub("^%l", string.upper) .. ".xml")
        if f and f:read("*a"):find("<m_AnimName>" .. clip .. "</m_AnimName>", 1, true) then clipsMatch = clipsMatch + 1 end
        if f then f:close() end
    end
    check(clipsMatch == #style.attacks.combo, "photon sword: its attacks.clips are the clips its nodes play (" ..
        clipsMatch .. ")")
    check(style and style.slot == "both", "patch: the photon sword style registers for both hands")
    check(SF.accepts("sfps_photon_sword", "PhotonSword.PhotonSword") and
        not SF.accepts("sfps_photon_sword", "PhotonSword.PhotonSwordHilt") and
        not SF.accepts("sfps_photon_sword", "Base.Katana"),
        "patch: only the ignited blade is accepted, not the hilt or other swords")
    local blade = Item("PhotonSword.PhotonSword", { weapon = true, twoHand = true,
        categories = { "base:longblade" } })
    local hilt = Item("PhotonSword.PhotonSwordHilt", { weapon = true })
    local p = Player(9)
    SF.initVariables(p)
    p:hold(blade, blade)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
    check(SF.getActiveStyle(p, "both") == style and p.vars.SFBothStyle == "sfps_photon_sword",
        "patch: a lit blade in both hands fights with the style")
    check(p.vars.SFMove == "cut1", "patch: aiming readies the chain's first cut")
    SF.attackSwing(p, blade)
    clock = clock + 100
    SF.attackTick(p)
    clock = clock + 400
    SF.attackFinished(p, blade)
    check(p.vars.SFMove == "cut2", "patch: a swing moves the chain on")
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "slam", "patch: heavy on readies the overhead slam")
    SF.attackSwing(p, blade)
    clock = clock + 100
    SF.attackTick(p)
    clock = clock + 400
    SF.attackFinished(p, blade)
    check(p.vars.SFMove == "cleave", "patch: a heavy swing moves the heavy chain on")
    SF.setHeavyMode(p, false)
    p:hold(hilt, nil)
    SF.update(p)
    SF.attackTick(p)
    check(SF.getActiveStyle(p, "both") == nil and SF.getActiveStyle(p, "primary") == nil and
        p.vars.SFMove == "", "patch: the inert hilt gets no style")
    p:hold(nil, nil)
    SF.update(p)
end

print = realPrint
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
