-- NPCs from other mods: what a mod built on Style Framework needs from them, the same for every NPC mod Style
-- Framework knows (SF_NpcMods.lua: Echoes of Humanity, Project A-Life, Bandits, Knoxbound Survivors). A weapon mod
-- that wants NPCs to carry its weapon, block with it and react to it registers once here, and every NPC mod's NPCs
-- do it their own mod's way.
--
--   local SF = require "StyleFramework/SF_Npcs"
--
-- Who they are (NPC kinds, SF_Combat.lua):
--   SF.npcId(character)              a stable id for an NPC (the same each time its mod rebuilds it), and its kind;
--                                    nil for anything else
--   SF.npcModsPresent()              whether any NPC mod Style Framework knows is loaded
--   SF.forEachNpc(fn, wants)         fn(npc, kind) for every living NPC in the loaded cell; wants(character), when
--                                    given, is a cheap test run first (a held item, say)
--   SF.forEachBody(fn, wants)        the same over every body an NPC can be (zombies, survivors, and the bodies an
--                                    NPC mod keeps out of the cell's lists), NPC or not
--   SF.npcInCombat(npc)              whether it's fighting, or closing in on a fight, by its mod's own signs
--   SF.stableRoll(key)               a roll in [0, 100) from a string, the same on every machine and every time
--
-- Weapons NPCs carry: an armed NPC's melee weapon becomes the registered type at its chance, rolled once per NPC
-- from its id (SF.stableRoll(id .. ":" .. weapon id)), as its mod builds or rebuilds it; issue readies each item
-- of that type the mod makes for an NPC (its hands, each swing, its corpse). The first weapon to win the roll
-- wins. Runs where the NPC mod arms its NPCs (single player, or the multiplayer server).
--   SF.addNpcWeapon("mymod_sword", {
--       type = "MyMod.Sword",
--       chance = function() return 2 end,           -- percent (or a number)
--       issue = function(item, npcId) end,          -- optional; npcId is nil when the mod doesn't say whose it is
--       keepOutOfLoot = { "MyMod.Sword" },          -- optional: types the NPC mods' own loot never hands out
--   })
--   SF.keepOutOfNpcLoot(fullType)    the same for any item type
--
-- Reactions (a short animation an NPC plays, its mod's way: SF.registerNpcReaction, SF.playNpcReaction,
-- SF.npcReacting, SF.onNpcReactionEnd): SF_NpcReactions.lua, which this file requires and sets up.
--
-- An NPC kind (SF.registerNpcKind) may add, for all this:
--   present()      whether its mod is loaded (cheap)
--   id(npc)        its stable id
--   bodies()       its bodies the cell's zombie and survivor lists miss (a Lua array or a Java list)
--   fighting(npc)  whether it's fighting
--   react(npc, reaction)  plays a reaction its mod's way; true when done (else the default above)
--   arm(npc, id)   arms it by looking it over (a mod that arms its NPCs in Java: SF.armNpcHolding)
--   heal(npc, share)  heals it its mod's way, where the world is kept: share of its full health (0-1), and its
--                  worst open wound. Returns a flat table for healShown (healed), a reason string ("not_needed"),
--                  or nil when its NPCs heal like players (the game's body damage: the caller's own way)
--   healShown(npc, result)  on every client, after heal: for a mod whose health doesn't sync a heal by itself
--   damage(npc, attacker, share)  hurts it its mod's way, where the world is kept: share of its full health (0-1),
--                  killing it at none left. Returns a flat table for damageShown, or nil when its NPCs are hurt
--                  like players (the game's body damage: the default)
--   damageShown(npc, result)  on every client, after damage
--
-- Healing and finding (SF.characterAt, SF.healNpc, SF.showNpcHeal, SF.damageNpc, SF.showNpcDamage,
-- SF.characterUnderCursor, SF.npcHostile, SF.npcHealthShare, SF.npcTarget): SF_NpcReactions.lua too.
local SF = require "StyleFramework/SF_Combat"
local Reactions = require "StyleFramework/SF_NpcReactions"
local Combat = SF._Combat

local Npcs = {}
SF._Npcs = Npcs

local function kindsInOrder()
    return Combat.kindOrder or {}
end

local reported = {}
local function report(what, id, err)
    local key = what .. "|" .. tostring(id)
    if reported[key] then
        return
    end
    reported[key] = true
    print("[StyleFramework] " .. what .. " id=" .. tostring(id) .. " error=" .. tostring(err))
end

local function call(kind, field, ...)
    local fn = kind[field]
    if type(fn) ~= "function" then
        return false, nil
    end
    local ok, result = pcall(fn, ...)
    if not ok then
        report("npc_" .. field .. "_failed", kind.kindId, result)
        return false, nil
    end
    return true, result
end

-- A hook of an NPC's kind, called safely: true and its result when it ran (false when the kind has none, or it
-- failed, reported once). For Style Framework's own files (SF_Powers.lua).
function Npcs.callKind(npc, field, ...)
    local kindId = npc and SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if not kind then
        return false, nil
    end
    return call(kind, field, ...)
end

-- For adapters (SF_NpcMods.lua and its SF_Npc<Mod>.lua files) ----------------------------------------------------

function Npcs.pack(...)
    return { n = select("#", ...), ... }
end

-- Replaces owner[key] with wrapper(original, ...); false when it isn't there.
-- Npcs.off[name]: an adapter switched off (Npcs.setAdapter, the dev kit's SFDevKit.npcAdapter): each of its wraps
-- calls the NPC mod's own function straight through, as if Style Framework weren't there. Npcs.installingHolder.value
-- names the adapter whose installer is running, so its wraps know whose switch to read.
Npcs.off = Npcs.off or {}
Npcs.installingHolder = Npcs.installingHolder or {}

function Npcs.wrap(owner, key, wrapper)
    if type(owner) ~= "table" or type(owner[key]) ~= "function" then
        return false
    end
    local original = owner[key]
    local adapter = Npcs.installingHolder.value
    owner[key] = function(...)
        if adapter and Npcs.off[adapter] then
            return original(...)
        end
        return wrapper(original, ...)
    end
    return true
end

-- Switches an adapter's patches off (on = false) or back on. Returns whether name is a known adapter.
function Npcs.setAdapter(name, on)
    for _, installer in ipairs(Npcs.installers) do
        if installer.name == name then
            Npcs.off[name] = not on or nil
            print("[StyleFramework] npc_adapter mod=" .. name .. " on=" .. tostring(on and true or false))
            return true
        end
    end
    return false
end

-- Runs fn(...) with holder.value set to value for its length, put back after (even on an error, which is raised on).
function Npcs.during(holder, value, fn, ...)
    local previous = holder.value
    holder.value = value
    local result = Npcs.pack(pcall(fn, ...))
    holder.value = previous
    if not result[1] then
        error(result[2], 0)
    end
    return unpack(result, 2, result.n)
end

-- Logs which of an install's patches took ("missing" names the ones whose target wasn't there).
function Npcs.logPatched(mod, names, done)
    local missing = {}
    for i, ok in ipairs(done) do
        if not ok then
            missing[#missing + 1] = names[i]
        end
    end
    print("[StyleFramework] npc_mod_patched mod=" .. mod .. " missing=" ..
        (#missing > 0 and table.concat(missing, ",") or "none"))
end

-- Installers: each adapter's fn(), run once its mod's Lua is all loaded (SF_NpcMods.lua runs them).
Npcs.installers = Npcs.installers or {}
-- fn runs with Npcs.installingHolder.value set to name, so the wraps it makes answer to name's switch
-- (Npcs.setAdapter).
function Npcs.addInstaller(name, fn)
    Npcs.installers[#Npcs.installers + 1] = { name = name, fn = function(...)
        return Npcs.during(Npcs.installingHolder, name, fn, ...)
    end }
end

-- Who they are ---------------------------------------------------------------------------------------------------

function SF.stableRoll(key)
    local hash = 0
    key = tostring(key)
    for i = 1, #key do
        hash = (hash * 31 + string.byte(key, i)) % 2147483647
    end
    return hash % 10000 / 100
end

function SF.npcId(character)
    local kindId = SF.npcKind(character)
    local kind = kindId and Combat.kinds[kindId]
    if not kind then
        return nil
    end
    local ok, id = call(kind, "id", character)
    if not ok or id == nil or id == "" then
        return nil
    end
    return tostring(id), kindId
end

function SF.npcModsPresent()
    for _, id in ipairs(kindsInOrder()) do
        local ok, yes = call(Combat.kinds[id], "present")
        if ok and yes then
            return true
        end
    end
    return false
end

local function walk(list, visit)
    if not list then
        return
    end
    if type(list) == "table" then
        for _, body in ipairs(list) do
            visit(body)
        end
        return
    end
    for i = 0, list:size() - 1 do
        visit(list:get(i))
    end
end

function SF.forEachBody(fn, wants)
    local cell = getCell()
    if not cell then
        return
    end
    local seen = {}
    local function visit(body)
        if body and not seen[body] then
            seen[body] = true
            if (not wants or wants(body)) and not body:isDead() then
                fn(body)
            end
        end
    end
    walk(cell:getZombieList(), visit)
    walk(cell:getSurvivorList(), visit)
    for _, id in ipairs(kindsInOrder()) do
        local kind = Combat.kinds[id]
        local present = call(kind, "present")
        if present then
            local ok, list = call(kind, "bodies")
            if ok then
                walk(list, visit)
            end
        end
    end
end

function SF.forEachNpc(fn, wants)
    if not SF.npcModsPresent() then
        return
    end
    SF.forEachBody(function(body)
        local kind = SF.npcKind(body)
        if kind then
            fn(body, kind)
        end
    end, wants)
end

function SF.npcInCombat(npc)
    if not npc then
        return false
    end
    if (npc.isAttacking and npc:isAttacking()) or npc:isPerformingAttackAnimation() then
        return true
    end
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if not kind then
        return false
    end
    local ok, yes = call(kind, "fighting", npc)
    return ok and yes == true
end

-- Weapons NPCs carry ---------------------------------------------------------------------------------------------

local weapons, weaponOrder, byType = {}, {}, {}
local lootKept, lootListeners = {}, {}

function SF.keepOutOfNpcLoot(fullType)
    if type(fullType) ~= "string" or lootKept[fullType] then
        return
    end
    lootKept[fullType] = true
    for _, fn in ipairs(lootListeners) do
        pcall(fn, fullType)
    end
end

-- For adapters: fn(fullType) for each type kept out of loot, those kept already and those to come.
function Npcs.onLootKept(fn)
    lootListeners[#lootListeners + 1] = fn
    for fullType in pairs(lootKept) do
        pcall(fn, fullType)
    end
end

function SF.addNpcWeapon(id, def)
    if type(id) ~= "string" or id == "" or type(def) ~= "table" or type(def.type) ~= "string" then
        error("StyleFramework.addNpcWeapon: expected (id, { type = full type, chance, issue })", 2)
    end
    if not weapons[id] then
        weaponOrder[#weaponOrder + 1] = id
    end
    def.id = id
    weapons[id] = def
    byType[def.type] = def
    for _, fullType in ipairs(def.keepOutOfLoot or {}) do
        SF.keepOutOfNpcLoot(fullType)
    end
end

function Npcs.hasWeapons()
    return #weaponOrder > 0
end

local function chanceOf(def)
    local c = def.chance
    if type(c) == "function" then
        local ok, value = pcall(c)
        c = ok and value or 0
    end
    return tonumber(c) or 0
end

-- The registered weapon an NPC (npcId) with melee (a full type) carries instead, or nil: one already of a
-- registered type keeps it, else a faction apply-list match wins immediately, else the first to win its roll.
function Npcs.weaponFor(npcId, melee, factionKey)
    if melee and byType[melee] then
        return byType[melee]
    end
    if npcId == nil then
        return nil
    end
    if factionKey and SF.isFactionInApplyList then
        for _, id in ipairs(weaponOrder) do
            local def = weapons[id]
            if def.applyList and SF.isFactionInApplyList(def.applyList, factionKey) then
                return def
            end
        end
    end
    for _, id in ipairs(weaponOrder) do
        local def = weapons[id]
        if SF.stableRoll(tostring(npcId) .. ":" .. id) < chanceOf(def) then
            return def
        end
    end
    return nil
end

function Npcs.weaponById(id)
    return weapons[id]
end

function Npcs.weaponOfType(fullType)
    return fullType and byType[fullType] or nil
end

-- Readies an item an NPC mod made, if it's a registered weapon's type.
function Npcs.issue(item, npcId)
    local def = item and byType[item:getFullType()]
    if def and type(def.issue) == "function" then
        local ok, err = pcall(def.issue, item, npcId)
        if not ok then
            report("npc_weapon_issue_failed", def.id, err)
        end
    end
    return item
end

local function isMelee(item)
    return item ~= nil and instanceof(item, "HandWeapon") and not item:isRanged()
end

local function hold(npc, item)
    npc:setPrimaryHandItem(item)
    npc:setSecondaryHandItem(item:isTwoHandWeapon() and item or nil)
end

-- For a mod that arms its NPCs where Lua can't see (Echoes of Humanity, in Java): looks an NPC over. One holding a
-- melee weapon rolls once (kept in its modData, SFNpcWeapon) and on a win gets the weapon in its inventory (one it
-- already carries, else a new one, issued) and in its hands; one with a weapon is handed it back whenever it holds
-- another melee weapon (its mod's own choice may swap it).
-- An NPC's one roll, kept in its modData (data.SFNpcWeapon): the weapon id it won, or false; nil (no roll) when it
-- holds no melee weapon.
local function rollNpcWeapon(npc, npcId, data, held)
    if not isMelee(held) then
        return nil
    end
    local factionKey = SF.npcFaction and SF.npcFaction(npc) or nil
    local def = Npcs.weaponFor(npcId, held:getFullType(), factionKey)
    data.SFNpcWeapon = def and def.id or false
    if def and SF.trace then
        print("[StyleFramework] npc_armed npc=" .. tostring(npcId) .. " weapon=" .. def.id)
    end
    return data.SFNpcWeapon
end

-- The weapon's item for an NPC: one it already carries, else a new one, issued; nil when none can be added.
local function npcWeaponItem(npc, npcId, def)
    local item = npc:getInventory():getFirstTypeRecurse(def.type)
    if not item then
        item = npc:getInventory():AddItem(def.type)
        if not item then
            return nil
        end
        Npcs.issue(item, npcId)
    end
    return item
end

function SF.armNpcHolding(npc, npcId)
    if not Npcs.hasWeapons() or npc:isDead() then
        return
    end
    local data = npc:getModData()
    local held = npc:getPrimaryHandItem()
    local chosen = data.SFNpcWeapon
    if chosen == nil then
        chosen = rollNpcWeapon(npc, npcId, data, held)
        if chosen == nil then
            return
        end
    end
    local def = chosen and weapons[chosen]
    if not def or (held and held:getFullType() == def.type) or not isMelee(held) then
        return
    end
    local item = npcWeaponItem(npc, npcId, def)
    if item then
        hold(npc, item)
    end
end

-- Reactions, finding and healing (SF_NpcReactions.lua), with this file's Npcs and its safe kind-hook caller.
Reactions.setup(SF, { Npcs = Npcs, Combat = Combat, call = call })

return SF
