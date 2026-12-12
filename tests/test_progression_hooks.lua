-- Progression hook tests: swings that hit award points to the weapon's progression tracks.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, Item, SF, ...).
local tag = "test:hook"

-- Fixtures: a weapon stub carrying item tags, and a full aim -> swing -> settle -> finish cycle.
local function makeHelpers(Item, SF)
    local function blade(fullType, tags)
        local item = Item(fullType, { weapon = true })
        function item:hasTag(t)
            local id = t.id -- the game takes its tag object only
            for _, mine in ipairs(tags) do
                if mine == id then return true end
            end
            return false
        end
        return item
    end
    local function settledSwing(p, weapon, opts)
        opts = opts or {}
        p:hold(weapon, weapon)
        p.aiming = true
        SF.update(p)
        SF.attackTick(p)
        SF.attackSwing(p, weapon)
        p.shove = opts.shove == true
        SF.attackTick(p) -- settles the pending swing
        for _ = 1, opts.bodies or 1 do
            SF.attackHit(p, {}, weapon)
        end
        SF.attackFinished(p, weapon)
        p.shove = false
    end
    return blade, settledSwing
end

-- Attack hook without onSwing: tagged weapons award points; untagged weapons and shoves do not.
local function noOnSwingScenario(H)
    local check, Player, SF, blade, settledSwing = H.check, H.Player, H.SF, H.blade, H.settledSwing
    local tagged = blade("Base.ProgHookBlade", { tag })
    local plain = blade("Base.ProgHookPlain", {})

    SF.registerProgressionTrack({ id = "prog_hook_track", thresholds = { 100 }, itemTags = { tag }, pointsPerUse = 3 })
    -- A style with attacks but NO onSwing callback.
    SF.registerStyle{ id = "prog_hook_style", slot = "both", items = { "Base.ProgHookBlade", "Base.ProgHookPlain" },
        priority = 1000, attacks = { combo = { "p1", "p2" } } }

    local function points(p)
        local prog = SF.getProgression(p, "prog_hook_track")
        return prog and prog.points
    end

    -- Success: a style without onSwing still awards the tagged weapon's track pointsPerUse.
    local p = Player(71)
    SF.initVariables(p)
    check(points(p) == 0, "progression hook: no points before any swing")
    settledSwing(p, tagged)
    check(points(p) == 3, "progression hook: a swing that hits, with no onSwing, adds the track's pointsPerUse (got "
        .. tostring(points(p)) .. ")")
    settledSwing(p, tagged)
    check(points(p) == 6, "progression hook: each swing that hits adds pointsPerUse again")
    settledSwing(p, tagged, { bodies = 0 })
    check(points(p) == 6, "progression hook: a swing at nothing adds no points")
    settledSwing(p, tagged, { bodies = 3 })
    check(points(p) == 9, "progression hook: a swing through three bodies counts once")
    SF.attackHit(p, {}, tagged)
    check(points(p) == 9, "progression hook: a hit that isn't a swing's adds no points")

    -- Failure edges: an untagged weapon and a shove award nothing.
    local q = Player(72)
    SF.initVariables(q)
    settledSwing(q, plain)
    check(points(q) == 0, "progression hook: a weapon without the track's tag adds no points")
    settledSwing(q, tagged, { shove = true })
    check(points(q) == 0, "progression hook: a shove (not a counted swing) adds no points")
end

local function abilityScenario(H)
    local check, Player, SF = H.check, H.Player, H.SF
    -- Ability hook (SF_Abilities): using an ability that belongs to a track grants that track's pointsPerUse.
    SF.registerAbility({ id = "prog_hook_ability", known = function(c) return c.num == 73 end, range = 3,
        aim = function() return nil end })
    SF.registerAbility({ id = "prog_hook_refused", known = function(c) return c.num == 73 end, range = 3,
        aim = function() return false, "UI_SFT_NoRoom" end })
    SF.registerProgressionTrack({ id = "prog_hook_ability_track", thresholds = { 10 }, ability = "prog_hook_ability",
        pointsPerUse = 4 })
    SF.registerProgressionTrack({ id = "prog_hook_refused_track", thresholds = { 10 }, ability = "prog_hook_refused",
        pointsPerUse = 4 })
    local tracks = SF.findTracksForAbility("prog_hook_ability")
    check(#tracks == 1 and tracks[1] == "prog_hook_ability_track",
        "progression hook: findTracksForAbility finds the ability's track")
    local function trackPoints(c, id)
        local prog = SF.getProgression(c, id)
        return prog and prog.points
    end
    local a = Player(73)
    SF.initVariables(a)
    -- The shared Player stub has no position; the ability's effect runs at the caster's square.
    function a:getX() return 10 end
    function a:getY() return 10 end
    function a:getZ() return 0 end
    function a:getOnlineID() return 73 end
    local okUse, whyUse = SF.useAbility(a, "prog_hook_ability")
    check(okUse == true, "progression hook: the track's ability is used (" .. tostring(whyUse) .. ")")
    check(trackPoints(a, "prog_hook_ability_track") == 4,
        "progression hook: using a tracked ability adds its track's pointsPerUse (got "
        .. tostring(trackPoints(a, "prog_hook_ability_track")) .. ")")
    -- A use that found nothing to affect is still used, and awards nothing; one whose work comes later awards it then.
    local later
    for id, server in pairs({ prog_hook_nothing = function() return SF.NO_TARGET end,
            prog_hook_later = function(caster)
                later = SF.awardOnce(caster, "prog_hook_later")
                return SF.NO_TARGET
            end }) do
        SF.registerAbility({ id = id, known = function(c) return c.num == 73 end, range = 3,
            aim = function() return nil end, server = server })
        SF.registerProgressionTrack({ id = id .. "_track", thresholds = { 10 }, ability = id })
    end
    check(SF.useAbility(a, "prog_hook_nothing") == true and trackPoints(a, "prog_hook_nothing_track") == 0,
        "progression hook: a use with nothing to affect adds no points")
    check(SF.useAbility(a, "prog_hook_later") == true and trackPoints(a, "prog_hook_later_track") == 0,
        "progression hook: a use whose work is still to come adds none yet")
    later()
    later()
    check(trackPoints(a, "prog_hook_later_track") == 1, "progression hook: its work adds them, once")
    -- A technique's work is its hits: one use's points at the first, none for the swings alone.
    SF.registerAbility({ id = "prog_hook_tech", known = function(c) return c.num == 73 end, range = 3,
        moves = { "sf.1h_side", "sf.2h_overhead" }, onHit = function() end })
    SF.registerProgressionTrack({ id = "prog_hook_tech_track", thresholds = { 10 }, ability = "prog_hook_tech" })
    local started = SF.useAbility(a, "prog_hook_tech")
    check(started == true and trackPoints(a, "prog_hook_tech_track") == 0,
        "progression hook: a technique's swings alone add no points")
    for _ = 1, 2 do
        SF.runEffect(a, "sf:tech:prog_hook_tech", nil, { damage = 1 })
    end
    check(trackPoints(a, "prog_hook_tech_track") == 1, "progression hook: its first hit adds them, once")
    -- Failure edge: a refused use awards nothing.
    okUse = SF.useAbility(a, "prog_hook_refused")
    check(not okUse and trackPoints(a, "prog_hook_refused_track") == 0,
        "progression hook: a refused ability use adds no points")
end

-- Returns the onSwing style's weapon and a counter table ({ swung = n }) incremented by its onSwing.
local function onSwingScenario(H)
    local check, Player, SF, blade, settledSwing = H.check, H.Player, H.SF, H.blade, H.settledSwing
    -- Attack hook with onSwing: a tagged-weapon swing grants points, and crossing a threshold unlocks a slot.
    local swingTag = "test:swing"
    local swingBlade = blade("Base.ProgHookSwingBlade", { swingTag })
    local counter = { swung = 0 }
    SF.registerProgressionTrack({ id = "prog_hook_swing_track", thresholds = { 5, 50 }, itemTags = { swingTag },
        pointsPerUse = 3 })
    SF.registerStyle{ id = "prog_hook_swing_style", slot = "both", items = { "Base.ProgHookSwingBlade" },
        priority = 1001, attacks = { combo = { "p1", "p2" }, onSwing = function()
            counter.swung = counter.swung + 1
        end } }
    local s = Player(74)
    SF.initVariables(s)
    check(SF.getProgression(s, "prog_hook_swing_track").unlockedSlots == 0,
        "progression hook: no slot unlocked before any swing")
    settledSwing(s, swingBlade)
    local prog = SF.getProgression(s, "prog_hook_swing_track")
    check(counter.swung >= 1, "progression hook: the style's onSwing ran")
    check(prog.points == 3 and prog.unlockedSlots == 0,
        "progression hook: an onSwing style's swing adds pointsPerUse, below the threshold no slot (got "
        .. tostring(prog.points) .. "/" .. tostring(prog.unlockedSlots) .. ")")
    settledSwing(s, swingBlade)
    prog = SF.getProgression(s, "prog_hook_swing_track")
    check(prog.points == 6 and prog.unlockedSlots == 1 and prog.nextThreshold == 50,
        "progression hook: crossing a threshold unlocks a slot (got " .. tostring(prog.points) .. "/"
        .. tostring(prog.unlockedSlots) .. ")")
    -- Failure edge: a shove with the same weapon neither adds points nor unlocks more.
    settledSwing(s, swingBlade, { shove = true })
    prog = SF.getProgression(s, "prog_hook_swing_track")
    check(prog.points == 6 and prog.unlockedSlots == 1, "progression hook: a shove in an onSwing style adds nothing")
    return swingBlade, counter
end

-- Stubs SF.findTracksForItem and print, and restores both before any check runs.
local function failingAwardScenario(H, swingBlade, counter)
    local check, Player, SF, settledSwing = H.check, H.Player, H.SF, H.settledSwing
    -- Failure: a throwing findTracksForItem never breaks a swing, and is reported once (not once per swing).
    local realFind, realPrint = SF.findTracksForItem, print
    local reports = 0
    SF.findTracksForItem = function() error("prog hook boom") end
    print = function(msg)
        if tostring(msg):find("progression award failed", 1, true) then
            reports = reports + 1
        end
    end
    local f = Player(75)
    SF.initVariables(f)
    local swungBefore = counter.swung
    local okSwing, swingErr = pcall(function()
        settledSwing(f, swingBlade)
        settledSwing(f, swingBlade)
    end)
    SF.findTracksForItem, print = realFind, realPrint
    check(okSwing, "progression hook: a failing award does not raise out of the swing (" .. tostring(swingErr) .. ")")
    check(counter.swung == swungBefore + 2, "progression hook: swings still settle (onSwing ran) when the award fails")
    check(reports == 1, "progression hook: a failing award is reported exactly once (got " .. reports .. ")")
    check(SF.getProgression(f, "prog_hook_swing_track").points == 0,
        "progression hook: a failing award adds no points")
    -- Restored: the next swing awards again.
    settledSwing(f, swingBlade)
    check(SF.getProgression(f, "prog_hook_swing_track").points == 3,
        "progression hook: awards resume once the stub is restored")
end

return function(T)
    local blade, settledSwing = makeHelpers(T.Item, T.SF)
    local H = { check = T.check, Player = T.Player, SF = T.SF, blade = blade, settledSwing = settledSwing }
    noOnSwingScenario(H)
    abilityScenario(H)
    local swingBlade, counter = onSwingScenario(H)
    failingAwardScenario(H, swingBlade, counter)
end
