-- Guard: whether a player holds their guard up, with the Guard key (SF_Options.lua; Tab by default) held. The
-- framework only keeps the state: what a raised guard does is up to the mods that read it (a sword's block, a
-- style's stance), and styles' AnimSets read the SFGuard variable.
--
--   SF.isGuarding(character)        for a local player, its own state; for anyone else (the server, another
--                                   client), the SFGuard variable the relay set from that player's last state
--   SF.setGuarding(character, on)   for a local player (SF_AttackInput.lua sets it from the key every update)
--   SF.onGuardChanged(fn)           fn(character, on) after a local player's guard goes up or down
local SF = require "StyleFramework/SF_API"

local guarding = {} -- local player num -> true while their guard is up
local listeners = {}

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

function SF.isGuarding(character)
    if character == nil then
        return false
    end
    if isLocal(character) then
        return guarding[character:getPlayerNum()] == true
    end
    return character:getVariableBoolean(SF.VARIABLES.guard) == true
end

function SF.setGuarding(character, on)
    if not isLocal(character) then
        return
    end
    on = on == true
    local num = character:getPlayerNum()
    if (guarding[num] == true) == on then
        return
    end
    guarding[num] = on or nil
    character:setVariable(SF.VARIABLES.guard, on)
    for _, fn in ipairs(listeners) do
        local ok, err = pcall(fn, character, on)
        if not ok then
            print("[StyleFramework] guard_listener_failed error=" .. tostring(err))
        end
    end
end

function SF.onGuardChanged(fn)
    if type(fn) ~= "function" then
        error("StyleFramework.onGuardChanged: expected a function", 2)
    end
    listeners[#listeners + 1] = fn
end

return SF
