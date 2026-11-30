-- Generic NPC Abilities: lets any mod opt its Style Framework abilities (SF_Abilities.lua) into NPC usage across
-- every NPC mod Style Framework supports (Echoes of Humanity, Project A-Life, Bandits, Knoxbound Survivors, and any
-- third-party NPC kind registered with SF.registerNpcKind) — with no separate per-NPC-mod patch mods.
--
--   local SF = require "StyleFramework/SF_NpcAbilities"
--
--   -- 1) Opt an existing ability into NPC usage (standalone chance and/or via a kit):
--   SF.enableNpcAbility("awakened_arcane_bolt", {
--       role = "offense",          -- "offense" | "control" | "defense" | "heal" | "utility"
--       chance = 0,                -- standalone % per NPC (0 when granted via a kit); or function() -> percent
--       range = 10,                -- override max cast range (defaults to ability.range)
--       minRange = 0,              -- minimum distance to target (optional)
--       cooldown = 6,              -- seconds (defaults to ability.cooldown; scaled by NpcAbilityCooldownMultiplier)
--       heavyChance = 15,          -- % chance to cast Heavy variant
--       reaction = nil,            -- optional SF.registerNpcReaction id for cast anim
--       requires = function(npc, kind, id) return true end, -- optional prerequisite
--       shouldUse = function(npc, ctx) return ok, target, point, data end, -- optional custom AI hook
--   })
--
--   -- 2) Or register an archetype kit (grants minAbilities..maxAbilities from a list to a % of NPCs):
--   SF.registerNpcAbilityKit("awakened_mage", {
--       chance = function() return 5 end,
--       minAbilities = 1,
--       maxAbilities = 3,
--       abilities = { "awakened_arcane_bolt", "awakened_firebolt", "awakened_frost_nova", "awakened_mend" },
--       requires = function(npc, kind, id) return true end,
--   })
--
--   SF.getNpcAbilities(npc)                       -- deterministic list of ability ids this NPC knows
--   SF.npcUseAbility(npc, abilityId, target, data, heavy) -- direct cast (dev kit / tests / scripted AI)
--
-- Runs where the world is kept (single player, or the multiplayer server); effects broadcast to clients through
-- SF_Effects.lua (casterKind = "npc"). Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Abilities"
require "StyleFramework/SF_NpcMods"
require "StyleFramework/SF_NpcFactions"
require "StyleFramework/SF_Powers"
require "StyleFramework/SF_Attacks"

local NA = {}
SF._NpcAbilities = NA
SF._npcHeavy = SF._npcHeavy or {}

NA.TICK_MS = 500
NA.GLOBAL_COOLDOWN_MS = 2500
NA.HEAL_THRESHOLD = 0.68

local configs = {}     -- abilityId -> config
local configOrder = {} -- ordered abilityIds
local kits = {}        -- kitId -> kitDef
local kitOrder = {}    -- ordered kitIds
local cooldowns = {}   -- npcId -> { global = untilMs, [abilityId] = untilMs }
local lastTickMs = 0

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return math.floor((os.clock() or 0) * 1000)
end

local function log(event, fields)
    if SF._Abilities and SF._Abilities.log then
        SF._Abilities.log(event, fields)
    end
end

local function safeCall(fn, label, ...)
    if type(fn) ~= "function" then return true, nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then
        log("npc_ability_hook_failed", { hook = label, error = tostring(a) })
        return false, nil
    end
    return true, a, b, c, d
end

local function resolveNum(v, default, ...)
    if type(v) == "function" then
        local ok, r = safeCall(v, "number", ...)
        return (ok and tonumber(r)) or default
    end
    return tonumber(v) or default
end

local function randFloat(lo, hi)
    if ZombRandFloat then return ZombRandFloat(lo, hi) end
    return lo + (hi - lo) * math.random()
end

-- Sandbox helpers ------------------------------------------------------------------------------------------------

function NA.enabled()
    local vars = SandboxVars and SandboxVars.StyleFramework
    if vars and type(vars.NpcAbilitiesEnabled) == "boolean" then
        return vars.NpcAbilitiesEnabled
    end
    return true
end

function NA.chanceMultiplier()
    local vars = SandboxVars and SandboxVars.StyleFramework
    local v = vars and tonumber(vars.NpcAbilityChanceMultiplier)
    return v ~= nil and math.max(0, v) or 1.0
end

function NA.cooldownMultiplier()
    local vars = SandboxVars and SandboxVars.StyleFramework
    local v = vars and tonumber(vars.NpcAbilityCooldownMultiplier)
    return v ~= nil and math.max(0.1, v) or 1.5
end

function NA.hurtPlayers()
    local vars = SandboxVars and SandboxVars.StyleFramework
    if vars and type(vars.NpcAbilitiesHurtPlayers) == "boolean" then
        return vars.NpcAbilitiesHurtPlayers
    end
    return true
end

-- Registration ---------------------------------------------------------------------------------------------------

function SF.enableNpcAbility(abilityId, config)
    if type(abilityId) ~= "string" or abilityId == "" then
        error("StyleFramework.enableNpcAbility: expected abilityId string", 2)
    end
    config = type(config) == "table" and config or {}
    local isNew = configs[abilityId] == nil
    configs[abilityId] = {
        id = abilityId,
        role = config.role or "offense",
        chance = config.chance or 0,
        range = config.range,
        minRange = tonumber(config.minRange) or 0,
        cooldown = config.cooldown,
        heavyChance = config.heavyChance or 0,
        reaction = config.reaction,
        requires = config.requires,
        shouldUse = config.shouldUse,
        priority = tonumber(config.priority) or 0,
        applyList = config.applyList,
    }
    if isNew then
        configOrder[#configOrder + 1] = abilityId
    end
    return configs[abilityId]
end

function SF.getNpcAbilityConfig(abilityId)
    return configs[abilityId]
end

function SF.registerNpcAbilityKit(kitId, def)
    if type(kitId) ~= "string" or not kitId:find("^[%w_%.:%-]+$") then
        error("StyleFramework.registerNpcAbilityKit: invalid kitId", 2)
    end
    if type(def) ~= "table" or type(def.abilities) ~= "table" or #def.abilities == 0 then
        error("StyleFramework.registerNpcAbilityKit(" .. kitId .. "): expected { chance, abilities = { ... } }", 2)
    end
    local isNew = kits[kitId] == nil
    local list = {}
    for i, aid in ipairs(def.abilities) do list[i] = aid end
    kits[kitId] = {
        id = kitId,
        chance = def.chance or 0,
        minAbilities = math.max(1, math.floor(tonumber(def.minAbilities) or 1)),
        maxAbilities = math.max(1, math.floor(tonumber(def.maxAbilities) or #list)),
        abilities = list,
        requires = def.requires,
        applyList = def.applyList,
    }
    if isNew then
        kitOrder[#kitOrder + 1] = kitId
    end
    return kits[kitId]
end

function SF.getNpcAbilityKit(kitId)
    return kits[kitId]
end

-- Deterministic per-NPC loadout ----------------------------------------------------------------------------------

local function passesRequires(fn, npc, kind, npcId)
    if type(fn) ~= "function" then return true end
    local ok, yes = safeCall(fn, "requires", npc, kind, npcId)
    return ok and yes == true
end

function SF.getNpcAbilities(npc)
    if not npc then return {} end
    local npcId, kind = SF.npcId(npc)
    if not npcId then return {} end

    local mult = NA.chanceMultiplier()
    local known, list = {}, {}
    local function add(aid)
        if not known[aid] and configs[aid] and SF.getAbility(aid) then
            known[aid] = true
            list[#list + 1] = aid
        end
    end

    -- 1) Standalone per-ability rolls (guaranteed if NPC's faction is on cfg.applyList).
    for _, aid in ipairs(configOrder) do
        local cfg = configs[aid]
        local listed = cfg.applyList and SF.isNpcInApplyList and SF.isNpcInApplyList(cfg.applyList, npc)
        local chance = resolveNum(cfg.chance, 0, npc) * mult
        if (listed or chance > 0) and passesRequires(cfg.requires, npc, kind, npcId) then
            if listed or SF.stableRoll(npcId .. ":ability:" .. aid) < chance then
                add(aid)
            end
        end
    end

    -- 2) Archetype kit rolls (guaranteed if NPC's faction is on kit.applyList).
    for _, kitId in ipairs(kitOrder) do
        local kit = kits[kitId]
        local listed = kit.applyList and SF.isNpcInApplyList and SF.isNpcInApplyList(kit.applyList, npc)
        local chance = resolveNum(kit.chance, 0, npc) * mult
        if (listed or chance > 0) and passesRequires(kit.requires, npc, kind, npcId) then
            if listed or SF.stableRoll(npcId .. ":kit:" .. kitId) < chance then
                local pool = {}
                for _, aid in ipairs(kit.abilities) do
                    local cfg = configs[aid]
                    if cfg and SF.getAbility(aid) and (listed or passesRequires(cfg.requires, npc, kind, npcId)) then
                        pool[#pool + 1] = aid
                    end
                end
                if #pool > 0 then
                    local minA = math.min(kit.minAbilities, #pool)
                    local maxA = math.min(math.max(minA, kit.maxAbilities), #pool)
                    local span = maxA - minA + 1
                    local count = minA + (math.floor(SF.stableRoll(npcId .. ":kitn:" .. kitId) * 100) % span)
                    -- Sort pool deterministically by per-NPC stableRoll so selection is stable across reloads.
                    table.sort(pool, function(a, b)
                        return SF.stableRoll(npcId .. ":kitpick:" .. kitId .. ":" .. a)
                            < SF.stableRoll(npcId .. ":kitpick:" .. kitId .. ":" .. b)
                    end)
                    for i = 1, count do
                        add(pool[i])
                    end
                end
            end
        end
    end

    return list
end

-- Execution ------------------------------------------------------------------------------------------------------

local function isIncapacitated(npc)
    if not npc or (npc.isDead and npc:isDead()) then return true end
    if SF.hasStatus and (SF.hasStatus(npc, "frozen") or SF.hasStatus(npc, "calm") or SF.hasStatus(npc, "fleeing")) then
        return true
    end
    if SF.npcReacting and SF.npcReacting(npc) then
        return true
    end
    return false
end

local function isReady(npcId, abilityId, now)
    local cd = cooldowns[npcId]
    if not cd then return true end
    if cd.global and now < cd.global then return false end
    if cd[abilityId] and now < cd[abilityId] then return false end
    return true
end

local function stampCooldown(npc, npcId, abilityId, cfg, ability, now)
    local baseSec = cfg and cfg.cooldown ~= nil and resolveNum(cfg.cooldown, 5, npc)
        or (ability and resolveNum(ability.cooldown, 5, npc)) or 5
    local cdSec = math.max(1.0, baseSec * NA.cooldownMultiplier())
    local cd = cooldowns[npcId] or {}
    cd.global = now + NA.GLOBAL_COOLDOWN_MS
    cd[abilityId] = now + math.floor(cdSec * 1000)
    cooldowns[npcId] = cd
end

--- Directly execute a registered Style Framework ability from an NPC caster (server / SP).
function SF.npcUseAbility(npc, abilityId, target, data, heavy)
    if isClient and isClient() then return false, "client_only" end
    if not npc or (npc.isDead and npc:isDead()) then return false, "dead" end
    local ability = SF.getAbility(abilityId)
    if not ability then return false, "unknown_ability" end

    local cfg = configs[abilityId]
    local payload = type(data) == "table" and data or {}
    local point
    if target then
        point = { x = target:getX(), y = target:getY(), z = math.floor(target:getZ()) }
        if payload.ax == nil then payload.ax = target:getX() end
        if payload.ay == nil then payload.ay = target:getY() end
        if payload.x == nil then payload.x = point.x end
        if payload.y == nil then payload.y = point.y end
        if payload.z == nil then payload.z = point.z end
    else
        point = { x = npc:getX(), y = npc:getY(), z = math.floor(npc:getZ()) }
        if payload.x == nil then payload.x = point.x end
        if payload.y == nil then payload.y = point.y end
        if payload.z == nil then payload.z = point.z end
    end

    if target and npc.faceThisObject then
        pcall(npc.faceThisObject, npc, target)
    end
    if cfg and cfg.reaction and SF.playNpcReaction then
        SF.playNpcReaction(npc, cfg.reaction)
    end

    SF._npcHeavy[npc] = heavy == true or nil
    local ok, reason = SF._Effects.runNpcEffect(npc, ability.effect, target, point, payload)
    SF._npcHeavy[npc] = nil

    if ok then
        local npcId = SF.npcId(npc)
        if npcId then
            stampCooldown(npc, npcId, abilityId, cfg, ability, nowMs())
        end
        log("npc_ability_cast", { npc = tostring(npcId or "?"), ability = abilityId, heavy = heavy == true })
    end
    return ok, reason
end

-- Role-based AI evaluation ---------------------------------------------------------------------------------------

local function evaluateAbility(npc, abilityId, ctx)
    local cfg = configs[abilityId]
    local ability = SF.getAbility(abilityId)
    if not cfg or not ability then return false end

    local maxRange = resolveNum(cfg.range, tonumber(ability.range) or 8, npc)
    if type(cfg.shouldUse) == "function" then
        local ok, use, target, point, data = safeCall(cfg.shouldUse, "shouldUse:" .. abilityId, npc, ctx)
        if ok and use then
            return true, target, point, data
        end
        return false
    end

    local role = cfg.role
    if role == "heal" then
        if ctx.healthShare < NA.HEAL_THRESHOLD then
            return true, npc, nil, {}
        end
        return false
    elseif role == "defense" then
        if ctx.fighting and ctx.target and ctx.dist <= maxRange then
            return true, npc, nil, {}
        end
        return false
    else
        -- "offense" | "control" | "utility"
        if not ctx.target then return false end
        if ctx.dist < cfg.minRange or ctx.dist > maxRange then return false end
        return true, ctx.target, nil, {}
    end
end

function NA.tick(overrideNow)
    if isClient and isClient() then return end
    if not NA.enabled() then return end
    if #configOrder == 0 then return end

    local now = overrideNow or nowMs()
    if now - lastTickMs < NA.TICK_MS then return end
    lastTickMs = now

    local allowPlayers = NA.hurtPlayers()

    SF.forEachNpc(function(npc)
        if isIncapacitated(npc) then return end
        local npcId = SF.npcId(npc)
        if not npcId then return end
        local cd = cooldowns[npcId]
        if cd and cd.global and now < cd.global then return end

        local fighting = SF.npcInCombat(npc)
        local healthShare = SF.npcHealthShare(npc)
        if not fighting and healthShare >= NA.HEAL_THRESHOLD then return end

        local known = SF.getNpcAbilities(npc)
        if #known == 0 then return end

        local target = SF.npcTarget(npc, 14, allowPlayers)
        local dist = 999
        if target then
            local dx, dy = target:getX() - npc:getX(), target:getY() - npc:getY()
            dist = math.sqrt(dx * dx + dy * dy)
        end

        local ctx = {
            npc = npc,
            npcId = npcId,
            fighting = fighting,
            healthShare = healthShare,
            target = target,
            dist = dist,
            allowPlayers = allowPlayers,
        }

        for _, aid in ipairs(known) do
            if isReady(npcId, aid, now) then
                local use, chosenTarget, _, data = evaluateAbility(npc, aid, ctx)
                if use then
                    local cfg = configs[aid]
                    local heavyChance = resolveNum(cfg and cfg.heavyChance, 0, npc)
                    local heavy = heavyChance > 0 and randFloat(0, 100) < heavyChance
                    if SF.npcUseAbility(npc, aid, chosenTarget, data, heavy) then
                        return
                    end
                end
            end
        end
    end)
end

function NA.reset()
    cooldowns = {}
    lastTickMs = 0
    SF._npcHeavy = {}
end

if Events and Events.OnTick then
    Events.OnTick.Add(function() NA.tick() end)
end

return SF
