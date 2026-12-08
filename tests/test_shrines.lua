-- Characterization tests of the shrine summon system (SF.summonCharacter, SF.listSummonTargets): named NPCs (roll,
-- teleport, refusals), online players (the MP relay command and its args, the local prompt, the direct teleport),
-- every return's values and arity, and what is logged. Loaded by tests/offline.lua (T: check).
-- The globals (isClient, sendClientCommand, ZombRand, getOnlinePlayers) and SF fields it patches (_ShrineUI,
-- _Abilities.log, forEachNpc, npcId, npcKind) are put back at the end, also on error.

local check, SF

local GLOBALS = { "isClient", "sendClientCommand", "ZombRand", "getOnlinePlayers" }
local SF_FIELDS = { "_ShrineUI", "forEachNpc", "npcId", "npcKind" }

-- The values and their count, so a trailing nil shows up.
local function pack(...)
    return { n = select("#", ...), ... }
end

local function same(r, n, a, b)
    return r.n == n and r[1] == a and r[2] == b
end

local function requester()
    return { getX = function() return 100.7 end, getY = function() return 200.2 end,
        getZ = function() return 1.9 end }
end

-- A character moved with teleportTo (or, with setters = true, with setX..setLz); .at holds where it went.
local function mover(setters)
    local m = { at = {} }
    m.isDead = function() return false end
    if setters then
        for _, k in ipairs({ "X", "Y", "Z", "Lx", "Ly", "Lz" }) do
            m["set" .. k] = function(_, v) m.at[k] = v end
        end
    else
        m.teleportTo = function(_, x, y, z) m.at = { X = x, Y = y, Z = z } end
    end
    return m
end

local function npcTarget(ref)
    return { id = "npc:1", kind = "npc", name = "Jane Doe", ref = ref }
end

local logged
local function lastLog()
    return logged[#logged] or {}
end

local function refusals()
    local p = requester()
    local r = pack(SF.summonCharacter(nil, npcTarget(mover())))
    check(same(r, 2, false, "No target selected."), "summon: no requester -> (false, No target selected.)")
    r = pack(SF.summonCharacter(p, nil))
    check(same(r, 2, false, "No target selected."), "summon: no target -> (false, No target selected.)")
    local dead = mover()
    dead.isDead = function() return true end
    r = pack(SF.summonCharacter(p, npcTarget(dead), { rollFn = function() return 0 end }))
    check(same(r, 2, false, "Jane Doe is no longer alive."), "summon: a dead NPC is refused with its message")
    r = pack(SF.summonCharacter(p, npcTarget(nil)))
    check(same(r, 2, false, "Jane Doe is no longer alive."), "summon: an NPC with no ref is refused")
    r = pack(SF.summonCharacter(p, { kind = "other", name = "X", ref = mover() }))
    check(same(r, 2, false, "Unable to summon target."), "summon: an unknown kind -> (false, Unable to summon target.)")
    r = pack(SF.summonCharacter(p, { kind = "player", name = "Bob" }))
    check(same(r, 2, false, "Unable to summon target."), "summon: an offline player with no ref is refused")
end

local function npcRolls()
    local p = requester()
    local m = mover()
    logged = {}
    local r = pack(SF.summonCharacter(p, npcTarget(m), { npcSuccessChance = 60, rollFn = function() return 60 end }))
    check(same(r, 2, false, "The summoning failed (Jane Doe resisted the call).") and m.at.X == nil,
        "summon: an NPC roll >= chance fails with its message and no teleport")
    local f = lastLog()
    check(f.event == "shrine_summon_failed" and f.fields.target == "Jane Doe" and f.fields.kind == "npc"
        and f.fields.roll == 60 and f.fields.chance == 60, "summon: a failed NPC roll is logged with roll and chance")
    r = pack(SF.summonCharacter(p, npcTarget(m), { npcSuccessChance = 60, rollFn = function() return 59 end }))
    check(same(r, 2, true, "Jane Doe has been summoned to the shrine!"), "summon: an NPC roll < chance succeeds")
    check(m.at.X == 101.5 and m.at.Y == 200.5 and m.at.Z == 1, "summon: the NPC is teleported next to the shrine")
    f = lastLog()
    check(f.event == "shrine_summon_succeeded" and f.fields.x == 100 and f.fields.y == 200 and f.fields.z == 1
        and f.fields.kind == "npc", "summon: a summoned NPC is logged with where")
end

local function npcDefaults()
    local p = requester()
    local r
    -- Default chance 60 and the ZombRand roll; a chance function.
    _G.ZombRand = function() return 59 end
    r = pack(SF.summonCharacter(p, npcTarget(mover())))
    check(same(r, 2, true, "Jane Doe has been summoned to the shrine!"), "summon: default chance 60, ZombRand 59 wins")
    _G.ZombRand = function() return 60 end
    r = pack(SF.summonCharacter(p, npcTarget(mover()), {}))
    check(same(r, 2, false, "The summoning failed (Jane Doe resisted the call)."), "summon: ZombRand 60 fails")
    r = pack(SF.summonCharacter(p, npcTarget(mover()), { npcSuccessChance = function() return 61 end }))
    check(r[1] == true, "summon: npcSuccessChance may be a function")
    local s = mover(true)
    SF.summonCharacter(p, npcTarget(s), { rollFn = function() return 0 end })
    check(s.at.X == 101.5 and s.at.Y == 200.5 and s.at.Z == 1 and s.at.Lx == 101.5 and s.at.Ly == 200.5
        and s.at.Lz == 1, "summon: without teleportTo the NPC is moved with setX..setLz")
end

local function relay()
    local p = requester()
    local sent
    _G.isClient = function() return true end
    _G.sendClientCommand = function(...) sent = pack(...) end
    logged = {}
    local bob = { kind = "player", name = "Bob", ref = mover() }
    local r = pack(SF.summonCharacter(p, bob))
    check(same(r, 2, true, "Summon request sent to Bob."), "summon: an MP player request returns its message")
    check(sent and sent.n == 4 and sent[1] == p and sent[2] == "StyleFramework" and sent[3] == "shrineSummonRequest",
        "summon: the request is relayed as StyleFramework/shrineSummonRequest")
    local a = sent and sent[4] or {}
    check(a.targetUsername == "Bob" and a.x == 100.7 and a.y == 200.2 and a.z == 1 and a.allowDecline == true,
        "summon: the relayed args are targetUsername, x, y, floored z, allowDecline")
    local n = 0
    for _ in pairs(a) do n = n + 1 end
    check(n == 5, "summon: the relayed args have exactly 5 fields")
    local f = lastLog()
    check(f.event == "shrine_summon_sent" and f.fields.allowDecline == "true" and f.fields.kind == "player",
        "summon: a relayed request is logged")
    r = pack(SF.summonCharacter(p, bob, { allowDecline = false }))
    check(same(r, 2, true, "Summoning Bob...") and sent[4].allowDecline == false,
        "summon: allowDecline = false relays a forced summon")
    -- resolveBool quirk (kept): a function returning false gives the default (true).
    r = pack(SF.summonCharacter(p, bob, { allowDecline = function() return false end }))
    check(same(r, 2, true, "Summon request sent to Bob."), "summon: an allowDecline function giving false -> default")
    check(bob.ref.at.X == nil, "summon: a relayed request does not teleport locally")
    _G.sendClientCommand = nil
    r = pack(SF.summonCharacter(p, bob, { allowDecline = false }))
    check(same(r, 2, true, "Bob has been summoned!"), "summon: without sendClientCommand the client falls back")
end

local function direct()
    local p = requester()
    local prompted
    SF._ShrineUI = { promptSummon = function(...) prompted = pack(...) end }
    local bob = { kind = "player", name = "Bob", ref = mover() }
    local r = pack(SF.summonCharacter(p, bob))
    check(same(r, 2, true, "Summon request sent to Bob."), "summon: SP with a prompt returns the request message")
    check(prompted and prompted.n == 5 and prompted[1] == p and prompted[2] == bob.ref and prompted[3] == 100.7
        and prompted[4] == 200.2 and prompted[5] == 1 and bob.ref.at.X == nil,
        "summon: SP asks the target through SF._ShrineUI.promptSummon(requester, ref, x, y, z)")
    r = pack(SF.summonCharacter(p, bob, { allowDecline = false }))
    check(same(r, 2, true, "Bob has been summoned!") and bob.ref.at.X == 101.5 and bob.ref.at.Y == 200.5,
        "summon: SP without decline teleports the player")
    SF._ShrineUI = nil
    local amy = { kind = "player", name = "Amy", ref = mover() }
    r = pack(SF.summonCharacter(p, amy))
    check(same(r, 2, true, "Amy has been summoned!") and amy.ref.at.Z == 1, "summon: SP without a prompt teleports")
end

local function named(first, last, user)
    return {
        isDead = function() return false end,
        getDescriptor = function()
            return { getForename = function() return first end, getSurname = function() return last end }
        end,
        getUsername = user and function() return user end or nil,
    }
end

local function targets()
    local p = requester()
    local zed, al, me = named("", "", "zed"), named("", "", "Al"), p
    _G.getOnlinePlayers = function()
        local list = { me, zed, al, al }
        return { size = function() return #list end, get = function(_, i) return list[i + 1] end }
    end
    local npcs = { named(" Bea ", "", nil), named("", "", nil), named("Cy", "Lo", nil) }
    SF.forEachNpc = function(fn) for _, n in ipairs(npcs) do fn(n) end end
    SF.npcId = function(n) return n == npcs[1] and 7 or 9 end
    SF.npcKind = function() return "bandit" end
    local out = SF.listSummonTargets(p)
    local got = {}
    for i, t in ipairs(out) do got[i] = t.id .. "|" .. t.label end
    check(table.concat(got, ",") == "player:Al|Al [Player],player:zed|zed [Player],npc:7|Bea [NPC - bandit],"
        .. "npc:9|Cy Lo [NPC - bandit]", "summon targets: players first, by name, deduped; named NPCs only: "
        .. table.concat(got, ","))
    check(out[1].kind == "player" and out[1].name == "Al" and out[1].ref == al and out[3].ref == npcs[1],
        "summon targets: entries carry kind, name and ref")
end

local function run()
    local saved, savedSF = {}, {}
    for _, k in ipairs(GLOBALS) do saved[k] = rawget(_G, k) end
    for _, k in ipairs(SF_FIELDS) do savedSF[k] = SF[k] end
    local ab = SF._Abilities
    local savedLog = ab and ab.log
    if ab then ab.log = function(event, fields) logged[#logged + 1] = { event = event, fields = fields } end end
    logged = {}
    _G.isClient, _G.sendClientCommand, _G.getOnlinePlayers = nil, nil, nil
    local ok, err = pcall(function()
        refusals()
        npcRolls()
        npcDefaults()
        _G.ZombRand = nil
        relay()
        _G.isClient = nil
        direct()
        targets()
    end)
    for _, k in ipairs(GLOBALS) do rawset(_G, k, saved[k]) end
    for _, k in ipairs(SF_FIELDS) do SF[k] = savedSF[k] end
    if ab then ab.log = savedLog end
    check(ab ~= nil, "summon: SF._Abilities is loaded so logging can be checked")
    check(ok, "summon: tests ran without error: " .. tostring(err))
end

-- SF_Summon.lua loaded on its own (the game auto-loads it after SF_Shrines.lua) defines nothing.
local function standalone(shared)
    local chunk = loadfile(shared .. "StyleFramework/SF_Summon.lua")
    local before = {}
    for k in pairs(_G) do before[k] = true end
    local mod = chunk and chunk()
    local added = {}
    for k in pairs(_G) do
        if not before[k] then added[#added + 1] = tostring(k) end
    end
    check(type(mod) == "table" and type(mod.setup) == "function", "summon module: returns { setup }")
    check(#added == 0, "summon module: loading it alone adds no globals: " .. table.concat(added, ","))
    check(require "StyleFramework/SF_Summon" ~= mod and SF.summonCharacter ~= nil,
        "summon module: a fresh load does not disturb the SF_Shrines.lua setup")
end

-- SF.registerShrine: the bad-argument error (at the caller), the defaults, which actions are kept, re-registering.
local function badRegistrations()
    for i, args in ipairs({ { nil, {} }, { 5, {} }, { "", {} }, { "x" }, { "x", "def" } }) do
        local ok, err = pcall(function() SF.registerShrine(args[1], args[2]) end)
        check(not ok and tostring(err):match("test_shrines%.lua:%d+: StyleFramework%.registerShrine: expected "
            .. "%(id, table%)$") ~= nil, "register shrine: bad arguments #" .. i .. " error at the caller")
    end
end

local function registerDefaults()
    logged = {}
    local r = pack(SF.registerShrine("tsh_a", { sprites = "nope", spritePrefix = 5, extra = 1 }))
    local d = r[1]
    check(r.n == 1 and type(d) == "table" and d == SF.getShrine("tsh_a"), "register shrine: returns the shrine")
    check(d.id == "tsh_a" and d.name == "tsh_a" and d.description == "" and d.spritePrefix == nil
        and d.extra == nil and next(d.spriteSet) == nil and #d.actions == 0 and next(d.actionsById) == nil,
        "register shrine: defaults (name = id, empty description, no prefix, no sprites or actions)")
    check(#d.colour == 3 and d.colour[1] == 0.7 and d.colour[2] == 0.85 and d.colour[3] == 1.0
        and d.aura == nil and d.onPickup == nil and d.onPlace == nil, "register shrine: default colour")
    check(lastLog().event == "shrine_registered" and lastLog().fields.id == "tsh_a"
        and lastLog().fields.actions == 0, "register shrine: logs shrine_registered with its action count")
end

local function registerGiven()
    local colour, aura = { 1, 0, 0 }, { light = {} }
    local function pick() end
    local function place() end
    local good, also = { id = "go", name = "Go" }, { id = "go", name = "Again" }
    local d = SF.registerShrine("tsh_b", { name = "B", description = "Desc", colour = colour, spritePrefix = "tsh_b_",
        sprites = { "s1", "s2" }, aura = aura, onPickup = pick, onPlace = place,
        actions = { good, "bad", { id = 5 }, { name = "no id" }, also } })
    check(d.name == "B" and d.description == "Desc" and d.colour == colour and d.spritePrefix == "tsh_b_"
        and d.aura == aura and d.onPickup == pick and d.onPlace == place, "register shrine: given fields are kept")
    check(d.spriteSet.s1 == true and d.spriteSet.s2 == true and #d.actions == 2 and d.actions[1] == good
        and d.actions[2] == also and d.actionsById.go == also, "register shrine: sprites; only actions with an id")
    check(lastLog().fields.actions == 2, "register shrine: the logged count is the kept actions")
end

local function reRegister()
    local first = SF.getShrine("tsh_a")
    local again = SF.registerShrine("tsh_a", { name = "A2" })
    local list = SF.getShrines()
    check(again ~= first and again.name == "A2" and #list == 2 and list[1] == again and list[2].id == "tsh_b",
        "register shrine: re-registering replaces it in place")
    check(SF.registerShrine("tsh_c", {}).colour ~= SF.registerShrine("tsh_d", {}).colour,
        "register shrine: each shrine gets its own default colour table")
end

local function registration()
    local SH = SF._Shrines
    local ab = SF._Abilities
    local savedLog = ab and ab.log
    if ab then ab.log = function(event, fields) logged[#logged + 1] = { event = event, fields = fields } end end
    SH.reset()
    local ok, err = pcall(function()
        badRegistrations()
        registerDefaults()
        registerGiven()
        reRegister()
    end)
    SH.reset()
    if ab then ab.log = savedLog end
    check(ok, "register shrine: tests ran without error: " .. tostring(err))
end

return function(T)
    check = T.check
    SF = require "StyleFramework/SF_Shrines"
    standalone(T.shared)
    run()
    registration()
end
