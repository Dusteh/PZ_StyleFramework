-- The chain editor's drawing (SF_ChainEditor.lua requires this module and installs its methods): the list's rows
-- (drawRow), and render: the title, the help line, the swing count and the preview's caption. Returns install(class);
-- loading it only defines its functions (it needs nothing from the editor: install is passed the class).
local SF = require "StyleFramework/SF_Moves"
local Common = require "StyleFramework/SF_ChainEditorCommon"
local Preview = require "StyleFramework/SF_ChainEditorPreview"

local FONT_HGT_SMALL, PAD, INDENT, COLOR = Common.FONT_HGT_SMALL, Common.PAD, Common.INDENT, Common.COLOR
local tr, gripLabel = Common.tr, Common.gripLabel

local Draw = {}

local function drawRow(list, y, item, alt)
    local editor = list.editor
    local row = item.item
    local textY = y + (item.height - FONT_HGT_SMALL) / 2
    if row.heading then
        list:drawText(item.text, 4, textY, COLOR.group.r, COLOR.group.g, COLOR.group.b, 1, UIFont.Small)
        return y + item.height
    end
    local c = COLOR.text
    for _, id in ipairs(editor.chain) do
        if id == row.move.id then
            c = COLOR.inChain
        end
    end
    list:drawText(item.text, INDENT, textY, c.r, c.g, c.b, 1, UIFont.Small)
    local grip = gripLabel(row.move.grip)
    if grip ~= "" then
        local width = getTextManager():MeasureStringX(UIFont.Small, grip)
        local right = list:getWidth() - width - 10 - (list:isVScrollBarVisible() and 13 or 0)
        list:drawText(grip, right, textY, COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1, UIFont.Small)
    end
    return y + item.height
end

-- The title: the pose's (for the item), the technique's (for the ability), else the chain's.
local function editorTitle(editor)
    return editor.pose and getText("UI_SF_" .. editor.pose .. "Title", editor.itemName or tostring(editor.itemKey))
        or editor.technique and getText("UI_SF_TechniqueTitle",
            tr((SF.getAbility(editor.technique) or {}).name or editor.technique))
        or getText("UI_SF_ChainTitle")
end

local function render(self)
    ISPanelJoypad.render(self)
    local title = editorTitle(self)
    self:drawText(title, PAD, PAD, COLOR.title.r, COLOR.title.g, COLOR.title.b, 1, UIFont.Small)
    self:drawText(getText(self.pose and ("UI_SF_" .. self.pose .. "Help") or "UI_SF_ChainHelp"), PAD,
        PAD + FONT_HGT_SMALL, COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1, UIFont.Small)
    if self.countX then
        self:drawText(getText("UI_SF_ChainCount", #self.chain, SF.maxChainLength()), self.countX, self.countY,
            COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1, UIFont.Small)
    end
    local p = self.preview
    if p then
        self:drawTextCentre(Preview.caption(self), p.x + p.width / 2, self.previewY,
            COLOR.text.r, COLOR.text.g, COLOR.text.b, 1, UIFont.Small)
    end
end

-- install(class): drawRow and render, on the editor's class.
function Draw.install(class)
    class.drawRow = drawRow
    class.render = render
end

return Draw
