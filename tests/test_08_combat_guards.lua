-- Moved from tests/offline.lua (the tail of "Combat: hit guards, NPC kinds, the catchers and the NPC adapters"):
-- the NPC layer (SF_Npcs.lua: ids, scans, weapons, Project A-Life, reactions, Bandits) and the guard (SF_Guard).
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, ... , combat = { ... } }, the bodies and
-- stubs the inline part of that section set up (T.combat).
-- Numbered so it runs before test_09_combat_npcs.lua, keeping the original inline execution order.
-- Puts T.combat's isClient, isServer, instanceof and Bandits globals back in place, and stubs getCell,
-- sendServerCommand, EchoesOfHumanity, ProjectALife, Bandit, BanditZombie and ZombieActions; all put back at the
-- end (also on error).

-- Runs body(c), then restore(), rethrowing any error once the globals are back.
local function guarded(body, c, restore)
    local ok, err = pcall(body, c)
    restore()
    if not ok then error(err, 0) end
end

local STUBBED = { "isClient", "isServer", "instanceof", "getCell", "sendServerCommand", "EchoesOfHumanity",
    "ProjectALife", "Bandit", "BanditZombie", "ZombieActions", "BanditUtils", "BanditCompatibility",
    "PlayerDamageModel", "BodyDamage", "__classmetatables" }
local CARRIED = { "BanditUtils", "BanditCompatibility", "PlayerDamageModel", "BodyDamage", "__classmetatables" }

local function npcInventory(n, Item)
    function n:getInventory()
        local inv = self.inventory
        return {
            getFirstTypeRecurse = function(_, ty)
                for _, it in ipairs(inv) do if it.fullType == ty then return it end end
            end,
            AddItem = function(_, ty)
                local it = Item(ty); it.fullType = ty
                inv[#inv + 1] = it
                return it
            end,
            getAllTypeRecurse = function(_, ty)
                local found = {}
                for _, it in ipairs(inv) do
                    if it.fullType == ty then found[#found + 1] = it end
                end
                local function size() return #found end
                return { size = size, get = function(_, i) return found[i + 1] end }
            end,
        }
    end
end

local function makeNpc(Body, Item)
    return function(fields)
        local n = Body(fields)
        n.inventory = n.inventory or {}
        npcInventory(n, Item)
        function n:getPrimaryHandItem() return self.primary end
        function n:setPrimaryHandItem(i) self.primary = i end
        function n:setSecondaryHandItem(i) self.secondary = i end
        function n:isOnFloor() return false end
        function n:isAiming() return self.aiming == true end
        function n:getAttackedBy() return nil end
        function n:isAttacking() return false end
        function n:isPerformingAttackAnimation() return false end
        function n:getVariableString(name) return self.vars[name] end
        function n:setBumpType(b) self.bump = b end
        function n:getBumpType() return self.bump end
        function n:setBumpDone() end
        function n:setHitReaction(r) self.hitReaction = r end
        function n:getHitReaction() return self.hitReaction end
        function n:getActionStateName() return self.state or "idle" end
        function n:getOnlineID() return self.onlineId or 0 end
        return n
    end
end

local function makeMelee(Item)
    return function(fullType)
        local it = Item(fullType)
        it.fullType = fullType
        function it:getFullType() return self.fullType end
        function it:isRanged() return false end
        function it:isTwoHandWeapon() return false end
        function it:getMaxRange() return 1.5 end
        return it
    end
end

-- NPC layer (SF_Npcs.lua): ids, scans, fighting, weapons, reactions. -------------------------------------------

local function npcsWorld(c)
    local Npc = c.Npc
    local oldMeleeInstanceof = instanceof
    c.oldMeleeInstanceof = oldMeleeInstanceof
    instanceof = function(object, kind)
        if kind == "HandWeapon" and type(object) == "table" and object.fullType then return true end
        return oldMeleeInstanceof(object, kind)
    end

    EchoesOfHumanity = {}
    local eoh = Npc({ isSurvivor = true, modData = { ["EchoesOfHumanity.Npc.InstanceId"] = 42 } })
    local hidden = { eoh }
    local plain = Npc({ isZombie = true })
    c.eoh, c.plain = eoh, plain
    local bandit = c.bandit
    c.cellWas = getCell
    getCell = function()
        local function size() return #hidden end
        return {
            -- (Lua arrays: the scan walks a Lua table as one, a Java list by size and get.)
            getZombieList = function() return { plain, bandit } end,
            getSurvivorList = function() return {} end,
            getObjectListForLua = function()
                return { size = size, get = function(_, i) return hidden[i + 1] end }
            end,
        }
    end
end

local function npcsIdsAndScans(c)
    local check, SF, eoh, plain, bandit = c.check, c.SF, c.eoh, c.plain, c.bandit
    check(SF.npcId(eoh) == "42" and select(2, SF.npcId(eoh)) == "echoes", "npcs: an EoH NPC's id is its instance id")
    function bandit:getVariableBoolean(name) return self.vars[name] == true end
    bandit.modData.brain = { fullname = "Bob Jones", bid = 3 }
    check(SF.npcId(bandit) == "Bob Jones|3", "npcs: a bandit's id is its name and bid")
    check(SF.npcId(plain) == nil and SF.npcModsPresent(), "npcs: a plain zombie has no id; NPC mods are present")
    local found = {}
    SF.forEachNpc(function(npc, kind)
        found[#found + 1] = kind
    end)
    table.sort(found)
    check(table.concat(found, ",") == "bandits,echoes",
        "npcs: the scan finds bandits and EoH's hidden survivors, not plain zombies")
    local bodiesSeen = 0
    SF.forEachBody(function() bodiesSeen = bodiesSeen + 1 end)
    check(bodiesSeen == 3, "npcs: every body, NPC or not, for a weapon mod's own scan")
    eoh.aiming = true
    check(SF.npcInCombat(eoh) and not SF.npcInCombat(plain),
        "npcs: an aiming EoH NPC is fighting; a plain zombie isn't")
    eoh.aiming = false
end

-- Weapons NPCs carry.
local function npcsWeapons(c)
    local check, SF, Npcs, eoh, melee = c.check, c.SF, c.Npcs, c.eoh, c.melee
    c.issued = {}
    local chance = 100
    SF.addNpcWeapon("test_sword", { type = "Test.Sword", chance = function() return chance end,
        issue = function(item, npcId)
            c.issued[#c.issued + 1] = tostring(npcId)
        end,
        keepOutOfLoot = { "Test.Sword", "Test.Hilt" } })
    check(Npcs.weaponFor("x", "Base.Axe").id == "test_sword" and Npcs.weaponFor(nil, "Test.Sword").id == "test_sword",
        "npcs: at 100% an armed NPC carries the weapon; one already holding it keeps it")
    chance = 0
    check(Npcs.weaponFor("x", "Base.Axe") == nil, "npcs: at 0% none does")
    chance = 100
    eoh.primary = melee("Base.Axe")
    SF.armNpcHolding(eoh, "42")
    check(eoh.primary.fullType == "Test.Sword" and eoh.modData.SFNpcWeapon == "test_sword" and c.issued[1] == "42",
        "npcs: an NPC armed in Java gets the weapon, issued, in its hands")
    eoh.primary = melee("Base.Axe")
    SF.armNpcHolding(eoh, "42")
    check(eoh.primary.fullType == "Test.Sword" and #eoh.inventory == 1 and #c.issued == 1,
        "npcs: ... and is handed back the same one when its mod swaps it")
    local unarmed = c.Npc({ isSurvivor = true })
    unarmed.primary = melee("Base.Axe")
    chance = 0
    SF.armNpcHolding(unarmed, "7")
    chance = 100
    SF.armNpcHolding(unarmed, "7")
    check(unarmed.primary.fullType == "Base.Axe" and unarmed.modData.SFNpcWeapon == false,
        "npcs: an NPC rolls once and keeps its answer")
end

-- Project A-Life: loadout, loot, duels, reactions.
local function alifeStub(c)
    local melee = c.melee
    local applied = {}
    local registered = {}
    c.applied, c.registered = applied, registered
    ProjectALife = {
        HumanDamage = {
            isActor = function(ch) return ch.alife == true end,
            apply = function(attacker, target, hitWeapon)
                return ProjectALife.HumanDamage.shielded(target, "torso", hitWeapon) and "blocked" or "hit"
            end,
            shielded = function() return false end,
        },
        ProfileHydrator = {
            plan = function(actor) return { weapons = { melee = actor.melee } } end,
            apply = function(shell, plan)
                shell.inventory[#shell.inventory + 1] = melee(plan.weapons.melee); return true
            end,
        },
        ModLootData = { excludeExact = {} },
        Animations = {
            reactions = { hit_react = true },
            registerPreset = function(p) registered[p.id] = p; return true end,
            presetOf = function(id) return registered[id] end,
            apply = function(shell, id)
                applied[#applied + 1] = id; return true
            end,
        },
        HurtAnim = { react = function()
            applied[#applied + 1] = "hurt"; return true
        end },
    }
    for _, installer in ipairs(c.Npcs.installers) do
        if installer.name == "alife" then installer.fn() end
    end
end

local function alifeLoadout(c)
    local check, SF = c.check, c.SF
    local plan = ProjectALife.ProfileHydrator.plan({ uid = 9, melee = "Base.Axe" })
    check(plan.weapons.melee == "Test.Sword" and plan.sfNpcId == "9",
        "npcs: A-Life's plan rolls the weapon from the uid")
    check(ProjectALife.ProfileHydrator.plan({ uid = 9, melee = "Base.BareHands" }).weapons.melee == "Base.BareHands",
        "npcs: ... never for a bare-handed NPC")
    local shell = c.Npc({ isZombie = true, alife = true, modData = { ProjectALifeUID = 9 } })
    c.shell = shell
    c.issued = {}
    ProjectALife.ProfileHydrator.apply(shell, plan)
    check(c.issued[1] == "9", "npcs: A-Life's apply issues the weapon it added")
    check(ProjectALife.ModLootData.excludeExact["Test.Sword"] and ProjectALife.ModLootData.excludeExact["Test.Hilt"],
        "npcs: A-Life's mod loot never hands out the types kept out of loot")
    check(SF.npcId(shell) == "9", "npcs: an A-Life NPC's id is its uid")
    shell.vars.ALifeCombatPhase = "approach"
    check(SF.npcInCombat(shell), "npcs: an A-Life NPC closing in is fighting")
    shell.vars.ALifeCombatPhase = "idle"
end

local function alifeDuels(c)
    local check, SF, shell, melee, applied = c.check, c.SF, c.shell, c.melee, c.applied
    local rival = c.Npc({ isZombie = true, alife = true })
    c.duelSeen = nil
    SF.addHitGuard("test_duel", function(hit)
        if hit.source == "alife_duel" or hit.source == "bandits_duel" then c.duelSeen = hit; return true end
    end)
    c.advance(1000)
    local answer = ProjectALife.HumanDamage.apply(rival, shell, melee("Test.Sword"))
    check(answer == "blocked" and c.duelSeen.attacker == rival,
        "npcs: an A-Life NPC's blow on another asks the guards, who struck included")
    c.duelSeen = nil
    c.advance(1000)
    ProjectALife.HumanDamage.apply(c.player, shell, melee("Test.Sword"))
    check(c.duelSeen == nil, "npcs: ... a player's blow isn't a duel (the player's own catchers judge it)")
    SF.registerNpcReaction("test.parry", { bumpType = "TestParry", hitReaction = "TestParry", ms = 800 })
    check(SF.playNpcReaction(shell, "test.parry") and applied[#applied] == "sf_test_parry" and
        c.registered.sf_test_parry.bumpType == "TestParry", "npcs: an A-Life NPC reacts through one of its presets")
    ProjectALife.Animations.apply(shell, "hit_react")
    ProjectALife.HurtAnim.react(shell)
    check(applied[#applied] == "sf_test_parry" and SF.npcReacting(shell, "test.parry"),
        "npcs: while it reacts, A-Life's hit reactions wait")
    c.advance(900)
    ProjectALife.HurtAnim.react(shell)
    check(applied[#applied] == "hurt" and not SF.npcReacting(shell), "npcs: ... and come back after")
end

-- Reactions: the defaults, and a survivor's backstop.
local function npcsReactions(c)
    local check, SF, Npcs, eoh, plain = c.check, c.SF, c.Npcs, c.eoh, c.plain
    check(SF.playNpcReaction(plain, "test.parry") and plain.bump == "TestParry",
        "npcs: a zombie body reacts by BumpType")
    local ends = {}
    SF.onNpcReactionEnd(function(npc, id, outcome)
        ends[#ends + 1] = outcome.how
    end)
    check(SF.playNpcReaction(eoh, "test.parry") and eoh.hitReaction == "TestParry",
        "npcs: a survivor reacts by hit reaction")
    eoh.hitReaction = ""
    Npcs.onTick()
    check(ends[1] == "played", "npcs: a hit reaction its node ended is reported played")
    SF.playNpcReaction(eoh, "test.parry")
    for _ = 1, 20 do c.advance(100); Npcs.onTick() end
    check(ends[2] == "stuck" and eoh.hitReaction == "", "npcs: a hit reaction left on is ended by the backstop")
end

local function npcsRelayedReaction(c)
    local check, SF, Npcs, eoh = c.check, c.SF, c.Npcs, c.eoh
    c.setMode("server")
    local sent = nil
    sendServerCommand = function(module, command, args) sent = { module, command, args } end
    eoh.onlineId = 5
    c.advance(1000)
    check(SF.playNpcReaction(eoh, "test.parry") and sent and sent[2] == "npcReaction" and sent[3].id == 5 and
        eoh.hitReaction == "", "npcs: the server relays a survivor's reaction to the clients that draw it")
    c.setMode("client")
    Npcs.onServerCommand("StyleFramework", "npcReaction", { id = 5, reaction = "test.parry" })
    check(eoh.hitReaction == "TestParry", "npcs: a client plays the reaction the server relayed")
    c.setMode("single")
    eoh.hitReaction = ""
    Npcs.onTick()
end

-- Bandits: loadout and duels.
local function banditsStub(c)
    local melee = c.melee
    Bandit = { ApplyVisuals = function() end,
        SetHands = function(z, ty) z.primary = BanditCompatibility.InstanceItem(ty) end,
        UpdateItemsToSpawnAtDeath = function() end }
    BanditCompatibility.InstanceItem = function(ty) return melee(ty) end
    local swung = {}
    c.swung = swung
    BanditZombie = { Cache = {} }
    ZombieActions = { Smack = {
        onStart = function() return true end,
        onWorking = function(b, task)
            swung[#swung + 1] = BanditZombie.Cache[task.eid] and "landed" or "missed"; return false
        end,
    } }
    BanditUtils.AreEnemies = function() return true end
    for _, installer in ipairs(c.Npcs.installers) do
        if installer.name == "bandits" then installer.fn() end
    end
end

local function banditsLoadout(c)
    local check = c.check
    local brain = { fullname = "Ann", bid = 1, weapons = { melee = "Base.Axe" } }
    Bandit.ApplyVisuals(c.bandit, brain)
    check(brain.weapons.melee == "Test.Sword" and brain.sfNpcWeapon == "test_sword",
        "npcs: Bandits' brain rolls the weapon")
    c.issued = {}
    local swordBandit = c.Npc({ isZombie = true, modData = { brain = { fullname = "Ann", bid = 1 } } })
    c.swordBandit = swordBandit
    Bandit.SetHands(swordBandit, "Test.Sword")
    check(c.issued[1] == "Ann|1", "npcs: a weapon Bandits makes for a bandit's hands is issued for that bandit")
end

local function banditsDuels(c)
    local check, SF, swordBandit, swung = c.check, c.SF, c.swordBandit, c.swung
    local foe = c.Npc({ isZombie = true, x = 1, y = 0 })
    function foe:getX() return 1 end
    function foe:getY() return 0 end
    function swordBandit:getX() return 0 end
    function swordBandit:getY() return 0 end
    BanditZombie.Cache[11] = foe
    swordBandit.bump = "Smack1"
    swordBandit.vars.BanditHit = true
    c.advance(1000)
    ZombieActions.Smack.onWorking(swordBandit, { eid = 11, anim = "Smack1" })
    check(swung[1] == "missed" and BanditZombie.Cache[11] == foe and c.duelSeen.source == "bandits_duel",
        "npcs: a bandit's swing the guards stop lands on no one, and the victim is put back")
    SF.removeHitGuard("test_duel")
    c.advance(1000)
    ZombieActions.Smack.onWorking(swordBandit, { eid = 11, anim = "Smack1" })
    check(swung[2] == "landed", "npcs: an unstopped bandit swing lands")
end

local function banditsAdapters(c)
    local check, SF, swordBandit = c.check, c.SF, c.swordBandit
    SF.playNpcReaction(swordBandit, "test.parry")
    check(ZombieActions.Smack.onStart(swordBandit, {}) == false, "npcs: a reacting bandit's next swing waits")
    c.advance(1000)
    check(ZombieActions.Smack.onStart(swordBandit, {}) == true, "npcs: ... until the reaction is over")
    local NpcsInternal = SF._Npcs
    check(NpcsInternal.setAdapter("bandits", false) == true, "npcs: an adapter can be switched off")
    SF.playNpcReaction(swordBandit, "test.parry")
    check(ZombieActions.Smack.onStart(swordBandit, {}) == true, "npcs: an adapter switched off passes straight through")
    NpcsInternal.setAdapter("bandits", true)
    check(ZombieActions.Smack.onStart(swordBandit, {}) == false, "npcs: ... and works again switched back on")
    c.advance(1000)
    check(NpcsInternal.setAdapter("nobody", false) == false, "npcs: an unknown adapter is refused")
end

-- Guard (SF_Guard). -----------------------------------------------------------------------------------------------

local function guard(c)
    local check, SF, player, other = c.check, c.SF, c.player, c.other
    require "StyleFramework/SF_Guard"
    local Relay = require "StyleFramework/SF_Relay"
    local guardChanges = {}
    SF.onGuardChanged(function(ch, on)
        guardChanges[#guardChanges + 1] = on
    end)
    check(not SF.isGuarding(player), "guard: down to start")
    SF.setGuarding(player, true)
    check(SF.isGuarding(player) and player.vars.SFGuard == true and guardChanges[1] == true,
        "guard: up, SFGuard set, listeners told")
    SF.setGuarding(player, true)
    check(#guardChanges == 1, "guard: no change, no news")
    check(not SF.isGuarding(other), "guard: someone else's comes from SFGuard")
    other.vars.SFGuard = true
    check(SF.isGuarding(other), "guard: ... which the relay sets")
    local state = Relay.clean({ guard = true })
    check(state and state.guard == true and not Relay.same(state, Relay.clean({ guard = false })),
        "guard: the relay carries it, and a change is a new state")
    SF.setGuarding(player, false)
    check(not SF.isGuarding(player) and player.vars.SFGuard == false, "guard: down again")
end

local function body(c)
    local SF = c.SF
    c.Npcs = SF._Npcs
    c.check(SF.stableRoll("abc") == SF.stableRoll("abc") and SF.stableRoll("abc") >= 0 and SF.stableRoll("abc") < 100,
        "npcs: a stable roll is the same every time, in [0, 100)")
    npcsWorld(c)
    npcsIdsAndScans(c)
    npcsWeapons(c)
    alifeStub(c)
    alifeLoadout(c)
    alifeDuels(c)
    npcsReactions(c)
    npcsRelayedReaction(c)
    banditsStub(c)
    banditsLoadout(c)
    banditsDuels(c)
    banditsAdapters(c)
    getCell = c.cellWas
    instanceof = c.oldMeleeInstanceof
    EchoesOfHumanity, ProjectALife, Bandit, BanditZombie, ZombieActions = nil, nil, nil, nil, nil
    guard(c)
end

local function need(T, key, kind)
    local value = T[key]
    assert(type(value) == kind, "test_08_combat_guards: T." .. key .. " (" .. kind .. ") is required")
    return value
end

local function context(T)
    local shared = need(T, "combat", "table")
    local c = { check = need(T, "check", "function"), SF = need(T, "SF", "table"),
        advance = need(T, "advanceClock", "function"), Body = need(shared, "Body", "function"),
        player = need(shared, "player", "table"), other = need(shared, "other", "table"),
        bandit = need(shared, "bandit", "table"), setMode = need(shared, "setMode", "function"),
        stubs = need(shared, "stubs", "table"), carried = need(shared, "globals", "table") }
    for _, name in ipairs({ "isClient", "isServer", "instanceof" }) do need(c.stubs, name, "function") end
    for _, name in ipairs(CARRIED) do need(c.carried, name, "table") end
    c.Npc = makeNpc(c.Body, need(T, "Item", "function"))
    c.melee = makeMelee(T.Item)
    return c
end

return function(T)
    assert(type(T) == "table", "test_08_combat_guards: T is required")
    local c = context(T)
    local was = {}
    for _, name in ipairs(STUBBED) do was[name] = _G[name] end
    for name, value in pairs(c.stubs) do _G[name] = value end
    for name, value in pairs(c.carried) do _G[name] = value end
    guarded(body, c, function()
        for _, name in ipairs(STUBBED) do _G[name] = was[name] end
    end)
end
