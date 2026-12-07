-- What the chain editor (SF_ChainEditor.lua) and its parts share: the layout sizes, the colours, and the text helpers.
-- Returns a table; loading it only defines them (it needs nothing from the editor).
local SF = require "StyleFramework/SF_Moves"

local Common = {}

Common.FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
Common.PAD = 10
Common.LIST_W = 400
Common.PREVIEW_W = 200
Common.WIDTH = Common.PAD * 3 + Common.LIST_W + Common.PREVIEW_W
Common.ROW_HGT = Common.FONT_HGT_SMALL + 6
Common.LIST_ROWS = 12
Common.BUTTON_HGT = Common.FONT_HGT_SMALL + 8
Common.INDENT = 16
Common.SLOT_ROWS = 6 -- swings shown at once

Common.COLOR = {
    title = { r = 0.95, g = 0.9, b = 0.6 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    group = { r = 0.85, g = 0.8, b = 0.55 },
    inChain = { r = 0.45, g = 0.9, b = 0.45 },
}

function Common.tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

-- "Both hands", "Main hand", or "" for a move that keeps the grip.
function Common.gripLabel(grip)
    local slot = grip and SF.GRIPS[grip]
    return slot and getText("UI_SF_Slot_" .. slot) or ""
end

return Common
