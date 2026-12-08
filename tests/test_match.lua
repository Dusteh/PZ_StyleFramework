-- Characterization tests for SF_Match.lua's matchers (itemMeets, checkSpec, checkClause), driven through
-- Match.compile with synthetic loadouts: return values and arity, predicate evaluation order (item methods are
-- stubbed and logged), and every validation message byte for byte. Extends test_00_core.lua's Matching section.

local check, Match

local log = {}

-- An item whose methods log each call, so the order and short-circuiting of predicates is pinned.
local function LoggedItem(fullType, options)
    options = options or {}
    local item = { weapon = options.weapon, tags = options.tags or {}, categories = options.categories or {} }
    function item.getFullType()
        log[#log + 1] = "getFullType"
        return fullType
    end
    function item.hasTag(_, tag)
        log[#log + 1] = "hasTag:" .. tag.id
        return item.tags[tag.id] == true
    end
    function item.isOfWeaponCategory(_, category)
        log[#log + 1] = "isOfWeaponCategory:" .. category.id
        return item.categories[category.id] == true
    end
    function item.isRanged()
        log[#log + 1] = "isRanged"
        return options.ranged == true
    end
    return item
end

local function compiled(match)
    local fn, problem = Match.compile(match)
    assert(fn, problem)
    return fn
end

-- Runs the compiled match on a loadout, returning (result, number of results, call log).
local function run(match, loadout)
    local fn = compiled(match)
    log = {}
    local function counted(...)
        return (...), select("#", ...)
    end
    local got, n = counted(fn(nil, loadout))
    return got, n, table.concat(log, ",")
end

local function same(match, loadout, want, wantCalls, why)
    local got, n, calls = run(match, loadout)
    check(got == want and n == 1, "match: " .. why .. " (got " .. tostring(got) .. ", " .. n .. " values)")
    if wantCalls then
        check(calls == wantCalls, "match calls: " .. why .. " (got '" .. calls .. "')")
    end
end

local function itemMeetsEmpty()
    local item = LoggedItem("Base.Katana", { weapon = true })
    same({ primary = { empty = true } }, {}, true, "", "empty = true holds for an empty hand")
    same({ primary = { empty = true } }, { primary = item }, false, "", "empty = true fails, calling nothing")
    same({ primary = { empty = false } }, {}, false, "", "empty = false fails for an empty hand")
    same({ primary = { empty = false } }, { primary = item }, true, "", "empty = false holds for an item")
    same({ primary = { types = { "Base.Katana" } } }, {}, false, "", "a spec fails for an empty hand")
end

local function itemMeetsTypesTags()
    local item = LoggedItem("Base.Katana", { tags = { ["base:crowbar"] = true } })
    same({ primary = { types = { "Base.Spear", "Base.Katana", "Base.Axe" } } }, { primary = item }, true,
        "getFullType,getFullType", "types stop at the first match")
    same({ primary = { types = { "Base.Spear" }, tags = { "base:crowbar" } } }, { primary = item }, false,
        "getFullType", "a failed types skips tags")
    same({ primary = { tags = { "mymod:focus", "base:crowbar" } } }, { primary = item }, true,
        "hasTag:mymod:focus,hasTag:base:crowbar", "tags try each in order")
    same({ primary = { tags = { "mymod:unknowntag", "base:crowbar" } } }, { primary = item }, true,
        "hasTag:base:crowbar", "an unknown tag is skipped without calling hasTag")
    same({ primary = { tags = { "mymod:focus" } } }, { primary = item }, false, "hasTag:mymod:focus",
        "a missing tag fails")
end

local function itemMeetsCategories()
    local plain = LoggedItem("Base.Plank", { categories = { ["base:spear"] = true } })
    local spear = LoggedItem("Base.Spear", { weapon = true, categories = { ["base:spear"] = true } })
    same({ primary = { categories = { "base:spear" } } }, { primary = plain }, false, "",
        "a non-weapon fails categories without asking")
    same({ primary = { categories = { "base:longblade", "base:spear" } } }, { primary = spear }, true,
        "isOfWeaponCategory:base:longblade,isOfWeaponCategory:base:spear", "categories try each in order")
    same({ primary = { categories = { "base:longblade" }, ranged = false } }, { primary = spear }, false,
        "isOfWeaponCategory:base:longblade", "a failed category skips ranged")
end

local function itemMeetsRangedTest()
    local plain = LoggedItem("Base.Plank")
    local gun = LoggedItem("Base.Pistol", { weapon = true, ranged = true })
    same({ primary = { ranged = false } }, { primary = plain }, true, "", "a non-weapon isn't ranged")
    same({ primary = { ranged = true } }, { primary = plain }, false, "", "a non-weapon fails ranged = true")
    same({ primary = { ranged = true } }, { primary = gun }, true, "isRanged", "a ranged weapon")
    same({ primary = { ranged = false } }, { primary = gun }, false, "isRanged", "a ranged weapon fails false")
    local seen
    same({ primary = { test = function(i) seen = i; return 1 end } }, { primary = gun }, true, "",
        "a truthy test holds and gives a boolean")
    check(seen == gun, "match: test receives the item")
    same({ primary = { test = function() return nil end } }, { primary = gun }, false, "", "a nil test fails")
    local order = {}
    same({ primary = { types = { "Base.Pistol" }, ranged = true, test = function()
        order[#order + 1] = "test"
        return true
    end } }, { primary = gun }, true, "getFullType,isRanged", "all predicates hold")
    check(#order == 1, "match: test runs once, after the other predicates hold")
    order = {}
    same({ primary = { ranged = false, test = function() order[#order + 1] = "test" end } }, { primary = gun },
        false, "isRanged", "a failed ranged skips test")
    check(#order == 0, "match: a failed ranged never runs test")
end

local function clauseKinds()
    local a = LoggedItem("Base.Katana")
    local b = LoggedItem("Base.Spear")
    same({ either = { types = { "Base.Spear" } } }, { primary = a, secondary = b }, true,
        "getFullType,getFullType", "either tries the primary then the secondary")
    same({ secondary = { types = { "Base.Spear" } } }, { primary = a, secondary = b }, true, "getFullType",
        "secondary looks at the off hand")
    same({ { aiming = true }, { sneaking = false } }, { aiming = false, sneaking = false }, true, nil,
        "any of a list of clauses")
    same({ { aiming = true }, { sneaking = true } }, { aiming = false, sneaking = false }, false, nil,
        "none of a list of clauses")
    same({ inVehicle = false, emptyHanded = true }, { inVehicle = false, emptyHanded = true }, true, nil,
        "all booleans hold")
    same({ inVehicle = false }, { inVehicle = true }, false, nil, "not: a false boolean refuses true")
    same({ worn = { { types = { "Base.Katana" } }, { location = "x", empty = true } } }, { worn = { y = a } },
        true, nil, "every worn spec of a list met")
    same({ worn = { location = "y", types = { "Base.Spear" } } }, { worn = { y = a } }, false, nil,
        "a worn spec at a location")
    same({ worn = { empty = true, location = "y" } }, { worn = { y = a } }, false, nil, "a filled location")
end

-- compile's returns for a refused match: exactly (nil, message).
local function refusedWith(match, message, why)
    local n = select("#", Match.compile(match))
    local fn, problem = Match.compile(match)
    check(fn == nil and n == 2 and problem == message,
        "match refused: " .. why .. " (got " .. tostring(problem) .. ", " .. n .. " values)")
end

local function checkSpecMessages()
    refusedWith({ primary = "x" }, "match.primary must be a table", "a non-table spec")
    refusedWith({ primary = { bogus = 1 } }, "match.primary has an unknown field 'bogus'", "an unknown spec field")
    refusedWith({ primary = { location = "x" } }, "match.primary has an unknown field 'location'", "hand location")
    refusedWith({ primary = { types = {} } }, "match.primary.types must be a non-empty list", "an empty list")
    refusedWith({ either = { tags = "a" } }, "match.either.tags must be a non-empty list", "a string list")
    refusedWith({ primary = { categories = { "a", 2 } } }, "match.primary.categories must list strings",
        "a non-string entry")
    refusedWith({ primary = { ranged = "y" } }, "match.primary.ranged must be a boolean", "a non-boolean ranged")
    refusedWith({ primary = { test = 1 } }, "match.primary.test must be a function", "a non-function test")
    refusedWith({ primary = { empty = 1 } }, "match.primary.empty must be a boolean", "a non-boolean empty")
    refusedWith({ worn = { location = 5 } }, "match.worn.location must be a string", "a non-string location")
    refusedWith({ primary = { empty = true, ranged = true } },
        "match.primary: empty = true can't be combined with ranged", "empty = true with ranged")
    refusedWith({ worn = { empty = true } }, "match.worn: empty = true needs a location", "worn empty no location")
    refusedWith({ worn = { { location = "a" }, { bogus = 1 } } }, "match.worn[2] has an unknown field 'bogus'",
        "the second worn spec of a list")
    refusedWith({ worn = "x" }, "match.worn must be a table", "a non-table worn")
    check(type(compiled({ primary = { empty = false, types = { "A.B" } } })) == "function",
        "match: empty = false combines with other fields")
    check(type(compiled({ worn = { empty = true, location = "a" } })) == "function", "match: worn empty location")
end

local function checkClauseMessages()
    refusedWith("x", "match must be a table", "a non-table match")
    refusedWith({}, "match is empty; it would match everything", "an empty clause")
    refusedWith({ {} }, "match[1] is empty; it would match everything", "an empty clause in a list")
    refusedWith({ { aiming = true }, 5 }, "match[2] must be a table", "a non-table clause in a list")
    refusedWith({ bogus = true }, "match has an unknown field 'bogus'", "an unknown clause field")
    refusedWith({ aiming = "y" }, "match.aiming must be a boolean", "a non-boolean state")
    refusedWith({ { aiming = true }, { primary = { types = {} } } }, "match[2].primary.types must be a non-empty list",
        "a nested spec problem")
    refusedWith({ either = { bogus = 1 } }, "match.either has an unknown field 'bogus'", "a bad either spec")
    local n = select("#", Match.compile({ aiming = true }))
    check(n == 1, "match: compile returns only the function when valid (got " .. n .. " values)")
end

return function(T)
    check, Match = T.check, T.Match
    itemMeetsEmpty()
    itemMeetsTypesTags()
    itemMeetsCategories()
    itemMeetsRangedTest()
    clauseKinds()
    checkSpecMessages()
    checkClauseMessages()
end
