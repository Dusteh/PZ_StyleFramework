-- Relay tests for enhancements: an equip/unequip goes client -> server (equipEnhancement/unequipEnhancement), the
-- server checks it and broadcasts relayEnhancement/relayUnequipEnhancement, and another client applies it.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, SF, here, ...).
-- The relay files are loaded into a private Events table, so their handlers don't double up with offline.lua's.

-- A private Events table: each event collects the handlers added to it.
local function newEvents()
    return setmetatable({}, { __index = function(t, name)
        local event = { fns = {} }
        function event.Add(fn) event.fns[#event.fns + 1] = fn end
        rawset(t, name, event)
        return event
    end })
end

-- Stub the network globals (pattern from tests/offline.lua's relay block); restoreNetwork puts them back.
local function saveNetwork(SF)
    return { Events = Events, isClient = isClient, isServer = isServer, sendClientCommand = sendClientCommand,
        sendServerCommand = sendServerCommand, getPlayerByOnlineID = getPlayerByOnlineID,
        RelayClient = SF.RelayClient }
end

local function restoreNetwork(saved, SF)
    Events, isClient, isServer = saved.Events, saved.isClient, saved.isServer
    sendClientCommand, sendServerCommand = saved.sendClientCommand, saved.sendServerCommand
    getPlayerByOnlineID = saved.getPlayerByOnlineID
    SF.RelayClient = saved.RelayClient
end

local function stubNetwork(net)
    Events = net.events
    isClient = function() return net.mode == "client" end
    isServer = function() return net.mode == "server" end
    sendClientCommand = function(player, module, command, args)
        net.toServer[#net.toServer + 1] = { player = player, module = module, command = command, args = args }
    end
    sendServerCommand = function(a, b, c, d)
        if type(a) == "string" then
            net.toClients[#net.toClients + 1] = { module = a, command = b, args = c }
        else
            net.toClients[#net.toClients + 1] = { to = a, module = b, command = c, args = d }
        end
    end
    getPlayerByOnlineID = function(id) return net.byOnlineID[id] end
end

-- Loads the relay server and client into the private Events table.
local function loadRelay(T, net)
    local check, SF = T.check, T.SF
    stubNetwork(net)
    SF.RelayClient = nil
    dofile(net.lua .. "server/StyleFramework/SF_RelayServer.lua")
    local returned = dofile(net.lua .. "client/StyleFramework/SF_RelayClient.lua")
    Events = net.saved.Events
    check(SF.RelayClient ~= nil and SF.RelayClient == returned,
        "relay enh: SF_RelayClient assigns SF.RelayClient (the module it returns)")
end

-- The sender (local on its own client), the server's copy of it, and how another client sees it.
local function setupPlayers(T)
    local Player, SF = T.Player, T.SF
    local s = { track = "relay_enh_track", enh = "relay_enh_a" }
    SF.registerProgressionTrack({ id = s.track, thresholds = { 10, 20 } })
    SF.registerEnhancement({ id = s.enh, name = "Relay A", target = s.track })
    local function player(num, isLocal)
        local p = Player(num)
        function p:getOnlineID() return 55 end
        function p:isLocalPlayer() return isLocal end
        return p
    end
    s.mine, s.onServer, s.seen = player(20, true), player(21, false), player(22, false)
    SF.setProgressionPoints(s.mine, s.track, 10)
    SF.setProgressionPoints(s.onServer, s.track, 10)
    return s
end

local function equipRelay(T, net, s)
    local check, SF = T.check, T.SF
    local track, enh = s.track, s.enh
    -- Equip: client -> server.
    net.mode = "client"
    local equipped = SF.equipEnhancement(s.mine, track, 1, enh)
    local sent = net.toServer[#net.toServer]
    check(equipped and #net.toServer == 1 and sent.module == net.Relay.MODULE and sent.command == "equipEnhancement"
        and sent.args.trackId == track and sent.args.slotIndex == 1 and sent.args.enhId == enh,
        "relay enh: equipping on a client sends equipEnhancement {trackId, slotIndex, enhId} to the server")

    -- Server checks it and broadcasts relayEnhancement.
    net.mode = "server"
    net.fire("OnClientCommand", sent.module, sent.command, s.onServer, sent.args)
    local out = net.toClients[#net.toClients]
    check(#net.toClients == 1 and out and out.to == nil and out.command == "relayEnhancement"
        and out.args.player == 55 and out.args.enhId == enh and out.args.slotIndex == 1,
        "relay enh: the server equips it and broadcasts relayEnhancement to every client")
    check(SF.hasEnhancement(s.onServer, track, enh), "relay enh: the server's copy has the enhancement")
    check(#net.toServer == 1, "relay enh: the server's equip sends nothing back to a server")

    -- Another client applies it to the remote player.
    net.mode = "client"
    net.byOnlineID[55] = s.seen
    net.fire("OnServerCommand", out.module, out.command, out.args)
    check(SF.hasEnhancement(s.seen, track, enh), "relay enh: another client applies the relayed equip")
end

-- Unequip: same round trip.
local function unequipRelay(T, net, s)
    local check, SF = T.check, T.SF
    local track, enh = s.track, s.enh
    local unequipped = SF.unequipEnhancement(s.mine, track, 1)
    local sent = net.toServer[#net.toServer]
    check(unequipped and #net.toServer == 2 and sent.command == "unequipEnhancement" and sent.args.trackId == track
        and sent.args.slotIndex == 1,
        "relay enh: unequipping on a client sends unequipEnhancement {trackId, slotIndex} to the server")
    net.mode = "server"
    net.fire("OnClientCommand", sent.module, sent.command, s.onServer, sent.args)
    local out = net.toClients[#net.toClients]
    check(#net.toClients == 2 and out.command == "relayUnequipEnhancement" and out.args.player == 55
        and out.args.slotIndex == 1, "relay enh: the server unequips and broadcasts relayUnequipEnhancement")
    net.mode = "client"
    net.fire("OnServerCommand", out.module, out.command, out.args)
    check(not SF.hasEnhancement(s.seen, track, enh), "relay enh: another client applies the relayed unequip")
end

-- The server rejects a locked slot, an unknown enhancement and an empty slot: nothing is broadcast, and the sender's
-- own client is told how the track really stands.
local function rejectedRequests(T, net, s)
    local check, SF, MODULE = T.check, T.SF, net.Relay.MODULE
    local track, enh = s.track, s.enh
    net.mode = "server"
    local function refused(command, args, what)
        local before = #net.toClients
        net.fire("OnClientCommand", MODULE, command, s.onServer, args)
        local out = net.toClients[#net.toClients]
        check(#net.toClients == before + 1 and out.to == s.onServer and out.command == "progress"
            and out.args.track == track and out.args.points == 10 and #out.args.equipped == 0 and out.args.quiet,
            "relay enh: the server rejects " .. what .. ", and only puts the sender right")
    end
    refused("equipEnhancement", { trackId = track, slotIndex = 2, enhId = enh }, "a locked slot")
    check(not SF.hasEnhancement(s.onServer, track, enh), "relay enh: a locked slot stays empty on the server")
    refused("equipEnhancement", { trackId = track, slotIndex = 1, enhId = "relay_enh_unknown" },
        "an unknown enhancement")
    refused("unequipEnhancement", { trackId = track, slotIndex = 1 }, "unequipping an empty slot")
    local before = #net.toClients
    net.fire("OnClientCommand", MODULE, "equipEnhancement", s.onServer,
        { trackId = "relay_no_track", slotIndex = 1, enhId = enh })
    check(#net.toClients == before, "relay enh: an unknown track is answered with nothing")
end

-- A relayed change for the local player itself is ignored (it applied it already).
-- A malformed enhancement command (no args, or not a table) is ignored, never a Lua error on the server.
local function malformedIgnored(T, net, s)
    net.mode = "server"
    local sent = #net.toClients
    for _, command in ipairs({ "equipEnhancement", "unequipEnhancement" }) do
        for _, args in ipairs({ false, "x", 7 }) do
            local ok, err = pcall(net.fire, "OnClientCommand", net.Relay.MODULE, command, s.onServer,
                args or nil)
            T.check(ok, "relay enh: " .. command .. " with " .. tostring(args or "no") .. " args is ignored: "
                .. tostring(err))
        end
    end
    T.check(#net.toClients == sent, "relay enh: and nothing is relayed for them")
end

local function ownRelayIgnored(T, net, s)
    net.mode = "client"
    net.byOnlineID[55] = s.mine
    net.fire("OnServerCommand", net.Relay.MODULE, "relayEnhancement",
        { player = 55, trackId = s.track, slotIndex = 1, enhId = s.enh })
    T.check(not T.SF.hasEnhancement(s.mine, s.track, s.enh), "relay enh: a local player's own relay is ignored")
end

-- Growth: the server awards casts and swings, tells the player's own client, and gives a joining one everything.
local function growth(T, net, s)
    local check, SF, MODULE = T.check, T.SF, net.Relay.MODULE
    SF.registerAbility({ id = "relay_grow", known = function(c) return c == s.mine or c == s.onServer end, range = 3,
        aim = function() return nil end })
    SF.registerProgressionTrack({ id = "relay_grow_track", thresholds = { 3 }, abilities = { relay_grow = 2 },
        items = { "Base.Katana" } })
    local function points(p) return SF.getProgression(p, "relay_grow_track").points end
    local function place(p)
        function p:getX() return 10 end
        function p:getY() return 10 end
        function p:getZ() return 0 end
    end
    place(s.mine) place(s.onServer)

    -- A cast: nothing on the client, which hears of it from the server.
    net.mode = "client"
    check(SF.useAbility(s.mine, "relay_grow") == true and points(s.mine) == 0,
        "relay growth: a client awards itself nothing for a cast")
    local sent = net.toServer[#net.toServer]
    net.mode = "server"
    net.fire("OnClientCommand", sent.module, sent.command, s.onServer, sent.args)
    local told
    for _, out in ipairs(net.toClients) do
        if out.command == "progress" and out.args.track == "relay_grow_track" then told = out end
    end
    check(points(s.onServer) == 2 and told and told.to == s.onServer and told.args.points == 2,
        "relay growth: the server awards the cast and tells its caster")
    net.mode = "client"
    net.byOnlineID[55] = s.mine
    net.fire("OnServerCommand", told.module, told.command, told.args)
    check(points(s.mine) == 2, "relay growth: the caster's client takes the server's points")

    -- A hit: the server counts the hit it applies itself, by what's held there, at most one each gap. A client
    -- asks for nothing, and one that does ("progressHit", from an older version or a cheat) gets nothing.
    local asked = #net.toServer
    SF._Progression.hit(s.mine, T.katana)
    check(#net.toServer == asked and points(s.mine) == 2, "relay growth: a client sends nothing for its hit")
    net.mode = "server"
    local target = T.Player(9)
    local function serverSees(weapon)
        net.fire("OnWeaponHitCharacter", s.onServer, target, weapon, 1)
    end
    s.onServer:hold(T.katana, T.katana)
    for _ = 1, 20 do
        net.fire("OnClientCommand", MODULE, "progressHit", s.onServer, {})
        T.advanceClock(300)
    end
    check(points(s.onServer) == 2, "relay growth: spamming progressHit with no hit gives nothing")
    s.onServer:hold(nil, nil)
    serverSees(T.katana)
    check(points(s.onServer) == 2, "relay growth: no points for a hit with empty hands there")
    s.onServer:hold(T.katana, T.katana)
    serverSees(T.katana)
    net.fire("OnClientCommand", MODULE, "progressHit", s.onServer, {})
    serverSees(T.katana)
    check(points(s.onServer) == 3,
        "relay growth: a real hit counts once, one each gap (got " .. points(s.onServer) .. ")")
    T.advanceClock(300)
    serverSees(T.katana)
    check(points(s.onServer) == 4, "relay growth: the next hit counts")

    -- Joining: every track with points, with what's in its slots, said quietly.
    SF.registerEnhancement({ id = "relay_grow_enh", name = "Grow", target = "relay_grow_track" })
    SF.equipEnhancement(s.onServer, "relay_grow_track", 1, "relay_grow_enh")
    local from = #net.toClients
    net.fire("OnClientCommand", MODULE, "hello", s.onServer, {})
    net.mode = "client"
    s.mine.modData.StyleFramework = nil
    local grew = false
    SF.onProgressionChanged(function(c, _, old, new) grew = grew or (c == s.mine and old ~= nil and new > old) end)
    for i = from + 1, #net.toClients do
        net.fire("OnServerCommand", net.toClients[i].module, net.toClients[i].command, net.toClients[i].args)
    end
    check(points(s.mine) == 4 and SF.hasEnhancement(s.mine, "relay_grow_track", "relay_grow_enh")
        and not grew,
        "relay growth: a joining player gets their points and slots back, without being told they grew")
end

return function(T)
    local SF = T.SF
    local events = newEvents()
    local net = {
        lua = T.here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/",
        Relay = require "StyleFramework/SF_Relay",
        saved = saveNetwork(SF), events = events, mode = "client",
        toServer = {}, toClients = {}, byOnlineID = {},
        fire = function(name, ...)
            for _, fn in ipairs(events[name].fns) do fn(...) end
        end,
    }

    local ok, err = pcall(function()
        loadRelay(T, net)
        local s = setupPlayers(T)
        equipRelay(T, net, s)
        unequipRelay(T, net, s)
        rejectedRequests(T, net, s)
        ownRelayIgnored(T, net, s)
        malformedIgnored(T, net, s)
        growth(T, net, s)
    end)

    restoreNetwork(net.saved, SF)
    T.check(ok, "relay enh: runs without error: " .. tostring(err))
end
