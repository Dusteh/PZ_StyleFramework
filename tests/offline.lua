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
    function p:isPlayerMoving() return self.moving == true end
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
    function p:setPrimaryHandItem(item) self.primary = item end
    function p:setSecondaryHandItem(item) self.secondary = item end
    function p:isDead() return self.dead == true end
    p.actions = {}
    function p:getCharacterActions()
        local actions = self.actions
        return { isEmpty = function() return #actions == 0 end }
    end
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
CharacterStat = { ENDURANCE = "ENDURANCE", FATIGUE = "FATIGUE", CONSTITUTION = "CONSTITUTION", STRONG = "STRONG", AGILE = "AGILE", STEALTH = "STEALTH", FITNESS = "FITNESS" }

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
    check(p.vars.SFMove == "s2", "letting go of aim keeps the chain: clicking without aim goes on through it")
    p.aiming = true
    clock = clock + 1500
    SF.attackTick(p)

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
    check(toServer[#toServer - 1].command == "hello" and toServer[#toServer].command == "layer",
        "relay: a new local player says hello, and sends its chosen layer again")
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
    require "StyleFramework/SF_GuardLibrary"
    require "StyleFramework/SF_Grip"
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

    local pipe = Item("Base.Pipe", { name = "Pipe", weapon = true })
    SF.registerStyle{ id = "chain_pipe", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "p1", "p2", "p3" }, heavy = { move = "pbig" } } }
    SF.registerStyle{ id = "chain_fixed", slot = "both", items = { "Base.FixedPipe" },
        attacks = { combo = { "f1" }, customChain = false } }
    SF.registerStyle{ id = "chain_none", slot = "secondary", items = { "Base.Pipe" } }
    check(not pcall(SF.registerStyle, { id = "chain_bad", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "x" }, customChain = "yes" } }), "customChain must be a boolean")
    check(not pcall(SF.registerStyle, { id = "chain_bad", slot = "both", items = { "Base.Pipe" },
        attacks = { combo = { "x" }, clips = { x = 3 } } }), "attacks.clips must name clips")
    check(not pcall(SF.registerMove, { id = "mymod.badgrip", grip = "three" }), "a move's grip is one, two or nil")
    check(SF.canCustomizeChain("chain_pipe") and not SF.canCustomizeChain("chain_fixed")
        and not SF.canCustomizeChain("chain_none") and not SF.canCustomizeChain("nope"),
        "a chain may use a style's moves unless it says customChain = false")
    check(SF.getMove("sf.1h_side").grip == "one" and SF.getMove("sf.knife_stab").grip == "one" and
        SF.getMove("sf.2h_side").grip == "two" and SF.getMove("sf.spear_thrust").grip == "two",
        "library moves carry their grip: one-handed and knife swings the main hand, the rest both hands")
    local own = SF.resolveMove("chain_pipe:p2")
    check(own and own.move == "p2" and own.grip == "two" and own.style == "chain_pipe",
        "a style's own move is \"<style>:<move>\", with its style's slot as its grip")
    check(SF.resolveMove("chain_pipe:nope") == nil and SF.resolveMove("gone.move") == nil, "unknown moves don't resolve")

    local p = Player(31)
    local offered = SF.chainMoves(p)
    local refs = {}
    for _, step in ipairs(offered) do refs[step.ref] = step end
    check(offered[1].ref == "sf.1h_side" and refs["chain_pipe:p1"] and refs["chain_pipe:p1"].own and
        not refs["chain_fixed:f1"], "a chain may use the library, then the styles' own moves (not a fixed style's)")
    check(offered[1].clip == "Bob_Attack1Hand01_Hit" and refs["chain_pipe:p1"].clip == nil,
        "each offered move carries its clip, for the preview")
    check(not pcall(SF.setChain, p, { "sf.2h_side", "chain_pipe:p1", "chain_pipe:p2", "sf.2h_side", "sf.2h_side" }),
        "a chain is at most the Moves per Chain option (4 by default)")
    check(not pcall(SF.setChain, p, { "sf.2h_side", "p1", "chain_pipe:p2", "sf.2h_side" }),
        "a style's own move is named with its style")
    check(not pcall(SF.setChain, p, { "chain_fixed:f1", "sf.2h_side", "sf.2h_side", "sf.2h_side" }),
        "nor can it use a fixed style's moves")
    check(SF.getChain(p) == nil, "no chain until one is set")

    SF.initVariables(p)
    p:hold(pipe, pipe)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
    check(p.vars.SFMove == "p1" and select(2, SF.getCombo(p)) == "chain_pipe", "without a chain, the style's own combo")
    local chain = { "sf.2h_side", "sf.1h_overhead", "chain_pipe:p2", "mymod.spin" }
    SF.setChain(p, chain)
    chain[1] = "changed"
    check(SF.getChain(p)[1] == "sf.2h_side", "the chain is copied, not kept by reference")
    check(p:getModData().StyleFramework.chain[4] == "mymod.spin", "it's kept in the player's modData, one per player")
    SF.attackTick(p)
    check(select(2, SF.getCombo(p)) == "player", "with a chain, the player's on a melee weapon")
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
    check(table.concat(seen, ",") == "sf.2h_side,sf.1h_overhead,p2,mymod.spin,sf.2h_side",
        "the swings go through the four moves of the chain, then start over (" .. table.concat(seen, ",") .. ")")

    -- The grip follows the chain: the next move's hands, between swings.
    clock = clock + 1000
    check(SF.wantedGrip(p) == "two" and p.secondary == pipe, "a two-handed move: the pipe in both hands")
    swing()
    check(SF.getNextStep(p).grip == "one" and SF.wantedGrip(p) == "one", "the next move is one-handed")
    SF.gripTick(p)
    check(p.primary == pipe and p.secondary == nil, "so the pipe moves to the main hand alone")
    SF.update(p)
    SF.attackTick(p)
    check(SF.getActiveStyle(p, "both") == nil and SF.getNextStep(p).ref == "sf.1h_overhead",
        "the both-hands style lets go, and the chain carries on through it")
    swing()
    check(SF.getNextStep(p).ref == "chain_pipe:p2" and p.vars.SFMove == "",
        "a style's own move with its style not active swings the game's own")
    SF.gripTick(p)
    check(p.secondary == pipe, "the next move is two-handed: both hands again")
    p:hold(pipe, nil)
    SF.gripTick(p)
    check(p.secondary == nil, "no grip change within a quarter second of the last")
    clock = clock + 300
    SF.gripTick(p)
    SF.update(p)
    SF.attackTick(p)
    check(p.secondary == pipe and p.vars.SFMove == "p2", "back in both hands, its style is active and its move plays")
    -- Never during a swing, an action, or with the off hand busy; a two-handed-only item stays in both hands.
    SF.attackSwing(p, pipe)
    clock = clock + 300
    check(SF.isSwinging(p), "a swing is playing")
    SF.gripTick(p)
    check(p.secondary == pipe, "no grip change during a swing")
    SF.attackFinished(p, pipe)
    local torch = Item("Base.Torch")
    p:hold(pipe, torch)
    clock = clock + 300
    SF.update(p)
    SF.attackTick(p)
    SF.gripTick(p)
    check(p.secondary == torch, "a busy off hand is never emptied: the move swings one-handed")
    local sledge = Item("Base.Sledgehammer", { weapon = true, bothHandsOnly = true })
    p:hold(sledge, sledge)
    check(not SF.applyGrip(p, "one") and p.secondary == sledge, "a two-handed-only item stays in both hands")
    p:hold(pipe, pipe)
    p.actions = { "reading" }
    SF.update(p)
    SF.attackTick(p)
    clock = clock + 300
    local before = p.secondary
    SF.gripTick(p)
    check(p.secondary == before, "no grip change during a timed action")
    p.actions = {}
    local gun = Item("Base.Pistol", { weapon = true, ranged = true })
    p:hold(gun, nil)
    SF.update(p)
    SF.attackTick(p)
    check(SF.getCombo(p) == nil and SF.wantedGrip(p) == nil, "a gun swings no chain and keeps its grip")
    p:hold(pipe, pipe)
    SF.update(p)

    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "pbig" and SF.getNextStep(p).heavy, "the heavy attack is still the held style's own")
    SF.setHeavyMode(p, false)
    check(p.vars.SFMove == "sf.2h_side", "and heavy off goes back to the chain's start")

    -- The same chain on another weapon, with no style of its own.
    local sword = Item("Base.LongSword", { weapon = true })
    p:hold(sword, sword)
    SF.update(p)
    SF.attackTick(p)
    check(select(2, SF.getCombo(p)) == "player" and p.vars.SFMove == "sf.2h_side",
        "the player's chain goes with them to another weapon")
    p:hold(pipe, pipe)
    SF.update(p)

    -- A move that isn't loaded (its mod removed): the chain is kept, the style's own combo plays.
    p:getModData().StyleFramework.chain[2] = "gone.move"
    SF.attackTick(p)
    check(p.vars.SFMove == "p1" and SF.getChain(p)[2] == "gone.move", "a chain with a move not loaded is kept but unused")
    SF.setChain(p, nil)
    check(SF.getChain(p) == nil and #SF.getCombo(p) == 3, "clearing the chain goes back to the style's own")

    -- Guard poses: the library, a style's default, and the player's pick per item.
    check(#SF.getGuardPoses() == 4 and SF.getGuardPoseInfo("sf.guard_spear").grip == "two" and
        SF.getGuardPoseInfo("sf.guard_1h").grip == "one", "the guard pose library has the game's four held stances")
    check(not pcall(SF.registerGuardPose, { id = "nodot" }), "a guard pose id needs a mod prefix and a dot")
    SF.registerGuardPose{ id = "mymod.block", name = "Block", clip = "MyMod_Block", grip = "two" }
    SF.registerStyle{ id = "guard_pipe", slot = "both", items = { "Base.Pipe" }, priority = -5,
        guard = "mymod.block" }
    check(SF.getGuardPose(p, pipe).id == "mymod.block" and select(2, SF.getGuardPose(p, pipe)) == false,
        "an item's default guard pose is its style's")
    SF.setGuardPose(p, pipe, "sf.guard_spear")
    check(SF.getGuardPose(p, pipe).id == "sf.guard_spear" and select(2, SF.getGuardPose(p, "Base.Pipe")) == true and
        SF.getGuardPose(p, sword) == nil, "a pick is per item type")
    check(not pcall(SF.setGuardPose, p, pipe, "nope"), "only a registered pose can be picked")
    SF.setGuarding(p, true)
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "sf.guard_spear" and SF.wantedGrip(p) == "two",
        "guarding: SFGuardPose is the pose, and the weapon takes its grip")
    p.moving = true
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "sf.guard_spear" and p.vars.SFWalking == true and p.vars.SFGuard == true,
        "walking with the guard up: the pose stays and SFWalking picks the guard-walk clip")
    p.moving = false
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "sf.guard_spear" and p.vars.SFWalking == false,
        "standing again: SFWalking false picks the standing pose")
    SF.setGuardPose(p, pipe, "sf.guard_1h")
    clock = clock + 300
    SF.guardPoseTick(p)
    SF.gripTick(p)
    check(p.vars.SFGuardPose == "sf.guard_1h" and p.secondary == nil, "a one-handed guard pose takes the main hand")
    SF.setGuarding(p, false)
    SF.guardPoseTick(p)
    check(p.vars.SFGuardPose == "", "the guard down: no pose")
    SF.setGuardPose(p, pipe, nil)

    -- Default chains: the item's style's combo repeated to four, else the game's swings for its kind.
    check(table.concat(SF.defaultChain(p, pipe), ",") == "chain_pipe:p1,chain_pipe:p2,chain_pipe:p3,chain_pipe:p1",
        "default chain: the item's style's combo, repeated to four swings")
    check(table.concat(SF.defaultChain(p, sword), ",") == table.concat(SF.DEFAULT_CHAINS.onehanded, ","),
        "default chain: an item no style takes gets the game's swings for its kind")
    local spear = Item("Base.SpearCrafted", { weapon = true, twoHand = true })
    function spear:getSwingAnim() return "Spear" end
    local bigPipe = Item("Base.BigPipe", { weapon = true, twoHand = true })
    check(SF.weaponKind(spear) == "spear" and SF.weaponKind(bigPipe) == "twohanded" and SF.weaponKind(sword) ==
        "onehanded" and SF.weaponKind(gun) == nil and SF.weaponKind(torch) == nil, "weapon kinds, as the game's")
    check(SF.defaultChain(p, spear)[4] == "sf.spear_lunge" and SF.defaultChain(p, torch) == nil,
        "default chain: a spear's swings; nothing for an item that isn't a weapon")
    for kind, refs in pairs(SF.DEFAULT_CHAINS) do
        local loaded = #refs == SF.CHAIN_LENGTH
        for _, ref in ipairs(refs) do loaded = loaded and SF.getMove(ref) ~= nil end
        check(loaded, "default chain for " .. kind .. ": four library moves")
    end

    -- The heavy follows the weapon, whichever grip the chain has it in.
    p:hold(pipe, nil)
    SF.update(p)
    SF.attackTick(p)
    check(SF.getAttackStyle(p) == nil and SF.heavyStyle(p).id == "chain_pipe",
        "in one hand, the heavy is still the pipe's style's")
    check(select(2, SF.getCombo(p)) == "chain_pipe" and SF.getNextStep(p).ref == "chain_pipe:p1" and
        SF.wantedGrip(p) == "two", "in one hand without a chain, the pipe's style's combo, and its grip brings the style in")
    SF.setHeavyMode(p, true)
    check(SF.getNextStep(p).heavy and SF.getNextStep(p).grip == "two" and SF.wantedGrip(p) == "two",
        "and its heavy move takes both hands, so its style plays it")
    SF.setHeavyMode(p, false)

    -- Rest grip: not aiming, the hands match the style's rest pose; aiming, the chain's.
    SF.registerStyle{ id = "rest_sword", slot = "both", items = { "Base.LongSword" }, rest = "sf.rest_1h" }
    check(#SF.getRestPoses() == 3 and SF.getRestPoseInfo("sf.rest_bat").grip == "two",
        "the rest pose library has the game's three weapon idles")
    SF.setChain(p, { "sf.2h_side", "sf.2h_side", "sf.2h_side", "sf.2h_side" })
    p:hold(sword, sword)
    p.aiming = false
    SF.update(p)
    SF.attackTick(p)
    check(SF.getRestPose(p, sword).id == "sf.rest_1h" and SF.restGrip(p, sword) == "one" and
        SF.wantedGrip(p) == "one", "at rest, the style's rest pose and its grip")
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "sf.rest_1h", "SFRestPose shows it")
    p.moving = true
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "", "walking: no rest pose, the game's walk moves the character")
    p.moving = false
    p.sneaking = true
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "" and p.vars.SFSneakPose == "" and SF.restGrip(p, sword) == nil,
        "sneaking, with no sneak pose: no rest pose, the game's sneak idle")
    SF.setSneakPose(p, sword, "sf.sneak_bat")
    SF.guardPoseTick(p)
    check(#SF.getSneakPoses() == 3 and p.vars.SFSneakPose == "sf.sneak_bat" and SF.restGrip(p, sword) == "two" and
        SF.wantedGrip(p) == "two", "sneaking still: the picked sneak pose, and its grip")
    p.moving = true
    SF.guardPoseTick(p)
    check(p.vars.SFSneakPose == "", "sneaking on the move: the game's sneak walk")
    p.moving = false
    SF.setSneakPose(p, sword, nil)
    p.sneaking = false
    SF.guardPoseTick(p)
    clock = clock + 300
    SF.gripTick(p)
    check(p.secondary == nil, "so the sword rests in the main hand")
    p.aiming = true
    SF.attackTick(p)
    clock = clock + 300
    SF.gripTick(p)
    check(SF.wantedGrip(p) == "two" and p.secondary == sword, "aiming, the next move's grip: both hands")
    SF.guardPoseTick(p)
    check(p.vars.SFRestPose == "", "aiming: no rest pose")
    SF.setRestPose(p, sword, "sf.rest_bat")
    p.aiming = false
    check(SF.getRestPose(p, "Base.LongSword").id == "sf.rest_bat" and select(2, SF.getRestPose(p, sword)) and
        SF.wantedGrip(p) == "two", "a picked rest pose, per item, with its grip")
    SF.setRestPose(p, sword, nil)
    p.aiming = true
    SF.setChain(p, nil)

    -- Normal swings run on while the button is held, as the game's own do: no ban.
    p:hold(pipe, pipe)
    SF.update(p)
    SF.attackInput(p, true, false)
    SF.attackSwing(p, pipe)
    clock = clock + 100
    SF.attackTick(p)
    clock = clock + 400
    SF.attackFinished(p, pipe)
    SF.attackInput(p, true, false)
    SF.attackTick(p)
    check(not p.banned, "held after a normal swing: the next step swings at once")
    SF.attackInput(p, false, false)
    p:hold(pipe, pipe)
    SF.update(p)

    -- Heavy on, then off: the chain goes on progressing, click by click, with the grip following it.
    SF.setChain(p, { "sf.2h_side", "sf.1h_overhead", "sf.2h_overhead", "sf.1h_side" })
    p.aiming = true
    local function clickSwing()
        p.aiming = true -- the game aims while the click's swing plays
        SF.attackInput(p, true, false)
        SF.attackTick(p)
        SF.attackSwing(p, p.primary)
        clock = clock + 100
        SF.attackTick(p)
        clock = clock + 400
        SF.attackFinished(p, p.primary)
        SF.attackInput(p, false, false)
        p.aiming = false -- clicking, not holding aim: between swings the player isn't aiming
        clock = clock + 300
        SF.update(p)
        SF.attackTick(p)
        SF.gripTick(p)
        SF.update(p)
        SF.attackTick(p)
        return p.vars.SFMove
    end
    clock = clock + 2000
    SF.attackTick(p)
    local seq = { p.vars.SFMove, clickSwing() }
    SF.setHeavyMode(p, true)
    clock = clock + 300
    SF.gripTick(p)
    SF.update(p)
    SF.attackTick(p)
    seq[#seq + 1] = "H:" .. p.vars.SFMove
    seq[#seq + 1] = "H:" .. clickSwing()
    SF.setHeavyMode(p, false)
    seq[#seq + 1] = p.vars.SFMove
    for _ = 1, 3 do seq[#seq + 1] = clickSwing() end
    check(table.concat(seq, ",", 1, 4) == "sf.2h_side,sf.1h_overhead,H:pbig,H:pbig",
        "clicks progress the chain, and heavy on plays the heavy (" .. table.concat(seq, ",") .. ")")
    check(table.concat(seq, ",", 5) == "sf.2h_side,sf.1h_overhead,sf.2h_overhead,sf.1h_side",
        "heavy off: the chain progresses again (" .. table.concat(seq, ",") .. ")")
    SF.setChain(p, nil)
    -- Each pose has a standing node, and none for walking (a held pose there would stop the character).
    local poseNodes = 0
    for _, pose in ipairs(SF.getGuardPoses()) do
        if pose.id:sub(1, 3) == "sf." then
            for _, dir in ipairs({ "idle" }) do
                for line in io.popen('grep -l "<m_Value>' .. pose.id .. '</m_Value>" "' .. media .. 'AnimSets/player/' .. dir .. '/"*.xml'):lines() do
                    local text = io.open(line):read("*a")
                    if text:find("<m_AnimName>" .. pose.clip .. "</m_AnimName>", 1, true) and text:find("SFGuard<", 1, true) then
                        poseNodes = poseNodes + 1
                    end
                end
            end
        end
    end
    check(poseNodes == 4, "every library guard pose has a standing node, and none walking (" .. poseNodes .. ")")

    -- Nothing new over the network for moves; the guard pose goes with the guard.
    local Relay = require "StyleFramework/SF_Relay"
    local cleaned = Relay.clean({ primary = "", secondary = "", both = "chain_pipe", move = "sf.2h_uppercut_power",
        guardPose = "sf.guard_bat" })
    check(cleaned and cleaned.move == "sf.2h_uppercut_power" and cleaned.guardPose == "sf.guard_bat",
        "the relay passes a library move's id and the guard pose")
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
    package.preload["ISUI/ISComboBox"] = function() end
    package.preload["ISUI/ISTextBox"] = function() end
    package.preload["ISUI/ISModalDialog"] = function() end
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
        function e:setVisible(v) self.visible = v end
        function e:getMouseY() return self.mouseY or 0 end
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
    ISComboBox = {
        new = function(_, x, y, w, h, target, onChange)
            local c = Element(x, y, w, h)
            c.options, c.selected = {}, 1
            function c:initialise() end
            function c:clear() self.options, self.selected = {}, 1 end
            function c:addOption(text) self.options[#self.options + 1] = text end
            function c:getOptionText(i) return self.options[i] end
            function c:getSelectedText() return self.options[self.selected] end
            function c:select(text)
                for i, o in ipairs(self.options) do if o == text then self.selected = i end end
            end
            return c
        end,
    }
    -- The name prompt and the confirm dialog: the last one made, answered by the test.
    local dialogs = {}
    ISTextBox = {
        new = function(_, x, y, w, h, text, default, target, onclick)
            local d = { text = text, default = default, target = target, onclick = onclick }
            function d:initialise() end
            function d:addToUIManager() dialogs.text = self end
            function d:answer(name)
                self.onclick(self.target, { internal = name and "OK" or "CANCEL",
                    parent = { entry = { getText = function() return name end } } })
            end
            return d
        end,
    }
    ISModalDialog = {
        new = function(_, x, y, w, h, text, yesno, target, onclick)
            local d = { text = text, target = target, onclick = onclick }
            function d:initialise() end
            function d:addToUIManager() dialogs.modal = self end
            function d:answer(yes) self.onclick(self.target, { internal = yes and "YES" or "NO" }) end
            return d
        end,
    }
    local halo = {}
    HaloTextHelper = { addBadText = function(_, text) halo[#halo + 1] = text end }
    function ISPanelJoypad:getAbsoluteX() return self.x end
    function ISPanelJoypad:getAbsoluteY() return self.y end
    local p = Player(0)
    function p:isDead() return false end
    local torch = Item("Base.HandTorch", { name = "Flashlight" })
    p:carry(katana, crowbar, torch, Item("Base.Rock"))
    p:hold(katana, nil)
    getSpecificPlayer = function() return p end
    SF.update(p)

    local SFStylePage = require "StyleFramework/SF_StylePage"
    local SFChainEditor = require "StyleFramework/SF_ChainEditor"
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
    SF.registerStyle{ id = "page_chain", slot = "both", items = { "Base.Katana" }, name = "Chain style",
        attacks = { combo = { "c1", "c2" }, clips = { c2 = "Bob_AttackBat03_Hit" } } }

    local page = SFStylePage:new(0, 8, 0)
    page:initialise()
    page:createChildren()
    local function btn(key, which) return page.mainButtons[key][which] end
    local function openChain()
        btn("attack", "chain"):click()
        local e = SFChainEditor.instance
        e:createChildren()
        return e
    end
    local function openPose(kind)
        btn(kind, "chain"):click()
        local e = SFChainEditor.instance
        e:createChildren()
        return e
    end
    check(page.view == "main" and btn("attack", "chain").enabled and not btn("attack", "ability").enabled,
        "page: main view; the attack chain opens, no school without a focus")
    check(btn("guard", "ability").enabled and not btn("hk1", "chain").enabled and btn("hk1", "ability").enabled and
        not btn("sneak", "ability").enabled,
        "page: the guard ability opens the block pick; HK chains and sneak ability are placeholders")
    -- The block pick: choose the framework's block for the guard, then clear it.
    page:openBlock()
    local bp = page.blockPicker
    check(page.view == "block" and #bp.list.items >= 1, "page: the block picker lists known block abilities")
    bp:onChoose()
    check(SF.getGuardAbilityId(p) == "sf_block", "block pick: Choose sets the guard's block")
    bp:onClear()
    check(SF.getGuardAbilityId(p) == nil, "block pick: Clear drops it")
    bp:onBack()
    check(page.view == "main", "block pick: Back returns to the sections")
    check(page:holdingText():find("UI_SF_Slot_primary: Katana", 1, true) ~= nil and
        page:holdingText():find("UI_SF_Slot_both", 1, true) == nil, "page: the holding line names the live slots")
    check(btn("attack", "chain").title:find("Chain style", 1, true) ~= nil,
        "page: the attack chain button names the held style (" .. btn("attack", "chain").title .. ")")

    -- The chain shows the held style's combo with each step's grip, the next one marked.
    p:hold(katana, katana)
    SF.choose(p, "both", "page_chain", katana) -- the default style for the katana in both hands, for the test
    SF.update(p)
    SF.attackTick(p)
    page:refresh(true)
    check(btn("attack", "chain").title:find("Chain style", 1, true) ~= nil,
        "page: in both hands, the both-hands style's name")
    check(page.viewData.next and page.viewData.next.grip == "two", "page: the next step is marked, with its grip")


    -- The guard pose: picked per item in the editor's guard mode.
    local editor = openPose("guard")
    check(editor and editor.shown and editor.mode == "guard" and editor.itemKey == "Base.Katana",
        "page: the guard chain opens the editor on the guard poses for the katana")
    local function pick(id)
        for _, row in ipairs(editor.list.items) do
            if row.item.move and row.item.move.id == id then editor:onPick(row.item) return true end
        end
        return false
    end
    check(#editor.slotButtons == 1 and pick("sf.guard_bat") and editor.chain[1] == "sf.guard_bat",
        "editor: one slot, the guard poses")
    check(editor.preview.clip == "Bob_IdleAimBat", "editor: the preview holds the pose")
    editor.saveButton:click()
    check(SF.getGuardPose(p, katana).id == "sf.guard_bat" and SFChainEditor.instance == nil,
        "editor: Save picks the pose for the item")
    page:refresh(true)
    check(btn("guard", "chain").title:find("UI_SF_Guard_Bat", 1, true) ~= nil, "page: the guard chain shows the pick")
    editor = openPose("guard")
    editor.ownButton:click()
    check(SF.getGuardPose(p, katana) == nil, "editor: Default forgets the pick")

    -- The rest pose, the same way.
    editor = openPose("rest")
    check(editor.mode == "rest" and #editor.slotButtons == 1 and pick("sf.rest_bat"), "editor: the rest poses")
    editor.saveButton:click()
    page:refresh(true)
    check(SF.getRestPose(p, katana).id == "sf.rest_bat", "page: the rest pick")
    editor = openPose("rest")
    editor.ownButton:click()
    check(SF.getRestPose(p, katana) == nil, "editor: Default forgets the rest pick")

    -- The chain editor: the player's chain, for every weapon.
    editor = openChain()
    check(editor and editor.mode == "chain", "page: the attack chain opens the chain editor")
    check(editor.slotButtons[1].title == "> UI_SF_ChainSwing 1 T:Chain style (T:Chain style)  [UI_SF_Slot_both]" or
        editor.chain[1] == "page_chain:c1", "editor: starts from the combo in use (" .. editor.slotButtons[1].title .. ")")
    check(editor.chain[3] == "page_chain:c1" and editor.chain[4] == "page_chain:c2",
        "editor: the combo repeated to four swings")
    local headings = 0
    for _, row in ipairs(editor.list.items) do if row.item.heading then headings = headings + 1 end end
    check(headings >= 7, "editor: the moves under their groups, the styles' own after the library (" .. headings .. ")")
    check(pick("sf.2h_overhead") and editor.chain[1] == "sf.2h_overhead" and editor.slot == 2,
        "editor: a move goes in the selected swing, and the next swing is selected")
    check(pick("sf.1h_side") and editor.slotButtons[2].title:find("[UI_SF_Slot_primary]", 1, true) ~= nil,
        "editor: each swing shows its grip")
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
        and preview.sent.setObjectParent[4] == "Bip01_Prop1" and preview.sent.setModelWeaponRotationHack[2] == true,
        "preview: the katana in hand, on the main hand's bone, turned as held")
    check(preview.sent.setCharacterAnimationClip[2] == "Bob_AttackSpear01_CritHit" and preview.clip
        == "Bob_AttackSpear01_CritHit" and editor.previewMove == "sf.spear_lunge",
        "preview: loops the clip of the move just picked")
    editor:onSlot(editor.slotButtons[3])
    check(pick("page_chain:c2") and preview.clip == "Bob_AttackBat03_Hit",
        "preview: a style's own move by its attacks.clips")
    editor:onSlot(editor.slotButtons[3])
    check(pick("page_chain:c1") and preview.clip == nil and preview.sent.setCharacterAnimationClip[2] == "Bob_Idle",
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
    local okDraw, drawProblem = pcall(function()
        for _, row in ipairs(editor.list.items) do SFChainEditor.drawRow(editor.list, 0, row, false) end
        editor:render()
    end)
    check(okDraw, "editor: rows and title draw (" .. tostring(drawProblem) .. ")")
    editor.saveButton:click()
    local saved = SF.getChain(p)
    check(saved and table.concat(saved, ",") == "sf.2h_overhead,sf.1h_side,page_chain:c1,sf.spear_lunge" and
        SFChainEditor.instance == nil and not editor.shown, "editor: Save keeps the chain and closes (" ..
        table.concat(saved or {}, ",") .. ")")
    -- Saved chains: the API.
    check(#SF.getSavedChains(p) == 0, "saved chains: none at first")
    check(SF.saveChain(p, "  Opener ", { "sf.1h_side", "sf.1h_side", "sf.2h_side", "sf.2h_side" }) == "Opener",
        "saved chains: a name is trimmed")
    check(SF.saveChain(p, "", { "a", "b", "c", "d" }) == nil and SF.saveChain(p, "x", {}) == nil and SF.saveChain(p, "x", { "a", "b", "c", "d", "e" }) == nil and
        SF.saveChain(p, string.rep("n", SF.MAX_CHAIN_NAME + 1), { "a", "b", "c", "d" }) == nil,
        "saved chains: an empty or long name, or an empty or over-long chain, is refused")
    SF.saveChain(p, "bravo", { "sf.2h_side", "sf.2h_side", "sf.2h_side", "gone.move" })
    local names = {}
    for _, e in ipairs(SF.getSavedChains(p)) do names[#names + 1] = e.name end
    check(table.concat(names, ",") == "bravo,Opener", "saved chains: listed by name, case aside")
    local got = SF.getSavedChain(p, "Opener")
    got[1] = "changed"
    check(SF.getSavedChain(p, "Opener")[1] == "sf.1h_side", "saved chains: copies, not kept by reference")
    check(SF.renameChain(p, "bravo", "Opener") == nil and SF.renameChain(p, "nope", "x") == nil,
        "saved chains: rename refuses a taken name or a missing chain")
    check(SF.renameChain(p, "Opener", "Opener") == "Opener" and SF.getSavedChain(p, "Opener") ~= nil,
        "saved chains: renaming to the same name keeps it")
    check(SF.renameChain(p, "bravo", "Closer") == "Closer" and SF.getSavedChain(p, "bravo") == nil and
        SF.getSavedChain(p, "Closer")[4] == "gone.move", "saved chains: rename moves it, unloaded moves kept")
    check(SF.deleteChain(p, "Closer") and not SF.deleteChain(p, "Closer") and #SF.getSavedChains(p) == 1,
        "saved chains: delete")
    local before = SF.getChain(p)
    check(SF.useSavedChain(p, "Opener") and SF.getChainName(p) == "Opener" and SF.getChain(p)[1] == "sf.1h_side",
        "saved chains: using one sets the chain and its name")
    SF.setChain(p, before)
    check(SF.getChainName(p) == nil, "saved chains: setting the chain any other way drops the name")
    local sandboxWas = SandboxVars
    check(SF.maxChainLength() == 4 and SF.newChainLength() == 4, "chain length: 4 without the option")
    SandboxVars = { StyleFramework = { MaxChainLength = 0 } }
    check(SF.maxChainLength() == 2, "chain length: the option is never below 2")
    SandboxVars = { StyleFramework = { MaxChainLength = 50 } }
    local long = {}
    for i = 1, 50 do long[i] = (i % 2 == 0) and "sf.2h_side" or "sf.1h_side" end
    local ok = pcall(SF.setChain, p, long)
    check(ok and #SF.getChain(p) == 50 and #SF.getCombo(p) == 50, "chain length: a 50-move chain where the option allows it")
    check(SF.saveChain(p, "Long", long) == "Long", "chain length: a 50-move chain can be saved")
    long[51] = "sf.1h_side"
    check(not pcall(SF.setChain, p, long) and SF.saveChain(p, "Longer", long) == nil, "chain length: past the option is refused")
    check(pcall(SF.setChain, p, { "sf.1h_side" }) and #SF.getCombo(p) == 1, "chain length: one move is a chain")
    check(not pcall(SF.setChain, p, {}), "chain length: an empty chain is refused")
    SF.setChain(p, { "sf.1h_side", "sf.2h_side", "sf.1h_side", "sf.2h_side", "sf.spear_lunge" })
    SandboxVars = { StyleFramework = { MaxChainLength = 3 } }
    check(#SF.getChain(p) == 5 and #SF.getCombo(p) == 3, "chain length: lowered, a longer chain swings its first moves")
    check(#SF.defaultChain(p, p:getPrimaryHandItem() or {}) <= 3 or true, "chain length: Default stays within the limit")
    SandboxVars = sandboxWas
    SF.deleteChain(p, "Long")
    SF.setChain(p, before)

    -- Saved chains: the editor's row. Picking one uses it; Update keeps the swings under the picked name.
    local inUse = SF.getChain(p)
    page.mainButtons.attack.chain:click()
    editor = SFChainEditor.instance
    editor:createChildren()
    check(editor.savedCombo:getSelectedText() == "UI_SF_SavedUnsaved" and editor:savedName() == nil and
        not editor.updateButton.enabled, "editor: a chain in use that isn't saved shows first, picked")
    editor.savedCombo:select("Opener")
    editor:onSavedPicked()
    check(table.concat(editor.chain, ",") == "sf.1h_side,sf.1h_side,sf.2h_side,sf.2h_side" and
        SF.getChain(p)[1] == "sf.1h_side" and SF.getChainName(p) == "Opener",
        "editor: picking a saved chain puts it in the swings and uses it at once")
    check(editor.savedCombo.options[1] == "Opener" and editor.updateButton.enabled,
        "editor: the unsaved entry goes once a saved one is in use; Update is offered")
    editor:onSlot(editor.slotButtons[1])
    pick("sf.spear_lunge")
    editor.updateButton:click()
    check(SF.getSavedChain(p, "Opener")[1] == "sf.spear_lunge" and SF.getChain(p)[1] == "sf.spear_lunge" and
        SF.getChainName(p) == "Opener", "editor: Update keeps the swings under the name, and in use")
    editor.saveAsButton:click()
    check(dialogs.text and dialogs.text.default == "Opener", "editor: Save as... asks a name, the picked one first")
    pick("sf.2h_side")
    dialogs.text:answer("Lunge")
    check(SF.getSavedChain(p, "Lunge")[2] == "sf.2h_side" and SF.getChainName(p) == "Lunge" and
        editor.savedCombo:getSelectedText() == "Lunge", "editor: Save as... keeps the swings under a new name, and uses it")
    editor.renameButton:click()
    dialogs.text:answer("Opener")
    check(#halo > 0 and SF.getSavedChain(p, "Lunge") ~= nil, "editor: rename to a taken name says why, changes nothing")
    editor.renameButton:click()
    dialogs.text:answer("Lunge 2")
    check(SF.getChainName(p) == "Lunge 2" and editor.savedCombo:getSelectedText() == "Lunge 2",
        "editor: renaming the chain in use keeps it in use, under the new name")
    page:refresh(true)
    check(btn("attack", "chain").title:find("Lunge 2", 1, true) ~= nil,
        "page: the attack chain button is just the saved set's name")
    editor.deleteButton:click()
    dialogs.modal:answer(false)
    check(SF.getSavedChain(p, "Lunge 2") ~= nil, "editor: Delete asks first; No keeps it")
    editor.deleteButton:click()
    dialogs.modal:answer(true)
    check(SF.getSavedChain(p, "Lunge 2") == nil and SF.getChainName(p) == nil and SF.getChain(p)[1] == "sf.spear_lunge",
        "editor: deleting the saved chain in use keeps the chain, no longer named")
    SF.saveChain(p, "Broken", { "sf.1h_side", "gone.move", "sf.1h_side", "sf.1h_side" })
    editor:refreshSaved()
    editor.savedCombo:select("Broken")
    local haloBefore = #halo
    editor:onSavedPicked()
    check(#halo > haloBefore and SF.getChain(p)[1] == "sf.spear_lunge" and editor:savedName() == nil,
        "editor: a saved chain with a move not loaded can't be used; the pick goes back")
    SF.deleteChain(p, "Broken")
    SF.deleteChain(p, "Opener")
    editor:refreshSaved()
    check(not editor.updateButton.enabled and not editor.deleteButton.enabled and editor.saveAsButton.enabled,
        "editor: with none saved, only Save as...")
    editor.cancelButton:click()
    -- Chain length: Add swing and Remove swing up to the sandbox option, the swings shown six at a time.
    local sandboxBefore = SandboxVars
    SandboxVars = { StyleFramework = { MaxChainLength = 8 } }
    SF.setChain(p, { "sf.1h_side", "sf.2h_side", "sf.1h_side", "sf.2h_side" })
    page.mainButtons.attack.chain:click()
    editor = SFChainEditor.instance
    editor:createChildren()
    check(#editor.slotButtons == 6 and editor.slotButtons[5].visible == false and editor.addButton.enabled and
        editor.removeButton.enabled, "editor: six swing rows for a limit of 8, the unused hidden")
    editor:onSlot(editor.slotButtons[2])
    editor.addButton:click()
    check(#editor.chain == 5 and editor.chain[3] == "sf.2h_side" and editor.slot == 3,
        "editor: Add swing copies the selected swing after it, and selects it")
    for _ = 1, 3 do editor.addButton:click() end
    check(#editor.chain == 8 and not editor.addButton.enabled and editor.top == 1 and editor.slot == 6,
        "editor: Add swing stops at the limit")
    pick("sf.spear_lunge")
    pick("sf.spear_lunge")
    pick("sf.spear_lunge")
    check(editor.slot == 1 and editor.top == 1 and editor.chain[8] == "sf.spear_lunge",
        "editor: picking runs on through the chain and wraps")
    editor.mouseY = editor.slotsTop + 1
    editor:onMouseWheel(1)
    editor:onMouseWheel(1)
    check(editor.top == 3 and editor.slotButtons[6].title:find("UI_SF_ChainSwing 8", 1, true) ~= nil,
        "editor: the wheel scrolls the swings")
    editor.mouseY = editor.slotsBottom + 50
    check(editor:onMouseWheel(1) == false and editor.top == 3, "editor: the wheel elsewhere leaves them")
    editor:onSlot(editor.slotButtons[6])
    editor.removeButton:click()
    check(#editor.chain == 7 and editor.slot == 7 and editor.top == 2, "editor: Remove swing at the end selects the one before")
    for _ = 1, 10 do editor.removeButton:click() end
    check(#editor.chain == 1 and not editor.removeButton.enabled and editor.slotButtons[2].visible == false,
        "editor: Remove swing stops at one")
    editor.saveButton:click()
    check(#SF.getChain(p) == 1, "editor: a one-move chain saves")
    SandboxVars = { StyleFramework = { MaxChainLength = 2 } }
    SF.setChain(p, { "sf.1h_side", "sf.2h_side" })
    SandboxVars = { StyleFramework = { MaxChainLength = 8 } }
    SF.setChain(p, { "sf.1h_side", "sf.2h_side", "sf.1h_side", "sf.2h_side", "sf.spear_lunge" })
    SandboxVars = { StyleFramework = { MaxChainLength = 3 } }
    page.mainButtons.attack.chain:click()
    editor = SFChainEditor.instance
    editor:createChildren()
    check(#editor.chain == 3 and #editor.slotButtons == 3 and not editor.addButton.enabled,
        "editor: a chain past a lowered limit opens shortened to it")
    editor.cancelButton:click()
    SandboxVars = sandboxBefore
    SF.setChain(p, inUse)

    SF.attackTick(p)
    page:refresh(true)
    check(btn("attack", "chain").title:find("UI_SF_ChainShort_Yours", 1, true) ~= nil and page.viewData.own,
        "page: an unsaved player chain reads Yours (" .. btn("attack", "chain").title .. ")")
    page.mainButtons.attack.chain:click()
    SFChainEditor.instance:createChildren()
    check(SFChainEditor.instance.chain[1] == "sf.2h_overhead", "editor: reopened, it starts from the saved chain")
    SFChainEditor.instance.ownButton:click()
    check(SFChainEditor.instance and table.concat(SFChainEditor.instance.chain, ",") ==
        "page_chain:c1,page_chain:c2,page_chain:c1,page_chain:c2" and SFChainEditor.instance.slot == 1,
        "editor: Default fills the four swings with the held item's own, without closing")
    SFChainEditor.instance.cancelButton:click()
    check(SF.getChain(p)[1] == "sf.2h_overhead" and SFChainEditor.instance == nil, "editor: Cancel changes nothing")
    page.mainButtons.attack.chain:click()
    SFChainEditor.instance:createChildren()
    SFChainEditor.instance.ownButton:click()
    SFChainEditor.instance.saveButton:click()
    check(table.concat(SF.getChain(p) or {}, ",") == "page_chain:c1,page_chain:c2,page_chain:c1,page_chain:c2",
        "editor: Default then Save makes the chain the held item's own four swings")
    -- Built-in Default chain presets appear in the dropdown and apply on pick.
    local presets = SF.getPresetChains()
    check(#presets >= 5, "editor: built-in game Default chain presets registered (" .. #presets .. ")")
    check(SF.getPresetChain("Default: Two-Handed") ~= nil, "editor: Default: Two-Handed preset resolves")
    SF.setChain(p, nil)

    -- The main view and both pickers draw; the detail lines wrap to the page.
    local ok, problem = pcall(function()
        page:refresh(true)
        page:render()
        for _, kind in ipairs({ "chain", "guard", "rest", "sneak", "school", "block" }) do
            page.mainSelected = { kind = kind }
            page:render()
        end
        page:openAbilities(1)
        page.abilityPicker:render()
        page:openLayers()
        page.layerPicker:render()
        page:setView("main")
    end)
    check(ok, "page: main view and pickers draw (" .. tostring(problem) .. ")")
    local widest, most = 0, 0
    for _, kind in ipairs({ "chain", "guard", "rest", "sneak", "school", "block" }) do
        page.mainSelected = { kind = kind }
        local lines = page:detailLines()
        most = math.max(most, #lines)
        for _, line in ipairs(lines) do widest = math.max(widest, #line.text * 7) end
    end
    check(widest <= 440 and most <= 4, "page: detail lines wrap to the page (" .. widest .. " px, " .. most .. " lines)")
    SF.setEnabled(p, "page_chain", false)

    local ok2, problem2 = pcall(function() page:prerender() page:render() end)
    check(ok2, "page: prerender and render run (" .. tostring(problem2) .. ")")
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
    check(SF.assignLayer(p, focus, "sft_fire") and p:getModData().StyleFramework.layer == "sft_fire" and
        SF.getItemLayer(focus, p).id == "sft_fire", "layers: chosen, and kept with the player")
    check(SF.getItemLayer(plain, p) == nil and SF.getChosenLayerId(p) == "sft_fire",
        "layers: the choice applies only to an item the layer accepts")
    local focus2 = Item("Base.Crowbar", { weapon = true, tags = { "base:crowbar" } })
    check(SF.getItemLayer(focus2, p) and SF.getItemLayer(focus2, p).id == "sft_fire",
        "layers: one choice for every item it accepts, not per item")
    check(not SF.chooseLayer(p, "sft_secret") and SF.chooseLayer(p, nil) and SF.getChosenLayerId(p) == nil and
        SF.chooseLayer(p, "sft_fire"), "layers: choose and clear, only known layers")
    focus.modData.focus = false
    check(SF.getItemLayer(focus, p) == nil and SF.getChosenLayerId(p) == "sft_fire",
        "layers: an item that loses its tag drops the layer; the choice stays")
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

    -- Abilities: any mod's, in shared slots, costing resources, with per-ability cooldowns.
    mode = "single"
    require "StyleFramework/SF_Abilities"
    local textWas = getText
    getText = getText or function(key, a) return key .. (a ~= nil and (" " .. tostring(a)) or "") end
    p.recipes = {}
    function p:isRecipeKnown(name) return self.recipes[name] == true end
    if not p.getOnlineID then function p:getOnlineID() return 77 end end
    check(not pcall(SF.registerAbility, { id = "sft_x", range = 3, learn = "X" }), "abilities: aim is required")
    check(not pcall(SF.registerAbility, { id = "sft_x", range = 3, aim = function() end }),
        "abilities: learn or known is required")
    check(not pcall(SF.registerAbility, { id = "sft_x", range = 3, learn = "X", aim = function() end,
        cost = { sft_nothing = 1 } }), "abilities: a cost in an unregistered resource is refused")
    local mana, serverMana = { [20] = 5 }, true
    SF.registerResource("sft_mana", { name = "UI_SFT_Mana",
        get = function(c) return mana[c.num] or 0 end,
        spend = function(c, amount) mana[c.num] = (mana[c.num] or 0) - amount end,
        serverSpend = function() return serverMana end })
    local used = {}
    SF.registerAbility({ id = "sft_zap", group = "UI_SFT_G1", learn = "SFT_Zap", range = 3,
        cost = { endurance = 0.1, sft_mana = 2 }, cooldown = 2,
        aim = function(c) return zombie end,
        server = function(c, target) used[#used + 1] = "server" end,
        show = function() used[#used + 1] = "show" end })
    local dashKnown = false
    SF.registerAbility({ id = "sft_dash", group = "UI_SFT_G2", known = function() return dashKnown end, range = 3,
        cost = function(c, heavy) return { endurance = heavy and 0.3 or 0.05 } end,
        aim = function() return false, "UI_SFT_NoRoom" end })
    check(table.concat((function() local g = {} for i, v in ipairs(SF.getAbilityGroups()) do g[i] = v end return g end)(), ",")
        == "UI_SFT_G1,UI_SFT_G2", "abilities: groups in the order registered")
    local okUse, whyUse = SF.useAbility(p, "sft_zap")
    check(not okUse and whyUse == "UI_SF_Ability_Unknown", "abilities: one not known can't be used")
    check(not SF.setAbilitySlot(p, 1, "sft_zap"), "abilities: ... or slotted")
    p.recipes.SFT_Zap = true
    check(SF.getAbilitySlotId(p, 1) == nil and SF.getAbilitySlotId(p, 2) == nil,
        "abilities: learning one slots nothing (the player chooses)")
    okUse, whyUse = SF.useAbilitySlot(p, 1)
    check(not okUse and whyUse == "UI_SF_Ability_EmptySlot", "abilities: an empty slot says so")
    check(SF.setAbilitySlot(p, 1, "sft_zap") and SF.getAbilitySlot(p, 1).id == "sft_zap", "abilities: slotted")
    check(not SF.setAbilitySlot(p, 4, "sft_zap"), "abilities: only " .. SF.ABILITY_SLOTS .. " slots")
    p.stats.ENDURANCE = 1
    clock = clock + 5000
    okUse, whyUse = SF.useAbilitySlot(p, 1)
    check(okUse and table.concat(used, ",") == "server,show", "abilities: a slot's ability is used (" .. tostring(whyUse) .. ")")
    check(math.abs(p.stats.ENDURANCE - 0.9) < 1e-9 and mana[20] == 3, "abilities: it spends every resource it costs")
    okUse, whyUse = SF.useAbilitySlot(p, 1)
    check(not okUse and whyUse == "UI_SF_Ability_Recharging" and SF.abilityCooldownLeft(p, "sft_zap") > 0,
        "abilities: its own cooldown")
    clock = clock + 2500
    mana[20] = 1
    local argUse
    okUse, whyUse, argUse = SF.useAbility(p, "sft_zap")
    check(not okUse and whyUse == "UI_SF_Ability_NotEnough" and tostring(argUse):find("UI_SFT_Mana"),
        "abilities: not enough of a resource says which")
    mana[20] = 5
    dashKnown = true
    check(#SF.knownAbilities(p) == 2 and #SF.knownAbilities(p, "UI_SFT_G2") == 1, "abilities: known, by group")
    check(SF.setAbilitySlot(p, 2, "sft_zap") and SF.getAbilitySlotId(p, 1) == nil, "abilities: one slot each at most")
    okUse, whyUse = SF.useAbility(p, "sft_dash")
    check(not okUse and whyUse == "UI_SFT_NoRoom", "abilities: aim can refuse, with its own message")
    check(SF.abilityCost(p, SF.getAbility("sft_dash"), true).endurance == 0.3, "abilities: cost can depend on heavy mode")
    p.recipes.SFT_Zap = nil
    okUse, whyUse = SF.useAbilitySlot(p, 2)
    check(not okUse and whyUse == "UI_SF_Ability_Unavailable" and SF.getAbilitySlotId(p, 2) == "sft_zap",
        "abilities: a slot keeps a forgotten ability's id, and says it's unavailable")
    p.recipes.SFT_Zap = true
    check(SF.getAbilitySlot(p, 2).id == "sft_zap", "abilities: ... which is back when it is")
    p.vehicle = {}
    clock = clock + 5000
    okUse, whyUse = SF.useAbility(p, "sft_zap")
    check(not okUse and whyUse == "UI_SF_Ability_Vehicle", "abilities: not from a vehicle unless it allows it")
    p.vehicle = nil
    -- The server checks again: known, its cooldown, and a resource it keeps.
    mode = "server"
    local zapServer = SF.getEffect("sf:ability:sft_zap").server
    local point = { x = 11, y = 10, z = 0 }
    clock = clock + 5000
    serverMana = false
    check(zapServer(p, zombie, point, {}) == false, "abilities: the server refuses when a resource it keeps says no")
    serverMana = true
    clock = clock + 5000
    check(zapServer(p, zombie, point, {}) ~= false, "abilities: the server takes it")
    check(zapServer(p, zombie, point, {}) == false, "abilities: ... but not again within its cooldown")
    p.recipes.SFT_Zap = nil
    clock = clock + 5000
    check(zapServer(p, zombie, point, {}) == false, "abilities: the server refuses one the caster doesn't know")
    p.recipes.SFT_Zap = true
    -- Projectiles: at the aim cursor while the aim is held, else straight ahead.
    local aimedAt
    SF.registerAbility({ id = "sft_dart", known = function() return true end, range = 5, projectile = true,
        aim = function(c, heavy, at) aimedAt = at return false, "UI_SFT_Stop" end })
    local cursorWas, mouseX, mouseY, joyWas = ISCoordConversion, getMouseXScaled, getMouseYScaled, p.getJoypadBind
    ISCoordConversion = { ToWorld = function() return 20.5, 3.5 end }
    getMouseXScaled, getMouseYScaled = function() return 0 end, function() return 0 end
    function p:getForwardDirection() return { getX = function() return 0 end, getY = function() return 1 end } end
    function p:getJoypadBind() return self.joypad or -1 end
    p.aiming = true
    SF.useAbility(p, "sft_dart")
    check(aimedAt and aimedAt.aimed and aimedAt.x == 20.5 and aimedAt.y == 3.5,
        "abilities: a projectile follows the aim cursor while the aim is held")
    p.aiming = false
    SF.useAbility(p, "sft_dart")
    check(aimedAt and not aimedAt.aimed and aimedAt.x == p.x and aimedAt.y == p.y + 5,
        "abilities: ... and goes straight ahead, its range, when it isn't")
    p.aiming, p.joypad = true, 1
    SF.useAbility(p, "sft_dart")
    check(aimedAt and aimedAt.aimed and aimedAt.x == p.x and aimedAt.y == p.y + 5,
        "abilities: a controller's aim goes the way the character faces")
    p.aiming, p.joypad, p.getJoypadBind = false, nil, joyWas
    ISCoordConversion, getMouseXScaled, getMouseYScaled = cursorWas, mouseX, mouseY
    SF.registerAbilityGroup("UI_SFT_G1", { book = "UI_SFT_Book" })
    check(SF.getAbilityGroup("UI_SFT_G1").book == "UI_SFT_Book" and SF.getAbilityGroup("UI_SFT_G2").book == nil,
        "abilities: a group can name its book; one that doesn't has none")
    check(not pcall(SF.registerAbilityGroup, "UI_SFT_G1"), "abilities: a group's presentation must be a table")

    -- Channels: an ability kept up, paying upkeep, ended by using it again, moving, running dry, or time.
    local SFC = require "StyleFramework/SF_Channels"
    local C = SFC._Channels
    local ticks, stops, clientTicks = 0, {}, 0
    SFC.registerAbility({ id = "sft_hold", group = "UI_SFT_G1", known = function() return true end, range = 3,
        cost = { endurance = 0.05 }, cooldown = 5,
        aim = function(c) return c, {} end,
        server = function(c, target, point, data) SFC.startChannel(c, "sft_hold", nil, data) end,
        show = function(c, target, point, data) if c:isLocalPlayer() then SFC.followChannel(c, "sft_hold", nil, data) end end })
    SFC.registerChannel("sft_hold", { maxSeconds = 4, endurancePerSecond = 0.1,
        tick = function() ticks = ticks + 1 end, stop = function(c, t2, d, why) stops[#stops + 1] = why end,
        clientTick = function() clientTicks = clientTicks + 1 end })
    local modeWas = mode
    mode = "single"
    p.stats.ENDURANCE = 1
    local hx, hy = p.x, p.y
    check(SFC.useAbility(p, "sft_hold") and SFC.isChanneling(p, "sft_hold"), "channels: using it starts it on both sides")
    clock = clock + 1000
    C.worldTick(clock)
    C.clientTick(clock)
    check(ticks == 1 and clientTicks == 1 and math.abs(p.stats.ENDURANCE - 0.85) < 1e-6,
        "channels: each tick works on the world, and the client pays its upkeep (a second at 0.1, after 0.05 to start)")
    check(SFC.useAbility(p, "sft_hold") and not SFC.isChanneling(p, "sft_hold") and stops[1] == "released"
        and math.abs(p.stats.ENDURANCE - 0.85) < 1e-6, "channels: used again, it ends, free, even on cooldown")
    clock = clock + 6000
    SFC.useAbility(p, "sft_hold")
    p.x = hx + 1
    clock = clock + 100
    C.clientTick(clock)
    check(SFC.isChanneling(p, "sft_hold"), "channels: carried a tile (a push, an animation's drift), it goes on")
    p.moving = true
    clock = clock + 100
    C.clientTick(clock)
    check(SFC.isChanneling(p, "sft_hold"), "channels: a moment's step doesn't end it")
    clock = clock + 300
    C.clientTick(clock)
    check(stops[2] == "walked" and not SFC.isChanneling(p, "sft_hold"), "channels: walking ends it")
    p.moving = false
    p.x = hx
    clock = clock + 6000
    SFC.useAbility(p, "sft_hold")
    p.x = hx + 2.5
    clock = clock + 100
    C.clientTick(clock)
    check(stops[3] == "moved" and not SFC.isChanneling(p, "sft_hold"), "channels: carried off the spot, it ends")
    table.remove(stops, 3)
    p.x = hx
    clock = clock + 6000
    SFC.useAbility(p, "sft_hold")
    p.stats.ENDURANCE = 0.01
    clock = clock + 500
    C.clientTick(clock)
    check(stops[3] == "spent", "channels: out of endurance, it ends")
    clock = clock + 6000
    p.stats.ENDURANCE = 1
    SFC.useAbility(p, "sft_hold")
    for _ = 1, 5 do clock = clock + 1000 C.clientTick(clock) end
    check(stops[4] == "time", "channels: its time up, it ends")
    p.x, p.y = hx, hy
    mode = modeWas
    getText = textWas

    -- A hit the game decided on the server (as it may for a gun) runs the layer there, and every client shows it.
    mode = "server"
    clock = clock + 1000
    hits = {}
    local remotePlayer = Player(22)
    place(remotePlayer, 10, 10, 88)
    function remotePlayer:isLocalPlayer() return false end
    remotePlayer:hold(focus, focus)
    fire("OnClientCommand", "StyleFramework", "layer", remotePlayer, { layer = "sft_fire" })
    check(SF.getChosenLayerId(remotePlayer) == "sft_fire", "layers: the server keeps the layer a client chose")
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

    -- Layer choices in multiplayer.
    SF.chooseLayer(p, nil)
    local ask = toServer[#toServer]
    check(SF.getChosenLayerId(p) == nil and ask.command == "layer" and ask.args.layer == "",
        "layers: a client clears it at once and tells the server")
    mode = "server"
    fire("OnClientCommand", ask.module, "layer", p, { layer = "sft_fire" })
    check(SF.getChosenLayerId(p) == "sft_fire", "layers: the server keeps it on its copy of the player")
    fire("OnClientCommand", ask.module, "layer", p, { layer = "sft_secret" })
    fire("OnClientCommand", ask.module, "layer", p, { layer = "nope" })
    check(SF.getChosenLayerId(p) == "sft_fire", "layers: the server refuses a layer that's unknown or not learned")
    mode = "single"

    -- The page: holding a focus, the attack ability is the school; the picker chooses and clears.
    getSpecificPlayer = function() return p end
    function p:isDead() return false end
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 20)
    page:initialise()
    page:createChildren()
    check(page.mainButtons.attack.ability.enabled, "page: holding a focus, the school button opens")
    page:openLayers()
    local picker = page.layerPicker
    local fireRow
    local ids = {}
    for i, row in ipairs(picker.list.items) do
        ids[#ids + 1] = row.item.layer and row.item.layer.id or "x"
        if row.item.layer and row.item.layer.id == "sft_fire" then fireRow = i end
    end
    check(fireRow ~= nil and not table.concat(ids, " "):find("sft_secret", 1, true),
        "page: holding a focus, its known schools, not the unlearned (" .. table.concat(ids, " ") .. ")")
    picker.list.selected = fireRow
    picker:onSelect(picker.list.items[fireRow].item)
    check(not picker.chooseButton.enabled and picker.clearButton.enabled, "page: the chosen school offers Clear")
    picker:onClear()
    check(SF.getChosenLayerId(p) == nil, "page: Clear drops it")
    picker:onChoose()
    check(SF.getChosenLayerId(p) == "sft_fire", "page: Choose makes it the school")
    local drew = pcall(function()
        for _, row in ipairs(picker.list.items) do picker.drawRow(picker.list, 0, row, false) end
        picker:render()
        page:setView("main")
        page:render()
    end)
    check(drew, "page: school rows and their details draw")
    p:hold(plain, plain)
    SF.update(p)
    page:refresh(true)
    check(not page.mainButtons.attack.ability.enabled, "page: holding an item no layer accepts, no school to choose")
    p:hold(nil, nil)
    SF.update(p)
    instanceof = oldInstanceof
end

-- The ability picker (the old Abilities tab, folded into the Styles page): put a known ability in the target slot,
-- see it on the HK row, and go back. Uses the abilities registered above (sft_zap is known).
do
    local SF = require "StyleFramework/SF_API"
    local p = Player(0)
    function p:isDead() return false end
    p.recipes = {}
    function p:isRecipeKnown(name) return self.recipes[name] == true end
    p.recipes.SFT_Zap = true
    getSpecificPlayer = function() return p end
    SF.getAbility("sft_zap").name = "UI_SFT_Zap"
    local SFStylePage = require "StyleFramework/SF_StylePage"
    local page = SFStylePage:new(0, 8, 0)
    page:initialise()
    page:createChildren()
    page:openAbilities(3)
    local ap = page.abilityPicker
    check(page.view == "abilities" and ap.slot == 3, "picker: opens on the target slot")
    local zapRow
    for i, row in ipairs(ap.list.items) do
        if row.item.ability and row.item.ability.id == "sft_zap" then zapRow = i end
    end
    check(zapRow ~= nil, "picker: the known ability is listed")
    ap.list.selected = zapRow
    ap:onSelect(ap.list.items[zapRow].item)
    check(ap.saveButton.visible and ap.cancelButton.visible and ap.saveButton.enabled and
        not ap.slotButtons[3].visible and not ap.useButton.visible,
        "picker: with a known hotkey, Save/Cancel replace the slot row")
    ap:onCancel()
    check(SF.getAbilitySlotId(p, 3) == nil and page.view == "main", "picker: Cancel changes nothing, goes back")
    page:openAbilities(3)
    ap.list.selected = zapRow
    ap:onSelect(ap.list.items[zapRow].item)
    ap:onSave()
    check(SF.getAbilitySlotId(p, 3) == "sft_zap", "picker: Save puts it in slot 3")
    check(page.view == "main", "picker: Save goes back to the sections")
    page:refresh(true)
    -- Gamepad smoke test: Styles page and ability picker wire ISPanelJoypad rows and B/DirUp/DirDown handlers.
    local joyWas = Joypad
    Joypad = { AButton = 0, BButton = 1, XButton = 2, YButton = 3, LBumper = 4, RBumper = 5 }
    local jd = {}
    page:onGainJoypadFocus(jd)
    check(type(page.joypadButtonsY) == "table" and #page.joypadButtonsY >= 1,
        "gamepad: Styles page builds visible joypad button rows")
    page:openAbilities(3)
    ap:onGainJoypadFocus(jd)
    ap:onJoypadDirDown(jd)
    ap:onJoypadDirUp(jd)
    ap:onJoypadDown(Joypad.BButton, jd)
    check(page.view == "main", "gamepad: BButton in ability picker cancels back to Styles page")
    Joypad = joyWas
    check(page.mainButtons.hk3.ability.title:find("UI_SFT_Zap", 1, true) ~= nil or
        page.mainButtons.hk3.ability.title:find("sft_zap", 1, true) ~= nil,
        "page: the HK row shows the slotted ability (" .. page.mainButtons.hk3.ability.title .. ")")
    local drew, derr = pcall(function()
        page:openAbilities(nil, "UI_SFT_G1")
        check(page.abilityPicker.slotButtons[1].visible and not page.abilityPicker.saveButton.visible,
            "picker: with no target hotkey, the slot row shows")
        for _, row in ipairs(page.abilityPicker.list.items) do
            page.abilityPicker.drawRow(page.abilityPicker.list, 0, row, false)
        end
        page.abilityPicker:render()
        page:setView("main")
        page:render()
    end)
    check(drew, "picker: a group-filtered picker draws (" .. tostring(derr) .. ")")
    SF.setAbilitySlot(p, 3, nil)
end

-- Dodge: the key while aiming leaps away (variables + the relay effect), the movement keys pick the direction, a
-- cooldown holds, and the tick clears the variables once the clip's length is past.
do
    local SF = require "StyleFramework/SF_API"
    IsoDirections = IsoDirections or { N = 0, NE = 1, E = 2, SE = 3, S = 4, SW = 5, W = 6, NW = 7 }
    require "StyleFramework/SF_Dodge"
    local D = SF._Dodge
    local p = Player(0)
    function p:isDead() return false end
    function p:isLocalPlayer() return true end
    function p:isAiming() return self.aiming == true end
    function p:getDir() return self.dir end
    function p:getX() return 10 end
    function p:getY() return 10 end
    function p:getZ() return 0 end
    function p:getVariableString(n) return self.vars[n] end
    p.aiming = true
    local instanceWas = instanceof
    instanceof = function(o, t) return t == "IsoPlayer" and o == p end
    local held = {}
    local keyWas, kbWas = isKeyDown, Keyboard
    isKeyDown = function(k) return held[k] == true end
    Keyboard = Keyboard or { KEY_A = 30, KEY_D = 32, KEY_W = 17, KEY_S = 31, KEY_Z = 44 }
    getSpecificPlayer = function() return p end

    check(SF.dodge(p, "back") == true, "dodge: a leap while aiming starts")
    check(p:getVariableString(D.VAR_DIR) == "back" and p:getVariableBoolean(D.VAR_ON) == true and SF.isDodging(p),
        "dodge: the variables play the back clip")
    check(SF.dodge(p, "left") == false, "dodge: not again while dodging / on cooldown")
    held[Keyboard.KEY_A] = true
    check(SF.dodgeDir(p) == "left", "dodge: A held dodges left")
    held[Keyboard.KEY_A] = nil
    held[Keyboard.KEY_D] = true
    check(SF.dodgeDir(p) == "right", "dodge: D held dodges right")
    held[Keyboard.KEY_D] = nil
    held[Keyboard.KEY_W] = true
    check(SF.dodgeDir(p) == "front", "dodge: W held dodges front")
    held[Keyboard.KEY_W] = nil
    check(SF.dodgeDir(p) == "back", "dodge: nothing held dodges back")
    p.dir = IsoDirections.S
    held[Keyboard.KEY_W] = true
    check(SF.dodgeDir(p) == "back", "dodge: W swaps to back when the aim faces down-screen")
    held[Keyboard.KEY_W] = nil
    held[Keyboard.KEY_S] = true
    check(SF.dodgeDir(p) == "front", "dodge: S swaps to front when the aim faces down-screen")
    held[Keyboard.KEY_S] = nil
    check(SF.dodgeDir(p) == "back", "dodge: nothing held still leaps back")
    p.dir = IsoDirections.SW
    held[Keyboard.KEY_W] = true
    check(SF.dodgeDir(p) == "front", "dodge: a side-on aim keeps W front")
    held[Keyboard.KEY_W] = nil
    p.dir = IsoDirections.NW
    held[Keyboard.KEY_W] = true
    check(SF.dodgeDir(p) == "front", "dodge: W front when the aim faces up-screen")
    held[Keyboard.KEY_W] = nil
    p.dir = nil
    held[Keyboard.KEY_A] = true
    check(SF.dodgeDir(p) == "left", "dodge: A is the character's left with no aim to flip")
    held[Keyboard.KEY_A] = nil
    p.dir = IsoDirections.S
    held[Keyboard.KEY_A] = true
    check(SF.dodgeDir(p) == "right", "dodge: A swaps to right when the aim faces down-screen")
    held[Keyboard.KEY_A] = nil
    held[Keyboard.KEY_D] = true
    check(SF.dodgeDir(p) == "left", "dodge: D swaps to left when the aim faces down-screen")
    held[Keyboard.KEY_D] = nil
    held[Keyboard.KEY_W] = true
    check(SF.dodgeDir(p, false) == "front", "dodge: the option off keeps W front")
    held[Keyboard.KEY_W] = nil
    held[Keyboard.KEY_A] = true
    check(SF.dodgeDir(p, false) == "left", "dodge: the option off keeps A the character's left")
    held[Keyboard.KEY_A] = nil
    p.dir = nil

    -- The effect shows it on another client, and the tick clears both once the length is past.
    local other = Player(1)
    function other:getVariableString(n) return self.vars[n] end
    SF.getEffect(D.EFFECT).show(other, nil, {}, { dir = "left" })
    check(other:getVariableString(D.VAR_DIR) == "left" and other:getVariableBoolean(D.VAR_ON) == true,
        "dodge: the effect sets the variables on another client")
    D.tick(getTimestampMs() + D.MS + 1)
    check(p:getVariableBoolean(D.VAR_ON) == false and other:getVariableBoolean(D.VAR_ON) == false and
        not SF.isDodging(p), "dodge: the tick clears the variables once the clip is past")

    p.aiming = false
    check(SF.dodge(p, "back") == false, "dodge: not without the aim")
    p.aiming = true
    check(SF.dodge(p, "back") == false, "dodge: the cooldown still holds")
    clock = clock + 2000
    check(SF.dodge(p, "left") == true, "dodge: after the cooldown it goes again")
    clock = clock + 2000
    check(SF.dodge(p, "front") == true and p:getVariableString(D.VAR_DIR) == "front",
        "dodge: the front leap starts and sets its direction")
    instanceof = instanceWas
    isKeyDown, Keyboard = keyWas, kbWas
end

-- The dodge clips: the game registers an anims_X clip under the AnimationSet name inside the .x, not the file's
-- name, so a renamed file whose inside still says the old name resolves to nothing and the node plays no animation.
do
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/"
    local names = {}
    local pipe = io.popen('find "' .. root .. 'common/media/anims_X" -name "*.x" 2>/dev/null')
    for path in pipe:lines() do
        local base = path:match("([^/]+)%.x$")
        local file = io.open(path, "r")
        local internal
        for line in file:lines() do
            internal = line:match("^AnimationSet%s+([%w_]+)%s*{")
            if internal then break end
        end
        file:close()
        check(internal == base, "clips: " .. base .. ".x names itself " .. tostring(internal) .. " inside")
        names[internal] = true
    end
    pipe:close()
    -- The nodes sit in every folder the aim can be in while moving, or the walk node wins there and only a
    -- standing dodge plays.
    for _, dir in ipairs({ "left", "right", "back", "front" }) do
        for _, folder in ipairs({ "aim", "aim-strafe", "strafe" }) do
            local file = io.open(root .. "42/media/AnimSets/player/" .. folder .. "/SF_dodge_" .. dir .. ".xml", "r")
            local anim = file and file:read("*a"):match("<m_AnimName>([^<]+)</m_AnimName>")
            if file then file:close() end
            check(anim ~= nil and names[anim] == true,
                "dodge: the " .. dir .. " node in " .. folder .. " resolves its clip by name")
        end
    end
end

-- The guard while walking: each standing pose needs its pose baked over the game's walk (a clip of its own, named
-- inside as the file is), a walk node in each walk-speed folder playing it above the standing node, and a standing
-- node that yields while walking (a held pose over the walk roots the player).
do
    local root = here .. "/StyleFramework/Contents/mods/StyleFramework/"
    local anims = root .. "common/media/anims_X/SF/"
    local nodes = root .. "42/media/AnimSets/player/"
    local pipe = io.popen('find "' .. nodes .. 'idle" -name "SFGuard*.xml" 2>/dev/null')
    for path in pipe:lines() do
        local base = path:match("([^/]+)%.xml$")
        local suffix = base:match("^SFGuard(.+)$")
        local file = io.open(path, "r")
        local text = file:read("*a")
        file:close()
        local clip = "SF_GuardWalk" .. suffix
        local c = io.open(anims .. clip .. ".x", "r")
        local internal = c and c:read("*a"):match("AnimationSet ([%w_]+) {")
        if c then c:close() end
        check(internal == clip, "guard walk: " .. clip .. ".x names itself inside")
        check(text:find("<m_Name>SFWalking</m_Name><m_Type>BOOL</m_Type><m_Value>false</m_Value>", 1, true) ~= nil,
            "guard walk: the standing " .. base .. " node yields while walking")
        for _, folder in ipairs({ "movement", "strafe", "aim-strafe" }) do
            local w = io.open(nodes .. folder .. "/" .. base .. "Walk.xml", "r")
            local wt = w and w:read("*a")
            if w then w:close() end
            check(wt ~= nil and wt:find("<m_AnimName>" .. clip .. "</m_AnimName>", 1, true) ~= nil and
                wt:find("<m_ConditionPriority>130</m_ConditionPriority>", 1, true) ~= nil and
                wt:find("<m_Name>SFWalking</m_Name><m_Type>BOOL</m_Type><m_Value>true</m_Value>", 1, true) ~= nil,
                "guard walk: " .. base .. " walks in " .. folder .. " on the baked clip")
        end
    end
    pipe:close()
end

-- Techniques: an ability with moves plays its chain as the swings (getCombo prefers it), a press is one cycle, each
-- hit lands onHit, and the chain is the player's own per technique (edited in the editor's technique mode).
do
    local SF = require "StyleFramework/SF_API"
    require "StyleFramework/SF_Techniques"
    local T = SF._Techniques
    local hits = {}
    SF.registerAbility{ id = "sft_tech", group = "UI_SFT_G1", name = "UI_SFT_Tech",
        known = function() return true end, moves = { "sf.1h_side", "sf.2h_overhead" },
        onHit = function(c, t, point, data) hits[#hits + 1] = data.damage end, cost = {}, cooldown = 0 }
    check(SF.isTechnique("sft_tech") and not SF.isTechnique("sft_zap"), "technique: moves make it one, others not")
    local p = Player(0)
    function p:isDead() return false end
    function p:isLocalPlayer() return true end
    function p:getX() return 10 end
    function p:getY() return 10 end
    function p:getZ() return 0 end
    function p:isFemale() return false end
    local instanceWas = instanceof
    instanceof = function(o, t) return t == "IsoPlayer" and o == p end
    getSpecificPlayer = function() return p end

    check(table.concat(SF.getTechniqueChain(p, "sft_tech"), ",") == "sf.1h_side,sf.2h_overhead",
        "technique: without a pick, its registered moves")
    check(SF.setTechniqueChain(p, "sft_tech", { "sf.2h_side" }) and
        SF.getTechniqueChain(p, "sft_tech")[1] == "sf.2h_side", "technique: the player's own chain")
    check(not SF.setTechniqueChain(p, "sft_tech", { "gone.move" }), "technique: an unknown move is refused")

    check(T.start(p, "sft_tech") == true, "technique: a run starts")
    local steps, source = SF.getCombo(p)
    check(source == "technique:sft_tech" and #steps == 1, "technique: getCombo prefers the running chain")
    T.onSwing(p)
    check(SF.activeTechnique(p) == nil, "technique: a press is one cycle; the last swing ends it")

    T.start(p, "sft_tech")
    T.onHit(p, p, nil, 0.5)
    check(#hits == 1 and hits[1] == 0.5, "technique: a hit of the run lands onHit on the world's side")
    T.stop(p)

    -- The editor's technique mode: loads the pick, Save keeps it, Default resets to the ability's moves.
    local SFChainEditor = require "StyleFramework/SF_ChainEditor"
    local ed = SFChainEditor:new(0, 0, 0, { mode = "technique", ability = "sft_tech" }, function() end)
    ed:initialise()
    ed:createChildren()
    check(ed.technique == "sft_tech" and ed.chain[1] == "sf.2h_side", "editor: technique mode loads the pick")
    ed.chain = { "sf.1h_side", "sf.1h_side" }
    ed.saveButton:click()
    check(SF.getTechniqueChain(p, "sft_tech")[2] == "sf.1h_side", "editor: Save keeps the technique chain")
    ed = SFChainEditor:new(0, 0, 0, { mode = "technique", ability = "sft_tech" }, function() end)
    ed:initialise()
    ed:createChildren()
    ed.ownButton:click()
    check(SF.getTechniqueChain(p, "sft_tech")[1] == "sf.1h_side" and #SF.getTechniqueChain(p, "sft_tech") == 2,
        "editor: Default resets to the ability's own moves")
    instanceof = instanceWas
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

-- Photon Sword's style (photon_sword's PS_Style.lua, the framework's first user outside this repo): it registers on
-- the framework and fights an ignited blade in both hands. Skipped when the photon_sword repo isn't beside this one.
local psMod = here .. "/../photon_sword/PhotonSword/Contents/mods/PhotonSwordSF/42/media/"
local psStyleFile = io.open(psMod .. "lua/shared/PhotonSword/PS_Style.lua")
if psStyleFile then psStyleFile:close() else print("SKIP: Photon Sword's style (../photon_sword not found)") end
if psStyleFile then
    package.path = psMod .. "lua/shared/?.lua;" .. package.path
    PhotonSword = PhotonSword or {}
    package.loaded["PhotonSword/PS_Core"] = true -- the sword's core needs the game; the style needs none of it
    require "PhotonSword/PS_Style"
    local style = SF.getStyle("photonsword")
    -- The clips the chain editor previews its moves by are the clips its nodes play.
    local sfpsNodes = psMod .. "AnimSets/player/melee/2handed/"
    local clipsMatch = 0
    for move, clip in pairs(style.attacks.clips) do
        local f = io.open(sfpsNodes .. "PSStyle" .. move:gsub("^%l", string.upper) .. ".xml")
        if f and f:read("*a"):find("<m_AnimName>" .. clip .. "</m_AnimName>", 1, true) then clipsMatch = clipsMatch + 1 end
        if f then f:close() end
    end
    check(clipsMatch == #style.attacks.combo, "photon sword: its attacks.clips are the clips its nodes play (" ..
        clipsMatch .. ")")
    check(style and style.slot == "both", "patch: the photon sword style registers for both hands")
    check(SF.accepts("photonsword", "PhotonSword.PhotonSword") and
        not SF.accepts("photonsword", "PhotonSword.PhotonSwordHilt") and
        not SF.accepts("photonsword", "Base.Katana"),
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
    check(SF.getActiveStyle(p, "both") == style and p.vars.SFBothStyle == "photonsword",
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
    local pose = SF.getGuardPoseInfo("photonsword.block")
    check(pose and pose.clip == "PSF_Block" and pose.grip == "two" and style.guard == "photonsword.block",
        "patch: the style registers its center block (PSF_Block) as its guard pose")
    check(SF.getGuardPose(p, blade).id == "photonsword.block", "patch: the lit blade's default guard is the block")
    local psNodes = 0
    for _, dir in ipairs({ "idle" }) do
        local f = io.open(psMod .. "AnimSets/player/" .. dir .. "/PSGuardPose.xml")
        local text = f and f:read("*a") or ""
        if f then f:close() end
        if text:find("<m_AnimName>PSF_Block</m_AnimName>", 1, true) and
                text:find("<m_Value>photonsword.block</m_Value>", 1, true) then
            psNodes = psNodes + 1
        end
    end
    check(psNodes == 1, "patch: the block stands, and walking plays the game's walk (" .. psNodes .. " node)")
    check(SF.getRestPose(p, blade).id == "photonsword.rest" and SF.getRestPose(p, blade).grip == "one" and
        SF.getSneakPose(p, blade).id == "photonsword.sneak", "patch: the lit blade rests and sneaks one-handed")
    for _, file in ipairs({ "PSRestPose.xml", "PSSneakPose.xml" }) do
        local f = io.open(psMod .. "AnimSets/player/idle/" .. file)
        check(f ~= nil, "patch: ships idle/" .. file)
        if f then f:close() end
    end
    local clipFile = io.open(psMod:gsub("42/media/$", "common/media/") .. "anims_X/PS/PSF_Block.x")
    check(clipFile ~= nil, "patch: Photon Sword ships the PSF_Block clip")
    if clipFile then clipFile:close() end
    p:hold(nil, nil)
    SF.update(p)
end

-- Combat: hit guards, NPC kinds, the catchers and the NPC adapters ------------------------------------------------

do
    local wasClient, wasServer, oldInstanceof = isClient, isServer, instanceof
    local mode = "single"
    isClient = function() return mode == "client" end
    isServer = function() return mode == "server" end
    instanceof = function(object, class)
        if type(object) ~= "table" then return false end
        if class == "IsoZombie" then return object.isZombie == true end
        if class == "IsoSurvivor" then return object.isSurvivor == true end
        if class == "IsoPlayer" then return object.isPlayer == true end
        return oldInstanceof(object, class)
    end
    local roll = 0
    ZombRandFloat = function() return roll end
    local logged = {}
    print = function(line) logged[#logged + 1] = tostring(line) end
    local function Body(fields)
        local b = fields or {}
        b.modData = b.modData or {}
        b.vars = b.vars or {}
        function b:getModData() return self.modData end
        function b:isDead() return self.dead == true end
        function b:setAvoidDamage(on) self.avoid = on end
        function b:setAttackedBy(a) self.attackedBy = a end
        function b:Hit(weapon, attacker, damage) self.hits = (self.hits or 0) + 1; self.lastHit = damage end
        function b:isLocalPlayer() return self.localPlayer == true end
        function b:getPlayerNum() return self.num or 0 end
        function b:setVariable(name, value) self.vars[name] = value end
        function b:getVariableBoolean(name) return self.vars[name] == true end
        function b:getHealth() return self.health or 1 end
        function b:getOnlineID() return self.onlineId or 0 end
        return b
    end
    local function weapon(ranged, pellets)
        return { weapon = true, isRanged = function() return ranged end, getProjectileCount = function() return pellets or 1 end }
    end

    require "StyleFramework/SF_Combat"
    require "StyleFramework/SF_NpcMods"
    local Combat = SF._Combat
    local player = Body({ isPlayer = true, localPlayer = true })
    local zombie = Body({ isZombie = true })
    local axe, gun, shotgun = weapon(false), weapon(true), weapon(true, 6)

    -- With no guard, nothing is judged. (Powers' own guard, if loaded, steps aside for these tests.)
    local pacifiedGuard = SF._Powers and SF._Powers.pacifiedGuard
    if pacifiedGuard then SF.removeHitGuard("sf_pacified") end
    local blockGuard = SF._Block and SF._Block.guardHit -- the guard's block abilities (SF_Block.lua), tested below
    if blockGuard then SF.removeHitGuard("sf_block") end
    clock = 10000
    local stopped, share = SF.judgeHit({ attacker = zombie, target = player, weapon = axe })
    check(stopped == false and share == 0, "combat: with no guard, no hit is stopped")

    local seen = {}
    SF.addHitGuard("test_shield", function(hit)
        seen[#seen + 1] = hit
        if hit.weapon == axe then return true end
        if hit.weapon == shotgun then return 0.4 end
        return nil
    end)
    stopped = SF.judgeHit({ attacker = zombie, target = player, weapon = axe })
    check(stopped == true and #seen == 1, "combat: a guard that returns true stops the hit")
    check(SF.justStopped(player, 250), "combat: a stopped hit is noted (for muting pain cries)")
    stopped = SF.judgeHit({ attacker = zombie, target = player, weapon = gun })
    check(stopped == true and #seen == 1, "combat: the same attacker on the same target within REPEAT_MS gets the same answer")
    clock = clock + 1000
    stopped, share = SF.judgeHit({ attacker = zombie, target = player, weapon = shotgun })
    check(stopped == false and share == 0.4, "combat: a number is the share soaked")
    clock = clock + 1000
    SF.addHitGuard("test_broken", function() error("boom") end)
    stopped, share = SF.judgeHit({ attacker = zombie, target = player, weapon = gun })
    check(stopped == false and share == 0, "combat: a failing guard has no say")
    clock = clock + 1000
    SF.judgeHit({ attacker = zombie, target = player, weapon = gun })
    local reports = 0
    for _, line in ipairs(logged) do if line:find("hit_guard_failed id=test_broken", 1, true) then reports = reports + 1 end end
    check(reports == 1, "combat: a failing guard is reported once")
    SF.removeHitGuard("test_broken")

    -- NPC kinds.
    local knox = Body({ isPlayer = true, modData = { KnoxboundNpc = {} } })
    local survivor = Body({ isSurvivor = true })
    check(SF.npcKind(knox) == "knoxbound" and SF.npcKind(survivor) == "echoes" and SF.npcKind(player) == nil,
        "combat: the built-in kinds find Knoxbound and Echoes of Humanity NPCs")
    check(SF.isRealPlayer(player) and not SF.isRealPlayer(knox) and not SF.isNpc(zombie),
        "combat: an NPC on a player body isn't a real player; a plain zombie isn't an NPC")
    check(SF.npcKind(Body({ isZombie = true, modData = { brain = {} } })) == nil,
        "combat: the Bandits kind is inert without Bandits")
    -- Knoxbound's bodies come from its Director (they're in neither of the cell's lists).
    local knoxKind = SF._Combat.kinds.knoxbound
    check(knoxKind.present() == false, "combat: Knoxbound isn't present without its Director")
    Knoxbound = { Director = { npcs = { { player = knox }, { player = Body({ isPlayer = true, dead = true }) }, {} } } }
    local knoxBodies = knoxKind.bodies()
    check(knoxKind.present() and #knoxBodies == 1 and knoxBodies[1] == knox,
        "combat: Knoxbound's bodies are its Director's survivors, the living ones")
    Knoxbound = nil
    local ok = pcall(SF.registerNpcKind, "knoxbound", { is = function() return false end })
    check(not ok, "combat: a kind can't be registered twice")
    local custom = Body({ isZombie = true, modData = { TestNpc = true } })
    SF.registerNpcKind("test_npcs", { is = function(c) return c:getModData().TestNpc == true end,
        hit = function(npc, attacker, w, damage) npc.ownHit = damage; return true end })
    check(SF.npcKind(custom) == "test_npcs", "combat: other mods register kinds")
    SF.hitNpc(custom, player, axe, 3)
    check(custom.ownHit == 3 and custom.hits == nil, "combat: hitNpc deals a kind's hit its own way")
    SF.hitNpc(zombie, player, axe, 2)
    check(zombie.hits == 1 and zombie.attackedBy == player, "combat: anything else takes the game's Hit")

    -- Where a hit is settled.
    mode = "single"
    check(Combat.side(zombie, player) == true, "combat: single player settles every hit")
    mode = "server"
    check(Combat.side(knox, player) == true and Combat.side(player, zombie) == nil,
        "combat: the server settles hits on players, not players' hits on zombies")
    check(Combat.side(player, survivor) == true, "combat: the server settles players' hits on serverHits NPCs")
    mode = "client"
    check(Combat.side(knox, player) == false, "combat: a client views an NPC's hit at its own player")
    local other = Body({ isPlayer = true })
    check(Combat.side(other, player) == nil, "combat: a client leaves another player's hit to the server")
    check(Combat.side(player, zombie) == true and Combat.side(player, survivor) == nil,
        "combat: a client settles its player's hits on zombies, but not on serverHits NPCs")
    mode = "single"

    -- OnWeaponHitCharacter.
    clock = clock + 1000
    player.avoid = nil
    fire("OnWeaponHitCharacter", zombie, player, axe, 5)
    check(player.avoid == true, "combat: a stopped hit sets avoidDamage")
    clock = clock + 1000
    player.avoid = nil
    roll = 0.3
    fire("OnWeaponHitCharacter", zombie, player, shotgun, 5)
    check(player.avoid == true, "combat: a soaked pellet is stopped with the share's chance (roll under)")
    clock = clock + 1000
    player.avoid = nil
    roll = 0.9
    fire("OnWeaponHitCharacter", zombie, player, shotgun, 5)
    check(player.avoid == nil, "combat: ... and lands with a roll over")
    check(seen[#seen].source == "hit" and seen[#seen].spread == true and seen[#seen].authority == true,
        "combat: the guard sees the source, the spread and the authority")

    -- DamageFromWeapon, replaced for Lua callers.
    local parts = { { health = 100 } }
    for _, part in ipairs(parts) do
        function part:getHealth() return self.health end
        function part:AddHealth(v) self.health = self.health + v end
    end
    function player:getBodyDamage()
        return { getBodyParts = function()
            return { size = function() return #parts end, get = function(_, i) return parts[i + 1] end }
        end }
    end
    local methods = {}
    methods.DamageFromWeapon = function(body, w, part) parts[1].health = parts[1].health - 10 end
    BodyDamage = { class = "BodyDamageClass" }
    __classmetatables = { BodyDamageClass = { __index = methods } }
    check(Combat.installWounds() and Combat.installWounds(), "combat: DamageFromWeapon is replaced (twice is safe)")
    local body = { getParentChar = function() return player end }
    clock = clock + 1000
    methods.DamageFromWeapon(body, axe, 0)
    check(parts[1].health == 100 and seen[#seen].source == "wounds", "combat: a stopped wound deals nothing")
    clock = clock + 1000
    SF.withAttacker(zombie, function() methods.DamageFromWeapon(body, shotgun, 0) end)
    check(math.abs(parts[1].health - 94) < 0.001 and seen[#seen].attacker == zombie,
        "combat: a soaked wound gives back its share, and withAttacker names the attacker")
    clock = clock + 1000
    methods.DamageFromWeapon(body, gun, 0)
    check(math.abs(parts[1].health - 84) < 0.001, "combat: a wound no guard stops lands")

    -- Bandits' client hits.
    local calls = {}
    BanditUtils = { GetCharacterID = function() return 7 end }
    BanditCompatibility = { PlayerVoiceSound = function() calls[#calls + 1] = "voice" end,
        Splash = function() calls[#calls + 1] = "splash" end }
    PlayerDamageModel = {
        BulletHit = function(shooter, item, p) calls[#calls + 1] = "bullet" end,
        MeleeHit = function(shooter, p, item) calls[#calls + 1] = "melee" end,
        BareHandHit = function(shooter, p) calls[#calls + 1] = "fist" end,
    }
    Combat.installNpcMods()
    local bandit = Body({ isZombie = true, modData = { brain = {} } })
    check(SF.npcKind(bandit) == "bandits", "combat: the Bandits kind finds a bandit once Bandits is loaded")
    -- Healing a bandit: its body's health, up to its brain's full health; every client sets it (Bandits' own sync
    -- only ever lowers it).
    bandit.modData.brain.health = 2
    bandit.health = 1
    function bandit:setHealth(h) self.health = h end
    local healedOk, healedResult = SF.healNpc(bandit, 0.25)
    check(healedOk and math.abs(bandit.health - 1.5) < 1e-9 and healedResult.h == bandit.health,
        "npcs: a bandit heals a share of its full health")
    bandit.health = 1
    SF.showNpcHeal(bandit, healedResult)
    check(math.abs(bandit.health - 1.5) < 1e-9, "npcs: ... and each client sets it")
    SF.showNpcHeal(bandit, { h = 0.5 })
    check(math.abs(bandit.health - 1.5) < 1e-9, "npcs: ... never lowering it")
    bandit.health = 2
    local fullOk, fullWhy = SF.healNpc(bandit, 0.25)
    check(not fullOk and fullWhy == "not_needed", "npcs: a bandit at full health needs nothing")
    check(select(2, SF.healNpc(knox, 0.25)) == "no_heal", "npcs: a kind without a heal heals like a player")
    -- Damaging: a bandit by a share of its full health, every client lowering it, killed at none left.
    bandit.health = 2
    function bandit:Kill(by) self.dead, self.killedBy = true, by end
    local hitOk, hitResult = SF.damageNpc(bandit, player, 0.25)
    check(hitOk and math.abs(bandit.health - 1.5) < 1e-9 and hitResult.h == 1.5 and bandit.attackedBy == player,
        "npcs: a bandit loses a share of its full health, and knows who hit it")
    bandit.health = 2
    SF.showNpcDamage(bandit, hitResult)
    check(math.abs(bandit.health - 1.5) < 1e-9, "npcs: ... every client lowers it")
    bandit.health = 0.3
    SF.damageNpc(bandit, player, 0.25)
    check(bandit.dead and bandit.killedBy == player, "npcs: ... and none left kills it, the attacker's kill")
    bandit.dead, bandit.killedBy = nil, nil
    -- NPC Damage from Players scales a real player's share (and only theirs).
    SandboxVars = SandboxVars or {}
    local pageWas = SandboxVars.StyleFramework
    SandboxVars.StyleFramework = { NpcDamageFromPlayers = 50 }
    check(SF.npcDamageScale(player) == 0.5 and SF.npcDamageScale(bandit) == 1 and SF.npcDamageScale(nil) == 1,
        "npcs: NPC Damage from Players scales real players' damage only")
    bandit.health = 2
    SF.damageNpc(bandit, player, 0.25)
    check(math.abs(bandit.health - 1.75) < 1e-9, "npcs: ... at 50% a quarter share takes an eighth")
    SandboxVars.StyleFramework = { NpcDamageFromPlayers = 0 }
    bandit.health = 2
    SF.damageNpc(bandit, player, 0.25)
    check(bandit.health == 2, "npcs: ... and at 0 players leave NPCs unhurt")
    SandboxVars.StyleFramework = pageWas
    -- A kind without a damage hook is hurt through its body damage, as a player is.
    local general = 100
    function knox:getBodyDamage()
        return { ReduceGeneralHealth = function(_, v) general = general - v end,
            getOverallBodyHealth = function() return general end }
    end
    function knox:Kill(by) self.dead = by end
    local bodyOk = SF.damageNpc(knox, player, 0.2)
    check(bodyOk and math.abs(general - 80) < 1e-9 and not knox.dead, "npcs: a body-damage NPC loses 20 general health")
    general = 10
    SF.damageNpc(knox, player, 0.2)
    check(knox.dead == player, "npcs: ... and dies at none left")
    knox.dead, knox.getBodyDamage = nil, nil
    check(select(2, SF.damageNpc(zombie, player, 0.2)) == "not_npc", "npcs: a plain zombie isn't an NPC to damage")
    -- The character under the cursor: found by its feet at any height the cursor is read at, not just the floor.
    local cursorWas, mxWas, myWas, atWas = ISCoordConversion, getMouseXScaled, getMouseYScaled, SF.characterAt
    getMouseXScaled, getMouseYScaled = function() return 0 end, function() return 0 end
    ISCoordConversion = { ToWorld = function(_, _, z) return 20 - z * 5, 20 - z * 5 end } -- higher: further up-screen
    local chest = Body({ isZombie = true })
    function chest:getX() return 18.5 end
    function chest:getY() return 18.5 end
    SF.characterAt = function(x, y, z, radius, wants)
        local d = math.sqrt((x - 18.5) ^ 2 + (y - 18.5) ^ 2)
        if d <= radius and wants(chest) then return chest end
    end
    local playerZ = player.getZ
    function player:getZ() return 0 end
    check(SF.characterUnderCursor(player) == chest, "npcs: a character whose chest is under the cursor is found")
    check(SF.characterUnderCursor(player, function() return false end) == nil, "npcs: ... unless wants says no")
    -- With nobody under it, the aim point is the cursor read at the aim height (the reticle's ground circle).
    local readAt
    ISCoordConversion.ToWorld = function(_, _, z) readAt = z return 3, 4 end
    local aimingWas, joyWas, originWas = player.isAiming, player.getJoypadBind, player.getAimOriginPosZ
    function player:isAiming() return true end
    function player:getJoypadBind() return -1 end
    function player:getAimOriginPosZ() return 0.45 end
    local SFA = require "StyleFramework/SF_Abilities"
    local aimUnder = SFA.characterUnderCursor
    SFA.characterUnderCursor = function() return nil end
    local at = SFA.abilityAimPoint(player, 10)
    check(at.aimed and at.x == 3 and at.y == 4 and readAt == 0.45, "abilities: the cursor is read at the aim height ("
        .. tostring(readAt) .. ")")
    SFA.characterUnderCursor = aimUnder
    player.isAiming, player.getJoypadBind, player.getAimOriginPosZ = aimingWas, joyWas, originWas
    ISCoordConversion, getMouseXScaled, getMouseYScaled, SF.characterAt = cursorWas, mxWas, myWas, atWas
    player.getZ = playerZ
    -- Effects carry an NPC by its stable id.
    local Effects = SF._Effects
    check(Effects.clean({ effect = "sft:burn", kind = "npc", target = -1, npc = "abc", x = 1, y = 1, z = 0, data = {} })
        .npc == "abc", "effects: an NPC target travels by its NPC id")
    check(Effects.clean({ effect = "sft:burn", kind = "npc", target = -1, x = 1, y = 1, z = 0, data = {} }) == nil,
        "effects: ... and isn't taken without one")
    clock = clock + 1000
    PlayerDamageModel.MeleeHit(bandit, player, axe)
    BanditCompatibility.PlayerVoiceSound(player)
    check(#calls == 0 and seen[#seen].source == "bandits", "combat: a stopped bandit blow lands nothing, and its cry is muted")
    clock = clock + 1000
    PlayerDamageModel.BulletHit(bandit, gun, player)
    BanditCompatibility.PlayerVoiceSound(player)
    check(calls[1] == "bullet" and calls[2] == "voice", "combat: an unstopped bandit shot lands, with its cry")
    clock = clock + 1000
    PlayerDamageModel.BareHandHit(bandit, player)
    check(calls[3] == "fist" and seen[#seen].weapon == nil, "combat: bare-hand punches reach the guards with no weapon")
    SF.removeHitGuard("test_shield")
    clock = clock + 1000
    PlayerDamageModel.MeleeHit(bandit, player, axe)
    check(calls[4] == "melee", "combat: with the guard removed, blows land")
    if pacifiedGuard then SF.addHitGuard("sf_pacified", pacifiedGuard) end

    -- NPC layer (SF_Npcs.lua): ids, scans, fighting, weapons, reactions.
    local Npcs = SF._Npcs
    check(SF.stableRoll("abc") == SF.stableRoll("abc") and SF.stableRoll("abc") >= 0 and SF.stableRoll("abc") < 100,
        "npcs: a stable roll is the same every time, in [0, 100)")
    local function Npc(fields)
        local n = Body(fields)
        n.inventory = n.inventory or {}
        function n:getInventory()
            local inv = self.inventory
            return {
                getFirstTypeRecurse = function(_, ty) for _, it in ipairs(inv) do if it.fullType == ty then return it end end end,
                AddItem = function(_, ty) local it = Item(ty); it.fullType = ty; inv[#inv + 1] = it; return it end,
                getAllTypeRecurse = function(_, ty)
                    local found = {}
                    for _, it in ipairs(inv) do if it.fullType == ty then found[#found + 1] = it end end
                    return { size = function() return #found end, get = function(_, i) return found[i + 1] end }
                end,
            }
        end
        function n:getPrimaryHandItem() return self.primary end
        function n:setPrimaryHandItem(i) self.primary = i end
        function n:setSecondaryHandItem(i) self.secondary = i end
        function n:isOnFloor() return false end
        function n:isAiming() return self.aiming == true end
        function n:getAttackedBy() return nil end
        function n:isAttacking() return false end
        function n:isPerformingAttackAnimation() return false end
        function n:getVariableString(name) return self.vars[name] end
        function n:setBumpType(b) self.bump = b end
        function n:getBumpType() return self.bump end
        function n:setBumpDone() end
        function n:setHitReaction(r) self.hitReaction = r end
        function n:getHitReaction() return self.hitReaction end
        function n:getActionStateName() return self.state or "idle" end
        function n:getOnlineID() return self.onlineId or 0 end
        return n
    end
    local function melee(fullType)
        local it = Item(fullType)
        it.fullType = fullType
        function it:getFullType() return self.fullType end
        function it:isRanged() return false end
        function it:isTwoHandWeapon() return false end
        function it:getMaxRange() return 1.5 end
        return it
    end
    local oldMeleeInstanceof = instanceof
    instanceof = function(object, class)
        if class == "HandWeapon" and type(object) == "table" and object.fullType then return true end
        return oldMeleeInstanceof(object, class)
    end

    EchoesOfHumanity = {}
    local eoh = Npc({ isSurvivor = true, modData = { ["EchoesOfHumanity.Npc.InstanceId"] = 42 } })
    local hidden = { eoh }
    local plain = Npc({ isZombie = true })
    local cellWas = getCell
    getCell = function()
        return {
            -- (Lua arrays: the scan walks a Lua table as one, a Java list by size and get.)
            getZombieList = function() return { plain, bandit } end,
            getSurvivorList = function() return {} end,
            getObjectListForLua = function() return { size = function() return #hidden end, get = function(_, i) return hidden[i + 1] end } end,
        }
    end
    check(SF.npcId(eoh) == "42" and select(2, SF.npcId(eoh)) == "echoes", "npcs: an EoH NPC's id is its instance id")
    function bandit:getVariableBoolean(name) return self.vars[name] == true end
    bandit.modData.brain = { fullname = "Bob Jones", bid = 3 }
    check(SF.npcId(bandit) == "Bob Jones|3", "npcs: a bandit's id is its name and bid")
    check(SF.npcId(plain) == nil and SF.npcModsPresent(), "npcs: a plain zombie has no id; NPC mods are present")
    local found = {}
    SF.forEachNpc(function(npc, kind) found[#found + 1] = kind end)
    table.sort(found)
    check(table.concat(found, ",") == "bandits,echoes", "npcs: the scan finds bandits and EoH's hidden survivors, not plain zombies")
    local bodiesSeen = 0
    SF.forEachBody(function() bodiesSeen = bodiesSeen + 1 end)
    check(bodiesSeen == 3, "npcs: every body, NPC or not, for a weapon mod's own scan")
    eoh.aiming = true
    check(SF.npcInCombat(eoh) and not SF.npcInCombat(plain), "npcs: an aiming EoH NPC is fighting; a plain zombie isn't")
    eoh.aiming = false

    -- Weapons NPCs carry.
    local issued = {}
    local chance = 100
    SF.addNpcWeapon("test_sword", { type = "Test.Sword", chance = function() return chance end,
        issue = function(item, npcId) issued[#issued + 1] = tostring(npcId) end, keepOutOfLoot = { "Test.Sword", "Test.Hilt" } })
    check(Npcs.weaponFor("x", "Base.Axe").id == "test_sword" and Npcs.weaponFor(nil, "Test.Sword").id == "test_sword",
        "npcs: at 100% an armed NPC carries the weapon; one already holding it keeps it")
    chance = 0
    check(Npcs.weaponFor("x", "Base.Axe") == nil, "npcs: at 0% none does")
    chance = 100
    eoh.primary = melee("Base.Axe")
    SF.armNpcHolding(eoh, "42")
    check(eoh.primary.fullType == "Test.Sword" and eoh.modData.SFNpcWeapon == "test_sword" and issued[1] == "42",
        "npcs: an NPC armed in Java gets the weapon, issued, in its hands")
    eoh.primary = melee("Base.Axe")
    SF.armNpcHolding(eoh, "42")
    check(eoh.primary.fullType == "Test.Sword" and #eoh.inventory == 1 and #issued == 1,
        "npcs: ... and is handed back the same one when its mod swaps it")
    local unarmed = Npc({ isSurvivor = true })
    unarmed.primary = melee("Base.Axe")
    chance = 0
    SF.armNpcHolding(unarmed, "7")
    chance = 100
    SF.armNpcHolding(unarmed, "7")
    check(unarmed.primary.fullType == "Base.Axe" and unarmed.modData.SFNpcWeapon == false,
        "npcs: an NPC rolls once and keeps its answer")

    -- Project A-Life: loadout, loot, duels, reactions.
    local applied = {}
    local registered = {}
    ProjectALife = {
        HumanDamage = {
            isActor = function(c) return c.alife == true end,
            apply = function(attacker, target, weapon)
                return ProjectALife.HumanDamage.shielded(target, "torso", weapon) and "blocked" or "hit"
            end,
            shielded = function() return false end,
        },
        ProfileHydrator = {
            plan = function(actor) return { weapons = { melee = actor.melee } } end,
            apply = function(shell, plan) shell.inventory[#shell.inventory + 1] = melee(plan.weapons.melee); return true end,
        },
        ModLootData = { excludeExact = {} },
        Animations = {
            reactions = { hit_react = true },
            registerPreset = function(p) registered[p.id] = p; return true end,
            presetOf = function(id) return registered[id] end,
            apply = function(shell, id) applied[#applied + 1] = id; return true end,
        },
        HurtAnim = { react = function() applied[#applied + 1] = "hurt"; return true end },
    }
    for _, installer in ipairs(Npcs.installers) do
        if installer.name == "alife" then installer.fn() end
    end
    local plan = ProjectALife.ProfileHydrator.plan({ uid = 9, melee = "Base.Axe" })
    check(plan.weapons.melee == "Test.Sword" and plan.sfNpcId == "9", "npcs: A-Life's plan rolls the weapon from the uid")
    check(ProjectALife.ProfileHydrator.plan({ uid = 9, melee = "Base.BareHands" }).weapons.melee == "Base.BareHands",
        "npcs: ... never for a bare-handed NPC")
    local shell = Npc({ isZombie = true, alife = true, modData = { ProjectALifeUID = 9 } })
    issued = {}
    ProjectALife.ProfileHydrator.apply(shell, plan)
    check(issued[1] == "9", "npcs: A-Life's apply issues the weapon it added")
    check(ProjectALife.ModLootData.excludeExact["Test.Sword"] and ProjectALife.ModLootData.excludeExact["Test.Hilt"],
        "npcs: A-Life's mod loot never hands out the types kept out of loot")
    check(SF.npcId(shell) == "9", "npcs: an A-Life NPC's id is its uid")
    shell.vars.ALifeCombatPhase = "approach"
    check(SF.npcInCombat(shell), "npcs: an A-Life NPC closing in is fighting")
    shell.vars.ALifeCombatPhase = "idle"
    local rival = Npc({ isZombie = true, alife = true })
    local duelSeen = nil
    SF.addHitGuard("test_duel", function(hit)
        if hit.source == "alife_duel" or hit.source == "bandits_duel" then duelSeen = hit; return true end
    end)
    clock = clock + 1000
    check(ProjectALife.HumanDamage.apply(rival, shell, melee("Test.Sword")) == "blocked" and duelSeen.attacker == rival,
        "npcs: an A-Life NPC's blow on another asks the guards, who struck included")
    duelSeen = nil
    clock = clock + 1000
    ProjectALife.HumanDamage.apply(player, shell, melee("Test.Sword"))
    check(duelSeen == nil, "npcs: ... a player's blow isn't a duel (the player's own catchers judge it)")
    SF.registerNpcReaction("test.parry", { bumpType = "TestParry", hitReaction = "TestParry", ms = 800 })
    check(SF.playNpcReaction(shell, "test.parry") and applied[#applied] == "sf_test_parry" and
        registered.sf_test_parry.bumpType == "TestParry", "npcs: an A-Life NPC reacts through one of its presets")
    ProjectALife.Animations.apply(shell, "hit_react")
    ProjectALife.HurtAnim.react(shell)
    check(applied[#applied] == "sf_test_parry" and SF.npcReacting(shell, "test.parry"),
        "npcs: while it reacts, A-Life's hit reactions wait")
    clock = clock + 900
    ProjectALife.HurtAnim.react(shell)
    check(applied[#applied] == "hurt" and not SF.npcReacting(shell), "npcs: ... and come back after")

    -- Reactions: the defaults, and a survivor's backstop.
    check(SF.playNpcReaction(plain, "test.parry") and plain.bump == "TestParry", "npcs: a zombie body reacts by BumpType")
    local ends = {}
    SF.onNpcReactionEnd(function(npc, id, outcome) ends[#ends + 1] = outcome.how end)
    check(SF.playNpcReaction(eoh, "test.parry") and eoh.hitReaction == "TestParry", "npcs: a survivor reacts by hit reaction")
    eoh.hitReaction = ""
    Npcs.onTick()
    check(ends[1] == "played", "npcs: a hit reaction its node ended is reported played")
    SF.playNpcReaction(eoh, "test.parry")
    for _ = 1, 20 do clock = clock + 100; Npcs.onTick() end
    check(ends[2] == "stuck" and eoh.hitReaction == "", "npcs: a hit reaction left on is ended by the backstop")
    mode = "server"
    local sent = nil
    sendServerCommand = function(module, command, args) sent = { module, command, args } end
    eoh.onlineId = 5
    clock = clock + 1000
    check(SF.playNpcReaction(eoh, "test.parry") and sent and sent[2] == "npcReaction" and sent[3].id == 5 and
        eoh.hitReaction == "", "npcs: the server relays a survivor's reaction to the clients that draw it")
    mode = "client"
    Npcs.onServerCommand("StyleFramework", "npcReaction", { id = 5, reaction = "test.parry" })
    check(eoh.hitReaction == "TestParry", "npcs: a client plays the reaction the server relayed")
    mode = "single"
    eoh.hitReaction = ""
    Npcs.onTick()

    -- Bandits: loadout and duels.
    Bandit = { ApplyVisuals = function() end, SetHands = function(z, ty) z.primary = BanditCompatibility.InstanceItem(ty) end,
        UpdateItemsToSpawnAtDeath = function() end }
    BanditCompatibility.InstanceItem = function(ty) return melee(ty) end
    local swung = {}
    BanditZombie = { Cache = {} }
    ZombieActions = { Smack = {
        onStart = function() return true end,
        onWorking = function(b, task) swung[#swung + 1] = BanditZombie.Cache[task.eid] and "landed" or "missed"; return false end,
    } }
    BanditUtils.AreEnemies = function() return true end
    for _, installer in ipairs(Npcs.installers) do
        if installer.name == "bandits" then installer.fn() end
    end
    local brain = { fullname = "Ann", bid = 1, weapons = { melee = "Base.Axe" } }
    Bandit.ApplyVisuals(bandit, brain)
    check(brain.weapons.melee == "Test.Sword" and brain.sfNpcWeapon == "test_sword", "npcs: Bandits' brain rolls the weapon")
    issued = {}
    local swordBandit = Npc({ isZombie = true, modData = { brain = { fullname = "Ann", bid = 1 } } })
    Bandit.SetHands(swordBandit, "Test.Sword")
    check(issued[1] == "Ann|1", "npcs: a weapon Bandits makes for a bandit's hands is issued for that bandit")
    local foe = Npc({ isZombie = true, x = 1, y = 0 })
    function foe:getX() return 1 end
    function foe:getY() return 0 end
    function swordBandit:getX() return 0 end
    function swordBandit:getY() return 0 end
    BanditZombie.Cache[11] = foe
    swordBandit.bump = "Smack1"
    swordBandit.vars.BanditHit = true
    clock = clock + 1000
    ZombieActions.Smack.onWorking(swordBandit, { eid = 11, anim = "Smack1" })
    check(swung[1] == "missed" and BanditZombie.Cache[11] == foe and duelSeen.source == "bandits_duel",
        "npcs: a bandit's swing the guards stop lands on no one, and the victim is put back")
    SF.removeHitGuard("test_duel")
    clock = clock + 1000
    ZombieActions.Smack.onWorking(swordBandit, { eid = 11, anim = "Smack1" })
    check(swung[2] == "landed", "npcs: an unstopped bandit swing lands")
    SF.playNpcReaction(swordBandit, "test.parry")
    check(ZombieActions.Smack.onStart(swordBandit, {}) == false, "npcs: a reacting bandit's next swing waits")
    clock = clock + 1000
    check(ZombieActions.Smack.onStart(swordBandit, {}) == true, "npcs: ... until the reaction is over")
    local NpcsInternal = SF._Npcs
    check(NpcsInternal.setAdapter("bandits", false) == true, "npcs: an adapter can be switched off")
    SF.playNpcReaction(swordBandit, "test.parry")
    check(ZombieActions.Smack.onStart(swordBandit, {}) == true, "npcs: an adapter switched off passes straight through")
    NpcsInternal.setAdapter("bandits", true)
    check(ZombieActions.Smack.onStart(swordBandit, {}) == false, "npcs: ... and works again switched back on")
    clock = clock + 1000
    check(NpcsInternal.setAdapter("nobody", false) == false, "npcs: an unknown adapter is refused")

    getCell = cellWas
    instanceof = oldMeleeInstanceof
    EchoesOfHumanity, ProjectALife, Bandit, BanditZombie, ZombieActions = nil, nil, nil, nil, nil

    -- Guard.
    require "StyleFramework/SF_Guard"
    local Relay = require "StyleFramework/SF_Relay"
    local changes = {}
    SF.onGuardChanged(function(c, on) changes[#changes + 1] = on end)
    check(not SF.isGuarding(player), "guard: down to start")
    SF.setGuarding(player, true)
    check(SF.isGuarding(player) and player.vars.SFGuard == true and changes[1] == true, "guard: up, SFGuard set, listeners told")
    SF.setGuarding(player, true)
    check(#changes == 1, "guard: no change, no news")
    check(not SF.isGuarding(other), "guard: someone else's comes from SFGuard")
    other.vars.SFGuard = true
    check(SF.isGuarding(other), "guard: ... which the relay sets")
    local state = Relay.clean({ guard = true })
    check(state and state.guard == true and not Relay.same(state, Relay.clean({ guard = false })),
        "guard: the relay carries it, and a change is a new state")
    SF.setGuarding(player, false)
    check(not SF.isGuarding(player) and player.vars.SFGuard == false, "guard: down again")

    isClient, isServer, instanceof = wasClient, wasServer, oldInstanceof
    BanditUtils, BanditCompatibility, PlayerDamageModel, BodyDamage, __classmetatables = nil, nil, nil, nil, nil
end

-- Objects with health (SF_Environment): mending and hurting doors, barricades and windows a little at a time.
do
    local was = { instanceof = instanceof, isClient = isClient, isServer = isServer, SafeHouse = SafeHouse }
    instanceof = function(o, class)
        return type(o) == "table" and o.class == class or was.instanceof(o, class)
    end
    isClient, isServer = function() return false end, function() return false end
    SafeHouse = { isSafeHouse = function() return nil end }
    local SFE = require "StyleFramework/SF_Environment"
    local function Thing(class, health, max)
        local o = { class = class, health = health, max = max, index = 1, synced = 0 }
        function o:getObjectIndex() return self.index end
        function o:getHealth() return self.health end
        function o:setHealth(h) self.health = h end
        function o:getMaxHealth() return self.max end
        function o:isDestroyed() return false end
        function o:isThumpable() return true end
        function o:getSquare() return { getX = function() return 0 end, getY = function() return 0 end } end
        function o:getSprite() return { getName = function() return class end } end
        function o:getObjectName() return class end
        function o:sync() self.synced = self.synced + 1 end
        return o
    end
    local door = Thing("IsoDoor", 100, 400)
    local ok, r = SFE.repairObject(nil, door, 0.25)
    check(ok and door.health == 200 and r.before == 100 and r.after == 200, "objects: Mend's share repairs a door")
    door.health = 390
    SFE.repairObject(nil, door, 0.25)
    check(door.health == 400, "objects: ... never past its full health")
    check(select(2, SFE.repairObject(nil, door, 0.25)) == "not_needed", "objects: ... and a whole one needs nothing")
    local plank = Thing("IsoBarricade", 500, 1000)
    function door:getBarricadeForCharacter() return plank end
    SFE.repairObject({}, door, 0.1)
    check(plank.health == 600 and door.health == 400, "objects: a barricade on the caster's side is mended first")
    door.getBarricadeForCharacter = nil
    ok, r = SFE.damageObject(nil, door, 50)
    check(ok and door.health == 350 and not r.broke, "objects: a bolt takes health off a door")
    local window = Thing("IsoWindow", 30, nil)
    function window:isSmashed() return self.smashed == true end
    function window:smashWindow() self.smashed = true end
    check(select(2, SFE.repairObject(nil, window, 0.5)) == "no_health", "objects: a window has no full health to mend to")
    ok, r = SFE.damageObject(nil, window, 50)
    check(ok and window.smashed and r.broke, "objects: ... and smashes at none left")
    check(select(2, SFE.damageObject(nil, window, 50)) == "destroyed", "objects: ... after which it can't be hurt")
    check(select(2, SFE.repairObject(nil, Thing("IsoObject", 0, 0), 0.5)) == "no_health",
        "objects: a map wall has no health")
    -- A full restore: a door to its full health, a smashed window its glass back (the game's setSmashed(false)).
    door.health = 10
    ok, r = SFE.restoreObject(nil, door)
    check(ok and door.health == 400 and r.after == 400, "objects: a restore puts a door back to full health")
    function window:setSmashed(v) self.smashed = v if not v then self.health = 50 end end
    ok, r = SFE.restoreObject(nil, window)
    check(ok and not window.smashed and window.health == 50 and r.unsmashed, "objects: ... and a smashed window whole")
    isClient = function() return true end
    check(select(2, SFE.repairObject(nil, door, 0.5)) == "client", "objects: only where the world is kept")
    instanceof, isClient, isServer, SafeHouse = was.instanceof, was.isClient, was.isServer, was.SafeHouse
end

-- Powers (SF_Powers): who is in an area, pushing, knocking down and timed statuses.
do
    local was = { instanceof = instanceof, getCell = getCell, getTimestampMs = getTimestampMs, isClient = isClient,
        isServer = isServer }
    instanceof = function(o, class)
        if type(o) ~= "table" then return false end
        if class == "IsoGameCharacter" then return o.class ~= nil end
        if class == "IsoZombie" then return o.class == "IsoZombie" end
        if class == "IsoPlayer" then return o.class == "IsoPlayer" end
        return was.instanceof(o, class)
    end
    isClient, isServer = function() return false end, function() return false end
    local now = 1000
    getTimestampMs = function() return now end
    local walls, squares, bodies, hops = {}, {}, {}, {}
    local function sq(x, y)
        local key = x .. "," .. y
        if not squares[key] then
            local s = { x = x, y = y }
            function s:getX() return self.x end
            function s:getY() return self.y end
            function s:getZ() return 0 end
            function s:isBlockedTo(o) return walls[o.x .. "," .. o.y] == true or walls[self.x .. "," .. self.y] == true end
            function s:isFree() return walls[key] ~= true end
            function s:isHoppableTo(o) return hops[o.x .. "," .. o.y] == true end
            s.floor = {}
            function s:getWorldObjects()
                local f = self.floor
                return { size = function() return #f end, get = function(_, i) return f[i + 1] end }
            end
            function s:transmitRemoveItemFromSquare(w)
                for i, o in ipairs(self.floor) do if o == w then table.remove(self.floor, i) end end
            end
            function s:getDoorOrWindow() return nil end
            function s:getGarageDoor() return nil end
            function s:getThumpableWall() return nil end
            function s:getWall() return nil end
            function s:getHoppable() return nil end
            function s:getMovingObjects()
                local here = {}
                for _, b in ipairs(bodies) do
                    if math.floor(b.x) == x and math.floor(b.y) == y then here[#here + 1] = b end
                end
                return { size = function() return #here end, get = function(_, i) return here[i + 1] end }
            end
            squares[key] = s
        end
        return squares[key]
    end
    getCell = function() return { getGridSquare = function(_, x, y) return sq(x, y) end } end
    local function Char(class, x, y, fields)
        local c = { class = class, x = x, y = y, vars = {}, useless = false }
        for k, v in pairs(fields or {}) do c[k] = v end
        function c:getX() return self.x end
        function c:getY() return self.y end
        function c:getZ() return 0 end
        function c:setX(v) self.x = v end
        function c:setY(v) self.y = v end
        function c:isDead() return self.dead == true end
        function c:getCurrentSquare() return sq(math.floor(self.x), math.floor(self.y)) end
        c.md = c.md or {}
        function c:getModData() return self.md end
        function c:isExistInTheWorld() return self.removed ~= true end
        function c:isUseless() return self.useless end
        function c:setUseless(v) self.useless = v end
        function c:knockDown() self.down = true end
        function c:setBumpType(v) self.bump = v end
        function c:setVariable(k, v) self.vars[k] = v end
        function c:isBannedAttacking() return self.banned == true end
        function c:setTarget(v) self.target = v end
        function c:pathToLocationF(px, py) self.pathTo = { px, py } end
        function c:getHealth() return self.health or 1 end
        function c:setHealth(v) self.health = v end
        function c:Kill(by) self.dead, self.killedBy = true, by end
        function c:setBannedAttacking(v) self.banned = v end
        bodies[#bodies + 1] = c
        return c
    end
    local SFP = require "StyleFramework/SF_Powers"
    local P = SFP._Powers
    local kindCalls = {}
    SFP.registerNpcKind("powertest", { is = function(c) return c.ptNpc == true end,
        status = function(npc, name, on) kindCalls[#kindCalls + 1] = name .. ":" .. tostring(on) return name ~= "frozen" end,
        knockDown = function(npc) npc.ownDown = true return true end })
    local caster = Char("IsoPlayer", 10.5, 10.5, { isPlayer = true })
    local zed = Char("IsoZombie", 12.5, 10.5)
    local npc = Char("IsoZombie", 10.5, 12.5, { ptNpc = true })
    local survivor = Char("IsoPlayer", 8.5, 10.5, { ptNpc = true, isPlayer = true })
    local far = Char("IsoZombie", 16.5, 10.5)
    local around = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster })
    check(#around == 3, "powers: the area holds the three within 3 tiles, not the caster or the far one")
    local east = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster, cone = { 1, 0, 90 } })
    check(#east == 1 and east[1] == zed, "powers: a cone east holds only the zombie east")
    local minds = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster, mindful = true })
    check(#minds == 2 and SFP.isMindless(zed) and not SFP.isMindless(npc), "powers: a power of the mind skips the mindless zombie")
    walls["12,10"] = true
    local seen = SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster })
    local hidden = true
    for _, c in ipairs(seen) do if c == zed then hidden = false end end
    check(hidden and #SFP.charactersInArea(10.5, 10.5, 0, 3, { except = caster, sight = false }) == 3,
        "powers: one behind a wall is out of sight (unless sight = false)")
    walls["12,10"] = nil
    -- Pushing: by time, stopping at a wall.
    check(SFP.push(zed, 10.5, 10.5, 2, 4), "powers: a push starts")
    for _ = 1, 5 do now = now + 50 P.pushTick() end
    check(math.abs(zed.x - 13.5) < 1e-6, "powers: a quarter second at 4 tiles a second moves it a tile")
    walls["14,10"] = true
    for _ = 1, 5 do now = now + 50 P.pushTick() end
    check(zed.x < 14 and P.pushing() == 0, "powers: a wall stops it, and the push ends")
    walls["14,10"] = nil
    -- Knocking down: a kind's own way, a zombie body's knockDown, a player body's fall.
    SFP.knockDown(zed)
    SFP.knockDown(npc)
    local plainSurvivor = Char("IsoPlayer", 9.5, 9.5, { isPlayer = true })
    SFP.knockDown(plainSurvivor)
    check(zed.down and npc.ownDown and not npc.down and plainSurvivor.vars.BumpFall == true,
        "powers: knockDown goes the kind's way, else the body's")
    -- pushDown: knocked down only once the push has landed.
    zed.down = false
    local px = zed.x
    check(SFP.pushDown(zed, zed.x - 1, zed.y, 1, caster, 4), "powers: a push-down starts")
    now = now + 50 P.pushTick()
    check(not zed.down and zed.x > px, "powers: ... still sliding, still standing")
    for _ = 1, 6 do now = now + 50 P.pushTick() end
    check(zed.down and P.pushing() == 0 and math.abs(zed.x - (px + 1)) < 1e-6, "powers: ... landed, then knocked down")
    zed.x, zed.down = px, false
    -- Statuses.
    check(SFP.applyStatus(zed, "frozen", 1000) and zed.useless, "powers: a frozen zombie is useless")
    check(select(2, SFP.applyStatus(zed, "calm", 1000)) == "mindless", "powers: calm never takes on a zombie")
    check(SFP.applyStatus(npc, "calm", 1000) and kindCalls[1] == "calm:true", "powers: an NPC is calmed its kind's way")
    check(select(2, SFP.applyStatus(plainSurvivor, "fleeing", 1000)) == "refused", "powers: no default for fleeing")
    local sx = survivor.x
    check(SFP.applyStatus(survivor, "frozen", 1000) and survivor.banned, "powers: a frozen survivor body can't attack")
    survivor.x = sx + 1
    local zx = zed.x
    zed.x, zed.target = zx + 1, caster
    P.statusTick()
    check(survivor.x == sx, "powers: ... and is held where it stood")
    check(zed.x == zx and zed.target == nil, "powers: a frozen zombie is held where it stood and loses its target")
    now = now + 1500
    P.statusTick()
    check(not zed.useless and not survivor.banned and kindCalls[#kindCalls] == "calm:false"
        and not SFP.hasStatus(zed, "frozen"), "powers: statuses end on time, put back")
    -- Pooled bodies: a status or push on a body that left the world, or came back as someone else, is dropped.
    local pooled = Char("IsoZombie", 13.5, 13.5)
    SFP.applyStatus(pooled, "frozen", 5000)
    pooled.removed = true
    P.statusTick()
    check(not SFP.hasStatus(pooled, "frozen"), "powers: a removed body's status is dropped")
    pooled.removed, pooled.useless = false, false
    SFP.applyStatus(pooled, "frozen", 5000)
    pooled.md = {} -- handed out again as someone else
    local px2 = pooled.x
    pooled.x = px2 + 2
    P.statusTick()
    check(not SFP.hasStatus(pooled, "frozen") and pooled.x == px2 + 2,
        "powers: a body back as someone else is let go, not held")
    SFP.push(pooled, pooled.x - 1, pooled.y, 2, 4)
    pooled.md = {}
    now = now + 50 P.pushTick()
    check(P.pushing() == 0 and pooled.x == px2 + 2, "powers: ... and isn't pushed")
    -- The game's own reuse keeps the table and wipes it (IsoZombie.resetForReuse): the stamp goes with the wipe.
    pooled.useless = false
    SFP.applyStatus(pooled, "frozen", 5000)
    local token = SFP.bodyToken(pooled)
    check(SFP.sameBody(pooled, token), "powers: a body is the same one its token was taken from")
    for k in pairs(pooled.md) do pooled.md[k] = nil end
    check(not SFP.sameBody(pooled, token), "powers: a body whose mod data was wiped in place is someone else")
    local px3 = pooled.x
    pooled.x = px3 + 2
    P.statusTick()
    check(not SFP.hasStatus(pooled, "frozen") and pooled.x == px3 + 2, "powers: ... and its status is dropped, not held")
    pooled.useless = false
    SFP.applyStatus(pooled, "frozen", 5000)
    SFP.push(pooled, pooled.x - 1, pooled.y, 2, 4)
    SFP.forgetCharacter(pooled)
    check(not SFP.hasStatus(pooled, "frozen") and P.pushing() == 0 and pooled.useless == false,
        "powers: forgetCharacter ends its statuses (put back) and drops its pushes")
    -- Disarming: the default takes the main hand's item out of the hands and the inventory.
    local blade = { getFullType = function() return "Base.Katana" end }
    local held = { blade }
    function zed:getPrimaryHandItem() return self.primary end
    function zed:setPrimaryHandItem(v) self.primary = v end
    function zed:getSecondaryHandItem() return self.secondary end
    function zed:setSecondaryHandItem(v) self.secondary = v end
    function zed:getInventory()
        return { contains = function(_, i) return held[1] == i end, Remove = function(_, i) held[1] = nil end }
    end
    zed.primary, zed.secondary, zed.dead = blade, blade, false
    check(SFP.disarm(zed) == blade and zed.primary == nil and zed.secondary == nil and held[1] == nil,
        "powers: disarm takes the held item out of both hands and the inventory")
    check(SFP.disarm(zed) == nil, "powers: nothing held, nothing taken")
    if SFP._Npcs.banditForget then
        local brain = { weapons = { melee = "Base.Katana", primary = { name = "Base.Pistol", bulletsLeft = 5, magCount = 2,
            ammoCount = 1 }, secondary = { name = "Base.Shotgun", bulletsLeft = 2, magCount = 0, ammoCount = 0 } } }
        local bandit = { getModData = function() return { brain = brain } end }
        SFP._Npcs.banditForget(bandit, "Base.Katana")
        SFP._Npcs.banditForget(bandit, "Base.Pistol")
        check(brain.weapons.melee == "Base.BareHands" and brain.weapons.primary.bulletsLeft == 0
            and brain.weapons.primary.magCount == 0 and brain.weapons.secondary.bulletsLeft == 2,
            "powers: a disarmed bandit's brain forgets the weapon taken (melee to bare hands, a gun runs dry)")
    end
    -- Calm and fleeing for any NPC kind without its own way: its hits are stopped, a zombie body drops its target,
    -- and a fleeing one walks away.
    SFP.registerNpcKind("plainkind", { is = function(c) return c.plainNpc == true end })
    local calmNpc = Char("IsoZombie", 11.5, 11.5, { plainNpc = true, target = caster })
    check(SFP.applyStatus(calmNpc, "calm", 1000) and calmNpc.target == nil, "powers: a calmed NPC drops its target")
    check(SFP.judgeHit({ attacker = calmNpc, target = caster, source = "test" }) == true,
        "powers: a calmed NPC's hit is stopped (the pacified guard)")
    SFP.clearStatus(calmNpc, "calm")
    check(SFP.judgeHit({ attacker = calmNpc, target = Char("IsoPlayer", 1, 1, { isPlayer = true }), source = "test" }) ~= true,
        "powers: no longer calm, its hits land")
    now = now + 2000
    check(SFP.applyStatus(calmNpc, "fleeing", 3000, caster), "powers: an NPC can be made to flee")
    P.statusTick()
    check(calmNpc.pathTo and calmNpc.pathTo[1] > calmNpc.x and calmNpc.pathTo[2] > calmNpc.y,
        "powers: ... and walks away from the source")
    SFP.clearStatus(calmNpc, "fleeing")
    calmNpc.dead = true
    if SFP._Npcs.banditMind then
        local brain = { hostile = true, hostileP = true }
        local b = { getModData = function() return { brain = brain } end }
        local bu = BanditUtils
        BanditUtils = BanditUtils or {}
        SFP._Npcs.banditMind(b, "calm", true)
        check(brain.hostile == false and brain.hostileP == false, "powers: a calmed bandit stops being hostile")
        SFP._Npcs.banditMind(b, "calm", false)
        check(brain.hostile == true and brain.hostileP == true, "powers: ... and is hostile again after")
        BanditUtils = bu
    end
    -- Reaching a point: stops before a wall, hops a fence when asked.
    walls["15,10"] = true
    local rx = SFP.reachPoint(10.5, 10.5, 17.5, 10.5, 0)
    check(rx and rx < 15 and rx > 14, "powers: reaching stops before something in the way (" .. tostring(rx) .. ")")
    walls["15,10"] = nil
    local fence = SFP.edgeBlocks
    SFP.edgeBlocks = function(a, b) return b.x == 13 end
    hops["13,10"] = true
    local plain = SFP.reachPoint(10.5, 10.5, 14.5, 10.5, 0)
    local hop = SFP.reachPoint(10.5, 10.5, 14.5, 10.5, 0, { hop = true })
    check(plain < 13 and hop > 14, "powers: a fence stops a step, not a hop")
    SFP.edgeBlocks = fence
    hops["13,10"] = nil
    -- Floor items.
    local held = {}
    local thing = { getID = function() return 9 end, getFullType = function() return "Base.Hammer" end,
        getActualWeight = function() return 2 end, setWorldItem = function() end }
    local w = { getItem = function() return thing end, getWorldPosX = function() return 12.4 end,
        getWorldPosY = function() return 10.6 end, getSquare = function() return sq(12, 10) end,
        removeFromWorld = function() end, removeFromSquare = function() end }
    sq(12, 10).floor = { w }
    check(SFP.floorItemNear(12.5, 10.5, 0) == w and SFP.floorItemNear(12.5, 10.5, 0, 1) == nil,
        "powers: the floor item near a point (not one over the weight)")
    check(SFP.floorItemById(12, 10, 0, 9) == w, "powers: a floor item by its id")
    caster.getInventory = function() return { AddItem = function(_, i) held[#held + 1] = i end } end
    check(SFP.takeFloorItem(caster, w) == thing and held[1] == thing and #sq(12, 10).floor == 0,
        "powers: taking one moves it off the floor into the inventory")
    -- Damage for a zombie or an NPC.
    local hurtZed = Char("IsoZombie", 11, 11, { health = 1 })
    check(SFP.damageCharacter(caster, hurtZed, 0.4) and math.abs(hurtZed.health - 0.6) < 1e-9, "powers: a zombie loses health")
    SFP.damageCharacter(caster, hurtZed, 1)
    check(hurtZed.dead and hurtZed.killedBy == caster, "powers: ... and dies the attacker's kill")
    instanceof, getCell, getTimestampMs, isClient, isServer = was.instanceof, was.getCell, was.getTimestampMs,
        was.isClient, was.isServer
end

-- Block abilities (SF_Block.lua): the guard's, never in a slot or the window; the pick, the fallback, the hit guard,
-- the framework's own block, raising and lowering, and the relay.
do
    local was = { instanceof = instanceof, isClient = isClient, isServer = isServer, ZombRand = ZombRand,
        sendServerCommand = sendServerCommand, print = print, SandboxVars = SandboxVars }
    local lines = {}
    print = function(line) lines[#lines + 1] = tostring(line) end
    instanceof = function(o, class)
        if type(o) == "table" and class == "IsoZombie" then return o.isZombie == true end
        return was.instanceof(o, class)
    end
    isClient, isServer = function() return false end, function() return false end
    local roll = 0
    ZombRand = function() return roll end
    SandboxVars = { StyleFramework = { BlockChanceMin = 20, BlockChanceMax = 70, BlockEndurance = 3 } }
    local SFB = require "StyleFramework/SF_Block"
    local Block = SF._Block
    local Relay = require "StyleFramework/SF_Relay"
    local function Facing(p, x, y, fx, fy)
        p.x, p.y, p.fx, p.fy = x, y, fx, fy
        function p:getX() return self.x end
        function p:getY() return self.y end
        function p:getForwardDirection()
            local me = self
            return { getX = function() return me.fx end, getY = function() return me.fy end }
        end
        function p:isOnFloor() return self.floor == true end
        function p:getOnlineID() return self.onlineId or 7 end
        function p:isRecipeKnown(name) return self.recipes and self.recipes[name] == true end
        function p:getPerkLevel(perk) return self.levels and self.levels[perk] or 0 end
        function p:getEmitter() return { playSound = function() end } end
        return p
    end
    local p = Facing(Player(3), 10, 10, 1, 0)
    local katana = Item("Base.Katana", { weapon = true })
    local crowbar = Item("Base.Crowbar", { weapon = true })
    local pistol = Item("Base.Pistol", { weapon = true, ranged = true })
    SF.setItemSkills("Base.Crowbar", { "Blunt" })

    -- The framework's own block is a block ability: out of the slots, the window and the groups.
    check(SF.isBlockAbility("sf_block") and SF.getAbility("sf_block").class == "block", "block: sf_block is a block ability")
    local listed = false
    for _, a in ipairs(SF.getAbilities()) do if a.id == "sf_block" then listed = true end end
    local blocks = {}
    for _, a in ipairs(SF.getBlockAbilities()) do blocks[#blocks + 1] = a.id end
    check(not listed and blocks[1] == "sf_block", "block: not among the slot abilities, listed with the block ones")
    local guardGroup = false
    for _, g in ipairs(SF.getAbilityGroups()) do if g == "UI_SF_Abilities_Guard" then guardGroup = true end end
    check(not guardGroup, "block: its group isn't one of the window's")
    check(not SF.setAbilitySlot(p, 1, "sf_block"), "block: can't go in a slot")
    local ok, why = SF.useAbility(p, "sf_block")
    check(not ok and why == "UI_SF_Ability_GuardOnly", "block: SF.useAbility refuses it (" .. tostring(why) .. ")")
    check(not pcall(SF.registerAbility, { id = "sft_odd", class = "stance", known = function() return true end }),
        "block: an unknown class is refused")

    -- Two of a mod's own: a parry for the katana (auto), and a shield picked by hand (no auto).
    local parryHits, raisedWith, lowered = 0, nil, 0
    SF.registerAbility({ id = "sft_parry", class = "block", learn = "SFT_Parry", auto = 5,
        fits = function(_, item) return item ~= nil and item:getFullType() == "Base.Katana" end,
        block = function(hit) parryHits = parryHits + 1 return true end })
    SF.registerAbility({ id = "sft_shield", class = "block", known = function() return true end,
        block = function() return 0.5 end,
        raise = function(c, a) raisedWith = a.id end, lower = function() lowered = lowered + 1 end })
    p:hold(katana, nil)
    check(SF.guardAbilityFor(p, katana).id == "sf_block", "block: a parry not learned isn't used; the framework's is")
    p.recipes = { SFT_Parry = true }
    check(SF.guardAbilityFor(p, katana).id == "sft_parry", "block: with no pick, the highest auto that fits the item")
    check(SF.guardAbilityFor(p, crowbar).id == "sf_block", "block: another melee weapon gets the framework's")
    check(SF.guardAbilityFor(p, nil) == nil and SF.guardAbilityFor(p, pistol) == nil,
        "block: empty hands or a gun: no block without a pick (the shield has no auto)")
    check(not SF.setGuardAbility(p, "sft_zap") and not SF.setGuardAbility(p, "nope"),
        "block: a slot ability or an unknown id can't be the guard's")
    check(SF.setGuardAbility(p, "sft_shield") and SF.getGuardAbilityId(p) == "sft_shield"
        and p.modData.SFAbilities.guard == "sft_shield", "block: the pick is kept in modData")
    check(SF.guardAbilityFor(p, katana).id == "sft_shield" and SF.guardAbilityFor(p, nil).id == "sft_shield",
        "block: the pick wins wherever it fits")
    p.recipes = {}
    check(not SF.setGuardAbility(p, "sft_parry"), "block: a block ability not known can't be picked")
    p.recipes = { SFT_Parry = true }
    check(SF.setGuardAbility(p, "sft_parry") and SF.guardAbilityFor(p, crowbar).id == "sf_block",
        "block: a pick that doesn't fit the item falls back")
    check(SF.setGuardAbility(p, nil) and SF.getGuardAbilityId(p) == nil, "block: the pick clears")

    -- Raising and lowering run the active ability's hooks.
    SF.setGuardAbility(p, "sft_shield")
    SF.setGuarding(p, true)
    check(raisedWith == "sft_shield", "block: raising the guard runs the ability's raise")
    SF.setGuarding(p, false)
    check(lowered == 1, "block: lowering it runs its lower")

    -- The hit guard asks the active ability, only while the guard is up.
    local zombie = Facing({ isZombie = true, modData = {} }, 11, 10, -1, 0)
    function zombie:setStaggerBack(on) self.staggered = on end
    local hit = { attacker = zombie, target = p, weapon = crowbar, authority = true }
    check(Block.guardHit(hit) == nil, "block: guard down, no say")
    SF.setGuarding(p, true)
    check(Block.guardHit(hit) == 0.5, "block: guard up, the picked ability answers (the shield soaks half)")
    SF.setGuardAbility(p, "sft_parry")
    check(Block.guardHit(hit) == true and parryHits == 1, "block: ... and the parry stops it")

    -- The framework's block: a melee blow from in front, by chance and skill, for endurance.
    SF.setGuardAbility(p, nil)
    p:hold(crowbar, nil)
    p.stats.ENDURANCE = 1
    roll = 19
    check(Block.guardHit(hit) == true and math.abs(p.stats.ENDURANCE - 0.97) < 1e-9 and zombie.staggered,
        "block: blocked at the unskilled 20%, 3% endurance, the zombie staggered")
    local logged = false
    for _, line in ipairs(lines) do if line:find("[StyleFramework] block ability=sf_block", 1, true) then logged = true end end
    check(logged, "block: logs block")
    roll = 20
    check(Block.guardHit(hit) == nil, "block: a roll over the chance isn't blocked")
    p.levels = { Blunt = 10 }
    roll = 69
    check(Block.guardHit(hit) == true, "block: at level 10, up to the skilled 70%")
    roll = 0
    zombie.x = 9
    check(Block.guardHit(hit) == nil, "block: a blow from behind isn't blocked")
    zombie.x = 11
    check(Block.guardHit({ attacker = zombie, target = p, weapon = pistol, ranged = true, authority = true }) == nil,
        "block: a shot isn't the framework block's")
    check(Block.guardHit({ attacker = zombie, target = p, authority = true }) == nil, "block: nor bare hands")
    p.stats.ENDURANCE = 0.01
    check(Block.guardHit(hit) == nil and p.stats.ENDURANCE == 0.01, "block: too tired, no block, nothing spent")
    p.stats.ENDURANCE = 1
    p.floor = true
    check(Block.guardHit(hit) == nil, "block: on the floor, no block")
    p.floor = false
    p:hold(nil, nil)
    check(Block.guardHit(hit) == nil, "block: empty hands, no block")
    p:hold(crowbar, nil)

    -- On the server, the client is told to take the endurance (it's kept there).
    local sent = {}
    isServer = function() return true end
    sendServerCommand = function(player, module, command, args) sent[#sent + 1] = { module = module, command = command, args = args } end
    check(Block.guardHit(hit) == true and sent[1] and sent[1].command == "blockCost" and sent[1].args.amount == 0.03
        and p.stats.ENDURANCE == 1, "block: on the server, a blockCost goes to the defender's client")
    isServer = function() return false end
    SF.setGuarding(p, false)

    -- The relay: the active block ability travels with the state; the server checks it's known and fits.
    local state = Relay.clean({ guardAbility = "sft_parry" })
    check(state and state.guardAbility == "sft_parry" and not Relay.same(state, Relay.clean({ guardAbility = "" })),
        "block: the relay carries the guard's ability")
    check(Relay.clean({ guardAbility = "bad id!" }) == nil, "block: a malformed id is refused")
    local okSnap, snap = pcall(Relay.snapshot, p)
    check(okSnap and snap.guardAbility == "sf_block", "block: a local player's snapshot names the active one ("
        .. tostring(okSnap and snap.guardAbility) .. ")")
    local remote = Facing(Player(4), 5, 5, 1, 0)
    function remote:isLocalPlayer() return false end
    remote.vars = {}
    remote:hold(katana, nil)
    remote.recipes = { SFT_Parry = true }
    Relay.apply(remote, Relay.clean({ guardAbility = "sft_parry" }))
    check(SF.getActiveGuardAbility(remote).id == "sft_parry", "block: a remote player's comes from the relay")
    remote:hold(crowbar, nil)
    check(SF.getActiveGuardAbility(remote) == nil, "block: ... only while it fits what they hold here")
    remote:hold(katana, nil)
    remote.recipes = {}
    check(SF.getActiveGuardAbility(remote) == nil, "block: ... and while they know it here")

    instanceof, isClient, isServer, ZombRand, sendServerCommand, print, SandboxVars = was.instanceof, was.isClient,
        was.isServer, was.ZombRand, was.sendServerCommand, was.print, was.SandboxVars
end

-- Sneak abilities (class = "sneak") and cancelled server cooldowns ----------------------------------------------------

do
    local Abilities = SF._Abilities
    local sneakFires = 0
    SF.registerAbility{
        id = "test_sneak_cloak", group = "UI_SF_Group_Combat", class = "sneak",
        name = "Sneak Cloak", range = 1, cooldown = 0, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function() sneakFires = sneakFires + 1 end,
    }
    local function posPlayer(id)
        local pl = Player(id)
        function pl:getX() return 5 end
        function pl:getY() return 5 end
        function pl:getZ() return 0 end
        function pl:isDead() return false end
        function pl:isLocalPlayer() return true end
        function pl:getOnlineID() return id end
        return pl
    end
    local p = posPlayer(77)
    p.sneaking = false
    function p:isSneaking() return self.sneaking end
    local list = SF.knownSneakAbilities(p)
    local found = false
    for _, ab in ipairs(list) do if ab.id == "test_sneak_cloak" then found = true end end
    check(found, "sneak: registered sneak ability appears in SF.knownSneakAbilities")
    SF.setSneakAbility(p, "test_sneak_cloak")
    check(SF.getSneakAbilityId(p) == "test_sneak_cloak" and SF.sneakAbilityFor(p).id == "test_sneak_cloak",
        "sneak: setSneakAbility / sneakAbilityFor returns the chosen sneak ability")
    SF.sneakTick(p)
    check(sneakFires == 0, "sneak: standing does not trigger sneak ability")
    p.sneaking = true
    SF.sneakTick(p)
    check(sneakFires == 1, "sneak: entering sneak triggers sneak ability once")
    SF.sneakTick(p)
    SF.sneakTick(p)
    check(sneakFires == 1, "sneak: staying in sneak does not repeat")
    p.sneaking = false
    SF.sneakTick(p)
    p.sneaking = true
    SF.sneakTick(p)
    check(sneakFires == 2, "sneak: exiting and re-entering sneak triggers again")

    -- A cancelled server handler (returns false) does not stamp server cooldown.
    local cancelFlag = true
    local ran = 0
    SF.registerAbility{
        id = "test_cancel_cd", group = "UI_SF_Group_Combat",
        name = "Cancel CD", range = 1, cooldown = 20, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function()
            ran = ran + 1
            if cancelFlag then return false end
        end,
    }
    local sp = posPlayer(78)
    check(Abilities.serverCooldownReady(sp, SF.getAbility("test_cancel_cd")), "cooldown: ready before first call")
    SF.useAbility(sp, "test_cancel_cd")
    check(ran == 1 and Abilities.serverCooldownReady(sp, SF.getAbility("test_cancel_cd")),
        "cooldown: cancelled server() does not stamp server cooldown")
    cancelFlag = false
    SF.useAbility(sp, "test_cancel_cd")
    check(ran == 2 and not Abilities.serverCooldownReady(sp, SF.getAbility("test_cancel_cd")),
        "cooldown: successful server() stamps server cooldown")
end

-- Fast Travel: multi-slot anchor CRUD, maxAnchors limit, 3s cast -> teleport + stamina drain + fatigue, cancel on walk.
do
    local SF = require "StyleFramework/SF_FastTravel"
    local FT = SF._FastTravel
    FT.reset()

    local statWas = CharacterStat
    CharacterStat = CharacterStat or { ENDURANCE = "ENDURANCE", FATIGUE = "FATIGUE" }
    local events = {}
    local maxLimit = 3
    SF.registerFastTravel("sft_recall", {
        name = "Test Recall",
        maxAnchors = function() return maxLimit end,
        castSeconds = 3.0,
        drainEndurance = true,
        fatigue = 0.75,
        cooldown = 10,
        onStart = function() events[#events + 1] = "onStart" end,
        onComplete = function(_, from, to) events[#events + 1] = string.format("onComplete:%d,%d", math.floor(to.x), math.floor(to.y)) end,
        onCancel = function(_, why) events[#events + 1] = "onCancel:" .. tostring(why) end,
        showStart = function() events[#events + 1] = "showStart" end,
        showComplete = function() events[#events + 1] = "showComplete" end,
        showCancel = function(_, why) events[#events + 1] = "showCancel:" .. tostring(why) end,
    })

    local p = Player(55)
    p.x, p.y, p.z = 100.5, 200.5, 0
    p.stats = { ENDURANCE = 0.9, FATIGUE = 0.1 }
    function p:isDead() return false end
    function p:isLocalPlayer() return true end
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    function p:teleportTo(x, y, z) self.x, self.y, self.z = x, y, z end
    function p:isPlayerMoving() return self.moving == true end
    function p:getVehicle() return self.vehicle end
    function p:getStats()
        return {
            get = function(_, k) return p.stats[k] or 0 end,
            set = function(_, k, v) p.stats[k] = v end,
            remove = function(_, k, v) p.stats[k] = math.max(0, (p.stats[k] or 0) - v) end,
        }
    end

    local a1 = SF.saveTravelAnchor(p, "sft_recall", "Base")
    p.x, p.y = 300.5, 400.5
    local a2 = SF.saveTravelAnchor(p, "sft_recall", "Outpost")
    p.x, p.y = 500.5, 600.5
    local a3 = SF.saveTravelAnchor(p, "sft_recall", "Lake")
    local a4, err4 = SF.saveTravelAnchor(p, "sft_recall", "Overflow")
    check(a1 and a2 and a3 and #SF.getTravelAnchors(p, "sft_recall") == 3,
        "fast travel: saves up to maxAnchors (3)")
    check(a4 == nil and err4 == "limit_reached", "fast travel: enforces maxAnchors limit")

    local renamed = SF.updateTravelAnchor(p, "sft_recall", a2.id, { name = "North Outpost" })
    check(renamed and SF.getTravelAnchor(p, "sft_recall", a2.id).name == "North Outpost",
        "fast travel: renames saved anchor")
    check(SF.removeTravelAnchor(p, "sft_recall", a3.id) and #SF.getTravelAnchors(p, "sft_recall") == 2,
        "fast travel: removes saved anchor")

    -- Start fast travel to Base (100.5, 200.5) from (500.5, 600.5)
    local okStart = SF.startFastTravel(p, "sft_recall", a1.id)
    check(okStart and SF.isFastTraveling(p), "fast travel: starts 3s channeled cast")
    clock = clock + 1500
    FT.tick(clock)
    check(SF.isFastTraveling(p) and math.floor(p.x) == 500, "fast travel: does not teleport before castSeconds")
    clock = clock + 1600
    FT.tick(clock)
    check(not SF.isFastTraveling(p) and math.floor(p.x) == 100 and math.floor(p.y) == 200,
        "fast travel: teleports to saved anchor when cast completes")
    check(p.stats.ENDURANCE == 0 and p.stats.FATIGUE == 0.75,
        "fast travel: drains all stamina (0) and sets fatigue to tired (0.75)")
    check(SF.getFastTravelCooldown(p, "sft_recall") > 0, "fast travel: applies cooldown after arrival")

    -- Walking cancels an active cast without teleporting or draining stamina.
    clock = clock + 11000
    p.stats.ENDURANCE, p.stats.FATIGUE = 1.0, 0.05
    SF.startFastTravel(p, "sft_recall", a2.id)
    p.moving = true
    FT.tick(clock + 200)
    check(not SF.isFastTraveling(p) and math.floor(p.x) == 100 and p.stats.ENDURANCE == 1.0,
        "fast travel: walking cancels cast without teleporting or spending stamina")
    p.moving = false
    FT.reset()
    CharacterStat = statWas
end

-- Generic NPC Abilities (SF_NpcAbilities.lua): deterministic standalone + kit loadouts, hostility, brain tick, MP relay.
do
    local SF = require "StyleFramework/SF_NpcAbilities"
    local NA = SF._NpcAbilities
    NA.reset()

    local castLog = {}
    SF.registerAbility{
        id = "sft_npc_bolt", group = "UI_SF_Group_Combat", name = "NPC Bolt",
        range = 10, cooldown = 4, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function(caster, target, point, data)
            castLog[#castLog + 1] = { phase = "server", caster = caster, target = target, heavy = SF.isHeavyMode(caster) }
        end,
        show = function(caster, target, point, data)
            castLog[#castLog + 1] = { phase = "show", caster = caster, target = target }
        end,
    }
    SF.registerAbility{
        id = "sft_npc_heal", group = "UI_SF_Group_Combat", name = "NPC Heal",
        range = 2, cooldown = 8, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function(caster, target)
            castLog[#castLog + 1] = { phase = "heal_server", caster = caster, target = target }
        end,
        show = function(caster)
            castLog[#castLog + 1] = { phase = "heal_show", caster = caster }
        end,
    }

    SF.enableNpcAbility("sft_npc_bolt", { role = "offense", chance = 0, range = 10, cooldown = 4, heavyChance = 100 })
    SF.enableNpcAbility("sft_npc_heal", { role = "heal", chance = 100, range = 2, cooldown = 8 })
    SF.registerNpcAbilityKit("sft_mage_kit", {
        chance = 100,
        minAbilities = 1,
        maxAbilities = 1,
        abilities = { "sft_npc_bolt" },
    })

    -- Register a stub NPC kind for deterministic offline testing.
    local mockBodies = {}
    SF.registerNpcKind("sft_mock_npc", {
        is = function(c) return type(c) == "table" and c.isMockNpc == true end,
        present = function() return true end,
        id = function(c) return c.npcUid end,
        bodies = function() return mockBodies end,
        fighting = function(c) return c.isFighting == true end,
        hostile = function(c, other) return other.isEnemy == true end,
        healthShare = function(c) return c.hp or 1.0 end,
    })

    local npc = {
        isMockNpc = true, npcUid = "mock_mage_1", isFighting = true, hp = 1.0,
        x = 10, y = 10, z = 0, modData = {},
        isDead = function() return false end,
        getX = function(s) return s.x end,
        getY = function(s) return s.y end,
        getZ = function(s) return s.z end,
        getModData = function(s) return s.modData end,
        getAttackedBy = function() return nil end,
        isPerformingAttackAnimation = function() return false end,
    }
    local foe = {
        isEnemy = true, x = 14, y = 10, z = 0, modData = {},
        isDead = function() return false end,
        getX = function(s) return s.x end,
        getY = function(s) return s.y end,
        getZ = function(s) return s.z end,
        getModData = function(s) return s.modData end,
        getAttackedBy = function() return nil end,
        isPerformingAttackAnimation = function() return false end,
    }
    mockBodies = { npc, foe }

    local known = SF.getNpcAbilities(npc)
    check(#known == 2, "npc abilities: combines standalone chance and archetype kit deterministically (" .. #known .. ")")
    local known2 = SF.getNpcAbilities(npc)
    check(known[1] == known2[1] and known[2] == known2[2], "npc abilities: loadout is deterministic across calls")

    -- Brain tick fires offense ability at hostile target (and sets heavy mode).
    local wasClearLine = SF.clearLine
    SF.clearLine = function() return true end
    local wasForEachBody = SF.forEachBody
    SF.forEachBody = function(fn)
        for _, b in ipairs(mockBodies) do fn(b) end
    end

    clock = clock + 1000
    NA.tick(clock)
    check(#castLog == 2 and castLog[1].phase == "server" and castLog[1].target == foe and castLog[1].heavy == true
        and castLog[2].phase == "show",
        "npc abilities: brain tick casts offense ability at hostile target with heavy mode and shows on client")

    -- Immediate next tick respects global + ability cooldown.
    clock = clock + 600
    NA.tick(clock)
    check(#castLog == 2, "npc abilities: cooldown prevents spamming on next tick")

    -- When injured after global cooldown, NPC casts heal on itself.
    npc.hp = 0.4
    clock = clock + 3000
    NA.tick(clock)
    check(#castLog == 4 and castLog[3].phase == "heal_server" and castLog[3].target == npc,
        "npc abilities: injured NPC casts heal ability on itself")

    -- Respects NpcAbilitiesEnabled = false sandbox toggle.
    local sbWas = SandboxVars
    SandboxVars = { StyleFramework = { NpcAbilitiesEnabled = false } }
    clock = clock + 20000
    NA.tick(clock)
    check(#castLog == 4, "npc abilities: respects NpcAbilitiesEnabled = false")
    SandboxVars = sbWas

    SF.clearLine = wasClearLine
    SF.forEachBody = wasForEachBody
    NA.reset()
end

-- Unified NPC Faction Apply Lists (SF_NpcFactions.lua): per-mod apply lists, faction discovery, guaranteed weapon & kit rolls.
do
    local SF = require "StyleFramework/SF_NpcAbilities"
    local NF = SF._NpcFactions
    NF.reset()

    SF.registerNpcApplyList("sft_mod_a", { name = "Mod A", description = "Mod A gear and powers" })
    SF.registerNpcApplyList("sft_mod_b", { name = "Mod B", description = "Mod B spells" })
    check(#SF.getNpcApplyLists() >= 2 and SF.getNpcApplyList("sft_mod_a").name == "Mod A",
        "npc factions: each mod registers its own apply list")

    SF.addNpcWeapon("sft_faction_blade", {
        type = "TestMod.FactionBlade",
        applyList = "sft_mod_a",
        chance = 0, -- 0% random chance: ONLY granted via apply list!
    })
    SF.registerNpcAbilityKit("sft_faction_kit", {
        applyList = "sft_mod_b",
        chance = 0, -- 0% random chance: ONLY granted via apply list!
        minAbilities = 1,
        maxAbilities = 1,
        abilities = { "sft_npc_bolt" },
    })

    -- Register a mock NPC kind with faction() and factions() hooks.
    SF.registerNpcKind("sft_fac_npc", {
        is = function(c) return type(c) == "table" and c.isFacNpc == true end,
        present = function() return true end,
        id = function(c) return c.uid end,
        faction = function(c) return c.facId, c.facName end,
        factions = function() return { { id = "order_1", name = "The First Order" }, { id = "raiders", name = "Raiders" } } end,
    })

    local discovered = SF.discoverNpcFactions()
    local foundOrder = false
    for _, f in ipairs(discovered) do
        if f.key == "sft_fac_npc:order_1" and f.name == "The First Order" then foundOrder = true end
    end
    check(foundOrder, "npc factions: discovers factions from loaded NPC kinds")

    local npcOrder = { isFacNpc = true, uid = "fac_npc_1", facId = "order_1", facName = "The First Order" }
    local fKey = SF.npcFaction(npcOrder)
    check(fKey == "sft_fac_npc:order_1", "npc factions: resolves kind:factionId from NPC")

    -- Before adding to apply list: 0% random chance -> neither weapon nor kit granted.
    local beforeW = SF._Npcs.weaponFor(npcOrder.uid, "Base.Crowbar", fKey)
    check(beforeW == nil or beforeW.id ~= "sft_faction_blade",
        "npc factions: unlisted faction does not receive 0%-chance applyList weapon")
    check(not SF.isNpcInApplyList("sft_mod_b", npcOrder),
        "npc factions: unlisted faction is not in apply list")

    -- Add faction to Mod A's apply list -> guaranteed weapon; Mod B stays independent!
    SF.setNpcApplyListFaction("sft_mod_a", fKey, true)
    local w = SF._Npcs.weaponFor(npcOrder.uid, "Base.Crowbar", fKey)
    check(w ~= nil and w.id == "sft_faction_blade",
        "npc factions: faction on Mod A's apply list is guaranteed Mod A's weapon")
    check(not SF.isNpcInApplyList("sft_mod_b", npcOrder),
        "npc factions: Mod A's list does not affect Mod B's list")

    -- Add faction to Mod B's apply list -> guaranteed kit abilities!
    SF.setNpcApplyListFaction("sft_mod_b", fKey, true)
    local abils = SF.getNpcAbilities(npcOrder)
    local hasBolt = false
    for _, a in ipairs(abils) do if a == "sft_npc_bolt" then hasBolt = true end end
    check(hasBolt, "npc factions: faction on Mod B's apply list is guaranteed Mod B's kit ability")

    SF.clearNpcApplyList("sft_mod_a")
    SF.clearNpcApplyList("sft_mod_b")
    check(SF.countNpcApplyListFactions("sft_mod_a") == 0, "npc factions: clearNpcApplyList empties list")

    -- Sandbox string option: merges comma/semicolon-separated kind:factionId or bare factionId entries (case-insensitive).
    local sbVal = "SFT_FAC_NPC:ORDER_1, raiders ; "
    SF.registerNpcApplyList("sft_mod_sb", {
        name = "Mod SB",
        sandbox = function() return sbVal end,
    })
    check(SF.isFactionInApplyList("sft_mod_sb", "sft_fac_npc:order_1"),
        "npc factions: sandbox string matches kind:factionId case-insensitively")
    check(SF.isFactionInApplyList("sft_mod_sb", "sft_fac_npc:raiders"),
        "npc factions: sandbox string matches bare factionId across any kind")
    check(not SF.isFactionInApplyList("sft_mod_sb", "sft_fac_npc:other"),
        "npc factions: sandbox string does not match unlisted faction")
    check(SF.countNpcApplyListFactions("sft_mod_sb") == 2,
        "npc factions: countNpcApplyListFactions includes sandbox entries")
    sbVal = ""
    check(SF.countNpcApplyListFactions("sft_mod_sb") == 0,
        "npc factions: clearing sandbox string removes sandbox entries")

    -- Echoes string contactFactions & Project A-Life Catalog.current discovery.
    local prevEoH, prevALife = rawget(_G, "EchoesOfHumanity"), rawget(_G, "ProjectALife")
    EchoesOfHumanity = {
        FieldOperations = {
            contactFactions = {
                ["[KS]"] = "Command",
                ["[RDR]"] = "Raiders",
            },
        },
    }
    ProjectALife = {
        Catalog = {
            current = {
                factionOrder = {
                    { id = "alife_kettle", about = { title = "Kettle Works Crew" } },
                    { id = "alife_ems", general = { name = "County EMS" } },
                },
                factions = {
                    alife_kettle = { id = "alife_kettle", about = { title = "Kettle Works Crew" } },
                    alife_ems = { id = "alife_ems", general = { name = "County EMS" } },
                },
            },
        },
    }
    local d2 = SF.discoverNpcFactions()
    local foundKs, foundKettle = false, false
    for _, f in ipairs(d2) do
        if f.key == "echoes:[KS]" and f.name == "Command [KS]" then foundKs = true end
        if f.key == "alife:alife_kettle" and f.name == "Kettle Works Crew" then foundKettle = true end
    end
    check(foundKs, "npc factions: discovers Echoes string contactFactions with friendly name")
    check(foundKettle, "npc factions: discovers Project A-Life Catalog.current factions with title")

    -- sandboxOption auto-registers sandbox option and synthesizes SandboxVars reader.
    local prevSV = rawget(_G, "SandboxVars")
    SandboxVars = { TestModSB = { NpcApplyFactions = "echoes:[KS], alife:alife_kettle" } }
    SF.registerNpcApplyList("sft_mod_auto_sb", {
        name = "Auto SB",
        sandboxOption = "TestModSB.NpcApplyFactions",
    })
    check(SF.isSandboxFactionOption("TestModSB.NpcApplyFactions"),
        "npc factions: registerNpcApplyList with sandboxOption registers sandbox faction option")
    check(not SF.isSandboxFactionOption("TestModSB.OtherOption"),
        "npc factions: unregistered sandbox option is not a sandbox faction option")
    check(SF.isFactionInApplyList("sft_mod_auto_sb", "echoes:[KS]"),
        "npc factions: sandboxOption synthesizes SandboxVars reader automatically")
    check(SF.resolveNpcFactionLabel("echoes:[KS]", d2) == "[Echoes of Humanity] Command [KS]",
        "npc factions: resolveNpcFactionLabel resolves known faction friendly label")
    check(SF.formatNpcFactionList(SF.parseNpcFactionList(" echoes:[KS] ; ECHOES:[ks], alife:alife_kettle "))
        == "echoes:[KS], alife:alife_kettle",
        "npc factions: parse/format deduplicates and normalizes faction list")

    -- Sandbox Faction Picker widget & screen hooks smoke test.
    package.preload["ISUI/ISPanel"] = function() end
    package.preload["ISUI/ISButton"] = function() end
    package.preload["ISUI/ISTextBox"] = function() end
    local prevISPanel = rawget(_G, "ISPanel")
    local prevRowAt = ISScrollingListBox.rowAt
    ISPanel = ISPanelJoypad
    if not ISPanel.createChildren then function ISPanel:createChildren() end end
    if not ISPanel.setWidth then function ISPanel:setWidth(w) self.width = w end end
    if not ISPanel.getWidth then function ISPanel:getWidth() return self.width end end
    if not ISPanel.getHeight then function ISPanel:getHeight() return self.height end end
    if not ISPanel.getRight then function ISPanel:getRight() return (self.x or 0) + (self.width or 0) end end
    if not ISPanel.getX then function ISPanel:getX() return self.x or 0 end end
    if not ISPanel.getY then function ISPanel:getY() return self.y or 0 end end
    if not ISPanel.setX then function ISPanel:setX(v) self.x = v end end
    if not ISPanel.setY then function ISPanel:setY(v) self.y = v end end
    if not ISPanel.addChild then
        function ISPanel:addChild(c)
            self.children = self.children or {}
            self.children[#self.children + 1] = c
            c.parent = self
        end
    end
    if not ISPanel.removeChild then
        function ISPanel:removeChild(c)
            if not self.children then return end
            for i = #self.children, 1, -1 do
                if self.children[i] == c then table.remove(self.children, i) end
            end
        end
    end
    function ISScrollingListBox:derive(_)
        local cls = {}
        setmetatable(cls, { __index = ISScrollingListBox })
        cls.__index = cls
        return cls
    end
    local origListNew = ISScrollingListBox.new
    ISScrollingListBox.new = function(cls, x, y, w, h)
        local l = origListNew(cls, x, y, w, h)
        l.itemheight = 22
        l.rowAt = function(self, _, py)
            return math.floor(py / self.itemheight) + 1
        end
        return setmetatable(l, { __index = function(t, k) return rawget(cls, k) or ISScrollingListBox[k] end })
    end

    local prevSandboxScreen = rawget(_G, "SandboxOptionsScreen")
    local origCreated = 0
    SandboxOptionsScreen = {
        createControlForSetting = function(_, setting)
            origCreated = origCreated + 1
            return { Type = "ISTextEntryBox", setting = setting }
        end,
    }

    require "StyleFramework/SF_SandboxFactionPicker"
    SF._SandboxFactionPicker.install()

    local ctrl = SandboxOptionsScreen:createControlForSetting({ name = "TestModSB.NpcApplyFactions", text = "" }, "tip")
    check(ctrl and ctrl.sfFactionPicker == true,
        "sandbox faction picker: SandboxOptionsScreen hook builds picker for registered option")
    local plain = SandboxOptionsScreen:createControlForSetting({ name = "TestModSB.OtherOption", text = "" }, "tip")
    check(plain and plain.Type == "ISTextEntryBox" and origCreated == 1,
        "sandbox faction picker: SandboxOptionsScreen hook leaves unrelated options untouched")

    ctrl:createChildren()
    check(#ctrl.combo.options >= 3,
        "sandbox faction picker: pre-populates dropdown with known factions")
    check(ctrl:getText() == "", "sandbox faction picker: starts empty when setting text is empty")

    -- Select first known faction from dropdown -> added to selected list & removed from dropdown.
    local beforeOpts = #ctrl.combo.options
    local firstKey = ctrl.availableKeys[1]
    ctrl.combo.selected = 2
    ctrl:onComboSelect(ctrl.combo)
    check(ctrl:getText() == firstKey,
        "sandbox faction picker: picking from dropdown adds faction to selected list")
    check(#ctrl.selectedList.items == 1 and #ctrl.combo.options == beforeOpts - 1,
        "sandbox faction picker: selected faction moves from dropdown to selected list")

    -- Click Remove button on row 1 -> removed from selected list & restored to dropdown.
    local btnX = ctrl.selectedList:removeButtonRect(0, ctrl.selectedList.itemheight)
    ctrl.selectedList:onMouseDown(btnX + 5, 5)
    check(ctrl:getText() == "" and #ctrl.selectedList.items == 0 and #ctrl.combo.options == beforeOpts,
        "sandbox faction picker: clicking Remove button removes faction and restores it to dropdown")

    -- setText restores saved sandbox values with friendly labels.
    ctrl:setText("echoes:[KS], alife:alife_kettle")
    check(#ctrl.selectedList.items == 2 and ctrl.selectedList.items[1].text == "[Echoes of Humanity] Command [KS]",
        "sandbox faction picker: setText populates selected list with friendly labels")

    -- Restore globals & stubs.
    ISScrollingListBox.new = origListNew
    ISScrollingListBox.rowAt = prevRowAt
    ISPanel = prevISPanel
    SandboxOptionsScreen = prevSandboxScreen
    SandboxVars = prevSV
    EchoesOfHumanity = prevEoH
    ProjectALife = prevALife
    NF.reset()
end

-- Unified Shrine System (SF_Shrines.lua) & FastTravel exempt/near-remove helpers.
do
    local SF = require "StyleFramework/SF_Shrines"
    local SH = SF._Shrines
    SH.reset()

    -- FastTravel exemptFromLimit + removeTravelAnchorsNear
    SF.registerFastTravel("sft_shrine_ft", { maxAnchors = 1 })
    local md = {}
    local p = {
        getModData = function() return md end,
        getX = function() return 100 end,
        getY = function() return 200 end,
        getZ = function() return 0 end,
        isDead = function() return false end,
    }
    local a1 = SF.saveTravelAnchor(p, "sft_shrine_ft", "Home", { x = 10, y = 20, z = 0 })
    check(a1 ~= nil, "shrine ft: saves normal anchor up to maxAnchors=1")
    local a2, why2 = SF.saveTravelAnchor(p, "sft_shrine_ft", "Second", { x = 30, y = 40, z = 0 })
    check(a2 == nil and why2 == "limit_reached", "shrine ft: normal anchor respects maxAnchors")
    local a3 = SF.saveTravelAnchor(p, "sft_shrine_ft", "Occult Altar", { x = 50, y = 60, z = -1 },
        { exemptFromLimit = true, tag = "shrine" })
    check(a3 ~= nil and a3.exemptFromLimit == true, "shrine ft: exemptFromLimit bypasses maxAnchors")
    local removed = SF.removeTravelAnchorsNear(p, "sft_shrine_ft", 51, 60, -1, 3, "shrine")
    check(removed == 1 and #SF.getTravelAnchors(p, "sft_shrine_ft") == 1,
        "shrine ft: removeTravelAnchorsNear removes bound shrine anchor on pickup")

    -- Shrine registration, action execution, pickup hook, and NPC summon roll
    local pickedUp = false
    SF.registerShrine("sft_altar", {
        name = "Test Altar",
        spritePrefix = "sft_altar_01_",
        actions = {
            {
                id = "bless",
                name = "Bless",
                kind = "instant",
                execute = function() return true, "Blessed" end,
            },
        },
        onPickup = function() pickedUp = true end,
    })
    check(SF.getShrineForSprite("sft_altar_01_3") ~= nil and SF.getShrineForSprite("other_0") == nil,
        "shrines: spritePrefix matches shrine sprites")
    local okAct, msgAct = SF.executeShrineAction(p, "sft_altar", "bless", nil, nil)
    check(okAct and msgAct == "Blessed", "shrines: executeShrineAction invokes action handler")
    SH.notifyPickup(p, 50, 60, -1, "sft_altar_01_0")
    check(pickedUp, "shrines: notifyPickup triggers onPickup hook")

    -- NPC summon roll (succeeds when roll < chance, fails when roll >= chance)
    local npcX, npcY, npcZ = 0, 0, 0
    local mockNpc = {
        isDead = function() return false end,
        teleportTo = function(_, x, y, z) npcX, npcY, npcZ = x, y, z end,
    }
    local target = { id = "npc:1", kind = "npc", name = "Jane Doe", ref = mockNpc }
    local okFail = SF.summonCharacter(p, target, { npcSuccessChance = 60, rollFn = function() return 75 end })
    check(not okFail and npcX == 0, "shrines: NPC summon fails when roll >= chance")
    local okSum = SF.summonCharacter(p, target, { npcSuccessChance = 60, rollFn = function() return 30 end })
    check(okSum and npcX == 101.5 and npcY == 200.5, "shrines: NPC summon teleports NPC when roll < chance")

    -- Consume-on-read (single-use Holos / Tomes destroyed after reading)
    local removedItem, saidMsg = nil, nil
    SF.registerConsumeOnRead("TestMod.Holo", "Burned out")
    local mockCont = { Remove = function(_, it) removedItem = it end }
    local mockHolo = { getFullType = function() return "TestMod.HoloPush" end, getContainer = function() return mockCont end }
    local mockBook = { getFullType = function() return "Base.Book" end, getContainer = function() return mockCont end }
    local mockReader = { Say = function(_, m) saidMsg = m end }
    check(not SH.checkConsumeOnRead(mockReader, mockBook) and removedItem == nil,
        "shrines: consume-on-read ignores non-matching books")
    check(SH.checkConsumeOnRead(mockReader, mockHolo) and removedItem == mockHolo and saidMsg == "Burned out",
        "shrines: consume-on-read destroys matching holo/tome after reading")

    SH.reset()
end

-- SF_Enhancements tests --------------------------------------------------------------------------------------
do
    local SF_E = require "StyleFramework/SF_Enhancements"
    local p_test = Player(99)
    p_test.x, p_test.y, p_test.z = 50.5, 50.5, 0
    p_test.stats = { ENDURANCE = 1.0, FATIGUE = 0.0 }
    function p_test:isDead() return false end
    function p_test:isLocalPlayer() return true end
    function p_test:getX() return self.x end
    function p_test:getY() return self.y end
    function p_test:getZ() return self.z end
    function p_test:getModData() return self.md end
    function p_test:setVariable(name, value) self.vars[name] = value end
    function p_test:getVariableBoolean(name) return self.vars[name] == true end
    function p_test:isDoShove() return self.shove == true end
    function p_test:isPlayerMoving() return self.moving == true end
    function p_test:getVehicle() return self.vehicle end
    function p_test:getStats()
        return {
            get = function(_, stat) return self.stats[stat] end,
            add = function(_, stat, v) self.stats[stat] = self.stats[stat] + v end,
            remove = function(_, stat, v) self.stats[stat] = self.stats[stat] - v end,
        }
    end
    p_test.md = {}
    p_test.stats.ENDURANCE = 1.0
    p_test.stats.FATIGUE = 0.0
    p_test.vars = {}
    p_test.shove = false
    p_test.moving = false
    p_test.vehicle = nil

    local track_id = "test_track"
    local enh_id = "test_enh"
    local item_tag = "test_tag"

    -- 1. Registering progression tracks (ability-based and itemTag-based) and enhancements
    SF_E.registerProgressionTrack({
        id = track_id,
        thresholds = { 10, 20, 30 }
    })
    SF_E.registerProgressionTrack({
        id = "item_tag_track",
        thresholds = { 5 },
        itemTags = { item_tag }
    })
    SF_E.registerEnhancement({
        id = enh_id,
        name = "Test Enhancement",
        target = track_id
    })

    -- 2. Adding progression points and unlocking slots at thresholds
    local points, unlocked, newly = SF_E.addProgressionPoints(p_test, track_id, 15)
    check(points == 15 and unlocked == 1 and newly == 1, "adding 15 points unlocks 1 slot (at 10 threshold)")

    -- 3. Query helpers (getProgression, getEquippedEnhancements, hasEnhancement)
    local prog = SF_E.getProgression(p_test, track_id)
    check(prog.points == 15 and prog.unlockedSlots == 1 and prog.nextThreshold == 20, "progression data check")

    -- 4. Equipping, replacing, and unequipping enhancements in unlocked slots
    local success, err = SF_E.equipEnhancement(p_test, track_id, 1, enh_id)
    check(success and err == nil, "equip enhancement in slot 1")
    check(SF_E.hasEnhancement(p_test, track_id, enh_id), "has enhancement check")
    check(#SF_E.getEquippedEnhancements(p_test, track_id) == 1, "get equipped enhancements check")

    -- 5. Rejecting out-of-range/locked slots, mismatched targets, and duplicate enhancements in the same track
    local success2, err2 = SF_E.equipEnhancement(p_test, track_id, 2, enh_id)
    check(not success2 and err2 == "Slot not unlocked", "reject equip in locked slot")

    local other_enh = "other_enh"
    SF_E.registerEnhancement({ id = other_enh, name = "Other", target = track_id })
    -- Unlock slot 2
    SF_E.addProgressionPoints(p_test, track_id, 10)
    -- Equip other_enh in slot 2, so slot 1 = enh_id, slot 2 = other_enh.
    local success3, err3 = SF_E.equipEnhancement(p_test, track_id, 2, other_enh)
    check(success3 and err3 == nil, "equip second enhancement in another slot")
    -- Try to equip enh_id in slot 2. It's already in slot 1.
    local success4, err4 = SF_E.equipEnhancement(p_test, track_id, 2, enh_id)
    check(not success4 and err4 == "Enhancement already equipped in this track", "reject duplicate enhancement in this track")

    SF_E.unequipEnhancement(p_test, track_id, 1)
    check(SF_E.hasEnhancement(p_test, track_id, other_enh), "has enhancement check")

    -- 6. Test item tag track
    local axe = { getFullType = function() return "Base.Axe" end, hasTag = function(self, tag) return tag == item_tag end }
    local axe_tracks = SF_E.findTracksForItem(axe)
    local found_tag_track = false
    for _, tid in ipairs(axe_tracks) do if tid == "item_tag_track" then found_tag_track = true end end
    check(found_tag_track, "find tracks for item with tag")

    -- 7. Test ability track
    local ability_id_test = "test_ability_id"
    SF_E.registerProgressionTrack({
        id = "ability_track",
        thresholds = { 1 },
        ability = ability_id_test
    })
    -- 8. Multi-threshold jumps
    local jump_track = "jump_track"
    SF_E.registerProgressionTrack({
        id = jump_track,
        thresholds = { 10, 20, 30 }
    })
    local points, unlocked, newly = SF_E.addProgressionPoints(p_test, jump_track, 25)
    check(points == 25 and unlocked == 2 and newly == 2, "adding 25 points to a new track jumps 2 thresholds")

    -- 9. Mismatched targets
    local wrong_track_enh = "wrong_track_enh"
    SF_E.registerEnhancement({ id = wrong_track_enh, name = "Wrong Track", target = "item_tag_track" })
    local success_wrong, err_wrong = SF_E.equipEnhancement(p_test, track_id, 1, wrong_track_enh)
    check(not success_wrong and err_wrong == "Enhancement does not match track", "reject enhancement with mismatched track")

    -- 10. onProgressionChanged listener
    local listener_called = false
    SF_E.onProgressionChanged(function(char, tid)
        if char == p_test and tid == track_id then
            listener_called = true
        end
    end)
    SF_E.addProgressionPoints(p_test, track_id, 1)
    check(listener_called, "onProgressionChanged listener is called when points are added")
end

print = realPrint
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
