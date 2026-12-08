-- Moved from tests/offline.lua: Sneak abilities (class = "sneak") and cancelled server cooldowns, Fast Travel
-- (SF_FastTravel.lua), and Generic NPC Abilities (SF_NpcAbilities.lua).
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, Player = Player, SF = SF, ... }.
-- Numbered so it runs before test_12_abilities.lua, keeping the original inline execution order.
-- The offline clock is a local of tests/offline.lua: read it via T.now() and advance it via T.advanceClock(ms).

-- Sneak abilities (class = "sneak") and cancelled server cooldowns ----------------------------------------------------

local function posPlayer(Player, id)
    local pl = Player(id)
    function pl:getX() return 5 end
    function pl:getY() return 5 end
    function pl:getZ() return 0 end
    function pl:isDead() return false end
    function pl:isLocalPlayer() return true end
    function pl:getOnlineID() return id end
    return pl
end

local function sneakToggle(check, SF, Player)
    local sneakFires = 0
    -- ["class"] rather than class =: lizard's Lua reader treats a bare `class` as a keyword and loses the scope.
    SF.registerAbility{
        id = "test_sneak_cloak", group = "UI_SF_Group_Combat", ["class"] = "sneak",
        name = "Sneak Cloak", range = 1, cooldown = 0, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function() sneakFires = sneakFires + 1 end,
    }
    local p = posPlayer(Player, 77)
    p.sneaking = false
    function p:isSneaking() return self.sneaking end
    local list = SF.knownSneakAbilities(p)
    local found = false
    for _, ab in ipairs(list) do if ab.id == "test_sneak_cloak" then found = true end end
    check(found, "sneak: registered sneak ability appears in SF.knownSneakAbilities")
    SF.setSneakAbility(p, "test_sneak_cloak")
    check(SF.getSneakAbilityId(p) == "test_sneak_cloak" and SF.sneakAbilityFor(p).id == "test_sneak_cloak",
        "sneak: setSneakAbility / sneakAbilityFor returns the chosen sneak ability")
    SF.sneakTick(p)
    check(sneakFires == 0, "sneak: standing does not trigger sneak ability")
    p.sneaking = true
    SF.sneakTick(p)
    check(sneakFires == 1, "sneak: entering sneak triggers sneak ability once")
    SF.sneakTick(p)
    SF.sneakTick(p)
    check(sneakFires == 1, "sneak: staying in sneak does not repeat")
    p.sneaking = false
    SF.sneakTick(p)
    p.sneaking = true
    SF.sneakTick(p)
    check(sneakFires == 2, "sneak: exiting and re-entering sneak triggers again")
end

local function cancelledCooldown(check, SF, Player)
    local Abilities = SF._Abilities
    -- A cancelled server handler (returns false) does not stamp server cooldown.
    local cancelFlag = true
    local ran = 0
    SF.registerAbility{
        id = "test_cancel_cd", group = "UI_SF_Group_Combat",
        name = "Cancel CD", range = 1, cooldown = 20, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function()
            ran = ran + 1
            if cancelFlag then return false end
        end,
    }
    local sp = posPlayer(Player, 78)
    check(Abilities.serverCooldownReady(sp, SF.getAbility("test_cancel_cd")), "cooldown: ready before first call")
    SF.useAbility(sp, "test_cancel_cd")
    check(ran == 1 and Abilities.serverCooldownReady(sp, SF.getAbility("test_cancel_cd")),
        "cooldown: cancelled server() does not stamp server cooldown")
    cancelFlag = false
    SF.useAbility(sp, "test_cancel_cd")
    check(ran == 2 and not Abilities.serverCooldownReady(sp, SF.getAbility("test_cancel_cd")),
        "cooldown: successful server() stamps server cooldown")
end

-- Fast Travel: multi-slot anchor CRUD, maxAnchors limit, 3s cast -> teleport + stamina drain + fatigue, cancel on walk.

local function registerRecall(SFApi)
    local events = {}
    local maxLimit = 3
    -- Kept multi-line: lizard treats '#' as a preprocessor line and would swallow a same-line 'end'.
    local function push(e)
        events[#events + 1] = e
    end
    SFApi.registerFastTravel("sft_recall", {
        name = "Test Recall",
        maxAnchors = function() return maxLimit end,
        castSeconds = 3.0,
        drainEndurance = true,
        fatigue = 0.75,
        cooldown = 10,
        onStart = function() push("onStart") end,
        onComplete = function(_, from, to)
            push(string.format("onComplete:%d,%d", math.floor(to.x), math.floor(to.y)))
        end,
        onCancel = function(_, why) push("onCancel:" .. tostring(why)) end,
        showStart = function() push("showStart") end,
        showComplete = function() push("showComplete") end,
        showCancel = function(_, why) push("showCancel:" .. tostring(why)) end,
    })
end

local function travelPlayer(Player)
    local p = Player(55)
    p.x, p.y, p.z = 100.5, 200.5, 0
    p.stats = { ENDURANCE = 0.9, FATIGUE = 0.1 }
    function p:isDead() return false end
    function p:isLocalPlayer() return true end
    function p:getX() return self.x end
    function p:getY() return self.y end
    function p:getZ() return self.z end
    function p:teleportTo(x, y, z) self.x, self.y, self.z = x, y, z end
    function p:isPlayerMoving() return self.moving == true end
    function p:getVehicle() return self.vehicle end
    function p:getStats()
        return {
            get = function(_, k) return p.stats[k] or 0 end,
            set = function(_, k, v) p.stats[k] = v end,
            remove = function(_, k, v) p.stats[k] = math.max(0, (p.stats[k] or 0) - v) end,
        }
    end
    return p
end

local function travelAnchors(check, SFApi, p)
    local a1 = SFApi.saveTravelAnchor(p, "sft_recall", "Base")
    p.x, p.y = 300.5, 400.5
    local a2 = SFApi.saveTravelAnchor(p, "sft_recall", "Outpost")
    p.x, p.y = 500.5, 600.5
    local a3 = SFApi.saveTravelAnchor(p, "sft_recall", "Lake")
    local a4, err4 = SFApi.saveTravelAnchor(p, "sft_recall", "Overflow")
    check(a1 and a2 and a3 and #SFApi.getTravelAnchors(p, "sft_recall") == 3,
        "fast travel: saves up to maxAnchors (3)")
    check(a4 == nil and err4 == "limit_reached", "fast travel: enforces maxAnchors limit")

    local renamed = SFApi.updateTravelAnchor(p, "sft_recall", a2.id, { name = "North Outpost" })
    check(renamed and SFApi.getTravelAnchor(p, "sft_recall", a2.id).name == "North Outpost",
        "fast travel: renames saved anchor")
    check(SFApi.removeTravelAnchor(p, "sft_recall", a3.id) and #SFApi.getTravelAnchors(p, "sft_recall") == 2,
        "fast travel: removes saved anchor")
    return a1, a2
end

local function travelCast(T, SFApi, FT, p, anchors)
    local check = T.check
    -- Start fast travel to Base (100.5, 200.5) from (500.5, 600.5)
    local okStart = SFApi.startFastTravel(p, "sft_recall", anchors[1].id)
    check(okStart and SFApi.isFastTraveling(p), "fast travel: starts 3s channeled cast")
    FT.tick(T.advanceClock(1500))
    check(SFApi.isFastTraveling(p) and math.floor(p.x) == 500, "fast travel: does not teleport before castSeconds")
    FT.tick(T.advanceClock(1600))
    check(not SFApi.isFastTraveling(p) and math.floor(p.x) == 100 and math.floor(p.y) == 200,
        "fast travel: teleports to saved anchor when cast completes")
    check(p.stats.ENDURANCE == 0 and p.stats.FATIGUE == 0.75,
        "fast travel: drains all stamina (0) and sets fatigue to tired (0.75)")
    check(SFApi.getFastTravelCooldown(p, "sft_recall") > 0, "fast travel: applies cooldown after arrival")

    -- Walking cancels an active cast without teleporting or draining stamina.
    T.advanceClock(11000)
    p.stats.ENDURANCE, p.stats.FATIGUE = 1.0, 0.05
    SFApi.startFastTravel(p, "sft_recall", anchors[2].id)
    p.moving = true
    FT.tick(T.now() + 200)
    check(not SFApi.isFastTraveling(p) and math.floor(p.x) == 100 and p.stats.ENDURANCE == 1.0,
        "fast travel: walking cancels cast without teleporting or spending stamina")
    p.moving = false
end

local function fastTravel(T)
    local SFApi = require "StyleFramework/SF_FastTravel"
    local FT = SFApi._FastTravel
    FT.reset()

    local statWas = CharacterStat
    CharacterStat = CharacterStat or { ENDURANCE = "ENDURANCE", FATIGUE = "FATIGUE" }
    registerRecall(SFApi)
    local p = travelPlayer(T.Player)
    local a1, a2 = travelAnchors(T.check, SFApi, p)
    travelCast(T, SFApi, FT, p, { a1, a2 })
    FT.reset()
    CharacterStat = statWas
end

-- Generic NPC Abilities (SF_NpcAbilities.lua): deterministic standalone + kit loadouts, hostility, brain tick,
-- MP relay.

local function registerNpcAbilities(SFApi, castLog)
    SFApi.registerAbility{
        id = "sft_npc_bolt", group = "UI_SF_Group_Combat", name = "NPC Bolt",
        range = 10, cooldown = 4, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function(caster, target, point, data)
            castLog[#castLog + 1] = { phase = "server", caster = caster, target = target,
                heavy = SFApi.isHeavyMode(caster) }
        end,
        show = function(caster, target, point, data)
            castLog[#castLog + 1] = { phase = "show", caster = caster, target = target }
        end,
    }
    SFApi.registerAbility{
        id = "sft_npc_heal", group = "UI_SF_Group_Combat", name = "NPC Heal",
        range = 2, cooldown = 8, cost = { endurance = 0 },
        known = function() return true end,
        aim = function(c) return c, {} end,
        server = function(caster, target)
            castLog[#castLog + 1] = { phase = "heal_server", caster = caster, target = target }
        end,
        show = function(caster)
            castLog[#castLog + 1] = { phase = "heal_show", caster = caster }
        end,
    }

    SFApi.enableNpcAbility("sft_npc_bolt",
        { role = "offense", chance = 0, range = 10, cooldown = 4, heavyChance = 100 })
    SFApi.enableNpcAbility("sft_npc_heal", { role = "heal", chance = 100, range = 2, cooldown = 8 })
    SFApi.registerNpcAbilityKit("sft_mage_kit", {
        chance = 100,
        minAbilities = 1,
        maxAbilities = 1,
        abilities = { "sft_npc_bolt" },
    })
end

local function npcBody(fields)
    local body = {
        x = 0, y = 0, z = 0, modData = {},
        isDead = function() return false end,
        getX = function(s) return s.x end,
        getY = function(s) return s.y end,
        getZ = function(s) return s.z end,
        getModData = function(s) return s.modData end,
        getAttackedBy = function() return nil end,
        isPerformingAttackAnimation = function() return false end,
    }
    for k, v in pairs(fields) do body[k] = v end
    return body
end

local function mockNpcKind(SFApi)
    -- Register a stub NPC kind for deterministic offline testing.
    local mockBodies = {}
    SFApi.registerNpcKind("sft_mock_npc", {
        is = function(c) return type(c) == "table" and c.isMockNpc == true end,
        present = function() return true end,
        id = function(c) return c.npcUid end,
        bodies = function() return mockBodies end,
        fighting = function(c) return c.isFighting == true end,
        hostile = function(c, other) return other.isEnemy == true end,
        healthShare = function(c) return c.hp or 1.0 end,
    })

    local npc = npcBody({ isMockNpc = true, npcUid = "mock_mage_1", isFighting = true, hp = 1.0, x = 10, y = 10 })
    local foe = npcBody({ isEnemy = true, x = 14, y = 10 })
    mockBodies[1], mockBodies[2] = npc, foe
    return npc, foe, mockBodies
end

local function npcBrainTick(T, NA, castLog, npc, foe)
    local check = T.check
    NA.tick(T.advanceClock(1000))
    check(#castLog == 2 and castLog[1].phase == "server" and castLog[1].target == foe and castLog[1].heavy == true
        and castLog[2].phase == "show",
        "npc abilities: brain tick casts offense ability at hostile target with heavy mode and shows on client")

    -- Immediate next tick respects global + ability cooldown.
    NA.tick(T.advanceClock(600))
    check(#castLog == 2, "npc abilities: cooldown prevents spamming on next tick")

    -- When injured after global cooldown, NPC casts heal on itself.
    npc.hp = 0.4
    NA.tick(T.advanceClock(3000))
    check(#castLog == 4 and castLog[3].phase == "heal_server" and castLog[3].target == npc,
        "npc abilities: injured NPC casts heal ability on itself")

    -- Respects NpcAbilitiesEnabled = false sandbox toggle.
    local sbWas = SandboxVars
    SandboxVars = { StyleFramework = { NpcAbilitiesEnabled = false } }
    NA.tick(T.advanceClock(20000))
    check(#castLog == 4, "npc abilities: respects NpcAbilitiesEnabled = false")
    SandboxVars = sbWas
end

local function npcAbilities(T)
    local check = T.check
    local SFApi = require "StyleFramework/SF_NpcAbilities"
    local NA = SFApi._NpcAbilities
    NA.reset()

    local castLog = {}
    registerNpcAbilities(SFApi, castLog)
    local npc, foe, mockBodies = mockNpcKind(SFApi)

    local known = SFApi.getNpcAbilities(npc)
    check(#known == 2,
        "npc abilities: combines standalone chance and archetype kit deterministically (" .. #known .. ")")
    local known2 = SFApi.getNpcAbilities(npc)
    check(known[1] == known2[1] and known[2] == known2[2], "npc abilities: loadout is deterministic across calls")

    -- Brain tick fires offense ability at hostile target (and sets heavy mode).
    local wasClearLine = SFApi.clearLine
    SFApi.clearLine = function() return true end
    local wasForEachBody = SFApi.forEachBody
    SFApi.forEachBody = function(fn)
        for _, b in ipairs(mockBodies) do fn(b) end
    end

    npcBrainTick(T, NA, castLog, npc, foe)

    SFApi.clearLine = wasClearLine
    SFApi.forEachBody = wasForEachBody
    NA.reset()
end

return function(T)
    assert(type(T.advanceClock) == "function" and type(T.now) == "function",
        "test_11_sneak: T.advanceClock / T.now missing")
    sneakToggle(T.check, T.SF, T.Player)
    cancelledCooldown(T.check, T.SF, T.Player)
    fastTravel(T)
    npcAbilities(T)
end
