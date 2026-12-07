-- Style Framework's NPC probe (dev kit only: deploy.sh copies it in, releases leave it out; it was the separate NPC
-- Bridge probe until 2026-11-26). Logs every way a player gets hurt that Style Framework's NPC adapters
-- (SF_NpcMods.lua) catch, so they rest on what the game does rather than on reading bytecode:
--
--   hit_event      OnWeaponHitCharacter (fired inside IsoGameCharacter.Hit, before damage). late=true means the
--                  player's health had already dropped when it ran: the event was queued (fired off the main thread).
--   hit_hook       Hook.WeaponHitCharacter inside Hit (only while the hook test runs: any hook cancels every hit).
--   dfw            BodyDamage.DamageFromWeapon, called from Lua (A-Life), through a __classmetatables replacement.
--   raw            Lua calls to the raw wound methods (health, bullets, cuts, scratches) on a player's body.
--   bandits_cmd    Bandits' server command Commands/PlayerDamage; bandits_client: its client-side hit functions.
--   get_damage     OnPlayerGetDamage (the game's report of damage to a player, by type).
--   health         a local player's health dropped since the last tick (every hurt, whoever caused it).
--
-- Automated tests and NPC spawning: SF_NpcProbeTest.lua (NPCProbe.run()). It sees each path beside Style Framework's
-- own catchers, which run whatever the probe does; its blocking switches are its own.
-- Blocking test, from the debug Lua console:  NPCProbe.block = true   (and false to stop)
--   hit_event  sets avoidDamage on the player;  dfw and bandits_cmd skip the call.
-- Health: NPCProbe.health() logs how each nearby NPC's mod keeps its health and wounds (health_npc lines), for
--   Style Framework's NPC heals (SF.healNpc): run it on a hurt NPC, heal it (Awakened's Mend, aim held), run it again.
-- Lock-ups: NPCProbe.stuck() during one names the NPC mod whose NPCs move without getting anywhere (stuck_npc lines).
-- Every line is "[NPCProbe] <event> key=value ...", in ~/Zomboid/console.txt.
NPCProbe = NPCProbe or { block = false }
local P = NPCProbe
-- Per-path blocking (the tests set these; NPCProbe.block blocks every path): event, hook, dfw, bandits.
P.blockPaths = P.blockPaths or {}
-- What each path has seen: P.seen[path] counts, P.last[path] the last call's details.
P.seen, P.last = P.seen or {}, P.last or {}

local function blocked(path)
    return P.block == true or P.blockPaths[path] == true
end

local function record(path, info)
    P.seen[path] = (P.seen[path] or 0) + 1
    P.last[path] = info
end
P.record = record

local function value(v)
    local s = tostring(v)
    if s:find("[%s=\"]") then
        return '"' .. s:gsub('"', "'") .. '"'
    end
    return s
end

local function log(event, fields)
    local keys = {}
    for k in pairs(fields or {}) do
        keys[#keys + 1] = k
    end
    table.sort(keys)
    local parts = { "[NPCProbe]", event }
    for _, k in ipairs(keys) do
        parts[#parts + 1] = k .. "=" .. value(fields[k])
    end
    print(table.concat(parts, " "))
end
P.log = log

local function side()
    if isServer() then return "server" end
    if isClient() then return "client" end
    return "sp"
end

-- Calls obj:name(...) only when obj has that method. In -debug the game reports an error even inside pcall, so a
-- missing method is checked for, never tried.
local function try(obj, name, ...)
    if obj == nil then return nil end
    local fn = obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, obj, ...)
    if ok then return result end
    return nil
end
P.try = try

-- Who a character is: its body class, and which NPC mod's marker it carries.
local function who(c)
    if not c then
        return "nil"
    end
    local kind = "other"
    if instanceof(c, "IsoSurvivor") then kind = "IsoSurvivor"
    elseif instanceof(c, "IsoPlayer") then kind = "IsoPlayer"
    elseif instanceof(c, "IsoZombie") then kind = "IsoZombie" end
    local tags = {}
    local md = try(c, "getModData")
    if md then
        if md.ProjectALifeOwned or md.ProjectALifeActor then tags[#tags + 1] = "alife" end
        if md.brain then tags[#tags + 1] = "bandit" end
        if md.KnoxboundNpc then tags[#tags + 1] = "knoxbound" end
    end
    if kind == "IsoSurvivor" then tags[#tags + 1] = "eoh?" end
    if kind == "IsoPlayer" then
        if try(c, "isLocalPlayer") then tags[#tags + 1] = "local" end
        if try(c, "isNPC") then tags[#tags + 1] = "isNPC" end
    end
    return kind .. (#tags > 0 and ":" .. table.concat(tags, "+") or "")
end
P.who = who

local function weaponName(w)
    return try(w, "getFullType") or tostring(w)
end

local function isPlayer(c)
    return c ~= nil and instanceof(c, "IsoPlayer") and not instanceof(c, "IsoSurvivor")
end

local function health(c)
    return try(try(c, "getBodyDamage"), "getOverallBodyHealth") or -1
end

-- Health each tick, per local player, to tell whether an event ran before or after the damage.
local lastHealth = {}
local function trackHealth()
    for i = 0, getNumActivePlayers() - 1 do
        local p = getSpecificPlayer(i)
        if p and not p:isDead() then
            local h = health(p)
            local before = lastHealth[i]
            if before and h < before - 0.01 then
                log("health", { player = i, before = string.format("%.2f", before), now = string.format("%.2f", h),
                    side = side() })
            end
            lastHealth[i] = h
        end
    end
end
Events.OnTick.Add(function() pcall(trackHealth) end)

local function tickHealth(c)
    if isPlayer(c) and c:isLocalPlayer() then
        return lastHealth[c:getPlayerNum()]
    end
end

-- 1. OnWeaponHitCharacter.
Events.OnWeaponHitCharacter.Add(function(attacker, target, weapon, damage)
    if not isPlayer(target) then
        if isPlayer(attacker) and attacker:isLocalPlayer() then
            log("hit_event", { dir = "player_to_npc", attacker = who(attacker), target = who(target),
                weapon = weaponName(weapon), damage = damage, side = side() })
        end
        return
    end
    local now, before = health(target), tickHealth(target)
    local info = { attacker = who(attacker), target = who(target), weapon = weaponName(weapon),
        ranged = try(weapon, "isRanged"), damage = damage, health = string.format("%.2f", now),
        late = before ~= nil and now < before - 0.01, side = side(), blocking = blocked("event"),
        godMod = try(target, "isGodMod"), invincible = try(target, "isInvincible"),
        noDamage = try(target, "isNoDamage"), avoid = try(target, "isAvoidDamage") }
    log("hit_event", info)
    info.attackerObj = attacker
    record("event", info)
    if blocked("event") then
        target:setAvoidDamage(true)
    end
end)

-- 2. Hook.WeaponHitCharacter. The game ignores what a hook returns (Event.trigger returns true whenever any callback
-- is registered), so while ANY function is on this hook, Hit treats every weapon hit as handled and does no damage, for
-- everyone. Only the hook test registers it, and removes it after (NPCProbe.dropHook).
function P.useHook()
    if P.hookFn then return end
    P.hookFn = function(attacker, target, weapon, damage)
        if not isPlayer(target) then return false end
        local info = { attacker = who(attacker), target = who(target), weapon = weaponName(weapon),
            damage = damage, side = side() }
        log("hit_hook", info)
        info.attackerObj = attacker
        record("hook", info)
        return false
    end
    Hook.WeaponHitCharacter.Add(P.hookFn)
    log("hook_added", { side = side() })
end

function P.dropHook()
    if not P.hookFn then return end
    Hook.WeaponHitCharacter.Remove(P.hookFn)
    P.hookFn = nil
    log("hook_removed", { side = side() })
end

-- 3. Java methods replaced for Lua callers, through the class metatables.
local function methods(className)
    local cls = _G[className]
    if not cls then
        log("wrap_failed", { class = className, why = "no_global" })
        return nil
    end
    local all = __classmetatables
    local entry = type(all) == "table" and cls.class ~= nil and all[cls.class] or nil
    local mt = type(entry) == "table" and entry.__index or nil
    if type(mt) ~= "table" then
        log("wrap_failed", { class = className, why = "no_metatable" })
        return nil
    end
    return mt
end

local function ownerOf(obj)
    return try(obj, "getParentChar")
end

local function wrap(className, name, around)
    local mt = methods(className)
    if not mt then return end
    local original = mt[name]
    if type(original) ~= "function" then
        log("wrap_failed", { class = className, method = name, why = "no_method", got = type(original) })
        return
    end
    mt[name] = around(original)
    log("wrapped", { class = className, method = name, side = side() })
end

local function installWraps()
    wrap("BodyDamage", "DamageFromWeapon", function(original)
        return function(self, weapon, part, ...)
            local owner = ownerOf(self)
            if not isPlayer(owner) then
                return original(self, weapon, part, ...)
            end
            local before = health(owner)
            local info = { owner = who(owner), weapon = weaponName(weapon), part = part, side = side(),
                blocking = blocked("dfw") }
            log("dfw", info)
            record("dfw", info)
            if blocked("dfw") then return end
            local r = original(self, weapon, part, ...)
            log("dfw_after", { lost = string.format("%.2f", before - health(owner)) })
            return r
        end
    end)
    local function rawLogger(className, name)
        wrap(className, name, function(original)
            return function(self, ...)
                local owner = ownerOf(self)
                if isPlayer(owner) then
                    local a, b = ...
                    log("raw", { method = className .. "." .. name, a = a, b = b, owner = who(owner), side = side() })
                end
                return original(self, ...)
            end
        end)
    end
    rawLogger("BodyDamage", "ReduceGeneralHealth")
    for _, name in ipairs({ "ReduceHealth", "AddDamage", "setHaveBullet", "setCut", "setScratched",
        "generateDeepWound" }) do
        rawLogger("BodyPart", name)
    end
end

-- 4. Bandits: its server command, and its client hit functions (with the shooter).
local function wrapBandits()
    local commands = BanditServer and BanditServer.Commands
    if commands and type(commands.PlayerDamage) == "function" and not P.banditsCmd then
        P.banditsCmd = true
        local original = commands.PlayerDamage
        commands.PlayerDamage = function(player, args)
            local info = { player = who(player), bullet = args and args.bullet, healthDrop = args and args.healthDrop,
                scratched = args and args.scratched, cut = args and args.cut, deep = args and args.deepWound,
                side = side(), blocking = blocked("bandits") }
            log("bandits_cmd", info)
            record("bandits", info)
            if blocked("bandits") then return end
            return original(player, args)
        end
        log("wrapped", { class = "BanditServer.Commands", method = "PlayerDamage", side = side() })
    end
    if PlayerDamageModel and not P.banditsClient then
        P.banditsClient = true
        for _, name in ipairs({ "BulletHit", "MeleeHit", "BareHandHit" }) do
            local original = PlayerDamageModel[name]
            if type(original) == "function" then
                PlayerDamageModel[name] = function(shooter, a, b, ...)
                    log("bandits_client", { fn = name, shooter = who(shooter), side = side() })
                    return original(shooter, a, b, ...)
                end
            end
        end
        log("wrapped", { class = "PlayerDamageModel", method = "BulletHit/MeleeHit/BareHandHit", side = side() })
    end
end

-- 5. The game's own report of damage to a player.
Events.OnPlayerGetDamage.Add(function(character, kind, amount)
    if isPlayer(character) and kind ~= "HEAVYLOAD" and kind ~= "LOWWEIGHT" and kind ~= "INFECTION" then
        log("get_damage", { kind = kind, amount = amount, player = who(character), side = side() })
    end
end)

-- NPCProbe.stuck(seconds, radius): which NPC mod owns an NPC that seems to move but doesn't get anywhere. Run it
-- during a lock-up. It notes every NPC within radius tiles (default 20) of the player, waits seconds (default 3)
-- of game time, then logs one "stuck_npc" line per NPC with its mod (Style Framework's kind: echoes, alife, bandits,
-- knoxbound), its id, how far it went, whether the game thinks it's moving, its state and its mod's own signs, and
-- marks one that played movement (walking or the zombie attack) but went under 0.25 tiles as stuck=true, and an
-- A-Life body in a vanilla zombie state while A-Life calls it idle as zombieAi=true. Then a "stuck_summary" line.
local SF = require "StyleFramework/SF_NpcMods"

local function tryMethod(object, method, ...)
    local fn = object and object[method]
    if type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, object, ...)
    if ok then return result end
    return nil
end

-- States that play motion (walking, or the game's zombie attack, which turns and swings at its target).
local MOVING_STATES = { walktoward = true, walk = true, run = true, sprint = true, pathfind = true, lunge = true,
    attack = true }
-- The game's own zombie states: an A-Life body in one while A-Life calls it idle is running vanilla zombie AI.
local ZOMBIE_STATES = { attack = true, lunge = true, pathfind = true, walktoward = true }

local function npcsNear(player, radius)
    local found, list = {}, getCell() and getCell():getObjectListForLua()
    for i = 0, (list and list:size() or 0) - 1 do
        local c = list:get(i)
        if instanceof(c, "IsoGameCharacter") and c ~= player and not c:isDead()
                and not (instanceof(c, "IsoPlayer") and c:isLocalPlayer()) and c:DistTo(player) <= radius then
            local kind = SF and SF.npcKind and SF.npcKind(c) or nil
            if kind then found[#found + 1] = { body = c, kind = kind, x = c:getX(), y = c:getY() } end
        end
    end
    return found
end

-- t[key] when t is a table and that is a table too, else nil.
local function tableField(t, key)
    local v = type(t) == "table" and t[key] or nil
    return type(v) == "table" and v or nil
end

-- Each NPC mod's own signs of what its NPC is doing.
local SIGNS = {
    alife = function(c)
        local anims = ProjectALife and ProjectALife.Animations
        local current = anims and anims.current
        return "phase=" .. tostring(tryMethod(c, "getVariableString", "ALifeCombatPhase"))
            .. " anim=" .. tostring(current and current[c] or "-")
    end,
    bandits = function(c)
        local brain = c:getModData().brain
        local tasks, program = tableField(brain, "tasks"), tableField(brain, "program")
        local task = tasks and tasks[1] or nil
        return "program=" .. tostring(program and program.name or "-")
            .. " task=" .. tostring(task and task.action or "-")
    end,
    echoes = function(c)
        return "aiming=" .. tostring(tryMethod(c, "isAiming"))
    end,
}

local function modSigns(c, kind)
    local signs = kind and SIGNS[kind]
    return signs and signs(c) or ""
end
P._modSigns = modSigns

function P.stuck(seconds, radius)
    local player = getPlayer()
    if not player then print("[NPCProbe] stuck needs a player") return end
    seconds, radius = seconds or 3, radius or 20
    local start = npcsNear(player, radius)
    log("stuck_start", { npcs = #start, seconds = seconds, radius = radius })
    local untilMs = getTimestampMs() + seconds * 1000
    local function check()
        if getTimestampMs() < untilMs then return end
        Events.OnTick.Remove(check)
        local byKind = {}
        for _, s in ipairs(start) do
            local c, kind = s.body, s.kind
            local alive = not c:isDead()
            local moved = math.sqrt((c:getX() - s.x) ^ 2 + (c:getY() - s.y) ^ 2)
            local state = tostring(tryMethod(c, "getActionStateName"))
            local moving = tryMethod(c, "isMoving") == true or MOVING_STATES[state] == true
            local stuck = alive and moving and moved < 0.25
            local held = tryMethod(c, "getPrimaryHandItem")
            local target = tryMethod(c, "getTarget")
            local tally = byKind[kind] or { npcs = 0, stuck = 0 }
            tally.npcs, tally.stuck = tally.npcs + 1, tally.stuck + (stuck and 1 or 0)
            byKind[kind] = tally
            local phase = kind == "alife" and tryMethod(c, "getVariableString", "ALifeCombatPhase") or nil
            local zombieAi = kind == "alife" and ZOMBIE_STATES[state] == true
                and (phase == nil or phase == "" or phase == "idle" or phase == "none")
            log("stuck_npc", { kind = kind, zombieAi = zombieAi, id = SF.npcId and SF.npcId(c) or "-", stuck = stuck,
                alive = alive, moved = string.format("%.2f", moved), moving = moving, state = state,
                bump = tostring(tryMethod(c, "getBumpType")), held = held and held:getFullType() or "-",
                target = target and (SF.npcKind(target) or (instanceof(target, "IsoPlayer") and "player")
                    or "zombie") or "-",
                dist = string.format("%.1f", c:DistTo(player)), signs = modSigns(c, kind) })
        end
        local parts = {}
        for kind, tally in pairs(byKind) do parts[#parts + 1] = kind .. ":" .. tally.stuck .. "/" .. tally.npcs end
        table.sort(parts)
        log("stuck_summary", { stuckByMod = #parts > 0 and table.concat(parts, ",") or "none" })
    end
    Events.OnTick.Add(check)
end

-- NPCProbe.health(radius): one "health_npc" line per NPC within radius tiles (default 10): its mod, id, the body's
-- health (getHealth), the game's body damage (overall health, wounded parts and what's wrong with them), its mod's
-- own record (A-Life's simulated health, full health and open injuries; Bandits' full health), and whether its kind
-- heals its own way (heal=true) or like a player (heal=false: Mend uses the body damage). Echoes of Humanity is the
-- one to check: whether hurting its survivors shows in their body damage, and whether mending them changes it.
function P.health(radius)
    local player = getPlayer()
    if not player then print("[NPCProbe] health needs a player") return end
    radius = radius or 10
    local npcs = npcsNear(player, radius)
    log("health_start", { npcs = #npcs, radius = radius })
    local kinds = SF._Combat and SF._Combat.kinds or {}
    for _, s in ipairs(npcs) do
        local c, kind = s.body, s.kind
        local fields = { kind = kind, id = SF.npcId and SF.npcId(c) or "-",
            health = string.format("%.3f", c:getHealth()), dist = string.format("%.1f", c:DistTo(player)),
            heal = kinds[kind] and type(kinds[kind].heal) == "function" }
        local damage = tryMethod(c, "getBodyDamage")
        if damage then
            fields.bodyHealth = tostring(tryMethod(damage, "getOverallBodyHealth"))
            local parts, wounded, what = tryMethod(damage, "getBodyParts"), 0, {}
            for i = 0, (parts and parts:size() or 0) - 1 do
                local part = parts:get(i)
                local wrong = {}
                if tryMethod(part, "bleeding") then wrong[#wrong + 1] = "bleed" end
                if tryMethod(part, "isDeepWounded") then wrong[#wrong + 1] = "deep" end
                if tryMethod(part, "isCut") then wrong[#wrong + 1] = "cut" end
                if tryMethod(part, "scratched") then wrong[#wrong + 1] = "scratch" end
                if tryMethod(part, "bitten") then wrong[#wrong + 1] = "bite" end
                if (tonumber(tryMethod(part, "getBurnTime")) or 0) > 0 then wrong[#wrong + 1] = "burn" end
                if #wrong > 0 then
                    wounded = wounded + 1
                    what[#what + 1] = tostring(tryMethod(part, "getType")) .. ":" .. table.concat(wrong, "+")
                        .. "@" .. string.format("%.0f", tonumber(tryMethod(part, "getHealth")) or -1)
                end
            end
            fields.woundedParts, fields.wounds = wounded, #what > 0 and table.concat(what, ",") or "-"
        else
            fields.bodyHealth = "none"
        end
        if kind == "alife" and ProjectALife then
            local Sim, Health = ProjectALife.ShellSimulation, ProjectALife.Health
            if Sim then
                fields.simHealth = tostring(Sim.trueHealth and Sim.trueHealth(c))
                fields.simFull = tostring(Sim.maximumFor and Sim.maximumFor(c))
            end
            if Health and Health.injuriesOf then
                local ok, list = pcall(Health.injuriesOf, c, c:getModData())
                fields.injuries = ok and type(list) == "table" and #list or "?"
            else
                fields.injuries = "server-only"
            end
        elseif kind == "bandits" then
            local brain = c:getModData().brain
            fields.full = type(brain) == "table" and tostring(brain.health) or "-"
        end
        log("health_npc", fields)
    end
end

local installed = false
local function install()
    if installed then return end
    installed = true
    local mods = {}
    for _, id in ipairs({ "Bandits2", "ProjectALifeNPCs", "KnoxboundSurvivors", "EchoesOfHumanity", "NPCBases" }) do
        if getActivatedMods():contains(id) or getActivatedMods():contains("\\" .. id) then mods[#mods + 1] = id end
    end
    log("start", { side = side(), npcMods = table.concat(mods, ",") })
    installWraps()
    wrapBandits()
end
Events.OnGameStart.Add(install)
if Events.OnServerStarted then Events.OnServerStarted.Add(install) end
