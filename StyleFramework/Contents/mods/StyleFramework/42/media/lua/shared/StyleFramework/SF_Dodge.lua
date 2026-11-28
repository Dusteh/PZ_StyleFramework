-- Dodge: a leap on the Dodge key while aiming (Z by default, SF_Options.lua / SF_DodgeInput.lua). Four of our
-- own clips (left, right, back, front; common/media/anims_X/SF, authored by tools/make_dodge.py, the first three
-- moved here from the discontinued Photon Sword Forms) play through AnimSet nodes keyed on SFDodge (the direction)
-- and SFDodging; the clip's root
-- motion (deferred movement on Bip01) carries the player, and its end events put the variables back.
--
--   SF.dodge(character, dir)   dir = "left" | "right" | "back" | "front". A local player, alive, aiming, off cooldown
--                              and not already dodging. Sets the variables, tells every client (the "sf:dodge"
--                              effect), and returns true; else false.
--   SF.isDodging(character)    whether a dodge is playing on them now.
--   SF.dodgeDir(character)     the direction from the movement keys held (left/right/front, else back), on the client.
--
-- The direction is relative to the screen's movement keys (A left, D right, W front, S or nothing back). Every client sets the
-- variables from the effect and a tick clears them once the clip's length is past, so a client that never plays the
-- node (the player not aiming there) doesn't keep them set.
--
-- Prepared for multiplayer but untested.
local SF = require "StyleFramework/SF_Effects"

local Dodge = {}
SF._Dodge = Dodge

Dodge.DIRS = { left = true, right = true, back = true, front = true }
Dodge.MS = 900          -- the clips are 26 frames at 30 fps (~867 ms); a little past that
Dodge.COOLDOWN = 1.0    -- seconds between dodges, on the player's client
Dodge.EFFECT = "sf:dodge"
Dodge.VAR_DIR = "SFDodge"
Dodge.VAR_ON = "SFDodging"

local ends = setmetatable({}, { __mode = "k" })   -- character -> ms the dodge's variables should clear
local readyAt = {}                               -- playerNum -> ms the next dodge may start

local function isLocal(character)
    return character ~= nil and instanceof(character, "IsoPlayer") and character:isLocalPlayer()
end

function SF.isDodging(character)
    local at = ends[character]
    return at ~= nil and getTimestampMs() < at
end

-- The variables a client sets to play (or, from the effect, to show) a dodge.
function Dodge.setVars(character, dir)
    if not character or not character.setVariable then
        return
    end
    character:setVariable(Dodge.VAR_DIR, dir)
    character:setVariable(Dodge.VAR_ON, true)
    ends[character] = getTimestampMs() + Dodge.MS
end

function Dodge.clearVars(character)
    if not character or not character.setVariable then
        return
    end
    character:setVariable(Dodge.VAR_DIR, "done")
    character:setVariable(Dodge.VAR_ON, false)
    ends[character] = nil
end

-- dodge(character, dir): a local player dodges. Returns whether it started.
function SF.dodge(character, dir)
    if not isLocal(character) or character:isDead() or not Dodge.DIRS[dir] then
        return false
    end
    if character:isAiming() ~= true then
        return false
    end
    local num = character:getPlayerNum()
    local now = getTimestampMs()
    if SF.isDodging(character) or (readyAt[num] and now < readyAt[num]) then
        return false
    end
    readyAt[num] = now + Dodge.COOLDOWN * 1000
    Dodge.setVars(character, dir)
    SF.runEffect(character, Dodge.EFFECT, nil, { dir = dir })
    if SF._Abilities then
        SF._Abilities.log("dodge", { dir = dir })
    end
    return true
end

-- The direction from the movement keys held (the client's keyboard), else back.
function SF.dodgeDir(character)
    if isKeyDown and isKeyDown(Keyboard.KEY_A) then
        return "left"
    elseif isKeyDown and isKeyDown(Keyboard.KEY_D) then
        return "right"
    elseif isKeyDown and isKeyDown(Keyboard.KEY_W) then
        return "front"
    end
    return "back"
end

SF.registerEffect(Dodge.EFFECT, {
    range = 12,
    show = function(caster, target, point, data)
        if caster and Dodge.DIRS[data and data.dir] then
            Dodge.setVars(caster, data.dir)
        end
    end,
})

-- Clears the variables once a dodge's length is past, on every client that set them.
function Dodge.tick(now)
    for character, at in pairs(ends) do
        if now >= at then
            Dodge.clearVars(character)
        end
    end
end

if Events and Events.OnTick then
    Events.OnTick.Add(function()
        Dodge.tick(getTimestampMs())
    end)
end

if Events and Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(_, character)
        if isLocal(character) then
            readyAt[character:getPlayerNum()] = nil
            Dodge.clearVars(character)
        end
    end)
end

return SF
