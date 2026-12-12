-- Game stubs for tests/offline.lua (moved from it): replaces print to capture what the framework prints, and
-- defines the game globals the mod's shared Lua uses (ItemTag, WeaponCategory, ResourceLocation, instanceof,
-- tostring, Events, getScriptManager, getTimestampMs, CharacterStat, IsoFlagType). Loaded once by offline.lua with
-- dofile, before the framework is required; returns the stub helpers offline.lua hands to the tests through T.

local printed = {}
local realPrint = print
print = function(message)
    printed[#printed + 1] = tostring(message)
end

IsoFlagType = setmetatable({}, { __index = function(_, name) return name end })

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
ItemTag = Registry({ "base:crowbar", "mymod:focus", "test:tag", "test:hook", "test:swing" })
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
    function p:getVariableFloat(name, default)
        return type(self.vars[name]) == "number" and self.vars[name] or default
    end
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
    function p:isMeleePressed() return self.shoveKey == true end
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
    function event.Remove(fn)
        for i, added in ipairs(event.fns) do
            if added == fn then table.remove(event.fns, i) return end
        end
    end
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

-- The game's translations, for every test file: getText echoes the key and its arguments; getTextOrNull answers
-- "T:<key>" for a UI_ key and nil otherwise. A file that wants no translations (the English fallbacks) sets its own
-- and puts these back.
getText = function(key, a, b)
    return key .. (a and (" " .. tostring(a)) or "") .. (b and (" " .. tostring(b)) or "")
end
getTextOrNull = function(key) return key:find("^UI_") and ("T:" .. key) or nil end

local clock = 0
getTimestampMs = function() return clock end
CharacterStat = { ENDURANCE = "ENDURANCE", FATIGUE = "FATIGUE", CONSTITUTION = "CONSTITUTION", STRONG = "STRONG",
    AGILE = "AGILE", STEALTH = "STEALTH", FITNESS = "FITNESS" }

return {
    printed = printed,
    realPrint = realPrint,
    -- Starts a fresh capture (the replaced print writes to it from now on), returning it.
    clearPrinted = function()
        printed = {}
        return printed
    end,
    Item = Item,
    Player = Player,
    fire = fire,
    -- The clock getTimestampMs reads.
    now = function() return clock end,
    advanceClock = function(ms) clock = clock + ms; return clock end,
}
