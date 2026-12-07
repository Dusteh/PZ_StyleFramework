-- The Styles page's sizes, colours and small UI helpers, shared by SF_StylePage.lua and its part files
-- (SF_StylePagePickers.lua, SF_StylePageSections.lua, SF_StylePageDetails.lua), which require this module. It
-- returns a table; loading it only defines these (it needs nothing from the page).
local Common = {}

Common.FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
Common.PAD = 10
Common.WIDTH = 460
Common.ROW_HGT = Common.FONT_HGT_SMALL + 8
Common.LIST_HGT = Common.ROW_HGT * 10
Common.DETAIL_LINES = 4
Common.BUTTON_HGT = Common.FONT_HGT_SMALL + 8
Common.INDENT = 22

Common.COLOR = {
    head = { r = 0.85, g = 0.8, b = 0.55 },
    active = { r = 0.45, g = 0.9, b = 0.45 },
    pick = { r = 0.9, g = 0.85, b = 0.5 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    idle = { r = 0.6, g = 0.6, b = 0.6 },
    disabled = { r = 0.5, g = 0.5, b = 0.5 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    warn = { r = 0.9, g = 0.6, b = 0.4 },
}

function Common.drawRight(list, text, y, color)
    local width = getTextManager():MeasureStringX(UIFont.Small, text)
    local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
    list:drawText(text, right, y, color.r, color.g, color.b, 1, UIFont.Small)
end

-- Gamepad helpers (implemented to PZ B42 ISPanelJoypad conventions; untested on hardware until reported).
local function hasJoypad(playerNum)
    return JoypadState and JoypadState.players and JoypadState.players[(playerNum or 0) + 1] ~= nil
end

function Common.focusJoypad(playerNum, panel)
    if setJoypadFocus and hasJoypad(playerNum) then
        setJoypadFocus(playerNum, panel)
    end
end

function Common.setJoypadRows(panel, rows)
    if panel.clearJoypadButtonsList then
        panel:clearJoypadButtonsList()
    else
        panel.joypadButtonsY = {}
    end
    for _, row in ipairs(rows) do
        if #row > 0 then
            if panel.insertNewListOfButtons then
                panel:insertNewListOfButtons(row)
            else
                panel.joypadButtonsY[#panel.joypadButtonsY + 1] = row
            end
        end
    end
    local n = #(panel.joypadButtonsY or {})
    if n == 0 then
        panel.joypadIndexY, panel.joypadIndex, panel.joypadButtons = 1, 1, {}
        return
    end
    local iy = math.max(1, math.min(panel.joypadIndexY or 1, n))
    local row = panel.joypadButtonsY[iy] or {}
    local ix = math.max(1, math.min(panel.joypadIndex or 1, math.max(1, #row)))
    panel.joypadIndexY, panel.joypadIndex, panel.joypadButtons = iy, ix, row
end

function Common.moveListSelection(list, delta, isSelectable, onPick)
    local items = list and list.items
    if not items or #items == 0 then return end
    local count = #items
    local cur = list.selected or 0
    for step = 1, count do
        local idx = ((cur - 1 + delta * step) % count) + 1
        local row = items[idx] and items[idx].item
        if row and (not isSelectable or isSelectable(row)) then
            list.selected = idx
            if list.ensureVisible then list:ensureVisible(idx) end
            if onPick then onPick(row) end
            return
        end
    end
end

function Common.wrapInto(text, color, into, width)
    local wrapped = getTextManager():WrapText(UIFont.Small, text, width)
    for line in tostring(wrapped):gmatch("[^\n]+") do
        into[#into + 1] = { text = line, color = color }
    end
    return into
end

return Common
