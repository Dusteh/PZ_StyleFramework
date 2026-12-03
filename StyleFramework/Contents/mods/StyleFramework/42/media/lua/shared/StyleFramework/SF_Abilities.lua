-- Abilities: things a player casts or performs on a key, from any mod (spells, sword techniques...). Every mod's
-- abilities share one set of SF.ABILITY_SLOTS slots, each cast with its key (Options > Mods > Style
-- Framework); the player puts any ability they know in any slot, in the Styles tab's ability picker
-- (SF_StylePage.lua). Nothing is slotted
-- for them: a slot holds what the player put there, and keeps it while the ability is unavailable (its mod off, or
-- forgotten), so it comes back when the ability does.
--
--   local SF = require "StyleFramework/SF_Abilities"
--
--   SF.registerAbility{
--       id = "mymod_spark",            -- unique, letters, digits and _ (at most 48); prefix it with your mod's
--       group = "UI_MyMod_Group",      -- who it belongs to, shown as the window's heading for it ("Awakened: Spells")
--       name = "UI_MyMod_Spark", description = "UI_MyMod_Spark_Desc", -- translation keys (or plain text)
--       colour = { 0.7, 0.3, 1.0 },    -- its accent in the window, and whatever the mod draws with it
--       learn = "MyMod_Spark",         -- known when the character knows this recipe (an item's LearnedRecipes: the
--                                      -- game saves and syncs it), or
--       known = function(character) return true end, -- any other test; with both, both must hold
--       range = 12,                    -- tiles: how far from the caster it may land (the server refuses farther)
--       cost = { endurance = 0.05 },   -- resources it spends (SF.registerResource), or
--                                      -- function(character, heavy) -> such a table
--       cooldown = 1.5,                -- seconds before it can be used again, or function(character) -> seconds
--       inVehicle = false,             -- optional: true lets it be used from a vehicle
--       projectile = true,             -- optional: it flies somewhere. Aim follows the aim cursor while the aim
--                                      -- is held (the mouse; a controller's aim turns the character), else goes
--                                      -- straight ahead: SF.abilityAimPoint, passed to aim as `point`
--       aim = function(character, heavy, point) return target, data end, -- the caster's client: what it's aimed at.
--                                      -- target is a zombie, player, or nil for a point in data.x/y/z (or the
--                                      -- caster's own square); data is a flat table (SF_Effects.lua). Return
--                                      -- false, "UI_Key" to refuse with that message (nothing to aim at, say)
--       server = function(caster, target, point, data) end, -- the world's side (SF_Effects.lua); false cancels
--       show = function(caster, target, point, data) end,   -- every client
--   }
--
-- A block ability (class = "block") is what a raised guard does, used only through the Guard key: never in the
-- Abilities window, the Abilities tab or a mod's book (SF.getAbilities leaves it out), never in a slot, never used
-- with SF.useAbility. SF_Block.lua has its fields (fits, block, raise, auto) and the player's pick for the guard;
-- aim and range are optional for one (needed only if it raises something through its effect, as a shield does).
--
--   SF.registerResource("mymod_mana", {
--       name = "UI_MyMod_Mana",        -- what the window and a refusal ("Not enough Mana") call it
--       get = function(character) return 0.5 end,        -- how much the caster has, on their client
--       spend = function(character, amount) end,         -- takes it, on the caster's client
--       serverSpend = function(caster, amount) return true end, -- optional, for a resource the server keeps: takes
--                                      -- it there, and false refuses the ability (a client that lied about it)
--       format = function(amount) return "10" end,       -- optional: how a cost reads ("5%" for endurance)
--   })
--
-- "endurance" is built in (0-1, kept on the player's client, where the game keeps it). Using an ability, on the
-- caster's client: it must be known and off cooldown, the caster alive (and out of a vehicle unless it allows it)
-- with enough of every resource it costs; then aim, and the ability is sent as a Style Framework effect
-- ("sf:ability:<id>") that waits for the server's word. The server refuses it again if unknown or used again
-- before (80% of) its cooldown, or a serverSpend says no. Heavy mode (Caps Lock) is passed to aim and cost.
--
-- Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Attacks"

local Abilities = {}
SF._Abilities = Abilities

SF.ABILITY_SLOTS = 3
Abilities.COOLDOWN_SLACK = 0.8 -- the server takes a reuse after this share of the cooldown (lag between the two)
Abilities.EFFECT_PREFIX = "sf:ability:"

local abilities, order = {}, {}
local resources, resourceOrder = {}, {}

local function log(event, fields)
    local parts = { "[StyleFramework]", event }
    local keys = {}
    for k in pairs(fields or {}) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    for _, k in ipairs(keys) do
        parts[#parts + 1] = k .. "=" .. tostring(fields[k])
    end
    print(table.concat(parts, " "))
end
Abilities.log = log

local function call(fn, ...)
    local ok, result = pcall(fn, ...)
    if not ok then
        log("ability_callback_failed", { error = result })
        return nil
    end
    return result
end

-- Resources -----------------------------------------------------------------------------------------------------

function SF.registerResource(id, def)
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

function SF.getResource(id)
    return resources[id]
end

-- The resource ids, in the order they were registered (costs are checked, spent and shown in this order).
function Abilities.resourceOrder()
    local out = {}
    for i, id in ipairs(resourceOrder) do
        out[i] = id
    end
    return out
end

-- How a cost in resource id reads: its format, or the number.
function SF.formatResource(id, amount)
    local resource = resources[id]
    if resource and resource.format then
        local text = call(resource.format, amount)
        if text ~= nil then
            return tostring(text)
        end
    end
    return string.format("%g", amount)
end

SF.registerResource("endurance", {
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
})

-- Abilities -----------------------------------------------------------------------------------------------------

function SF.registerAbility(def)
    if type(def) ~= "table" or type(def.id) ~= "string" or not def.id:find("^[%w_]+$") or #def.id > 48 then
        error("StyleFramework.registerAbility: id must be letters, digits and _ (at most 48)", 2)
    end
    if abilities[def.id] then
        error("StyleFramework.registerAbility: an ability '" .. def.id .. "' is already registered", 2)
    end
    if def.class ~= nil and def.class ~= "block" and def.class ~= "sneak" then
        error("StyleFramework.registerAbility(" .. def.id .. "): class must be nil, \"block\" or \"sneak\"", 2)
    end
    local isBlock = def.class == "block"
    local isSneak = def.class == "sneak"
    local isTech = type(def.moves) == "table"
    if (not isBlock or def.aim ~= nil) and not isTech and
            (type(def.aim) ~= "function" or type(def.range) ~= "number") then
        error("StyleFramework.registerAbility(" .. def.id .. "): expected aim = function and range = tiles", 2)
    end
    if isTech and #def.moves < 1 then
        error("StyleFramework.registerAbility(" .. def.id .. "): moves (a technique's combo) must not be empty", 2)
    end
    if def.learn == nil and def.known == nil then
        error("StyleFramework.registerAbility(" .. def.id .. "): expected learn = recipe name or known = function", 2)
    end
    if type(def.cost) == "table" then
        for resource in pairs(def.cost) do
            if not resources[resource] then
                error("StyleFramework.registerAbility(" .. def.id .. "): no resource '" .. tostring(resource)
                    .. "' (SF.registerResource first)", 2)
            end
        end
    end
    local ability = { id = def.id, group = def.group or "UI_SF_Abilities_Other", name = def.name or def.id,
        description = def.description, colour = def.colour or { 0.8, 0.8, 0.85 }, learn = def.learn,
        known = def.known, range = def.range or (isTech and 2 or nil), cost = def.cost or {},
        cooldown = def.cooldown or 0, inVehicle = def.inVehicle == true, projectile = def.projectile == true,
        aim = def.aim or (isTech and function(c) return c end or nil), server = def.server,
        show = def.show, effect = Abilities.EFFECT_PREFIX .. def.id,
        class = isBlock and "block" or (isSneak and "sneak" or "slot"),
        technique = isTech or nil, moves = def.moves, onHit = def.onHit }
    -- Fields the framework doesn't use (a mod's own) are kept on the ability untouched.
    for k, v in pairs(def) do
        if ability[k] == nil then
            ability[k] = v
        end
    end
    abilities[def.id] = ability
    order[#order + 1] = def.id
    if isBlock and not ability.aim then
        return ability
    end
    if isTech then
        -- Using a melee technique starts its run on the caster's client; each hit lands onHit (sf:tech:<id>).
        -- Direct-cast abilities with `moves` (no onHit, with their own server effect) still get technique chains in
        -- the UI without overriding melee swings.
        local inner = ability.show
        ability.show = function(caster, target, point, data)
            if SF._Techniques and (def.onHit ~= nil or def.server == nil) then
                SF._Techniques.start(caster, def.id)
            end
            if inner then
                inner(caster, target, point, data)
            end
        end
        SF.registerEffect("sf:tech:" .. def.id, { range = ability.range, server = def.onHit, show = def.show })
    end
    SF.registerEffect(ability.effect, {
        range = ability.range,
        waitForServer = true,
        server = function(caster, target, point, data)
            local isNpcCaster = SF.isNpc and SF.isNpc(caster)
            if not isNpcCaster then
                if not caster or not SF.knowsAbility(caster, ability.id) then
                    log("ability_refused", { ability = ability.id, reason = "unknown" })
                    return false
                end
                if not Abilities.serverCooldownReady(caster, ability) then
                    log("ability_refused", { ability = ability.id, reason = "cooldown" })
                    return false
                end
                for resource, amount in pairs(SF.abilityCost(caster, ability, data and data.heavy == true)) do
                    local kept = resources[resource]
                    if kept and kept.serverSpend and amount > 0 and call(kept.serverSpend, caster, amount) == false then
                        log("ability_refused", { ability = ability.id, reason = "resource", resource = resource })
                        return false
                    end
                end
            end
            if ability.server and ability.server(caster, target, point, data) == false then
                return false
            end
            if not isNpcCaster then
                Abilities.stampServerCooldown(caster, ability)
            end
            log("ability_used", { ability = ability.id, x = math.floor(point.x), y = math.floor(point.y) })
        end,
        show = ability.show,
    })
    return ability
end

function SF.getAbility(id)
    return abilities[id]
end

-- registerAbilityGroup(group, { book = "UI_MyMod_Book", open = function(character) end }): optional, how a group
-- presents itself. book names its abilities' collection (Awakened's "Spellbook"), so the Abilities tab's button
-- reads "Open Spellbook"; open replaces what that button does (default: the Abilities window on the group).
local groups = {}
function SF.registerAbilityGroup(group, def)
    if type(group) ~= "string" or type(def) ~= "table" then
        error("StyleFramework.registerAbilityGroup: expected (group, { book, open })", 2)
    end
    groups[group] = { book = def.book, open = def.open }
    return groups[group]
end

function SF.getAbilityGroup(group)
    return groups[group] or {}
end

-- Whether an ability is a block ability (the guard's; SF_Block.lua).
function SF.isBlockAbility(ability)
    if type(ability) == "string" then
        ability = abilities[ability]
    end
    return ability ~= nil and ability.class == "block"
end

-- The registered abilities that go in slots, in the order they were registered (only group's, if given). Block
-- abilities are left out: they're the guard's (SF.getBlockAbilities).
function SF.getAbilities(group)
    local out = {}
    for _, id in ipairs(order) do
        local ability = abilities[id]
        if ability.class ~= "block" and (group == nil or ability.group == group) then
            out[#out + 1] = ability
        end
    end
    return out
end

-- The registered block abilities, in the order they were registered.
function SF.getBlockAbilities()
    local out = {}
    for _, id in ipairs(order) do
        if abilities[id].class == "block" then
            out[#out + 1] = abilities[id]
        end
    end
    return out
end

-- The groups of the slot abilities, in the order their first ability was registered.
function SF.getAbilityGroups()
    local out, seen = {}, {}
    for _, id in ipairs(order) do
        local group = abilities[id].group
        if abilities[id].class ~= "block" and not seen[group] then
            seen[group] = true
            out[#out + 1] = group
        end
    end
    return out
end

function SF.knowsAbility(character, id)
    local ability = abilities[id]
    if not ability or not character then
        return false
    end
    if ability.learn and character:isRecipeKnown(ability.learn) ~= true then
        return false
    end
    if ability.known and call(ability.known, character) ~= true then
        return false
    end
    return true
end

function SF.knownAbilities(character, group)
    local out = {}
    for _, ability in ipairs(SF.getAbilities(group)) do
        if SF.knowsAbility(character, ability.id) then
            out[#out + 1] = ability
        end
    end
    return out
end

-- What using it costs now: { resource = amount }, amounts 0 or more (endurance at most 1).
function SF.abilityCost(character, ability, heavy)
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

function SF.abilityCooldown(character, ability)
    local value = ability.cooldown
    if type(value) == "function" then
        value = call(value, character)
    end
    return math.max(tonumber(value) or 0, 0)
end

-- Slots: what the player put in each, by id, in the character's modData (saved with them, like their style picks).

local function slotData(character)
    local md = character:getModData()
    md.SFAbilities = md.SFAbilities or {}
    md.SFAbilities.slots = md.SFAbilities.slots or {}
    return md.SFAbilities.slots
end

-- The id the player put in slot, whether or not it's available now.
function SF.getAbilitySlotId(character, slot)
    return slotData(character)[slot]
end

-- The ability in slot, if it's registered, known now, and not a block ability.
function SF.getAbilitySlot(character, slot)
    local id = slotData(character)[slot]
    if id and abilities[id] and abilities[id].class ~= "block" and SF.knowsAbility(character, id) then
        return abilities[id]
    end
    return nil
end

-- setAbilitySlot(character, slot, id): puts a known ability in a slot (nil empties it); an ability is in one slot
-- at most, so it leaves any other. Returns whether it did.
function SF.setAbilitySlot(character, slot, id)
    if type(slot) ~= "number" or slot < 1 or slot > SF.ABILITY_SLOTS or slot % 1 ~= 0 then
        return false
    end
    if id ~= nil and (not SF.knowsAbility(character, id) or
        abilities[id].class == "block" or abilities[id].class == "sneak") then
        return false
    end
    local slots = slotData(character)
    for i = 1, SF.ABILITY_SLOTS do
        if id ~= nil and slots[i] == id then
            slots[i] = nil
        end
    end
    slots[slot] = id
    log("ability_slotted", { ability = tostring(id), slot = slot })
    return true
end

-- Cooldowns: the caster's client keeps its own (the window shows it); the server keeps one per player too, so a
-- modified client can't go faster.

local readyAt = {}    -- [playerNum .. ":" .. id] = ms, on the caster's client
local serverLast = {} -- [onlineId .. ":" .. id] = ms, on the server

local function localKey(character, id)
    return tostring(character:getPlayerNum()) .. ":" .. id
end

-- Seconds until a local player can use it again (0 when ready).
function SF.abilityCooldownLeft(character, id)
    local at = readyAt[localKey(character, id)]
    if not at then
        return 0
    end
    return math.max(0, (at - getTimestampMs()) / 1000)
end

function Abilities.serverCooldownReady(caster, ability)
    local key = tostring(caster:getOnlineID()) .. ":" .. ability.id
    local now = getTimestampMs()
    local last = serverLast[key]
    if last and now - last < SF.abilityCooldown(caster, ability) * 1000 * Abilities.COOLDOWN_SLACK then
        return false
    end
    return true
end

function Abilities.stampServerCooldown(caster, ability)
    local key = tostring(caster:getOnlineID()) .. ":" .. ability.id
    serverLast[key] = getTimestampMs()
end

-- abilityAimPoint(character, range): where a local player's projectile goes, as { x, y, z, aimed, target }. While
-- they hold the aim: a mouse player's cursor, on the character whose body is under it if any (target: zombie, NPC
-- or player; SF.characterUnderCursor, so the cursor on a chest aims at that character, not at the floor behind
-- it), else the floor point under the aim reticle; a controller's `range` tiles the way they face (its aim turns
-- the character). Otherwise `range` tiles straight ahead. aimed says whether the aim was held.
--
-- The reticle is read the game's way (IsoPlayer's aim vector): the cursor at the character's aim height
-- (getAimOriginPosZ: their chest), so the point is the floor straight down-screen of the cursor, where the game
-- draws the reticle's ground circle. Read at the floor instead, the point would be the floor the cursor itself
-- covers: about a tile further up-screen.
function SF.aimHeight(character)
    if character.getAimOriginPosZ then
        local h = tonumber(character:getAimOriginPosZ())
        if h then
            return h
        end
    end
    return character:getZ()
end

function SF.abilityAimPoint(character, range)
    local z = character:getZ()
    local aiming = character:isAiming() == true
    if character:getJoypadBind() == -1 then
        local target = SF.characterUnderCursor and SF.characterUnderCursor(character)
        if target then
            return { x = target:getX(), y = target:getY(), z = math.floor(z), aimed = aiming, target = target }
        end
        if aiming then
            local ok, wx, wy = pcall(ISCoordConversion.ToWorld,
                getMouseXScaled(), getMouseYScaled(), SF.aimHeight(character))
            if ok and wx and wy then
                return { x = wx, y = wy, z = math.floor(z), aimed = true }
            end
        end
    end
    local dir = character:getForwardDirection()
    range = tonumber(range) or 1
    return { x = character:getX() + dir:getX() * range, y = character:getY() + dir:getY() * range,
        z = math.floor(z), aimed = aiming }
end

-- useAbility(character, id): a local player uses an ability they know, slotted or not. Returns true, or false, a
-- translation key saying why not, and its argument (the seconds left, the resource lacking). A block ability is
-- refused ("only with the guard"): the guard raises it (SF.useGuardAbility, SF_Block.lua).
function SF.useAbility(character, id)
    local ok, result = Abilities.use(character, id, false, false)
    if ok then
        pcall(function()
            local tracks = SF.findTracksForAbility(id)
            if tracks then
                for _, trackId in ipairs(tracks) do
                    SF.addProgressionPoints(character, trackId, 1)
                end
            end
        end)
    end
    return ok, result
end

function SF.useSneakAbility(character, id)
    return Abilities.use(character, id, false, true)
end

-- Sneak abilities (class = "sneak"): picked on the Styles page's Sneak row, triggered once when entering sneak
-- (won't repeat until exiting sneak and re-entering).
local function sneakData(character)
    local md = character:getModData()
    md.SFAbilities = md.SFAbilities or {}
    return md.SFAbilities
end

function SF.knownSneakAbilities(character)
    local list = {}
    for _, id in ipairs(order) do
        local ab = abilities[id]
        if ab and ab.class == "sneak" and SF.knowsAbility(character, id) then
            list[#list + 1] = ab
        end
    end
    return list
end

function SF.getSneakAbilityId(character)
    local pick = character and sneakData(character).sneak or nil
    if pick == "none" then return nil end
    return pick
end

function SF.setSneakAbility(character, id)
    if not character then return false end
    if id == nil then
        sneakData(character).sneak = "none"
        return true
    end
    local ab = abilities[id]
    if not ab or ab.class ~= "sneak" or not SF.knowsAbility(character, id) then
        return false
    end
    sneakData(character).sneak = id
    return true
end

function SF.sneakAbilityFor(character)
    if not character then return nil end
    local raw = sneakData(character).sneak
    if raw == "none" then return nil end
    if raw then
        local ab = abilities[raw]
        if ab and ab.class == "sneak" and SF.knowsAbility(character, raw) then
            return ab
        end
    end
    local known = SF.knownSneakAbilities(character)
    local best
    for _, ab in ipairs(known) do
        if ab.auto ~= nil and (not best or ab.auto > best.auto) then
            best = ab
        end
    end
    return best or known[1]
end

local wasSneaking = {} -- playerNum -> bool
function SF.sneakTick(character)
    if not character or character:isDead() or not character:isLocalPlayer() then
        return
    end
    local num = character:getPlayerNum()
    local now = character.isSneaking and character:isSneaking() == true
    local prev = wasSneaking[num] == true
    wasSneaking[num] = now
    if now and not prev then
        local ab = SF.sneakAbilityFor(character)
        if ab then
            SF.useSneakAbility(character, ab.id)
        end
    end
end

-- use(character, id, viaGuard, viaSneak): useAbility, plus guard (viaGuard) and sneak (viaSneak) abilities.
function Abilities.use(character, id, viaGuard, viaSneak)
    if not character or character:isDead() then
        return false, "UI_SF_Ability_Cannot"
    end
    local ability = abilities[id]
    if not ability or not SF.knowsAbility(character, id) then
        return false, "UI_SF_Ability_Unknown"
    end
    if ability.class == "block" and (not viaGuard or not ability.aim) then
        return false, "UI_SF_Ability_GuardOnly"
    end
    if ability.class == "sneak" and not viaSneak then
        return false, "UI_SF_Ability_Cannot"
    end
    -- A channelled ability (SF_Channels.lua) used again while it runs ends it, free.
    if Abilities.channelRelease and Abilities.channelRelease(character, id) then
        return true
    end
    if character:getVehicle() and not ability.inVehicle then
        return false, "UI_SF_Ability_Vehicle"
    end
    local left = SF.abilityCooldownLeft(character, id)
    if left > 0 then
        return false, "UI_SF_Ability_Recharging", string.format("%.1f", left)
    end
    local heavy = SF.isHeavyMode(character) == true
    local cost = SF.abilityCost(character, ability, heavy)
    for _, resource in ipairs(resourceOrder) do
        local amount = cost[resource]
        if amount and amount > 0 and (tonumber(call(resources[resource].get, character)) or 0) < amount then
            return false, "UI_SF_Ability_NotEnough", getText(resources[resource].name)
        end
    end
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
    data = data or {}
    data.heavy = heavy
    if not data.enhancements then
        data.enhancements = {}
    end
    local sent, why = SF.runEffect(character, ability.effect, target or nil, data)
    if not sent then
        log("ability_not_sent", { ability = id, why = why })
        return false, why == "out of range" and "UI_SF_Ability_TooFar" or "UI_SF_Ability_Cannot"
    end
    for _, resource in ipairs(resourceOrder) do
        local amount = cost[resource]
        if amount and amount > 0 then
            call(resources[resource].spend, character, amount)
        end
    end
    readyAt[localKey(character, id)] = getTimestampMs() + SF.abilityCooldown(character, ability) * 1000
    return true
end

-- useAbilitySlot(character, slot): uses what's in a local player's slot. Returns as useAbility does.
function SF.useAbilitySlot(character, slot)
    local id = character and SF.getAbilitySlotId(character, slot)
    if not id then
        return false, "UI_SF_Ability_EmptySlot", tostring(slot)
    end
    if not SF.getAbilitySlot(character, slot) then
        return false, "UI_SF_Ability_Unavailable"
    end
    return SF.useAbility(character, id)
end

return SF
