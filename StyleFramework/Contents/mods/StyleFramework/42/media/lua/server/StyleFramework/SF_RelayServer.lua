-- The relay's server side (SF_Relay.lua): keeps each player's latest style state, passes every change on to all
-- clients, and answers a joining client with every state it holds. It also runs effects (SF_Effects.lua) and
-- keeps the layer each player chose (SF_Layers.lua), after checking them. Only on a multiplayer server.
local Relay = require "StyleFramework/SF_Relay"
local SF = require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Grip" -- the grip effect (sf:grip) the server runs
require "StyleFramework/SF_Block" -- the guard's block abilities, judged on the server
local Effects = SF._Effects

local states = {} -- online id -> state

local function runEffect(player, args)
    Effects.serverRun(player, Effects.clean(args), true)
end

-- A hit the game decided on the server (it may, for a gun) runs the item's layer here.
Events.OnWeaponHitCharacter.Add(function(character, target, weapon, damage)
    if isServer() then
        SF.layerHit(character, target, weapon, damage)
    end
end)

-- A layer choice: the layer must be registered and known to the player here too. Kept on the server's copy of the
-- player, where the layer's hits (SF.getItemLayer) read it.
local function chooseLayer(player, args)
    if type(args) ~= "table" or type(args.layer) ~= "string" or #args.layer > 64 then
        return
    end
    local layer = args.layer ~= "" and args.layer or nil
    if SF.canChooseLayer(player, layer) then
        return
    end
    SF._storeLayer(player, layer)
end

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
        -- The server's own copy of the player gets the variables too, so server-side code (a layer's hit, an
        -- effect) can read them: SF.isHeavyMode, say.
        pcall(Relay.apply, player, state)
        sendServerCommand(Relay.MODULE, "state", state)
    elseif command == "effect" then
        runEffect(player, args)
    elseif command == "layer" then
        chooseLayer(player, args)
    elseif command == "hello" then
        for _, state in pairs(states) do
            sendServerCommand(player, Relay.MODULE, "state", state)
        end
    end
end

Events.OnClientCommand.Add(onClientCommand)
