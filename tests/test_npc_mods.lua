-- NPC mod adapters: characterization of the Bandits adapter (SF_NpcBandits.lua: the kind's fighting, the installer's
-- hooks, inert without Bandits) and the faction apply lists (SF_NpcFactions.lua: SF.registerNpcApplyList,
-- SF.discoverNpcFactions). Extends test_08 (Bandits loadout and duels) and test_12 (apply lists, Echoes/A-Life
-- discovery) without repeating them: here every return's arity, the hooks' pass-through and the discovery order.
-- Loaded by tests/offline.lua, which passes a shared table: { check = check, SF = SF, ... }.
-- Every stubbed global and SF/Combat/Npcs field is put back at the end (also on error).

local GLOBALS = { "BanditUtils", "BanditZombie", "BanditBrain", "BanditPlayer", "BanditCustom", "Bandit",
    "BanditCompatibility", "PlayerDamageModel", "ZombieActions", "instanceof", "SandboxVars", "print" }

-- Replaces print (restored with the other globals) with a capture, returned.
local function capturePrint()
    local printed = {}
    print = function(message) printed[#printed + 1] = tostring(message) end
    return printed
end

local function pack(...)
    return { n = select("#", ...), ... }
end

-- Saves fields of each { owner, names } so restore() puts them back exactly (nil included).
local function saver(groups)
    local saved = {}
    for g, group in ipairs(groups) do
        saved[g] = {}
        for _, name in ipairs(group[2]) do saved[g][name] = rawget(group[1], name) end
    end
    return function()
        for g, group in ipairs(groups) do
            for _, name in ipairs(group[2]) do rawset(group[1], name, saved[g][name]) end
        end
    end
end

local function list(items)
    return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end

local function zombie(f)
    return {
        getVariableBoolean = function(_, name) return name == "Bandit" and f.bandit ~= false end,
        getModData = function() return f.modData or {} end,
        getX = function() return f.x or 0 end,
        getY = function() return f.y or 0 end,
        getZ = function() return f.z or 0 end,
    }
end

local function player(x, y, z, dead)
    return { getX = function() return x end, getY = function() return y end, getZ = function() return z end,
        isDead = function() return dead == true end }
end

-- Bandits' kind: fighting(zombie) -------------------------------------------------------------------------------

local function fightingIs(c, z, want, msg)
    local r = pack(c.fighting(z))
    c.check(r.n == 1 and r[1] == want, "npc mods: bandits fighting " .. msg)
end

local function fightingGates(c)
    BanditZombie = nil
    fightingIs(c, zombie({ modData = { brain = { tasks = { { action = "Smack" } } } } }), false,
        "is false without BanditZombie")
    BanditZombie = { GetAllB = function() return {} end, GetAllZ = function() return {} end }
    fightingIs(c, zombie({ bandit = false, modData = { brain = { tasks = { { action = "Smack" } } } } }), false,
        "is false for a body not flagged Bandit")
    fightingIs(c, zombie({ modData = {} }), false, "is false without a brain")
    fightingIs(c, zombie({ modData = { brain = "x" } }), false, "is false for a brain that isn't a table")
    fightingIs(c, zombie({ modData = { brain = {} } }), false, "is false with nothing near")
    fightingIs(c, zombie({ modData = { brain = { tasks = { { action = "Walk" }, { action = "Smack" } } } } }), true,
        "is true with a Smack task queued")
    BanditBrain = { Get = function() return { tasks = { { action = "Smack" } } } end }
    fightingIs(c, zombie({ modData = {} }), true, "reads BanditBrain.Get's brain first")
    BanditBrain = { Get = function() return nil end }
    fightingIs(c, zombie({ modData = { brain = { tasks = { { action = "Smack" } } } } }), true,
        "falls back to modData.brain when BanditBrain.Get has none")
    BanditBrain = nil
end

local function fightingBandits(c)
    local brain = { hostile = true }
    local others = {}
    local calls = {}
    BanditZombie = {
        GetAllB = function() calls[#calls + 1] = "B"; return others end,
        GetAllZ = function() calls[#calls + 1] = "Z"; return {} end,
    }
    local z = zombie({ modData = { brain = brain }, x = 10, y = 10, z = 1.7 })
    others[1] = { brain = brain, x = 10, y = 10, z = 1 }
    others[2] = { brain = { hostile = true }, x = 11, y = 10, z = 1 }
    others[3] = { brain = { hostile = false }, x = 20, y = 10, z = 1 }
    others[4] = { brain = { hostile = false }, x = 12, y = 12, z = 2 }
    others[5] = { x = 10, y = 10, z = 1 }
    fightingIs(c, z, false, "ignores itself, friends, far and other-floor enemies")
    c.check(table.concat(calls, ",") == "B,Z", "npc mods: bandits fighting scans bandits then zombies")
    others[6] = { brain = { hostile = false }, x = 14, y = 14, z = 1.9 }
    fightingIs(c, z, true, "is true with an enemy bandit within 6 tiles on its floor")
    others[6] = { brain = { hostile = false }, x = 14.3, y = 14.3, z = 1 }
    fightingIs(c, z, false, "is false for an enemy just past 6 tiles")
    calls = {}
    z = zombie({ modData = { brain = { tasks = { { action = "Smack" } } } } })
    fightingIs(c, z, true, "a Smack task answers before any scan")
    c.check(#calls == 0, "npc mods: bandits fighting with a Smack task scans nothing")
end

local function fightingPlayers(c)
    local players = { false, player(0, 0, 0, true), player(30, 0, 0), player(3, 3, 1) }
    BanditPlayer = { GetPlayers = function() return list(players) end }
    BanditZombie = { GetAllB = function() return {} end, GetAllZ = function() return {} end }
    fightingIs(c, zombie({ modData = { brain = { hostileP = true } } }), false,
        "skips missing, dead, far and other-floor players")
    players[5] = player(3, 3, 0.5)
    fightingIs(c, zombie({ modData = { brain = { hostileP = true } } }), true,
        "is true with a hostile-to player near")
    fightingIs(c, zombie({ modData = { brain = { hostileP = false } } }), false,
        "ignores players when not hostile to players")
    BanditPlayer = { GetPlayers = function() return nil end }
    fightingIs(c, zombie({ modData = { brain = { hostileP = true } } }), false, "copes with no player list")
    BanditPlayer = nil
    fightingIs(c, zombie({ modData = { brain = { hostileP = true } } }), false, "copes without BanditPlayer")
    BanditZombie.GetAllZ = function() return { a = { x = 50, y = 0, z = 0 }, b = { x = 2, y = -2, z = 0.2 } } end
    fightingIs(c, zombie({ modData = { brain = {} } }), true, "is true with a zombie near")
    BanditZombie.GetAllZ = function() return { { x = 2, y = -2, z = 1 } } end
    fightingIs(c, zombie({ modData = { brain = {} } }), false, "ignores a zombie on another floor")
end

-- Bandits' installer: inert without Bandits; the hooks, in order, passing arguments and results through --------

local function installer(Npcs, name)
    for _, entry in ipairs(Npcs.installers) do
        if entry.name == name then return entry.fn end
    end
end

local function stubBandits(log)
    local function rec(name, ...)
        log[#log + 1] = name .. ":" .. tostring((...))
    end
    BanditUtils = {}
    PlayerDamageModel = {
        BulletHit = function(...) rec("BulletHit", ...); return "b1", nil, "b3" end,
        MeleeHit = function(...) rec("MeleeHit", ...); return "m1", "m2" end,
        BareHandHit = function(...) rec("BareHandHit", ...); return nil, "h2" end,
    }
    BanditCompatibility = {
        PlayerVoiceSound = function(...) rec("voice", ...); return "v1", "v2" end,
        Splash = function(...) rec("splash", ...); return "s1" end,
        InstanceItem = function(ty) rec("item", ty); return "item:" .. ty, "x2", nil end,
    }
    ZombieActions = { Smack = {
        onStart = function(...) rec("onStart", ...); return true, "st2" end,
        onWorking = function(...) rec("onWorking", ...); return "w1", "w2" end,
    } }
    Bandit = {
        ApplyVisuals = function(...) rec("visuals", ...); return "a1", "a2" end,
        SetHands = function(_, ty) return BanditCompatibility.InstanceItem(ty), "h2" end,
        UpdateItemsToSpawnAtDeath = function(_, _, ty) return BanditCompatibility.InstanceItem(ty), nil, "u3" end,
    }
end

local function installInert(c)
    local before = { PlayerDamageModel = {}, BanditCompatibility = {} }
    local bm, bc = before.PlayerDamageModel, before.BanditCompatibility
    bm.MeleeHit = function() return 1 end
    BanditUtils, PlayerDamageModel, BanditCompatibility = nil, bm, bc
    local printed = capturePrint()
    local r = pack(c.install())
    c.check(r.n == 0 and #printed == 0 and PlayerDamageModel == bm and bm.MeleeHit() == 1,
        "npc mods: the Bandits installer is inert without Bandits (no hooks, no log)")
end

local function installHooks(c)
    local log = {}
    stubBandits(log)
    local printed = capturePrint()
    local r = pack(c.install())
    c.check(r.n == 0 and printed[#printed] == "[StyleFramework] npc_mod_patched mod=bandits missing=none",
        "npc mods: the Bandits installer patches all 11 hooks: " .. tostring(printed[#printed]))
    c.log = log
end

local function hooksDamage(c)
    local check, SF, log = c.check, c.SF, c.log
    local judge = {}
    SF._Combat.woundSide = function(p) return p.side end
    SF._Combat.hitOf = function(shooter, p, weapon, _, side, source) return { source = source, weapon = weapon } end
    SF.judgeHit = function(hit) judge[#judge + 1] = hit.source; return c.stop, c.share end
    SF.soak = function(p, share, fn, ...) log[#log + 1] = "soak:" .. share; return fn(...) end
    local pl = { side = true }
    c.stop, c.share = false, nil
    local r = pack(PlayerDamageModel.BulletHit("s", "gun", pl, "extra"))
    check(r.n == 3 and r[1] == "b1" and r[2] == nil and r[3] == "b3" and log[#log] == "BulletHit:s",
        "npc mods: a let-through BulletHit passes arguments and all results")
    c.share = 0.5
    r = pack(PlayerDamageModel.BulletHit("s", "gun", pl))
    check(r.n == 3 and log[#log - 1] == "soak:0.5", "npc mods: a soaked BulletHit goes through SF.soak")
    c.stop = true
    check(select("#", PlayerDamageModel.BulletHit("s", "gun", pl)) == 0
        and select("#", PlayerDamageModel.MeleeHit("s", pl, "w")) == 0
        and select("#", PlayerDamageModel.BareHandHit("s", pl)) == 0,
        "npc mods: a stopped Bandits hit on a player returns nothing")
    c.stop = false
    r = pack(PlayerDamageModel.MeleeHit("s", pl, "w"))
    local r2 = pack(PlayerDamageModel.BareHandHit("s", { side = nil }))
    check(r.n == 2 and r[2] == "m2" and r2.n == 2 and r2[1] == nil and r2[2] == "h2",
        "npc mods: let-through MeleeHit/BareHandHit return all results")
    check(table.concat(judge, ",") == "bandits,bandits,bandits,bandits,bandits,bandits",
        "npc mods: Bandits' player hits ask the guards with source bandits (not for an unwounded side)")
end

local function hooksMute(c)
    local check, SF = c.check, c.SF
    SF.justStopped = function(p) return p == "hurt" end
    check(select("#", BanditCompatibility.PlayerVoiceSound("hurt")) == 0
        and select("#", BanditCompatibility.Splash("hurt")) == 0,
        "npc mods: voice and splash are muted after a stopped hit")
    local r = pack(BanditCompatibility.PlayerVoiceSound("ok", 2))
    check(r.n == 2 and r[2] == "v2" and c.log[#c.log] == "voice:ok"
        and select("#", BanditCompatibility.Splash("ok")) == 1,
        "npc mods: voice and splash otherwise pass through")
end

local function hooksSmack(c)
    local check, SF = c.check, c.SF
    local Smack = ZombieActions.Smack
    SF.npcReacting = function(b) return b == "reacting" end
    local r = pack(Smack.onStart("reacting", {}))
    check(r.n == 1 and r[1] == false, "npc mods: Smack.onStart waits (false) while the bandit reacts")
    r = pack(Smack.onStart("b", {}))
    check(r.n == 2 and r[1] == true and r[2] == "st2", "npc mods: Smack.onStart otherwise passes all results")
    r = pack(Smack.onWorking({}, nil))
    check(r.n == 2 and r[2] == "w2", "npc mods: Smack.onWorking off the hit frame passes all results")
end

local function hooksDuel(c)
    local check = c.check
    instanceof = function(o, cls) return type(o) == "table" and o.cls == cls end
    local weapon = { cls = "HandWeapon", getMaxRange = function() return 1.5 end }
    local enemy = { getX = function() return 1 end, getY = function() return 0 end,
        getModData = function() return {} end }
    local bandit = { getBumpType = function() return "Smack1" end, getVariableBoolean = function() return true end,
        getPrimaryHandItem = function() return weapon end, getX = function() return 0 end,
        getY = function() return 0 end, getModData = function() return {} end }
    BanditZombie = { Cache = { [5] = enemy } }
    local seen
    c.stop = true
    local onWorking = c.hookedOnWorking
    c.origWorking = function(_, task) seen = BanditZombie.Cache[task.eid]; return "r1", "r2" end
    local r = pack(onWorking(bandit, { anim = "Smack1", eid = 5 }, "x"))
    check(r.n == 1 and r[1] == "r1" and seen == nil and BanditZombie.Cache[5] == enemy,
        "npc mods: a stopped duel swing runs with the victim hidden, returning one result")
    c.stop = false
    r = pack(onWorking(bandit, { anim = "Smack1", eid = 5 }))
    check(r.n == 2 and seen == enemy, "npc mods: a let-through duel swing passes all results")
    c.stop = true
    c.origWorking = function() error("boom", 0) end
    local ok, err = pcall(onWorking, bandit, { anim = "Smack1", eid = 5 })
    check(not ok and err == "boom" and BanditZombie.Cache[5] == enemy,
        "npc mods: a failing stopped swing puts the victim back and raises the error as is")
end

local function hooksItems(c)
    local check, Npcs = c.check, c.Npcs
    local issued = {}
    Npcs.weaponOfType = function(ty) return ty == "W" end
    Npcs.issue = function(item, owner) issued[#issued + 1] = tostring(item) .. "@" .. tostring(owner) end
    local r = pack(BanditCompatibility.InstanceItem("W", "more"))
    check(r.n == 3 and r[1] == "item:W" and r[2] == "x2" and issued[1] == "item:W@nil",
        "npc mods: InstanceItem passes all results and issues a registered weapon")
    r = pack(BanditCompatibility.InstanceItem("P"))
    check(r.n == 3 and #issued == 1, "npc mods: InstanceItem doesn't issue an unregistered type")
    local z = zombie({ modData = { brain = { fullname = "Ann", bid = 2 } } })
    r = pack(Bandit.SetHands(z, "W"))
    check(r.n == 2 and r[2] == "h2" and issued[2] == "item:W@Ann|2",
        "npc mods: SetHands issues the bandit's weapon to it, passing all results")
    r = pack(Bandit.SetHands(z, "P"))
    check(r.n == 2 and #issued == 2, "npc mods: SetHands passes an unregistered type straight through")
    r = pack(Bandit.UpdateItemsToSpawnAtDeath(z, { id = "Bo", bid = 3 }, "W"))
    local r2 = pack(Bandit.UpdateItemsToSpawnAtDeath(z, nil, "W"))
    check(r.n == 3 and r[3] == "u3" and issued[3] == "item:W@Bo|3" and r2.n == 3 and issued[4] == "item:W@Ann|2",
        "npc mods: UpdateItemsToSpawnAtDeath issues to the given brain, else the body's, passing all results")
    r = pack(Bandit.ApplyVisuals(z, nil, "x"))
    check(r.n == 2 and r[2] == "a2" and c.log[#c.log] == "visuals:" .. tostring(z),
        "npc mods: ApplyVisuals passes arguments and all results")
end

local function installAndHook(c)
    installInert(c)
    installHooks(c)
    hooksDamage(c)
    hooksMute(c)
    hooksSmack(c)
    hooksItems(c)
end

-- Duel hooks need the hit frame's original swing swappable: install over a forwarding onWorking.
local function installDuel(c)
    local log = {}
    stubBandits(log)
    ZombieActions.Smack.onWorking = function(...) return c.origWorking(...) end
    c.install()
    c.hookedOnWorking = ZombieActions.Smack.onWorking
    hooksDuel(c)
    stubBandits(log)
    ZombieActions, Bandit.SetHands = nil, nil
    local printed = capturePrint()
    c.install()
    c.check(printed[#printed] == "[StyleFramework] npc_mod_patched mod=bandits missing=Smack.onStart,Smack.onWorking,"
        .. "Bandit.SetHands", "npc mods: the Bandits installer logs its missing hooks in order")
end

local function banditsSuite(T)
    local SF = require "StyleFramework/SF_NpcMods"
    local Npcs, Combat = SF._Npcs, SF._Combat
    local c = { check = T.check, T = T, SF = SF, Npcs = Npcs, fighting = Combat.kinds.bandits.fighting,
        install = installer(Npcs, "bandits") }
    local restore = saver({ { _G, GLOBALS }, { SF, { "judgeHit", "justStopped", "npcReacting", "soak" } },
        { Combat, { "woundSide", "hitOf" } }, { Npcs, { "weaponOfType", "issue" } } })
    local ok, err = pcall(function()
        BanditBrain = nil
        fightingGates(c)
        fightingBandits(c)
        fightingPlayers(c)
        installAndHook(c)
        installDuel(c)
    end)
    restore()
    if not ok then error(err, 0) end
end

-- SF.registerNpcApplyList(id, def) ----------------------------------------------------------------------------

local ID_MSG = "StyleFramework.registerNpcApplyList: id must be letters, digits, _ . : - (at most 64)"

local function registerRejects(c)
    local check, SF = c.check, c.SF
    for i, id in ipairs({ 5, "", "has space", "bad/char", string.rep("a", 65), {} }) do
        local ok, err = pcall(SF.registerNpcApplyList, id, { name = "x" })
        check(not ok and err == ID_MSG, "npc mods: registerNpcApplyList rejects bad id #" .. i .. ": " .. tostring(err))
    end
    local ok, err = pcall(SF.registerNpcApplyList)
    check(not ok and err == ID_MSG, "npc mods: registerNpcApplyList rejects a missing id")
    local function caller(id)
        local d = SF.registerNpcApplyList(id)
        return d
    end
    ok, err = pcall(caller, "no way")
    check(not ok and tostring(err):match("test_npc_mods%.lua:%d+: (.*)$") == ID_MSG,
        "npc mods: registerNpcApplyList blames its caller's line: " .. tostring(err))
end

local function registerDefaults(c)
    local check, SF = c.check, c.SF
    local long = "sfnm_" .. string.rep("z", 59)
    local r = pack(SF.registerNpcApplyList(long))
    local d = r[1]
    check(r.n == 1 and d.id == long and d.name == long and d.description == "" and d.sandbox == nil
        and d.sandboxOption == nil and table.concat(d.colour, ",") == "0.55,0.75,1",
        "npc mods: registerNpcApplyList fills defaults (64-char id accepted)")
    d = SF.registerNpcApplyList("sfnm_Ok-1.2:x", "not a table")
    check(d.name == "sfnm_Ok-1.2:x" and SF.getNpcApplyList("sfnm_Ok-1.2:x") == d,
        "npc mods: registerNpcApplyList treats a non-table def as empty")
    d = SF.registerNpcApplyList("sfnm_empty_opt", { sandboxOption = "" })
    check(d.sandboxOption == nil and d.sandbox == nil, "npc mods: an empty sandboxOption is ignored")
end

local function registerSandbox(c)
    local check, SF = c.check, c.SF
    local colour, fn = { 1, 0, 0 }, function() return "k:v" end
    local d = SF.registerNpcApplyList("sfnm_full", { name = "Full", description = "D", colour = colour,
        sandbox = fn, sandboxOption = "SfnmPage.Full" })
    check(d.name == "Full" and d.description == "D" and d.colour == colour and d.sandbox == fn
        and d.sandboxOption == "SfnmPage.Full" and SF.getSandboxFactionOptions()["SfnmPage.Full"] == "sfnm_full",
        "npc mods: registerNpcApplyList keeps a given sandbox function and registers its option")
    d = SF.registerNpcApplyList("sfnm_reader", { sandboxOption = "SfnmPage.Reader", sandbox = "not fn" })
    SandboxVars = { SfnmPage = { Reader = "a:b" } }
    local got = d.sandbox()
    SandboxVars = nil
    check(got == "a:b" and d.sandbox() == "", "npc mods: a sandboxOption reads SandboxVars (\"\" without)")
    d = SF.registerNpcApplyList("sfnm_nodot", { sandboxOption = "NoDot" })
    check(d.sandbox == nil and d.sandboxOption == "NoDot" and SF.isSandboxFactionOption("NoDot"),
        "npc mods: a sandboxOption without a page has no reader but is still registered")
end

local function registerOrder(c)
    local check, SF = c.check, c.SF
    local a1 = SF.registerNpcApplyList("sfnm_order_a", { name = "A1" })
    SF.registerNpcApplyList("sfnm_order_b")
    local a2 = SF.registerNpcApplyList("sfnm_order_a", { name = "A2" })
    local ids = {}
    for _, d in ipairs(SF.getNpcApplyLists()) do
        if d.id:find("^sfnm_order_") then ids[#ids + 1] = d.id .. "=" .. d.name end
    end
    check(a1 ~= a2 and SF.getNpcApplyList("sfnm_order_a") == a2
        and table.concat(ids, ",") == "sfnm_order_a=A2,sfnm_order_b=sfnm_order_b",
        "npc mods: re-registering a list replaces it in its first place")
end

-- SF.discoverNpcFactions(): kinds' lists, live NPCs, custom and saved keys; first name wins; sorted -------------

local function fixtureKinds()
    local kinds = {
        sfnm_k1 = { present = function() return true end, factions = function()
            return { { id = "b", name = "Bee" }, "a", { name = "no id" }, 7, { id = "b", name = "Dup" },
                { id = 3, name = "" } }
        end },
        sfnm_k2 = { present = function() return false end, factions = function() return { "never" } end },
        sfnm_k3 = { present = function() error("present") end, factions = function() return { "never" } end },
        sfnm_k4 = { present = function() return true end, factions = function() error("factions") end },
        sfnm_k5 = { present = function() return true end },
        sfnm_k6 = { present = function() return true end, factions = function() return "str" end },
        sfnm_k7 = { factions = function() return { "never" } end },
    }
    return kinds, { "sfnm_k1", "sfnm_missing", "sfnm_k2", "sfnm_k3", "sfnm_k4", "sfnm_k5", "sfnm_k6", "sfnm_k7" }
end

local function fixtureNpcs(SF)
    local live = { { "sfnm_k1:a", "a", "sfnm_k1", "Live A" }, { "sfnm_live:l1", "l1", "sfnm_live", "Live One" },
        { nil, nil, "sfnm_live", "none" }, { "sfnm_live:l2", "l2", nil, "no kind" } }
    SF.forEachNpc = function(fn)
        for i = 1, #live do fn(i) end
        error("scan")
    end
    SF.npcFaction = function(i) return unpack(live[i], 1, 4) end
end

local function discovered(SF, prefix)
    local r = pack(SF.discoverNpcFactions())
    local out = {}
    for _, f in ipairs(r[1]) do
        if f.kind:find(prefix, 1, true) == 1 then
            out[#out + 1] = f.key .. "=" .. f.name .. "/" .. f.kindLabel .. "/" .. type(f.id) .. ":" .. f.id
        end
    end
    return table.concat(out, "|"), r.n
end

local function discoverSources(c)
    local check, SF, Combat = c.check, c.SF, c.SF._Combat
    Combat.kinds, Combat.kindOrder = fixtureKinds()
    fixtureNpcs(SF)
    SF.addCustomNpcFaction("sfnm_c", "c1", "Custom")
    SF.addCustomNpcFaction("sfnm_k1", "b", "Custom B")
    SF.registerNpcApplyList("sfnm_saved")
    for _, key in ipairs({ "sfnm_s:z9", "sfnm_k1:a", "nocolon", "sfnm_s:" }) do
        SF.setNpcApplyListFaction("sfnm_saved", key, true)
    end
    local got, n = discovered(SF, "sfnm_")
    check(n == 1 and got == "sfnm_c:c1=Custom/sfnm_c/string:c1|sfnm_k1:3=3/sfnm_k1/string:3|"
        .. "sfnm_k1:a=a/sfnm_k1/string:a|sfnm_k1:b=Bee/sfnm_k1/string:b|sfnm_live:l1=Live One/sfnm_live/string:l1|"
        .. "sfnm_s:z9=z9/sfnm_s/string:z9", "npc mods: discoverNpcFactions sources, first name wins, sorted: " .. got)
    SF.clearNpcApplyList("sfnm_saved")
end

local function discoverBandits(c)
    local check, SF = c.check, c.SF
    BanditUtils = {}
    local loaded = 0
    BanditCustom = { Load = function() loaded = loaded + 1 end, ClanGetAllSorted = function()
        return { [1] = { general = { name = "Alpha" } }, [2] = { general = { name = "" } }, x = "junk" }
    end }
    local got = discovered(SF, "bandits")
    check(got == "bandits:2=2/Bandits/string:2|bandits:1=Alpha/Bandits/string:1|bandits:x=x/Bandits/string:x"
        and loaded == 1, "npc mods: discoverNpcFactions reads Bandits' clans once Bandits is loaded: " .. got)
    BanditUtils = nil
    check(discovered(SF, "bandits") == "", "npc mods: discoverNpcFactions skips Bandits when it isn't loaded")
end

local function factionsSuite(T)
    local SF = require "StyleFramework/SF_NpcFactions"
    require "StyleFramework/SF_NpcMods"
    local c = { check = T.check, SF = SF }
    local restore = saver({ { _G, GLOBALS }, { SF, { "forEachNpc", "npcFaction" } },
        { SF._Combat, { "kinds", "kindOrder" } } })
    local ok, err = pcall(function()
        registerRejects(c)
        registerDefaults(c)
        registerSandbox(c)
        registerOrder(c)
        discoverBandits(c)
        discoverSources(c)
    end)
    restore()
    if not ok then error(err, 0) end
end

return function(T)
    banditsSuite(T)
    factionsSuite(T)
end
