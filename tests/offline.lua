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
CharacterStat = { ENDURANCE = "ENDURANCE", FATIGUE = "FATIGUE", CONSTITUTION = "CONSTITUTION", STRONG = "STRONG",
    AGILE = "AGILE", STEALTH = "STEALTH", FITNESS = "FITNESS" }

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

-- Modular tests: every tests/test_*.lua returns function(T) and is run here with the shared helpers -------------
do
    local T = { check = check, Player = Player, Item = Item, SF = SF, Match = Match, printed = printed,
        realPrint = realPrint, here = here, shared = shared, fire = fire, crowbar = crowbar,
        katana = katana, spear = spear, pistol = pistol, now = function() return clock end,
        advanceClock = function(ms) clock = clock + ms; return clock end }
    -- Starts a fresh capture of what the framework prints (as `printed = {}` inline), returning it.
    T.clearPrinted = function()
        printed = {}
        T.printed = printed
        return printed
    end
    local testsDir = here .. "/tests"
    local files = {}
    local listing = io.popen('ls "' .. testsDir .. '" 2>/dev/null')
    if listing then
        for name in listing:lines() do
            if name:match("^test_.+%.lua$") then files[#files + 1] = name end
        end
        listing:close()
    end
    table.sort(files)
    check(#files > 0, "modular tests: found tests/test_*.lua in " .. testsDir)
    for _, name in ipairs(files) do
        local chunk, loadErr = loadfile(testsDir .. "/" .. name)
        local ok, runner = chunk ~= nil, loadErr
        if chunk then ok, runner = pcall(chunk) end
        check(ok and type(runner) == "function", "modular tests: " .. name .. " loads and returns a function: "
            .. tostring(runner))
        if ok and type(runner) == "function" then
            local ran, runErr = pcall(runner, T)
            check(ran, "modular tests: " .. name .. " runs without error: " .. tostring(runErr))
        end
    end
end

print = realPrint
print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
