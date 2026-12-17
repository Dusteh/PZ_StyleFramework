-- The relay's server side (SF_Relay.lua): keeps each player's latest style state, passes every change on to all
-- clients, and answers a joining client with every state it holds. It also runs effects (SF_Effects.lua) and
-- keeps the layer each player chose (SF_Layers.lua), after checking them. Only on a multiplayer server.
local Relay = require "StyleFramework/SF_Relay"
local SF = require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Grip" -- the grip effect (sf:grip) the server runs
require "StyleFramework/SF_Block" -- the guard's block abilities, judged on the server
require "StyleFramework/SF_Progression"
require "StyleFramework/SF_Bisection"
require "StyleFramework/SF_Rituals" -- the ritual effect (sf:ritual) and its records
local Effects = SF._Effects

local states = {} -- online id -> state

local function runEffect(player, args)
    Effects.serverRun(player, Effects.clean(args), true)
end

-- A shrine summon (SF_Summon.lua's relaySummon). The client only names whom to summon: the server takes the place
-- from where the sender stands, makes sure the sender is at a shrine, always lets the target decline, and hears one
-- request per sender each SUMMON_GAP_MS. A client's x, y, z and allowDecline are never used, so no client can pull
-- another player somewhere of its choosing.
local SUMMON_GAP_MS = 10000
local SUMMON_SHRINE_RADIUS = 2.2 -- as SF_ShrineUI.lua finds the shrine the player uses
local lastSummon = {} -- online id -> time of the last request the server passed on

local function onlinePlayerNamed(name)
    local plist = getOnlinePlayers and getOnlinePlayers()
    if not plist then return nil end
    for i = 0, plist:size() - 1 do
        local p = plist:get(i)
        if p and p:getUsername() == name then return p end
    end
    return nil
end

local function refuseSummon(player, reason)
    if SF.trace then
        print("[StyleFramework] shrine_summon_refused player=" .. tostring(player:getUsername())
            .. " reason=" .. reason)
    end
    return false
end

local function relaySummon(player, args)
    if type(args) ~= "table" or type(args.targetUsername) ~= "string" then
        return refuseSummon(player, "bad_args")
    end
    local target = onlinePlayerNamed(args.targetUsername)
    if not target or target == player then
        return refuseSummon(player, "no_target")
    end
    -- SF_Shrines.lua (shared) defines SF.findNearbyShrine; without it no summon is passed on.
    if not (SF.findNearbyShrine and SF.findNearbyShrine(player, SUMMON_SHRINE_RADIUS)) then
        return refuseSummon(player, "not_at_shrine")
    end
    local id, now = player:getOnlineID(), getTimestampMs()
    if lastSummon[id] and now - lastSummon[id] < SUMMON_GAP_MS then
        return refuseSummon(player, "too_soon")
    end
    lastSummon[id] = now
    sendServerCommand(target, Relay.MODULE, "shrineSummonOffer", {
        from = player:getUsername(),
        x = player:getX(), y = player:getY(), z = math.floor(player:getZ()),
        allowDecline = true,
    })
    return true
end
SF._relaySummon = relaySummon -- for the dev kit's SFTest.summonGuard()

-- A hit the game applies on the server (every hit a client's packet reports, and a gun's) runs the item's layer here,
-- and counts toward the item's tracks. It is the only way a hit counts in multiplayer: a client's "progressHit" (sent
-- by older versions) is ignored, so a client can't claim hits it didn't make.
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
        relaySummon(player, args)
    elseif command == "equipEnhancement" then
        args = type(args) == "table" and args or {} -- a malformed message is ignored below, never an error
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
    elseif command == "unequipEnhancement" then
        args = type(args) == "table" and args or {} -- a malformed message is ignored below, never an error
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
        if SF._Rituals then
            SF._Rituals.send(player)
        end
    end
end

Events.OnClientCommand.Add(onClientCommand)
