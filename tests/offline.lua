-- Offline tests of Style Framework's core: loads the mod's shared Lua with the game stubbed, and checks matching,
-- validation, selection, player choices, the animation variables and callbacks.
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
        ranged = options.ranged }
    nextID = nextID + 1
    for _, t in ipairs(options.tags or {}) do item.tags[t] = true end
    for _, c in ipairs(options.categories or {}) do item.categories[c] = true end
    function item:getID() return self.id end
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

-- The Styles page, against stubbed UI classes: builds, refreshes, draws every row and detail, and clicks each
-- button. It can't show the page looks right, only that none of its code paths fail.
do
    package.path = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/client/?.lua;" .. package.path
    package.preload["ISUI/ISPanelJoypad"] = function() end
    package.preload["ISUI/ISScrollingListBox"] = function() end
    package.preload["ISUI/ISButton"] = function() end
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

-- Kahlua differences the stubs can't reproduce ---------------------------------------------------------------

-- next() misbehaved in the game's Kahlua (it returned nil for a table with fields), so the mod's Lua must not use it.
do
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua"
    local files = io.popen('find "' .. root .. '" "' .. here .. '/dev" -name "*.lua"')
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

print = realPrint
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
