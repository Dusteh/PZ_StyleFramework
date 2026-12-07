-- Progression hook tests: settled swings award points to the weapon's progression tracks.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, Item, SF, ...).
return function(T)
    local check, Player, Item, SF = T.check, T.Player, T.Item, T.SF

    local tag = "prog_hook_tag"
    local function blade(fullType, tags)
        local item = Item(fullType, { weapon = true })
        function item:hasTag(t)
            local id = type(t) == "table" and t.id or t
            for _, mine in ipairs(tags) do
                if mine == id then return true end
            end
            return false
        end
        return item
    end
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
    local function settledSwing(p, weapon, opts)
        opts = opts or {}
        p:hold(weapon, weapon)
        p.aiming = true
        SF.update(p)
        SF.attackTick(p)
        SF.attackSwing(p, weapon)
        p.shove = opts.shove == true
        SF.attackTick(p) -- settles the pending swing
        SF.attackFinished(p, weapon)
        p.shove = false
    end

    -- Success: a style without onSwing still awards the tagged weapon's track pointsPerUse.
    local p = Player(71)
    SF.initVariables(p)
    check(points(p) == 0, "progression hook: no points before any swing")
    settledSwing(p, tagged)
    check(points(p) == 3, "progression hook: a settled swing with no onSwing adds the track's pointsPerUse (got "
        .. tostring(points(p)) .. ")")
    settledSwing(p, tagged)
    check(points(p) == 6, "progression hook: each settled swing adds pointsPerUse again")

    -- Failure edges: an untagged weapon and a shove award nothing.
    local q = Player(72)
    SF.initVariables(q)
    settledSwing(q, plain)
    check(points(q) == 0, "progression hook: a weapon without the track's tag adds no points")
    settledSwing(q, tagged, { shove = true })
    check(points(q) == 0, "progression hook: a shove (not a counted swing) adds no points")
end
