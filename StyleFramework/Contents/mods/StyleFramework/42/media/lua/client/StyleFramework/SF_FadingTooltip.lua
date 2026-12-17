-- The tooltip line of a fading item (shared/StyleFramework/SF_FadingItems.lua): while it lies where a power dropped
-- it, its hover card says it's fading (never when it'll go). Written as the card opens on the item
-- (ISToolTipInv:setItem), after the item's own tooltip, and taken off again once it isn't fading (picked up).
local SF = require "StyleFramework/SF_FadingItems"

local Tip = {}
SF._FadingTooltip = Tip

local added = setmetatable({}, { __mode = "k" }) -- item -> { base = its tooltip before, line = the line added }

-- The item's tooltip as the card will show it, its fading line on or off.
function Tip.apply(item)
    if not (item and item.getTooltip and item.setTooltip) then return end
    local was = added[item]
    local current = item:getTooltip()
    if was and current ~= was.line then was = nil end -- something else wrote it since: start from that
    local base = was and was.base or current
    local key = SF.fadingTip(item)
    if not key then
        if was then
            item:setTooltip(base)
        elseif current and current ~= "" then
            -- Not one this session added (the game kept the item's tooltip over a reload, say): its line comes off.
            for _, k in ipairs(SF.fadingTipKeys(item)) do
                local line = getText(k):gsub("%%", "")
                if current == line then
                    item:setTooltip(nil)
                    break
                elseif current:sub(-(#line + 1)) == " " .. line then
                    item:setTooltip(current:sub(1, #current - #line - 1))
                    break
                end
            end
        end
        added[item] = nil
        return
    end
    -- The game passes the tooltip through its translator again as it draws (a script's tooltip is a key), and a
    -- "%" in plain text makes that throw, so the line never carries one.
    local own = base
    if own and own ~= "" then
        local script = item:getScriptItem()
        if script and script.getTooltip and script:getTooltip() == own then own = getText(own) end
    end
    local line = ((own and own ~= "" and (own .. " ") or "") .. getText(key)):gsub("%%", "")
    item:setTooltip(line)
    added[item] = { base = base, line = line }
end

function Tip.install()
    if Tip.installed or not (ISToolTipInv and type(ISToolTipInv.setItem) == "function") then return false end
    Tip.installed = true
    local original = ISToolTipInv.setItem
    ISToolTipInv.setItem = function(self, item, ...)
        if item then pcall(Tip.apply, item) end
        return original(self, item, ...)
    end
    return true
end

if Events and Events.OnGameStart then Events.OnGameStart.Add(Tip.install) end

return SF
