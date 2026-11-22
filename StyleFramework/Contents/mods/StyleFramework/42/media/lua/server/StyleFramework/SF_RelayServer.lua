-- The relay's server side (SF_Relay.lua): keeps each player's latest style state, passes every change on to all
-- clients, and answers a joining client with every state it holds. It also runs effects (SF_Effects.lua) and
-- stores layer assignments (SF_Layers.lua) that clients ask for, after checking them. Only on a multiplayer server.
local Relay = require "StyleFramework/SF_Relay"
local SF = require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Effects"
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

-- A layer assignment: the item must be in the sender's own inventory, and the layer must accept it here too.
local function assignLayer(player, args)
    if type(args) ~= "table" or type(args.item) ~= "number" or type(args.layer) ~= "string" then
        return
    end
    local item = player:getInventory():getItemWithIDRecursiv(args.item)
    local layer = args.layer ~= "" and args.layer or nil
    if not item or SF.canAssignLayer(player, item, layer) then
        return
    end
    SF._storeLayer(item, layer)
    syncItemModData(player, item)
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
        assignLayer(player, args)
    elseif command == "hello" then
        for _, state in pairs(states) do
            sendServerCommand(player, Relay.MODULE, "state", state)
        end
    end
end

Events.OnClientCommand.Add(onClientCommand)
