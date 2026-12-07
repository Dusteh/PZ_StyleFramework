-- Characterization tests of SF_FastTravel.lua's SF.registerFastTravel (validation, error level, defaults),
-- SF.saveTravelAnchor (refusals, limit, position, naming, the stored modData, log), SF.removeTravelAnchorsNear (the
-- 7-positional-arg form: radius, z and tag filters) and the arrival cost (applyTravelCost, reached through FT.tick):
-- every return's values and arity. tests/test_fast_travel.lua covers the travel lifecycle.
-- Loaded by tests/offline.lua (T: check, now). Stubs isClient, isServer and SF._Abilities (to catch the log); all
-- put back at the end (also on error), as is CharacterStat.

local check, SF, FT, T

local function pack(...)
    return { n = select("#", ...), ... }
end

local function count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- Whether t has exactly want's fields (with the same values).
local function same(t, want)
    if type(t) ~= "table" or count(t) ~= count(want) then return false end
    for k, v in pairs(want) do
        if t[k] ~= v then return false end
    end
    return true
end

-- A get/set stats object over the table s.
local function SetStats(s)
    return { get = function(_, k) return s[k] end, set = function(_, k, v) s[k] = v end }
end

local function Caster(stats)
    local c = { x = 10.5, y = 20.5, z = 0, md = {}, stats = stats }
    function c:getX() return self.x end
    function c:getY() return self.y end
    function c:getZ() return self.z end
    function c:getModData() return self.md end
    function c:isDead() return self.dead == true end
    function c:getVehicle() return self.vehicle end
    function c:isLocalPlayer() return true end
    function c:teleportTo(x, y, z) self.x, self.y, self.z = x, y, z end
    function c:getStats() return self.stats end
    return c
end

-- Registration ---------------------------------------------------------------------------------------------------

local ID_MSG = "StyleFramework.registerFastTravel: id must be letters, digits, _ . : - (at most 64)"

-- registerFastTravel(id, def) from a Lua caller: ok, the error's line, the error's message (without position).
local function tryRegister(id, def)
    local line = debug.getinfo(1, "l").currentline + 1
    local ok, e = pcall(function() SF.registerFastTravel(id, def) end)
    local at, msg = tostring(e):match("test_fast_travel_anchors%.lua:(%d+): (.*)$")
    return ok, tonumber(at) == line, msg
end

local function registerErrors()
    local bad = { { nil, "nil" }, { 5, "a number" }, { "", "an empty id" }, { "bad id", "a space" },
        { "a/b", "a slash" }, { string.rep("a", 65), "65 characters" } }
    for _, b in ipairs(bad) do
        local ok, atCaller, msg = tryRegister(b[1], {})
        check(not ok and atCaller and msg == ID_MSG, "fast travel register: refuses an id with " .. b[2]
            .. " (error at the caller): " .. tostring(msg))
    end
    for _, def in ipairs({ false, "x", 3 }) do
        local ok, atCaller, msg = tryRegister("sfx_reg", def)
        check(not ok and atCaller and msg == "StyleFramework.registerFastTravel(sfx_reg): expected definition table",
            "fast travel register: refuses a " .. type(def) .. " definition: " .. tostring(msg))
    end
    local ok, atCaller, msg = tryRegister("sfx_reg")
    check(not ok and atCaller and msg == "StyleFramework.registerFastTravel(sfx_reg): expected definition table",
        "fast travel register: refuses a missing definition")
    check(SF.getFastTravel("sfx_reg") == nil, "fast travel register: a refused registration adds nothing")
    local long = string.rep("z", 64)
    check(pcall(SF.registerFastTravel, long, {}) and SF.getFastTravel(long).id == long,
        "fast travel register: accepts a 64-character id")
    check(pcall(SF.registerFastTravel, "a_B.9:d-e", {}), "fast travel register: accepts _ . : - letters, digits")
end

local function registerDefaults()
    local r = pack(SF.registerFastTravel("sfx_reg", { extra = 1 }))
    local p = r[1]
    check(r.n == 1 and p == SF.getFastTravel("sfx_reg") and SF.getFastTravelProviders().sfx_reg == p,
        "fast travel register: returns (only) the stored provider")
    check(same(p.colour, { 0.55, 0.75, 1.0 }), "fast travel register: default colour")
    local defaults = { id = "sfx_reg", name = "sfx_reg", colour = p.colour, maxAnchors = 3, castSeconds = 3.0,
        drainEndurance = true, fatigue = 0.75, cooldown = 0, still = true, allowInVehicle = false }
    check(same(p, defaults), "fast travel register: an empty definition gives the 10 defaults, no unknown keys")
    local q = SF.registerFastTravel("sfx_reg2", {})
    check(q.colour ~= p.colour, "fast travel register: every provider gets its own default colour table")
    local f = SF.registerFastTravel("sfx_reg", { name = false, colour = false, maxAnchors = false,
        castSeconds = false, fatigue = false, cooldown = false, still = 0, allowInVehicle = "yes",
        drainEndurance = false })
    check(f ~= p and SF.getFastTravel("sfx_reg") == f, "fast travel register: registering again replaces")
    check(same(f.colour, p.colour) and f.colour ~= p.colour, "fast travel register: colour false -> the default")
    defaults.colour = f.colour
    defaults.drainEndurance = false
    check(same(f, defaults), "fast travel register: false falls back to the defaults (still only off at false, "
        .. "allowInVehicle only at true, drainEndurance keeps false)")
    check(f.drainEndurance == false, "fast travel register: keeps drainEndurance = false")
end

local function registerValues()
    local hooks = {}
    for _, k in ipairs({ "known", "onStart", "onComplete", "onCancel", "showStart", "showComplete", "showCancel" }) do
        hooks[k] = function() return k end
    end
    local colour = { 1, 0, 0 }
    local def = { name = "N", colour = colour, maxAnchors = 0, castSeconds = 0, fatigue = 0, cooldown = 7,
        still = false, allowInVehicle = true, drainEndurance = "x" }
    for k, v in pairs(hooks) do def[k] = v end
    local p = SF.registerFastTravel("sfx_reg", def)
    check(count(p) == 17, "fast travel register: a full definition gives 17 fields: " .. count(p))
    check(p.name == "N" and p.colour == colour and p.maxAnchors == 0 and p.castSeconds == 0 and p.fatigue == 0
        and p.cooldown == 7, "fast travel register: keeps name, colour (same table), 0s and the cooldown")
    check(p.still == false and p.allowInVehicle == true and p.drainEndurance == "x",
        "fast travel register: keeps still = false, allowInVehicle = true, a non-nil drainEndurance")
    for k, fn in pairs(hooks) do
        check(p[k] == fn, "fast travel register: keeps the " .. k .. " hook")
    end
    local fn = function() return false end
    check(SF.registerFastTravel("sfx_reg", { drainEndurance = fn }).drainEndurance == fn,
        "fast travel register: keeps a drainEndurance function")
end

-- Saving anchors -------------------------------------------------------------------------------------------------

local function refused(r, why, msg)
    check(r.n == 2 and r[1] == nil and r[2] == why, "fast travel save: refuses " .. msg .. " (nil, " .. why
        .. "): " .. tostring(r[1]) .. "," .. tostring(r[2]) .. " n=" .. r.n)
end

local function saveRefusals()
    SF.registerFastTravel("sfx_save", { maxAnchors = 1 })
    SF.registerFastTravel("sfx_car", { allowInVehicle = true })
    local c = Caster()
    refused(pack(SF.saveTravelAnchor(c, "sfx_none", "A")), "unknown_provider", "an unknown provider")
    refused(pack(SF.saveTravelAnchor(nil, "sfx_save", "A")), "dead", "no character")
    c.dead = true
    refused(pack(SF.saveTravelAnchor(c, "sfx_save", "A")), "dead", "a dead character")
    c.dead, c.vehicle = nil, {}
    refused(pack(SF.saveTravelAnchor(c, "sfx_save", "A")), "in_vehicle", "a character in a vehicle")
    check(c.md.SFFastTravel == nil, "fast travel save: those refusals create no store")
    check(SF.saveTravelAnchor(c, "sfx_car", "A") ~= nil, "fast travel save: allowInVehicle saves in a vehicle")
    c.vehicle = nil
    check(SF.saveTravelAnchor(c, "sfx_save", "A") ~= nil, "fast travel save: saves the first of one")
    refused(pack(SF.saveTravelAnchor(c, "sfx_save", "B")), "limit_reached", "past the limit")
    refused(pack(SF.saveTravelAnchor(c, "sfx_save", "B", nil, { exemptFromLimit = "yes" })), "limit_reached",
        "past the limit when exemptFromLimit isn't true")
    local d = Caster()
    d.getX = function() return nil end
    refused(pack(SF.saveTravelAnchor(d, "sfx_save", "A")), "no_position", "with no position")
    local store = d.md.SFFastTravel.sfx_save
    check(store.nextSeq == 1 and #store.list == 0, "fast travel save: no_position leaves an empty store")
    check(SF.saveTravelAnchor(d, "sfx_save", "A", { x = 1, y = 2, z = 0 }) ~= nil,
        "fast travel save: a point stands in for no position")
end

local function saveLimit()
    local calls = 0
    SF.registerFastTravel("sfx_save", { maxAnchors = function() calls = calls + 1; return 2.9 end })
    local c = Caster()
    SF.saveTravelAnchor(c, "sfx_save", "A")
    SF.saveTravelAnchor(c, "sfx_save", "B", nil, { exemptFromLimit = true })
    check(calls == 1, "fast travel save: only a counted save reads maxAnchors: " .. calls)
    check(SF.saveTravelAnchor(c, "sfx_save", "C") ~= nil, "fast travel save: exempt anchors don't count")
    refused(pack(SF.saveTravelAnchor(c, "sfx_save", "D")), "limit_reached", "at a floored limit of 2")
    check(SF.saveTravelAnchor(c, "sfx_save", "E", nil, { exemptFromLimit = true }) ~= nil,
        "fast travel save: an exempt anchor saves past the limit")
    SF.registerFastTravel("sfx_one", { maxAnchors = 0 })
    check(SF.saveTravelAnchor(c, "sfx_one", "A") ~= nil, "fast travel save: the limit is at least 1")
    refused(pack(SF.saveTravelAnchor(c, "sfx_one", "B")), "limit_reached", "past a limit of 0 (as 1)")
end

local function saveAnchor(logs)
    SF.registerFastTravel("sfx_save", {})
    local c = Caster()
    T.advanceClock(5)
    local r = pack(SF.saveTravelAnchor(c, "sfx_save", "  Camp  ", { x = 30.9, y = "-4.2", z = 1.7 },
        { exemptFromLimit = true, tag = "shrine" }))
    local want = { id = "loc_1", name = "Camp", x = 30.5, y = -4.5, z = 1, savedAt = T.now(), exemptFromLimit = true,
        tag = "shrine" }
    check(r.n == 2 and r[2] == nil and same(r[1], want),
        "fast travel save: returns (anchor, nil): floored + 0.5, trimmed name, exempt, tag")
    local stored = c.md.SFFastTravel.sfx_save
    check(count(stored) == 2 and stored.nextSeq == 2 and #stored.list == 1 and stored.list[1] ~= r[1]
        and same(stored.list[1], want), "fast travel save: modData holds { nextSeq, list } and returns a copy")
    local l = logs[#logs]
    check(l.e == "fast_travel_anchor_saved" and same(l.f, { provider = "sfx_save", anchor = "loc_1", x = 30, y = -5,
        z = 1, exempt = "true", tag = "shrine" }), "fast travel save: logs fast_travel_anchor_saved")
    r = pack(SF.saveTravelAnchor(c, "sfx_save", 42, { x = "a", y = 2 }, { tag = 5 }))
    check(r.n == 2 and same(r[1], { id = "loc_2", name = "42", x = 10.5, y = 2.5, z = 0, savedAt = T.now() })
        and same(logs[#logs].f, { provider = "sfx_save", anchor = "loc_2", x = 10, y = 2, z = 0 }),
        "fast travel save: a non-numeric x and missing z fall back to the character; a non-string tag is dropped")
    local a
    a = SF.saveTravelAnchor(c, "sfx_save", "   ", nil, "opts")
    check(a.id == "loc_3" and a.name == "Location 3" and a.x == 10.5 and a.y == 20.5,
        "fast travel save: a blank name becomes 'Location N'; no point uses the character")
    a = SF.saveTravelAnchor(c, "sfx_save", string.rep("n", 45), nil, { exemptFromLimit = true })
    check(a.name == string.rep("n", 40) and SF.saveTravelAnchor(c, "sfx_save").name == "Location 5",
        "fast travel save: names are cut to 40; no name becomes 'Location N'")
    stored.nextSeq = nil
    check(SF.saveTravelAnchor(c, "sfx_save", "X", nil, { exemptFromLimit = true }).id == "loc_6",
        "fast travel save: a store without nextSeq counts on from the list")
end

-- Removing anchors near a point ----------------------------------------------------------------------------------

local function names(c, id)
    local out = {}
    for _, a in ipairs(SF.getTravelAnchors(c, id)) do out[#out + 1] = a.name end
    return table.concat(out, ",")
end

local function removeNear(logs)
    SF.registerFastTravel("sfx_rm", {})
    local c = Caster()
    local r = pack(SF.removeTravelAnchorsNear(c, "sfx_none", 0, 0, 0, 3, nil))
    check(r.n == 1 and r[1] == 0, "fast travel near: an unknown provider removes 0")
    r = pack(SF.removeTravelAnchorsNear(c, "sfx_rm", 0, 0, 0, 3, nil))
    check(r.n == 1 and r[1] == 0 and c.md.SFFastTravel == nil, "fast travel near: no store removes 0")
    local function save(n, x, y, z, tag)
        SF.saveTravelAnchor(c, "sfx_rm", n, { x = x, y = y, z = z }, { exemptFromLimit = true, tag = tag })
    end
    save("A", 10, 10, 0, "shrine")
    save("B", 12, 10, 0)
    save("C", 10, 13, 1, "shrine")
    save("D", 20, 20, 0, "shrine")
    r = pack(SF.removeTravelAnchorsNear(c, "sfx_rm", 10.5, 10.5, 0.9, 3, "other"))
    check(r.n == 1 and r[1] == 0 and names(c, "sfx_rm") == "A,B,C,D", "fast travel near: another tag removes none")
    r = pack(SF.removeTravelAnchorsNear(c, "sfx_rm", 10.5, 10.5, 0.9, 2, "shrine"))
    check(r[1] == 1 and names(c, "sfx_rm") == "B,C,D", "fast travel near: tag, floored z and radius filter")
    local l = logs[#logs]
    check(l.e == "fast_travel_anchor_removed" and l.f.provider == "sfx_rm" and l.f.anchor == "loc_1"
        and l.f.reason == "near_removed" and count(l.f) == 3, "fast travel near: logs each removal")
    r = pack(SF.removeTravelAnchorsNear(c, "sfx_rm", 10.5, 10.5, nil, "far"))
    check(r.n == 1 and r[1] == 2 and names(c, "sfx_rm") == "D",
        "fast travel near: nil z and tag match any; a non-numeric radius is 3 (distance <= radius)")
    check(SF.removeTravelAnchorsNear(c, "sfx_rm", 20.5, 23.5, 0) == 1 and names(c, "sfx_rm") == "",
        "fast travel near: the radius defaults to 3 with the trailing args left off")
    save("E", 1, 1, 0)
    save("F", 1, 1, 0)
    c.md.SFFastTravel.sfx_rm.list[1].x = nil
    check(SF.removeTravelAnchorsNear(c, "sfx_rm", 0, 1.5, 0, 0.5, nil) == 1 and names(c, "sfx_rm") == "F",
        "fast travel near: an anchor without x counts as x = 0")
    check(not pcall(SF.removeTravelAnchorsNear, c, "sfx_rm", nil, 1, 0, 3, nil),
        "fast travel near: a nil x errors once an anchor is compared")
end

-- Arrival cost (applyTravelCost via FT.tick) ---------------------------------------------------------------------

-- Registers sfx_cost (extra fields added), travels c there and lets FT.tick finish the run.
local function arrive(c, extra)
    local def = { castSeconds = 0.1 }
    for k, v in pairs(extra or {}) do def[k] = v end
    SF.registerFastTravel("sfx_cost", def)
    SF.startFastTravel(c, "sfx_cost", { x = 5, y = 6, z = 0 })
    FT.tick(T.now() + 100)
    check(c.x == 5 and not SF.isFastTraveling(c), "fast travel cost: the caster arrived")
end

local function costFatigue(extra, fatigue, want, msg)
    local s = { ENDURANCE = 0.8, FATIGUE = fatigue }
    arrive(Caster(SetStats(s)), extra)
    check(s.ENDURANCE == 0 and s.FATIGUE == want, "fast travel cost: " .. msg .. ": " .. tostring(s.FATIGUE))
end

local function costSetStats()
    costFatigue(nil, 0.1, 0.75, "drains endurance and raises fatigue to 0.75 by default")
    costFatigue({ fatigue = 2 }, 0.1, 1, "fatigue is clamped to 1")
    costFatigue({ fatigue = -1 }, 0.1, 0.1, "a fatigue <= 0 leaves fatigue")
    costFatigue({ fatigue = 0 }, 0.1, 0.1, "a fatigue of 0 leaves fatigue")
    costFatigue({ fatigue = 0.3 }, 0.5, 0.5, "never lowers fatigue")
    costFatigue({ fatigue = 0.3 }, nil, 0.3, "a missing fatigue stat counts as 0")
    costFatigue({ fatigue = "0.4" }, 0.1, 0.4, "a numeric string fatigue")
    costFatigue({ fatigue = "abc" }, 0.1, 0.75, "a non-numeric fatigue is 0.75")
    costFatigue({ fatigue = function() return 0.6 end }, 0.1, 0.6, "a fatigue function")
    costFatigue({ fatigue = function() error("boom") end }, 0.1, 0.75, "a failing fatigue function is 0.75")
    costFatigue({ drainEndurance = function() return false end }, 0.1, 0.75,
        "a drainEndurance function answering false still drains (resolveBool falls back to true)")
    local s = { ENDURANCE = 0.8, FATIGUE = 0.1 }
    arrive(Caster(SetStats(s)), { drainEndurance = false })
    check(s.ENDURANCE == 0.8 and s.FATIGUE == 0.75,
        "fast travel cost: drainEndurance = false keeps endurance, still raises fatigue")
end

local function costRemoveStats()
    local removed = {}
    local function RemoveStats(s)
        return { get = function(_, k) return s[k] end,
            remove = function(_, k, v) removed[#removed + 1] = k .. "=" .. v; s[k] = s[k] - v end }
    end
    local s = { ENDURANCE = 0.6, FATIGUE = 0.1 }
    arrive(Caster(RemoveStats(s)))
    check(table.concat(removed, ",") == "ENDURANCE=0.6" and s.ENDURANCE == 0 and s.FATIGUE == 0.1,
        "fast travel cost: without set, removes the endurance left and leaves fatigue")
    for _, e in ipairs({ 0, false }) do
        s = { ENDURANCE = e or nil, FATIGUE = 0.1 }
        arrive(Caster(RemoveStats(s)))
        check(#removed == 1, "fast travel cost: without set, no endurance left removes nothing")
    end
    s = { ENDURANCE = 0.6 }
    arrive(Caster({ remove = function() error("needs get") end }))
    arrive(Caster({}))
    arrive(Caster(nil))
    local c = Caster()
    c.getStats = nil
    arrive(c)
    check(s.ENDURANCE == 0.6, "fast travel cost: stats with neither set nor get, no stats or no getStats: no cost")
end

local function costCharacterStat()
    local saved = CharacterStat
    local s = { ENDURANCE = 0.8, FATIGUE = 0.1 }
    CharacterStat = nil
    local ok = pcall(arrive, Caster(SetStats(s)))
    CharacterStat = { FATIGUE = "FATIGUE" }
    ok = ok and pcall(arrive, Caster(SetStats(s)))
    local noEndurance = s.ENDURANCE == 0.8 and s.FATIGUE == 0.75
    s.FATIGUE = 0.1
    CharacterStat = { ENDURANCE = "ENDURANCE" }
    ok = ok and pcall(arrive, Caster(SetStats(s)))
    CharacterStat = saved
    check(ok and noEndurance and s.ENDURANCE == 0 and s.FATIGUE == 0.1,
        "fast travel cost: no CharacterStat costs nothing; each missing stat key skips its part")
end

local function run(logs)
    local steps = { registerErrors, registerDefaults, registerValues, saveRefusals, saveLimit, saveAnchor,
        removeNear, costSetStats, costRemoveStats, costCharacterStat }
    for _, step in ipairs(steps) do
        FT.reset()
        step(logs)
    end
end

return function(t)
    T, check = t, t.check
    SF = require "StyleFramework/SF_FastTravel"
    FT = SF._FastTravel
    local saved = { isClient = isClient, isServer = isServer, abilities = SF._Abilities, stat = CharacterStat }
    local logs = {}
    isClient = function() return false end
    isServer = function() return false end
    SF._Abilities = { log = function(e, f) logs[#logs + 1] = { e = e, f = f } end }
    local ok, err = pcall(run, logs)
    FT.reset()
    isClient, isServer, SF._Abilities = saved.isClient, saved.isServer, saved.abilities
    CharacterStat = saved.stat
    check(ok, "fast travel anchors: characterization runs: " .. tostring(err))
end
