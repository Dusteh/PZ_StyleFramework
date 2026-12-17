-- The relay's client side (SF_Relay.lua): sends each local player's style state when it changes, and sets the
-- states the server passes on onto the other players. Only on a multiplayer client.
require "StyleFramework/SF_Attacks" -- the move and heavy state the snapshot sends
require "StyleFramework/SF_Guard"   -- and the guard
require "StyleFramework/SF_Block"   -- and the guard's block ability
require "StyleFramework/SF_Grip"    -- and the guard pose, and the grip effect
local SF = require "StyleFramework/SF_Layers"
require "StyleFramework/SF_Progression"
require "StyleFramework/SF_Effects"
require "StyleFramework/SF_Bisection"
require "StyleFramework/SF_Rituals"
local Effects = SF._Effects
local Relay = require "StyleFramework/SF_Relay"
local RelayClient = {}

-- Effects and layer assignments go to the server (it checks them, and runs or stores them).
Effects.setSender(function(character, message)
    sendClientCommand(character, Relay.MODULE, "effect", message)
end)
SF._setAssignSender(function(character, id)
    sendClientCommand(character, Relay.MODULE, "layer", { layer = id or "" })
end)

local sent = {}    -- local player num -> the last state sent
local remote = {}  -- online id -> state
local REAPLY_EVERY = 30 -- ticks between setting remote states again (players stream in, characters are rebuilt)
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
    -- The server keeps the player's chosen layer only while they're connected: tell it again.
    sendClientCommand(character, Relay.MODULE, "layer", { layer = SF.getChosenLayerId(character) or "" })
end

-- Another player's (or NPC's) effect: shown here (a player caster's own client showed it already).
local function showEffect(args)
    local message = Effects.clean(args)
    if not message or (not message.caster and message.casterKind ~= "npc") then
        return
    end
    local effect = SF.getEffect(message.effect)
    if not effect then
        return
    end
    local point = { x = message.x, y = message.y, z = message.z }
    local caster
    if message.casterKind == "npc" then
        caster = Effects.findTarget("npc", -1, point, message.casterNpc)
    else
        -- The caster's own client showed it already, unless the effect waits for the server's word.
        caster = getPlayerByOnlineID(message.caster)
        if caster and caster:isLocalPlayer() and not effect.waitForServer then
            return
        end
    end
    local target = Effects.findTarget(message.kind, message.target, point, message.npc)
    Effects.call(effect, "show", caster, target, point, message.data)
end

local function onServerCommand(module, command, args)
    if module ~= Relay.MODULE then
        return
    end
    if command == "effect" then
        showEffect(args)
        return
    end
    if command == "progress" then
        local character = getPlayerByOnlineID(args.player)
        if character and character:isLocalPlayer() then
            SF._Progression.receive(character, args)
        end
        return
    end
    if command == "rituals" then
        local character = getPlayerByOnlineID(args.player)
        if character and character:isLocalPlayer() and SF._Rituals then
            SF._Rituals.receive(character, args)
        end
        return
    end
    if command == "relayEnhancement" then
        local character = getPlayerByOnlineID(args.player)
        if character and not character:isLocalPlayer() then
            SF.applyEnhancement(character, args.trackId, args.slotIndex, args.enhId)
        end
        return
    end
    if command == "relayUnequipEnhancement" then
        local character = getPlayerByOnlineID(args.player)
        if character and not character:isLocalPlayer() then
            SF.applyEnhancement(character, args.trackId, args.slotIndex, nil)
        end
        return
    end
    if command ~= "state" then
        return
    end
    local state = Relay.clean(args)
    if not state or not state.id then
        return
    end
    remote[state.id] = state
    applyRemote(state.id)
end

function RelayClient.sendEnhancementChange(character, trackId, slotIndex, enhId)
    sendClientCommand(character, Relay.MODULE, "equipEnhancement", {
        trackId = trackId,
        slotIndex = slotIndex,
        enhId = enhId,
        player = character:getOnlineID()
    })
end

function RelayClient.sendUnequipEnhancement(character, trackId, slotIndex)
    sendClientCommand(character, Relay.MODULE, "unequipEnhancement", {
        trackId = trackId,
        slotIndex = slotIndex,
        player = character:getOnlineID()
    })
end

local function onTick()
    ticks = ticks + 1
    if ticks < REAPLY_EVERY or not isClient() then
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

-- SF_Enhancements.lua sends equips/unequips through SF.RelayClient on a multiplayer client.
SF.RelayClient = RelayClient
return RelayClient