-- Characterization tests for SF_NpcALife.lua's Project A-Life adapter: the kind's faction, heal and damage, and
-- installALife (inert without A-Life; each hook wrapped once; the patched/missing log). Driven with a stubbed
-- ProjectALife global, put back at the end (also on error). Extends test_08_combat_guards.lua's "Project A-Life"
-- checks (loadout, loot, duels, reactions), which this doesn't repeat.

local check, SF

-- print, captured while these run (put back at the end): what installALife logs.
local lines = {}
local function clearPrinted()
    lines = {}
    return lines
end

local function pack(...)
    return { n = select("#", ...), ... }
end

local function kind()
    return SF._Combat.kinds.alife
end

-- An A-Life NPC body: modData, the ALifeFactionId variable, and (opts.health) its own health and Kill.
local function Npc(opts)
    opts = opts or {}
    local npc = { md = opts.md or {}, log = {} }
    if not opts.noModData then
        function npc.getModData() return npc.md end
    end
    if opts.var ~= nil then
        function npc.getVariableString(_, name)
            npc.log[#npc.log + 1] = "var:" .. name
            return opts.var
        end
    end
    if opts.health then
        npc.health = opts.health
        function npc.getHealth() return npc.health end
        function npc.setHealth(_, h)
            npc.log[#npc.log + 1] = "setHealth:" .. tostring(h)
            npc.health = h
        end
    end
    function npc.Kill(_, by)
        npc.log[#npc.log + 1] = "Kill:" .. tostring(by)
    end
    return npc
end

-- Faction ---------------------------------------------------------------------------------------------------------

local function faction(npc, why, wantId, wantName, wantN)
    local r = pack(kind().faction(npc))
    check(r.n == wantN and r[1] == wantId and r[2] == wantName, "alife faction: " .. why .. " (got " .. r.n .. ": "
        .. tostring(r[1]) .. ", " .. tostring(r[2]) .. ")")
end

local function withCatalog(rec)
    ProjectALife = { Catalog = { current = { factions = { kettle = rec } } } }
end

local function factionNames()
    withCatalog({ general = { name = "Kettle Crew" }, about = { title = "T" }, name = "N" })
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "general.name first", "kettle", "Kettle Crew", 2)
    withCatalog({ general = {}, about = { title = "The Kettle" }, name = "N" })
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "about.title next", "kettle", "The Kettle", 2)
    withCatalog({ general = "x", about = "y", name = "Plain" })
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "then the record's name", "kettle", "Plain", 2)
    withCatalog({})
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "then the id", "kettle", "kettle", 2)
    withCatalog({ general = { name = 5 } })
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "a name is a string", "kettle", "5", 2)
    withCatalog("not a record")
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "a non-table record", "kettle", "kettle", 2)
    ProjectALife = { Catalog = { current = { factions = "x" } } }
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "non-table factions", "kettle", "kettle", 2)
    ProjectALife = { Catalog = { current = "x" } }
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "non-table current", "kettle", "kettle", 2)
    ProjectALife = { Catalog = "x" }
    faction(Npc({ md = { ProjectALifeFactionId = "kettle" } }), "non-table catalog", "kettle", "kettle", 2)
end

local function factionIds()
    ProjectALife = nil
    faction(Npc({ md = { ProjectALifeFactionId = 7 } }), "a number id, no A-Life", "7", "7", 2)
    local npc = Npc({ md = { ProjectALifeFactionId = "" }, var = "v1" })
    faction(npc, "an empty modData id reads the variable", "v1", "v1", 2)
    check(npc.log[1] == "var:ALifeFactionId" and #npc.log == 1, "alife faction: reads ALifeFactionId once")
    npc = Npc({ md = { ProjectALifeFactionId = "m1" }, var = "v1" })
    faction(npc, "the modData id wins", "m1", "m1", 2)
    check(#npc.log == 0, "alife faction: ... without reading the variable")
    npc = Npc({ md = { ProjectALifeFactionId = false }, var = "" })
    faction(npc, "a false id reads the variable", nil, nil, 1)
    check(npc.log[1] == "var:ALifeFactionId", "alife faction: ... false is no id")
    faction(Npc({ var = "" }), "no id at all", nil, nil, 1)
    faction(Npc({}), "no id, no variable", nil, nil, 1)
    faction(Npc({ noModData = true, var = "v2" }), "no modData", "v2", "v2", 2)
    faction(Npc({ noModData = true }), "nothing to read", nil, nil, 1)
    local odd = Npc({ var = "v3" })
    function odd.getModData() return "md" end
    faction(odd, "a non-table modData", "v3", "v3", 2)
end

-- Heal ------------------------------------------------------------------------------------------------------------

-- A-Life's Health/ShellSimulation/Wounds, logging every call in order. opts: full, now, hours, sticky (bleeding
-- ignores bandages), noWounds, noHours, list.
local function healStub(opts)
    local log = {}
    local function note(s) log[#log + 1] = s end
    local A = { Health = {}, ShellSimulation = {} }
    if not opts.noHours then
        A.Health.worldHours = function() note("worldHours"); return opts.hours or 5 end
    end
    A.Health.refreshInjuries = function() note("refresh") end
    A.Health.injuriesOf = function() note("injuriesOf"); return opts.list end
    A.Health.applyInjuries = function(_, list, hours) note("apply:" .. #list .. ":" .. hours) end
    A.Health.persistInjuries = function() note("persist") end
    if not opts.noWounds then
        A.Wounds = { bleeding = function(injury, hours)
            note("bleeding:" .. tostring(injury.k) .. ":" .. hours)
            return injury.bleed == true and (opts.sticky or not injury.b)
        end }
    end
    A.ShellSimulation.setHealth = function(_, h) note("setHealth:" .. h) end
    if opts.full then A.ShellSimulation.maximumFor = function() note("maximumFor"); return opts.full end end
    if opts.now then A.ShellSimulation.trueHealth = function() note("trueHealth"); return opts.now end end
    ProjectALife = A
    return log
end

local function heal(npc, share)
    local r = pack(kind().heal(npc, share))
    return r[1], r.n
end

local function healMissing()
    ProjectALife = nil
    local got, n = heal(Npc({}), 0.5)
    check(got == nil and n == 1, "alife heal: nil without A-Life")
    ProjectALife = { Health = {} }
    got, n = heal(Npc({}), 0.5)
    check(got == nil and n == 1, "alife heal: nil without ShellSimulation")
    ProjectALife = { Health = {}, ShellSimulation = {} }
    got, n = heal(Npc({}), 0.5)
    check(got == nil and n == 1, "alife heal: nil without setHealth")
    ProjectALife = { ShellSimulation = { setHealth = function() end } }
    got, n = heal(Npc({}), 0.5)
    check(got == nil and n == 1, "alife heal: nil without Health")
    ProjectALife = { Health = {}, ShellSimulation = { setHealth = function() end } }
    got, n = heal(Npc({}), 0.5)
    check(got == "not_needed" and n == 1, "alife heal: a bare Health has no wounds to close")
end

local function healBleeding()
    local list = { { k = "cut", s = 30 }, { k = "scratch", s = 50 }, { k = "bite", s = 20, bleed = true },
        { k = "old", s = 90, b = true } }
    local log = healStub({ list = list, full = 100, now = 40 })
    local npc = Npc({ md = { ProjectALifeBleedOutAtMs = 123 } })
    local got, n = heal(npc, 0.5)
    check(n == 1 and type(got) == "table" and got.closed == "bite", "alife heal: closes the bleeding wound")
    check(list[3].b == true and list[3].s == 0 and list[1].b == nil and list[2].b == nil and list[4].s == 90,
        "alife heal: bandages it, its severity down by max(10, 40 * share)")
    check(npc.md.ProjectALifeBleedOutAtMs == nil, "alife heal: nothing bleeding ends the bleed-out")
    check(table.concat(log, ",") == "worldHours,refresh,injuriesOf,bleeding:cut:5,bleeding:scratch:5,"
        .. "bleeding:bite:5,bleeding:scratch:5,bleeding:old:5,apply:4:5,persist,"
        .. "bleeding:cut:5,bleeding:scratch:5,bleeding:bite:5,bleeding:old:5,maximumFor,trueHealth,setHealth:90",
        "alife heal: call order (got " .. table.concat(log, ",") .. ")")
end

local function healOpen()
    local list = { { k = "a", s = 30 }, { k = "b", s = 50 }, { k = "c", s = 50 }, { k = "d", s = "x" } }
    healStub({ list = list, full = 100, now = 100, noWounds = true })
    local got, n = heal(Npc({}), 0.1)
    check(n == 1 and got.closed == "b" and list[2].b == true and list[2].s == 40,
        "alife heal: no Wounds: the most severe open wound, first on a tie, at least 10 off")
    list = { { k = "a", s = 5 } }
    healStub({ list = list, noWounds = true })
    got = heal(Npc({}), 1)
    check(got.closed == "a" and list[1].s == 0, "alife heal: severity never below 0")
    list = { { k = 9, s = 0, bleed = true }, { k = "x", s = 70 } }
    local log = healStub({ list = list, noHours = true })
    got = heal(Npc({}), 0.5)
    check(got.closed == "x" and list[2].s == 50 and list[2].b == true and list[1].b == nil,
        "alife heal: a more severe open wound after a bleeding one replaces it")
    check(log[1] == "refresh" and log[3] == "bleeding:9:0", "alife heal: no worldHours is hour 0")
    list = { { k = 9, s = 0, bleed = true }, { k = "x", s = 0, b = true } }
    healStub({ list = list })
    got = heal(Npc({}), 0.5)
    check(got.closed == "9" and list[1].b == true and list[1].s == 0, "alife heal: a number k closes as a string")
end

local function healSticky()
    local list = { { k = "bite", s = 20, bleed = true } }
    healStub({ list = list, sticky = true })
    local npc = Npc({ md = { ProjectALifeBleedOutAtMs = 7 } })
    local got = heal(npc, 0.5)
    check(got.closed == "bite" and npc.md.ProjectALifeBleedOutAtMs == 7, "alife heal: still bleeding keeps bleed-out")
    healStub({ list = {} })
    npc = Npc({ md = { ProjectALifeBleedOutAtMs = 7 } })
    local n
    got, n = heal(npc, 0.5)
    check(n == 1 and type(got) == "table" and got.closed == "" and npc.md.ProjectALifeBleedOutAtMs == nil,
        "alife heal: an ended bleed-out alone is a heal")
    got, n = heal(Npc({}), 0.5)
    check(got == "not_needed" and n == 1, "alife heal: nothing to do is not_needed")
    healStub({ list = nil, full = 100, now = 100 })
    npc = Npc({ health = 50 })
    got = heal(npc, 0.5)
    check(got.closed == "" and npc.health == 100, "alife heal: a full A-Life health falls back to the body's")
end

local function healFallback()
    healStub({ list = {} })
    local npc = Npc({ health = 0.5 })
    local got = heal(npc, 0.25)
    check(got.closed == "" and npc.health == 0.75, "alife heal: no A-Life health: the body's, capped at 1")
    npc = Npc({ health = 0.9 })
    heal(npc, 0.5)
    check(npc.health == 1, "alife heal: ... never over the cap")
    npc = Npc({ health = 1 })
    check(heal(npc, 0.5) == "not_needed" and #npc.log == 0, "alife heal: ... a full body isn't raised")
    npc = Npc({ health = 0 })
    check(heal(npc, 0.5) == "not_needed" and #npc.log == 0, "alife heal: ... nor a dead one")
    healStub({ list = {}, full = 100, now = 0 })
    npc = Npc({ health = 50 })
    heal(npc, 0.25)
    check(npc.health == 75, "alife heal: ... capped at A-Life's full health when known")
    local log = healStub({ list = {}, full = 100, now = 80 })
    heal(Npc({}), 0.5)
    check(log[#log] == "setHealth:100", "alife heal: A-Life health raised up to full")
end

-- Damage ----------------------------------------------------------------------------------------------------------

local function damageStub(full, before, hit)
    local log = {}
    local A = { ShellSimulation = { setHealth = function(_, h) log[#log + 1] = "setHealth:" .. h end } }
    if full then A.ShellSimulation.maximumFor = function() return full end end
    if before then A.ShellSimulation.trueHealth = function() return before end end
    if hit then A.Health = { onEngineHit = hit } end
    ProjectALife = A
    return log
end

local function damage(npc, share)
    local r = pack(kind().damage(npc, "att", share))
    return r[1], r.n
end

local function damageMissing()
    ProjectALife = nil
    local got, n = damage(Npc({}), 0.5)
    check(got == nil and n == 1, "alife damage: nil without A-Life")
    ProjectALife = { ShellSimulation = {} }
    got, n = damage(Npc({}), 0.5)
    check(got == nil and n == 1, "alife damage: nil without setHealth")
end

local function damageALife()
    local got, n, args
    damageStub(100, 60)
    check(kind().healthShare(Npc({})) == 0.6, "alife healthShare: A-Life's own health")
    local log = damageStub(100, 60, function(...) args = pack(...) end)
    got, n = damage(Npc({}), 0.25)
    check(n == 1 and type(got) == "table" and next(got) == nil and log[1] == "setHealth:35",
        "alife damage: a share of full health off")
    check(args.n == 8 and args[2] == "att" and args[3] == "Torso_Upper" and args[4] == nil and args[5] == 35
        and args[6] == false and args[7] == nil and args[8] == false, "alife damage: recorded as an engine hit")
    damageStub(100, 60, function() error("boom") end)
    got = damage(Npc({}), 0.25)
    check(type(got) == "table" and next(got) == nil, "alife damage: a failing onEngineHit is caught")
    log = damageStub(100, 50)
    local npc = Npc({})
    got, n = damage(npc, 0.5)
    check(n == 1 and got.dead == true and #log == 0 and npc.log[1] == "Kill:att", "alife damage: none left kills")
end

local function damageBody()
    damageStub(nil, nil)
    local npc = Npc({ health = 0.8 })
    local got, n = damage(npc, 0.5)
    check(n == 1 and next(got) == nil and math.abs(npc.health - 0.3) < 1e-9, "alife damage: the body's, cap 1")
    npc = Npc({ health = 2 })
    got = damage(npc, 0.5)
    check(next(got) == nil and npc.health == 1, "alife damage: ... cap the body's own health when over 1")
    npc = Npc({ health = 0.5 })
    got = damage(npc, 0.5)
    check(got.dead == true and npc.log[1] == "Kill:att" and npc.health == 0.5, "alife damage: ... to 0 kills")
    got, n = damage(Npc({ health = 0 }), 0.5)
    check(got == nil and n == 1, "alife damage: ... nil on a dead body")
    got, n = damage(Npc({}), 0.5)
    check(got == nil and n == 1, "alife damage: ... nil without body health")
    damageStub(100, 0)
    npc = Npc({ health = 80 })
    damage(npc, 0.25)
    check(npc.health == 55, "alife damage: ... capped at A-Life's full health when known")
end

-- installALife ----------------------------------------------------------------------------------------------------

local function install()
    for _, installer in ipairs(SF._Npcs.installers) do
        if installer.name == "alife" then
            return pack(installer.fn())
        end
    end
end

local ALL = "Combat.resolveAttack,ModuleGunner.grazePlayer,Executor.woundPlayer,AudioPolicy.playFrom,"
    .. "SoundVolume.playSource,AIFence.weighBlow,AIFence.shield,HumanDamage.apply,HumanDamage.shielded,"
    .. "ProfileHydrator.plan,ProfileHydrator.apply,Animations.apply,HurtAnim.react,ModLootData.excludeExact"

local function installInert()
    ProjectALife = nil
    local printed = clearPrinted()
    local r = install()
    check(r and r.n == 0 and #printed == 0, "alife install: inert without A-Life")
    ProjectALife = "x"
    r = install()
    check(r.n == 0 and #printed == 0, "alife install: inert when ProjectALife isn't a table")
    ProjectALife = {}
    r = install()
    check(r.n == 0 and printed[1] == "[StyleFramework] npc_mod_patched mod=alife missing=" .. ALL,
        "alife install: logs every missing patch (got " .. tostring(printed[1]) .. ")")
end

-- Every hooked function: counts its calls and returns three values (the last nil) to pin arity through the wrap.
local function hooked(calls, name)
    return function(...)
        calls[name] = (calls[name] or 0) + 1
        return name, select("#", ...), nil
    end
end

local function fullALife(calls)
    local A = {}
    for owner, keys in pairs({ Combat = { "resolveAttack" }, ModuleGunner = { "grazePlayer" },
        Executor = { "woundPlayer" }, AudioPolicy = { "playFrom" }, SoundVolume = { "playSource" },
        AIFence = { "weighBlow", "shield" }, HumanDamage = { "apply", "shielded" },
        ProfileHydrator = { "plan", "apply" }, Animations = { "apply", "registerPreset" },
        HurtAnim = { "react" } }) do
        A[owner] = {}
        for _, key in ipairs(keys) do A[owner][key] = hooked(calls, owner .. "." .. key) end
    end
    A.ModLootData = { excludeExact = {} }
    return A
end

local function passes(calls, owner, key, ...)
    local fn = ProjectALife[owner][key]
    local r = pack(fn(...))
    local name = owner .. "." .. key
    check(r.n == 3 and r[1] == name and r[2] == select("#", ...) and calls[name] == 1,
        "alife install: " .. name .. " wrapped once, passing args and results through (got " .. r.n .. ", "
        .. tostring(r[2]) .. ", " .. tostring(calls[name]) .. ")")
end

local function installFull()
    local calls = {}
    local A = fullALife(calls)
    local originals = {}
    for owner, t in pairs(A) do for k, f in pairs(t) do originals[owner .. "." .. k] = f end end
    ProjectALife = A
    local printed = clearPrinted()
    install()
    check(printed[1] == "[StyleFramework] npc_mod_patched mod=alife missing=none", "alife install: all patched")
    check(A.Combat.resolveAttack ~= originals["Combat.resolveAttack"] and A.Animations.registerPreset
        == originals["Animations.registerPreset"], "alife install: wraps hooks in place, nothing else")
    passes(calls, "Combat", "resolveAttack", "actor", "shell", "x")
    passes(calls, "ModuleGunner", "grazePlayer", "shell", "x")
    passes(calls, "Executor", "woundPlayer", "victim", "w", "i", "part", "att", "x")
    passes(calls, "AudioPolicy", "playFrom", "src", "Hello", "x")
    passes(calls, "SoundVolume", "playSource", "cat", "src", "Hello", "x")
    passes(calls, "AIFence", "weighBlow", "shell", "by", "x")
    passes(calls, "AIFence", "shield", "shell", "part", "weapon", "x")
    passes(calls, "HumanDamage", "shielded", "target", "zone", "weapon", "x")
    passes(calls, "HumanDamage", "apply", "att", "target", "weapon", 1)
    passes(calls, "ProfileHydrator", "plan", { melee = "Base.Axe" }, "x")
    passes(calls, "ProfileHydrator", "apply", "shell", {}, "x")
    passes(calls, "Animations", "apply", nil, "hit_react", "x")
    passes(calls, "HurtAnim", "react", nil, "x")
end

local function installPartial()
    local calls = {}
    local A = fullALife(calls)
    A.Animations.registerPreset = nil
    A.ModLootData.excludeExact = "x"
    A.ModuleGunner = nil
    local animApply = A.Animations.apply
    ProjectALife = A
    local printed = clearPrinted()
    install()
    check(printed[1] == "[StyleFramework] npc_mod_patched mod=alife missing=ModuleGunner.grazePlayer,"
        .. "Animations.apply,ModLootData.excludeExact", "alife install: a partial A-Life logs what's missing (got "
        .. tostring(printed[1]) .. ")")
    check(A.Animations.apply == animApply and A.ModLootData.excludeExact == "x",
        "alife install: an incomplete Animations isn't wrapped; a non-table loot list isn't touched")
end

return function(t)
    check, SF = t.check, t.SF
    require "StyleFramework/SF_NpcMods"
    local saved, savedPrint = rawget(_G, "ProjectALife"), print
    print = function(s) lines[#lines + 1] = tostring(s) end
    local ok, err = pcall(function()
        factionNames()
        factionIds()
        healMissing()
        healBleeding()
        healOpen()
        healSticky()
        healFallback()
        damageMissing()
        damageALife()
        damageBody()
        installInert()
        installFull()
        installPartial()
    end)
    ProjectALife, print = saved, savedPrint
    if not ok then error(err, 0) end
end
