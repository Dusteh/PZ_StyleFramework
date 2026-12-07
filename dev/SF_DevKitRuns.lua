-- The dev kit's runs (never ships; ./deploy.sh copies it in, --release leaves it out): NPCs for testing
-- (SFDevKit.spawnNpc, spawnKind, nearestOfKind, npcAbilities, npcCast, factions), every mod's tests in one go
-- (SFDevKit.testAll, SFDevRuns) and the death report (SFDevKit.deathReport, DeathReport.log). It extends the global
-- SFDevKit (dev/SF_DevKit.lua, loaded first: the game loads them by name, and SF_DevKit.lua sorts first).
local SF = require "StyleFramework/SF_Attacks"
local SFDevKit = SFDevKit

local function say(message)
    print("[SFDevKit] " .. message)
end

-- NPCs for testing ---------------------------------------------------------------------------------------------------

local function nearestNpc(p, radius)
    local best, bestD = nil, radius
    if not SF.forEachNpc then return nil end
    SF.forEachNpc(function(o)
        local d = o:DistTo(p)
        if not o:isDead() and d <= bestD then best, bestD = o, d end
    end)
    return best
end
SFDevKit.nearestNpc = nearestNpc

function SFDevKit.npcAbilities(radius)
    local SFNA = require "StyleFramework/SF_NpcAbilities"
    local p = getSpecificPlayer(0)
    if not p then return end
    local count = 0
    SFNA.forEachNpc(function(npc, kind)
        if npc:DistTo(p) <= (radius or 25) then
            count = count + 1
            local list = SFNA.getNpcAbilities(npc)
            say(string.format("npc %s (%s): %s", tostring(SFNA.npcId(npc)), tostring(kind),
                #list > 0 and table.concat(list, ", ") or "none"))
        end
    end)
    if count == 0 then say("no NPCs within " .. tostring(radius or 25) .. " tiles") end
end

function SFDevKit.npcCast(abilityId, heavy)
    local SFNA = require "StyleFramework/SF_NpcAbilities"
    local p = getSpecificPlayer(0)
    local npc = p and nearestNpc(p, 20)
    if not npc then say("no NPC within 20 tiles") return false end
    local target = SFNA.npcTarget(npc, 14, true) or p
    local ok, why = SFNA.npcUseAbility(npc, abilityId, target, {}, heavy == true)
    say("npcCast " .. tostring(abilityId) .. ": " .. (ok and "ok" or tostring(why)))
    return ok
end

function SFDevKit.factions(modId)
    local SFNF = require "StyleFramework/SF_NpcFactions"
    if SFNF.openNpcFactionsUI then
        return SFNF.openNpcFactionsUI(getSpecificPlayer(0), modId)
    end
    say("SF_NpcFactionsUI not loaded")
    return nil
end

function SFDevKit.spawnNpc()
    local S = ProjectALife and ProjectALife.DebugService
    if type(S) ~= "table" or type(S.rawSpawn) ~= "function" then return nil, "A-Life's DebugService isn't loaded" end
    local p = getSpecificPlayer(0)
    local ok, ids = pcall(S.hostileProfileIds, 1, getTimestampMs(), nil, true, nil, 1)
    local profile = ok and type(ids) == "table" and ids[1] or nil
    if not profile then return nil, "no A-Life profile to spawn" end
    local r = S.rawSpawn(p, { profileIds = { profile }, count = 1, x = math.floor(p:getX() + 3),
        y = math.floor(p:getY()), z = math.floor(p:getZ()), mode = "idle", radius = 1,
        playerStance = "friendly", explicit = true, requestId = "sfdevkit-" .. getTimestampMs() }, true)
    if type(r) ~= "table" or not r.ok then
        return nil, "A-Life refused: " .. tostring(type(r) == "table" and r.reason or r)
    end
    say("neutral A-Life NPC on its way (" .. tostring(profile) .. ")")
    return r
end

-- One NPC of every loaded NPC mod, for the tests that want a kind (Awakened's bolt and Mend on each mod's NPCs).
-- Each spawner returns true once asked, or nil, why. All spawn a few tiles east of you, friendly where the mod has
-- such a thing: A-Life's "friendly" stance, a Bandits companion, a Knoxbound survivor (a follower), an Echoes of
-- Humanity civilian.
SFDevKit.KIND_RANGE = 7
local EOH_DEF = "styleframework.dev.civilian"
local eohDefined = false

local function spotEast(dx)
    local p = getSpecificPlayer(0)
    return p, math.floor(p:getX() + dx), math.floor(p:getY()), math.floor(p:getZ())
end

local spawners = {}
spawners.alife = function()
    return SFDevKit.spawnNpc()
end
spawners.bandits = function()
    if type(BanditCustom) ~= "table" or type(BanditCustom.ClanGetAllSorted) ~= "function" then
        return nil, "Bandits isn't loaded"
    end
    pcall(BanditCustom.Load)
    local cid = nil
    for id in pairs(BanditCustom.ClanGetAllSorted() or {}) do cid = cid or id end
    if not cid then return nil, "Bandits has no clan to spawn from" end
    local p, x, y, z = spotEast(3)
    local args = { cid = cid, x = x, y = y + 1, z = z, program = "Companion", size = 1 }
    -- Single player runs the server's Lua too: call its spawner straight (the menu sends it as a client command).
    local server = BanditServer and BanditServer.Spawner and BanditServer.Spawner.Clan
    if type(server) == "function" then server(p, args) else sendClientCommand(p, "Spawner", "Clan", args) end
    return true
end
spawners.knoxbound = function()
    local director = Knoxbound and Knoxbound.Director
    if type(director) ~= "table" or type(director.spawn) ~= "function" then
        return nil, "Knoxbound Survivors isn't loaded"
    end
    local _, x, y, z = spotEast(3)
    local square = getCell():getGridSquare(x, y - 1, z)
    if not square then return nil, "no square to spawn on" end
    local npc = director:spawn(square, nil)
    if not npc then return nil, "Knoxbound refused (its survivor limit, or no free square)" end
    return true
end
spawners.echoes = function()
    local api = EchoesOfHumanity and EchoesOfHumanity.NPC
    if type(api) ~= "table" or type(api.spawnDefinition) ~= "function" then
        return nil, "Echoes of Humanity isn't loaded"
    end
    if not eohDefined then
        local r = api.registerDefinition({ id = EOH_DEF, displayName = "Test Civilian", role = "CIVILIAN" })
        local reason = type(r) ~= "boolean" and r and r.reason or nil
        if not (r and (r == true or r.accepted or reason == "duplicate_definition_id")) then
            return nil, "Echoes of Humanity refused the definition: " .. tostring(reason)
        end
        eohDefined = true
    end
    local _, x, y, z = spotEast(4)
    local r = api.spawnDefinition({ definitionId = EOH_DEF, x = x, y = y, z = z, displayName = "Test Civilian" })
    if not (r and r.accepted) then return nil, "Echoes of Humanity refused: " .. tostring(r and r.reason) end
    return true
end
SFDevKit.spawners = spawners

-- The nearest NPC of kind ("alife", "bandits", "echoes", "knoxbound") within radius of the player.
function SFDevKit.nearestOfKind(kind, radius)
    local p, best, bestD = getSpecificPlayer(0), nil, radius
    if not (p and SF.forEachNpc and SF.npcKind) then return nil end
    SF.forEachNpc(function(o)
        local d = o:DistTo(p)
        if not o:isDead() and d <= bestD and SF.npcKind(o) == kind then best, bestD = o, d end
    end)
    return best
end

-- Spawns one NPC of kind; nil, why when its mod isn't loaded or refuses.
function SFDevKit.spawnKind(kind)
    local spawn = spawners[kind]
    if not spawn then return nil, "no spawner for " .. tostring(kind) end
    local ok, r, why = pcall(spawn)
    if not ok then return nil, "spawner failed: " .. tostring(r) end
    if r then print("[SFDevKit] npc_spawn kind=" .. kind) end
    return r, why
end

-- Every mod's tests in one go -------------------------------------------------------------------------------------

SFDevRuns = SFDevRuns or {}
SFDevKit.NPC_WAIT_MS = 20000 -- A-Life's spawn takes 8 s or more to arrive
local all = nil

local function allLog(line)
    print("[SFDevKit] testAll: " .. line)
    if all then all.lines[#all.lines + 1] = line end
end

local SUMMARY_FILE = "AllTests.log"

local function openDevWriter(name, append)
    if getModStorage then
        local okS, storage = pcall(getModStorage)
        if okS and storage then
            local fn = append and storage.appender or storage.writer
            local okW, w = pcall(fn, storage, name)
            if okW and w then return w, "Zomboid/mod_storage/StyleFramework/" .. name end
        end
    end
    local ok, w = pcall(getFileWriter, name, true, append and true or false)
    return ok and w or nil, "Zomboid/Lua/" .. name
end

-- The summary where it can't be missed: a file, and a dialog that stays until it's closed.
local function showSummary(lines, failed)
    local writer, logPath = openDevWriter(SUMMARY_FILE, false)
    if writer then
        for _, line in ipairs(lines) do writer:write(line .. "\n") end
        writer:close()
    end
    if ISModalDialog and getCore then
        local text = (failed and "Tests: some failed" or "Tests: all passed") .. "\n\n" .. table.concat(lines, "\n")
            .. "\n\nLog: " .. logPath
        pcall(function()
            local w, h = 520, 110 + 20 * #lines
            local modal = ISModalDialog:new(getCore():getScreenWidth() / 2 - w / 2,
                getCore():getScreenHeight() / 2 - h / 2, w, h, text, false, nil, nil, nil)
            modal:initialise()
            modal:addToUIManager()
        end)
    end
end

local function allFinish()
    local total = { PASS = 0, FAIL = 0, SKIP = 0 }
    for _, run in ipairs(all.runs) do
        local c = run.result or {}
        for k in pairs(total) do total[k] = total[k] + (c[k] or 0) end
        allLog(string.format("%s: %d passed, %d failed, %d skipped", run.name, c.PASS or 0, c.FAIL or 0, c.SKIP or 0))
        if type(run.after) == "function" then
            local ok, err = pcall(run.after)
            if not ok then allLog(run.name .. " setup failed: " .. tostring(err)) end
        end
    end
    local summary = string.format("all: %d passed, %d failed, %d skipped", total.PASS, total.FAIL, total.SKIP)
    allLog(summary)
    allLog("ready to test by hand: see each mod's setup lines above")
    local p = getSpecificPlayer(0)
    if p and HaloTextHelper then
        pcall(total.FAIL > 0 and HaloTextHelper.addBadText or HaloTextHelper.addGoodText, p, "Tests " .. summary)
    end
    SFDevKit.lastAll = { total = total, lines = all.lines }
    local brief = {}
    for _, line in ipairs(all.lines) do
        if line:find("passed") then brief[#brief + 1] = line end
    end
    showSummary(brief, total.FAIL > 0)
    all = nil
end

-- Before each run: an NPC of every loaded NPC mod within KIND_RANGE tiles (the last run's may have been pushed off,
-- frozen away or killed), spawning those missing and waiting up to NPC_WAIT_MS for them. A mod that isn't loaded
-- or refuses is left out (its tests skip); all.wanted is the kinds still awaited. Each kind counts once it has been
-- seen near: they arrive at their own pace (A-Life's in 8 s or more) and wander, so waiting for all at once can fail.
local function kindsMissing()
    local missing = {}
    for kind in pairs(all.wanted or {}) do
        if SFDevKit.nearestOfKind(kind, SFDevKit.KIND_RANGE) then
            all.wanted[kind] = nil
            allLog(kind .. " NPC near")
        else
            missing[#missing + 1] = kind
        end
    end
    table.sort(missing)
    return missing
end

-- Where the nearest NPC of kind is now, for the log: "12.3 tiles" or "none in the cell".
local function whereIs(kind)
    local npc = SFDevKit.nearestOfKind(kind, 300)
    local p = getSpecificPlayer(0)
    return npc and p and string.format("nearest %.1f tiles", npc:DistTo(p)) or "none found"
end
local function wantNpc(now)
    all.phase, all.npcDeadline, all.wanted = "npc", now + SFDevKit.NPC_WAIT_MS, {}
    local kinds = {}
    for kind in pairs(spawners) do kinds[#kinds + 1] = kind end
    table.sort(kinds)
    for _, kind in ipairs(kinds) do
        if not SFDevKit.nearestOfKind(kind, SFDevKit.KIND_RANGE) then
            local r, why = SFDevKit.spawnKind(kind)
            if r then
                all.wanted[kind] = true
            elseif not all.told[kind] then
                all.told[kind] = true
                allLog("no " .. kind .. " NPC spawned (" .. tostring(why) .. ")")
            end
        end
    end
    local any = false
    for _ in pairs(all.wanted) do any = true end
    if not any then all.npcDeadline = 0 end
end

local function allTick()
    if not all then return end
    local now = getTimestampMs()
    if all.phase == "npc" then
        local missing = kindsMissing()
        if #missing == 0 or now >= all.npcDeadline then
            for _, kind in ipairs(missing) do
                allLog(kind .. " NPC not near after " .. (SFDevKit.NPC_WAIT_MS / 1000) .. " s (" .. whereIs(kind)
                    .. "): its NPC tests will skip")
            end
            allLog(nearestNpc(getSpecificPlayer(0), 8) and "an NPC is near" or "no NPC near: the NPC tests will skip")
            local run = all.runs[all.index]
            all.phase = "runs"
            allLog("starting " .. run.name)
            local ok, err = pcall(run.start)
            if ok then run.started = true else allLog(run.name .. " didn't start: " .. tostring(err)) end
        end
        return
    end
    local run = all.runs[all.index]
    if run and run.started and run.busy() then return end
    if run and run.started then run.result = run.counts() end
    all.index = all.index + 1
    if not all.runs[all.index] then return allFinish() end
    wantNpc(now)
end

function SFDevKit.testAll()
    if all then return say("testAll: already running") end
    if isClient() or isServer() then return say("testAll: single player only") end
    local p = getSpecificPlayer(0)
    if not p then return say("testAll: load into a game first") end
    all = { runs = {}, lines = {}, phase = "runs", index = 0, told = {} }
    for name, def in pairs(SFDevRuns) do
        all.runs[#all.runs + 1] = { name = name, order = def.order or 50, start = def.start, busy = def.busy,
            counts = def.counts, after = def.after }
    end
    table.sort(all.runs, function(a, b) return a.order < b.order end)
    if #all.runs == 0 then all = nil return say("testAll: no mod has joined (SFDevRuns is empty)") end
    local names = {}
    for _, run in ipairs(all.runs) do names[#names + 1] = run.name end
    allLog("runs: " .. table.concat(names, ", "))
end

Events.OnTick.Add(allTick)

-- Death report -------------------------------------------------------------------------------------------------------

local DEATH_FILE = "DeathReport.log"
SFDevKit.DAMAGE_KEEP = 25
local damages = {} -- the last DAMAGE_KEEP of the local player's damage: { ms, type, amount, health }

local function noteDamage(character, damageType, damage)
    if not (character and character.isLocalPlayer and character:isLocalPlayer()) then return end
    local health = 0
    pcall(function() health = character:getBodyDamage():getOverallBodyHealth() end)
    damages[#damages + 1] = { ms = getTimestampMs(), type = tostring(damageType), amount = tonumber(damage) or 0,
        health = health }
    if #damages > SFDevKit.DAMAGE_KEEP then table.remove(damages, 1) end
end

local function describe(c)
    local kind = SF.npcKind and SF.npcKind(c) or nil
    if instanceof(c, "IsoZombie") and not kind then return "zombie" end
    if instanceof(c, "IsoPlayer") and not kind then return "player" end
    return tostring(kind or "character")
end

-- The report's sections, in order; each adds its lines with add(line).
local function reportDamage(add, now)
    add("last damage (newest last):")
    for _, d in ipairs(damages) do
        add(string.format("  %.1f s before: %s %.2f (health then %.1f)", (now - d.ms) / 1000, d.type, d.amount,
            d.health))
    end
end

local function reportBody(add, victim)
    local body = victim:getBodyDamage()
    add(string.format("health %.1f, infected %s", body:getOverallBodyHealth(), tostring(body:IsInfected())))
    local parts = body:getBodyParts()
    for i = 0, parts:size() - 1 do
        local part = parts:get(i)
        if part:getHealth() < 100 or part:bleeding() or part:getBurnTime() > 0 then
            add(string.format("  %s: health %.0f bleeding %s burn %.1f", tostring(part:getType()), part:getHealth(),
                tostring(part:bleeding()), part:getBurnTime()))
        end
    end
end

local function reportStats(add, victim)
    local stats = victim:getStats()
    for _, name in ipairs({ "FOOD_SICKNESS", "SICKNESS", "POISON", "TEMPERATURE", "ENDURANCE", "PANIC" }) do
        local stat = CharacterStat[name]
        if stat then add(string.format("  %s %.2f", name, stats:get(stat))) end
    end
end

local function reportAttacker(add, victim)
    add("on fire: " .. tostring(victim:isOnFire()))
    local by = victim:getAttackedBy()
    add("attacked by: " .. (by and (describe(by) .. string.format(" %.1f tiles", by:DistTo(victim))) or "-"))
end

-- Each living character on one square but the victim: "  <kind> <d> tiles, holding <item or ->".
local function reportSquare(add, victim, square)
    local list = square and square:getMovingObjects()
    for i = 0, (list and list:size() or 0) - 1 do
        local o = list:get(i)
        if o ~= victim and instanceof(o, "IsoGameCharacter") and not o:isDead() then
            local held = o:getPrimaryHandItem()
            add(string.format("  %s %.1f tiles, holding %s", describe(o), o:DistTo(victim),
                held and held:getFullType() or "-"))
        end
    end
end

local function reportNear(add, victim)
    add("within 15 tiles:")
    local cell, px, py, pz = getCell(), victim:getX(), victim:getY(), math.floor(victim:getZ())
    for sx = math.floor(px) - 15, math.floor(px) + 15 do
        for sy = math.floor(py) - 15, math.floor(py) + 15 do
            reportSquare(add, victim, cell:getGridSquare(sx, sy, pz))
        end
    end
end

function SFDevKit.deathReport(victim)
    local lines, now = {}, getTimestampMs()
    local function add(s) lines[#lines + 1] = s say("death: " .. s) end
    local okDate, stamp = pcall(os.date, "%Y-%m-%d %H:%M:%S")
    add("---- " .. (okDate and stamp or "") .. " " .. tostring(victim:getUsername()))
    reportDamage(add, now)
    reportBody(add, victim)
    reportStats(add, victim)
    reportAttacker(add, victim)
    reportNear(add, victim)
    local writer = openDevWriter(DEATH_FILE, true)
    if writer then
        for _, line in ipairs(lines) do writer:write(line .. "\n") end
        writer:close()
    end
    return lines
end

if Events.OnPlayerGetDamage then Events.OnPlayerGetDamage.Add(noteDamage) end
Events.OnPlayerDeath.Add(function(deadPlayer)
    if deadPlayer and deadPlayer:isLocalPlayer() then pcall(SFDevKit.deathReport, deadPlayer) end
end)
