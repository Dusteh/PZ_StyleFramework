-- Declarative matching: turns a style's `match` (conditions on the loadout beyond the item its slot holds, which
-- the style's acceptance list decides) into a function of (character, loadout).
--
-- match is one clause, or a list of clauses of which any may hold. Every field a clause names must hold:
--   primary, secondary   an item spec the hand item meets
--   either               an item spec that either hand item meets
--   worn                 an item spec (with an optional `location`, e.g. "base:right_ringfinger") that a worn item
--                        meets, or a list of them that must all be met
--   twoHanded, oneHanded, offHanded, emptyHanded   the grip (SF_Loadout.lua); booleans the loadout must equal
--   aiming, sneaking, inVehicle                      booleans the loadout must equal
--
-- An item spec names any of these, and every one it names must hold:
--   types       full types, any of ("Base.Katana")
--   tags        item tags, any of ("base:crowbar", or a mod's own from ItemTag.register)
--   categories  weapon categories, any of ("base:longblade"); only weapons have them
--   ranged      true for ranged weapons, false for anything else
--   test        function(item) for anything else
--   empty       true: the hand (or body location) must be empty, and no other field may be named; false: it must
--               hold something
--   location    (worn only) the body location the item is worn at; `empty` needs it
--
-- Unknown fields are refused when the style registers, so a typo fails loudly instead of never matching.
local Match = {}

local CLAUSE_FIELDS = {
    primary = "spec", secondary = "spec", either = "spec", worn = "worn",
    twoHanded = "boolean", oneHanded = "boolean", offHanded = "boolean", emptyHanded = "boolean",
    aiming = "boolean", sneaking = "boolean", inVehicle = "boolean",
}
local SPEC_FIELDS = {
    types = "list", tags = "list", categories = "list", ranged = "boolean", test = "function", empty = "boolean",
}

-- Registry lookups, by id. Only found objects are cached: a mod may register its tag after a style names it.
local registryCache = {}
local warned = {}

local function lookup(kind, id)
    local key = kind .. ":" .. id
    local found = registryCache[key]
    if found then
        return found
    end
    local registry = kind == "tag" and ItemTag or WeaponCategory
    local ok, result = pcall(function()
        return registry.get(ResourceLocation.of(id))
    end)
    if ok and result then
        registryCache[key] = result
        return result
    end
    if not warned[key] then
        warned[key] = true
        print("[StyleFramework] unknown " .. (kind == "tag" and "item tag" or "weapon category") .. " " .. id ..
            "; it matches nothing")
    end
    return nil
end

local function isWeapon(item)
    return instanceof(item, "HandWeapon")
end

local function anyOf(list, test)
    for _, value in ipairs(list) do
        if test(value) then
            return true
        end
    end
    return false
end

local function typesMeet(types, item)
    return anyOf(types, function(t) return item:getFullType() == t end)
end

-- itemHasTag(item, id): whether an item has the tag with this id ("base:crowbar"). The game's hasTag takes its tag
-- object, never the id.
function Match.itemHasTag(item, id)
    local tag = lookup("tag", id)
    return tag ~= nil and item:hasTag(tag) == true
end

local function tagsMeet(tags, item)
    return anyOf(tags, function(id)
        local tag = lookup("tag", id)
        return tag ~= nil and item:hasTag(tag)
    end)
end

-- Only weapons have categories: a non-weapon fails without asking.
local function categoriesMeet(categories, item)
    if not isWeapon(item) then
        return false
    end
    return anyOf(categories, function(id)
        local category = lookup("category", id)
        return category ~= nil and item:isOfWeaponCategory(category)
    end)
end

local function rangedMeets(ranged, item)
    return (isWeapon(item) and item:isRanged() or false) == ranged
end

local function itemMeets(spec, item)
    if spec.empty == true then
        return item == nil
    end
    if not item then
        return false
    end
    if spec.types and not typesMeet(spec.types, item) then
        return false
    end
    if spec.tags and not tagsMeet(spec.tags, item) then
        return false
    end
    if spec.categories and not categoriesMeet(spec.categories, item) then
        return false
    end
    if spec.ranged ~= nil and not rangedMeets(spec.ranged, item) then
        return false
    end
    if spec.test and not spec.test(item) then
        return false
    end
    return true
end

local function wornMeets(spec, worn)
    if spec.location then
        return itemMeets(spec, worn[spec.location])
    end
    for _, item in pairs(worn) do
        if itemMeets(spec, item) then
            return true
        end
    end
    return false
end

local function clauseHolds(clause, loadout)
    for field, want in pairs(clause) do
        local kind = CLAUSE_FIELDS[field]
        if kind == "boolean" then
            if loadout[field] ~= want then
                return false
            end
        elseif field == "either" then
            if not (itemMeets(want, loadout.primary) or itemMeets(want, loadout.secondary)) then
                return false
            end
        elseif kind == "spec" then
            if not itemMeets(want, loadout[field]) then
                return false
            end
        elseif kind == "worn" then
            local specs = want[1] and want or { want }
            for _, spec in ipairs(specs) do
                if not wornMeets(spec, loadout.worn) then
                    return false
                end
            end
        end
    end
    return true
end

-- Validation: returns nil, or a message naming what's wrong.
local function checkList(value, where, field)
    if type(value) ~= "table" or #value == 0 then
        return where .. "." .. field .. " must be a non-empty list"
    end
    for _, entry in ipairs(value) do
        if type(entry) ~= "string" then
            return where .. "." .. field .. " must list strings"
        end
    end
    return nil
end

local function checkSpecField(field, value, where, allowLocation)
    local kind = SPEC_FIELDS[field]
    if field == "location" and allowLocation then
        kind = "string"
    end
    if not kind then
        return where .. " has an unknown field '" .. tostring(field) .. "'"
    end
    if kind == "list" then
        return checkList(value, where, field)
    elseif type(value) ~= kind then
        return where .. "." .. field .. " must be a " .. kind
    end
    return nil
end

-- empty = true stands alone (beside a location), and a worn one needs that location.
local function checkEmptySpec(spec, where, allowLocation)
    for field in pairs(spec) do
        if field ~= "empty" and field ~= "location" then
            return where .. ": empty = true can't be combined with " .. field
        end
    end
    if allowLocation and not spec.location then
        return where .. ": empty = true needs a location"
    end
    return nil
end

local function checkSpec(spec, where, allowLocation)
    if type(spec) ~= "table" then
        return where .. " must be a table"
    end
    for field, value in pairs(spec) do
        local problem = checkSpecField(field, value, where, allowLocation)
        if problem then
            return problem
        end
    end
    if spec.empty == true then
        return checkEmptySpec(spec, where, allowLocation)
    end
    return nil
end

local function checkWorn(value, where)
    local problem
    local specs = type(value) == "table" and value[1] and value or { value }
    for i, spec in ipairs(specs) do
        problem = problem or checkSpec(spec, where .. ".worn" .. (value[1] and "[" .. i .. "]" or ""), true)
    end
    return problem
end

local function checkClauseField(field, value, where)
    local kind = CLAUSE_FIELDS[field]
    if not kind then
        return where .. " has an unknown field '" .. tostring(field) .. "'"
    end
    if kind == "boolean" then
        return type(value) ~= "boolean" and (where .. "." .. field .. " must be a boolean") or nil
    elseif kind == "spec" then
        return checkSpec(value, where .. "." .. field, false)
    end
    return checkWorn(value, where)
end

local function checkClause(clause, where)
    if type(clause) ~= "table" then
        return where .. " must be a table"
    end
    -- Not next(clause): in the game's Kahlua it returned nil for a table with fields, so a pairs loop counts them.
    local empty = true
    for _ in pairs(clause) do -- luacheck: ignore 512
        empty = false
        break
    end
    if empty then
        return where .. " is empty; it would match everything"
    end
    for field, value in pairs(clause) do
        local problem = checkClauseField(field, value, where)
        if problem then
            return problem
        end
    end
    return nil
end

-- compile(match): a function(character, loadout), or nil and a message.
function Match.compile(match)
    if type(match) ~= "table" then
        return nil, "match must be a table"
    end
    local clauses = match[1] and match or { match }
    for i, clause in ipairs(clauses) do
        local problem = checkClause(clause, match[1] and ("match[" .. i .. "]") or "match")
        if problem then
            return nil, problem
        end
    end
    return function(_, loadout)
        for _, clause in ipairs(clauses) do
            if clauseHolds(clause, loadout) then
                return true
            end
        end
        return false
    end
end

return Match
