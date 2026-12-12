-- Project A-Life's NPCs' healing and damage (SF_NpcALife.lua requires this; its kind's heal and damage): see
-- SF_NpcALife.lua's "Healing" and "Damage" notes. Reaches A-Life only by name (the ProjectALife global) when called;
-- loading this defines nothing else and touches nothing.
local ALifeHealth = {}

-- Healing: Health, ShellSimulation and Wounds, or nil without Health or ShellSimulation.setHealth.
local function healParts()
    local A = ProjectALife
    local Health, Sim, Wounds = A and A.Health, A and A.ShellSimulation, A and A.Wounds
    if type(Health) ~= "table" or type(Sim) ~= "table"
            or type(Sim.setHealth) ~= "function" then
        return nil
    end
    return Health, Sim, Wounds
end

-- The world hours and its refreshed wound list.
local function injuriesNow(Health, npc, data)
    local hours = type(Health.worldHours) == "function" and Health.worldHours() or 0
    if type(Health.refreshInjuries) == "function" then
        Health.refreshInjuries(data)
    end
    local list = (type(Health.injuriesOf) == "function" and Health.injuriesOf(npc, data)) or {}
    return hours, list
end

-- bleeds(injury): Wounds.bleeding at hours, false when A-Life has no Wounds.bleeding.
local function bleedTest(Wounds, hours)
    local canBleed = type(Wounds) == "table" and type(Wounds.bleeding) == "function"
    return function(injury)
        return canBleed and Wounds.bleeding(injury, hours)
    end
end

local function severity(injury)
    return tonumber(injury.s) or 0
end

-- The worst open wound: bleeding over not, then the most severe (the first on a tie).
local function worstWound(list, bleeds)
    local worst
    for _, injury in ipairs(list) do
        local bleeding = bleeds(injury)
        local open = bleeding or (not injury.b and severity(injury) > 0)
        if open and (not worst or (bleeding and not bleeds(worst)) or severity(injury) > severity(worst)) then
            worst = injury
        end
    end
    return worst
end

-- Bandages worst as its kits do, then applies and persists the list as its splinting does.
local function bandage(Health, data, list, worst, hours, share)
    worst.b = true
    if tonumber(worst.s) and worst.s > 0 then
        worst.s = math.max(0, worst.s - math.max(10, 40 * share))
    end
    if type(Health.applyInjuries) == "function" then
        Health.applyInjuries(data, list, hours)
    end
    if type(Health.persistInjuries) == "function" then
        Health.persistInjuries(data)
    end
end

-- Whether any wound still bleeds (every one asked, as before).
local function anyBleeding(list, bleeds)
    local stillBleeding = false
    for _, injury in ipairs(list) do
        if bleeds(injury) then
            stillBleeding = true
        end
    end
    return stillBleeding
end

-- A-Life's full and true health of npc (0 when it can't say).
local function simHealth(Sim, npc)
    local full = type(Sim.maximumFor) == "function" and tonumber(Sim.maximumFor(npc)) or 0
    local now = type(Sim.trueHealth) == "function" and tonumber(Sim.trueHealth(npc)) or 0
    return full, now
end

-- Raises its health by share (A-Life's, else the body's, capped at full or 1): whether it was raised.
local function raiseHealth(Sim, npc, share)
    local full, now = simHealth(Sim, npc)
    if full > 0 and now > 0 and now < full then
        Sim.setHealth(npc, math.min(full, now + full * share))
        return true
    end
    if npc.getHealth and npc.setHealth then
        local h = tonumber(npc:getHealth()) or 0
        local cap = full > 0 and full or 1.0
        if h > 0 and h < cap then
            npc:setHealth(math.min(cap, h + cap * share))
            return true
        end
    end
    return false
end

-- The kind's heal: nil without A-Life's Health, "not_needed", or { closed = the closed wound's k, or "" }.
function ALifeHealth.heal(npc, share)
    local Health, Sim, Wounds = healParts()
    if not Health then
        return nil
    end
    local data = npc:getModData()
    local hours, list = injuriesNow(Health, npc, data)
    local bleeds = bleedTest(Wounds, hours)
    local worst = worstWound(list, bleeds)
    if worst then
        bandage(Health, data, list, worst, hours, share)
    end
    local stillBleeding = anyBleeding(list, bleeds)
    local bledOut = data.ProjectALifeBleedOutAtMs ~= nil
    if not stillBleeding then
        data.ProjectALifeBleedOutAtMs = nil
    end
    local raised = raiseHealth(Sim, npc, share)
    if not worst and not raised and not (bledOut and not stillBleeding) then
        return "not_needed"
    end
    return { closed = worst and tostring(worst.k) or "" }
end

-- { dead = true } after killing npc when to is none left; else nil.
local function killedAt(npc, attacker, to)
    if to <= 0 then
        npc:Kill(attacker)
        return { dead = true }
    end
    return nil
end

-- Damage when A-Life can't say its health: the body's own (capped at A-Life's full, else at least 1).
local function damageBody(npc, attacker, share, full)
    if not (npc.getHealth and npc.setHealth) then
        return nil
    end
    local h = tonumber(npc:getHealth()) or 0
    if h <= 0 then return nil end
    local cap = full > 0 and full or math.max(1.0, h)
    local to = h - cap * share
    local dead = killedAt(npc, attacker, to)
    if dead then return dead end
    npc:setHealth(to)
    return {}
end

-- The kind's healthShare: what's left of its full health (0-1), weighed as damage below weighs it. nil: can't say.
function ALifeHealth.share(npc)
    local Sim = ProjectALife and ProjectALife.ShellSimulation
    if type(Sim) ~= "table" then return nil end
    local full, now = simHealth(Sim, npc)
    if full <= 0 or now <= 0 then
        now = npc.getHealth and tonumber(npc:getHealth()) or 0
        full = full > 0 and full or math.max(1.0, now)
    end
    return math.max(0, math.min(1, now / full))
end

-- The kind's damage: nil when it can't, { dead = true } once killed, else {}.
function ALifeHealth.damage(npc, attacker, share)
    local A = ProjectALife
    local Sim, Health = A and A.ShellSimulation, A and A.Health
    if type(Sim) ~= "table" or type(Sim.setHealth) ~= "function" then
        return nil
    end
    local full, before = simHealth(Sim, npc)
    if full <= 0 or before <= 0 then
        return damageBody(npc, attacker, share, full)
    end
    local to = before - full * share
    local dead = killedAt(npc, attacker, to)
    if dead then return dead end
    Sim.setHealth(npc, to)
    if type(Health) == "table" and type(Health.onEngineHit) == "function" then
        pcall(Health.onEngineHit, npc, attacker, "Torso_Upper", nil, to, false, nil, false)
    end
    return {}
end

return ALifeHealth
