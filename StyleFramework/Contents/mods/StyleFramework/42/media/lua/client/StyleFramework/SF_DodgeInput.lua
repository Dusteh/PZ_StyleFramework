-- The Dodge key (SF_Options.lua, Z by default): while the aim is held, a press leaps away (SF_Dodge.lua), the
-- movement keys picking the direction. The keyboard drives player 0, as the other ability keys do.
local SF = require "StyleFramework/SF_Dodge"
local SFO = require "StyleFramework/SF_Options"

Events.OnKeyPressed.Add(function(key)
    if key == Keyboard.KEY_NONE or not SFO.dodgeKey or key ~= SFO.dodgeKey:getValue() then
        return
    end
    local player = getSpecificPlayer(0)
    if not player or player:isDead() or player:isAiming() ~= true then
        return
    end
    local screen = SFO.dodgeScreenKeys == nil or SFO.dodgeScreenKeys:getValue() == true
    SF.dodge(player, SF.dodgeDir(player, screen))
end)

return SF
