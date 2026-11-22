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
        print("FAIL: " .. msg)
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
    return item
end

function instanceof(object, class)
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
    return p
end

-- tostring() on a body location goes through its toString, as Kahlua does for Java objects.
local realTostring = tostring
tostring = function(value)
    if type(value) == "table" and value.toString then return value.toString() end
    return realTostring(value)
end

local SF = require "StyleFramework/SF_API"
local Match = require "StyleFramework/SF_Match"

local katana = Item("Base.Katana", { weapon = true, categories = { "base:longblade" } })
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
    p:hold(katana, katana)
    local l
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

    local ok = pcall(SF.registerStyle, { id = "bad", match = { primry = {} } })
    check(not ok, "registerStyle refuses a bad match")
    ok = pcall(SF.registerStyle, { id = "nomatch" })
    check(not ok, "registerStyle refuses a style without match or matches")
    ok = pcall(SF.registerStyle, { match = { emptyHanded = true } })
    check(not ok, "registerStyle refuses a style without id")
    ok = pcall(SF.registerStyle, { id = "badprio", match = { emptyHanded = true }, priority = "high" })
    check(not ok, "registerStyle refuses a non-number priority")
end

-- Selection ----------------------------------------------------------------------------------------------------

local log = {}
SF.registerStyle{ id = "fists", match = { emptyHanded = true },
    onActivate = function() log[#log + 1] = "+fists" end, onDeactivate = function() log[#log + 1] = "-fists" end }
SF.registerStyle{ id = "blade", match = { primary = { categories = { "base:longblade" } } }, priority = 1,
    onActivate = function() log[#log + 1] = "+blade" end, onDeactivate = function() log[#log + 1] = "-blade" end }
SF.registerStyle{ id = "blade2", match = { primary = { categories = { "base:longblade" } } },
    onActivate = function() log[#log + 1] = "+blade2" end, onDeactivate = function() log[#log + 1] = "-blade2" end }
SF.registerStyle{ id = "secret", match = { emptyHanded = true }, priority = 9, known = function(c) return c.knows end }
local changes = {}
SF.onStyleChanged(function(_, new, old)
    changes[#changes + 1] = (old and old.id or "none") .. ">" .. (new and new.id or "none")
end)

do
    local ok = pcall(SF.registerStyle, { id = "fists", match = { emptyHanded = true } })
    check(not ok, "a duplicate id is refused")

    local p = Player(1)
    SF.initVariables(p)
    check(p.vars.SFActive == false and p.vars.SFStyle == "" and p.vars.SFMove == "" and p.vars.SFCasting == false,
        "initVariables sets every variable")
    SF.update(p)
    check(SF.getActiveStyle(p) and SF.getActiveStyle(p).id == "fists", "empty hands pick fists")
    check(p.vars.SFActive == true and p.vars.SFStyle == "fists", "variables follow the active style")

    p:hold(katana, katana)
    SF.update(p)
    check(SF.getActiveStyle(p).id == "blade", "priority picks blade over blade2")
    check(log[#log - 1] == "-fists" and log[#log] == "+blade", "the old style deactivates before the new activates")
    local candidates = SF.getCandidates(p)
    check(#candidates == 2 and candidates[1].id == "blade" and candidates[2].id == "blade2",
        "candidates are best first")

    SF.choose(p, "blade2")
    check(SF.getActiveStyle(p).id == "blade2", "the player's choice wins over priority")
    p:hold(nil, nil)
    SF.update(p)
    check(SF.getActiveStyle(p).id == "fists", "a choice that doesn't fit is passed over")
    p:hold(katana, katana)
    SF.update(p)
    check(SF.getActiveStyle(p).id == "blade2", "the choice holds when it fits again")
    check(p.modData.StyleFramework.recent[1] == "blade2", "choices persist in modData")

    SF.setEnabled(p, "blade2", false)
    check(SF.getActiveStyle(p).id == "blade", "a disabled style is passed over")
    SF.setEnabled(p, "blade", false)
    check(SF.getActiveStyle(p) == nil and p.vars.SFActive == false and p.vars.SFStyle == "",
        "with no candidate no style is active")
    SF.setEnabled(p, "blade", true)
    SF.setEnabled(p, "blade2", true)
    check(SF.isEnabled(p, "blade2") and p.modData.StyleFramework.disabled.blade2 == nil, "enabling clears the flag")

    p:hold(nil, nil)
    p.knows = true
    SF.refresh(p)
    check(SF.getActiveStyle(p).id == "secret", "known lets a style in")
    p.knows = false
    SF.refresh(p)
    check(SF.getActiveStyle(p).id == "fists", "known = false keeps it out")

    local count = #changes
    SF.update(p)
    check(#changes == count, "an unchanged loadout doesn't re-resolve")

    local ok2 = pcall(SF.choose, p, "nope")
    check(not ok2, "choose refuses an unknown style")

    -- Two local players are tracked apart.
    local q = Player(2)
    q:hold(katana, katana)
    SF.update(q)
    check(SF.getActiveStyle(q).id == "blade" and SF.getActiveStyle(p).id == "fists", "players are separate")

    SF.reset(p)
    check(SF.getActiveStyle(p) == nil, "reset forgets the active style")

    -- Non-players get nothing, and nothing breaks.
    local zombie = { isPlayer = false }
    check(SF.getActiveStyle(zombie) == nil, "a non-player has no style")
    SF.update(zombie)
    SF.markDirty(zombie)
end

-- Failing styles -----------------------------------------------------------------------------------------------

do
    SF.registerStyle{ id = "broken", priority = 50, matches = function() error("boom") end }
    local p = Player(3)
    SF.update(p)
    check(SF.getActiveStyle(p).id == "fists", "a style whose matches fails is passed over")
    local reports = 0
    for _, line in ipairs(printed) do
        if line:find("broken: matches failed", 1, true) then reports = reports + 1 end
    end
    SF.refresh(p)
    local again = 0
    for _, line in ipairs(printed) do
        if line:find("broken: matches failed", 1, true) then again = again + 1 end
    end
    check(reports == 1 and again == 1, "a failure is reported once")
end

do
    local warnings = 0
    for _, line in ipairs(printed) do
        if line:find("unknown weapon category mymod:nothing", 1, true) then warnings = warnings + 1 end
    end
    check(warnings == 1, "an unknown category is warned about once")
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
