-- Relay tests for shrine summons: a client asks the server (shrineSummonRequest) to summon a player; the server
-- decides where to, whether the target may decline, and whether the sender may ask at all, then offers the summon
-- to the target (shrineSummonOffer). The client side (SF._ShrineUI.promptSummon) refuses an offer without a place.
-- Loaded by tests/offline.lua, which passes a shared table of helpers (check, Player, SF, here, advanceClock, ...).
-- The relay server is loaded into a private Events table, so its handlers don't double up with offline.lua's.

local LUA = "/StyleFramework/Contents/mods/StyleFramework/42/media/lua/"

local function newEvents()
    return setmetatable({}, { __index = function(t, name)
        local event = { fns = {} }
        function event.Add(fn) event.fns[#event.fns + 1] = fn end
        rawset(t, name, event)
        return event
    end })
end

local SAVED_GLOBALS = { "Events", "isClient", "isServer", "sendClientCommand", "sendServerCommand",
    "getOnlinePlayers", "ISBaseTimedAction", "ISCollapsableWindow", "UIFont", "SFShrineTimedAction",
    "SFShrineWindow" }

local function saveGlobals(SF)
    local saved = { findNearbyShrine = SF.findNearbyShrine, shrineUI = SF._ShrineUI, openUI = SF.openShrineUI }
    for _, name in ipairs(SAVED_GLOBALS) do saved[name] = _G[name] end
    return saved
end

local function restoreGlobals(saved, SF)
    for _, name in ipairs(SAVED_GLOBALS) do _G[name] = saved[name] end
    SF.findNearbyShrine, SF._ShrineUI, SF.openShrineUI = saved.findNearbyShrine, saved.shrineUI, saved.openUI
end

-- An online player at x, y, z, as the server sees it.
local function online(T, id, name, x, y, z)
    local p = T.Player(id)
    function p:getOnlineID() return id end
    function p:getUsername() return name end
    function p:getX() return x end
    function p:getY() return y end
    function p:getZ() return z end
    function p:isLocalPlayer() return false end
    return p
end

local function list(items)
    return { size = function() return #items end, get = function(_, i) return items[i + 1] end }
end

local function offersTo(net, target)
    local out = {}
    for _, msg in ipairs(net.toClients) do
        if msg.to == target and msg.command == "shrineSummonOffer" then out[#out + 1] = msg end
    end
    return out
end

local function serverSide(T, net)
    local check, SF = T.check, T.SF
    local ann = online(T, 71, "Ann", 100.7, 200.2, 1.4)
    local bob = online(T, 72, "Bob", 5, 5, 0)
    local atShrine = { [ann] = true }
    getOnlinePlayers = function() return list({ ann, bob }) end
    SF.findNearbyShrine = function(p) if atShrine[p] then return {}, { id = "test_shrine" } end end
    local function ask(sender, args)
        net.fire("OnClientCommand", "StyleFramework", "shrineSummonRequest", sender, args)
    end

    ask(ann, { targetUsername = "Bob", x = 9999, y = -5, z = 7, allowDecline = false })
    local offers = offersTo(net, bob)
    local a = offers[1] and offers[1].args or {}
    check(#offers == 1, "relay summon: a sender at a shrine has the summon offered to its target")
    check(a.x == 100.7 and a.y == 200.2 and a.z == 1,
        "relay summon: the destination is where the sender stands on the server, never the client's numbers")
    check(a.allowDecline == true, "relay summon: a client can't make the summon forced (allowDecline=false ignored)")
    check(a.from == "Ann", "relay summon: the offer names the sender the server knows")

    ask(ann, { targetUsername = "Bob" })
    check(#offersTo(net, bob) == 1, "relay summon: a second request inside the gap is dropped")
    T.advanceClock(10001)
    ask(ann, { targetUsername = "Bob" })
    check(#offersTo(net, bob) == 2, "relay summon: after the gap the sender may ask again")

    T.advanceClock(10001)
    atShrine[ann] = nil
    ask(ann, { targetUsername = "Bob" })
    check(#offersTo(net, bob) == 2, "relay summon: a sender away from any shrine is refused")

    atShrine[ann], atShrine[bob] = true, true
    T.advanceClock(10001)
    local ok = pcall(ask, ann, nil)
    check(ok and #offersTo(net, bob) == 2, "relay summon: a request without args is ignored without an error")
    ask(ann, { targetUsername = 42 })
    ask(ann, { targetUsername = "Nobody" })
    ask(ann, { targetUsername = "Ann" })
    check(#offersTo(net, bob) == 2 and #offersTo(net, ann) == 0,
        "relay summon: a bad name, an unknown player or the sender itself gets no offer")
end

local function clientSide(T, net)
    local check, SF = T.check, T.SF
    local function Base()
        local b = {}
        function b:derive() local c = setmetatable({}, { __index = b }) c.__index = c return c end
        function b.new(class, who) return setmetatable({ character = who }, class) end
        return b
    end
    ISBaseTimedAction, ISCollapsableWindow, UIFont = Base(), Base(), {}
    for _, name in ipairs({ "ISUI/ISCollapsableWindow", "ISUI/ISButton", "ISUI/ISScrollingListBox",
        "TimedActions/ISBaseTimedAction" }) do
        package.loaded[name] = package.loaded[name] or true
    end
    Events = net.events
    dofile(T.here .. LUA .. "client/StyleFramework/SF_ShrineUI.lua")
    local UI = SF._ShrineUI
    local me = online(T, 73, "Cat", 1, 1, 0)
    local moved
    function me:teleportTo(x, y, z) moved = { x, y, z } end
    local ok = pcall(UI.promptSummon, "Ann", me, nil, nil, nil, false)
    check(ok and moved == nil, "relay summon: an offer without numeric coordinates moves no one")
    ok = pcall(UI.promptSummon, "Ann", me, "1", 2, 0, false)
    check(ok and moved == nil, "relay summon: an offer with a non-number coordinate moves no one")
    UI.promptSummon("Ann", me, 10.2, 20.9, 0, false)
    check(moved and moved[1] == 11.5 and moved[2] == 20.5 and moved[3] == 0,
        "relay summon: a forced offer from the server still moves the player beside the summoner")
end

return function(T)
    local SF = T.SF
    local saved = saveGlobals(SF)
    local events = newEvents()
    local net = {
        events = events, toServer = {}, toClients = {},
        fire = function(name, ...)
            for _, fn in ipairs(events[name].fns) do fn(...) end
        end,
    }
    local ok, err = pcall(function()
        Events = events
        isClient = function() return false end
        isServer = function() return true end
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
        dofile(T.here .. LUA .. "server/StyleFramework/SF_RelayServer.lua")
        T.check(type(SF._relaySummon) == "function", "relay summon: the server's check is exposed for the dev kit")
        serverSide(T, net)
        clientSide(T, net)
    end)
    restoreGlobals(saved, SF)
    T.check(ok, "relay summon: runs without error: " .. tostring(err))
end
