-- Characterization tests of SF_FastTravel.lua's travel lifecycle (SF.startFastTravel, SF.cancelFastTravel), its
-- multiplayer effects (sf:ft_start, sf:ft_cancel, sf:ft_complete: server and show) and FT.tick (fatal
-- interruptions, completion: teleport, cost, cooldown, hooks, logs; the local caster's walk cancel): every return's
-- values and arity. tests/test_11_sneak.lua keeps the single-player happy path and anchor CRUD; this adds the rest.
-- Loaded by tests/offline.lua (T: check, SF, now, advanceClock). Stubs isClient, isServer and sendServerCommand,
-- and SF._Abilities (to catch the log); all put back at the end (also on error).

local check, SF, FT, T

local function pack(...)
    return { n = select("#", ...), ... }
end

local function Caster(id)
    local c = { x = 10.5, y = 20.5, z = 0, md = {}, id = id or 701, stats = { ENDURANCE = 0.8, FATIGUE = 0.1 } }
    function c:getX() return self.x end
    function c:getY() return self.y end
    function c:getZ() return self.z end
    function c:getModData() return self.md end
    function c:isDead() return self.dead == true end
    function c:getVehicle() return self.vehicle end
    function c:isLocalPlayer() return self.remote ~= true end
    function c:isPlayerMoving() return self.moving == true end
    function c:getOnlineID() return self.id end
    function c:teleportTo(x, y, z) self.x, self.y, self.z = x, y, z end
    function c:getStats()
        local s = self.stats
        return { get = function(_, k) return s[k] end, set = function(_, k, v) s[k] = v end }
    end
    return c
end

-- Registers provider id with every hook pushing "<hook>:<detail>" into ev; extra fields override.
local function register(id, ev, extra)
    local def = { castSeconds = 2, cooldown = 5, fatigue = 0.5,
        known = function(c) return c.knows ~= false end,
        onStart = function(_, from, to) ev[#ev + 1] = "onStart:" .. from.x .. "," .. to.x end,
        onComplete = function(_, from, to) ev[#ev + 1] = "onComplete:" .. from.x .. "," .. to.x end,
        onCancel = function(_, why) ev[#ev + 1] = "onCancel:" .. why end,
        showStart = function(_, from, to) ev[#ev + 1] = "showStart:" .. from.x .. "," .. to.x end,
        showComplete = function(_, from, to, data)
            ev[#ev + 1] = "showComplete:" .. from.x .. "," .. to.x .. "," .. tostring(data.name)
        end,
        showCancel = function(_, why) ev[#ev + 1] = "showCancel:" .. why end,
    }
    for k, v in pairs(extra or {}) do def[k] = v end
    return SF.registerFastTravel(id, def)
end

local function refusal(r, why, msg)
    check(r.n == 2 and r[1] == false and r[2] == why, "fast travel: startFastTravel refuses " .. msg .. " (false, "
        .. why .. "): " .. tostring(r[1]) .. "," .. tostring(r[2]) .. " n=" .. r.n)
end

local function startRefusals(logs)
    local ev = {}
    register("sfx_ft", ev)
    register("sfx_ft_car", ev, { allowInVehicle = true, known = false })
    local c = Caster()
    local to = { x = 30.5, y = 40.5, z = 0, name = "Camp" }
    refusal(pack(SF.startFastTravel(c, "sfx_none", to)), "unknown_provider", "an unknown provider")
    refusal(pack(SF.startFastTravel(nil, "sfx_ft", to)), "dead", "no character")
    c.dead = true
    refusal(pack(SF.startFastTravel(c, "sfx_ft", to)), "dead", "a dead caster")
    c.dead, c.vehicle = false, {}
    refusal(pack(SF.startFastTravel(c, "sfx_ft", to)), "in_vehicle", "a caster in a vehicle")
    refusal(pack(SF.startFastTravel(c, "sfx_ft_car", 999)), "no_anchor", "an unknown anchor id (vehicle allowed)")
    c.vehicle, c.knows = nil, false
    refusal(pack(SF.startFastTravel(c, "sfx_ft", to)), "not_known", "a caster who doesn't know it")
    c.knows = nil
    register("sfx_ft_err", ev, { known = function() error("boom") end })
    refusal(pack(SF.startFastTravel(c, "sfx_ft_err", to)), "not_known", "when known() errors")
    local last = logs[#logs]
    check(last and last.e == "fast_travel_hook_failed" and last.f.hook == "known" and last.f.error:find("boom"),
        "fast travel: a failing hook logs fast_travel_hook_failed with hook and error")
    refusal(pack(SF.startFastTravel(c, "sfx_ft", nil)), "no_anchor", "a nil anchor")
    refusal(pack(SF.startFastTravel(c, "sfx_ft", { x = "a", y = 1 })), "no_anchor", "a non-numeric x")
    refusal(pack(SF.startFastTravel(c, "sfx_ft", { x = 1 })), "no_anchor", "an anchor without y")
    refusal(pack(SF.startFastTravel(c, "sfx_ft", { x = 1, y = 2, name = string.rep("n", 65) })), "effect_refused",
        "data the effect can't carry")
    check(not SF.isFastTraveling(c) and #ev == 0, "fast travel: refusals start nothing and call no hooks")
end

local function startSuccess(logs)
    local ev = {}
    register("sfx_ft", ev)
    local c = Caster()
    local saved = SF.saveTravelAnchor(c, "sfx_ft", "Camp", { x = 30.5, y = 40.5 })
    local r = pack(SF.startFastTravel(c, "sfx_ft", saved.id))
    check(r.n == 2 and r[1] == true and r[2] == nil, "fast travel: startFastTravel returns (true, nil) on success")
    check(table.concat(ev, "|") == "onStart:10.5,30.5|showStart:10.5,30.5",
        "fast travel: single player runs onStart then showStart: " .. table.concat(ev, "|"))
    local st = SF.getFastTravelState(c)
    check(st and st.provider == "sfx_ft" and st.name == "Camp" and st.castMs == 2000 and st.progress == 0
        and st.from.x == 10.5 and st.to.x == 30.5 and st.to.z == 0 and st.startedMs == T.now(),
        "fast travel: the started run's state (provider, name, castMs, from, to, progress)")
    local last = logs[#logs]
    check(last.e == "fast_travel_started" and last.f.provider == "sfx_ft" and last.f.castMs == 2000
        and last.f.toX == 30 and last.f.toY == 40, "fast travel: logs fast_travel_started")
    refusal(pack(SF.startFastTravel(c, "sfx_ft", saved.id)), "already_traveling", "while already traveling")
    return c, ev
end

local function cancels(logs)
    local c, ev = startSuccess(logs)
    local r = pack(SF.cancelFastTravel(nil))
    check(r.n == 1 and r[1] == false, "fast travel: cancelFastTravel(nil) returns false")
    r = pack(SF.cancelFastTravel(c))
    check(r.n == 1 and r[1] == true and not SF.isFastTraveling(c), "fast travel: cancelFastTravel returns true")
    check(ev[3] == "onCancel:cancelled" and ev[4] == "showCancel:cancelled",
        "fast travel: cancelling with no reason says 'cancelled'")
    r = pack(SF.cancelFastTravel(c, "x"))
    check(r.n == 1 and r[1] == false, "fast travel: cancelFastTravel when not traveling returns false")
end

-- Whether t has every field of want (with the same value).
local function has(t, want)
    for k, v in pairs(want) do
        if type(t) ~= "table" or t[k] ~= v then return false end
    end
    return true
end

local function startServerMode(_, net)
    local ev = {}
    register("sfx_ft", ev)
    local c = Caster(702)
    net.mode = "server"
    local r = pack(SF.startFastTravel(c, "sfx_ft", { x = 30.5, y = 40.5, z = 1, name = "Camp" }))
    check(r.n == 2 and r[1] == true and r[2] == nil, "fast travel: on the server startFastTravel returns (true, nil)")
    local m = net.sent[#net.sent]
    check(has(m, { module = "StyleFramework", command = "effect" })
        and has(m.args, { effect = FT.START_EFFECT, caster = 702 }),
        "fast travel: the server relays sf:ft_start to every client")
    check(has(m and m.args.data, { provider = "sfx_ft", toX = 30.5, toY = 40.5, toZ = 1, name = "Camp",
        castMs = 2000, fromX = 10.5, fromY = 20.5, fromZ = 0 }),
        "fast travel: the relayed start data (provider, to, name, castMs, from)")
    check(SF.isFastTraveling(c) and ev[1] == "onStart:10.5,30.5" and #ev == 1,
        "fast travel: the server runs onStart only")
    check(SF.cancelFastTravel(c, "walked") == true, "fast travel: the server cancels")
    m = net.sent[#net.sent]
    check(m.args.effect == FT.CANCEL_EFFECT and has(m.args.data, { why = "walked", provider = "sfx_ft" }),
        "fast travel: the server relays sf:ft_cancel with why and provider")
    net.mode = "client"
    r = pack(SF.startFastTravel(c, "sfx_ft", { x = 30.5, y = 40.5 }))
    check(r.n == 2 and r[1] == true and r[2] == nil and not SF.isFastTraveling(c),
        "fast travel: a client waits for the server's word before starting")
    net.mode = "sp"
end

local function serverStart(logs)
    local ev = {}
    register("sfx_ft", ev, { castSeconds = 0.01 })
    local server = SF.getEffect(FT.START_EFFECT).server
    local c = Caster()
    local pt = { x = 1, y = 2, z = 0 }
    local function refused(data, msg)
        local r = pack(server(c, nil, pt, data))
        check(r.n == 1 and r[1] == false, "fast travel: sf:ft_start's server refuses " .. msg)
    end
    refused({ provider = "sfx_none", toX = 1, toY = 1, toZ = 0 }, "an unknown provider")
    c.dead = true
    refused({ provider = "sfx_ft", toX = 1, toY = 1, toZ = 0 }, "a dead caster")
    c.dead, c.vehicle = nil, {}
    refused({ provider = "sfx_ft", toX = 1, toY = 1, toZ = 0 }, "a caster in a vehicle")
    c.vehicle, c.knows = nil, false
    refused({ provider = "sfx_ft", toX = 1, toY = 1, toZ = 0 }, "a caster who doesn't know it")
    c.knows = nil
    refused({ provider = "sfx_ft", toX = 1, toY = 1 }, "a missing toZ")
    local data = { provider = "sfx_ft", toX = "7.9", toY = 8, toZ = 0, name = 5 }
    local r = pack(server(c, nil, pt, data))
    check(r.n == 0 and data.castMs == 100 and data.fromX == 1 and data.fromY == 2 and data.fromZ == 0,
        "fast travel: sf:ft_start's server returns nothing, clamps the cast to 0.1 s and records from")
    local st = SF.getFastTravelState(c)
    check(st.name == "5" and st.to.x == 7.9 and logs[#logs].f.toX == 7, "fast travel: server run's name and to")
    refused({ provider = "sfx_ft", toX = 1, toY = 1, toZ = 0 }, "while already traveling")
    FT.tick(T.now() + 100)
    refused({ provider = "sfx_ft", toX = 1, toY = 1, toZ = 0 }, "while cooling down")
end

local function showStart()
    local ev = {}
    register("sfx_ft", ev, { castSeconds = function() return 1.5 end })
    local show = SF.getEffect(FT.START_EFFECT).show
    local c = Caster()
    check(pack(show(nil, nil, {}, {})).n == 0 and pack(show(c, nil, {}, { provider = "sfx_none" })).n == 0
        and not SF.isFastTraveling(c), "fast travel: sf:ft_start's show ignores no caster or an unknown provider")
    local r = pack(show(c, nil, { x = 3, y = 4, z = 0 }, { provider = "sfx_ft", toY = 9 }))
    local st = SF.getFastTravelState(c)
    check(r.n == 0 and st.castMs == 3000 and st.from.x == 3 and st.to.x == 3 and st.to.y == 9 and st.name == "",
        "fast travel: sf:ft_start's show falls back to the point, from and the default cast")
    check(ev[1] == "showStart:3,3" and #ev == 1, "fast travel: sf:ft_start's show calls showStart")
end

local function cancelEffect(logs)
    local ev = {}
    register("sfx_ft", ev)
    local cancel = SF.getEffect(FT.CANCEL_EFFECT)
    local c = Caster()
    local r = pack(cancel.server(c, nil, nil, {}))
    check(r.n == 1 and r[1] == false, "fast travel: sf:ft_cancel's server refuses with no run")
    SF.startFastTravel(c, "sfx_ft", { x = 5, y = 5 })
    local data = {}
    r = pack(cancel.server(c, nil, nil, data))
    check(r.n == 0 and data.provider == "sfx_ft" and ev[3] == "onCancel:cancelled" and SF.isFastTraveling(c)
        and logs[#logs].e == "fast_travel_cancelled" and logs[#logs].f.why == "cancelled",
        "fast travel: sf:ft_cancel's server ends the run, sets provider, calls onCancel and logs")
    r = pack(cancel.show(c, nil, nil, { provider = "sfx_ft", why = "hit" }))
    check(r.n == 0 and ev[4] == "showCancel:hit" and not SF.isFastTraveling(c),
        "fast travel: sf:ft_cancel's show ends the client run (server end left it)")
    cancel.show(c, nil, nil, { provider = "sfx_ft", why = "again" })
    check(ev[5] == "showCancel:again", "fast travel: sf:ft_cancel's show falls back to the provider")
    cancel.show(c, nil, nil, { provider = "sfx_none" })
    cancel.show(nil, nil, nil, { provider = "sfx_ft" })
    check(#ev == 5, "fast travel: sf:ft_cancel's show ignores an unknown provider and no caster")
end

local function completeEffect()
    local ev = {}
    register("sfx_ft", ev)
    local complete = SF.getEffect(FT.COMPLETE_EFFECT)
    local r = pack(complete.server())
    check(r.n == 1 and r[1] == false, "fast travel: sf:ft_complete's server always refuses")
    local c = Caster()
    SF.getEffect(FT.START_EFFECT).show(c, nil, { x = 1, y = 1, z = 0 }, { provider = "sfx_ft" })
    r = pack(complete.show(c, nil, nil, { provider = "sfx_none" }))
    check(r.n == 0 and not SF.isFastTraveling(c), "fast travel: sf:ft_complete's show ends the client run")
    complete.show(c, nil, nil, { provider = "sfx_ft", toX = 4, name = "N" })
    check(ev[2] == "showComplete:0,4,N" and #ev == 2, "fast travel: sf:ft_complete's show defaults to 0")
end

local function tickInterrupts()
    local ev = {}
    register("sfx_ft", ev)
    local c, d = Caster(), Caster(703)
    SF.startFastTravel(c, "sfx_ft", { x = 5, y = 5 })
    SF.getEffect(FT.START_EFFECT).server(d, nil, { x = 1, y = 1, z = 0 }, { provider = "sfx_ft", toX = 2, toY = 2,
        toZ = 0 })
    c.dead, c.vehicle, d.vehicle = true, {}, {}
    local r = pack(FT.tick(T.now()))
    check(r.n == 0, "fast travel: FT.tick returns nothing")
    local got = table.concat(ev, "|", 4)
    check(not SF.isFastTraveling(c) and not SF.isFastTraveling(d)
        and (got == "onCancel:dead|showCancel:dead|onCancel:in_vehicle"
        or got == "onCancel:in_vehicle|onCancel:dead|showCancel:dead"),
        "fast travel: FT.tick cancels the dead and those in vehicles (showCancel with a client run): " .. got)
end

local function tickComplete(logs)
    local ev = {}
    register("sfx_ft", ev, { cooldown = function() return 4 end })
    local c = Caster()
    SF.startFastTravel(c, "sfx_ft", { x = 30.5, y = 40.5, z = 1, name = "Camp" })
    local started = T.now()
    FT.tick(started + 1999)
    check(SF.isFastTraveling(c) and c.x == 10.5, "fast travel: FT.tick waits for the cast")
    FT.tick(started + 2000)
    check(not SF.isFastTraveling(c) and c.x == 30.5 and c.y == 40.5 and c.z == 1,
        "fast travel: FT.tick teleports when the cast is done")
    check(c.stats.ENDURANCE == 0 and c.stats.FATIGUE == 0.5, "fast travel: arrival drains endurance, sets fatigue")
    check(table.concat(ev, "|", 3) == "onComplete:10.5,30.5|showComplete:10.5,30.5,Camp",
        "fast travel: arrival calls onComplete then showComplete: " .. table.concat(ev, "|"))
    local f = logs[#logs].f
    check(logs[#logs].e == "fast_travel_completed" and f.provider == "sfx_ft" and f.toX == 30 and f.toY == 40
        and f.toZ == 1, "fast travel: logs fast_travel_completed")
    T.advanceClock(3000)
    check(SF.getFastTravelCooldown(c, "sfx_ft") == 3, "fast travel: the cooldown runs from arrival")
    refusal(pack(SF.startFastTravel(c, "sfx_ft", { x = 1, y = 1 })), "cooldown", "while cooling down")
    T.advanceClock(3000)
    check(SF.getFastTravelCooldown(c, "sfx_ft") == 0, "fast travel: the cooldown ends")
    register("sfx_ft_free", ev, { cooldown = 0, drainEndurance = false, fatigue = 0.05, castSeconds = 0.1 })
    c.stats = { ENDURANCE = 0.7, FATIGUE = 0.2 }
    SF.startFastTravel(c, "sfx_ft_free", { x = 1, y = 1 })
    FT.tick(T.now() + 100)
    -- registerFastTravel keeps drainEndurance as `def.drainEndurance ~= nil and def.drainEndurance or true`, so
    -- false still drains: pinned as it is.
    check(c.x == 1 and c.stats.ENDURANCE == 0 and c.stats.FATIGUE == 0.2
        and SF.getFastTravelCooldown(c, "sfx_ft_free") == 0,
        "fast travel: drainEndurance = false still drains; no lower fatigue and no cooldown at 0")
end

local function tickWalk()
    local ev = {}
    register("sfx_ft", ev)
    register("sfx_ft_any", ev, { still = false })
    local c = Caster()
    SF.startFastTravel(c, "sfx_ft", { x = 1, y = 1 })
    c.x, c.remote = c.x + 1, true
    FT.tick(T.now())
    check(SF.isFastTraveling(c), "fast travel: FT.tick doesn't cancel a caster who isn't local")
    c.x, c.remote = 10.5 + 0.4, nil
    FT.tick(T.now())
    check(SF.isFastTraveling(c), "fast travel: moving 0.4 tiles doesn't cancel")
    c.x = 10.5 + 0.5
    FT.tick(T.now())
    check(not SF.isFastTraveling(c) and ev[3] == "onCancel:walked" and ev[4] == "showCancel:walked",
        "fast travel: moving more than 0.45 tiles cancels as 'walked'")
    c.x = 10.5
    SF.startFastTravel(c, "sfx_ft_any", { x = 1, y = 1 })
    c.moving, c.x = true, 50
    FT.tick(T.now())
    check(SF.isFastTraveling(c), "fast travel: a provider with still = false never cancels on walking")
end

-- SF_FastTravelNet.lua loaded on its own (as the game loads every shared file) adds no handler and only returns
-- its setup.
local function standaloneNet()
    local savedEvents, added = Events, 0
    Events = setmetatable({}, { __index = function(_, name)
        return { Add = function() added = added + 1 end, name = name }
    end })
    local ok, Net = pcall(dofile, T.shared .. "StyleFramework/SF_FastTravelNet.lua")
    Events = savedEvents
    check(ok and type(Net) == "table" and type(Net.setup) == "function" and added == 0,
        "fast travel: SF_FastTravelNet.lua on its own adds no handler and returns its setup: " .. tostring(Net))
end

local function run(logs, net)
    local steps = { startRefusals, startSuccess, cancels, startServerMode, serverStart, showStart, cancelEffect,
        completeEffect, tickInterrupts, tickComplete, tickWalk, standaloneNet }
    for _, step in ipairs(steps) do
        FT.reset()
        step(logs, net)
    end
end

return function(t)
    T, check = t, t.check
    SF = require "StyleFramework/SF_FastTravel"
    FT = SF._FastTravel
    local saved = { isClient = isClient, isServer = isServer, send = sendServerCommand, abilities = SF._Abilities }
    local logs, net = {}, { mode = "sp", sent = {} }
    isClient = function() return net.mode == "client" end
    isServer = function() return net.mode == "server" end
    sendServerCommand = function(module, command, args)
        net.sent[#net.sent + 1] = { module = module, command = command, args = args }
    end
    SF._Abilities = { log = function(e, f) logs[#logs + 1] = { e = e, f = f } end }
    local ok, err = pcall(run, logs, net)
    FT.reset()
    isClient, isServer, sendServerCommand, SF._Abilities = saved.isClient, saved.isServer, saved.send, saved.abilities
    check(ok, "fast travel: characterization runs: " .. tostring(err))
end
