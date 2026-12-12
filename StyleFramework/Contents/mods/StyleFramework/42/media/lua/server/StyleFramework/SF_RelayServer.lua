-- The relay's server side (SF_Relay.lua): keeps each player's latest style state, passes every change on to all
-- clients, and answers a joining client with every state it holds. It also runs effects (SF_Effects.lua) and
-- keeps the layer each player chose (SF_Layers.lua), after checking them. Only on a multiplayer server.
local Relay = require "StyleFramework/SF_Relay"
local SF = require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Grip" -- the grip effect (sf:grip) the server runs
require "StyleFramework/SF_Block" -- the guard's block abilities, judged on the server
require "StyleFramework/SF_Progression"
local Effects = SF._Effects

local states = {} -- online id -> state

local function runEffect(player, args)
    Effects.serverRun(player, Effects.clean(args), true)
end

-- A hit the game decided on the server (it may, for a gun) runs the item's layer here, and counts toward the item's
-- tracks (once, should the client tell of it too).
Events.OnWeaponHitCharacter.Add(function(character, target, weapon, damage)
    if isServer() then
        SF.layerHit(character, target, weapon, damage)
        if weapon and target and target ~= character and instanceof(character, "IsoPlayer")
            and SF.isRealPlayer(character) and not character:isDoShove() then
            SF._Progression.serverHit(character)
        end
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
    elseif command == "npcApplyList" then
        if type(args) == "table" and type(args.list) == "string" and type(args.faction) == "string"
                and (not isServer() or (player and player.isAccessLevel and player:isAccessLevel("admin"))) then
            local SFNF = require "StyleFramework/SF_NpcFactions"
            if SFNF._NpcFactions and SFNF._NpcFactions.applyChangeLocal then
                SFNF._NpcFactions.applyChangeLocal(args.list, args.faction, args.on == true)
            end
        end
    elseif command == "shrineSummonRequest" then
        if type(args) == "table" and type(args.targetUsername) == "string" then
            local plist = getOnlinePlayers and getOnlinePlayers()
            if plist then
                for i = 0, plist:size() - 1 do
                    local tp = plist:get(i)
                    if tp and tp:getUsername() == args.targetUsername then
                        sendServerCommand(tp, Relay.MODULE, "shrineSummonOffer", {
                            from = player:getUsername(),
                            x = args.x, y = args.y, z = args.z,
                            allowDecline = args.allowDecline ~= false,
                        })
                        break
                    end
                end
            end
        end
    elseif command == "equipEnhancement" then
        local trackId = args.trackId
        local slotIndex = args.slotIndex
        local enhId = args.enhId
        if type(trackId) == "string" and type(slotIndex) == "number" and type(enhId) == "string" then
            local success = SF.equipEnhancement(player, trackId, slotIndex, enhId)
            if success then
                sendServerCommand(Relay.MODULE, "relayEnhancement", {
                    trackId = trackId,
                    slotIndex = slotIndex,
                    enhId = enhId,
                    player = player:getOnlineID()
                })
            else
                SF._Progression.send(player, trackId, true) -- their client thought otherwise: put it right
            end
        end
    elseif command == "progressHit" then
        SF._Progression.serverHit(player)
    elseif command == "unequipEnhancement" then
        local trackId = args.trackId
        local slotIndex = args.slotIndex
        if type(trackId) == "string" and type(slotIndex) == "number" then
            local success = SF.unequipEnhancement(player, trackId, slotIndex)
            if success then
                sendServerCommand(Relay.MODULE, "relayUnequipEnhancement", {
                    trackId = trackId,
                    slotIndex = slotIndex,
                    player = player:getOnlineID()
                })
            else
                SF._Progression.send(player, trackId, true)
            end
        end
    elseif command == "hello" then
        for _, state in pairs(states) do
            sendServerCommand(player, Relay.MODULE, "state", state)
        end
        SF._Progression.sendAll(player)
    end
end

Events.OnClientCommand.Add(onClientCommand)
