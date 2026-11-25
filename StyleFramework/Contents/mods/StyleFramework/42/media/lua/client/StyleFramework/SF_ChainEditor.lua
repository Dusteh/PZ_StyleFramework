-- The chain editor: builds a chain of the player's own for one style (SF_Moves.lua), opened from the Styles page's
-- Chain button.
--
--   Chain for Two-handed blade
--   > Swing 1: Side swing (Two-handed)     +-----------+
--     Swing 2: Overhead (Two-handed)       |           |
--     Swing 3: cut1 (Two-handed blade)     |  preview  |
--     Swing 4: Spear lunge (Spear)         |  (3D, the |
--   +--------------------------------+     |  move, in |
--   | One-handed                     |     |  hand)    |
--   |   Side swing                   |     |           |
--   |   ...                          |     +-----------+
--   +--------------------------------+     Overhead
--   [Save]  [Style's own]  [Cancel]
--
-- Click a swing, then a move: the move goes in that swing and the next swing is selected. The preview
-- (SF_MovePreview.lua) swings the move just picked, or the move of the swing clicked, holding what the player
-- holds; a move without a clip (a style's own move its style gave no attacks.clips for) isn't previewed. Every move is offered
-- for every style (a one-handed swing on a two-handed weapon is the player's call). Save keeps the chain, Style's
-- own goes back to the style's own combo, Cancel changes nothing. One editor at a time.
--
-- Like the page it reads and writes only through the public API (SF.chainMoves, SF.getChain, SF.getCombo,
-- SF.setChain).
require "ISUI/ISPanelJoypad"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
local SF = require "StyleFramework/SF_Moves"
local SFMovePreview = require "StyleFramework/SF_MovePreview"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local PAD = 10
local LIST_W = 400
local PREVIEW_W = 200
local WIDTH = PAD * 3 + LIST_W + PREVIEW_W
local ROW_HGT = FONT_HGT_SMALL + 6
local LIST_ROWS = 12
local BUTTON_HGT = FONT_HGT_SMALL + 8
local INDENT = 16

local COLOR = {
    title = { r = 0.95, g = 0.9, b = 0.6 },
    text = { r = 0.9, g = 0.9, b = 0.9 },
    dim = { r = 0.65, g = 0.65, b = 0.65 },
    group = { r = 0.85, g = 0.8, b = 0.55 },
    inChain = { r = 0.45, g = 0.9, b = 0.45 },
}

local function tr(text)
    if not text or text == "" then
        return ""
    end
    return getTextOrNull(text) or text
end

local SFChainEditor = ISPanelJoypad:derive("SFChainEditor")
SFChainEditor.instance = nil

-- What the chain starts as: the player's chain, else the style's own combo, repeated to fill the swings.
local function startingChain(player, style)
    local chain = SF.getChain(player, style.id)
    if chain then
        return chain
    end
    local own = SF.getCombo(player, style)
    chain = {}
    for i = 1, SF.CHAIN_LENGTH do
        chain[i] = own[(i - 1) % #own + 1]
    end
    return chain
end

function SFChainEditor:new(x, y, playerNum, styleId, onDone)
    local height = PAD * 6 + FONT_HGT_SMALL * 2 + BUTTON_HGT * (SF.CHAIN_LENGTH + 1) + ROW_HGT * LIST_ROWS
    local o = ISPanelJoypad.new(self, x, y, WIDTH, height)
    o.playerNum = playerNum
    o.styleId = styleId
    o.onDone = onDone
    o.slot = 1
    o.moveWithMouse = true
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.6, g = 0.6, b = 0.6, a = 1 }
    return o
end

function SFChainEditor:player()
    local player = getSpecificPlayer(self.playerNum)
    if player and not player:isDead() then
        return player
    end
    return nil
end

-- The move's label: its name and the group it's from.
function SFChainEditor:label(id)
    local move = self.byId[id]
    if not move then
        return tostring(id)
    end
    local group = tr(move.group)
    return group ~= "" and (tr(move.name) .. " (" .. group .. ")") or tr(move.name)
end

function SFChainEditor:createChildren()
    ISPanelJoypad.createChildren(self)
    local player = self:player()
    self.style = SF.getStyle(self.styleId)
    self.moves = SF.chainMoves(self.styleId)
    self.byId = {}
    for _, move in ipairs(self.moves) do
        self.byId[move.id] = move
    end
    self.chain = player and startingChain(player, self.style) or {}

    local y = PAD + FONT_HGT_SMALL * 2 + PAD
    local top = y
    self.slotButtons = {}
    for i = 1, SF.CHAIN_LENGTH do
        local b = ISButton:new(PAD, y, LIST_W, BUTTON_HGT, "", self, SFChainEditor.onSlot)
        b:initialise()
        b:instantiate()
        b.internal = i
        self:addChild(b)
        self.slotButtons[i] = b
        y = y + BUTTON_HGT
    end
    y = y + PAD

    self.list = ISScrollingListBox:new(PAD, y, LIST_W, ROW_HGT * LIST_ROWS)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_HGT
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.doDrawItem = SFChainEditor.drawRow
    self.list.editor = self
    self.list:setOnMouseDownFunction(self, SFChainEditor.onPick)
    self:addChild(self.list)
    local group
    for _, move in ipairs(self.moves) do
        local heading = tr(move.group)
        if heading ~= group then
            group = heading
            self.list:addItem(heading ~= "" and heading or getText("UI_SF_MoveGroup_Other"), { heading = true })
        end
        self.list:addItem(tr(move.name), { move = move })
    end
    y = y + ROW_HGT * LIST_ROWS + PAD

    -- The preview, beside the swings and the list, as tall as both.
    self.preview = SFMovePreview:new(PAD * 2 + LIST_W, top, PREVIEW_W, y - PAD - top)
    self.preview:initialise()
    self:addChild(self.preview)
    self.preview:setup(player)
    self.previewY = y
    self:showMove(self.chain[1])

    local buttonW = math.floor((LIST_W - PAD * 2) / 3)
    local function button(i, title, tooltip, onclick)
        local b = ISButton:new(PAD + (buttonW + PAD) * (i - 1), y, buttonW, BUTTON_HGT, title, self, onclick)
        b:initialise()
        b:instantiate()
        b:setTooltip(tooltip)
        self:addChild(b)
        return b
    end
    self.saveButton = button(1, getText("UI_SF_ChainSave"), getText("UI_SF_ChainSave_tooltip"), SFChainEditor.onSave)
    self.ownButton = button(2, getText("UI_SF_ChainOwn"), getText("UI_SF_ChainOwn_tooltip"), SFChainEditor.onOwn)
    self.cancelButton = button(3, getText("UI_SF_ChainCancel"), getText("UI_SF_ChainCancel_tooltip"),
        SFChainEditor.onCancel)
    self:updateSlots()
end

function SFChainEditor:updateSlots()
    for i, b in ipairs(self.slotButtons) do
        local mark = i == self.slot and "> " or "   "
        b:setTitle(mark .. getText("UI_SF_ChainSwing", i, self:label(self.chain[i])))
    end
end

-- showMove(id): the preview swings it.
function SFChainEditor:showMove(id)
    self.previewMove = id
    local move = self.byId[id]
    self.preview:play(move and move.clip)
end

function SFChainEditor:onSlot(button)
    self.slot = button.internal
    self:updateSlots()
    self:showMove(self.chain[self.slot])
end

-- A move clicked: it goes in the selected swing, and the next swing is selected. Headings do nothing.
function SFChainEditor:onPick(row)
    if not row or not row.move then
        return
    end
    self.chain[self.slot] = row.move.id
    self.slot = self.slot % SF.CHAIN_LENGTH + 1
    self:updateSlots()
    self:showMove(row.move.id)
end

function SFChainEditor:finish()
    self:setVisible(false)
    self:removeFromUIManager()
    if SFChainEditor.instance == self then
        SFChainEditor.instance = nil
    end
    if self.onDone then
        self.onDone()
    end
end

function SFChainEditor:onSave()
    local player = self:player()
    if player then
        SF.setChain(player, self.styleId, self.chain)
    end
    self:finish()
end

function SFChainEditor:onOwn()
    local player = self:player()
    if player then
        SF.setChain(player, self.styleId, nil)
    end
    self:finish()
end

function SFChainEditor:onCancel()
    self:finish()
end

function SFChainEditor.drawRow(list, y, item, alt)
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
    return y + item.height
end

function SFChainEditor:render()
    ISPanelJoypad.render(self)
    local name = self.style and tr(self.style.name) or tostring(self.styleId)
    self:drawText(getText("UI_SF_ChainTitle", name), PAD, PAD, COLOR.title.r, COLOR.title.g, COLOR.title.b, 1,
        UIFont.Small)
    self:drawText(getText("UI_SF_ChainHelp"), PAD, PAD + FONT_HGT_SMALL, COLOR.dim.r, COLOR.dim.g, COLOR.dim.b, 1,
        UIFont.Small)
    local p = self.preview
    if p then
        local move = self.previewMove and self.byId[self.previewMove]
        local caption = move and tr(move.name) or tostring(self.previewMove or "")
        if move and not move.clip then
            caption = getText("UI_SF_ChainNoPreview", caption)
        end
        self:drawTextCentre(caption, p.x + p.width / 2, self.previewY, COLOR.text.r, COLOR.text.g, COLOR.text.b, 1,
            UIFont.Small)
    end
end

-- open(playerNum, styleId, onDone): shows the editor for the style, in place of any editor already open.
-- onDone runs when it closes, however it closes.
function SFChainEditor.open(playerNum, styleId, onDone)
    if SFChainEditor.instance then
        SFChainEditor.instance:finish()
    end
    local x = (getCore():getScreenWidth() - WIDTH) / 2
    local editor = SFChainEditor:new(x, 120, playerNum, styleId, onDone)
    editor:initialise()
    editor:addToUIManager()
    SFChainEditor.instance = editor
    return editor
end

return SFChainEditor
