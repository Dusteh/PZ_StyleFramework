-- Style Framework's NPC probe: dev kit and in-game tests (dev kit only, never published). Single player, -debug.
--
-- In the debug Lua console:
--   NPCProbe.run()            every test whose NPC mod is loaded (about 2 minutes; stand still in the open, away from
--                             zombies: the EoH tests spawn a hostile NPC beside you and let it hit you)
--   NPCProbe.run("eoh")       tests whose name contains the text
--   NPCProbe.list()           the tests
--   NPCProbe.spawn(kind)      just spawn an NPC beside you: "eoh_melee", "eoh_ranged", "alife" (hostile)
--   NPCProbe.cleanup()        remove the NPCs the kit spawned
-- Results: the console ("[NPCProbe] result ..."), a halo over you, and Zomboid/Lua/NPCProbeResults.log.
--
-- Each test drives one damage path the way its NPC mod does, then checks the player was hurt with blocking off and
-- unhurt with it on (SF_NpcProbe.lua's per-path switches):
--   hit_*        the game's IsoGameCharacter.Hit called from Lua, as Knoxbound Survivors calls it (and the game's
--                own attacks): OnWeaponHitCharacter (+ avoidDamage); and that any Hook.WeaponHitCharacter cancels
--                every hit (the hook is removed again after)
--   alife_*      Project A-Life's own ProjectALife.Wounds.damagePlayer (BodyDamage.DamageFromWeapon from Lua)
--   bandits_*    Bandits' own PlayerDamageModel.BulletHit / MeleeHit, landing through its PlayerDamage command
--   eoh_live_*   a real hostile Echoes of Humanity NPC (melee, then a gunman) attacking you through EoH's Java:
--                whether OnWeaponHitCharacter runs before the damage (late=false), and whether blocking holds
--                (EoH's "ranged" NPC may still fight hand to hand: the note says which weapon hit)
--   alife_live   (only by name: NPCProbe.run("alife_live")) a real hostile A-Life NPC attacking you
-- The player is healed after every test.
-- The runner and the console commands: SF_NpcProbeRunner.lua (R.spawned: bodies the kit spawned, for cleanup).
require "StyleFramework/SF_NpcProbe"
require "StyleFramework/SF_NpcProbeRunner"
local P = NPCProbe
local R = P.runner
local log, try = P.log, P.try
local ABORT, SKIP, say = R.ABORT, R.SKIP, R.say

-- The player's hurt state: health, and how many parts carry a wound.
local WOUND_CHECKS = { "bleeding", "haveBullet", "isCut", "scratched", "isDeepWounded", "bitten" }
local function hurtState(p)
    local bd = p:getBodyDamage()
    local wounds = 0
    local parts = bd:getBodyParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        for _, name in ipairs(WOUND_CHECKS) do
            if try(part, name) == true then
                wounds = wounds + 1
                break
            end
        end
    end
    return { health = bd:getOverallBodyHealth(), wounds = wounds }
end

local function heal(p)
    try(p:getBodyDamage(), "RestoreToFullHealth")
    p:setAvoidDamage(false)
end

-- The test context.
local function context(test)
    local t = { player = getPlayer(), failures = {}, notes = {}, undo = {} }

    function t.cleanup(fn) table.insert(t.undo, 1, fn) end
    function t.ok(cond, msg)
        if not cond then t.failures[#t.failures + 1] = msg end
        return cond and true or false
    end
    function t.note(text) t.notes[#t.notes + 1] = text end
    -- These end the test by yielding to the runner: an error inside a coroutine can't be resumed or reported.
    function t.need(cond, msg)
        if not t.ok(cond, msg) then coroutine.yield(ABORT) end
    end
    function t.skip(reason)
        t.skipped = reason
        coroutine.yield(SKIP)
    end
    function t.wait(ms)
        local untilMs = getTimestampMs() + ms
        coroutine.yield(function() return getTimestampMs() >= untilMs end)
    end
    function t.waitFor(fn, ms)
        local untilMs = getTimestampMs() + (ms or 10000)
        local met = false
        coroutine.yield(function()
            met = fn() and true or false
            return met or getTimestampMs() >= untilMs
        end)
        return met
    end
    -- Heals, clears blocking and the counters: a clean start for one phase.
    function t.fresh(blockPath)
        heal(t.player)
        P.blockPaths = {}
        if blockPath then P.blockPaths[blockPath] = true end
        P.seen, P.last = {}, {}
        return hurtState(t.player)
    end
    function t.hurt(since)
        local now = hurtState(t.player)
        return now.health < since.health - 0.01 or now.wounds > since.wounds
    end
    function t.zombie(dx, dy)
        local p = t.player
        local x, y = math.floor(p:getX() + dx), math.floor(p:getY() + dy)
        local list = addZombiesInOutfit(x, y, p:getZ(), 1, "Generic01", 50)
        local zombie = list and list:size() > 0 and list:get(0) or nil
        t.need(zombie ~= nil, "couldn't spawn a stand-in attacker")
        zombie:setUseless(true)
        t.cleanup(function()
            zombie:removeFromWorld()
            zombie:removeFromSquare()
        end)
        return zombie
    end
    function t.item(fullType)
        local item = instanceItem(fullType)
        t.need(item ~= nil, "couldn't make " .. fullType)
        return item
    end
    t.cleanup(function()
        P.blockPaths = {}
        heal(t.player)
    end)
    return t
end

-- Tests ---------------------------------------------------------------------------------------------------------

local tests = R.tests
local function test(name, available, fn, byNameOnly)
    tests[#tests + 1] = { name = name, available = available, fn = fn, byNameOnly = byNameOnly }
end

local function always() return true end
local function hasALife() return ProjectALife and ProjectALife.Wounds and ProjectALife.Wounds.damagePlayer end
local function hasBandits() return PlayerDamageModel and PlayerDamageModel.BulletHit end
local function hasEoH() return EchoesOfHumanity and EchoesOfHumanity.NPC and EchoesOfHumanity.NPC.spawnDefinition end

-- The game's Hit, called from Lua the way Knoxbound Survivors calls it.
local function knoxboundHit(t, attacker, weapon)
    t.player:setAvoidDamage(false)
    t.player:Hit(weapon, attacker, 1.5, false, 1.0, false)
end

test("hit_event", always, function(t)
    local z, axe = t.zombie(1, 0), t.item("Base.Axe")
    local base = t.fresh()
    knoxboundHit(t, z, axe)
    t.wait(300)
    t.need(t.ok((P.seen.event or 0) >= 1, "OnWeaponHitCharacter didn't fire"), "no event")
    t.ok(P.last.event.late == false, "the event ran after the damage (late)")
    t.ok(t.hurt(base), "unblocked, the hit didn't hurt (the test's own hit is too weak?)")
    base = t.fresh("event")
    knoxboundHit(t, z, axe)
    t.wait(300)
    t.ok((P.seen.event or 0) >= 1, "blocked run: no event")
    t.ok(not t.hurt(base), "avoidDamage set in OnWeaponHitCharacter didn't stop the hit")
end)

-- Documents a trap: a hook on Hook.WeaponHitCharacter that returns false (meaning "not handled") still cancels the
-- hit, because the game ignores hooks' return values. The bridge must never register this hook.
test("hit_hook_cancels_all", always, function(t)
    local z, axe = t.zombie(1, 0), t.item("Base.Axe")
    P.useHook()
    t.cleanup(P.dropHook)
    local base = t.fresh()
    knoxboundHit(t, z, axe)
    t.wait(300)
    t.ok((P.seen.hook or 0) >= 1, "Hook.WeaponHitCharacter didn't run")
    local cancelled = not t.hurt(base)
    t.note("a hook returning false " .. (cancelled and "still cancelled the hit" or "let the hit through"))
    t.ok(cancelled, "expected the hook to cancel the hit whatever it returned (the game's behaviour has changed?)")
    P.dropHook()
    base = t.fresh()
    knoxboundHit(t, z, axe)
    t.wait(300)
    t.ok(t.hurt(base), "with the hook removed, hits still don't land")
end)

test("alife_wounds", hasALife, function(t)
    local gun = t.item("Base.Pistol")
    local bd = t.player:getBodyDamage()
    local base = t.fresh()
    ProjectALife.Wounds.damagePlayer(bd, gun, -1)
    t.wait(200)
    t.need(t.ok((P.seen.dfw or 0) >= 1, "the DamageFromWeapon replacement didn't see A-Life's call"), "not reached")
    t.ok(t.hurt(base), "unblocked, A-Life's wound didn't hurt")
    base = t.fresh("dfw")
    ProjectALife.Wounds.damagePlayer(bd, gun, -1)
    t.wait(200)
    t.ok((P.seen.dfw or 0) >= 1, "blocked run: not seen")
    t.ok(not t.hurt(base), "skipping DamageFromWeapon didn't stop A-Life's wound (its fallback landed?)")
end)

test("bandits_bullet", hasBandits, function(t)
    local z, gun = t.zombie(4, 0), t.item("Base.Pistol")
    -- A bullet can glance off clothing or only scratch (Bandits' own rolls): up to 5 tries to see one land.
    local landed = false
    for _ = 1, 5 do
        local base = t.fresh()
        PlayerDamageModel.BulletHit(z, gun, t.player)
        t.wait(400)
        if t.hurt(base) then landed = true break end
    end
    t.need(t.ok((P.seen.bandits or 0) >= 1, "Bandits' PlayerDamage command wasn't seen"), "not reached")
    t.ok(landed, "unblocked, no Bandits bullet hurt in 5 tries")
    for _ = 1, 5 do
        local base = t.fresh("bandits")
        PlayerDamageModel.BulletHit(z, gun, t.player)
        t.wait(400)
        t.ok(not t.hurt(base), "skipping Bandits' PlayerDamage command didn't stop a bullet")
    end
end)

test("bandits_melee", hasBandits, function(t)
    local z, axe = t.zombie(1, 0), t.item("Base.Axe")
    local landed = false
    for _ = 1, 5 do
        local base = t.fresh()
        PlayerDamageModel.MeleeHit(z, t.player, axe)
        t.wait(400)
        if t.hurt(base) then landed = true break end
    end
    t.need(t.ok((P.seen.bandits or 0) >= 1, "Bandits' PlayerDamage command wasn't seen"), "not reached")
    t.ok(landed, "unblocked, no Bandits blow hurt in 5 tries")
    local base = t.fresh("bandits")
    PlayerDamageModel.MeleeHit(z, t.player, axe)
    t.wait(400)
    t.ok(not t.hurt(base), "skipping Bandits' PlayerDamage command didn't stop a blow")
end)

-- Live NPCs ----------------------------------------------------------------------------------------------------

-- The IsoSurvivor / NPC bodies within r tiles of a point.
local function bodiesNear(x, y, z, r, kind)
    local found = {}
    local cell = getCell()
    for sx = math.floor(x) - r, math.floor(x) + r do
        for sy = math.floor(y) - r, math.floor(y) + r do
            local sq = cell:getGridSquare(sx, sy, z)
            local list = sq and sq:getMovingObjects()
            if list then
                for i = 0, list:size() - 1 do
                    local o = list:get(i)
                    if instanceof(o, kind) and not (instanceof(o, "IsoPlayer") and o:isLocalPlayer()) then
                        found[#found + 1] = o
                    end
                end
            end
        end
    end
    return found
end

local EOH_DEFS = {
    eoh_melee = { id = "npcprobe.eoh.melee", displayName = "Probe Raider", role = "RAIDER",
        factionId = "echoesofhumanity.hostile",
        loadout = { { itemType = "Base.Axe", purpose = "MELEE_FALLBACK", quantity = 1 } }, distance = 2 },
    eoh_ranged = { id = "npcprobe.eoh.ranged", displayName = "Probe Gunman", role = "RAIDER",
        factionId = "echoesofhumanity.hostile",
        loadout = { { itemType = "Base.Pistol", purpose = "PRIMARY_WEAPON", quantity = 1 },
            { itemType = "Base.Bullets9mm", purpose = "PRIMARY_AMMO", quantity = 60 } }, distance = 6 },
}
local registered = {}

-- Spawns an EoH NPC of a kind beside the player; returns a function that yields its body once EoH builds it.
local function spawnEoH(kind)
    local def, api, p = EOH_DEFS[kind], EchoesOfHumanity.NPC, getPlayer()
    if not registered[kind] then
        local r = api.registerDefinition({ id = def.id, displayName = def.displayName, role = def.role,
            factionId = def.factionId, loadout = def.loadout })
        local reason = r and r.reason
        if not (r and (r.accepted or reason == "duplicate_definition_id")) then
            return nil, "EoH refused the definition: " .. tostring(reason)
        end
        registered[kind] = true
    end
    local x, y, z = p:getX() + def.distance, p:getY(), p:getZ()
    local before = {}
    for _, b in ipairs(bodiesNear(x, y, z, 6, "IsoSurvivor")) do before[b] = true end
    local r = api.spawnDefinition({ definitionId = def.id, x = x, y = y, z = z, displayName = def.displayName })
    if not r or not r.accepted then
        return nil, "EoH refused the spawn: " .. tostring(r and r.reason)
    end
    log("spawned", { kind = kind, eohId = r.id })
    return function()
        for _, b in ipairs(bodiesNear(x, y, z, 6, "IsoSurvivor")) do
            if not before[b] then
                R.spawned[#R.spawned + 1] = b
                return b
            end
        end
    end
end

-- Kills a body the kit spawned. (Removing it from the world doesn't stick: EoH puts its NPCs' bodies back.)
local function removeBody(b)
    if b and not b:isDead() then
        try(b, "setGodMod", false)
        try(b, "setInvincible", false)
        b:setHealth(0)
        b:Kill(getPlayer())
    end
end

-- Kills every EoH NPC within r tiles of the player (the kit's, and any others: dev only).
function P.killNear(r)
    local p = getPlayer()
    local n = 0
    for _, b in ipairs(bodiesNear(p:getX(), p:getY(), p:getZ(), r or 10, "IsoSurvivor")) do
        removeBody(b)
        n = n + 1
    end
    say("NPCProbe: killed " .. n .. " EoH NPCs")
end

-- One live phase: waits for npc's next hit on the player (an OnWeaponHitCharacter with npc as attacker), then
-- whether it hurt. Returns the event's details, or nil if npc didn't hit in time.
local function nextHitBy(t, npc, base, timeoutMs)
    local before = P.seen.event or 0
    local hit = t.waitFor(function()
        return (P.seen.event or 0) > before and P.last.event and P.last.event.attackerObj == npc
    end, timeoutMs)
    if not hit then return nil end
    local info = P.last.event
    t.wait(500)
    info.hurt = t.hurt(base)
    return info
end

local function liveEoH(kind)
    return function(t)
        local find, why = spawnEoH(kind)
        t.need(find ~= nil, why)
        local npc = nil
        t.waitFor(function() npc = find() return npc ~= nil end, 15000)
        t.need(npc ~= nil, "EoH's NPC didn't appear within 15 s")
        t.cleanup(function() removeBody(npc) end)
        -- Unblocked: does Lua see the hit before the damage?
        local base = t.fresh()
        local info = nextHitBy(t, npc, base, 45000)
        t.need(info ~= nil, "the NPC didn't hit you within 45 s (did it see you? is the path clear?)")
        t.note("weapon=" .. tostring(info.weapon) .. " late=" .. tostring(info.late) .. " hurt=" .. tostring(info.hurt))
        t.ok(info.late == false, "OnWeaponHitCharacter ran after the damage (late): EoH's hit isn't on the main thread")
        t.ok(info.hurt, "unblocked, its hit didn't hurt (a miss? the note says)")
        -- Blocked through the event.
        base = t.fresh("event")
        info = nextHitBy(t, npc, base, 45000)
        t.need(info ~= nil, "blocked run: the NPC didn't hit again within 45 s")
        t.ok(not info.hurt, "avoidDamage in OnWeaponHitCharacter didn't stop EoH's hit")
    end
end

test("eoh_live_melee", hasEoH, liveEoH("eoh_melee"))
test("eoh_live_ranged", hasEoH, liveEoH("eoh_ranged"))

local function spawnALife()
    local S = ProjectALife and ProjectALife.DebugService
    if type(S) ~= "table" or type(S.rawSpawn) ~= "function" then return nil, "A-Life's DebugService isn't loaded" end
    local p = getPlayer()
    local ok, ids = pcall(S.hostileProfileIds, 1, getTimestampMs(), nil, true, nil, 1)
    local profile = ok and type(ids) == "table" and ids[1] or nil
    if not profile then return nil, "no hostile A-Life profile" end
    local r = S.rawSpawn(p, { profileIds = { profile }, count = 1, x = math.floor(p:getX() + 6),
        y = math.floor(p:getY()), z = math.floor(p:getZ()), mode = "hunt", radius = 12, playerStance = "hostile",
        explicit = true, requestId = "npcprobe-" .. getTimestampMs() }, true)
    if type(r) ~= "table" or not r.ok then
        return nil, "A-Life refused: " .. tostring(type(r) == "table" and r.reason or r)
    end
    log("spawned", { kind = "alife", profile = profile, group = r.groupId })
    return r
end

test("alife_live", hasALife, function(t)
    local r, why = spawnALife()
    t.need(r ~= nil, why)
    local base = t.fresh()
    t.need(t.waitFor(function() return (P.seen.dfw or 0) > 0 end, 60000),
        "no A-Life wound on you within 60 s (it may not have engaged)")
    t.wait(500)
    t.note("dfw weapon=" .. tostring(P.last.dfw.weapon))
    t.ok(t.hurt(base), "unblocked, A-Life's wound didn't hurt")
    base = t.fresh("dfw")
    t.need(t.waitFor(function() return (P.seen.dfw or 0) > 0 end, 60000), "blocked run: no second wound within 60 s")
    t.wait(500)
    t.ok(not t.hurt(base), "skipping DamageFromWeapon didn't stop A-Life's live hit")
    t.note("remove the A-Life NPC with NPCProbe.cleanup() or A-Life's own tools")
end, true)

-- What SF_NpcProbeRunner.lua's run / spawn / cleanup use.
R.kit = { context = context, spawnALife = spawnALife, spawnEoH = spawnEoH, eohKinds = EOH_DEFS, hasEoH = hasEoH,
    removeBody = removeBody }
