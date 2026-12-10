-- Moved from tests/offline.lua: the end of "Kahlua differences the stubs can't reproduce" (Photon Sword's style) and
-- the top of "Combat: hit guards, NPC kinds, ..."; run (sorted) before test_08_combat_guards.lua, which gets the
-- bodies and stubs as T.combat. Stubs isClient, isServer, instanceof and the 5 Bandits globals, put back at the end
-- (also on error). As inline, print and ZombRandFloat stay stubbed afterwards.

-- Runs body(c), then restore(), rethrowing any error once the globals are back.
local function guarded(body, c, restore)
    local ok, err = pcall(body, c)
    restore()
    if not ok then error(err, 0) end
end

-- Photon Sword's style (photon_sword's PS_Style.lua, the framework's first user outside this repo): it registers on
-- the framework and fights an ignited blade in both hands. Skipped when the photon_sword repo isn't beside this one.
local function psLoad(T, psMod)
    local check, SF = T.check, T.SF
    package.path = psMod .. "lua/shared/?.lua;" .. package.path
    PhotonSword = PhotonSword or {}
    package.loaded["PhotonSword/PS_Core"] = true -- the sword's core needs the game; the style needs none of it
    require "PhotonSword/PS_Style"
    local psStyle = SF.getStyle("photonsword")
    -- The clips the chain editor previews its moves by are the clips its nodes play.
    local sfpsNodes = psMod .. "AnimSets/player/melee/2handed/"
    local clipsMatch = 0
    for move, clip in pairs(psStyle.attacks.clips) do
        local f = io.open(sfpsNodes .. "PSStyle" .. move:gsub("^%l", string.upper) .. ".xml")
        if f and f:read("*a"):find("<m_AnimName>" .. clip .. "</m_AnimName>", 1, true) then
            clipsMatch = clipsMatch + 1
        end
        if f then f:close() end
    end
    check(clipsMatch == #psStyle.attacks.combo, "photon sword: its attacks.clips are the clips its nodes play (" ..
        clipsMatch .. ")")
    check(psStyle and psStyle.slot == "both", "patch: the photon sword style registers for both hands")
    check(SF.accepts("photonsword", "PhotonSword.PhotonSword") and
        not SF.accepts("photonsword", "PhotonSword.PhotonSwordHilt") and
        not SF.accepts("photonsword", "Base.Katana"),
        "patch: only the ignited blade is accepted, not the hilt or other swords")
    return psStyle
end

local function psSwing(T, p, blade)
    T.SF.attackSwing(p, blade)
    T.advanceClock(100)
    T.SF.attackTick(p)
    T.advanceClock(400)
    T.SF.attackFinished(p, blade)
end

local function psChain(T, psStyle, p, blade, hilt)
    local check, SF = T.check, T.SF
    SF.initVariables(p)
    p:hold(blade, blade)
    p.aiming = true
    SF.update(p)
    SF.attackTick(p)
    check(SF.getActiveStyle(p, "both") == psStyle and p.vars.SFBothStyle == "photonsword",
        "patch: a lit blade in both hands fights with the style")
    check(p.vars.SFMove == "cut1", "patch: aiming readies the chain's first cut")
    psSwing(T, p, blade)
    check(p.vars.SFMove == "cut2", "patch: a swing moves the chain on")
    SF.setHeavyMode(p, true)
    check(p.vars.SFMove == "slam", "patch: heavy on readies the overhead slam")
    psSwing(T, p, blade)
    check(p.vars.SFMove == "cleave", "patch: a heavy swing moves the heavy chain on")
    SF.setHeavyMode(p, false)
    p:hold(hilt, nil)
    SF.update(p)
    SF.attackTick(p)
    check(SF.getActiveStyle(p, "both") == nil and SF.getActiveStyle(p, "primary") == nil and
        p.vars.SFMove == "", "patch: the inert hilt gets no style")
end

local function psPoses(T, psStyle, psMod, p, blade)
    local check, SF = T.check, T.SF
    local pose = SF.getGuardPoseInfo("photonsword.block")
    check(pose and pose.clip == "PSF_Block" and pose.grip == "two",
        "patch: the center block (PSF_Block) is a guard pose")
    for _, kind in ipairs(SF.POSE_KINDS) do
        check(psStyle[kind.field] == nil and SF["get" .. kind.name .. "Pose"](p, blade) == nil,
            "patch: the lit blade is held the game's own way until a pose is picked: " .. kind.name)
    end
    local psNodes = 0
    for _, dir in ipairs({ "idle" }) do
        local f = io.open(psMod .. "AnimSets/player/" .. dir .. "/PSGuardPose.xml")
        local text = f and f:read("*a") or ""
        if f then f:close() end
        if text:find("<m_AnimName>PSF_Block</m_AnimName>", 1, true) and
                text:find("<m_Value>photonsword.block</m_Value>", 1, true) then
            psNodes = psNodes + 1
        end
    end
    check(psNodes == 1, "patch: the block stands, and walking plays the game's walk (" .. psNodes .. " node)")
    for kind, id in pairs({ Rest = "rest", Sneak = "sneak", Walk = "walk", SneakWalk = "sneakwalk" }) do
        SF["set" .. kind .. "Pose"](p, blade, "photonsword." .. id)
        local got = SF["get" .. kind .. "Pose"](p, blade)
        check(got and got.id == "photonsword." .. id and got.grip == "one", "patch: picked, one-handed: " .. id)
    end
    for file, id in pairs({ ["idle/PSRestPose"] = "photonsword.rest", ["idle/PSSneakPose"] = "photonsword.sneak",
            ["movement/PS_walk"] = "photonsword.walk", ["movement/PS_walkSneak"] = "photonsword.sneakwalk",
            ["aim/PSAimPose"] = "photonsword.aim", ["strafe/PSAimPose"] = "photonsword.aim" }) do
        local f = io.open(psMod .. "AnimSets/player/" .. file .. ".xml")
        local text = f and f:read("*a") or ""
        if f then f:close() end
        check(text:find("<m_Value>" .. id .. "</m_Value>", 1, true) ~= nil, "patch: " .. file .. " needs its pick")
        check(file:find("^aim") or file:find("^strafe") or text:find("<m_ConditionPriority>105<", 1, true),
            "patch: " .. file .. " holds through Hardship: Inertia's steps")
    end
    local clipFile = io.open(psMod:gsub("42/media/$", "common/media/") .. "anims_X/PS/PSF_Block.x")
    check(clipFile ~= nil, "patch: Photon Sword ships the PSF_Block clip")
    if clipFile then clipFile:close() end
end

local function photonSword(T)
    local psMod = T.here .. "/../photon_sword/PhotonSword/Contents/mods/PhotonSwordSF/42/media/"
    local psStyleFile = io.open(psMod .. "lua/shared/PhotonSword/PS_Style.lua")
    if psStyleFile then psStyleFile:close() else print("SKIP: Photon Sword's style (../photon_sword not found)") end
    if not psStyleFile then return end
    local psStyle = psLoad(T, psMod)
    local blade = T.Item("PhotonSword.PhotonSword", { weapon = true, twoHand = true,
        categories = { "base:longblade" } })
    local hilt = T.Item("PhotonSword.PhotonSwordHilt", { weapon = true })
    local p = T.Player(9)
    psChain(T, psStyle, p, blade, hilt)
    psPoses(T, psStyle, psMod, p, blade)
    p:hold(nil, nil)
    T.SF.update(p)
end

-- Combat: hit guards, NPC kinds, the catchers and the NPC adapters ------------------------------------------------

local function Body(fields)
    local b = fields or {}
    b.modData = b.modData or {}
    b.vars = b.vars or {}
    function b:getModData() return self.modData end
    function b:isDead() return self.dead == true end
    function b:setAvoidDamage(on) self.avoid = on end
    function b:setAttackedBy(a) self.attackedBy = a end
    function b:Hit(weapon, attacker, damage) self.hits = (self.hits or 0) + 1; self.lastHit = damage end
    function b:isLocalPlayer() return self.localPlayer == true end
    function b:getPlayerNum() return self.num or 0 end
    function b:setVariable(name, value) self.vars[name] = value end
    function b:getVariableBoolean(name) return self.vars[name] == true end
    function b:getHealth() return self.health or 1 end
    function b:getOnlineID() return self.onlineId or 0 end
    return b
end

local function weapon(ranged, pellets)
    return { weapon = true, isRanged = function() return ranged end,
        getProjectileCount = function() return pellets or 1 end }
end

local function combatStubs(c)
    local oldInstanceof = instanceof
    isClient = function() return c.mode == "client" end
    isServer = function() return c.mode == "server" end
    instanceof = function(object, class)
        if type(object) ~= "table" then return false end
        if class == "IsoZombie" then return object.isZombie == true end
        if class == "IsoSurvivor" then return object.isSurvivor == true end
        if class == "IsoPlayer" then return object.isPlayer == true end
        return oldInstanceof(object, class)
    end
    ZombRandFloat = function() return c.roll end
    print = function(line) c.printLines[#c.printLines + 1] = tostring(line) end
end

-- With no guard, nothing is judged. (Powers' own guard, if loaded, steps aside for these tests.)
local function noGuard(c)
    local SF, T = c.SF, c.T
    c.pacifiedGuard = SF._Powers and SF._Powers.pacifiedGuard
    if c.pacifiedGuard then SF.removeHitGuard("sf_pacified") end
    local blockGuard = SF._Block and SF._Block.guardHit -- the guard's block abilities (SF_Block.lua), tested below
    if blockGuard then SF.removeHitGuard("sf_block") end
    T.advanceClock(10000 - T.now())
    local stopped, share = SF.judgeHit({ attacker = c.zombie, target = c.player, weapon = c.axe })
    c.check(stopped == false and share == 0, "combat: with no guard, no hit is stopped")
end

local function hitGuards(c)
    local check, SF, T, seen = c.check, c.SF, c.T, c.seen
    local zombie, player, axe, gun, shotgun = c.zombie, c.player, c.axe, c.gun, c.shotgun
    SF.addHitGuard("test_shield", function(hit)
        seen[#seen + 1] = hit
        if hit.weapon == axe then return true end
        if hit.weapon == shotgun then return 0.4 end
        return nil
    end)
    local stopped = SF.judgeHit({ attacker = zombie, target = player, weapon = axe })
    check(stopped == true and #seen == 1, "combat: a guard that returns true stops the hit")
    check(SF.justStopped(player, 250), "combat: a stopped hit is noted (for muting pain cries)")
    stopped = SF.judgeHit({ attacker = zombie, target = player, weapon = gun })
    check(stopped == true and #seen == 1,
        "combat: the same attacker on the same target within REPEAT_MS gets the same answer")
    T.advanceClock(1000)
    local share
    stopped, share = SF.judgeHit({ attacker = zombie, target = player, weapon = shotgun })
    check(stopped == false and share == 0.4, "combat: a number is the share soaked")
    T.advanceClock(1000)
    SF.addHitGuard("test_broken", function() error("boom") end)
    stopped, share = SF.judgeHit({ attacker = zombie, target = player, weapon = gun })
    check(stopped == false and share == 0, "combat: a failing guard has no say")
    T.advanceClock(1000)
    SF.judgeHit({ attacker = zombie, target = player, weapon = gun })
    local reports = 0
    for _, line in ipairs(c.printLines) do
        if line:find("hit_guard_failed id=test_broken", 1, true) then reports = reports + 1 end
    end
    check(reports == 1, "combat: a failing guard is reported once")
    SF.removeHitGuard("test_broken")
end

-- NPC kinds.
local function npcKinds(c)
    local check, SF, player, zombie, axe = c.check, c.SF, c.player, c.zombie, c.axe
    local knox = Body({ isPlayer = true, modData = { KnoxboundNpc = {} } })
    local survivor = Body({ isSurvivor = true })
    c.knox, c.survivor = knox, survivor
    check(SF.npcKind(knox) == "knoxbound" and SF.npcKind(survivor) == "echoes" and SF.npcKind(player) == nil,
        "combat: the built-in kinds find Knoxbound and Echoes of Humanity NPCs")
    check(SF.isRealPlayer(player) and not SF.isRealPlayer(knox) and not SF.isNpc(zombie),
        "combat: an NPC on a player body isn't a real player; a plain zombie isn't an NPC")
    check(SF.npcKind(Body({ isZombie = true, modData = { brain = {} } })) == nil,
        "combat: the Bandits kind is inert without Bandits")
    -- Knoxbound's bodies come from its Director (they're in neither of the cell's lists).
    local knoxKind = SF._Combat.kinds.knoxbound
    check(knoxKind.present() == false, "combat: Knoxbound isn't present without its Director")
    Knoxbound = { Director = { npcs = { { player = knox }, { player = Body({ isPlayer = true, dead = true }) }, {} } } }
    local knoxBodies = knoxKind.bodies()
    check(knoxKind.present() and #knoxBodies == 1 and knoxBodies[1] == knox,
        "combat: Knoxbound's bodies are its Director's survivors, the living ones")
    Knoxbound = nil
    local ok = pcall(SF.registerNpcKind, "knoxbound", { is = function() return false end })
    check(not ok, "combat: a kind can't be registered twice")
    local custom = Body({ isZombie = true, modData = { TestNpc = true } })
    SF.registerNpcKind("test_npcs", { is = function(cc) return cc:getModData().TestNpc == true end,
        hit = function(npc, attacker, w, damage) npc.ownHit = damage; return true end })
    check(SF.npcKind(custom) == "test_npcs", "combat: other mods register kinds")
    SF.hitNpc(custom, player, axe, 3)
    check(custom.ownHit == 3 and custom.hits == nil, "combat: hitNpc deals a kind's hit its own way")
    SF.hitNpc(zombie, player, axe, 2)
    check(zombie.hits == 1 and zombie.attackedBy == player, "combat: anything else takes the game's Hit")
end

-- Where a hit is settled.
local function hitSides(c)
    local check, Combat, player, zombie, knox, survivor = c.check, c.Combat, c.player, c.zombie, c.knox, c.survivor
    c.mode = "single"
    check(Combat.side(zombie, player) == true, "combat: single player settles every hit")
    c.mode = "server"
    check(Combat.side(knox, player) == true and Combat.side(player, zombie) == nil,
        "combat: the server settles hits on players, not players' hits on zombies")
    check(Combat.side(player, survivor) == true, "combat: the server settles players' hits on serverHits NPCs")
    c.mode = "client"
    check(Combat.side(knox, player) == false, "combat: a client views an NPC's hit at its own player")
    c.other = Body({ isPlayer = true })
    check(Combat.side(c.other, player) == nil, "combat: a client leaves another player's hit to the server")
    check(Combat.side(player, zombie) == true and Combat.side(player, survivor) == nil,
        "combat: a client settles its player's hits on zombies, but not on serverHits NPCs")
    c.mode = "single"
end

-- OnWeaponHitCharacter.
local function weaponHitEvent(c)
    local check, T, player, zombie, seen = c.check, c.T, c.player, c.zombie, c.seen
    T.advanceClock(1000)
    player.avoid = nil
    T.fire("OnWeaponHitCharacter", zombie, player, c.axe, 5)
    check(player.avoid == true, "combat: a stopped hit sets avoidDamage")
    T.advanceClock(1000)
    player.avoid = nil
    c.roll = 0.3
    T.fire("OnWeaponHitCharacter", zombie, player, c.shotgun, 5)
    check(player.avoid == true, "combat: a soaked pellet is stopped with the share's chance (roll under)")
    T.advanceClock(1000)
    player.avoid = nil
    c.roll = 0.9
    T.fire("OnWeaponHitCharacter", zombie, player, c.shotgun, 5)
    check(player.avoid == nil, "combat: ... and lands with a roll over")
    check(seen[#seen].source == "hit" and seen[#seen].spread == true and seen[#seen].authority == true,
        "combat: the guard sees the source, the spread and the authority")
end

-- DamageFromWeapon, replaced for Lua callers.
local function wounds(c)
    local check, T, player, seen = c.check, c.T, c.player, c.seen
    local parts = { { health = 100 } }
    for _, part in ipairs(parts) do
        function part:getHealth() return self.health end
        function part:AddHealth(v) self.health = self.health + v end
    end
    function player:getBodyDamage()
        return { getBodyParts = function()
            return { size = function() return #parts end, get = function(_, i) return parts[i + 1] end }
        end }
    end
    local methods = {}
    methods.DamageFromWeapon = function(body, w, part) parts[1].health = parts[1].health - 10 end
    BodyDamage = { class = "BodyDamageClass" }
    __classmetatables = { BodyDamageClass = { __index = methods } }
    check(c.Combat.installWounds() and c.Combat.installWounds(), "combat: DamageFromWeapon is replaced (twice is safe)")
    local body = { getParentChar = function() return player end }
    T.advanceClock(1000)
    methods.DamageFromWeapon(body, c.axe, 0)
    check(parts[1].health == 100 and seen[#seen].source == "wounds", "combat: a stopped wound deals nothing")
    T.advanceClock(1000)
    c.SF.withAttacker(c.zombie, function() methods.DamageFromWeapon(body, c.shotgun, 0) end)
    check(math.abs(parts[1].health - 94) < 0.001 and seen[#seen].attacker == c.zombie,
        "combat: a soaked wound gives back its share, and withAttacker names the attacker")
    T.advanceClock(1000)
    methods.DamageFromWeapon(body, c.gun, 0)
    check(math.abs(parts[1].health - 84) < 0.001, "combat: a wound no guard stops lands")
end

-- Bandits' client hits.
local function banditsClient(c)
    local calls = c.calls
    BanditUtils = { GetCharacterID = function() return 7 end }
    BanditCompatibility = { PlayerVoiceSound = function() calls[#calls + 1] = "voice"
        end,
        Splash = function() calls[#calls + 1] = "splash"
        end }
    PlayerDamageModel = {
        BulletHit = function(shooter, item, p) calls[#calls + 1] = "bullet"
        end,
        MeleeHit = function(shooter, p, item) calls[#calls + 1] = "melee"
        end,
        BareHandHit = function(shooter, p) calls[#calls + 1] = "fist"
        end,
    }
    c.Combat.installNpcMods()
    c.bandit = Body({ isZombie = true, modData = { brain = {} } })
    c.check(c.SF.npcKind(c.bandit) == "bandits", "combat: the Bandits kind finds a bandit once Bandits is loaded")
end

-- Healing a bandit: its body's health, up to its brain's full health; every client sets it (Bandits' own sync
-- only ever lowers it).
local function npcHeal(c)
    local check, SF, bandit = c.check, c.SF, c.bandit
    bandit.modData.brain.health = 2
    bandit.health = 1
    function bandit:setHealth(h) self.health = h end
    local healedOk, healedResult = SF.healNpc(bandit, 0.25)
    check(healedOk and math.abs(bandit.health - 1.5) < 1e-9 and healedResult.h == bandit.health,
        "npcs: a bandit heals a share of its full health")
    bandit.health = 1
    SF.showNpcHeal(bandit, healedResult)
    check(math.abs(bandit.health - 1.5) < 1e-9, "npcs: ... and each client sets it")
    SF.showNpcHeal(bandit, { h = 0.5 })
    check(math.abs(bandit.health - 1.5) < 1e-9, "npcs: ... never lowering it")
    bandit.health = 2
    local fullOk, fullWhy = SF.healNpc(bandit, 0.25)
    check(not fullOk and fullWhy == "not_needed", "npcs: a bandit at full health needs nothing")
    check(select(2, SF.healNpc(c.knox, 0.25)) == "no_heal", "npcs: a kind without a heal heals like a player")
end

-- Damaging: a bandit by a share of its full health, every client lowering it, killed at none left.
local function npcDamage(c)
    local check, SF, bandit, player = c.check, c.SF, c.bandit, c.player
    bandit.health = 2
    function bandit:Kill(by) self.dead, self.killedBy = true, by end
    local hitOk, hitResult = SF.damageNpc(bandit, player, 0.25)
    check(hitOk and math.abs(bandit.health - 1.5) < 1e-9 and hitResult.h == 1.5 and bandit.attackedBy == player,
        "npcs: a bandit loses a share of its full health, and knows who hit it")
    bandit.health = 2
    SF.showNpcDamage(bandit, hitResult)
    check(math.abs(bandit.health - 1.5) < 1e-9, "npcs: ... every client lowers it")
    bandit.health = 0.3
    SF.damageNpc(bandit, player, 0.25)
    check(bandit.dead and bandit.killedBy == player, "npcs: ... and none left kills it, the attacker's kill")
    bandit.dead, bandit.killedBy = nil, nil
    -- NPC Damage from Players scales a real player's share (and only theirs).
    SandboxVars = SandboxVars or {}
    local pageWas = SandboxVars.StyleFramework
    SandboxVars.StyleFramework = { NpcDamageFromPlayers = 50 }
    check(SF.npcDamageScale(player) == 0.5 and SF.npcDamageScale(bandit) == 1 and SF.npcDamageScale(nil) == 1,
        "npcs: NPC Damage from Players scales real players' damage only")
    bandit.health = 2
    SF.damageNpc(bandit, player, 0.25)
    check(math.abs(bandit.health - 1.75) < 1e-9, "npcs: ... at 50% a quarter share takes an eighth")
    SandboxVars.StyleFramework = { NpcDamageFromPlayers = 0 }
    bandit.health = 2
    SF.damageNpc(bandit, player, 0.25)
    check(bandit.health == 2, "npcs: ... and at 0 players leave NPCs unhurt")
    SandboxVars.StyleFramework = pageWas
end

-- A kind without a damage hook is hurt through its body damage, as a player is.
local function npcBodyDamage(c)
    local check, SF, knox, player = c.check, c.SF, c.knox, c.player
    local general = 100
    function knox:getBodyDamage()
        return { ReduceGeneralHealth = function(_, v) general = general - v end,
            getOverallBodyHealth = function() return general end }
    end
    function knox:Kill(by) self.dead = by end
    local bodyOk = SF.damageNpc(knox, player, 0.2)
    check(bodyOk and math.abs(general - 80) < 1e-9 and not knox.dead, "npcs: a body-damage NPC loses 20 general health")
    general = 10
    SF.damageNpc(knox, player, 0.2)
    check(knox.dead == player, "npcs: ... and dies at none left")
    knox.dead, knox.getBodyDamage = nil, nil
    check(select(2, SF.damageNpc(c.zombie, player, 0.2)) == "not_npc", "npcs: a plain zombie isn't an NPC to damage")
end

-- With nobody under it, the aim point is the cursor read at the aim height (the reticle's ground circle).
local function aimPoint(c, player)
    local readAt
    ISCoordConversion.ToWorld = function(_, _, z) readAt = z return 3, 4 end
    local aimingWas, joyWas, originWas = player.isAiming, player.getJoypadBind, player.getAimOriginPosZ
    function player:isAiming() return true end
    function player:getJoypadBind() return -1 end
    function player:getAimOriginPosZ() return 0.45 end
    local SFA = require "StyleFramework/SF_Abilities"
    local aimUnder = SFA.characterUnderCursor
    SFA.characterUnderCursor = function() return nil end
    local at = SFA.abilityAimPoint(player, 10)
    c.check(at.aimed and at.x == 3 and at.y == 4 and readAt == 0.45, "abilities: the cursor is read at the aim height ("
        .. tostring(readAt) .. ")")
    SFA.characterUnderCursor = aimUnder
    player.isAiming, player.getJoypadBind, player.getAimOriginPosZ = aimingWas, joyWas, originWas
end

-- The character under the cursor: found by its feet at any height the cursor is read at, not just the floor.
local function underCursor(c)
    local check, SF, player = c.check, c.SF, c.player
    local cursorWas, mxWas, myWas, atWas = ISCoordConversion, getMouseXScaled, getMouseYScaled, SF.characterAt
    getMouseXScaled, getMouseYScaled = function() return 0 end, function() return 0 end
    ISCoordConversion = { ToWorld = function(_, _, z) return 20 - z * 5, 20 - z * 5 end } -- higher: further up-screen
    local chest = Body({ isZombie = true })
    function chest:getX() return 18.5 end
    function chest:getY() return 18.5 end
    SF.characterAt = function(x, y, z, radius, wants)
        local d = math.sqrt((x - 18.5) ^ 2 + (y - 18.5) ^ 2)
        if d <= radius and wants(chest) then return chest end
    end
    local playerZ = player.getZ
    function player:getZ() return 0 end
    check(SF.characterUnderCursor(player) == chest, "npcs: a character whose chest is under the cursor is found")
    check(SF.characterUnderCursor(player, function() return false end) == nil, "npcs: ... unless wants says no")
    aimPoint(c, player)
    ISCoordConversion, getMouseXScaled, getMouseYScaled, SF.characterAt = cursorWas, mxWas, myWas, atWas
    player.getZ = playerZ
end

-- Effects carry an NPC by its stable id; then the bandits' blows meet the guard.
local function banditBlows(c)
    local check, T, seen, calls, bandit, player = c.check, c.T, c.seen, c.calls, c.bandit, c.player
    local Effects = c.SF._Effects
    check(Effects.clean({ effect = "sft:burn", kind = "npc", target = -1, npc = "abc", x = 1, y = 1, z = 0, data = {} })
        .npc == "abc", "effects: an NPC target travels by its NPC id")
    check(Effects.clean({ effect = "sft:burn", kind = "npc", target = -1, x = 1, y = 1, z = 0, data = {} }) == nil,
        "effects: ... and isn't taken without one")
    T.advanceClock(1000)
    PlayerDamageModel.MeleeHit(bandit, player, c.axe)
    BanditCompatibility.PlayerVoiceSound(player)
    check(#calls == 0 and seen[#seen].source == "bandits",
        "combat: a stopped bandit blow lands nothing, and its cry is muted")
    T.advanceClock(1000)
    PlayerDamageModel.BulletHit(bandit, c.gun, player)
    BanditCompatibility.PlayerVoiceSound(player)
    check(calls[1] == "bullet" and calls[2] == "voice", "combat: an unstopped bandit shot lands, with its cry")
    T.advanceClock(1000)
    PlayerDamageModel.BareHandHit(bandit, player)
    check(calls[3] == "fist" and seen[#seen].weapon == nil, "combat: bare-hand punches reach the guards with no weapon")
    c.SF.removeHitGuard("test_shield")
    T.advanceClock(1000)
    PlayerDamageModel.MeleeHit(bandit, player, c.axe)
    check(calls[4] == "melee", "combat: with the guard removed, blows land")
    if c.pacifiedGuard then c.SF.addHitGuard("sf_pacified", c.pacifiedGuard) end
end

-- The NPC layer and the guard go on in tests/test_08_combat_guards.lua (it puts these stubs back while it runs).
local function handOff(c)
    c.T.combat = { Body = Body, player = c.player, other = c.other, bandit = c.bandit,
        setMode = function(m) c.mode = m end,
        stubs = { isClient = isClient, isServer = isServer, instanceof = instanceof },
        globals = { BanditUtils = BanditUtils, BanditCompatibility = BanditCompatibility,
            PlayerDamageModel = PlayerDamageModel, BodyDamage = BodyDamage, __classmetatables = __classmetatables } }
end

local function combat(c)
    combatStubs(c)
    require "StyleFramework/SF_Combat"
    require "StyleFramework/SF_NpcMods"
    c.Combat = c.SF._Combat
    c.player = Body({ isPlayer = true, localPlayer = true })
    c.zombie = Body({ isZombie = true })
    c.axe, c.gun, c.shotgun = weapon(false), weapon(true), weapon(true, 6)
    for _, scenario in ipairs({ noGuard, hitGuards, npcKinds, hitSides, weaponHitEvent, wounds, banditsClient,
        npcHeal, npcDamage, npcBodyDamage, underCursor, banditBlows, handOff }) do
        scenario(c)
    end
end

return function(T)
    for _, name in ipairs({ "check", "fire", "Player", "Item", "now", "advanceClock" }) do
        assert(type(T[name]) == "function", "T." .. name .. " is missing")
    end
    assert(type(T.SF) == "table" and type(T.here) == "string", "T.SF / T.here are missing")
    photonSword(T)
    local wasClient, wasServer, oldInstanceof = isClient, isServer, instanceof
    local c = { T = T, check = T.check, SF = T.SF, mode = "single", roll = 0, printLines = {}, seen = {}, calls = {} }
    guarded(combat, c, function()
        isClient, isServer, instanceof = wasClient, wasServer, oldInstanceof
        BanditUtils, BanditCompatibility, PlayerDamageModel, BodyDamage, __classmetatables = nil, nil, nil, nil, nil
    end)
end
