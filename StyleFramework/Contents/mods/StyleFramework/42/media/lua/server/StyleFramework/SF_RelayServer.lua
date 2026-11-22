-- The relay's server side (SF_Relay.lua): keeps each player's latest style state, passes every change on to all
-- clients, and answers a joining client with every state it holds. Only on a multiplayer server.
local Relay = require "StyleFramework/SF_Relay"

local states = {} -- online id -> state

local function onClientCommand(module, command, player, args)
    if module ~= Relay.MODULE or not isServer() or not player then
        return
    end
    if command == "state" then
        local state = Relay.clean(args)
        if not state then
            return
        end
        -- The sender is the player the game says sent it, never an id in the message.
        state.id = player:getOnlineID()
        states[state.id] = state
        sendServerCommand(Relay.MODULE, "state", state)
    elseif command == "hello" then
        for _, state in pairs(states) do
            sendServerCommand(player, Relay.MODULE, "state", state)
        end
    end
end

Events.OnClientCommand.Add(onClientCommand)
