-- Characterization tests of SF_Abilities.lua's resources and using an ability (SF_AbilityUse.lua): registering,
-- reading and formatting resources, the built-in endurance, an ability's cost and cooldown, using it (every refusal
-- and its message, spending, the cooldown left, the progression hook), slots, and the server's own cooldown.
-- Loaded by tests/offline.lua (T: check, SF, Player, advanceClock). What it patches on SF (runEffect, isHeavyMode,
-- findTracksForAbility, addProgressionPoints) and getText are put back at the end, also on error.

local check, SF, Player, advanceClock

local PATCHED = { "runEffect", "isHeavyMode", "findTracksForAbility", "addProgressionPoints" }

local function errorOf(fn, ...)
    local ok, err = pcall(fn, ...)
    return not ok and tostring(err) or nil
end

local function resources()
    local reg = SF.registerResource
    check(errorOf(reg, "bad id!", {}):find("StyleFramework.registerResource: id must be letters, digits and _", 1,
        true) ~= nil, "abilities.res: a bad id is refused with its message")
    check(errorOf(reg, 5, {}) ~= nil, "abilities.res: a non-text id is refused")
    check(errorOf(reg, "tab_bad", { get = function() end }):find(
        "StyleFramework.registerResource(tab_bad): expected { get = fn, spend = fn }", 1, true) ~= nil,
        "abilities.res: a def without spend is refused with its message")
    check(errorOf(reg, "endurance", { get = function() end, spend = function() end }):find(
        "StyleFramework.registerResource: a resource 'endurance' is already registered", 1, true) ~= nil,
        "abilities.res: a second resource of an id is refused with its message")
    local pool = {}
    local get = function(c) return pool[c.num] or 0 end
    local spend = function(c, amount) pool[c.num] = (pool[c.num] or 0) - amount end
    local made = reg("tab_mana", { name = "UI_TAB_Mana", get = get, spend = spend })
    check(made == SF.getResource("tab_mana") and made.id == "tab_mana" and made.name == "UI_TAB_Mana"
        and made.get == get and made.spend == spend and made.serverSpend == nil and made.format == nil,
        "abilities.res: registerResource returns what getResource finds")
    check(reg("tab_plain", { get = get, spend = spend }).name == "tab_plain", "abilities.res: name defaults to id")
    check(SF.getResource("tab_none") == nil, "abilities.res: an unknown resource is nil")
    local ids = SF._Abilities.resourceOrder()
    check(ids[1] == "endurance" and ids[#ids - 1] == "tab_mana" and ids[#ids] == "tab_plain",
        "abilities.res: resourceOrder is the registration order")
    ids[1] = "changed"
    check(SF._Abilities.resourceOrder()[1] == "endurance", "abilities.res: resourceOrder gives a copy")
    check(SF.formatResource("endurance", 0.054) == "5%", "abilities.res: endurance reads as a percent")
    check(SF.formatResource("tab_mana", 2.5) == "2.5" and SF.formatResource("tab_none", 3) == "3",
        "abilities.res: without a format a cost reads as the number")
    reg("tab_fmt", { get = get, spend = spend, format = function(a) return a * 10 end })
    reg("tab_boom", { get = get, spend = spend, format = function() error("boom") end })
    check(SF.formatResource("tab_fmt", 2) == "20", "abilities.res: format's result is made text")
    check(SF.formatResource("tab_boom", 2) == "2", "abilities.res: a failing format falls back to the number")
    local p = Player(61)
    p.stats.ENDURANCE = 0.75
    local endurance = SF.getResource("endurance")
    check(endurance.name == "UI_SF_Resource_Endurance" and endurance.get(p) == 0.75,
        "abilities.res: endurance reads the character's stat")
    endurance.spend(p, 0.25)
    check(p.stats.ENDURANCE == 0.5, "abilities.res: endurance spends the character's stat")
    return pool
end

local function costAndCooldown()
    local p = Player(62)
    local ability = { cost = { endurance = 3, tab_mana = -2, tab_none = 1, tab_plain = "2" }, cooldown = "1.5" }
    local cost = SF.abilityCost(p, ability, false)
    check(cost.endurance == 1 and cost.tab_mana == 0 and cost.tab_none == nil and cost.tab_plain == 2,
        "abilities.cost: capped endurance, no negatives, registered resources only")
    local heavySeen
    cost = SF.abilityCost(p, { cost = function(_, heavy) heavySeen = heavy return { tab_mana = 4 } end }, 1)
    check(cost.tab_mana == 4 and heavySeen == false, "abilities.cost: a cost function gets heavy == true")
    check(next(SF.abilityCost(p, { cost = function() error("x") end })) == nil
        and next(SF.abilityCost(p, {})) == nil, "abilities.cost: a failing or missing cost is free")
    check(SF.abilityCooldown(p, ability) == 1.5 and SF.abilityCooldown(p, { cooldown = -3 }) == 0
        and SF.abilityCooldown(p, {}) == 0, "abilities.cooldown: a number, at least 0")
    check(SF.abilityCooldown(p, { cooldown = function(c) return c == p and 2 or 9 end }) == 2,
        "abilities.cooldown: a cooldown function gets the character")
end

-- The ability every use test casts, and what its aim and the stubbed runEffect saw.
local function useSetup(pool)
    local seen = { sent = {}, tracks = {}, aim = "ok" }
    SF.runEffect = function(c, effect, target, data)
        seen.sent[#seen.sent + 1] = { c = c, effect = effect, target = target, data = data }
        return seen.sendOk ~= false, seen.sendWhy
    end
    SF.isHeavyMode = function() return seen.heavy end
    SF.findTracksForAbility = function(id) return id == "tab_zap" and { "tab_track" } or nil end
    SF.addProgressionPoints = function(c, track) seen.tracks[#seen.tracks + 1] = track end
    SF.registerAbility({ id = "tab_zap", group = "UI_TAB_G", known = function(c) return c.knowsZap == true end,
        range = 3, cost = { endurance = 0.25, tab_mana = 2 }, cooldown = 2,
        aim = function(c, heavy, point)
            seen.heavyAim, seen.point = heavy, point
            if seen.aim == "refuse" then return false, seen.refuseKey end
            if seen.aim == "error" then error("aim broke") end
            return nil, { power = 1 }
        end })
    -- Known only to this file's player, so other tests (the style page's lists) never see them.
    SF.registerAbility({ id = "tab_ride", known = function(c) return c.tabOwn == true end, inVehicle = true,
        range = 3, aim = function() return nil end })
    SF.registerAbility({ id = "tab_sneak", class = "sneak", known = function(c) return c.tabOwn == true end,
        range = 3, aim = function() return nil end })
    local p = Player(63)
    p.knowsZap, p.tabOwn = true, true
    pool[63] = 5
    return seen, p
end

local function useRefusals(p)
    local ok, why = SF.useAbility(nil, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Cannot", "abilities.use: no character can't")
    p.dead = true
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Cannot", "abilities.use: a dead character can't")
    p.dead = nil
    ok, why = SF.useAbility(p, "tab_nothing")
    check(not ok and why == "UI_SF_Ability_Unknown", "abilities.use: an unregistered ability is unknown")
    p.knowsZap = false
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Unknown", "abilities.use: one not known is unknown")
    p.knowsZap = true
    ok, why = SF.useAbility(p, "tab_sneak")
    check(not ok and why == "UI_SF_Ability_Cannot", "abilities.use: a sneak ability isn't used directly")
    p.vehicle = {}
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Vehicle", "abilities.use: not from a vehicle")
    check(SF.useAbility(p, "tab_ride") == true, "abilities.use: ... unless it allows it")
    p.vehicle = nil
end

-- How many values Abilities.use (and the public calls that tail-call it) return: exactly the old shapes.
local function count(...) return select("#", ...) end

local function useArity(seen, p, pool)
    local use = SF._Abilities.use
    require "StyleFramework/SF_Block"
    SF.registerAbility({ id = "tab_guard", class = "block", known = function(c) return c.tabOwn == true end,
        range = 3, aim = function() return nil end })
    check(count(use(nil, "tab_zap")) == 2 and count(use(p, "tab_nothing")) == 2
        and count(use(p, "tab_guard")) == 2 and count(use(p, "tab_sneak")) == 2,
        "abilities.arity: cannot, unknown, guard-only and sneak refusals return 2 values")
    p.vehicle = {}
    check(count(use(p, "tab_zap")) == 2, "abilities.arity: the vehicle refusal returns 2 values")
    check(count(SF.useSneakAbility(p, "tab_sneak")) == 2, "abilities.arity: useSneakAbility in a vehicle: 2 values")
    check(count(SF.useGuardAbility(p, "tab_guard")) == 2, "abilities.arity: useGuardAbility in a vehicle: 2 values")
    p.vehicle = nil
    pool[63] = 1
    check(count(use(p, "tab_zap")) == 3, "abilities.arity: not enough returns 3 values")
    pool[63] = 5
    seen.aim, seen.refuseKey = "refuse", "UI_TAB_NoRoom"
    check(count(use(p, "tab_zap")) == 2, "abilities.arity: aim refusing returns 2 values")
    seen.aim, seen.refuseKey = "ok", nil
    seen.sendOk = false
    check(count(use(p, "tab_zap")) == 2, "abilities.arity: not sent returns 2 values")
    seen.sendOk = nil
    check(count(use(p, "tab_ride")) == 1, "abilities.arity: used returns 1 value")
end

local function useAimAndSend(seen, p, pool)
    p.stats.ENDURANCE = 0.2
    local ok, why, arg = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_NotEnough" and arg == getText("UI_SF_Resource_Endurance"),
        "abilities.use: not enough endurance says which (" .. tostring(arg) .. ")")
    p.stats.ENDURANCE = 1
    pool[63] = 1
    ok, why, arg = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_NotEnough" and arg == getText("UI_TAB_Mana"),
        "abilities.use: resources are checked in order; not enough mana says which")
    pool[63] = 5
    seen.aim, seen.refuseKey = "refuse", "UI_TAB_NoRoom"
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_TAB_NoRoom", "abilities.use: aim refuses with its own message")
    seen.refuseKey = nil
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Cannot", "abilities.use: aim refusing without a message")
    seen.aim = "error"
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Cannot", "abilities.use: aim failing can't")
    seen.aim = "ok"
    seen.sendOk, seen.sendWhy = false, "out of range"
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_TooFar", "abilities.use: out of range is too far")
    seen.sendWhy = "cancelled"
    ok, why = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Cannot", "abilities.use: not sent otherwise can't")
    seen.sendOk, seen.sendWhy = nil, nil
    check(p.stats.ENDURANCE == 1 and pool[63] == 5 and #seen.tracks == 0
        and SF.abilityCooldownLeft(p, "tab_zap") == 0, "abilities.use: a refusal spends nothing, starts no cooldown")
end

local function useSuccess(seen, p, pool)
    seen.heavy = true
    local before = #seen.sent
    local ok, why, arg = SF.useAbility(p, "tab_zap")
    check(ok == true and why == nil and arg == nil, "abilities.use: used (" .. tostring(why) .. ")")
    local sent = seen.sent[before + 1]
    check(sent.c == p and sent.effect == "sf:ability:tab_zap" and sent.target == nil and sent.data.power == 1
        and sent.data.heavy == true and seen.heavyAim == true and seen.point == nil,
        "abilities.use: its effect is sent with aim's data and heavy mode")
    check(math.abs(p.stats.ENDURANCE - 0.75) < 1e-9 and pool[63] == 3, "abilities.use: it spends what it costs")
    check(#seen.tracks == 1 and seen.tracks[1] == "tab_track", "abilities.use: its progression track gets points")
    check(math.abs(SF.abilityCooldownLeft(p, "tab_zap") - 2) < 1e-9, "abilities.use: its cooldown starts")
    advanceClock(500)
    local left
    ok, why, left = SF.useAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Recharging" and left == "1.5",
        "abilities.use: recharging says how long (" .. tostring(left) .. ")")
    check(count(SF._Abilities.use(p, "tab_zap")) == 3, "abilities.arity: recharging returns 3 values")
    check(SF.abilityCooldownLeft(Player(64), "tab_zap") == 0, "abilities.use: another local player's own cooldown")
    advanceClock(1500)
    check(SF.abilityCooldownLeft(p, "tab_zap") == 0, "abilities.use: ready again after its cooldown")
    check(#seen.tracks == 1, "abilities.use: a refused use adds no points")
    seen.heavy = nil
end

local function slotsAndSneak(seen, p)
    local ok, why, arg = SF.useAbilitySlot(p, 3)
    check(not ok and why == "UI_SF_Ability_EmptySlot" and arg == "3", "abilities.slot: an empty slot says which")
    ok, why = SF.useAbilitySlot(nil, 1)
    check(not ok and why == "UI_SF_Ability_EmptySlot", "abilities.slot: no character is an empty slot")
    check(SF.setAbilitySlot(p, 3, "tab_zap"), "abilities.slot: slotted")
    p.knowsZap = false
    ok, why = SF.useAbilitySlot(p, 3)
    check(not ok and why == "UI_SF_Ability_Unavailable", "abilities.slot: a forgotten one is unavailable")
    p.knowsZap = true
    advanceClock(5000)
    check(SF.useAbilitySlot(p, 3) == true and #seen.tracks == 2, "abilities.slot: uses it, through useAbility")
    local before = #seen.sent
    check(SF.useSneakAbility(p, "tab_sneak") == true and #seen.sent == before + 1,
        "abilities.sneak: useSneakAbility uses a sneak ability")
    ok, why = SF.useSneakAbility(p, "tab_zap")
    check(not ok and why == "UI_SF_Ability_Recharging", "abilities.sneak: ... with the same rules")
end

local function serverCooldown()
    local A = SF._Abilities
    local caster = Player(65)
    function caster:getOnlineID() return 65 end
    local ability = SF.getAbility("tab_zap")
    check(A.COOLDOWN_SLACK == 0.8 and A.EFFECT_PREFIX == "sf:ability:", "abilities.server: the constants")
    check(A.serverCooldownReady(caster, ability), "abilities.server: ready at first")
    A.stampServerCooldown(caster, ability)
    check(not A.serverCooldownReady(caster, ability), "abilities.server: not right after")
    advanceClock(1599)
    check(not A.serverCooldownReady(caster, ability), "abilities.server: not before 80% of the cooldown")
    advanceClock(1)
    check(A.serverCooldownReady(caster, ability), "abilities.server: ready at 80% of the cooldown")
end

return function(T)
    check, SF, Player, advanceClock = T.check, T.SF, T.Player, T.advanceClock
    require "StyleFramework/SF_Abilities"
    local saved = {}
    for _, name in ipairs(PATCHED) do
        saved[name] = SF[name]
    end
    local textWas = getText
    getText = function(key, a) return key .. (a ~= nil and (" " .. tostring(a)) or "") end
    local ran, err = pcall(function()
        local pool = resources()
        costAndCooldown()
        local seen, p = useSetup(pool)
        useRefusals(p)
        useArity(seen, p, pool)
        useAimAndSend(seen, p, pool)
        useSuccess(seen, p, pool)
        slotsAndSneak(seen, p)
        serverCooldown()
    end)
    for _, name in ipairs(PATCHED) do
        SF[name] = saved[name]
    end
    getText = textWas
    check(ran, "abilities: the tests run without error: " .. tostring(err))
end
