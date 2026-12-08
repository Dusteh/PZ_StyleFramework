-- Bandits' NPCs (and mods built on it; SF_NpcMods.lua loads this): zombie bodies with a brain in modData.
--
--   Hits on players   its NPCs hit players on the client that runs them, through PlayerDamageModel.BulletHit,
--                     MeleeHit and BareHandHit, wrapped (source "bandits"); a stopped hit mutes the pain cry and blood
--                     splash after it. A hit on a bandit from a client syncs its health the way Bandits does.
--   NPC on NPC        a bandit's swing lands in ZombieActions.Smack.onWorking (ZASmack), once per swing: at its hit
--                     frame it looks the victim up in BanditZombie.Cache by the task's eid and hits it through a local
--                     function nothing else reaches. A swing at an enemy in reach asks the guards (source
--                     "bandits_duel"); a stopped one runs with the victim hidden from the cache for that one call, so
--                     Bandits finishes the swing without landing it.
--   Ids, fighting     its name and id (brain.fullname or brain.id, and brain.bid), kept through a rebuild; fighting
--                     while a melee swing is queued or running (a "Smack" task), or with a zombie, a player it's
--                     hostile to (brain.hostileP) or an enemy bandit (brain.hostile differs) within ENGAGE tiles on
--                     its floor, from Bandits' client caches (BanditZombie).
--   Weapons           a bandit's melee weapon is a type name on its brain (brain.weapons.melee), from its profile;
--                     Bandits makes the item from it (BanditCompatibility.InstanceItem) for the hands
--                     (Bandit.SetHands), each swing (ZASmack) and the corpse (Bandit.UpdateItemsToSpawnAtDeath).
--                     Bandit.ApplyVisuals, which runs on each new brain before Bandits stores it, rolls the registered
--                     weapons where the game has authority (brain.sfNpcWeapon keeps the answer); InstanceItem issues
--                     each one Bandits makes, for that bandit while it makes one for its hands or corpse.
--   Healing           a bandit's health is the zombie body's; its full health is the brain's (brain.health, set at
--                     its spawn). Bandits' own health sync (Sync Health, then UpdateHealth on each client) only ever
--                     lowers it, so a heal is set on every client that has the bandit (healShown), as well as where
--                     the world is kept. Its wounds are only its own bandage animation's look, so a heal is health.
--                     Damage (SF.damageNpc) is the same the other way: a share of the brain's full health off the
--                     body's, set on every client too (damageShown), killed (Kill) at none left.
--   Disarming         (SF.disarm) the weapon is taken from the hands, and the brain forgets it so Bandits doesn't
--                     make another: a melee weapon becomes bare hands, a gun's slot is emptied of ammo (so Bandits'
--                     best weapon falls through to melee), on every client too (disarmShown).
--   Calm, fleeing     (SF.applyStatus) the brain stops being hostile (to bandits and players) until it ends, the
--                     old hostility put back after; fleeing also clears its tasks and gives it a run away from the
--                     source (BanditUtils.GetMoveTask). Synced as Bandits syncs a brain's part (BanditUpdatePart).
--   Reactions         the default (BumpType). A bandit's own next swing waits in Smack.onStart, which Bandits calls
--                     again each update until it returns true, until the reaction is over.
local SF = require "StyleFramework/SF_Npcs"
local Npcs = SF._Npcs
local wrap = Npcs.wrap

local MUTE_MS = 250
local ENGAGE = 6
local ENGAGE_SQ = ENGAGE * ENGAGE

local function bandits()
    return type(BanditUtils) == "table"
end

local function brainOf(zombie)
    if type(BanditBrain) == "table" and type(BanditBrain.Get) == "function" then
        local brain = BanditBrain.Get(zombie)
        if type(brain) == "table" then
            return brain
        end
    end
    local brain = zombie:getModData().brain
    return type(brain) == "table" and brain or nil
end

-- The same for one bandit on every machine and through a rebuild (which keeps its name).
local function brainKey(brain)
    return tostring(brain.fullname or brain.id) .. "|" .. tostring(brain.bid)
end

-- z is the bandit's floor, already rounded down. The cheap one-axis test rejects most of a big list first.
local function within(x, y, z, ox, oy, oz)
    local dx = x - ox
    if dx > ENGAGE or dx < -ENGAGE then
        return false
    end
    local dy = y - oy
    return dx * dx + dy * dy <= ENGAGE_SQ and z == math.floor(oz)
end

-- A melee swing queued or running (a "Smack" task).
local function smacking(brain)
    if brain.tasks then
        for _, task in ipairs(brain.tasks) do
            if task.action == "Smack" then
                return true
            end
        end
    end
    return false
end

local function enemyBanditNear(brain, x, y, z)
    for _, other in pairs(BanditZombie.GetAllB()) do
        local otherBrain = other.brain
        if otherBrain and otherBrain ~= brain and otherBrain.hostile ~= brain.hostile
                and within(x, y, z, other.x, other.y, other.z) then
            return true
        end
    end
    return false
end

local function hostilePlayerNear(brain, x, y, z)
    if not brain.hostileP then return false end
    local players = BanditPlayer and BanditPlayer.GetPlayers()
    for i = 0, (players and players:size() or 0) - 1 do
        local player = players:get(i)
        if player and not player:isDead() and within(x, y, z, player:getX(), player:getY(), player:getZ()) then
            return true
        end
    end
    return false
end

local function zombieNear(x, y, z)
    for _, other in pairs(BanditZombie.GetAllZ()) do
        if within(x, y, z, other.x, other.y, other.z) then
            return true
        end
    end
    return false
end

-- Cheapest first: the bandit's own tasks, then the few bandits and players, then the zombies (thousands, maybe).
local function fighting(zombie)
    if not zombie:getVariableBoolean("Bandit") or type(BanditZombie) ~= "table" then
        return false
    end
    local brain = brainOf(zombie)
    if not brain then
        return false
    end
    if smacking(brain) then
        return true
    end
    local x, y, z = zombie:getX(), zombie:getY(), math.floor(zombie:getZ())
    return enemyBanditNear(brain, x, y, z) or hostilePlayerNear(brain, x, y, z) or zombieNear(x, y, z)
end

-- The brain forgets a weapon taken from a bandit (SF.disarm): melee becomes bare hands, a gun's slot runs dry.
function Npcs.banditForget(npc, fullType)
    local brain = npc:getModData().brain
    local weapons = type(brain) == "table" and brain.weapons or nil
    if type(weapons) ~= "table" then
        return
    end
    if weapons.melee == fullType then
        weapons.melee = "Base.BareHands"
    end
    for _, slot in ipairs({ "primary", "secondary" }) do
        local gun = weapons[slot]
        if type(gun) == "table" and gun.name == fullType then
            gun.bulletsLeft, gun.magCount, gun.ammoCount = 0, 0, 0
        end
    end
end

-- A part of a bandit's brain changed here, passed on as Bandits passes such a change on.
local function syncBrain(npc, part)
    if type(BanditUtils.GetCharacterID) ~= "function" then return end
    part.id = BanditUtils.GetCharacterID(npc)
    if isServer() and type(GetBanditClusterData) == "function" and type(TransmitBanditCluster) == "function" then
        local gmd = GetBanditClusterData(part.id)
        local brain = gmd and gmd[part.id]
        if brain then
            for k, v in pairs(part) do brain[k] = v end
            TransmitBanditCluster(part.id)
        end
    elseif type(Bandit) == "table" and type(Bandit.ForceSyncPart) == "function" and getSpecificPlayer(0) then
        Bandit.ForceSyncPart(npc, part)
    end
end

local calmed = {} -- npc -> { hostile, hostileP } as they were

function Npcs.banditMind(npc, name, on, source)
    local brain = npc:getModData().brain
    if type(brain) ~= "table" then return false end
    if on then
        if not calmed[npc] then calmed[npc] = { hostile = brain.hostile, hostileP = brain.hostileP } end
        brain.hostile, brain.hostileP = false, false
        syncBrain(npc, { hostile = false, hostileP = false })
        if name == "fleeing" and source and type(Bandit) == "table" and type(Bandit.ClearTasks) == "function"
                and type(BanditUtils.GetMoveTask) == "function" then
            local dx, dy = npc:getX() - source:getX(), npc:getY() - source:getY()
            local l = math.max(0.01, math.sqrt(dx * dx + dy * dy))
            Bandit.ClearTasks(npc)
            Bandit.AddTask(npc, BanditUtils.GetMoveTask(0, npc:getX() + dx / l * 12, npc:getY() + dy / l * 12,
                npc:getZ(), "Run", 12, false))
        end
    else
        local was = calmed[npc]
        calmed[npc] = nil
        if was then
            brain.hostile, brain.hostileP = was.hostile, was.hostileP
            syncBrain(npc, { hostile = was.hostile, hostileP = was.hostileP })
        end
    end
    return true
end

SF.registerNpcKind("bandits", {
    is = function(character)
        return bandits() and instanceof(character, "IsoZombie") and character:getModData().brain ~= nil
    end,
    present = bandits,
    id = function(npc)
        local brain = brainOf(npc)
        return brain and brainKey(brain) or nil
    end,
    hostile = function(npc, other)
        if instanceof(other, "IsoZombie") and not SF.isNpc(other) then
            return true
        end
        local brain = brainOf(npc)
        if not brain then return false end
        if SF.isRealPlayer(other) then
            return brain.hostileP == true
        end
        local otherBrain = brainOf(other)
        if otherBrain then
            return otherBrain.hostile ~= brain.hostile
        end
        return npc.getAttackedBy and npc:getAttackedBy() == other or false
    end,
    healthShare = function(npc)
        local brain = brainOf(npc)
        local maxH = brain and tonumber(brain.health) or 1
        local cur = npc.getHealth and tonumber(npc:getHealth()) or maxH
        return maxH > 0 and math.max(0, math.min(1, cur / maxH)) or 1
    end,
    faction = function(npc)
        local brain = brainOf(npc)
        if not brain or not brain.cid then return nil end
        local name = tostring(brain.cid)
        if type(BanditCustom) == "table" and type(BanditCustom.ClanGet) == "function" then
            local ok, clan = pcall(BanditCustom.ClanGet, brain.cid)
            if ok and type(clan) == "table" and type(clan.general) == "table"
                and type(clan.general.name) == "string" and clan.general.name ~= "" then
                name = clan.general.name
            end
        end
        return tostring(brain.cid), name
    end,
    factions = function()
        local out = {}
        if type(BanditCustom) ~= "table" or type(BanditCustom.ClanGetAllSorted) ~= "function" then
            return out
        end
        pcall(BanditCustom.Load)
        local ok, all = pcall(BanditCustom.ClanGetAllSorted)
        if not ok or type(all) ~= "table" then return out end
        for cid, clan in pairs(all) do
            local name = (type(clan) == "table" and type(clan.general) == "table"
                    and type(clan.general.name) == "string" and clan.general.name ~= "")
                and clan.general.name or tostring(cid)
            out[#out + 1] = { id = tostring(cid), name = name }
        end
        return out
    end,
    fighting = fighting,
    heal = function(npc, share)
        local brain = brainOf(npc)
        local full = brain and tonumber(brain.health) or nil
        if not full or full <= 0 then
            return nil
        end
        local now = npc:getHealth()
        if now >= full then
            return "not_needed"
        end
        local to = math.min(full, now + full * share)
        npc:setHealth(to)
        return { h = to }
    end,
    healShown = function(npc, result)
        local to = tonumber(result.h)
        if to and npc:getHealth() < to then
            npc:setHealth(to)
        end
    end,
    damage = function(npc, attacker, share)
        local brain = brainOf(npc)
        local full = brain and tonumber(brain.health) or nil
        if not full or full <= 0 then
            return nil
        end
        local to = npc:getHealth() - full * share
        if attacker then
            npc:setAttackedBy(attacker)
        end
        if to <= 0 then
            npc:Kill(attacker)
            return { h = 0 }
        end
        npc:setHealth(to)
        return { h = to }
    end,
    damageShown = function(npc, result)
        local to = tonumber(result.h)
        if to and to > 0 and not npc:isDead() and npc:getHealth() > to then
            npc:setHealth(to)
        end
    end,
    status = function(npc, name, on, ms, source)
        if name == "calm" or name == "fleeing" then
            return Npcs.banditMind(npc, name, on, source)
        end
        return false
    end,
    disarm = function(npc)
        local item = npc:getPrimaryHandItem()
        if not item then
            return nil
        end
        Npcs.banditForget(npc, item:getFullType())
        npc:setPrimaryHandItem(nil)
        npc:setVariable("BanditPrimary", "Base.BareHands")
        return item
    end,
    disarmShown = function(npc, by, fullType)
        if fullType then
            Npcs.banditForget(npc, fullType)
        end
    end,
    hit = function(npc, attacker, weapon, damage)
        if attacker then
            npc:setAttackedBy(attacker)
        end
        npc:Hit(weapon, attacker, damage or 1, false, 1, false)
        if isClient() and attacker and instanceof(attacker, "IsoPlayer") and attacker:isLocalPlayer()
                and type(BanditUtils.GetCharacterID) == "function" then
            sendClientCommand(attacker, "Sync", "Health", { id = BanditUtils.GetCharacterID(npc), h = npc:getHealth() })
        end
        return true
    end,
})

-- A hit Bandits lands on player: the guards' answer, or nil when it isn't this side's to settle.
local function judgeBandit(shooter, player, weapon)
    local side = player and SF._Combat.woundSide(player)
    if side == nil then
        return nil
    end
    return SF.judgeHit(SF._Combat.hitOf(shooter, player, weapon, nil, side, "bandits"))
end

-- Wraps BanditCompatibility[name](player, ...) to do nothing just after a hit on player was stopped.
local function muteAfterStop(name)
    return wrap(BanditCompatibility, name, function(original, player, ...)
        if SF.justStopped(player, MUTE_MS) then
            return
        end
        return original(player, ...)
    end)
end

-- Whether this onWorking call is the one where the swing lands.
local function hitFrame(bandit, task)
    return type(task) == "table" and not task.hit and bandit:getBumpType() == task.anim
        and bandit:getVariableBoolean("BanditHit")
end

-- The victim of bandit's swing, if the guards stop it.
local function stoppedVictim(bandit, task)
    if type(BanditZombie) ~= "table" or type(BanditZombie.Cache) ~= "table" then
        return nil
    end
    local enemy = BanditZombie.Cache[task.eid]
    local weapon = bandit:getPrimaryHandItem()
    if not enemy or not weapon or not instanceof(weapon, "HandWeapon") then
        return nil
    end
    if type(BanditUtils.AreEnemies) == "function" and not BanditUtils.AreEnemies(brainOf(enemy), brainOf(bandit)) then
        return nil
    end
    local dx, dy = enemy:getX() - bandit:getX(), enemy:getY() - bandit:getY()
    if math.sqrt(dx * dx + dy * dy) >= weapon:getMaxRange() + 0.1 then
        return nil
    end
    if SF.judgeHit(SF._Combat.hitOf(bandit, enemy, weapon, nil, true, "bandits_duel")) then
        return enemy
    end
    return nil
end

local issuing = {} -- .value: the id of the bandit Bandits makes an item for, while it does

-- ApplyVisuals: where the game has authority, an armed bandit's melee weapon becomes a registered one at its chance.
local function arm(brain)
    local weapons = type(brain) == "table" and brain.weapons or nil
    if type(weapons) ~= "table" or brain.sfNpcWeapon ~= nil or isClient() or not Npcs.hasWeapons() then
        return
    end
    local melee = weapons.melee
    if melee == nil or melee == "Base.BareHands" then
        return
    end
    local fKey = (brain.cid and SF.makeFactionKey) and SF.makeFactionKey("bandits", brain.cid) or nil
    local def = Npcs.weaponFor(brainKey(brain), melee, fKey)
    brain.sfNpcWeapon = def and def.id or false
    if def then
        weapons.melee = def.type
    end
end

-- Hits on players and their cry/splash, in installBandits' order; each wrap's result (true when patched).
local function playerHooks()
    local Model = PlayerDamageModel
    return {
        -- Bandits lands a whole blast as one hit: a soaked one lands, then gives back the share.
        wrap(Model, "BulletHit", function(original, shooter, item, player, ...)
            local stopped, share = judgeBandit(shooter, player, item)
            if stopped then
                return
            end
            if share and share > 0 then
                return SF.soak(player, share, original, shooter, item, player, ...)
            end
            return original(shooter, item, player, ...)
        end),
        wrap(Model, "MeleeHit", function(original, shooter, player, item, ...)
            if judgeBandit(shooter, player, item) then
                return
            end
            return original(shooter, player, item, ...)
        end),
        wrap(Model, "BareHandHit", function(original, shooter, player, ...)
            if judgeBandit(shooter, player, nil) then
                return
            end
            return original(shooter, player, ...)
        end),
        muteAfterStop("PlayerVoiceSound"),
        muteAfterStop("Splash"),
    }
end

-- Swings, loadout and items, in installBandits' order; each wrap's result (true when patched).
local function banditHooks()
    local Smack = ZombieActions and ZombieActions.Smack
    return {
        wrap(Smack, "onStart", function(original, bandit, task, ...)
            if SF.npcReacting(bandit) then
                return false
            end
            return original(bandit, task, ...)
        end),
        wrap(Smack, "onWorking", function(original, bandit, task, ...)
            local enemy = hitFrame(bandit, task) and stoppedVictim(bandit, task)
            if not enemy then
                return original(bandit, task, ...)
            end
            local cache, eid = BanditZombie.Cache, task.eid
            cache[eid] = nil
            local ok, result = pcall(original, bandit, task, ...)
            if cache[eid] == nil then
                cache[eid] = enemy
            end
            if not ok then
                error(result, 0)
            end
            return result
        end),
        wrap(Bandit, "ApplyVisuals", function(original, zombie, brain, ...)
            arm(brain)
            return original(zombie, brain, ...)
        end),
        wrap(BanditCompatibility, "InstanceItem", function(original, itemFullType, ...)
            local results = Npcs.pack(original(itemFullType, ...))
            if results[1] and Npcs.weaponOfType(itemFullType) then
                Npcs.issue(results[1], issuing.value)
            end
            return unpack(results, 1, results.n)
        end),
        wrap(Bandit, "SetHands", function(original, zombie, itemType, ...)
            if not Npcs.weaponOfType(itemType) then
                return original(zombie, itemType, ...)
            end
            local brain = brainOf(zombie)
            return Npcs.during(issuing, brain and brainKey(brain), original, zombie, itemType, ...)
        end),
        wrap(Bandit, "UpdateItemsToSpawnAtDeath", function(original, zombie, brain, ...)
            local owner = brain or brainOf(zombie)
            return Npcs.during(issuing, owner and brainKey(owner), original, zombie, brain, ...)
        end),
    }
end

local function installBandits()
    if not bandits() then return end
    local done = playerHooks()
    for _, ok in ipairs(banditHooks()) do
        done[#done + 1] = ok
    end
    Npcs.logPatched("bandits", { "PlayerDamageModel.BulletHit", "PlayerDamageModel.MeleeHit",
        "PlayerDamageModel.BareHandHit", "BanditCompatibility.PlayerVoiceSound", "BanditCompatibility.Splash",
        "Smack.onStart", "Smack.onWorking", "Bandit.ApplyVisuals", "BanditCompatibility.InstanceItem",
        "Bandit.SetHands", "Bandit.UpdateItemsToSpawnAtDeath" }, done)
end

Npcs.addInstaller("bandits", installBandits)

return SF
