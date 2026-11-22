-- The relay's client side (SF_Relay.lua): sends each local player's style state when it changes, and sets the
-- states the server passes on onto the other players. Only on a multiplayer client.
require "StyleFramework/SF_Attacks" -- the move and heavy state the snapshot sends
local Relay = require "StyleFramework/SF_Relay"

local sent = {}    -- local player num -> the last state sent
local remote = {}  -- online id -> state
local REAPPLY_EVERY = 30 -- ticks between setting remote states again (players stream in, characters are rebuilt)
local ticks = 0

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

local function applyRemote(id)
    local state = remote[id]
    local character = state and getPlayerByOnlineID(id)
    if character and not character:isLocalPlayer() then
        Relay.apply(character, state)
    end
end

local function onPlayerUpdate(character)
    if not isClient() or not isLocal(character) then
        return
    end
    local state = Relay.snapshot(character)
    local num = character:getPlayerNum()
    if not Relay.same(state, sent[num]) then
        sent[num] = state
        sendClientCommand(character, Relay.MODULE, "state", state)
    end
end

local function onCreatePlayer(_, character)
    if not isClient() or not isLocal(character) then
        return
    end
    sent[character:getPlayerNum()] = nil
    sendClientCommand(character, Relay.MODULE, "hello", {})
end

local function onServerCommand(module, command, args)
    if module ~= Relay.MODULE or command ~= "state" then
        return
    end
    local state = Relay.clean(args)
    if not state or not state.id then
        return
    end
    remote[state.id] = state
    applyRemote(state.id)
end

local function onTick()
    ticks = ticks + 1
    if ticks < REAPPLY_EVERY or not isClient() then
        return
    end
    ticks = 0
    for id in pairs(remote) do
        applyRemote(id)
    end
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnServerCommand.Add(onServerCommand)
Events.OnTick.Add(onTick)
