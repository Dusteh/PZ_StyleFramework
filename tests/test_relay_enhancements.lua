-- Relay tests for enhancements: an equip/unequip goes client -> server (equipEnhancement/unequipEnhancement), the
-- server checks it and broadcasts relayEnhancement/relayUnequipEnhancement, and another client applies it.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, SF, here, ...).
-- The relay files are loaded into a private Events table, so their handlers don't double up with offline.lua's.
return function(T)
    local check, Player, SF = T.check, T.Player, T.SF
    local lua = T.here .. "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/"
    local Relay = require "StyleFramework/SF_Relay"

    -- Stub the network globals (pattern from tests/offline.lua's relay block); restored at the end.
    local saved = { Events = Events, isClient = isClient, isServer = isServer, sendClientCommand = sendClientCommand,
        sendServerCommand = sendServerCommand, getPlayerByOnlineID = getPlayerByOnlineID,
        RelayClient = SF.RelayClient }
    local events = setmetatable({}, { __index = function(t, name)
        local event = { fns = {} }
        function event.Add(fn) event.fns[#event.fns + 1] = fn end
        rawset(t, name, event)
        return event
    end })
    local function fire(name, ...)
        for _, fn in ipairs(events[name].fns) do fn(...) end
    end
    local mode = "client"
    local toServer, toClients = {}, {}
    local byOnlineID = {}

    local ok, err = pcall(function()
        Events = events
        isClient = function() return mode == "client" end
        isServer = function() return mode == "server" end
        sendClientCommand = function(player, module, command, args)
            toServer[#toServer + 1] = { player = player, module = module, command = command, args = args }
        end
        sendServerCommand = function(a, b, c, d)
            if type(a) == "string" then
                toClients[#toClients + 1] = { module = a, command = b, args = c }
            else
                toClients[#toClients + 1] = { to = a, module = b, command = c, args = d }
            end
        end
        getPlayerByOnlineID = function(id) return byOnlineID[id] end
        SF.RelayClient = nil
        dofile(lua .. "server/StyleFramework/SF_RelayServer.lua")
        local returned = dofile(lua .. "client/StyleFramework/SF_RelayClient.lua")
        Events = saved.Events
        check(SF.RelayClient ~= nil and SF.RelayClient == returned,
            "relay enh: SF_RelayClient assigns SF.RelayClient (the module it returns)")

        local track, enh = "relay_enh_track", "relay_enh_a"
        SF.registerProgressionTrack({ id = track, thresholds = { 10, 20 } })
        SF.registerEnhancement({ id = enh, name = "Relay A", target = track })

        -- The sender (local on its own client), the server's copy of it, and how another client sees it.
        local function player(num, isLocal)
            local p = Player(num)
            function p:getOnlineID() return 55 end
            function p:isLocalPlayer() return isLocal end
            return p
        end
        local mine, onServer, seen = player(20, true), player(21, false), player(22, false)
        SF.addProgressionPoints(mine, track, 10)
        SF.addProgressionPoints(onServer, track, 10)

        -- Equip: client -> server.
        mode = "client"
        local equipped = SF.equipEnhancement(mine, track, 1, enh)
        local sent = toServer[#toServer]
        check(equipped and #toServer == 1 and sent.module == Relay.MODULE and sent.command == "equipEnhancement"
            and sent.args.trackId == track and sent.args.slotIndex == 1 and sent.args.enhId == enh,
            "relay enh: equipping on a client sends equipEnhancement {trackId, slotIndex, enhId} to the server")

        -- Server checks it and broadcasts relayEnhancement.
        mode = "server"
        fire("OnClientCommand", sent.module, sent.command, onServer, sent.args)
        local out = toClients[#toClients]
        check(#toClients == 1 and out and out.to == nil and out.command == "relayEnhancement"
            and out.args.player == 55 and out.args.enhId == enh and out.args.slotIndex == 1,
            "relay enh: the server equips it and broadcasts relayEnhancement to every client")
        check(SF.hasEnhancement(onServer, track, enh), "relay enh: the server's copy has the enhancement")
        check(#toServer == 1, "relay enh: the server's equip sends nothing back to a server")

        -- Another client applies it to the remote player.
        mode = "client"
        byOnlineID[55] = seen
        fire("OnServerCommand", out.module, out.command, out.args)
        check(SF.hasEnhancement(seen, track, enh), "relay enh: another client applies the relayed equip")

        -- Unequip: same round trip.
        local unequipped = SF.unequipEnhancement(mine, track, 1)
        sent = toServer[#toServer]
        check(unequipped and #toServer == 2 and sent.command == "unequipEnhancement" and sent.args.trackId == track
            and sent.args.slotIndex == 1,
            "relay enh: unequipping on a client sends unequipEnhancement {trackId, slotIndex} to the server")
        mode = "server"
        fire("OnClientCommand", sent.module, sent.command, onServer, sent.args)
        out = toClients[#toClients]
        check(#toClients == 2 and out.command == "relayUnequipEnhancement" and out.args.player == 55
            and out.args.slotIndex == 1, "relay enh: the server unequips and broadcasts relayUnequipEnhancement")
        mode = "client"
        fire("OnServerCommand", out.module, out.command, out.args)
        check(not SF.hasEnhancement(seen, track, enh), "relay enh: another client applies the relayed unequip")

        -- The server rejects a locked slot and an unknown enhancement: nothing is broadcast.
        mode = "server"
        fire("OnClientCommand", Relay.MODULE, "equipEnhancement", onServer,
            { trackId = track, slotIndex = 2, enhId = enh })
        check(#toClients == 2 and not SF.hasEnhancement(onServer, track, enh),
            "relay enh: the server rejects a locked slot, no broadcast")
        fire("OnClientCommand", Relay.MODULE, "equipEnhancement", onServer,
            { trackId = track, slotIndex = 1, enhId = "relay_enh_unknown" })
        check(#toClients == 2, "relay enh: the server rejects an unknown enhancement, no broadcast")
        fire("OnClientCommand", Relay.MODULE, "unequipEnhancement", onServer, { trackId = track, slotIndex = 1 })
        check(#toClients == 2, "relay enh: the server rejects unequipping an empty slot, no broadcast")

        -- A relayed change for the local player itself is ignored (it applied it already).
        mode = "client"
        byOnlineID[55] = mine
        fire("OnServerCommand", Relay.MODULE, "relayEnhancement",
            { player = 55, trackId = track, slotIndex = 1, enhId = enh })
        check(not SF.hasEnhancement(mine, track, enh), "relay enh: a local player's own relay is ignored")
    end)

    Events, isClient, isServer = saved.Events, saved.isClient, saved.isServer
    sendClientCommand, sendServerCommand = saved.sendClientCommand, saved.sendServerCommand
    getPlayerByOnlineID = saved.getPlayerByOnlineID
    SF.RelayClient = saved.RelayClient
    check(ok, "relay enh: runs without error: " .. tostring(err))
end
