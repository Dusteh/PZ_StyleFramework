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
    SF.addProgressionPoints(s.mine, s.track, 10)
    SF.addProgressionPoints(s.onServer, s.track, 10)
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

-- The server rejects a locked slot and an unknown enhancement: nothing is broadcast.
local function rejectedRequests(T, net, s)
    local check, SF, MODULE = T.check, T.SF, net.Relay.MODULE
    local track, enh = s.track, s.enh
    net.mode = "server"
    net.fire("OnClientCommand", MODULE, "equipEnhancement", s.onServer,
        { trackId = track, slotIndex = 2, enhId = enh })
    check(#net.toClients == 2 and not SF.hasEnhancement(s.onServer, track, enh),
        "relay enh: the server rejects a locked slot, no broadcast")
    net.fire("OnClientCommand", MODULE, "equipEnhancement", s.onServer,
        { trackId = track, slotIndex = 1, enhId = "relay_enh_unknown" })
    check(#net.toClients == 2, "relay enh: the server rejects an unknown enhancement, no broadcast")
    net.fire("OnClientCommand", MODULE, "unequipEnhancement", s.onServer, { trackId = track, slotIndex = 1 })
    check(#net.toClients == 2, "relay enh: the server rejects unequipping an empty slot, no broadcast")
end

-- A relayed change for the local player itself is ignored (it applied it already).
local function ownRelayIgnored(T, net, s)
    net.mode = "client"
    net.byOnlineID[55] = s.mine
    net.fire("OnServerCommand", net.Relay.MODULE, "relayEnhancement",
        { player = 55, trackId = s.track, slotIndex = 1, enhId = s.enh })
    T.check(not T.SF.hasEnhancement(s.mine, s.track, s.enh), "relay enh: a local player's own relay is ignored")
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
    end)

    restoreNetwork(net.saved, SF)
    T.check(ok, "relay enh: runs without error: " .. tostring(err))
end
