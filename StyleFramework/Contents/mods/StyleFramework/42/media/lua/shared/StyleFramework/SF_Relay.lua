-- The multiplayer relay: animation variables aren't synced by the game, so each client sends its local players'
-- style state, the server checks it and passes it on, and every other client sets it on that player.
--
--   client (SF_RelayClient.lua)  --"state"-->  server (SF_RelayServer.lua)  --"state" + id-->  every client
--   a client joining sends "hello", and the server answers with every state it holds.
--
-- A state is { primary, secondary, both (style ids, "" for none), move (SFMove), heavy (SFHeavy), guard (SFGuard),
-- guardPose (SFGuardPose), guardWalking (SFWalking), restPose (SFRestPose), sneakPose (SFSneakPose), aimPose
-- (SFAimPose), walkPose (SFWalkPose), sneakWalkPose (SFSneakWalkPose), guardAbility (the block ability the guard
-- uses, SF_Block.lua: not a variable, kept for the hits judged on that player), primaryLayer,
-- secondaryLayer, bothLayer (layer ids, "" for none) }; the server adds the sender's online id. Untested in real
-- multiplayer so far.
local SF = require "StyleFramework/SF_API"

local Relay = {}
Relay.MODULE = "StyleFramework"

local STRING_FIELDS = { "primary", "secondary", "both", "move", "guardPose", "restPose", "sneakPose", "aimPose",
    "walkPose", "sneakWalkPose",
    "primaryLayer", "secondaryLayer", "bothLayer", "guardAbility" }
local MAX_LENGTH = 64
local ID_PATTERN = "^[%w_%.%-]*$"

-- SF[name](character) when the framework has it, or fallback (also for a nil or false answer).
local function ask(name, character, fallback)
    local fn = SF[name]
    return fn and fn(character) or fallback
end

-- The state of a local player, as it's sent.
function Relay.snapshot(character)
    local state = { move = ask("getNextMove", character, ""),
        heavy = ask("isHeavyMode", character, false),
        guard = ask("isGuarding", character, false),
        guardPose = ask("getShownGuardPose", character, ""),
        guardWalking = ask("getShownGuardWalking", character, false),
        restPose = ask("getShownRestPose", character, ""),
        sneakPose = ask("getShownSneakPose", character, ""),
        aimPose = ask("getShownAimPose", character, ""),
        walkPose = ask("getShownWalkPose", character, ""),
        sneakWalkPose = ask("getShownSneakWalkPose", character, ""),
        guardAbility = ask("getActiveGuardAbilityId", character, "") }
    local layers = ask("getActiveLayers", character, {})
    for _, slot in ipairs(SF.SLOTS) do
        local style = SF.getActiveStyle(character, slot)
        state[slot] = style and style.id or ""
        state[slot .. "Layer"] = layers[slot] or ""
    end
    return state
end

-- clean(args): a checked copy of a received state, or nil. Ids are only checked for shape, not looked up: the
-- server may not have every client's styles (a client-only mod, the dev kit).
function Relay.clean(args)
    if type(args) ~= "table" then
        return nil
    end
    local state = {}
    for _, field in ipairs(STRING_FIELDS) do
        local value = args[field]
        if value == nil then
            value = ""
        end
        if type(value) ~= "string" or #value > MAX_LENGTH or not value:find(ID_PATTERN) then
            return nil
        end
        state[field] = value
    end
    state.heavy = args.heavy == true
    state.guard = args.guard == true
    state.guardWalking = args.guardWalking == true
    if args.id ~= nil then
        if type(args.id) ~= "number" then
            return nil
        end
        state.id = args.id
    end
    return state
end

function Relay.same(a, b)
    if a == nil or b == nil then
        return false
    end
    for _, field in ipairs(STRING_FIELDS) do
        if a[field] ~= b[field] then
            return false
        end
    end
    return a.heavy == b.heavy and a.guard == b.guard and a.guardWalking == b.guardWalking
end

-- apply(character, state): sets a remote player's variables from a state.
function Relay.apply(character, state)
    local any = false
    for _, slot in ipairs(SF.SLOTS) do
        character:setVariable(SF.VARIABLES[slot], state[slot])
        any = any or state[slot] ~= ""
    end
    character:setVariable(SF.VARIABLES.active, any)
    character:setVariable(SF.VARIABLES.move, state.move)
    character:setVariable(SF.VARIABLES.heavy, state.heavy)
    character:setVariable(SF.VARIABLES.guard, state.guard == true)
    character:setVariable(SF.VARIABLES.guardPose, state.guardPose or "")
    character:setVariable(SF.VARIABLES.guardWalking, state.guardWalking == true)
    character:setVariable(SF.VARIABLES.restPose, state.restPose or "")
    character:setVariable(SF.VARIABLES.sneakPose, state.sneakPose or "")
    character:setVariable(SF.VARIABLES.aimPose, state.aimPose or "")
    character:setVariable(SF.VARIABLES.walkPose, state.walkPose or "")
    character:setVariable(SF.VARIABLES.sneakWalkPose, state.sneakWalkPose or "")
    for _, slot in ipairs(SF.SLOTS) do
        character:setVariable(SF.VARIABLES[slot .. "Layer"], state[slot .. "Layer"])
    end
    if SF._setRelayedGuardAbility then
        SF._setRelayedGuardAbility(character, state.guardAbility or "")
    end
end

return Relay
