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
-- Reactions: a short animation an NPC plays (a parry), its mod's way: a zombie-bodied NPC by BumpType (in the
-- zombie "bumped" state; Project A-Life's as one of its own animation presets), a survivor-bodied one by hit
-- reaction (the game's hitreaction state). While it plays, the NPC mod's hurt reactions and next swing wait.
--   SF.registerNpcReaction("mymod.parry", { bumpType = "MyParry", hitReaction = "MyParry", ms = 850 })
--   SF.playNpcReaction(npc, id)      plays it; true when it's playing (or relayed to the clients that draw it)
--   SF.npcReacting(npc, id)          whether a reaction (that one, or any) is playing
--   SF.onNpcReactionEnd(fn)          fn(npc, id, outcome) when a hit reaction ends: outcome.how "played" (its node
--                                    ended it), "replaced" (another took over) or "stuck" (the backstop ended it)
-- Multiplayer: the server plays a reaction where it decides the hit, and relays a survivor's to the clients, which
-- draw it ("npcReaction"). Prepared for multiplayer but untested.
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
-- Healing and finding (for abilities that touch NPCs, SF_Abilities.lua):
--   SF.characterAt(x, y, z, radius, wants)  the living character (NPC, player or zombie) nearest a point, within
--                                    radius tiles on its floor; wants(character), when given, must say yes
--   SF.healNpc(npc, share)           its kind's heal: ok, result. ok is false with "not_needed" or "no_heal" (its
--                                    kind heals like a player: use its body damage)
--   SF.showNpcHeal(npc, result)      its kind's healShown, on a client
--   SF.damageNpc(npc, attacker, share)  hurts an NPC by share of its full health, its kind's way, else through its
--                                    body damage (as a player's): ok, result (flat, for showNpcDamage). A real
--                                    player's share is scaled by SF.npcDamageScale (NPC Damage from Players)
--   SF.showNpcDamage(npc, result)    its kind's damageShown, on a client
--   SF.characterUnderCursor(character, wants)  for a local mouse player: the living character whose body is under
--                                    the mouse cursor (its feet, or any part of it up to head height), nearest
--                                    first; wants(character), when given, must say yes
local SF = require "StyleFramework/SF_Combat"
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
function SF.armNpcHolding(npc, npcId)
    if not Npcs.hasWeapons() or npc:isDead() then
        return
    end
    local data = npc:getModData()
    local held = npc:getPrimaryHandItem()
    local chosen = data.SFNpcWeapon
    if chosen == nil then
        if not isMelee(held) then
            return
        end
        local factionKey = SF.npcFaction and SF.npcFaction(npc) or nil
        local def = Npcs.weaponFor(npcId, held:getFullType(), factionKey)
        data.SFNpcWeapon = def and def.id or false
        chosen = data.SFNpcWeapon
        if def and SF.trace then
            print("[StyleFramework] npc_armed npc=" .. tostring(npcId) .. " weapon=" .. def.id)
        end
    end
    local def = chosen and weapons[chosen]
    if not def or (held and held:getFullType() == def.type) or not isMelee(held) then
        return
    end
    local item = npc:getInventory():getFirstTypeRecurse(def.type)
    if not item then
        item = npc:getInventory():AddItem(def.type)
        if not item then
            return
        end
        Npcs.issue(item, npcId)
    end
    hold(npc, item)
end

-- Reactions ------------------------------------------------------------------------------------------------------

local reactions = {}
local reacting = setmetatable({}, { __mode = "k" }) -- npc -> { id, untilMs }
local endListeners = {}
local BACKSTOP_EXTRA_MS = 600 -- a hit reaction still on this long past its clip is ended
local TICK_CAP_MS = 100       -- a reaction's time counts game ticks, each at most this (a pause isn't the clip)
local running, runningCount = {}, 0 -- hit reactions being watched: npc -> { id, ms, last, entered }

function SF.registerNpcReaction(id, def)
    if type(id) ~= "string" or type(def) ~= "table" or type(def.ms) ~= "number" then
        error("StyleFramework.registerNpcReaction: expected (id, { bumpType, hitReaction, ms })", 2)
    end
    def.id = id
    reactions[id] = def
end

function Npcs.reaction(id)
    return reactions[id]
end

function SF.npcReacting(npc, id)
    local r = npc and reacting[npc]
    if not r or getTimestampMs() > r.untilMs then
        return false
    end
    return id == nil or r.id == id
end

function SF.onNpcReactionEnd(fn)
    endListeners[#endListeners + 1] = fn
end

local function ended(npc, how, run)
    running[npc] = nil
    runningCount = runningCount - 1
    local outcome = { how = how, ms = run.ms, entered = run.entered }
    if SF.trace then
        print(string.format("[StyleFramework] npc_reaction_end id=%s npc=%s how=%s ms=%d entered=%s", run.id,
            tostring(SF.npcId(npc)), how, run.ms, tostring(run.entered)))
    end
    for _, fn in ipairs(endListeners) do
        pcall(fn, npc, run.id, outcome)
    end
end

local function playerBodied(npc)
    return instanceof(npc, "IsoSurvivor") or instanceof(npc, "IsoPlayer")
end

-- The default, for an NPC whose kind doesn't play it its own way.
local function playDefault(npc, def)
    if playerBodied(npc) then
        if not def.hitReaction or isServer() then
            return false
        end
        -- A player's hit reaction is cleared by the game's PlayerHitReactionState, which survivors don't get: the
        -- reaction's node clears it at the clip's end, and the tick below does if that hasn't happened in time.
        npc:setHitReaction(def.hitReaction)
        if not running[npc] then
            runningCount = runningCount + 1
        end
        running[npc] = { id = def.id, ms = 0, last = getTimestampMs(), entered = false }
        return true
    end
    if not def.bumpType then
        return false
    end
    npc:setBumpType(def.bumpType)
    pcall(npc.setBumpDone, npc, false)
    npc:setVariable("BumpAnimFinished", false)
    return true
end

local function play(npc, def)
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if kind then
        local ok, done = call(kind, "react", npc, def)
        if ok and done then
            return true
        end
    end
    return playDefault(npc, def)
end

function SF.playNpcReaction(npc, id)
    local def = reactions[id]
    if not def or not npc or npc:isDead() or npc:isOnFloor() then
        return false
    end
    reacting[npc] = { id = id, untilMs = getTimestampMs() + def.ms }
    local played = play(npc, def)
    if isServer() and playerBodied(npc) and def.hitReaction then
        sendServerCommand("StyleFramework", "npcReaction", { id = npc:getOnlineID(), reaction = id })
        played = true
    end
    if SF.trace then
        print("[StyleFramework] npc_reaction id=" .. id .. " npc=" .. tostring(SF.npcId(npc)) .. " played=" ..
            tostring(played))
    end
    return played
end

local function onTick()
    if runningCount == 0 then
        return
    end
    local now = getTimestampMs()
    for npc, run in pairs(running) do
        run.ms, run.last = run.ms + math.min(now - run.last, TICK_CAP_MS), now
        run.entered = run.entered or npc:getActionStateName() == "hitreaction"
        local def = reactions[run.id]
        local reaction = npc:getHitReaction()
        if not def or reaction ~= def.hitReaction then
            ended(npc, (reaction == nil or reaction == "") and "played" or "replaced", run)
        elseif npc:isDead() or run.ms >= def.ms + BACKSTOP_EXTRA_MS then
            npc:setHitReaction("")
            ended(npc, "stuck", run)
        end
    end
end

-- A client plays a survivor's reaction the server relayed.
local function onServerCommand(module, command, args)
    if module ~= "StyleFramework" or command ~= "npcReaction" or type(args) ~= "table"
            or type(args.id) ~= "number" or not reactions[args.reaction] then
        return
    end
    SF.forEachNpc(function(npc)
        local def = reactions[args.reaction]
        reacting[npc] = { id = def.id, untilMs = getTimestampMs() + def.ms }
        playDefault(npc, def)
    end, function(body)
        return body:getOnlineID() == args.id
    end)
end

if Events and Events.OnTick then
    Events.OnTick.Add(onTick)
end
if Events and Events.OnServerCommand then
    Events.OnServerCommand.Add(onServerCommand)
end
Npcs.onTick = onTick
Npcs.onServerCommand = onServerCommand

-- Finding and healing ---------------------------------------------------------------------------------------------

-- The squares' moving objects catch every kind of body: zombies, survivors, players, and an NPC mod's player bodies.
function SF.characterAt(x, y, z, radius, wants)
    local cell = getCell()
    if not cell or type(x) ~= "number" or type(y) ~= "number" then
        return nil
    end
    radius = tonumber(radius) or 0.75
    z = math.floor(tonumber(z) or 0)
    local best, bestD = nil, radius * radius
    local reach = math.ceil(radius)
    for sx = math.floor(x) - reach, math.floor(x) + reach do
        for sy = math.floor(y) - reach, math.floor(y) + reach do
            local square = cell:getGridSquare(sx, sy, z)
            local objects = square and square:getMovingObjects()
            for i = 0, (objects and objects:size() or 0) - 1 do
                local o = objects:get(i)
                if o and instanceof(o, "IsoGameCharacter") and not o:isDead() then
                    local dx, dy = o:getX() - x, o:getY() - y
                    local d = dx * dx + dy * dy
                    if d <= bestD and (not wants or wants(o)) then
                        best, bestD = o, d
                    end
                end
            end
        end
    end
    return best
end

function SF.healNpc(npc, share)
    if not npc or npc:isDead() then
        return false, "not_needed"
    end
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if not kind or type(kind.heal) ~= "function" then
        return false, "no_heal"
    end
    share = math.max(0, math.min(tonumber(share) or 0, 1))
    local ok, result = call(kind, "heal", npc, share)
    if not ok then
        return false, "failed"
    end
    if result == nil then
        return false, "no_heal"
    end
    if type(result) ~= "table" then
        return false, tostring(result)
    end
    print("[StyleFramework] npc_healed mod=" .. kindId .. " share=" .. string.format("%.2f", share))
    return true, result
end

function SF.showNpcHeal(npc, result)
    local kindId = npc and SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if kind then
        call(kind, "healShown", npc, result or {})
    end
end

-- The default: an NPC with the game's body damage (survivors, player bodies) is hurt like a player.
local function bodyDamage(npc, attacker, share)
    local damage = npc.getBodyDamage and npc:getBodyDamage()
    if not damage then
        return nil
    end
    damage:ReduceGeneralHealth(share * 100)
    if attacker then
        pcall(npc.setAttackedBy, npc, attacker)
    end
    if damage:getOverallBodyHealth() <= 0 and not npc:isDead() then
        npc:Kill(attacker)
    end
    return {}
end

function SF.damageNpc(npc, attacker, share)
    if not npc or npc:isDead() then
        return false, "dead"
    end
    share = math.max(0, math.min((tonumber(share) or 0) * SF.npcDamageScale(attacker), 1))
    local kindId = SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if not kind then
        return false, "not_npc"
    end
    local ok, result = call(kind, "damage", npc, attacker, share)
    if ok and type(result) == "table" then
        print("[StyleFramework] npc_damaged mod=" .. kindId .. " share=" .. string.format("%.2f", share))
        return true, result
    end
    local okBody, body = pcall(bodyDamage, npc, attacker, share)
    if okBody and body then
        print("[StyleFramework] npc_damaged mod=" .. kindId .. " share=" .. string.format("%.2f", share) .. " via=body")
        return true, body
    end
    return false, okBody and "no_damage" or "failed"
end

function SF.showNpcDamage(npc, result)
    local kindId = npc and SF.npcKind(npc)
    local kind = kindId and Combat.kinds[kindId]
    if kind then
        call(kind, "damageShown", npc, result or {})
    end
end

-- A character's body stands up from its feet: the mouse over its chest is over a floor point up-screen of its feet.
-- So the cursor is read at several heights above the floor (ToWorld takes a height), and a character whose feet are
-- near the point at any of them is under the cursor. Heights in floors (a character is about 0.6 of one tall).
SF.CURSOR_HEIGHTS = { 0, 0.15, 0.3, 0.45, 0.6 }
SF.CURSOR_REACH = 0.55 -- tiles from that point to a character's feet

function SF.characterUnderCursor(character, wants)
    if not character or not ISCoordConversion or not getMouseXScaled then
        return nil
    end
    local z = character:getZ()
    local mx, my = getMouseXScaled(), getMouseYScaled()
    local best, bestD = nil, nil
    for _, height in ipairs(SF.CURSOR_HEIGHTS) do
        local ok, wx, wy = pcall(ISCoordConversion.ToWorld, mx, my, z + height)
        if ok and wx and wy then
            local found = SF.characterAt(wx, wy, z, SF.CURSOR_REACH, function(o)
                return o ~= character and (not wants or wants(o))
            end)
            if found then
                local d = (found:getX() - wx) ^ 2 + (found:getY() - wy) ^ 2
                if not bestD or d < bestD then
                    best, bestD = found, d
                end
            end
        end
    end
    return best
end

-- Hostility, target discovery, and normalized health for NPC ability brains (SF_NpcAbilities.lua).
function SF.npcHostile(npc, other)
    if not npc or not other or npc == other then
        return false
    end
    if other.isDead and other:isDead() then
        return false
    end
    local ok, ans = Npcs.callKind(npc, "hostile", npc, other)
    if ok and type(ans) == "boolean" then
        return ans
    end
    -- Default fallback: regular zombies (non-NPC) and anyone currently attacking this NPC are hostile.
    if instanceof(other, "IsoZombie") and not SF.isNpc(other) then
        return true
    end
    if npc.getAttackedBy and npc:getAttackedBy() == other then
        return true
    end
    if other.getAttackedBy and other:getAttackedBy() == npc then
        return true
    end
    return false
end

function SF.npcHealthShare(npc)
    if not npc then return 1 end
    local ok, share = Npcs.callKind(npc, "healthShare", npc)
    if ok and type(share) == "number" then
        return math.max(0, math.min(1, share))
    end
    if npc.getBodyDamage then
        local bd = npc:getBodyDamage()
        if bd and bd.getOverallBodyHealth then
            local oh = tonumber(bd:getOverallBodyHealth())
            if oh then return math.max(0, math.min(1, oh / 100)) end
        end
    end
    if npc.getHealth then
        local h = tonumber(npc:getHealth())
        if h then return math.max(0, math.min(1, h)) end
    end
    return 1
end

function SF.npcTarget(npc, maxRange, allowPlayers)
    if not npc or (npc.isDead and npc:isDead()) then return nil end
    local range = tonumber(maxRange) or 10
    local rangeSq = range * range
    local x, y, z = npc:getX(), npc:getY(), math.floor(npc:getZ())

    local function eligible(other)
        if not other or other == npc or (other.isDead and other:isDead()) then return false end
        if allowPlayers == false and SF.isRealPlayer(other) then return false end
        if math.floor(other:getZ()) ~= z then return false end
        local dx, dy = other:getX() - x, other:getY() - y
        if dx * dx + dy * dy > rangeSq then return false end
        if not SF.npcHostile(npc, other) then return false end
        if SF.clearLine and not SF.clearLine(x, y, other:getX(), other:getY(), z) then return false end
        return true
    end

    local ok, direct = Npcs.callKind(npc, "target", npc)
    if ok and eligible(direct) then
        return direct
    end

    local best, bestD = nil, rangeSq + 1
    local function consider(other)
        if not eligible(other) then return end
        local dx, dy = other:getX() - x, other:getY() - y
        local d = dx * dx + dy * dy
        if d < bestD then
            best, bestD = other, d
        end
    end

    SF.forEachBody(consider)
    if allowPlayers ~= false then
        if getOnlinePlayers then
            local players = getOnlinePlayers()
            for i = 0, (players and players:size() or 0) - 1 do
                consider(players:get(i))
            end
        end
        if getNumActivePlayers and getSpecificPlayer then
            for i = 0, getNumActivePlayers() - 1 do
                consider(getSpecificPlayer(i))
            end
        end
    end
    return best
end

return SF
