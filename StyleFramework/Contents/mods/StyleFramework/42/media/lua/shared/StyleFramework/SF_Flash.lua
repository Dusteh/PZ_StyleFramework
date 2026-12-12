-- Flashes that are safe to look at, for every mod's effects, after MDN's "Web accessibility for seizures and physical
-- reactions" (https://developer.mozilla.org/en-US/docs/Web/Accessibility/Guides/Seizure_disorders) and WCAG 2.3.1:
-- never more than three flashes a second, no flashing in saturated red, and a player can turn them off.
--
--   if SF.mayFlash() then ... end
--       Ask before anything that lights up much of the view and goes again (a light put in the world for a moment, a
--       lit screen). One limit for all mods together: at most one flash each EVERY_MS. Those asked for at the same
--       moment are one flash, so a hit on several targets lights them all.
--   SF.reducedFlashing()
--       Whether this player wants none: Style Framework's "Reduce flashing" option, or the game's own "Disable
--       Lightning During Storms". Draw something steady instead.
--   SF.softRed(colour)
--       The colour, paler if it's a saturated red (WCAG: red 80% or more of its light).
--
-- What an effect draws itself must keep to the same: no alpha picked at random each frame, nothing that blinks or
-- pulses more than three times a second, and no more than five bright bands moving at once. Rings that sweep outwards
-- one after another flash every spot they cross.
local SF = require "StyleFramework/SF_API"

local Flash = { EVERY_MS = 500, SAME_MS = 60, RED_SHARE = 0.78 }
SF._Flash = Flash

local lastMs

function SF.reducedFlashing()
    local own = StyleFrameworkOptions and StyleFrameworkOptions.reduceFlashing
    if own and own:getValue() == true then
        return true
    end
    local core = getCore and getCore()
    return core ~= nil and core.getOptionDisableLightningDuringStorms ~= nil
        and core:getOptionDisableLightningDuringStorms() == true
end

function SF.mayFlash()
    if SF.reducedFlashing() then
        return false
    end
    local now = getTimestampMs()
    local since = lastMs and now - lastMs
    if since and since >= 0 and since < Flash.EVERY_MS then
        return since <= Flash.SAME_MS
    end
    lastMs = now
    return true
end

-- A colour channel (0-1) as the light it gives (sRGB).
local function light(c)
    return c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
end

-- How much of a colour's light is red, 0-1.
function Flash.redShare(colour)
    local r, g, b = light(colour[1]), light(colour[2]), light(colour[3])
    local all = r + g + b
    return all > 0 and r / all or 0
end

function SF.softRed(colour)
    local out = colour
    for i = 1, 20 do
        if Flash.redShare(out) <= Flash.RED_SHARE then
            break
        end
        local k = i / 20
        out = { colour[1], colour[2] + (colour[1] - colour[2]) * k, colour[3] + (colour[1] - colour[3]) * k }
    end
    return out
end

return Flash
