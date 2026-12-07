-- Resources, an ability's cost and cooldown, and using one (moved from SF_Abilities.lua, which requires this file and
-- calls AbilityUse.setup(SF, deps) once; mods use them through SF_Abilities.lua as before). Loading this file alone
-- defines nothing: setup puts the functions on SF and SF._Abilities, and registers the built-in endurance.
local AbilityUse = {}

-- Set by AbilityUse.setup: the framework, SF._Abilities, and SF_Abilities.lua's registries and helpers.
local SF, Abilities, abilities, resources, resourceOrder, log, call
local readyAt    -- [playerNum .. ":" .. id] = ms, on the caster's client
local serverLast -- [onlineId .. ":" .. id] = ms, on the server

-- The functions setup puts on SF, and on SF._Abilities.
local api, onAbilities = {}, {}

-- Resources -----------------------------------------------------------------------------------------------------

function api.registerResource(id, def)
    if type(id) ~= "string" or not id:find("^[%w_]+$") then
        error("StyleFramework.registerResource: id must be letters, digits and _", 2)
    end
    if resources[id] then
        error("StyleFramework.registerResource: a resource '" .. id .. "' is already registered", 2)
    end
    if type(def) ~= "table" or type(def.get) ~= "function" or type(def.spend) ~= "function" then
        error("StyleFramework.registerResource(" .. id .. "): expected { get = fn, spend = fn }", 2)
    end
    resources[id] = { id = id, name = def.name or id, get = def.get, spend = def.spend,
        serverSpend = def.serverSpend, format = def.format }
    resourceOrder[#resourceOrder + 1] = id
    return resources[id]
end

function api.getResource(id)
    return resources[id]
end

-- The resource ids, in the order they were registered (costs are checked, spent and shown in this order).
function onAbilities.resourceOrder()
    local out = {}
    for i, id in ipairs(resourceOrder) do
        out[i] = id
    end
    return out
end

-- How a cost in resource id reads: its format, or the number.
function api.formatResource(id, amount)
    local resource = resources[id]
    if resource and resource.format then
        local text = call(resource.format, amount)
        if text ~= nil then
            return tostring(text)
        end
    end
    return string.format("%g", amount)
end

local endurance = {
    name = "UI_SF_Resource_Endurance",
    get = function(character)
        return character:getStats():get(CharacterStat.ENDURANCE)
    end,
    spend = function(character, amount)
        character:getStats():remove(CharacterStat.ENDURANCE, amount)
    end,
    format = function(amount)
        return string.format("%d%%", math.floor(amount * 100 + 0.5))
    end,
}

-- Cost and cooldown -----------------------------------------------------------------------------------------------

-- What using it costs now: { resource = amount }, amounts 0 or more (endurance at most 1).
function api.abilityCost(character, ability, heavy)
    local cost = ability.cost
    if type(cost) == "function" then
        cost = call(cost, character, heavy == true)
    end
    local out = {}
    for resource, amount in pairs(type(cost) == "table" and cost or {}) do
        amount = math.max(tonumber(amount) or 0, 0)
        if resource == "endurance" then
            amount = math.min(amount, 1)
        end
        if resources[resource] then
            out[resource] = amount
        end
    end
    return out
end

function api.abilityCooldown(character, ability)
    local value = ability.cooldown
    if type(value) == "function" then
        value = call(value, character)
    end
    return math.max(tonumber(value) or 0, 0)
end

-- Cooldowns: the caster's client keeps its own (the window shows it); the server keeps one per player too, so a
-- modified client can't go faster.

local function localKey(character, id)
    return tostring(character:getPlayerNum()) .. ":" .. id
end

-- Seconds until a local player can use it again (0 when ready).
function api.abilityCooldownLeft(character, id)
    local at = readyAt[localKey(character, id)]
    if not at then
        return 0
    end
    return math.max(0, (at - getTimestampMs()) / 1000)
end

function onAbilities.serverCooldownReady(caster, ability)
    local key = tostring(caster:getOnlineID()) .. ":" .. ability.id
    local now = getTimestampMs()
    local last = serverLast[key]
    if last and now - last < SF.abilityCooldown(caster, ability) * 1000 * Abilities.COOLDOWN_SLACK then
        return false
    end
    return true
end

function onAbilities.stampServerCooldown(caster, ability)
    local key = tostring(caster:getOnlineID()) .. ":" .. ability.id
    serverLast[key] = getTimestampMs()
end

-- Using an ability ------------------------------------------------------------------------------------------------

-- useAbility(character, id): a local player uses an ability they know, slotted or not. Returns true, or false, a
-- translation key saying why not, and its argument (the seconds left, the resource lacking). A block ability is
-- refused ("only with the guard"): the guard raises it (SF.useGuardAbility, SF_Block.lua).
function api.useAbility(character, id)
    local ok, why, arg = Abilities.use(character, id, false, false)
    if ok then
        pcall(function()
            local tracks = SF.findTracksForAbility(id)
            if tracks then
                for _, trackId in ipairs(tracks) do
                    SF.addProgressionPoints(character, trackId)
                end
            end
        end)
        return true
    end
    return ok, why, arg
end

function api.useSneakAbility(character, id)
    return Abilities.use(character, id, false, true)
end

-- The ability id names, if this caster may use it this way; else nil and the key saying why not.
local function usable(character, id, viaGuard, viaSneak)
    if not character or character:isDead() then
        return nil, "UI_SF_Ability_Cannot"
    end
    local ability = abilities[id]
    if not ability or not SF.knowsAbility(character, id) then
        return nil, "UI_SF_Ability_Unknown"
    end
    if ability.class == "block" and (not viaGuard or not ability.aim) then
        return nil, "UI_SF_Ability_GuardOnly"
    end
    if ability.class == "sneak" and not viaSneak then
        return nil, "UI_SF_Ability_Cannot"
    end
    return ability
end

-- Why it can't be used now (in a vehicle, recharging): the key and its argument; nil when it can.
local function notReady(character, ability, id)
    if character:getVehicle() and not ability.inVehicle then
        return "UI_SF_Ability_Vehicle"
    end
    local left = SF.abilityCooldownLeft(character, id)
    if left > 0 then
        return "UI_SF_Ability_Recharging", string.format("%.1f", left)
    end
    return nil
end

-- The first resource (in order) the caster has less of than cost asks, or nil.
local function lacking(character, cost)
    for _, resource in ipairs(resourceOrder) do
        local amount = cost[resource]
        if amount and amount > 0 and (tonumber(call(resources[resource].get, character)) or 0) < amount then
            return resource
        end
    end
    return nil
end

-- Aims it: true, target, data; or false and the key saying why not.
local function aim(character, ability, id, heavy)
    local point = nil
    if ability.projectile then
        local okPoint, at = pcall(SF.abilityAimPoint, character, ability.range)
        if not okPoint then
            log("ability_aim_failed", { ability = id, error = at })
            return false, "UI_SF_Ability_Cannot"
        end
        point = at
    end
    local ok, target, data = pcall(ability.aim, character, heavy, point)
    if not ok then
        log("ability_aim_failed", { ability = id, error = target })
        return false, "UI_SF_Ability_Cannot"
    end
    if target == false then
        return false, data or "UI_SF_Ability_Cannot"
    end
    return true, target, data
end

local function spend(character, cost)
    for _, resource in ipairs(resourceOrder) do
        local amount = cost[resource]
        if amount and amount > 0 then
            call(resources[resource].spend, character, amount)
        end
    end
end

-- use(character, id, viaGuard, viaSneak): useAbility, plus guard (viaGuard) and sneak (viaSneak) abilities.
function onAbilities.use(character, id, viaGuard, viaSneak)
    local ability, refused = usable(character, id, viaGuard, viaSneak)
    if not ability then
        return false, refused
    end
    -- A channelled ability (SF_Channels.lua) used again while it runs ends it, free.
    if Abilities.channelRelease and Abilities.channelRelease(character, id) then
        return true
    end
    local key, arg = notReady(character, ability, id)
    if arg then
        return false, key, arg
    elseif key then
        return false, key -- exactly 2 values, as before (the vehicle refusal has no argument)
    end
    local heavy = SF.isHeavyMode(character) == true
    local cost = SF.abilityCost(character, ability, heavy)
    local short = lacking(character, cost)
    if short then
        return false, "UI_SF_Ability_NotEnough", getText(resources[short].name)
    end
    local aimed, target, data = aim(character, ability, id, heavy)
    if not aimed then
        return false, target
    end
    data = data or {}
    data.heavy = heavy
    local sent, why = SF.runEffect(character, ability.effect, target or nil, data)
    if not sent then
        log("ability_not_sent", { ability = id, why = why })
        return false, why == "out of range" and "UI_SF_Ability_TooFar" or "UI_SF_Ability_Cannot"
    end
    spend(character, cost)
    readyAt[localKey(character, id)] = getTimestampMs() + SF.abilityCooldown(character, ability) * 1000
    return true
end

-- useAbilitySlot(character, slot): uses what's in a local player's slot. Returns as useAbility does.
function api.useAbilitySlot(character, slot)
    local id = character and SF.getAbilitySlotId(character, slot)
    if not id then
        return false, "UI_SF_Ability_EmptySlot", tostring(slot)
    end
    if not SF.getAbilitySlot(character, slot) then
        return false, "UI_SF_Ability_Unavailable"
    end
    return SF.useAbility(character, id)
end

-- Puts the functions above on sf and deps.Abilities (SF._Abilities), with fresh cooldowns, and registers the
-- built-in endurance. deps: SF_Abilities.lua's { Abilities, abilities (id -> ability), resources (id -> resource),
-- resourceOrder (ids), log(event, fields), call(fn, ...) }.
function AbilityUse.setup(sf, deps)
    SF, Abilities, abilities = sf, deps.Abilities, deps.abilities
    resources, resourceOrder, log, call = deps.resources, deps.resourceOrder, deps.log, deps.call
    readyAt, serverLast = {}, {}
    for name, fn in pairs(api) do
        SF[name] = fn
    end
    for name, fn in pairs(onAbilities) do
        Abilities[name] = fn
    end
    SF.registerResource("endurance", endurance)
end

return AbilityUse
